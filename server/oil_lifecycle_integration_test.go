package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

func TestRealWar2OilFinalLoadsAndContainedParentLoss(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		for _, mode := range []string{"depletion", "source_lost", "platform_loss", "depot_loss"} {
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
				tiles, flags := make([]int, 1024), make([]int, 1024)
				for i := range flags {
					tiles[i], flags[i] = 16, 0x40
				}
				sx, sourceX := 10, 12
				if mode == "unused" {
					sx, sourceX = 10, 12
				}
				doc["width"], doc["height"], doc["tiles"], doc["flags"] = 32, 32, tiles, flags
				amount := 10000
				if mode == "depletion" {
					amount = 1
				}
				units := []map[string]int{{"x": sx, "y": 12, "kind": 26, "owner": 0}, {"x": sourceX, "y": 12, "kind": 86, "owner": 0, "value": amount}, {"x": 4, "y": 26, "kind": 86, "owner": 0, "value": 10000}, {"x": 22, "y": 12, "kind": 84, "owner": 0}, {"x": 26, "y": 26, "kind": 73, "owner": 1}}
				if mode != "depletion" {
					x := 12
					if mode == "depot_loss" {
						x = 22
					}
					for _, p := range [][2]int{{x - 1, 12}, {x + 3, 13}, {x + 1, 15}} {
						units = append(units, map[string]int{"x": p[0], "y": p[1], "kind": 14, "owner": 0})
						tiles[p[1]*32+p[0]], flags[p[1]*32+p[0]] = 80, 1
					}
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
				ctx, cancel := context.WithTimeout(context.Background(), 180*time.Second)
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
						Hold               uint8 `json:"tanker_hold"`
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
				snapshot := true
				tick := func(orders ...gameOrder) {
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
							t.Fatal("order rejected", orders)
						}
					}
				}
				initial, oil := read()
				var tanker, source, depot uint32
				sappers := []uint32{}
				for _, a := range initial {
					if a.Owner != 0 {
						continue
					}
					if a.Kind == 14 || a.Kind == 15 {
						sappers = append(sappers, a.ID)
					}
					if a.Kind == 84 || a.Kind == 85 {
						depot = a.ID
					}
					if a.Kind == 26 || a.Kind == 27 {
						tanker = a.ID
					}
					if a.Kind == 86 || a.Kind == 87 {
						if (a.Motion.X-48)/32 == sourceX {
							source = a.ID
						} else {
							_ = a.ID
						}
					}
				}
				if tanker == 0 || source == 0 {
					t.Fatal("actors")
				}
				tick(gameOrder{Slot: 0, Command: 4, Entity: tanker, Argument: source})
				target := source
				x := 12
				if mode == "depot_loss" {
					target = depot
					x = 22
				}
				if mode == "depletion" {
					complete, sawLast := false, false
					for i := 0; i < 26000; i++ {
						snapshot = i%5 == 0
						tick()
						if !snapshot {
							continue
						}
						v, bank := read()
						a, present := v[tanker]
						_, sourceAlive := v[source]
						if bank < oil || bank > oil+25*125 || (bank-oil)%125 != 0 {
							t.Fatal("wrong depletion bank", bank, oil)
						}
						if !sourceAlive && present && a.Cargo&0x20 != 0 {
							if a.Cargo&8 != 0 {
								t.Fatal("final load regained its return flag", a)
							}
							sawLast = true
						}
						if !sourceAlive && bank == oil+25*125 && present && a.Cargo&0x20 == 0 && a.Motion.Hold == 0 && !a.Motion.Active {
							before := a
							for j := 0; j < 100; j++ {
								snapshot = j == 99
								tick()
							}
							v, bank = read()
							a = v[tanker]
							if a.Motion.X != before.Motion.X || a.Motion.Y != before.Motion.Y || bank != oil+25*125 {
								t.Fatal("final load resumed or recredited", a, bank)
							}
							complete = true
							break
						}
					}
					if !complete || !sawLast {
						t.Fatal("depletion cycle incomplete", complete, sawLast)
					}
				} else {
					ready := false
					for i := 0; i < 2000; i++ {
						v, bank := read()
						a, present := v[tanker]
						if mode == "platform_loss" && !present && v[source].Motion.Frame == 2 {
							ready = true
							break
						}
						if mode == "depot_loss" && !present && bank == oil+125 {
							ready = true
							break
						}
						if mode == "source_lost" && present && a.Cargo == 0x38 && a.Motion.Hold == 25 {
							tick(gameOrder{Slot: 0, Command: 1, Entity: tanker, X: 24, Y: 4})
							for j := 0; j < 1500; j++ {
								v, _ = read()
								a = v[tanker]
								if a.Motion.Hold == 0 && !a.Motion.Active {
									ready = true
									break
								}
								tick()
							}
							break
						}
						tick()
					}
					if !ready || len(sappers) != 3 {
						t.Fatal("no lifecycle checkpoint", mode)
					}
					attacks := []gameOrder{}
					for _, id := range sappers {
						attacks = append(attacks, gameOrder{Slot: 0, Command: 17, Entity: id, Argument: target, X: int32(x), Y: 12})
					}
					tick(attacks...)
					killedAt := uint64(0)
					released := false
					for i := 0; i < 100; i++ {
						v, _ := read()
						a, present := v[tanker]
						_, alive := v[target]
						if !alive && killedAt == 0 {
							killedAt = state.Tick
						}
						if killedAt != 0 && present {
							if mode != "source_lost" && state.Tick != killedAt+1 {
								t.Fatal("contained release did not take one update", mode, killedAt, state.Tick)
							}
							if a.HP != initial[tanker].HP {
								t.Fatal("contained tanker lost HP", mode, a)
							}
							released = true
							break
						}
						tick()
					}
					if !released {
						t.Fatal("parent destruction did not release tanker", mode)
					}
					if mode == "source_lost" {
						tick(gameOrder{Slot: 0, Command: 10, Entity: tanker})
					}
					done := false
					for i := 0; i < 2500; i++ {
						v, bank := read()
						a, present := v[tanker]
						if bank != oil && bank != oil+125 {
							t.Fatal("wrong lifecycle credit", bank)
						}
						if mode == "depot_loss" && !present && v[source].Motion.Frame == 2 {
							done = true
							break
						}
						if mode != "depot_loss" && bank == oil+125 && present && a.Cargo&0x20 == 0 && a.Motion.Hold == 0 && !a.Motion.Active {
							before := a
							for j := 0; j < 100; j++ {
								tick()
							}
							v, bank = read()
							a = v[tanker]
							if a.Motion.X != before.Motion.X || a.Motion.Y != before.Motion.Y || bank != oil+125 {
								t.Fatal("dead source restarted or recredited", mode)
							}
							done = true
							break
						}
						tick()
					}
					if !done {
						t.Fatal("lifecycle did not complete", mode)
					}
				}
			})
		}
	}
}
