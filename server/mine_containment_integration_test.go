package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2ContainedMinerRetainsArmyAndSurrenders(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, surrender := range []bool{false, true} {
			t.Run(fmt.Sprintf("race%d-surrender%t", race, surrender), func(t *testing.T) {
				folder := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", folder)
				path := writeTransferFixture(t, folder, gameWarcraft2, "Last army unit mining")
				raw, err := os.ReadFile(path)
				if err != nil {
					t.Fatal(err)
				}
				var doc map[string]any
				if json.Unmarshal(raw, &doc) != nil {
					t.Fatal("fixture")
				}
				doc["units"] = []map[string]int{{"x": 4, "y": 12, "kind": 2, "owner": 0}, {"x": 8, "y": 12, "kind": 92, "owner": 15, "value": 10000}, {"x": 26, "y": 26, "kind": 75, "owner": 1}}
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
				players := [8]player{{Occupied: true, Name: "Miner", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
				state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
				if err != nil {
					t.Fatal(err)
				}
				type actor struct {
					ID          uint32
					Kind, Owner uint8
					HP          int
					Cargo       uint8
					EntryTile   [2]int `json:"mine_entry_tile"`
					Motion      struct {
						X, Y       int
						Frame      uint8
						EntryStage uint8 `json:"mine_entry_stage"`
					}
				}
				read := func() (map[uint32]actor, int) {
					t.Helper()
					var v struct{ Entities []actor }
					var bank struct {
						Resources struct{ Gold int }
						Food      struct{ Used, Capacity int }
						HasFood   bool `json:"has_food"`
					}
					if json.Unmarshal(state.ObserverView, &v) != nil || json.Unmarshal(state.Views[0], &bank) != nil {
						t.Fatal("view")
					}
					if !bank.HasFood || bank.Food.Used != 1 || bank.Food.Capacity != 0 {
						t.Fatal("owner food changed while its living worker entered/worked/exited the mine", bank.Food)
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
					t.Fatal("actors missing")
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
				inside := false
				sawEntry := false
				testedEntryStop := false
				for i := 0; i < 150; i++ {
					v, bank := read()
					if a, present := v[peon]; present && a.Motion.EntryStage != 0 {
						sawEntry = true
						if a.Motion.EntryStage == 2 && (a.EntryTile[0] < 8 || a.EntryTile[0] >= 11 || a.EntryTile[1] < 12 || a.EntryTile[1] >= 15) {
							t.Fatal("entry snapshot lost its logical tile", a)
						}
						if a.Cargo&0x20 != 0 || v[mine].Motion.Frame != 0 || bank != gold || !state.TeamsAlive[0] {
							t.Fatal("entry reserved or hid before its animation checkpoint", a, v[mine])
						}
						if !testedEntryStop {
							tick(gameOrder{Slot: 0, Command: 3, Entity: peon})
							if len(state.Accepted) != 1 || state.Accepted[0] {
								t.Fatal("entry order accepted Stop")
							}
							testedEntryStop = true
							continue
						}
					}
					if _, present := v[peon]; !present {
						if state.Finished || !state.TeamsAlive[0] || bank != gold || v[mine].Motion.Frame != 1 {
							t.Fatal("contained worker lost army presence, credited gold or failed the busy frame", state.TeamsAlive, bank, v)
						}
						inside = true
						break
					}
					tick()
				}
				if !inside || !sawEntry || !testedEntryStop {
					t.Fatal("worker never entered the mine")
				}
				var own struct{ Entities []actor }
				if json.Unmarshal(state.Views[0], &own) != nil {
					t.Fatal("owner view")
				}
				for _, a := range own.Entities {
					if a.ID == peon {
						t.Fatal("contained worker is still an on-map owner entity")
					}
				}
				tick(gameOrder{Slot: 0, Command: 3, Entity: peon})
				if len(state.Accepted) != 1 || state.Accepted[0] {
					t.Fatal("hidden worker remained directly commandable", state.Accepted)
				}
				if surrender {
					state, err = worker.call(ctx, map[string]any{"op": "tick", "surrenders": []int{0}, "snapshot": true})
					if err != nil || !state.Finished || state.TeamsAlive[0] || state.WinnerTeam != 1 {
						t.Fatal("surrender left a living hidden miner", err, state.Finished, state.TeamsAlive, state.WinnerTeam)
					}
					var surrendered struct {
						Food    struct{ Used, Capacity int }
						HasFood bool `json:"has_food"`
					}
					if json.Unmarshal(state.Views[0], &surrendered) != nil || !surrendered.HasFood || surrendered.Food.Used != 0 || surrendered.Food.Capacity != 0 {
						t.Fatal("surrender retained food for a dead hidden miner", surrendered.Food)
					}
					return
				}
				exited := false
				for i := 0; i < 180; i++ {
					v, bank := read()
					if state.Finished || !state.TeamsAlive[0] || bank != gold {
						t.Fatal("contained last army unit was treated as dead or deposited remotely", state.TeamsAlive, bank)
					}
					if a, present := v[peon]; present {
						x, y := (a.Motion.X-16)/32, (a.Motion.Y-16)/32
						if a.HP != initial[peon].HP || a.Cargo&0xa0 != 0xa0 || x >= 8 && x < 11 && y >= 12 && y < 15 || v[mine].Motion.Frame != 0 {
							t.Fatal("invalid mine exit or lost cargo", a, v[mine])
						}
						exited = true
						break
					}
					tick()
				}
				if !exited {
					t.Fatal("contained worker did not emerge")
				}
				tick(gameOrder{Slot: 0, Command: 3, Entity: peon})
				if len(state.Accepted) != 1 || !state.Accepted[0] {
					t.Fatal("emerged worker remained uncommandable")
				}
			})
		}
	}
}
