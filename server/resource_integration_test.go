package main

import (
	"context"
	"encoding/json"
	"os"
	"testing"
	"time"
)

func TestRealWar2OnlineResourcePresets(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed Warcraft II worker/data variables")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	probe, err := startWorker(ctx, exe, data, gameWarcraft2)
	if err != nil {
		t.Fatal(err)
	}
	info, err := probe.call(ctx, map[string]string{"op": "info"})
	probe.close()
	if err != nil {
		t.Fatal(err)
	}
	var chosen workerMap
	found := false
	for _, m := range info.Maps {
		a, b := 0, 0
		for _, ok := range m.Slots {
			if ok {
				a++
			}
		}
		for _, ok := range m.StartSlots {
			if ok {
				b++
			}
		}
		if a >= 2 && b >= 2 {
			chosen = m
			found = true
			break
		}
	}
	if !found {
		t.Fatal("no map supporting both starting armies")
	}
	type stock struct{ Gold, Lumber, Oil int }
	presets := map[int]stock{2: {2100, 1100, 1000}, 3: {5000, 2000, 2000}, 4: {10000, 5000, 5000}}
	var randomStock stock
	for army := 0; army <= 1; army++ {
		for resource := 0; resource <= 4; resource++ {
			var players [8]player
			count := 0
			for slot, ok := range chosen.slotsForArmy(uint8(army)) {
				if ok {
					players[slot] = player{Occupied: true, Name: "Test", Race: chosen.Races[slot], Team: uint8(count)}
					count++
					if count == 2 {
						break
					}
				}
			}
			worker, err := startWorker(ctx, exe, data, gameWarcraft2)
			if err != nil {
				t.Fatal(err)
			}
			started, err := worker.call(ctx, map[string]any{"op": "start", "map_id": chosen.ID, "map_index": chosen.Index, "players": players, "speed": 5, "army": army, "resources": resource, "seed": 1})
			worker.close()
			if err != nil {
				t.Fatalf("army=%d resources=%d: %v", army, resource, err)
			}
			if len(started.Views) != 2 {
				t.Fatal("missing player views")
			}
			for _, raw := range started.Views {
				var view struct{ Resources stock }
				if err := json.Unmarshal(raw, &view); err != nil {
					t.Fatal(err)
				}
				if want, ok := presets[resource]; ok && view.Resources != want {
					t.Fatalf("army=%d resources=%d: got %+v want %+v", army, resource, view.Resources, want)
				}
				if resource == 1 {
					valid := false
					for _, preset := range presets {
						valid = valid || view.Resources == preset
					}
					if !valid {
						t.Fatal("invalid random preset", view.Resources)
					}
					if randomStock == (stock{}) {
						randomStock = view.Resources
					}
					if randomStock != view.Resources {
						t.Fatal("seeded random preset differed by player or army")
					}
				}
				if resource == 0 && army == 1 && (view.Resources.Gold < 2100 || view.Resources.Lumber < 1100 || view.Resources.Oil < 1000) {
					t.Fatal("one-worker minimums missing", view.Resources)
				}
			}
		}
	}
}
