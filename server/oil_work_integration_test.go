package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2OilContainmentReturnAndSurrender(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, mode := range []int{0, 1, 2} {
			for _, reissued := range []bool{false, true} {
				for _, surrender := range []bool{false, true} {
					if mode == 0 && (reissued || surrender) {
						continue
					}
					t.Run(fmt.Sprintf("race%d-mode%d-reissued%t-surrender%t", race, mode, reissued, surrender), func(t *testing.T) {
						folder := t.TempDir()
						t.Setenv("WCA_MAPS_DIR", folder)
						path := writeTransferFixture(t, folder, gameWarcraft2, "Oil tanker lifecycle")
						raw, err := os.ReadFile(path)
						if err != nil {
							t.Fatal(err)
						}
						var doc map[string]any
						if json.Unmarshal(raw, &doc) != nil {
							t.Fatal("fixture")
						}
						units := []map[string]int{{"x": 10, "y": 12, "kind": 26, "owner": 0}, {"x": 12, "y": 12, "kind": 86, "owner": 0, "value": 10000}, {"x": 26, "y": 26, "kind": 73, "owner": 1}}
						if mode != 0 {
							depotKind := 72
							if mode == 2 {
								depotKind = 84
							}
							units = append(units, map[string]int{"x": 22, "y": 12, "kind": depotKind, "owner": 0})
						}
						doc["units"] = units
						flags := make([]uint16, 1024)
						for i := range flags {
							flags[i] = 0x40
						}
						doc["flags"] = flags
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
							var bank struct{ Resources struct{ Oil int } }
							if json.Unmarshal(state.ObserverView, &view) != nil || json.Unmarshal(state.Views[0], &bank) != nil {
								t.Fatal("view")
							}
							out := map[uint32]actor{}
							for _, a := range view.Entities {
								out[a.ID] = a
							}
							return out, bank.Resources.Oil
						}
						initial, gold := read()
						var peon, mine uint32
						for _, a := range initial {
							if a.Owner == 0 && (a.Kind == 26 || a.Kind == 27) {
								peon = a.ID
							}
							if a.Kind == 86 || a.Kind == 87 {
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
						reissuedIssued, sawEntry, deposited := false, false, false
						sourceSeen := false
						var sourceTick uint64
						delta := 100
						if mode == 2 {
							delta = 125
						}
						for i := 0; i < 1500; i++ {
							v, bank := read()
							a, present := v[peon]
							if !present && v[mine].Motion.Frame == 2 && !sourceSeen {
								sourceSeen = true
								sourceTick = state.Tick
								if surrender && !reissued {
									state, err = worker.call(ctx, map[string]any{"op": "tick", "surrenders": []int{0}, "snapshot": true})
									if err != nil || !state.Finished || state.TeamsAlive[0] || state.WinnerTeam != 1 {
										t.Fatal("surrender retained a contained tanker", err, state.TeamsAlive)
									}
									return
								}
							}
							if sourceSeen && present && a.Cargo&0x20 != 0 {
								if state.Tick-sourceTick < 150 {
									t.Fatal("oil source released too early", state.Tick-sourceTick)
								}
								if mode == 0 {
									if state.Tick-sourceTick != 150 {
										t.Fatal("missing-depot tanker exit timing", state.Tick-sourceTick)
									}
									x, y := (a.Motion.X-16)/32, (a.Motion.Y-16)/32
									if (x|y)&1 != 0 {
										t.Fatal("odd oil exit", a)
									}
									for j := 0; j < 100; j++ {
										tick()
									}
									final, oil := read()
									out, ok := final[peon]
									if !ok || out.Motion.X != a.Motion.X || out.Motion.Y != a.Motion.Y || out.Cargo&0x20 == 0 || oil != gold {
										t.Fatal("missing-depot tanker lost cargo or moved", out, oil)
									}
									tick(gameOrder{Slot: 0, Command: 10, Entity: peon})
									if len(state.Accepted) != 1 || state.Accepted[0] {
										t.Fatal("return accepted without a depot")
									}
									return
								}
							}
							if reissued && !reissuedIssued && present && a.Cargo&0x20 != 0 && a.Motion.State == 3 && a.Motion.EntryStage == 0 {
								tick(gameOrder{Slot: 0, Command: 3, Entity: peon}, gameOrder{Slot: 0, Command: 10, Entity: peon})
								if len(state.Accepted) != 2 || !state.Accepted[0] || !state.Accepted[1] {
									t.Fatal("reissued return rejected")
								}
								reissuedIssued = true
								continue
							}
							if present && a.Motion.EntryStage != 0 && a.Cargo&0x20 != 0 {
								sawEntry = true
								if bank != gold {
									t.Fatal("credit before depot entry completed")
								}
								if a.Motion.EntryStage == 2 && (a.EntryTile[0] < 22 || a.EntryTile[0] >= 25 || a.EntryTile[1] < 12 || a.EntryTile[1] >= 15) {
									t.Fatal("incorrect depot logical entry tile", a)
								}
							}
							if bank != gold {
								if bank != gold+delta || present || !sawEntry || reissued && !reissuedIssued || !state.TeamsAlive[0] || state.Finished || v[mine].Motion.Frame != 0 {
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
							if bank != gold+delta || !state.TeamsAlive[0] || state.Finished {
								t.Fatal("double credit or lost living worker")
							}
							if a, present := v[peon]; present {
								x, y := (a.Motion.X-16)/32, (a.Motion.Y-16)/32
								if state.Tick-insideTick != 150 || a.HP != initial[peon].HP || a.Cargo&0x20 != 0 || (x|y)&1 != 0 || x >= 22 && x < 25 && y >= 12 && y < 15 {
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
							if a, ok := v[peon]; !ok || a.Motion.X != outside.Motion.X || a.Motion.Y != outside.Motion.Y || bank != gold+delta {
								t.Fatal("exit hold moved early or recredited")
							}
						}
						{
							resumed := false
							for i := 0; i < 700; i++ {
								tick()
								v, bank := read()
								if bank != gold+delta {
									t.Fatal("second credit before source return")
								}
								if _, ok := v[peon]; !ok && v[mine].Motion.Frame == 2 {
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
}
