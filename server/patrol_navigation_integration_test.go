package main

import (
	"fmt"
	"testing"
)

func TestRealWar2PatrolRefillsRepeatsAndStops(t *testing.T) {
	for _, kind := range []int{0, 1} {
		t.Run(fmt.Sprintf("kind%d", kind), func(t *testing.T) {
			f := startAcquisitionFixture(t, kind, 3, 28)
			// This leg exceeds one native 20-direction cache. Keep its goal
			// away from the idle enemy; combat resumption is checked separately.
			f.tick(gameOrder{Slot: 0, Command: 15, Entity: f.unit, X: 28, Y: 4})
			legs := 0
			for i := 0; i < 3500 && legs < 4; i++ {
				v := f.view()
				u, alive := v[f.unit]
				if !alive || u.HP != f.initial[f.unit].HP || v[f.target].HP != f.initial[f.target].HP {
					t.Fatal("unexpected combat on isolated patrol leg", v)
				}
				x, y := 28, 4
				if legs%2 == 1 {
					x, y = 4, 12
				}
				// The animation bridge can finish within eight pixels of the
				// center; completion requires the logical tile, not an exact pixel.
				if (u.Motion.X-16)/32 == x && (u.Motion.Y-16)/32 == y {
					legs++
				}
				f.tick()
			}
			if legs != 4 {
				t.Fatal("Patrol failed repeated cache refills and endpoint swaps", legs, f.view())
			}
			f.tick(gameOrder{Slot: 0, Command: 3, Entity: f.unit})
			for i := 0; i < 10; i++ {
				f.tick()
			}
			stopped := f.view()[f.unit].Motion
			for i := 0; i < 100; i++ {
				f.tick()
			}
			if f.view()[f.unit].Motion != stopped {
				t.Fatal("Stop left a remembered Patrol leg active", stopped, f.view())
			}
		})
	}
}

func TestRealWar2PatrolResumesAfterCombat(t *testing.T) {
	for _, kind := range []int{0, 1} {
		t.Run(fmt.Sprintf("kind%d", kind), func(t *testing.T) {
			f := startAcquisitionFixture(t, kind, 3, 8, true)
			f.tick(gameOrder{Slot: 0, Command: 15, Entity: f.unit, X: 28, Y: 12})
			outbound, returned, defeated := false, false, false
			for i := 0; i < 3500; i++ {
				v := f.view()
				u, alive := v[f.unit]
				if !alive {
					t.Fatal("patroller lost", v)
				}
				_, targetAlive := v[f.target]
				defeated = defeated || !targetAlive
				outbound = outbound || (u.Motion.X-16)/32 == 28 && (u.Motion.Y-16)/32 == 12
				returned = returned || outbound && (u.Motion.X-16)/32 == 4 && (u.Motion.Y-16)/32 == 12
				if defeated && returned {
					break
				}
				f.tick()
			}
			if !defeated || !outbound || !returned {
				t.Fatal("Patrol did not defeat target, resume and return", defeated, outbound, returned, f.view())
			}
		})
	}
}
