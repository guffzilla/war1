package main

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestRealWar2ConstructionCancelRefundAndReuseSite(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	folder := t.TempDir()
	t.Setenv("WCA_MAPS_DIR", folder)
	path := writeTransferFixture(t, folder, gameWarcraft2, "Cancel fixture")
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var doc map[string]any
	if err = json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	for _, r := range doc["resources"].([]any) {
		r.(map[string]any)["oil"] = 1000
	}
	native, err := os.ReadFile(filepath.Join(data, "Rez", "unitdata.dat"))
	if err != nil || len(native) < 5694 {
		t.Fatal("unitdata unavailable", err)
	}
	native = append([]byte(nil), native[:5694]...)
	native[0x844+58], native[0x8b2+58], native[0x920+58], native[2006+58] = 7, 9, 5, 20
	// UDTA contains a zero default-rules word followed by the custom native
	// table. An integer array is required by Arena's strict JSON map schema.
	overrides := make([]int, 5696)
	for i, b := range native {
		overrides[i+2] = int(b)
	}
	doc["native_chunks"] = []any{map[string]any{"tag": "UDTA", "data": overrides}}
	raw, err = json.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	if err = auditMap(raw, gameWarcraft2, ".wcamap"); err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(path, raw, 0600); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	worker, err := startWorker(ctx, exe, data, gameWarcraft2)
	if err != nil {
		t.Fatal(err)
	}
	defer worker.close()
	var players [8]player
	players[0] = player{Occupied: true, Name: "Builder", Team: 0}
	players[1] = player{Occupied: true, Name: "Opponent", Team: 1, Race: 1}
	started, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "speed": 5, "seed": 1})
	if err != nil {
		t.Fatal(err)
	}
	type entity struct {
		ID           uint32
		Kind, Owner  uint8
		HP           int
		Motion       struct{ X, Y, State int }
		Construction struct{ Active, Complete bool }
	}
	type view struct {
		Slot      int
		Resources struct{ Gold, Lumber, Oil int }
		Entities  []entity
	}
	read := func(reply workerReply) view {
		t.Helper()
		for _, v := range reply.Views {
			var out view
			if json.Unmarshal(v, &out) != nil {
				t.Fatal("invalid view")
			}
			if out.Slot == 0 {
				return out
			}
		}
		t.Fatal("missing builder view")
		return view{}
	}
	initial := read(started)
	workerID := uint32(0)
	for _, e := range initial.Entities {
		if e.Owner == 0 && e.Kind == 2 {
			workerID = e.ID
			break
		}
	}
	if workerID == 0 {
		t.Fatal("fixture worker missing")
	}
	tick := func(orders []gameOrder) workerReply {
		t.Helper()
		reply, err := worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
		if err != nil {
			t.Fatal(err)
		}
		return reply
	}
	built := tick([]gameOrder{{Slot: 0, Command: 6, Entity: workerID, X: 9, Y: 9, Argument: 58}})
	if len(built.Accepted) != 1 || !built.Accepted[0] {
		t.Fatal("farm build intention rejected", built.Accepted)
	}
	buildingID := uint32(0)
	var paid view
	for i := 0; i < 300; i++ {
		paid = read(built)
		for _, e := range paid.Entities {
			if e.Owner == 0 && e.Kind == 58 && e.Construction.Active && !e.Construction.Complete {
				buildingID = e.ID
				break
			}
		}
		if buildingID != 0 {
			break
		}
		built = tick(nil)
	}
	if buildingID == 0 {
		t.Fatal("farm construction never started")
	}
	if paid.Resources.Gold != initial.Resources.Gold-70 || paid.Resources.Lumber != initial.Resources.Lumber-90 || paid.Resources.Oil != initial.Resources.Oil-50 {
		t.Fatal("construction did not charge custom native costs", initial.Resources, paid.Resources)
	}
	foreign := tick([]gameOrder{{Slot: 1, Command: 11, Entity: buildingID}})
	if len(foreign.Accepted) != 1 || foreign.Accepted[0] {
		t.Fatal("another player cancelled construction")
	}
	cancelled := tick([]gameOrder{{Slot: 0, Command: 11, Entity: buildingID}})
	if len(cancelled.Accepted) != 1 || !cancelled.Accepted[0] {
		t.Fatal("owned unfinished construction could not cancel")
	}
	after := read(cancelled)
	if after.Resources.Gold != paid.Resources.Gold+52 || after.Resources.Lumber != paid.Resources.Lumber+67 || after.Resources.Oil != paid.Resources.Oil+37 {
		t.Fatal("75% network refund wrong", paid.Resources, after.Resources)
	}
	for _, e := range after.Entities {
		if e.ID == buildingID {
			t.Fatal("cancelled building remains alive")
		}
	}
	repeated := tick([]gameOrder{{Slot: 0, Command: 11, Entity: buildingID}})
	if len(repeated.Accepted) != 1 || repeated.Accepted[0] || read(repeated).Resources != after.Resources {
		t.Fatal("duplicate cancel repeated refund")
	}
	rebuilt := tick([]gameOrder{{Slot: 0, Command: 6, Entity: workerID, X: 9, Y: 9, Argument: 58}})
	if len(rebuilt.Accepted) != 1 || !rebuilt.Accepted[0] {
		t.Fatal("cancelled site or worker stayed blocked")
	}
	for i := 0; i < 300; i++ {
		for _, e := range read(rebuilt).Entities {
			if e.Kind == 58 && e.ID != buildingID && e.Construction.Active {
				return
			}
		}
		rebuilt = tick(nil)
	}
	t.Fatal("released worker could not rebuild on cancelled site", read(rebuilt).Entities)
}
