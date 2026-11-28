package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2GoldDepotDistanceAndManualReturn(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, manual := range []bool{false, true} {
			t.Run(fmt.Sprintf("race%d-manual%t", race, manual), func(t *testing.T) {
				folder := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", folder)
				path := writeTransferFixture(t, folder, gameWarcraft2, "Native depot distance detour")
				raw, err := os.ReadFile(path)
				if err != nil {
					t.Fatal(err)
				}
				var doc map[string]any
				if json.Unmarshal(raw, &doc) != nil {
					t.Fatal("fixture")
				}
				tiles, flags := make([]int, 1024), make([]int, 1024)
				for i := range flags {
					tiles[i], flags[i] = 80, 1
				}
				for y := 2; y <= 18; y++ {
					tiles[y*32+10], flags[y*32+10] = 16, 0x40
				}
				doc["tiles"], doc["flags"] = tiles, flags
				doc["units"] = []map[string]int{
					// Keep this footprint strictly farther from every mine
					// approach tile; equal native distances favor older creation.
					{"x": 2, "y": 0, "kind": 74, "owner": 0},
					{"x": 12, "y": 12, "kind": 74, "owner": 0},
					{"x": 26, "y": 26, "kind": 75, "owner": 1},
					{"x": 4, "y": 12, "kind": 2, "owner": 0},
					{"x": 7, "y": 12, "kind": 92, "owner": 15, "value": 10000},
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
				ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
				defer cancel()
				worker, err := startWorker(ctx, exe, data, gameWarcraft2)
				if err != nil {
					t.Fatal(err)
				}
				defer worker.close()
				players := [8]player{{Occupied: true, Name: "Harvest", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
				state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
				if err != nil {
					t.Fatal(err)
				}
				type actor struct {
					ID          uint32
					Kind, Owner uint8
					Cargo       uint8
					Motion      struct {
						X, Y  int
						State uint8
					}
				}
				read := func() (map[uint32]actor, int) {
					t.Helper()
					var v struct{ Entities []actor }
					var bank struct{ Resources struct{ Gold int } }
					if json.Unmarshal(state.ObserverView, &v) != nil || json.Unmarshal(state.Views[0], &bank) != nil {
						t.Fatal("view")
					}
					out := map[uint32]actor{}
					for _, a := range v.Entities {
						out[a.ID] = a
					}
					return out, bank.Resources.Gold
				}
				initial, gold := read()
				var peon, mine uint32
				for _, a := range initial {
					if a.Owner == 0 && (a.Kind == 2 || a.Kind == 3) {
						peon = a.ID
					}
					if a.Kind == 92 {
						mine = a.ID
					}
				}
				if peon == 0 || mine == 0 {
					t.Fatal("actors missing", initial)
				}
				tick := func(orders ...gameOrder) {
					t.Helper()
					state, err = worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
					if err != nil {
						t.Fatal(err)
					}
					for _, ok := range state.Accepted {
						if !ok {
							t.Fatal("order rejected", orders, state.Accepted)
						}
					}
				}
				tick(gameOrder{Slot: 0, Command: 4, Entity: peon, Argument: mine})
				crossed, deposited, returnedManually := false, false, false
				hiddenTicks, sawContained := 0, false
				for i := 0; i < 2500; i++ {
					v, bank := read()
					if bank > gold {
						if !crossed || bank != gold+100 {
							t.Fatal("delivery used the shorter A* route to the wrong depot", bank, gold, crossed, v)
						}
						deposited = true
						break
					}
					a, alive := v[peon]
					if !alive {
						hiddenTicks++
						sawContained = true
						if hiddenTicks > 200 || bank != gold || !state.TeamsAlive[0] {
							t.Fatal("contained worker lost its army, deposited remotely, or failed to emerge", hiddenTicks, bank, v)
						}
						tick()
						continue
					}
					hiddenTicks = 0
					if manual && !returnedManually && a.Cargo&0xa0 == 0xa0 && a.Motion.State == 3 {
						// Interrupt the outbound delivery, after the mine's work
						// phase, then explicitly return the preserved load.
						tick(gameOrder{Slot: 0, Command: 3, Entity: peon}, gameOrder{Slot: 0, Command: 10, Entity: peon})
						returnedManually = true
						continue
					}
					crossed = crossed || (a.Motion.X-16)/32 > 10

					tick()
				}
				if !deposited || !sawContained || manual && !returnedManually {
					v, bank := read()
					t.Fatal("native-selected delivery did not complete", deposited, returnedManually, bank, v)
				}
			})
		}
	}
}
