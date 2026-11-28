package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2ResourceApproachCachesAndUnreachableMine(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, blocked := range []bool{false, true} {
			t.Run(fmt.Sprintf("race%d-blocked%t", race, blocked), func(t *testing.T) {
				folder := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", folder)
				path := writeTransferFixture(t, folder, gameWarcraft2, "Resource approach route")
				raw, err := os.ReadFile(path)
				if err != nil {
					t.Fatal(err)
				}
				var doc map[string]any
				if json.Unmarshal(raw, &doc) != nil {
					t.Fatal("fixture")
				}
				size, mineX, scoutX, scoutY, enemy := 64, 52, 48, 20, 58
				if blocked {
					size, mineX, scoutX, scoutY, enemy = 32, 24, 23, 19, 26
				}
				tiles, flags := make([]int, size*size), make([]int, size*size)
				for i := range flags {
					tiles[i], flags[i] = 80, 1
				}
				if blocked {
					// A friendly scout sees the mine on the enclosed island.
					// The distant worker cannot enter its connected region.
					for y := 14; y <= 21; y++ {
						for x := 22; x <= 28; x++ {
							if x == 22 || x == 28 || y == 14 || y == 21 {
								tiles[y*size+x], flags[y*size+x] = 16, 0x40
							}
						}
					}
				}
				doc["width"], doc["height"], doc["tiles"], doc["flags"] = size, size, tiles, flags
				doc["units"] = []map[string]int{
					{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": enemy, "y": enemy, "kind": 75, "owner": 1},
					{"x": 4, "y": 16, "kind": 2, "owner": 0}, {"x": scoutX, "y": scoutY, "kind": 0, "owner": 0},
					{"x": mineX, "y": 16, "kind": 92, "owner": 15, "value": 10000},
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
				players := [8]player{{Occupied: true, Name: "Harvester", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
				state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
				if err != nil {
					t.Fatal(err)
				}
				type actor struct {
					ID          uint32
					Kind, Owner uint8
					Cargo       uint8
					Motion      struct{ X, Y int }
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
				tick := func(snapshot bool, orders ...gameOrder) {
					t.Helper()
					next, e := worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": snapshot})
					if e != nil {
						t.Fatal(e)
					}
					if snapshot {
						state = next
					}
					for _, ok := range next.Accepted {
						if !ok {
							t.Fatal("visible resource order rejected", orders, next.Accepted)
						}
					}
				}
				tick(true, gameOrder{Slot: 0, Command: 4, Entity: peon, Argument: mine})
				loaded, delivered := false, false
				sawContained, nearSource := false, false
				limit := 2500
				if blocked {
					limit = 600
				}
				for i := 0; i < limit; i++ {
					if i%4 == 0 {
						v, bank := read()
						if bank != gold {
							if blocked || bank != gold+100 || !loaded {
								t.Fatal("incorrect or remote deposit", gold, bank, loaded, v)
							}
							delivered = true
							break
						}
						a, alive := v[peon]
						if !alive {
							if blocked || !nearSource || bank != gold || !state.TeamsAlive[0] {
								t.Fatal("incorrect containment or remote reservation/deposit", blocked, nearSource, bank, v)
							}
							sawContained = true
						} else {
							nearSource = nearSource || (a.Motion.X-16)/32 >= mineX-3
						}
						if a.Cargo&0xa0 == 0xa0 {
							if blocked || !loaded && (a.Motion.X-16)/32 < mineX-2 {
								t.Fatal("resource reserved before source arrival", a)
							}
							loaded = true
						}

					}
					tick((i+1)%4 == 0)
				}
				if !blocked && (!loaded || !delivered || !sawContained) {
					v, bank := read()
					t.Fatal("resource route failed cache refills/arrival/delivery", loaded, delivered, gold, bank, v)
				}
			})
		}
	}
}
