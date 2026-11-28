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

func TestRealWar2WallsBuildConnectCancelAndRebuild(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	folders := []string{"Forest", "Iceland", "Swamp", "XSwamp"}
	for era := 0; era < 4; era++ {
		for race := 0; race < 2; race++ {
			t.Run(fmt.Sprintf("%d_race%d", era, race), func(t *testing.T) {
				cv4, err := os.ReadFile(filepath.Join(data, "Art", "bgs", folders[era], []string{"forest.cv4", "iceland.cv4", "swamp.cv4", "xswamp.cv4"}[era]))
				if err != nil {
					t.Fatal(err)
				}
				ground := -1
				for g := 0; g < len(cv4)/42; g++ {
					if binary.LittleEndian.Uint16(cv4[g*42+40:]) == 1 && binary.LittleEndian.Uint16(cv4[g*42:]) != 0 {
						ground = g * 16
						break
					}
				}
				if ground < 0 {
					t.Fatal("ground unavailable")
				}
				unitdata, err := os.ReadFile(filepath.Join(data, "Rez", "unitdata.dat"))
				if err != nil {
					t.Fatal(err)
				}
				wallKind := 103 + race
				goldCost, lumberCost := int(unitdata[0x844+wallKind])*10, int(unitdata[0x8b2+wallKind])*10
				folder := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", folder)
				path := writeTransferFixture(t, folder, gameWarcraft2, "Wall construction fixture")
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
					tiles[i] = ground
					flags[i] = 1
				}
				doc["era"] = era
				doc["tiles"] = tiles
				doc["flags"] = flags
				for _, r := range doc["resources"].([]any) {
					r.(map[string]any)["gold"] = 5000
					r.(map[string]any)["lumber"] = 5000
				}
				doc["units"] = []map[string]int{{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 24, "y": 24, "kind": 75, "owner": 1}, {"x": 8, "y": 11, "kind": 2, "owner": 0}, {"x": 6, "y": 16, "kind": 2, "owner": 0}, {"x": 28, "y": 12, "kind": 4, "owner": 1}}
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
				players := [8]player{{Occupied: true, Name: "Builder", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Siege", Team: 1, Race: uint8(1 - race)}}
				state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
				if err != nil {
					t.Fatal(err)
				}
				type entity struct {
					ID           uint32
					Kind, Owner  uint8
					Motion       struct{ X, Y, State int }
					Construction struct{ Active, Complete bool }
				}
				type view struct {
					Entities  []entity
					Tiles     []uint16
					Flags     []uint16 `json:"terrain_flags"`
					Resources struct{ Gold, Lumber int }
					Effects   []struct{ Active bool }
				}
				decode := func(raw json.RawMessage) view {
					t.Helper()
					var v view
					if json.Unmarshal(raw, &v) != nil {
						t.Fatal("view")
					}
					return v
				}
				var builder, walker, siege uint32
				for _, u := range decode(state.ObserverView).Entities {
					if u.Owner == 0 && (u.Kind == 2 || u.Kind == 3) {
						if u.Motion.X == 8*32+16 {
							builder = u.ID
						} else {
							walker = u.ID
						}
					}
					if u.Owner == 1 && (u.Kind == 4 || u.Kind == 5) {
						siege = u.ID
					}
				}
				if builder == 0 || walker == 0 || siege == 0 {
					t.Fatal("missing fixture actors")
				}
				tick := func(orders ...gameOrder) {
					t.Helper()
					var e error
					state, e = worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
					if e != nil {
						t.Fatal(e)
					}
				}
				issue := func(order gameOrder) {
					t.Helper()
					tick(order)
					if len(state.Accepted) != 1 || !state.Accepted[0] {
						t.Fatal("order rejected", order, state.Accepted)
					}
				}
				wallAt := func(v view, x, y int) (entity, bool) {
					for _, u := range v.Entities {
						if int(u.Kind) == wallKind && u.Owner == 0 && (u.Motion.X-16)/32 == x && (u.Motion.Y-16)/32 == y {
							return u, true
						}
					}
					return entity{}, false
				}
				begin := func(x, y int) uint32 {
					t.Helper()
					issue(gameOrder{Slot: 0, Command: 6, Entity: builder, Argument: uint32(wallKind), X: int32(x), Y: int32(y)})
					for i := 0; i < 700; i++ {
						if wall, ok := wallAt(decode(state.ObserverView), x, y); ok {
							if !wall.Construction.Active || wall.Construction.Complete {
								t.Fatal("missing unfinished wall phase")
							}
							return wall.ID
						}
						tick()
					}
					t.Fatal("wall site never started")
					return 0
				}
				finish := func(x, y int) uint32 {
					t.Helper()
					id := begin(x, y)
					for i := 0; i < 700; i++ {
						v := decode(state.ObserverView)
						_, exists := wallAt(v, x, y)
						if !exists && v.Flags[y*32+x]&12 != 0 {
							if len(v.Effects) != 0 {
								t.Fatal("wall completion emitted a building death effect")
							}
							return id
						}
						tick()
					}
					t.Fatal("completed wall did not become terrain")
					return 0
				}
				sites := [][2]int{{8, 12}, {9, 12}, {8, 13}, {9, 13}}
				var retired uint32
				for _, site := range sites {
					retired = finish(site[0], site[1])
				}
				v := decode(state.ObserverView)
				expected := []int{19, 26, 23, 30}
				for i, site := range sites {
					cell := site[1]*32 + site[0]
					want := uint16(0x8000 | expected[i] + race*18)
					if v.Tiles[cell] != want || v.Flags[cell] != 0x95 {
						t.Fatal("native connected wall mismatch", site, v.Tiles[cell], want, v.Flags[cell])
					}
				}
				bank := decode(state.Views[0]).Resources
				if bank.Gold != 5000-4*goldCost || bank.Lumber != 5000-4*lumberCost {
					t.Fatal("wall costs were charged incorrectly", bank, goldCost, lumberCost)
				}
				// Survey the separate cancellation site, then stop before its wall finishes.
				issue(gameOrder{Slot: 0, Command: 1, Entity: builder, X: 10, Y: 11})
				for i := 0; i < 180; i++ {
					tick()
				}
				cancelled := begin(12, 12)
				issue(gameOrder{Slot: 0, Command: 11, Entity: cancelled})
				for i := 0; i < 420; i++ {
					tick()
				}
				v = decode(state.ObserverView)
				if v.Flags[12*32+12]&12 != 0 || v.Tiles[12*32+12] != uint16(ground) {
					t.Fatal("cancelled wall stamped terrain")
				}
				bank = decode(state.Views[0]).Resources
				if bank.Gold != 5000-5*goldCost+goldCost*3/4 || bank.Lumber != 5000-5*lumberCost+lumberCost*3/4 {
					t.Fatal("wall cancellation refund mismatch", bank)
				}
				tick(gameOrder{Slot: 0, Command: 11, Entity: retired}, gameOrder{Slot: 0, Command: 6, Entity: builder, Argument: uint32(wallKind), X: 8, Y: 12}, gameOrder{Slot: 0, Command: 1, Entity: walker, X: 8, Y: 12})
				for i, accepted := range state.Accepted {
					if accepted != (i == 2) {
						t.Fatal("retired wall refunded, duplicate placement accepted, or Move not admitted", state.Accepted)
					}
				}
				for i := 0; i < 120; i++ {
					for _, u := range decode(state.ObserverView).Entities {
						if u.ID == walker && (u.Motion.X-16)/32 == 8 && (u.Motion.Y-16)/32 == 12 {
							t.Fatal("walker entered a solid wall", u)
						}
					}
					tick()
				}
				issue(gameOrder{Slot: 0, Command: 1, Entity: walker, X: 6, Y: 16})
				issue(gameOrder{Slot: 0, Command: 1, Entity: builder, X: 4, Y: 8})
				for i := 0; i < 240; i++ {
					tick()
				}
				issue(gameOrder{Slot: 1, Command: 2, Entity: siege, X: 8, Y: 12})
				opened := false
				for i := 0; i < 1600; i++ {
					if decode(state.ObserverView).Flags[12*32+8]&12 == 0 {
						opened = true
						break
					}
					tick()
				}
				if !opened {
					t.Fatal("newly built wall did not use native terrain damage")
				}
				// Move cancels automatic acquisition while the builder/walker
				// exercise the opening and reconstruction independently.
				issue(gameOrder{Slot: 1, Command: 1, Entity: siege, X: 28, Y: 20})
				issue(gameOrder{Slot: 0, Command: 1, Entity: walker, X: 8, Y: 12})
				arrived := false
				for i := 0; i < 600; i++ {
					for _, u := range decode(state.ObserverView).Entities {
						if u.ID == walker && (u.Motion.X-16)/32 == 8 && (u.Motion.Y-16)/32 == 12 {
							arrived = true
						}
					}
					if arrived {
						break
					}
					tick()
				}
				if !arrived {
					t.Fatal("built-wall opening remained occupied by its retired entity")
				}
				issue(gameOrder{Slot: 1, Command: 1, Entity: siege, X: 28, Y: 20})
				issue(gameOrder{Slot: 0, Command: 1, Entity: walker, X: 6, Y: 16})
				for i := 0; i < 240; i++ {
					tick()
				}
				finish(8, 12)
				v = decode(state.ObserverView)
				if v.Flags[12*32+8]&12 == 0 {
					t.Fatal("rubble site did not support rebuilding")
				}
				for _, u := range v.Entities {
					if int(u.Kind) == wallKind {
						t.Fatal("completed wall entity remained selectable", u)
					}
				}
			})
		}
	}
}
