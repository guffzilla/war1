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

func TestRealWar2TrappedBuildersRetireOnCompletionAndCancel(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	cv4, err := os.ReadFile(filepath.Join(data, "Art", "bgs", "Forest", "forest.cv4"))
	if err != nil {
		t.Fatal(err)
	}
	ground := -1
	for group := 0; group < len(cv4)/42; group++ {
		if binary.LittleEndian.Uint16(cv4[group*42+40:]) == 1 && binary.LittleEndian.Uint16(cv4[group*42:]) != 0 {
			ground = group * 16
			break
		}
	}
	if ground < 0 {
		t.Fatal("ordinary ground unavailable")
	}
	unitdata, err := os.ReadFile(filepath.Join(data, "Rez", "unitdata.dat"))
	if err != nil {
		t.Fatal(err)
	}
	for race := 0; race < 2; race++ {
		for _, wall := range []bool{false, true} {
			for _, cancelled := range []bool{false, true} {
				t.Run(fmt.Sprintf("race%d_wall%t_cancel%t", race, wall, cancelled), func(t *testing.T) {
					kind, size := 58+race, 2
					if wall {
						kind, size = 103+race, 1
					}
					gold, lumber := int(unitdata[0x844+kind])*10, int(unitdata[0x8b2+kind])*10
					folder := t.TempDir()
					t.Setenv("WCA_MAPS_DIR", folder)
					path := writeTransferFixture(t, folder, gameWarcraft2, "Blocked construction exit")
					raw, e := os.ReadFile(path)
					if e != nil {
						t.Fatal(e)
					}
					var doc map[string]any
					if json.Unmarshal(raw, &doc) != nil {
						t.Fatal("fixture")
					}
					tiles, flags := make([]int, 1024), make([]int, 1024)
					for i := range tiles {
						tiles[i] = ground
						flags[i] = 0x40
					}
					flags[10*32+8] = 1
					for y := 10; y < 10+size; y++ {
						for x := 9; x < 9+size; x++ {
							flags[y*32+x] = 1
						}
					}
					doc["tiles"], doc["flags"], doc["era"] = tiles, flags, 0
					for _, resource := range doc["resources"].([]any) {
						resource.(map[string]any)["gold"] = 5000
						resource.(map[string]any)["lumber"] = 5000
					}
					doc["units"] = []map[string]int{{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 24, "y": 24, "kind": 75, "owner": 1}, {"x": 8, "y": 10, "kind": 2, "owner": 0}}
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
					ctx, stop := context.WithTimeout(context.Background(), 45*time.Second)
					defer stop()
					worker, e := startWorker(ctx, exe, data, gameWarcraft2)
					if e != nil {
						t.Fatal(e)
					}
					defer worker.close()
					players := [8]player{{Occupied: true, Name: "Builder", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Opponent", Team: 1, Race: 1}}
					state, e := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
					if e != nil {
						t.Fatal(e)
					}
					type entity struct {
						ID           uint32
						Kind, Owner  uint8
						Construction struct{ Active, Complete bool }
					}
					type view struct {
						Entities  []entity
						Resources struct{ Gold, Lumber int }
						Flags     []uint16 `json:"terrain_flags"`
					}
					decode := func(raw json.RawMessage) view {
						t.Helper()
						var v view
						if json.Unmarshal(raw, &v) != nil {
							t.Fatal("view")
						}
						return v
					}
					var builder, building uint32
					for _, unit := range decode(state.ObserverView).Entities {
						if unit.Owner == 0 && (unit.Kind == 2 || unit.Kind == 3) {
							builder = unit.ID
						}
					}
					if builder == 0 {
						t.Fatal("builder missing")
					}
					tick := func(orders ...gameOrder) {
						t.Helper()
						var e error
						state, e = worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
						if e != nil {
							t.Fatal(e)
						}
					}
					tick(gameOrder{Slot: 0, Command: 6, Entity: builder, Argument: uint32(kind), X: 9, Y: 10})
					if len(state.Accepted) != 1 || !state.Accepted[0] {
						t.Fatal("build rejected", state.Accepted)
					}
					for i := 0; i < 200 && building == 0; i++ {
						for _, unit := range decode(state.ObserverView).Entities {
							if int(unit.Kind) == kind && unit.Owner == 0 {
								building = unit.ID
							}
						}
						if building == 0 {
							tick()
						}
					}
					if building == 0 {
						t.Fatal("building never started")
					}
					if cancelled {
						tick(gameOrder{Slot: 0, Command: 11, Entity: building})
						if len(state.Accepted) != 1 || !state.Accepted[0] {
							t.Fatal("cancel rejected")
						}
					}
					complete := cancelled
					for i := 0; i < 1600 && !complete; i++ {
						v := decode(state.ObserverView)
						if wall {
							complete = v.Flags[10*32+9]&12 != 0
						} else {
							for _, unit := range v.Entities {
								if unit.ID == building {
									complete = unit.Construction.Complete
								}
							}
						}
						if !complete {
							tick()
						}
					}
					if !complete {
						t.Fatal("construction did not finish")
					}
					for _, unit := range decode(state.ObserverView).Entities {
						if unit.ID == builder {
							t.Fatal("failed exit retained its builder", unit)
						}
					}
					wantGold, wantLumber := 5000-gold, 5000-lumber
					if cancelled {
						wantGold += gold * 3 / 4
						wantLumber += lumber * 3 / 4
					}
					bank := decode(state.Views[0]).Resources
					if bank.Gold != wantGold || bank.Lumber != wantLumber {
						t.Fatal("incorrect cost/refund", bank, wantGold, wantLumber)
					}
					tick(gameOrder{Slot: 0, Command: 1, Entity: builder, X: 8, Y: 10})
					if len(state.Accepted) != 1 || state.Accepted[0] {
						t.Fatal("retired worker accepted a move")
					}
					for i := 0; i < 40; i++ {
						tick()
					}
					for _, unit := range decode(state.ObserverView).Entities {
						if unit.ID == builder {
							t.Fatal("retired builder reappeared")
						}
					}
					final := decode(state.Views[0]).Resources
					if final != bank {
						t.Fatal("repeated completion changed resources", final, bank)
					}
				})
			}
		}
	}
}
