package main

import (
	"encoding/json"
	"fmt"
	"testing"
)

func TestRealWar2ManualGroundPursuitFollowsMovingTargets(t *testing.T) {
	for _, kind := range []int{0, 1, 8, 9} {
		t.Run(fmt.Sprintf("kind%d", kind), func(t *testing.T) {
			x := 8
			if kind >= 8 {
				x = 9 // Outside weapon range, but still visible to the ranged unit.
			}
			f := startAcquisitionFixture(t, kind, 3, x)
			// Keep this target within vision during the original cached leg;
			// the separate escape case checks loss of visibility.
			f.tick(gameOrder{Slot: 1, Command: 1, Entity: f.target, X: int32(x), Y: 14}, gameOrder{Slot: 0, Command: 2, Entity: f.unit, Argument: f.target})
			moved, hit := false, false
			for i := 0; i < 1200; i++ {
				v := f.view()
				if _, alive := v[f.unit]; !alive {
					t.Fatal("pursuer lost", v)
				}
				target, alive := v[f.target]
				if alive && target.Motion.Y >= f.initial[f.target].Motion.Y+32 {
					moved = true
				}
				hit = hit || !alive || target.HP < f.initial[f.target].HP
				if moved && hit {
					break
				}
				f.tick()
			}
			if !moved || !hit {
				t.Fatal("manual pursuit did not follow and damage the moving target", moved, hit, f.view())
			}
		})
	}
}

func TestRealWar2ManualGroundPursuitDropsUnseenTargets(t *testing.T) {
	for _, kind := range []int{0, 1} {
		t.Run(fmt.Sprintf("kind%d", kind), func(t *testing.T) {
			// The mounted target outruns a foot soldier's vision. Manual attack
			// must stop using its new coordinates after the visibility bit clears.
			f := startAcquisitionFixture(t, kind, 7, 8)
			f.tick(gameOrder{Slot: 1, Command: 1, Entity: f.target, X: 28, Y: 12}, gameOrder{Slot: 0, Command: 2, Entity: f.unit, Argument: f.target})
			visible := func() bool {
				t.Helper()
				var v struct{ Entities []acquisitionEntity }
				if json.Unmarshal(f.state.Views[0], &v) != nil {
					t.Fatal("private view")
				}
				for _, e := range v.Entities {
					if e.ID == f.target {
						return true
					}
				}
				return false
			}
			hidden := false
			for i := 0; i < 500; i++ {
				if !visible() && f.view()[f.target].Motion.X > f.initial[f.target].Motion.X+64 {
					hidden = true
					break
				}
				f.tick()
			}
			if !hidden {
				t.Fatal("mounted target did not leave vision", f.view())
			}
			for i := 0; i < 10; i++ {
				f.tick()
			}
			stopped := f.view()[f.unit].Motion
			for i := 0; i < 90; i++ {
				f.tick()
			}
			if visible() || f.view()[f.unit].Motion != stopped {
				t.Fatal("manual pursuit kept tracking a hidden target", stopped, f.view(), visible())
			}
		})
	}
}
