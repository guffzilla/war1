package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2RepairWorkStopAndSharedCredit(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, mode := range []string{"complete", "stop", "exhaust"} {
			t.Run(fmt.Sprintf("race%d-%s", race, mode), func(t *testing.T) {
				dir := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", dir)
				path := writeTransferFixture(t, dir, gameWarcraft2, "Repair work checkpoints")
				raw, err := os.ReadFile(path)
				if err != nil {
					t.Fatal(err)
				}
				var doc map[string]any
				if json.Unmarshal(raw, &doc) != nil {
					t.Fatal("fixture")
				}
				doc["units"] = []map[string]int{{"x": 21, "y": 13, "kind": 2, "owner": 0}, {"x": 21, "y": 14, "kind": 2, "owner": 0}, {"x": 11, "y": 13, "kind": 14, "owner": 0}, {"x": 12, "y": 12, "kind": 74, "owner": 0}, {"x": 26, "y": 26, "kind": 75, "owner": 1}}
				if mode == "exhaust" {
					for _, r := range doc["resources"].([]any) {
						r.(map[string]any)["gold"], r.(map[string]any)["lumber"] = 1, 1
					}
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
				ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
				defer cancel()
				worker, err := startWorker(ctx, exe, data, gameWarcraft2)
				if err != nil {
					t.Fatal(err)
				}
				defer worker.close()
				players := [8]player{{Occupied: true, Name: "Repair", Race: uint8(race), Team: 0}, {Occupied: true, Name: "Opponent", Race: 1, Team: 1}}
				state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
				if err != nil {
					t.Fatal(err)
				}
				type actor struct {
					ID          uint32
					Kind, Owner uint8
					Health      int `json:"hp"`
					Maximum     int `json:"max_hp"`
					Motion      struct{ State, Wait uint8 }
				}
				type view struct {
					Entities  []actor
					Resources struct{ Gold, Lumber int }
				}
				read := func() (map[uint32]actor, view) {
					t.Helper()
					var v view
					if json.Unmarshal(state.Views[0], &v) != nil {
						t.Fatal("view")
					}
					actors := map[uint32]actor{}
					for _, a := range v.Entities {
						actors[a.ID] = a
					}
					return actors, v
				}
				tick := func(snapshot bool, orders ...gameOrder) {
					t.Helper()
					state, err = worker.call(ctx, map[string]any{"op": "tick", "snapshot": snapshot, "orders": orders})
					if err != nil {
						t.Fatal(err)
					}
					if len(state.Accepted) != len(orders) {
						t.Fatal("missing acknowledgements")
					}
					for _, ok := range state.Accepted {
						if !ok {
							t.Fatal("rejected order", orders)
						}
					}
				}
				actors, bank := read()
				workers := []uint32{}
				var bomb, building uint32
				for _, a := range actors {
					if a.Owner != 0 {
						continue
					}
					switch a.Kind {
					case 2, 3:
						workers = append(workers, a.ID)
					case 14, 15:
						bomb = a.ID
					case 74, 75:
						building = a.ID
					}
				}
				if len(workers) != 2 || bomb == 0 || building == 0 {
					t.Fatal("actors missing")
				}
				tick(true, gameOrder{Slot: 0, Command: 17, Entity: bomb, Argument: building})
				damaged := 0
				for i := 0; i < 300; i++ {
					actors, _ = read()
					if a := actors[building]; a.Health > 0 && a.Health < a.Maximum {
						damaged = a.Health
						break
					}
					tick(true)
				}
				if damaged == 0 {
					t.Fatal("building was not damaged")
				}
				orders := []gameOrder{{Slot: 0, Command: 5, Entity: workers[0], Argument: building}}
				if mode != "stop" {
					orders = append(orders, gameOrder{Slot: 0, Command: 5, Entity: workers[1], Argument: building})
				}
				tick(true, orders...)
				if mode == "stop" {
					healed := false
					for i := 0; i < 1000; i++ {
						actors, _ = read()
						if actors[building].Health > damaged {
							healed = true
							break
						}
						tick(true)
					}
					if !healed {
						t.Fatal("repair never started")
					}
					hp := actors[building].Health
					tick(true, gameOrder{Slot: 0, Command: 3, Entity: workers[0]})
					actors, _ = read()
					if actors[workers[0]].Motion.State != 4 {
						t.Fatal("Stop interrupted repair before its checkpoint")
					}
					idleAfter := 0
					for i := 0; i < 100; i++ {
						tick(true)
						actors, _ = read()
						if idleAfter == 0 && actors[workers[0]].Motion.State == 2 {
							idleAfter = i + 2
						}
						if actors[building].Health != hp {
							t.Fatal("queued Stop allowed another heal", hp, actors[building])
						}
					}
					if actors[workers[0]].Motion.State != 2 {
						t.Fatal("worker did not stop at a repair checkpoint")
					}
					if idleAfter != 25 {
						t.Fatal("wrong normal-speed repair Stop checkpoint", idleAfter)
					}
					tick(true, orders...)
				}
				complete := false
				for i := 0; i < 5000; i++ {
					snapshot := i%5 == 0
					tick(snapshot)
					if !snapshot {
						continue
					}
					actors, v := read()
					a := actors[building]
					if a.Health < damaged || a.Health > a.Maximum {
						t.Fatal("repair health outside range", a)
					}
					if mode == "exhaust" {
						if a.Health > damaged+8 {
							t.Fatal("shared repair credit duplicated resources", a.Health, damaged)
						}
						if a.Health == damaged+8 && v.Resources.Gold == 0 && v.Resources.Lumber == 0 && actors[workers[0]].Motion.State == 2 && actors[workers[1]].Motion.State == 2 {
							complete = true
							break
						}
					} else if a.Health == a.Maximum {
						pulses := (a.Maximum - damaged + 3) / 4
						cost := pulses / 2
						if v.Resources.Gold != bank.Resources.Gold-cost || v.Resources.Lumber != bank.Resources.Lumber-cost {
							t.Fatal("incorrect shared repair cost", v.Resources, bank.Resources, pulses)
						}
						complete = true
						break
					}
				}
				if !complete {
					actors, v := read()
					t.Fatal("repair lifecycle incomplete", actors, v.Resources, damaged)
				}
			})
		}
	}
}
