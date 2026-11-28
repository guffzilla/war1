package main

import (
	"context"
	"encoding/json"
	"os"
	"testing"
	"time"
)

func TestRealWar2PatrolAndStandGround(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	folder := t.TempDir()
	t.Setenv("WCA_MAPS_DIR", folder)
	path := writeTransferFixture(t, folder, gameWarcraft2, "Tactical order fixture")
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var doc map[string]any
	if json.Unmarshal(raw, &doc) != nil {
		t.Fatal("fixture")
	}
	doc["units"] = []map[string]int{
		{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 26, "y": 26, "kind": 75, "owner": 1},
		{"x": 10, "y": 10, "kind": 8, "owner": 0}, {"x": 14, "y": 10, "kind": 1, "owner": 1},
		{"x": 4, "y": 20, "kind": 0, "owner": 0}, {"x": 7, "y": 20, "kind": 3, "owner": 1},
	}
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
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	worker, err := startWorker(ctx, exe, data, gameWarcraft2)
	if err != nil {
		t.Fatal(err)
	}
	defer worker.close()
	players := [8]player{{Occupied: true, Name: "Orders", Team: 0}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
	state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
	if err != nil {
		t.Fatal(err)
	}
	type entity struct {
		ID          uint32
		Kind, Owner uint8
		HP          int
		Motion      struct{ X, Y int }
	}
	decode := func(reply workerReply) map[uint32]entity {
		t.Helper()
		var view struct{ Entities []entity }
		if json.Unmarshal(reply.ObserverView, &view) != nil {
			t.Fatal("observer view")
		}
		out := map[uint32]entity{}
		for _, e := range view.Entities {
			out[e.ID] = e
		}
		return out
	}
	var archer, fleeing, patrol, victim uint32
	initial := decode(state)
	for _, e := range initial {
		switch e.Kind {
		case 8:
			archer = e.ID
		case 1:
			fleeing = e.ID
		case 0:
			patrol = e.ID
		case 3:
			victim = e.ID
		}
	}
	if archer == 0 || fleeing == 0 || patrol == 0 || victim == 0 {
		t.Fatal("missing units", initial)
	}
	tick := func(orders ...gameOrder) workerReply {
		t.Helper()
		reply, e := worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
		if e != nil {
			t.Fatal(e)
		}
		return reply
	}
	state = tick(
		gameOrder{Slot: 1, Command: 16, Entity: archer}, // Foreign issuer.
		gameOrder{Slot: 0, Command: 15, Entity: patrol, X: -1, Y: 20},
		gameOrder{Slot: 0, Command: 15, Entity: patrol, X: 12, Y: 20, Argument: victim},
		gameOrder{Slot: 1, Command: 15, Entity: victim, X: 12, Y: 20}, // Worker has no patrol card.
		gameOrder{Slot: 0, Command: 16, Entity: archer},
		gameOrder{Slot: 0, Command: 15, Entity: patrol, X: 12, Y: 20},
		gameOrder{Slot: 1, Command: 1, Entity: fleeing, X: 23, Y: 10},
	)
	if len(state.Accepted) != 7 {
		t.Fatal(state.Accepted)
	}
	for i, ok := range state.Accepted {
		if ok != (i >= 4) {
			t.Fatal("tactical command validation", state.Accepted)
		}
	}
	start := initial[archer].Motion
	seenDamage, seenBeyond, seenReturn := false, false, false
	var final map[uint32]entity
	for i := 0; i < 1800; i++ {
		final = decode(state)
		if final[archer].Motion != start {
			t.Fatal("Stand Ground moved toward fleeing enemy", i, start, final[archer])
		}
		if v, exists := final[victim]; !exists || v.HP < initial[victim].HP {
			seenDamage = true
		}
		if p, exists := final[patrol]; exists {
			if (p.Motion.X-16)/32 == 12 {
				seenBeyond = true
			}
			if seenBeyond && (p.Motion.X-16)/32 == 4 {
				seenReturn = true
			}
		}
		_, alive := final[victim]
		if seenDamage && !alive && seenReturn {
			break
		}
		state = tick()
	}
	if !seenDamage || !seenBeyond || !seenReturn {
		t.Fatal("Patrol failed combat/resumption/return", seenDamage, seenBeyond, seenReturn, final)
	}
	state = tick(gameOrder{Slot: 0, Command: 1, Entity: patrol, X: 3, Y: 24})
	if len(state.Accepted) != 1 || !state.Accepted[0] {
		t.Fatal("Move did not replace Patrol", state.Accepted)
	}
	for i := 0; i < 500; i++ {
		state = tick()
	}
	stopped := decode(state)[patrol].Motion
	if (stopped.X-16)/32 != 3 || (stopped.Y-16)/32 != 24 {
		t.Fatal("replacement Move endpoint", stopped)
	}
	for i := 0; i < 150; i++ {
		state = tick()
	}
	if decode(state)[patrol].Motion != stopped {
		t.Fatal("replaced Patrol resumed unexpectedly")
	}
}
