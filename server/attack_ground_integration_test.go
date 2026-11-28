package main

import (
	"context"
	"encoding/json"
	"os"
	"testing"
	"time"
)

func TestRealWar2GroundAttackFiresWithoutEntityAndDamagesArea(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	folder := t.TempDir()
	t.Setenv("WCA_MAPS_DIR", folder)
	path := writeTransferFixture(t, folder, gameWarcraft2, "Ground attack fixture")
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var doc map[string]any
	if json.Unmarshal(raw, &doc) != nil {
		t.Fatal("fixture")
	}
	// Non-acquiring worker victims isolate splash from ordinary idle combat.
	doc["units"] = []map[string]int{{"x": 4, "y": 4, "kind": 74, "owner": 0}, {"x": 24, "y": 24, "kind": 75, "owner": 1}, {"x": 10, "y": 10, "kind": 4, "owner": 0}, {"x": 14, "y": 10, "kind": 3, "owner": 1}, {"x": 14, "y": 11, "kind": 2, "owner": 0}, {"x": 8, "y": 10, "kind": 2, "owner": 0}}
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
	players := [8]player{{Occupied: true, Name: "Siege", Team: 0}, {Occupied: true, Name: "Enemy", Team: 1, Race: 1}}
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
	type view struct {
		Slot        int
		Entities    []entity
		Projectiles []struct {
			Active, Ground bool
			Target         int
		}
	}
	decode := func(reply workerReply) view {
		t.Helper()
		var out view
		if json.Unmarshal(reply.ObserverView, &out) != nil {
			t.Fatal("observer view")
		}
		return out
	}
	initial := decode(state)
	var siege, workerID, enemyID, allyID uint32
	var enemyHP, allyHP int
	for _, e := range initial.Entities {
		if e.Kind == 4 {
			siege = e.ID
		}
		if e.Kind == 2 && e.Motion.X == 8*32+16 {
			workerID = e.ID
		}
		if e.Kind == 3 && e.Owner == 1 {
			enemyID = e.ID
			enemyHP = e.HP
		}
		if e.Kind == 2 && e.Motion.X == 14*32+16 {
			allyID = e.ID
			allyHP = e.HP
		}
	}
	if siege == 0 || workerID == 0 || enemyID == 0 || allyID == 0 {
		t.Fatal("missing fixture units", initial)
	}
	tick := func(orders []gameOrder) workerReply {
		t.Helper()
		reply, e := worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
		if e != nil {
			t.Fatal(e)
		}
		return reply
	}
	state = tick([]gameOrder{{Slot: 1, Command: 14, Entity: siege, X: 14, Y: 10}, {Slot: 0, Command: 14, Entity: workerID, X: 14, Y: 10}, {Slot: 0, Command: 14, Entity: siege, X: -1, Y: 10}, {Slot: 0, Command: 14, Entity: siege, X: 14, Y: 10, Argument: enemyID}, {Slot: 0, Command: 14, Entity: siege, X: 14, Y: 10}})
	if len(state.Accepted) != 5 || state.Accepted[0] || state.Accepted[1] || state.Accepted[2] || state.Accepted[3] || !state.Accepted[4] {
		t.Fatal("ownership/kind/coordinate-only admission", state.Accepted)
	}
	groundSeen, enemyHit, allyHit := false, false, false
	for i := 0; i < 900; i++ {
		current := decode(state)
		hp := map[uint32]int{}
		for _, e := range current.Entities {
			hp[e.ID] = e.HP
		}
		for _, shot := range current.Projectiles {
			if shot.Active && shot.Ground && shot.Target == -1 {
				groundSeen = true
			}
		}
		enemyHit = hp[enemyID] < enemyHP
		allyHit = hp[allyID] < allyHP
		if groundSeen && enemyHit && allyHit {
			break
		}
		state = tick(nil)
	}
	if !groundSeen || !enemyHit || !allyHit {
		t.Fatal("coordinate projectile or splash was lost", groundSeen, enemyHit, allyHit)
	}
	state = tick([]gameOrder{{Slot: 0, Command: 3, Entity: siege}})
	if len(state.Accepted) != 1 || !state.Accepted[0] {
		t.Fatal("Stop did not cancel firing", state.Accepted)
	}
}
