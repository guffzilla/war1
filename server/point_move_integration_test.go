package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2GroundPointMovesRefillCachesAndStop(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, baseKind := range []int{0, 2} {
			t.Run(fmt.Sprintf("race%d-kind%d", race, baseKind), func(t *testing.T) {
				folder := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", folder)
				path := writeTransferFixture(t, folder, gameWarcraft2, "Ground point cache refill")
				raw, err := os.ReadFile(path)
				if err != nil {
					t.Fatal(err)
				}
				var doc map[string]any
				if json.Unmarshal(raw, &doc) != nil {
					t.Fatal("fixture")
				}
				tiles, flags := make([]int, 128*128), make([]int, 128*128)
				for y := 0; y < 128; y++ {
					for x := 0; x < 128; x++ {
						i := y*128 + x
						tiles[i], flags[i] = 80, 1
						if x >= 64 && x < 68 && y >= 8 && y < 24 {
							tiles[i], flags[i] = 16, 0x40
						}
					}
				}
				doc["width"], doc["height"], doc["tiles"], doc["flags"] = 128, 128, tiles, flags
				doc["units"] = []map[string]int{{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 122, "y": 122, "kind": 75, "owner": 1}, {"x": 4, "y": 16, "kind": baseKind, "owner": 0}}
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
				players := [8]player{{Occupied: true, Name: "Mover", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Opponent", Team: 1, Race: uint8(1 - race)}}
				state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
				if err != nil {
					t.Fatal(err)
				}
				type actor struct {
					ID     uint32
					Kind   int
					Motion struct {
						X, Y       int
						GroundStep bool `json:"ground_step"`
						GroundX    int  `json:"ground_x"`
						GroundY    int  `json:"ground_y"`
					}
				}
				read := func() actor {
					t.Helper()
					var v struct{ Entities []actor }
					if json.Unmarshal(state.Views[0], &v) != nil {
						t.Fatal("view")
					}
					for _, a := range v.Entities {
						if a.Kind == baseKind || a.Kind == baseKind+1 {
							return a
						}
					}
					t.Fatal("mover missing")
					return actor{}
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
				issue := func(command uint8, x, y int32) {
					t.Helper()
					tick(true, gameOrder{Slot: 0, Command: command, Entity: read().ID, X: x, Y: y})
					if len(state.Accepted) != 1 || !state.Accepted[0] {
						t.Fatal("order rejected", command, state.Accepted)
					}
				}
				issue(1, 110, 16)
				detour, arrived := false, false
				for i := 0; i < 6000; i++ {
					if i%16 == 0 {
						a := read()
						x, y := (a.Motion.X-16)/32, (a.Motion.Y-16)/32
						if x >= 54 && y != 16 {
							detour = true
						}
						if x == 110 && y == 16 {
							arrived = true
							break
						}
					}
					tick((i+1)%16 == 0)
				}
				if !arrived || !detour {
					t.Fatal("ground route stopped at a cache boundary or missed the detour", read(), arrived, detour)
				}
				issue(1, 4, 16)
				for i := 0; i < 40; i++ {
					tick(i == 39)
				}
				if (read().Motion.X-16)/32 >= 110 {
					t.Fatal("replacement Move did not start")
				}
				// Stop completes the step already admitted by the dispatcher.
				step := read().Motion
				if !step.GroundStep {
					t.Fatal("expected an in-flight step for Stop", step)
				}
				issue(3, 0, 0)
				for i := 0; i < 60; i++ {
					tick(i == 59)
				}
				stopped := read().Motion
				if stopped.GroundStep || stopped.X != step.GroundX*32+16 || stopped.Y != step.GroundY*32+16 {
					t.Fatal("Stop failed to settle on the reserved tile", step, stopped)
				}
			})
		}
	}
}
