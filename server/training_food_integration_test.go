package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2TrainingFoodGateAndConcurrentProducts(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, full := range []bool{false, true} {
			t.Run(fmt.Sprintf("race%d-full%t", race, full), func(t *testing.T) {
				dir := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", dir)
				path := writeTransferFixture(t, dir, gameWarcraft2, "Training food")
				raw, err := os.ReadFile(path)
				if err != nil {
					t.Fatal(err)
				}
				var doc map[string]any
				if json.Unmarshal(raw, &doc) != nil {
					t.Fatal("fixture")
				}
				units := []map[string]int{{"x": 4, "y": 4, "kind": 74, "owner": 0}, {"x": 18, "y": 4, "kind": 74, "owner": 0}, {"x": 12, "y": 18, "kind": 58, "owner": 0}, {"x": 26, "y": 26, "kind": 75, "owner": 1}}
				count := 5
				if full {
					count = 6
				}
				for i := 0; i < count; i++ {
					units = append(units, map[string]int{"x": 2 + i*2, "y": 24, "kind": 0, "owner": 0})
				}
				doc["units"] = units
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
				players := [8]player{{Occupied: true, Name: "Trainer", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
				state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
				if err != nil {
					t.Fatal(err)
				}
				type actor struct {
					ID          uint32
					Kind, Owner uint8
					Motion      struct{ X, Y int }
					Training    struct {
						Active             bool
						Item               uint8
						Progress, Duration int
					}
				}
				type view struct {
					HasFood   bool `json:"has_food"`
					Food      struct{ Used, Capacity int }
					Resources struct{ Gold int }
					Entities  []actor
				}
				read := func() view {
					t.Helper()
					var v view
					if json.Unmarshal(state.Views[0], &v) != nil || !v.HasFood {
						t.Fatal("food view")
					}
					return v
				}
				initial := read()
				if initial.Food.Used != count || initial.Food.Capacity != 6 {
					t.Fatal("initial food", initial.Food)
				}
				var halls []uint32
				for _, a := range initial.Entities {
					if a.Owner == 0 && (a.Kind == 74 || a.Kind == 75) {
						halls = append(halls, a.ID)
					}
				}
				if len(halls) != 2 {
					t.Fatal("expected two producers", halls)
				}
				orders := []gameOrder{{Slot: 0, Entity: halls[0], Command: 7, Argument: uint32(2 + race)}, {Slot: 0, Entity: halls[1], Command: 7, Argument: uint32(2 + race)}}
				state, err = worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
				if err != nil {
					t.Fatal(err)
				}
				if len(state.Accepted) != 2 || state.Accepted[0] == full || state.Accepted[1] == full {
					t.Fatal("incorrect food admission", state.Accepted)
				}
				queued := read()
				if queued.Food != initial.Food {
					t.Fatal("queued training reserved food", queued.Food)
				}
				if full {
					if queued.Resources.Gold != initial.Resources.Gold {
						t.Fatal("rejected training charged gold")
					}
					return
				}
				if queued.Resources.Gold >= initial.Resources.Gold {
					t.Fatal("accepted training did not pay")
				}
				complete := false
				sawFullProgress := false
				for tick := 0; tick < 1000; tick++ {
					v := read()
					busy := false
					for _, a := range v.Entities {
						if a.ID == halls[0] || a.ID == halls[1] {
							busy = busy || a.Training.Active
							if a.Training.Active && a.Training.Duration > 0 && a.Training.Progress == a.Training.Duration {
								sawFullProgress = true
							}
						}
					}
					if !busy {
						if v.Food.Used != 7 || v.Food.Capacity != 6 || v.Resources.Gold != queued.Resources.Gold {
							t.Fatal("accepted concurrent completion changed food/cost", v.Food)
						}
						// Both halls have a clear west exit. Snapshot motion uses pixel centers.
						exits := map[[2]int]bool{{3*32 + 16, 4*32 + 16}: true, {17*32 + 16, 4*32 + 16}: true}
						for _, a := range v.Entities {
							if a.Owner == 0 && a.Kind == uint8(2+race) {
								delete(exits, [2]int{a.Motion.X, a.Motion.Y})
							}
						}
						if len(exits) != 0 {
							t.Fatalf("missing newly trained worker at expected exit(s): %v", exits)
						}
						complete = true
						break
					}
					state, err = worker.call(ctx, map[string]any{"op": "tick", "snapshot": true})
					if err != nil {
						t.Fatal(err)
					}
				}
				if !complete {
					t.Fatal("training did not complete")
				}
				if !sawFullProgress {
					t.Fatal("training did not remain active at full progress before completion")
				}
				bank := read().Resources.Gold
				state, err = worker.call(ctx, map[string]any{"op": "tick", "orders": orders[:1], "snapshot": true})
				if err != nil || len(state.Accepted) != 1 || state.Accepted[0] || read().Resources.Gold != bank {
					t.Fatal("over-capacity follow-up training accepted or charged", err, state.Accepted)
				}
			})
		}
	}
}
