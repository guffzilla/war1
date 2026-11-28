package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"
)

type acquisitionEntity struct {
	ID          uint32
	Kind, Owner uint8
	HP          int
	Motion      struct{ X, Y int }
}
type acquisitionFixture struct {
	t            *testing.T
	ctx          context.Context
	worker       *matchWorker
	state        workerReply
	unit, target uint32
	initial      map[uint32]acquisitionEntity
}

func startAcquisitionFixture(t *testing.T, kind, targetKind, targetX int, bounded ...bool) *acquisitionFixture {
	t.Helper()
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	folder := t.TempDir()
	t.Setenv("WCA_MAPS_DIR", folder)
	path := writeTransferFixture(t, folder, gameWarcraft2, "Acquisition fixture")
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var doc map[string]any
	if json.Unmarshal(raw, &doc) != nil {
		t.Fatal("fixture")
	}
	if len(bounded) > 0 && bounded[0] {
		// Isolate caster acquisition and combat resumption from a random flee
		// taking the worker outside vision during the native resume cooldown.
		tiles, flags := make([]int, 32*32), make([]int, 32*32)
		for y := 0; y < 32; y++ {
			for x := 0; x < 32; x++ {
				i := y*32 + x
				tiles[i], flags[i] = 16, 0x40
				if y >= 11 && y <= 13 || x < 7 && (y < 7 || y >= 24) {
					tiles[i], flags[i] = 80, 1
				}
			}
		}
		doc["tiles"], doc["flags"] = tiles, flags
	}
	doc["units"] = []map[string]int{
		{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 2, "y": 26, "kind": 75, "owner": 1},
		{"x": 4, "y": 12, "kind": kind, "owner": 0}, {"x": targetX, "y": 12, "kind": targetKind, "owner": 1},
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
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	t.Cleanup(cancel)
	worker, err := startWorker(ctx, exe, data, gameWarcraft2)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(worker.close)
	players := [8]player{{Occupied: true, Name: "Orders", Team: 0, Race: uint8(kind & 1)}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
	state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
	if err != nil {
		t.Fatal(err)
	}
	f := &acquisitionFixture{t: t, ctx: ctx, worker: worker, state: state}
	f.initial = f.view()
	for _, e := range f.initial {
		if e.Owner == 0 && int(e.Kind) == kind {
			f.unit = e.ID
		}
		if e.Owner == 1 && int(e.Kind) == targetKind {
			f.target = e.ID
		}
	}
	if f.unit == 0 || f.target == 0 {
		t.Fatal("fixture units missing", f.initial)
	}
	return f
}
func (f *acquisitionFixture) view() map[uint32]acquisitionEntity {
	f.t.Helper()
	var v struct{ Entities []acquisitionEntity }
	if json.Unmarshal(f.state.ObserverView, &v) != nil {
		f.t.Fatal("observer view")
	}
	out := map[uint32]acquisitionEntity{}
	for _, e := range v.Entities {
		out[e.ID] = e
	}
	return out
}
func (f *acquisitionFixture) tick(orders ...gameOrder) {
	f.t.Helper()
	reply, err := f.worker.call(f.ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
	if err != nil {
		f.t.Fatal(err)
	}
	f.state = reply
	for _, accepted := range reply.Accepted {
		if !accepted {
			f.t.Fatal("order rejected", orders, reply.Accepted)
		}
	}
}

func TestRealWar2WorkerAndCasterAttackMove(t *testing.T) {
	t.Run("idle_worker_flees_from_military_attack", func(t *testing.T) {
		f := startAcquisitionFixture(t, 2, 1, 5)
		f.tick(gameOrder{Slot: 1, Command: 2, Entity: f.target, Argument: f.unit})
		fled := false
		for i := 0; i < 250; i++ {
			v := f.view()
			u, alive := v[f.unit]
			if !alive {
				t.Fatal("worker died without fleeing", v)
			}
			if u.HP < f.initial[f.unit].HP && u.Motion != f.initial[f.unit].Motion {
				fled = true
				break
			}
			f.tick()
		}
		if !fled {
			t.Fatal("idle worker did not flee after a military hit", f.view())
		}
	})
	t.Run("worker_moves_without_seeking_enemies", func(t *testing.T) {
		f := startAcquisitionFixture(t, 2, 3, 8)
		f.tick(gameOrder{Slot: 0, Command: 2, Entity: f.unit, X: 24, Y: 12})
		arrived := false
		for i := 0; i < 1200; i++ {
			v := f.view()
			u, enemy := v[f.unit], v[f.target]
			if u.HP != f.initial[f.unit].HP || enemy.HP != f.initial[f.target].HP {
				t.Fatal("unprovoked worker combat", v)
			}
			if (u.Motion.X-16)/32 == 24 && (u.Motion.Y-16)/32 == 12 {
				arrived = true
				break
			}
			f.tick()
		}
		if !arrived {
			t.Fatal("worker did not reach attack-move destination", f.view())
		}
	})
	t.Run("worker_retaliates_against_worker_and_stop_clears_threat", func(t *testing.T) {
		f := startAcquisitionFixture(t, 2, 3, 5)
		f.tick(gameOrder{Slot: 0, Command: 2, Entity: f.unit, X: 24, Y: 12}, gameOrder{Slot: 1, Command: 2, Entity: f.target, Argument: f.unit})
		retaliated := false
		for i := 0; i < 500; i++ {
			v := f.view()
			if v[f.unit].HP < f.initial[f.unit].HP && v[f.target].HP < f.initial[f.target].HP {
				retaliated = true
				break
			}
			f.tick()
		}
		if !retaliated {
			t.Fatal("worker hit did not trigger native worker retaliation", f.view())
		}
		f.tick(gameOrder{Slot: 0, Command: 3, Entity: f.unit}, gameOrder{Slot: 1, Command: 3, Entity: f.target})
		stopped := f.view()
		for i := 0; i < 150; i++ {
			f.tick()
		}
		v := f.view()
		if v[f.unit].HP != stopped[f.unit].HP || v[f.target].HP != stopped[f.target].HP || v[f.unit].Motion != stopped[f.unit].Motion || v[f.target].Motion != stopped[f.target].Motion {
			t.Fatal("Stop retained a worker threat/order", stopped, v)
		}
	})
	for _, kind := range []int{10, 11, 21, 24} {
		t.Run(fmt.Sprintf("caster_%d_engages_worker_and_resumes", kind), func(t *testing.T) {
			f := startAcquisitionFixture(t, kind, 3, 8, true)
			f.tick(gameOrder{Slot: 0, Command: 2, Entity: f.unit, X: 24, Y: 12})
			dead, arrived := false, false
			for i := 0; i < 1800; i++ {
				v := f.view()
				_, alive := v[f.target]
				dead = dead || !alive
				u := v[f.unit]
				arrived = (u.Motion.X-16)/32 == 24 && (u.Motion.Y-16)/32 == 12
				if dead && arrived {
					break
				}
				f.tick()
			}
			if !dead || !arrived {
				t.Fatal("caster combat/resumption failed", dead, arrived, f.view())
			}
		})
	}
	t.Run("caster_military_filter_keeps_manual_attack_available", func(t *testing.T) {
		f := startAcquisitionFixture(t, 10, 1, 8)
		f.tick(gameOrder{Slot: 0, Command: 2, Entity: f.unit, X: 24, Y: 12})
		for i := 0; i < 80; i++ {
			if v := f.view(); v[f.target].HP != f.initial[f.target].HP {
				t.Fatal("caster automatically attacked military candidate", v)
			}
			f.tick()
		}
		if f.view()[f.unit].Motion == f.initial[f.unit].Motion {
			t.Fatal("filtered caster failed to continue moving")
		}
		f.tick(gameOrder{Slot: 0, Command: 2, Entity: f.unit, Argument: f.target})
		hit := false
		for i := 0; i < 400; i++ {
			if f.view()[f.target].HP < f.initial[f.target].HP {
				hit = true
				break
			}
			f.tick()
		}
		if !hit {
			t.Fatal("native auto-acquisition filter suppressed explicit caster attack", f.view())
		}
	})
}
