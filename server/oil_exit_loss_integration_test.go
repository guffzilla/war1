package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2OilExitHoldSurvivesDepotDestruction(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, reissued := range []bool{false, true} {
			for _, replacement := range []bool{false, true} {
				t.Run(fmt.Sprintf("race%d-reissued%t-replacement%t", race, reissued, replacement), func(t *testing.T) {
					folder := t.TempDir()
					t.Setenv("WCA_MAPS_DIR", folder)
					path := writeTransferFixture(t, folder, gameWarcraft2, "Oil exit-hold target loss")
					raw, err := os.ReadFile(path)
					if err != nil {
						t.Fatal(err)
					}
					var doc map[string]any
					if json.Unmarshal(raw, &doc) != nil {
						t.Fatal("fixture")
					}
					tiles, flags := make([]int, 4096), make([]int, 4096)
					for i := range flags {
						tiles[i], flags[i] = 16, 0x40
					}
					units := []map[string]int{{"x": 10, "y": 12, "kind": 26, "owner": 0}, {"x": 12, "y": 12, "kind": 86, "owner": 0, "value": 10000}, {"x": 44, "y": 12, "kind": 72, "owner": 0}, {"x": 58, "y": 58, "kind": 73, "owner": 1}}
					if replacement {
						units = append(units, map[string]int{"x": 44, "y": 48, "kind": 84, "owner": 0})
					}
					for _, p := range [][2]int{{43, 12}, {47, 13}, {45, 15}} {
						units = append(units, map[string]int{"x": p[0], "y": p[1], "kind": 14, "owner": 0})
						tiles[p[1]*64+p[0]], flags[p[1]*64+p[0]] = 80, 1
					}
					doc["width"], doc["height"], doc["tiles"], doc["flags"], doc["units"] = 64, 64, tiles, flags, units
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
					players := [8]player{{Occupied: true, Name: "Tanker", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
					state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
					if err != nil {
						t.Fatal(err)
					}
					type actor struct {
						ID                 uint32
						Kind, Owner, Cargo uint8
						HP                 int
						Motion             struct {
							X, Y  int
							State uint8
							Hold  uint8 `json:"tanker_hold"`
						}
					}
					read := func() (map[uint32]actor, int) {
						t.Helper()
						var view struct{ Entities []actor }
						var bank struct{ Resources struct{ Oil int } }
						if json.Unmarshal(state.ObserverView, &view) != nil || json.Unmarshal(state.Views[0], &bank) != nil {
							t.Fatal("view")
						}
						v := map[uint32]actor{}
						for _, a := range view.Entities {
							v[a.ID] = a
						}
						return v, bank.Resources.Oil
					}
					tick := func(orders ...gameOrder) {
						t.Helper()
						state, err = worker.call(ctx, map[string]any{"op": "tick", "snapshot": true, "orders": orders})
						if err != nil {
							t.Fatal(err)
						}
						for _, ok := range state.Accepted {
							if !ok {
								t.Fatal("order rejected", orders, state.Accepted)
							}
						}
					}
					initial, oil := read()
					var tanker, platform, depot uint32
					var sappers []uint32
					for _, a := range initial {
						if a.Owner != 0 {
							continue
						}
						switch a.Kind {
						case 26, 27:
							tanker = a.ID
						case 86, 87:
							platform = a.ID
						case 72, 73:
							depot = a.ID
						case 14, 15:
							sappers = append(sappers, a.ID)
						}
					}
					if tanker == 0 || platform == 0 || depot == 0 || len(sappers) != 3 {
						t.Fatal("actors", tanker, platform, depot, sappers)
					}
					tick(gameOrder{Slot: 0, Command: 4, Entity: tanker, Argument: platform})
					issued, dead, delivered := false, false, false
					for i := 0; i < 2500; i++ {
						v, bank := read()
						a, present := v[tanker]
						if _, ok := v[depot]; !ok {
							if !dead && (!present || a.Motion.Hold == 0) {
								t.Fatal("depot was not destroyed during the exit hold", a)
							}
							dead = true
						}
						if bank != oil {
							if !replacement || bank != oil+125 || !dead || !issued {
								t.Fatal("remote/early/incorrect oil credit", bank, dead, issued)
							}
							delivered = true
							break
						}
						if !issued && present && a.Cargo&0x20 != 0 && a.Motion.Hold == 25 {
							if reissued {
								tick(gameOrder{Slot: 0, Command: 3, Entity: tanker}, gameOrder{Slot: 0, Command: 10, Entity: tanker})
							}
							orders := []gameOrder{}
							for _, id := range sappers {
								orders = append(orders, gameOrder{Slot: 0, Command: 17, Entity: id, Argument: depot, X: 44, Y: 12})
							}
							tick(orders...)
							issued = true
						}
						if dead && !replacement && present && a.Cargo&0x20 != 0 && a.Motion.State != 3 {
							for j := 0; j < 100; j++ {
								tick()
							}
							final, bank := read()
							b, ok := final[tanker]
							if !ok || b.HP != initial[tanker].HP || b.Cargo&0x20 == 0 || b.Motion.X != a.Motion.X || b.Motion.Y != a.Motion.Y || bank != oil {
								t.Fatal("loaded idle lost cargo/HP or moved", a, b, bank)
							}
							return
						}
						tick()
					}
					if !dead || !delivered {
						v, bank := read()
						t.Fatal("depot-loss cycle incomplete", issued, dead, delivered, v[tanker], v[depot], bank)
					}
				})
			}
		}
	}
}
