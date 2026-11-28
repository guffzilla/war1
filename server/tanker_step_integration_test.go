package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2TankerReservedStepsAndMidStepCommands(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, mode := range []string{"stop", "move", "harvest", "return"} {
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
				tick(gameOrder{Slot: 0, Command: 4, Entity: tanker, Argument: source})
				var before actor
				found := false
				for i := 0; i < 1200; i++ {
					v, bank := read()
					a, ok := v[tanker]
					if bank != oil {
						t.Fatal("credit before interruption")
					}
					if ok && a.Motion.Active && (((a.Motion.X-16)/32|(a.Motion.Y-16)/32)&1) != 0 && (mode != "return" || a.Cargo&0x20 != 0 && a.Motion.Order == 24) {
						before = a
						found = true
						break
					}
					tick()
				}
				if !found {
					t.Fatal("no odd sprite/reserved step")
				}
				if (before.Motion.LogicalX|before.Motion.LogicalY)&1 != 0 {
					t.Fatal("odd logical reservation", before)
				}
				order := gameOrder{Slot: 0, Command: 3, Entity: tanker}
				switch mode {
				case "move":
					order.Command = 1
					order.X = 8
					order.Y = 52
				case "harvest":
					order.Command = 4
					order.Argument = other
				case "return":
					order.Command = 10
				}
				tick(order)
				v, _ := read()
				queued := v[tanker]
				if !queued.Motion.Active || queued.Motion.LogicalX != before.Motion.LogicalX || queued.Motion.LogicalY != before.Motion.LogicalY {
					t.Fatal("command changed the in-flight reservation", before, queued)
				}
				complete := false
				for i := 0; i < 2500; i++ {
					v, bank := read()
					a, present := v[tanker]
					if present && a.HP != initial[tanker].HP {
						t.Fatal("lost tanker HP")
					}
					if mode != "return" && bank != oil {
						t.Fatal("unexpected oil credit", bank)
					}
					if mode == "stop" && present && !a.Motion.Active {
						if a.Motion.X != before.Motion.LogicalX*32+16 || a.Motion.Y != before.Motion.LogicalY*32+16 || a.Cargo != before.Cargo {
							t.Fatal("Stop did not finish the reserved step", before, a)
						}
						for j := 0; j < 60; j++ {
							tick()
						}
						v, _ = read()
						b := v[tanker]
						if b.Motion.X != a.Motion.X || b.Motion.Y != a.Motion.Y {
							t.Fatal("stopped tanker moved")
						}
						complete = true
						break
					}
					if mode == "move" && present && !a.Motion.Active {
						x, y := (a.Motion.X-16)/32, (a.Motion.Y-16)/32
						if (x|y)&1 != 0 || x < 7 || x > 9 || y < 51 || y > 53 || a.Cargo&0x20 != 0 {
							t.Fatal("incorrect native Move arrival", a)
						}
						complete = true
						break
					}
					if mode == "harvest" && !present && v[other].Motion.Frame == 2 {
						if v[source].Motion.Frame != 0 {
							t.Fatal("old platform still working")
						}
						complete = true
						break
					}
					if mode == "return" && bank != oil {
						if bank != oil+125 || present {
							t.Fatal("incorrect return/credit", bank, present)
						}
						complete = true
						break
					}
					tick()
				}
				if !complete {
					v, bank := read()
					t.Fatal("mid-step command did not complete", mode, v[tanker], bank)
				}
			})
		}
	}
}
