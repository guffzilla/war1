package main

import (
	"encoding/json"
	"fmt"
	"testing"
)

func TestWar2DemolitionCommandAdmission(t *testing.T) {
	g := deliveryGame()
	g.gameID = gameWarcraft2
	w := ladderCall(t, g.command, "POST", "/", "session", map[string]any{"orders": []map[string]any{{"command": 17, "entity": 1, "x": 4, "y": 12}}}, false)
	if w.Code != 202 || len(g.pending) != 1 || g.pending[0].Order.Command != 17 {
		t.Fatal(w.Code, w.Body.String())
	}
	g.gameID = gameWarcraft1
	w = ladderCall(t, g.command, "POST", "/", "session", map[string]any{"orders": []map[string]any{{"command": 17, "entity": 1}}}, false)
	if w.Code != 400 || len(g.pending) != 1 {
		t.Fatal(w.Code, w.Body.String())
	}
}

func TestRealWar2DemolitionOrders(t *testing.T) {
	for _, kind := range []int{14, 15} {
		for _, mode := range []string{"entity", "coordinate", "attack_move", "patrol", "stop", "ordinary_attack"} {
			t.Run(fmt.Sprintf("%d_%s", kind, mode), func(t *testing.T) {
				distance := 5
				if mode == "attack_move" || mode == "patrol" || mode == "stop" {
					distance = 8
				}
				f := startAcquisitionFixture(t, kind, 3, distance)
				if mode == "entity" {
					reply, err := f.worker.call(f.ctx, map[string]any{"op": "tick", "snapshot": true, "orders": []gameOrder{
						{Slot: 1, Command: 17, Entity: f.unit, Argument: f.target, X: 5, Y: 12},
						{Slot: 0, Command: 17, Entity: f.target, X: 5, Y: 12},
						{Slot: 0, Command: 17, Entity: f.unit, X: -1, Y: 12},
						{Slot: 0, Command: 17, Entity: f.unit, Argument: 999999, X: 5, Y: 12},
						{Slot: 0, Command: 17, Entity: f.unit, Argument: f.unit, X: 4, Y: 12},
						{Slot: 0, Command: 16, Entity: f.unit},
					}})
					if err != nil {
						t.Fatal(err)
					}
					for _, ok := range reply.Accepted {
						if ok {
							t.Fatal("invalid demolition accepted", reply.Accepted)
						}
					}
				}
				order := gameOrder{Slot: 0, Command: 17, Entity: f.unit, Argument: f.target, X: int32(distance), Y: 12}
				if mode == "coordinate" {
					order.Argument = 0
					order.X = 4
				}
				if mode == "attack_move" || mode == "patrol" {
					order.Command = 2
					if mode == "patrol" {
						order.Command = 15
					}
					order.Argument = 0
					order.X = 20
				}
				if mode == "stop" {
					order.Argument = 0
					order.X = 20
				}
				if mode == "ordinary_attack" {
					order.Command = 2
				}
				f.tick(order)
				if mode == "stop" {
					f.tick(gameOrder{Slot: 0, Command: 3, Entity: f.unit})
				}
				exploded, sound := false, false
				for i := 0; i < 450; i++ {
					v := f.view()
					_, alive := v[f.unit]
					var view struct{ Sounds []struct{ ID int } }
					if json.Unmarshal(f.state.Views[0], &view) != nil {
						t.Fatal("player view")
					}
					for _, s := range view.Sounds {
						sound = sound || s.ID == 17
					}
					if !alive {
						exploded = true
						break
					}
					if mode == "ordinary_attack" {
						if _, living := v[f.target]; !living {
							break
						}
					}
					f.tick()
				}
				if mode == "stop" {
					if exploded || f.view()[f.target].HP != f.initial[f.target].HP {
						t.Fatal("Stop failed", f.view())
					}
					return
				}
				if mode == "ordinary_attack" {
					if exploded {
						t.Fatal("ordinary Attack exploded")
					}
					if e, alive := f.view()[f.target]; alive && e.HP >= f.initial[f.target].HP {
						t.Fatal("ordinary Attack failed to damage target", f.view())
					}
					return
				}
				if !exploded || !sound {
					t.Fatal("demolition or post-removal sound failed", exploded, sound, f.view())
				}
				if _, alive := f.view()[f.target]; alive {
					t.Fatal("blast failed to kill adjacent worker", f.view())
				}
			})
		}
	}
}

func TestRealWar2DemolitionRejectsHiddenTarget(t *testing.T) {
	f := startAcquisitionFixture(t, 14, 3, 20)
	reply, err := f.worker.call(f.ctx, map[string]any{"op": "tick", "snapshot": true, "orders": []gameOrder{{Slot: 0, Command: 17, Entity: f.unit, Argument: f.target, X: 20, Y: 12}}})
	if err != nil {
		t.Fatal(err)
	}
	if len(reply.Accepted) != 1 || reply.Accepted[0] {
		t.Fatal("hidden entity accepted", reply.Accepted)
	}
	f.state = reply
	for i := 0; i < 50; i++ {
		f.tick()
	}
	if f.view()[f.unit].Motion != f.initial[f.unit].Motion || f.view()[f.target].HP != f.initial[f.target].HP {
		t.Fatal("hidden target order changed simulation", f.view())
	}
}
