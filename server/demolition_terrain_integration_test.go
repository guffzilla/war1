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

func TestRealWar2DemolitionOpensTerrainAndProjectsGraphics(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	folders := []string{"Forest", "Iceland", "Swamp", "XSwamp"}
	names := []string{"forest", "iceland", "swamp", "xswamp"}
	prefixes := []string{"nf", "ni", "ns", "nx"}
	for era := 0; era < 4; era++ {
		for _, terrain := range []string{"tree", "rock", "human_wall", "orc_wall"} {
			t.Run(fmt.Sprintf("%d_%s", era, terrain), func(t *testing.T) {
				bgs := filepath.Join(data, "Art", "bgs", folders[era])
				cv4, err := os.ReadFile(filepath.Join(bgs, names[era]+".cv4"))
				if err != nil {
					t.Fatal(err)
				}
				native := 102
				flags := 0x81
				if terrain == "rock" {
					tree, e := os.ReadFile(filepath.Join(bgs, prefixes[era]+"_tree.bin"))
					if e != nil {
						t.Fatal(e)
					}
					native += int(binary.LittleEndian.Uint16(tree[2:4])) - 1
				}
				if terrain == "human_wall" {
					native = 16
					flags = 0x95
				}
				if terrain == "orc_wall" {
					native = 34
					flags = 0x99
				}
				ground := -1
				for g := 0; g < len(cv4)/42; g++ {
					if binary.LittleEndian.Uint16(cv4[g*42+40:]) == 1 && binary.LittleEndian.Uint16(cv4[g*42:]) != 0 {
						ground = g * 16
						break
					}
				}
				if ground < 0 {
					t.Fatal("no ordinary ground tile")
				}
				authored := -1
				for g := 0; g < len(cv4)/42 && authored < 0; g++ {
					for v := 0; v < 16; v++ {
						if int(binary.LittleEndian.Uint16(cv4[g*42+v*2:])) == native {
							authored = g*16 + v
							break
						}
					}
				}
				if authored < 0 {
					t.Fatal("native terrain has no initial map reference", native)
				}
				folder := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", folder)
				path := writeTransferFixture(t, folder, gameWarcraft2, "Terrain demolition fixture")
				raw, e := os.ReadFile(path)
				if e != nil {
					t.Fatal(e)
				}
				var doc map[string]any
				if json.Unmarshal(raw, &doc) != nil {
					t.Fatal("fixture")
				}
				tiles := make([]int, 32*32)
				sqm := make([]int, len(tiles))
				for i := range tiles {
					tiles[i] = ground
					sqm[i] = 1
				}
				for y := 0; y < 32; y++ {
					tiles[y*32+5] = authored
					sqm[y*32+5] = flags
				}
				doc["era"] = era
				doc["tiles"] = tiles
				doc["flags"] = sqm
				doc["units"] = []map[string]int{{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 24, "y": 24, "kind": 75, "owner": 1}, {"x": 4, "y": 12, "kind": 14, "owner": 0}, {"x": 4, "y": 14, "kind": 2, "owner": 0}}
				raw, e = json.Marshal(doc)
				if e != nil {
					t.Fatal(e)
				}
				if e = auditMap(raw, gameWarcraft2, ".wcamap"); e != nil {
					t.Fatal(e)
				}
				if e = os.WriteFile(path, raw, 0600); e != nil {
					t.Fatal(e)
				}
				ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
				defer cancel()
				worker, e := startWorker(ctx, exe, data, gameWarcraft2)
				if e != nil {
					t.Fatal(e)
				}
				defer worker.close()
				players := [8]player{{Occupied: true, Name: "Demolition", Team: 0}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
				state, e := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
				if e != nil {
					t.Fatal(e)
				}
				type view struct {
					Entities     []acquisitionEntity
					Tiles        []uint16             `json:"tiles"`
					TerrainFlags []uint16             `json:"terrain_flags"`
					Resources    struct{ Lumber int } `json:"resources"`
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
				var sapper, walker uint32
				for _, u := range initial.Entities {
					if u.Kind == 14 {
						sapper = u.ID
					}
					if u.Kind == 2 {
						walker = u.ID
					}
				}
				if sapper == 0 || walker == 0 {
					t.Fatal("missing units", initial.Entities)
				}
				tick := func(orders ...gameOrder) {
					t.Helper()
					var e error
					state, e = worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
					if e != nil {
						t.Fatal(e)
					}
				}
				tick(gameOrder{Slot: 0, Command: 1, Entity: walker, X: 6, Y: 12})
				if len(state.Accepted) != 1 || !state.Accepted[0] {
					t.Fatal("coordinate Move was rejected before native clipping", state.Accepted)
				}
				// Native Move admits the click, clips its destination and stops at
				// the barrier. Admission alone is not evidence of traversal.
				for i := 0; i < 120; i++ {
					for _, u := range decode(state.ObserverView).Entities {
						if u.ID == walker && (u.Motion.X-16)/32 >= 5 {
							t.Fatal("walker crossed an uncleared barrier", u)
						}
					}
					tick()
				}
				tick(gameOrder{Slot: 0, Command: 17, Entity: sapper, X: 5, Y: 12})
				if len(state.Accepted) != 1 || !state.Accepted[0] {
					t.Fatal("terrain Demolish rejected", state.Accepted)
				}
				detonated := false
				for i := 0; i < 120; i++ {
					v := decode(state.ObserverView)
					alive := false
					for _, u := range v.Entities {
						alive = alive || u.ID == sapper
					}
					if !alive {
						detonated = true
						break
					}
					tick()
				}
				if !detonated {
					t.Fatal("sapper never detonated")
				}
				after := decode(state.ObserverView)
				recipient := decode(state.Views[0])
				cell := 12*32 + 5
				if after.TerrainFlags[cell]&0x8c != 0 || after.Tiles[cell]&0x8000 == 0 || after.Tiles[cell] == initial.Tiles[cell] {
					t.Fatal("terrain was not cleared/mutated", after.Tiles[cell], after.TerrainFlags[cell])
				}
				if recipient.Tiles[cell] != after.Tiles[cell] || recipient.TerrainFlags[cell] != after.TerrainFlags[cell] {
					t.Fatal("player snapshot missed visible terrain mutation")
				}
				tick(gameOrder{Slot: 0, Command: 1, Entity: walker, X: 6, Y: 12})
				if len(state.Accepted) != 1 || !state.Accepted[0] {
					t.Fatal("cleared route was rejected", state.Accepted)
				}
				arrived := false
				for i := 0; i < 200; i++ {
					for _, u := range decode(state.ObserverView).Entities {
						if u.ID == walker && (u.Motion.X-16)/32 == 6 && (u.Motion.Y-16)/32 == 12 {
							arrived = true
						}
					}
					if arrived {
						break
					}
					tick()
				}
				if !arrived {
					t.Fatal("unit did not cross demolished terrain", decode(state.ObserverView).Entities)
				}
				if terrain == "tree" {
					lumber := decode(state.Views[0]).Resources.Lumber
					tick(gameOrder{Slot: 0, Command: 4, Entity: walker, X: 5, Y: 16})
					if len(state.Accepted) != 1 || !state.Accepted[0] {
						t.Fatal("remaining authored forest was not harvestable", state.Accepted)
					}
					deposited := false
					// Work counts fifty animation checkpoints, not fifty ticks.
					for i := 0; i < 3000; i++ {
						if decode(state.Views[0]).Resources.Lumber >= lumber+100 {
							deposited = true
							break
						}
						tick()
					}
					if !deposited {
						t.Fatal("remaining forest did not produce/deliver lumber", decode(state.ObserverView).Entities)
					}
					if decode(state.ObserverView).Tiles[16*32+5]&0x8000 == 0 {
						t.Fatal("worker chopping did not preserve native terrain graphics")
					}
				}
				if capture := os.Getenv("WCA_TERRAIN_CAPTURE_DIR"); capture != "" {
					if e = os.MkdirAll(capture, 0700); e != nil {
						t.Fatal(e)
					}
					imageState := map[string]any{"era": era, "terrain": terrain, "before": initial, "after": after}
					b, e := json.Marshal(imageState)
					if e != nil {
						t.Fatal(e)
					}
					if e = os.WriteFile(filepath.Join(capture, fmt.Sprintf("%d-%s.json", era, terrain)), b, 0600); e != nil {
						t.Fatal(e)
					}
				}
			})
		}
	}
}
