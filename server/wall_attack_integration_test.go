package main

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestRealWar2WallAttacksOpenRoutes(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	folders := []string{"Forest", "Iceland", "Swamp", "XSwamp"}
	for era := 0; era < 4; era++ {
		for _, kind := range []int{0, 8, 4, 5} {
			for _, ground := range []bool{false, true} {
				if ground && kind != 4 && kind != 5 {
					continue
				}
				t.Run(fmt.Sprintf("%d_kind%d_ground%t", era, kind, ground), func(t *testing.T) {
					cv4, err := os.ReadFile(filepath.Join(data, "Art", "bgs", folders[era], []string{"forest.cv4", "iceland.cv4", "swamp.cv4", "xswamp.cv4"}[era]))
					if err != nil {
						t.Fatal(err)
					}
					wallNative := 16
					if kind&1 != 0 {
						wallNative = 34
					}
					wall, grass := -1, -1
					for g := 0; g < len(cv4)/42; g++ {
						if grass < 0 && binary.LittleEndian.Uint16(cv4[g*42+40:]) == 1 && binary.LittleEndian.Uint16(cv4[g*42:]) != 0 {
							grass = g * 16
						}
						for v := 0; v < 16; v++ {
							if wall < 0 && int(binary.LittleEndian.Uint16(cv4[g*42+v*2:])) == wallNative {
								wall = g*16 + v
							}
						}
					}
					if wall < 0 || grass < 0 {
						t.Fatal("missing terrain")
					}
					folder := t.TempDir()
					t.Setenv("WCA_MAPS_DIR", folder)
					path := writeTransferFixture(t, folder, gameWarcraft2, "Wall combat fixture")
					raw, err := os.ReadFile(path)
					if err != nil {
						t.Fatal(err)
					}
					var doc map[string]any
					if json.Unmarshal(raw, &doc) != nil {
						t.Fatal("fixture")
					}
					tiles, flags := make([]int, 1024), make([]int, 1024)
					for i := range tiles {
						tiles[i] = grass
						flags[i] = 1
					}
					for y := 0; y < 32; y++ {
						tiles[y*32+8] = wall
						flags[y*32+8] = 0x95
						if kind&1 != 0 {
							flags[y*32+8] = 0x99
						}
					}
					doc["era"] = era
					doc["tiles"] = tiles
					doc["flags"] = flags
					doc["units"] = []map[string]int{{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 24, "y": 24, "kind": 75, "owner": 1}, {"x": 4, "y": 12, "kind": kind, "owner": 0}, {"x": 4, "y": 16, "kind": 2, "owner": 0}}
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
					players := [8]player{{Occupied: true, Name: "Wall attacker", Team: 0, Race: uint8(kind & 1)}, {Occupied: true, Name: "Other", Team: 1, Race: 1}}
					state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
					if err != nil {
						t.Fatal(err)
					}
					type view struct {
						Entities    []acquisitionEntity
						Tiles       []uint16
						Flags       []uint16 `json:"terrain_flags"`
						Projectiles []struct {
							Active   bool
							Attacker int
						}
					}
					decode := func(raw json.RawMessage) view {
						t.Helper()
						var v view
						if json.Unmarshal(raw, &v) != nil {
							t.Fatal("view")
						}
						return v
					}
					initial := decode(state.ObserverView)
					var attacker, walker, building uint32
					for _, u := range initial.Entities {
						if int(u.Kind) == kind && u.Owner == 0 {
							attacker = u.ID
						}
						if (u.Kind == 2 || u.Kind == 3) && u.Owner == 0 {
							walker = u.ID
						}
						if u.Owner == 0 && (u.Kind == 74 || u.Kind == 75) {
							building = u.ID
						}
					}
					if attacker == 0 || walker == 0 || building == 0 {
						t.Fatal(initial.Entities)
					}
					tick := func(orders ...gameOrder) {
						t.Helper()
						var e error
						state, e = worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
						if e != nil {
							t.Fatal(e)
						}
					}
					tick(gameOrder{Slot: 0, Command: 1, Entity: walker, X: 10, Y: 12}, gameOrder{Slot: 1, Command: 2, Entity: attacker, X: 8, Y: 12}, gameOrder{Slot: 0, Command: 2, Entity: building, X: 8, Y: 12}, gameOrder{Slot: 0, Command: 2, Entity: attacker, X: -1, Y: 12}, gameOrder{Slot: 0, Command: 2, Entity: attacker, Argument: 999999, X: 8, Y: 12})
					for i, accepted := range state.Accepted {
						if accepted != (i == 0) {
							t.Fatal("invalid order accepted", state.Accepted)
						}
					}
					// The ordinary Move is admitted and clipped by the original
					// command path. Check the barrier itself, not A* reachability.
					for i := 0; i < 120; i++ {
						for _, u := range decode(state.ObserverView).Entities {
							if u.ID == walker && (u.Motion.X-16)/32 >= 8 {
								t.Fatal("walker crossed an intact wall", u)
							}
						}
						tick()
					}
					// Keep the worker out of siege splash while opening the wall.
					// The admitted native Move brought it up to the barrier.
					tick(gameOrder{Slot: 0, Command: 1, Entity: walker, X: 4, Y: 16})
					if !state.Accepted[0] {
						t.Fatal("staging Move rejected")
					}
					for i := 0; i < 180; i++ {
						tick()
					}
					command := uint8(2)
					if ground {
						command = 14
					}
					order := gameOrder{Slot: 0, Command: command, Entity: attacker, X: 8, Y: 12}
					if !ground && kind == 0 {
						tick(order)
						if !state.Accepted[0] {
							t.Fatal("attack rejected")
						}
						tick(gameOrder{Slot: 0, Command: 3, Entity: attacker})
						if !state.Accepted[0] {
							t.Fatal("Stop rejected")
						}
						for i := 0; i < 120; i++ {
							tick()
						}
						if v := decode(state.ObserverView); v.Tiles[12*32+8] != initial.Tiles[12*32+8] {
							t.Fatal("Stop did not cancel wall approach")
						}
					}
					tick(order)
					if len(state.Accepted) != 1 || !state.Accepted[0] {
						t.Fatal("wall command rejected", state.Accepted)
					}
					cell := 12*32 + 8
					damaged, opened, projectile := false, false, false
					for i := 0; i < 4000; i++ {
						v := decode(state.ObserverView)
						for _, shot := range v.Projectiles {
							projectile = projectile || shot.Active
						}
						damaged = damaged || v.Tiles[cell] != initial.Tiles[cell]
						if v.Flags[cell]&12 == 0 {
							opened = true
							break
						}
						tick()
					}
					if !damaged || !opened || kind != 0 && !projectile {
						t.Fatal("wall did not progress through ranged/melee combat", damaged, opened, projectile, decode(state.ObserverView).Entities)
					}
					visible := decode(state.Views[0])
					v := decode(state.ObserverView)
					if visible.Tiles[cell] != v.Tiles[cell] || visible.Flags[cell] != v.Flags[cell] {
						t.Fatal("visible terrain change was not projected")
					}
					tick(gameOrder{Slot: 0, Command: 1, Entity: walker, X: 10, Y: 12})
					if !state.Accepted[0] {
						t.Fatal("opened route rejected", decode(state.ObserverView).Entities)
					}
					arrived := false
					for i := 0; i < 700; i++ {
						for _, u := range decode(state.ObserverView).Entities {
							if u.ID == walker && (u.Motion.X-16)/32 == 10 && (u.Motion.Y-16)/32 == 12 {
								arrived = true
							}
						}
						if arrived {
							break
						}
						tick()
					}
					if !arrived {
						t.Fatal("worker failed to cross opening")
					}
				})
			}
		}
	}
}
