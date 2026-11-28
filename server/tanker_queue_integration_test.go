package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"strings"
	"testing"
	"time"
)

func TestRealWar2TankerInitialCommandBatches(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, mode := range []string{"harvest-stop", "harvest-stop-move", "harvest-move-stop", "harvest-stop-harvest", "move-harvest-stop", "move-stop-harvest"} {
			t.Run(fmt.Sprintf("race%d-%s", race, mode), func(t *testing.T) {
				folder := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", folder)
				path := writeTransferFixture(t, folder, gameWarcraft2, "Tanker reserved steps")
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
				sx, sourceX := 4, 20
				if mode == "return" {
					sx, sourceX = 10, 12
				}
				doc["width"], doc["height"], doc["tiles"], doc["flags"] = 64, 64, tiles, flags
				doc["units"] = []map[string]int{{"x": sx, "y": 12, "kind": 26, "owner": 0}, {"x": sourceX, "y": 12, "kind": 86, "owner": 0, "value": 10000}, {"x": 48, "y": 40, "kind": 86, "owner": 0, "value": 10000}, {"x": 48, "y": 12, "kind": 84, "owner": 0}, {"x": 60, "y": 60, "kind": 73, "owner": 1}}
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
						X, Y               int
						State, Frame, Wait uint8
						Active             bool  `json:"tanker_active"`
						LogicalX           int   `json:"tanker_x"`
						LogicalY           int   `json:"tanker_y"`
						Order              uint8 `json:"tanker_order"`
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
					if len(state.Accepted) != len(orders) {
						t.Fatal("missing acknowledgements")
					}
					for _, ok := range state.Accepted {
						if !ok {
							t.Fatal("order rejected", orders)
						}
					}
				}
				initial, oil := read()
				var tanker, source, other uint32
				for _, a := range initial {
					if a.Owner != 0 {
						continue
					}
					if a.Kind == 26 || a.Kind == 27 {
						tanker = a.ID
					}
					if a.Kind == 86 || a.Kind == 87 {
						if (a.Motion.X-48)/32 == sourceX {
							source = a.ID
						} else {
							other = a.ID
						}
					}
				}
				if tanker == 0 || source == 0 || other == 0 {
					t.Fatal("actors")
				}
				parts := strings.Split(mode, "-")
				orders := make([]gameOrder, 0, len(parts))
				for _, command := range parts {
					order := gameOrder{Slot: 0, Entity: tanker}
					switch command {
					case "harvest":
						order.Command = 4
						order.Argument = source
					case "stop":
						order.Command = 3
					case "move":
						order.Command = 1
						order.X = 8
						order.Y = 52
					}
					orders = append(orders, order)
				}
				tick(orders...)
				v, bank := read()
				a := v[tanker]
				expected := uint8(2)
				switch parts[len(parts)-1] {
				case "move":
					expected = 3
				case "harvest":
					expected = 23
				}
				if a.Motion.Wait != 3 || a.Motion.X != sx*32+16 || a.Motion.Y != 12*32+16 || bank != oil || a.Cargo != 0 {
					t.Fatal("first command batch reset the interpreter or moved early", mode, a, bank)
				}
				if expected == 2 {
					if a.Motion.Active {
						t.Fatal("Stop not committed", a)
					}
				} else if !a.Motion.Active || a.Motion.Order != expected {
					t.Fatal("wrong last order", mode, a)
				}
			})
		}
	}
}
