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

// This is an engine/gateway lifecycle check. The instruction-level oracle
// separately establishes the arrived work/search behavior against the PE.
func TestRealWar2LumberClaimsStopAndRepeatedDelivery(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for era, folder := range []string{"Forest", "Iceland", "Swamp", "XSwamp"} {
		for race := 0; race < 2; race++ {
			t.Run(fmt.Sprintf("era%d-race%d", era, race), func(t *testing.T) {
				names := []string{"forest", "iceland", "swamp", "xswamp"}
				cv4, err := os.ReadFile(filepath.Join(data, "Art", "bgs", folder, names[era]+".cv4"))
				if err != nil {
					t.Fatal(err)
				}
				ground, tree := -1, -1
				for i := 0; i < len(cv4)/42; i++ {
					flags := binary.LittleEndian.Uint16(cv4[i*42+40:])
					if ground < 0 && flags == 1 && binary.LittleEndian.Uint16(cv4[i*42:]) != 0 {
						ground = i * 16
					}
					if tree < 0 {
						for j := 0; j < 16; j++ {
							if binary.LittleEndian.Uint16(cv4[i*42+j*2:]) == 102 {
								tree = i*16 + j
								break
							}
						}
					}
				}
				if ground < 0 || tree < 0 {
					t.Fatal("installed terrain fixture unavailable")
				}
				dir := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", dir)
				path := writeTransferFixture(t, dir, gameWarcraft2, "Lumber checkpoints")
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
					tiles[i], flags[i] = ground, 1
				}
				for y := 8; y <= 10; y++ {
					for x := 8; x <= 10; x++ {
						tiles[y*32+x], flags[y*32+x] = tree, 0x81
					}
				}
				doc["era"], doc["tiles"], doc["flags"] = era, tiles, flags
				doc["units"] = []map[string]int{{"kind": 2, "owner": 0, "x": 7, "y": 8}, {"kind": 76, "owner": 0, "x": 2, "y": 2}, {"kind": 75, "owner": 1, "x": 26, "y": 26}}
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
				ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
				defer cancel()
				worker, err := startWorker(ctx, exe, data, gameWarcraft2)
				if err != nil {
					t.Fatal(err)
				}
				defer worker.close()
				players := [8]player{{Occupied: true, Name: "Lumber", Race: uint8(race), Team: 0}, {Occupied: true, Name: "Opponent", Race: 1, Team: 1}}
				state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
				if err != nil {
					t.Fatal(err)
				}
				type actor struct {
					ID                 uint32
					Kind, Owner, Cargo uint8
					Motion             struct {
						X, Y               int
						Claim              uint32 `json:"lumber_claim"`
						Sound, State, Wait uint8
					}
				}
				read := func() (map[uint32]actor, int) {
					t.Helper()
					var view struct {
						Entities  []actor
						Resources struct{ Lumber int }
					}
					if json.Unmarshal(state.Views[0], &view) != nil {
						t.Fatal("snapshot")
					}
					result := map[uint32]actor{}
					for _, a := range view.Entities {
						result[a.ID] = a
					}
					return result, view.Resources.Lumber
				}
				initial, bank := read()
				var id uint32
				for _, a := range initial {
					if a.Owner == 0 && (a.Kind == 2 || a.Kind == 3) {
						id = a.ID
					}
				}
				if id == 0 {
					t.Fatal("worker missing")
				}
				tick := func(snapshot bool, orders ...gameOrder) {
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
				harvest := gameOrder{Slot: 0, Command: 4, Entity: id, X: 8, Y: 8}
				tick(true, harvest)
				claimed := false
				for i := 0; i < 100; i++ {
					view, _ := read()
					if a := view[id]; a.Motion.Claim != 0 {
						if a.Cargo&2 == 0 || a.Motion.Claim != 8*32+9 {
							t.Fatal("invalid initial tree claim", a)
						}
						claimed = true
						break
					}
					tick(true)
				}
				if !claimed {
					t.Fatal("never claimed the requested tree")
				}
				tick(true, gameOrder{Slot: 0, Command: 3, Entity: id})
				view, _ := read()
				if a := view[id]; a.Motion.Claim != 0 || a.Cargo&0x2a != 0 {
					t.Fatal("Stop retained a claim/work/load flag", a)
				}
				tick(true, harvest)
				deliveries := 0
				sawLoad, sawHidden := false, false
				for i := 0; i < 7500; i++ {
					snapshot := i%5 == 0
					tick(snapshot)
					if !snapshot {
						continue
					}
					view, lumber := read()
					a, present := view[id]
					if lumber < bank || lumber > bank+3*125 || (lumber-bank)%125 != 0 {
						t.Fatal("wrong lumber credit", bank, lumber)
					}
					if present && a.Cargo&0x20 != 0 {
						sawLoad = true
						if a.Motion.Claim != 0 {
							t.Fatal("loaded worker retained a tree claim", a)
						}
					}
					if !present && lumber > bank {
						sawHidden = true
					}
					deliveries = (lumber - bank) / 125
					if deliveries >= 2 {
						break
					}
				}
				if deliveries < 2 || !sawLoad || !sawHidden {
					t.Fatal("incomplete repeated lumber lifecycle", deliveries, sawLoad, sawHidden)
				}
			})
		}
	}
}
