package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2AttackMoveThroughEnemyBlockedCorridor(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		t.Run(fmt.Sprintf("race%d", race), func(t *testing.T) {
			folder := t.TempDir()
			t.Setenv("WCA_MAPS_DIR", folder)
			path := writeTransferFixture(t, folder, gameWarcraft2, "Enemy-blocked attack-move corridor")
			raw, err := os.ReadFile(path)
			if err != nil {
				t.Fatal(err)
			}
			var doc map[string]any
			if json.Unmarshal(raw, &doc) != nil {
				t.Fatal("fixture")
			}
			tiles, flags := make([]int, 64*64), make([]int, 64*64)
			for y := 0; y < 64; y++ {
				for x := 0; x < 64; x++ {
					i := y*64 + x
					tiles[i], flags[i] = 16, 0x40
					if y == 16 || x < 7 && y < 7 || x >= 57 && y >= 57 {
						tiles[i], flags[i] = 80, 1
					}
				}
			}
			doc["width"], doc["height"], doc["tiles"], doc["flags"] = 64, 64, tiles, flags
			doc["units"] = []map[string]int{{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 58, "y": 58, "kind": 75, "owner": 1}, {"x": 4, "y": 16, "kind": 0, "owner": 0}, {"x": 16, "y": 16, "kind": 2, "owner": 1}, {"x": 40, "y": 16, "kind": 2, "owner": 1}}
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
			ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
			defer cancel()
			worker, err := startWorker(ctx, exe, data, gameWarcraft2)
			if err != nil {
				t.Fatal(err)
			}
			defer worker.close()
			players := [8]player{{Occupied: true, Name: "Advance", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Blockers", Team: 1, Race: uint8(1 - race)}}
			state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
			if err != nil {
				t.Fatal(err)
			}
			type actor struct {
				ID          uint32
				Kind, Owner uint8
				Motion      struct {
					X, Y  int
					State uint8
				}
			}
			read := func() map[uint32]actor {
				t.Helper()
				var v struct{ Entities []actor }
				if json.Unmarshal(state.ObserverView, &v) != nil {
					t.Fatal("view")
				}
				out := map[uint32]actor{}
				for _, a := range v.Entities {
					out[a.ID] = a
				}
				return out
			}
			var mover uint32
			var enemies []uint32
			for _, a := range read() {
				if a.Owner == 0 && (a.Kind == 0 || a.Kind == 1) {
					mover = a.ID
				}
				if a.Owner == 1 && (a.Kind == 2 || a.Kind == 3) {
					enemies = append(enemies, a.ID)
				}
			}
			if mover == 0 || len(enemies) != 2 {
				t.Fatal("actors missing")
			}
			tick := func(snapshot bool, orders ...gameOrder) {
				t.Helper()
				next, e := worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": snapshot})
				if e != nil {
					t.Fatal(e)
				}
				if snapshot {
					state = next
				}
			}
			tick(true, gameOrder{Slot: 0, Command: 2, Entity: mover, X: 58, Y: 16})
			if len(state.Accepted) != 1 || !state.Accepted[0] {
				t.Fatal("attack-move rejected because enemies occupy its only route", state.Accepted)
			}
			arrived := false
			for i := 0; i < 7000; i++ {
				if i%8 == 0 {
					actors := read()
					a, live := actors[mover]
					if !live {
						t.Fatal("attacker lost")
					}
					_, first := actors[enemies[0]]
					_, second := actors[enemies[1]]
					if (a.Motion.X-16)/32 == 58 && (a.Motion.Y-16)/32 == 16 && a.Motion.State == 2 && !first && !second {
						arrived = true
						break
					}
				}
				tick((i+1)%8 == 0)
			}
			if !arrived {
				t.Fatal("attack-move did not fight, refill and resume to its goal", read())
			}
			stationary := read()[mover].Motion
			for i := 0; i < 60; i++ {
				tick(i == 59)
			}
			if read()[mover].Motion != stationary {
				t.Fatal("finished attack-move restarted")
			}
		})
	}
}
