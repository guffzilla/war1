package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

// The original dispatcher trace starts order 37 from a freshly initialized
// idle blacksmith. Research preflight was supplied in that isolated trace;
// this test also exercises the real server's admission and owner projection.
func TestRealWar2ResearchProductionCheckpoints(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		t.Run(fmt.Sprintf("race%d", race), func(t *testing.T) {
			dir := t.TempDir()
			t.Setenv("WCA_MAPS_DIR", dir)
			path := writeTransferFixture(t, dir, gameWarcraft2, "Research cadence")
			raw, err := os.ReadFile(path)
			if err != nil {
				t.Fatal(err)
			}
			var doc map[string]any
			if err = json.Unmarshal(raw, &doc); err != nil {
				t.Fatal(err)
			}
			doc["units"] = []map[string]int{{"x": 4, "y": 4, "kind": 74, "owner": 0}, {"x": 12, "y": 4, "kind": 82, "owner": 0}, {"x": 26, "y": 26, "kind": 75, "owner": 1}}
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
			players := [8]player{{Occupied: true, Name: "Researcher", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
			state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
			if err != nil {
				t.Fatal(err)
			}
			type entity struct {
				ID          uint32
				Kind, Owner uint8
				Research    struct {
					Active             bool
					Progress, Duration int
				}
			}
			read := func() []entity {
				t.Helper()
				var v struct{ Entities []entity }
				if err := json.Unmarshal(state.Views[0], &v); err != nil {
					t.Fatal(err)
				}
				return v.Entities
			}
			var id uint32
			for _, a := range read() {
				if a.Owner == 0 && a.Kind == uint8(82+race) {
					id = a.ID
				}
			}
			if id == 0 {
				t.Fatal("blacksmith missing")
			}
			order := gameOrder{Slot: 0, Entity: id, Command: 8, Argument: uint32(2 * race)}
			for update := 1; update <= 34; update++ {
				req := map[string]any{"op": "tick", "snapshot": true}
				if update == 1 {
					req["orders"] = []gameOrder{order}
				}
				state, err = worker.call(ctx, req)
				if err != nil {
					t.Fatal(err)
				}
				if update == 1 && (len(state.Accepted) != 1 || !state.Accepted[0]) {
					t.Fatal("research was rejected", state.Accepted)
				}
				found := false
				for _, a := range read() {
					if a.ID == id {
						found = true
						want := 0
						if update >= 14 {
							want = 1 + (update-14)/5
						}
						if !a.Research.Active || a.Research.Progress != want {
							t.Fatalf("update %d: research=%+v, expected active progress %d", update, a.Research, want)
						}
					}
				}
				if !found {
					t.Fatal("blacksmith disappeared")
				}
			}
		})
	}
}
