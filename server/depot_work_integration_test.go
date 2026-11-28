package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2DepotContainmentReturnAndSurrender(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, manual := range []bool{false, true} {
			for _, surrender := range []bool{false, true} {
				t.Run(fmt.Sprintf("race%d-manual%t-surrender%t", race, manual, surrender), func(t *testing.T) {
					folder := t.TempDir()
					t.Setenv("WCA_MAPS_DIR", folder)
					path := writeTransferFixture(t, folder, gameWarcraft2, "Depot worker lifecycle")
					raw, err := os.ReadFile(path)
					if err != nil {
						t.Fatal(err)
					}
					var doc map[string]any
					if json.Unmarshal(raw, &doc) != nil {
						t.Fatal("fixture")
					}
					doc["units"] = []map[string]int{{"x": 8, "y": 13, "kind": 2, "owner": 0}, {"x": 10, "y": 12, "kind": 92, "owner": 15, "value": 10000}, {"x": 2, "y": 12, "kind": 74, "owner": 0}, {"x": 26, "y": 26, "kind": 75, "owner": 1}}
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
					players := [8]player{{Occupied: true, Name: "Depositor", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
					state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
					if err != nil {
						t.Fatal(err)
					}
					type actor struct {
						ID                 uint32
						Kind, Owner, Cargo uint8
						HP                 int
						EntryTile          [2]int `json:"mine_entry_tile"`
						Motion             struct {
							X, Y         int
							State, Frame uint8
							EntryStage   uint8 `json:"mine_entry_stage"`
						}
					}
					read := func() (map[uint32]actor, int) {
						t.Helper()
						var view struct{ Entities []actor }
						var bank struct{ Resources struct{ Gold int } }
						if json.Unmarshal(state.ObserverView, &view) != nil || json.Unmarshal(state.Views[0], &bank) != nil {
							t.Fatal("view")
						}
						out := map[uint32]actor{}
						for _, a := range view.Entities {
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
						t.Fatal("actors")
					}
					tick := func(orders ...gameOrder) {
						t.Helper()
						state, err = worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
						if err != nil {
							t.Fatal(err)
						}
					}
					tick(gameOrder{Slot: 0, Command: 4, Entity: peon, Argument: mine})
					if len(state.Accepted) != 1 || !state.Accepted[0] {
						t.Fatal("harvest rejected")
					}
					manualIssued, sawEntry, deposited := false, false, false
					for i := 0; i < 1500; i++ {
						v, bank := read()
						a, present := v[peon]
						if manual && !manualIssued && present && a.Cargo&0xa0 == 0xa0 && a.Motion.State == 3 && a.Motion.EntryStage == 0 {
							tick(gameOrder{Slot: 0, Command: 3, Entity: peon}, gameOrder{Slot: 0, Command: 10, Entity: peon})
							if len(state.Accepted) != 2 || !state.Accepted[0] || !state.Accepted[1] {
								t.Fatal("manual return rejected")
							}
							manualIssued = true
							continue
						}
						if present && a.Motion.EntryStage != 0 && a.Cargo&0x20 != 0 {
							sawEntry = true
							if bank != gold {
								t.Fatal("credit before depot entry completed")
							}
							if a.Motion.EntryStage == 2 && (a.EntryTile[0] < 2 || a.EntryTile[0] >= 6 || a.EntryTile[1] < 12 || a.EntryTile[1] >= 16) {
								t.Fatal("incorrect depot logical entry tile", a)
							}
						}
						if bank != gold {
							if bank != gold+100 || present || !sawEntry || manual && !manualIssued || !state.TeamsAlive[0] || state.Finished || v[mine].Motion.Frame != 0 {
								t.Fatal("invalid depot credit/containment", bank, present, sawEntry, state.TeamsAlive)
							}
							deposited = true
							break
						}
						tick()
					}
					if !deposited {
						t.Fatal("worker never deposited")
					}
					insideTick := state.Tick
					tick(gameOrder{Slot: 0, Command: 3, Entity: peon})
					if len(state.Accepted) != 1 || state.Accepted[0] {
						t.Fatal("contained depositor accepted Stop")
					}
					if surrender {
						state, err = worker.call(ctx, map[string]any{"op": "tick", "surrenders": []int{0}, "snapshot": true})
						if err != nil || !state.Finished || state.TeamsAlive[0] || state.WinnerTeam != 1 {
							t.Fatal("surrender retained contained worker", err, state.TeamsAlive)
						}
						return
					}
					exited := false
					var outside actor
					for i := 0; i < 170; i++ {
						v, bank := read()
						if bank != gold+100 || !state.TeamsAlive[0] || state.Finished {
							t.Fatal("double credit or lost living worker")
						}
						if a, present := v[peon]; present {
							x, y := (a.Motion.X-16)/32, (a.Motion.Y-16)/32
							if state.Tick-insideTick != 150 || a.HP != initial[peon].HP || a.Cargo&0x20 != 0 || x >= 2 && x < 6 && y >= 12 && y < 16 {
								t.Fatal("invalid depot exit", state.Tick-insideTick, a)
							}
							outside, exited = a, true
							break
						}
						tick()
					}
					if !exited {
						t.Fatal("depositor did not exit")
					}
					for i := 0; i < 24; i++ {
						tick()
						v, bank := read()
						if a, ok := v[peon]; !ok || a.Motion.X != outside.Motion.X || a.Motion.Y != outside.Motion.Y || bank != gold+100 {
							t.Fatal("exit hold moved early or recredited")
						}
					}
					if manual {
						for i := 0; i < 100; i++ {
							tick()
						}
						v, bank := read()
						if a, ok := v[peon]; !ok || a.Motion.X != outside.Motion.X || a.Motion.Y != outside.Motion.Y || bank != gold+100 {
							t.Fatal("manual return resumed a harvest job")
						}
					} else {
						resumed := false
						for i := 0; i < 700; i++ {
							tick()
							v, bank := read()
							if bank != gold+100 {
								t.Fatal("second credit before source return")
							}
							if _, ok := v[peon]; !ok && v[mine].Motion.Frame == 1 {
								resumed = true
								break
							}
						}
						if !resumed {
							t.Fatal("automatic harvest did not resume")
						}
					}
				})
			}
		}
	}
}
