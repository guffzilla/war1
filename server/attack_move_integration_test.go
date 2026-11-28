package main

import (
	"context"
	"encoding/json"
	"os"
	"testing"
	"time"
)

func TestRealWar2AttackMoveFightsResumesAndStopsAtDestination(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	folder := t.TempDir()
	t.Setenv("WCA_MAPS_DIR", folder)
	path := writeTransferFixture(t, folder, gameWarcraft2, "Attack-move fixture")
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var doc map[string]any
	if json.Unmarshal(raw, &doc) != nil {
		t.Fatal("fixture")
	}
	// Keep the two targets on the tested route. In an open field a worker's
	// native random flee can lead a chase far enough away that the resume leg
	// never passes within acquisition range of the second worker.
	tiles, flags := make([]int, 32*32), make([]int, 32*32)
	for y := 0; y < 32; y++ {
		for x := 0; x < 32; x++ {
			i := y*32 + x
			tiles[i], flags[i] = 16, 0x40
			if y >= 11 && y <= 13 || x < 7 && (y < 7 || y >= 24) {
				tiles[i], flags[i] = 80, 1
			}
		}
	}
	doc["tiles"], doc["flags"] = tiles, flags
	doc["units"] = []map[string]int{
		{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 2, "y": 26, "kind": 75, "owner": 1},
		{"x": 4, "y": 12, "kind": 0, "owner": 0}, {"x": 8, "y": 12, "kind": 3, "owner": 1}, {"x": 16, "y": 12, "kind": 3, "owner": 1},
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
	players := [8]player{{Occupied: true, Name: "Advance", Team: 0}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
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
	initial := decode(state)
	var attacker, building, first, second uint32
	for _, e := range initial {
		if e.Kind == 0 {
			attacker = e.ID
		}
		if e.Kind == 74 {
			building = e.ID
		}
		if e.Kind == 3 && e.Motion.X == 8*32+16 {
			first = e.ID
		}
		if e.Kind == 3 && e.Motion.X == 16*32+16 {
			second = e.ID
		}
	}
	if attacker == 0 || building == 0 || first == 0 || second == 0 {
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
		gameOrder{Slot: 1, Command: 2, Entity: attacker, X: 24, Y: 12},
		gameOrder{Slot: 0, Command: 2, Entity: building, X: 24, Y: 12},
		gameOrder{Slot: 0, Command: 2, Entity: attacker, X: -1, Y: 12},
		gameOrder{Slot: 0, Command: 2, Entity: attacker, X: 24, Y: 12, Argument: 999999},
		gameOrder{Slot: 0, Command: 2, Entity: attacker, X: 24, Y: 12, Argument: second}, // Explicit hidden entity cannot become a coordinate intention.
		gameOrder{Slot: 0, Command: 2, Entity: first, X: 24, Y: 12},                      // A worker still requires its owner as issuer.
		gameOrder{Slot: 0, Command: 1, Entity: attacker, X: 24, Y: 12},
	)
	if len(state.Accepted) != 7 {
		t.Fatal(state.Accepted)
	}
	for i, ok := range state.Accepted {
		if ok != (i == 6) {
			t.Fatal("attack-move validation", state.Accepted)
		}
	}
	for i := 0; i < 60; i++ {
		v := decode(state)
		if v[first].HP != initial[first].HP || v[second].HP != initial[second].HP {
			t.Fatal("ordinary Move acquired an enemy", i, v)
		}
		state = tick()
	}
	if decode(state)[attacker].Motion == initial[attacker].Motion {
		t.Fatal("Move did not advance")
	}
	state = tick(gameOrder{Slot: 0, Command: 2, Entity: attacker, X: 24, Y: 12})
	if len(state.Accepted) != 1 || !state.Accepted[0] {
		t.Fatal("empty-terrain Attack rejected", state.Accepted)
	}
	firstDead, secondDead, arrived := false, false, false
	var final map[uint32]entity
	for i := 0; i < 2400; i++ {
		final = decode(state)
		_, firstAlive := final[first]
		_, secondAlive := final[second]
		firstDead = firstDead || !firstAlive
		secondDead = secondDead || !secondAlive
		p, alive := final[attacker]
		if !alive {
			t.Fatal("attacker lost", final)
		}
		arrived = (p.Motion.X-16)/32 == 24 && (p.Motion.Y-16)/32 == 12
		if firstDead && secondDead && arrived {
			break
		}
		state = tick()
	}
	if !firstDead || !secondDead || !arrived {
		t.Fatal("attack-move did not fight/resume/arrive", firstDead, secondDead, arrived, final)
	}
	// Completion is a single leg. It must not turn into a perpetual patrol.
	for i := 0; i < 20; i++ {
		state = tick()
	}
	stationary := decode(state)[attacker].Motion
	for i := 0; i < 150; i++ {
		state = tick()
	}
	if decode(state)[attacker].Motion != stationary {
		t.Fatal("attack-move resumed after completion")
	}
	state = tick(gameOrder{Slot: 0, Command: 2, Entity: attacker, X: 3, Y: 12})
	if !state.Accepted[0] {
		t.Fatal("second attack-move rejected")
	}
	for i := 0; i < 15; i++ {
		state = tick()
	}
	state = tick(gameOrder{Slot: 0, Command: 3, Entity: attacker})
	if !state.Accepted[0] {
		t.Fatal("Stop rejected")
	}
	stationary = decode(state)[attacker].Motion
	for i := 0; i < 150; i++ {
		state = tick()
	}
	if decode(state)[attacker].Motion != stationary {
		t.Fatal("Stop did not cancel remembered destination")
	}
}
