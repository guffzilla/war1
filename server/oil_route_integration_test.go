package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2OilLongRoutesAndUnreachableLegs(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, blocked := range []string{"none", "source", "delivery"} {
			t.Run(fmt.Sprintf("race%d-blocked%s", race, blocked), func(t *testing.T) {
				folder := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", folder)
				path := writeTransferFixture(t, folder, gameWarcraft2, "Tanker cache voyage")
				raw, err := os.ReadFile(path)
				if err != nil {
					t.Fatal(err)
				}
				var doc map[string]any
				if json.Unmarshal(raw, &doc) != nil {
					t.Fatal("fixture")
				}
				size := 64
				if os.Getenv("WCA_OIL_ROUTE_LARGE_MAP") == "1" {
					size = 128
				}
				tiles, flags := make([]int, size*size), make([]int, size*size)
				for y := 0; y < size; y++ {
					for x := 0; x < size; x++ {
						i := y*size + x
						tiles[i], flags[i] = 16, 0x40
						if blocked == "source" && (x == 20 || x == 21) || blocked == "delivery" && (y == size/2 || y == size/2+1) {
							tiles[i], flags[i] = 80, 1
						}
					}
				}
				doc["width"], doc["height"], doc["tiles"], doc["flags"] = size, size, tiles, flags
				doc["units"] = []map[string]int{
					{"x": 4, "y": 8, "kind": 26, "owner": 0},
					{"x": size - 10, "y": 8, "kind": 86, "owner": 0, "value": 10000},
					{"x": 8, "y": size - 10, "kind": 84, "owner": 0},
					{"x": size - 4, "y": size - 4, "kind": 73, "owner": 1},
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
						Frame uint8
					}
				}
				read := func() (map[uint32]actor, int) {
					t.Helper()
					var view struct{ Entities []actor }
					var bank struct{ Resources struct{ Oil int } }
					if json.Unmarshal(state.ObserverView, &view) != nil || json.Unmarshal(state.Views[0], &bank) != nil {
						t.Fatal("view")
					}
					actors := map[uint32]actor{}
					for _, a := range view.Entities {
						actors[a.ID] = a
					}
					return actors, bank.Resources.Oil
				}
				initial, oil := read()
				var tanker, platform uint32
				for _, a := range initial {
					if a.Owner == 0 && (a.Kind == 26 || a.Kind == 27) {
						tanker = a.ID
					}
					if a.Kind == 86 || a.Kind == 87 {
						platform = a.ID
					}
				}
				if tanker == 0 || platform == 0 {
					t.Fatal("actors")
				}
				state, err = worker.call(ctx, map[string]any{"op": "tick", "snapshot": true, "orders": []gameOrder{{Slot: 0, Command: 4, Entity: tanker, Argument: platform}}})
				if err != nil || len(state.Accepted) != 1 || !state.Accepted[0] {
					t.Fatal("harvest rejected", err, state.Accepted)
				}
				loaded, delivered, returned, contained := false, false, false, false
				var firstLoadTick, firstDeliveryTick uint64
				limit := 4500
				if blocked == "source" {
					limit = 700
				}
				if blocked == "delivery" {
					limit = 2200
				}
				if size == 128 {
					limit *= 2
				}
				for i := 0; i < limit; i++ {
					if i%8 == 0 {
						v, bank := read()
						a, present := v[tanker]
						if !present && v[platform].Motion.Frame == 2 {
							if blocked == "source" {
								t.Fatal("remote source entry")
							}
							contained = true
							if delivered {
								returned = true
								break
							}
						}
						if present && a.HP != initial[tanker].HP {
							t.Fatal("tanker damaged during voyage", a)
						}
						if present && a.Cargo&0x20 != 0 {
							if !loaded {
								firstLoadTick = state.Tick
							}
							loaded = true
						}
						if bank != oil {
							if blocked != "none" || bank != oil+125 || !loaded || !contained {
								t.Fatal("remote/incorrect oil credit", bank, loaded, contained)
							}
							if !delivered {
								firstDeliveryTick = state.Tick
							}
							delivered = true
						}
					}
					next, e := worker.call(ctx, map[string]any{"op": "tick", "snapshot": (i+1)%8 == 0})
					if e != nil {
						t.Fatal(e)
					}
					if (i+1)%8 == 0 {
						state = next
					}
				}
				if blocked == "none" && (!loaded || !delivered || !returned) {
					v, bank := read()
					t.Fatal("incomplete long oil cycle", loaded, delivered, returned, state.Tick, firstLoadTick, firstDeliveryTick, v[tanker], bank)
				}
				if blocked == "source" && (loaded || contained || delivered) {
					t.Fatal("unreachable source harvested")
				}
				if blocked == "delivery" && (!loaded || !contained || delivered) {
					t.Fatal("unreachable delivery lost its load or credited", loaded, contained, delivered)
				}
			})
		}
	}
}
