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

func TestWar2TransportCommandAdmission(t *testing.T) {
	g := deliveryGame()
	g.gameID = gameWarcraft2
	for _, command := range []int{18, 19} {
		w := ladderCall(t, g.command, "POST", "/", "session", map[string]any{"orders": []map[string]any{{"command": command, "entity": 1, "argument": 2}}}, false)
		if w.Code != 202 {
			t.Fatal(command, w.Code, w.Body.String())
		}
	}
	before := len(g.pending)
	for _, command := range []int{18, 19} {
		w := ladderCall(t, g.command, "POST", "/", "session", map[string]any{"orders": []map[string]any{{"command": command, "entity": 1, "flags": 1}}}, false)
		if w.Code != 400 || len(g.pending) != before {
			t.Fatal("transport flags accepted", w.Code)
		}
	}
	g.gameID = gameWarcraft1
	w := ladderCall(t, g.command, "POST", "/", "session", map[string]any{"orders": []map[string]any{{"command": 18, "entity": 1, "argument": 2}}}, false)
	if w.Code != 400 || len(g.pending) != before {
		t.Fatal("W2 transport intention admitted to W1", w.Code)
	}
}

func TestRealWar2TransportNativeWaypointsCrossLargeMap(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		t.Run(fmt.Sprintf("race%d", race), func(t *testing.T) {
			folder := t.TempDir()
			t.Setenv("WCA_MAPS_DIR", folder)
			path := writeTransferFixture(t, folder, gameWarcraft2, "Native waypoint long voyage")
			raw, err := os.ReadFile(path)
			if err != nil {
				t.Fatal(err)
			}
			var doc map[string]any
			if json.Unmarshal(raw, &doc) != nil {
				t.Fatal("fixture")
			}
			tiles, flags := make([]int, 128*128), make([]int, 128*128)
			for y := 0; y < 128; y++ {
				for x := 0; x < 128; x++ {
					i := y*128 + x
					tiles[i], flags[i] = 16, 0x40
					if x < 8 || x >= 120 {
						tiles[i], flags[i] = 80, 1
					}
					if x == 8 || x == 119 {
						tiles[i], flags[i] = 512, 2
					}
					if x >= 64 && x < 68 && y >= 8 && y < 24 {
						tiles[i], flags[i] = 80, 1
					}
				}
			}
			doc["width"], doc["height"], doc["tiles"], doc["flags"] = 128, 128, tiles, flags
			doc["units"] = []map[string]int{{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 122, "y": 122, "kind": 75, "owner": 1}, {"x": 8, "y": 16, "kind": 28, "owner": 0}, {"x": 7, "y": 16, "kind": 2, "owner": 0}}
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
			players := [8]player{{Occupied: true, Name: "Voyage owner", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Opponent", Team: 1, Race: uint8(1 - race)}}
			state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
			if err != nil {
				t.Fatal(err)
			}
			type actor struct {
				ID             uint32
				Kind           uint8
				Motion         struct{ X, Y int }
				TransportOrder int `json:"transport_order"`
				Passengers     []struct{ ID uint32 }
			}
			actors := func() []actor {
				t.Helper()
				var v struct{ Entities []actor }
				if json.Unmarshal(state.Views[0], &v) != nil {
					t.Fatal("view")
				}
				return v.Entities
			}
			var carrier, passenger uint32
			for _, a := range actors() {
				if a.Kind == 28 || a.Kind == 29 {
					carrier = a.ID
				}
				if a.Kind == 2 || a.Kind == 3 {
					passenger = a.ID
				}
			}
			if carrier == 0 || passenger == 0 {
				t.Fatal("actors missing")
			}
			ship := func() actor {
				t.Helper()
				for _, a := range actors() {
					if a.ID == carrier {
						return a
					}
				}
				t.Fatal("carrier missing")
				return actor{}
			}
			tick := func(snapshot bool, orders ...gameOrder) {
				t.Helper()
				next, e := worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": snapshot})
				if e != nil {
					t.Fatal(e)
				}
				if snapshot {
					state = next
				}
			}
			issue := func(order gameOrder) {
				t.Helper()
				tick(true, order)
				if len(state.Accepted) != 1 || !state.Accepted[0] {
					t.Fatal("order rejected", order, state.Accepted)
				}
			}
			issue(gameOrder{Slot: 0, Command: 18, Entity: passenger, Argument: carrier})
			if a := ship(); len(a.Passengers) != 6 || a.Passengers[0].ID != passenger {
				t.Fatal("passenger did not board", a)
			}
			issue(gameOrder{Slot: 0, Command: 1, Entity: carrier, X: 110, Y: 16})
			detour := false
			for i := 0; i < 6000; i++ {
				if i%16 == 0 {
					a := ship()
					x, y := (a.Motion.X-16)/32, (a.Motion.Y-16)/32
					if len(a.Passengers) != 6 || a.Passengers[0].ID != passenger {
						t.Fatal("cache refill lost cargo", a)
					}
					if x >= 54 && y != 16 {
						detour = true
					}
					if x >= 109 && x <= 111 && y >= 15 && y <= 17 && a.TransportOrder == 2 {
						if !detour {
							t.Fatal("voyage did not route around its land obstacle")
						}
						return
					}
				}
				tick((i+1)%16 == 0)
			}
			t.Fatal("long voyage stopped at a cache boundary or obstacle", ship())
		})
	}
}

func TestRealWar2TransportStopsAtABlockedChannelAndRetainsCargo(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		t.Run(fmt.Sprintf("race%d", race), func(t *testing.T) {
			folder := t.TempDir()
			t.Setenv("WCA_MAPS_DIR", folder)
			path := writeTransferFixture(t, folder, gameWarcraft2, "Transport channel blockage")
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
				tiles[i], flags[i] = 80, 1
			}
			for x := 4; x <= 26; x++ {
				tiles[10*32+x], flags[10*32+x] = 16, 0x40
			}
			tiles[10*32+4], flags[10*32+4] = 512, 2
			for y := 11; y <= 12; y++ {
				tiles[y*32+16], flags[y*32+16] = 16, 0x40
			}
			doc["tiles"], doc["flags"] = tiles, flags
			doc["units"] = []map[string]int{{"x": 1, "y": 1, "kind": 74, "owner": 0}, {"x": 27, "y": 27, "kind": 75, "owner": 1}, {"x": 4, "y": 10, "kind": 28, "owner": 0}, {"x": 16, "y": 12, "kind": 28, "owner": 0}, {"x": 3, "y": 10, "kind": 2, "owner": 0}}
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
			players := [8]player{{Occupied: true, Name: "Cargo owner", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Opponent", Team: 1, Race: uint8(1 - race)}}
			state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
			if err != nil {
				t.Fatal(err)
			}
			type actor struct {
				ID             uint32
				Kind, Owner    uint8
				Motion         struct{ X, Y int }
				TransportOrder int `json:"transport_order"`
				Passengers     []struct{ ID uint32 }
			}
			decode := func() []actor {
				t.Helper()
				var v struct{ Entities []actor }
				if json.Unmarshal(state.Views[0], &v) != nil {
					t.Fatal("view")
				}
				return v.Entities
			}
			lookup := func(id uint32) actor {
				t.Helper()
				for _, a := range decode() {
					if a.ID == id {
						return a
					}
				}
				t.Fatal("actor missing", id)
				return actor{}
			}
			cargo := func(a actor) int {
				n := 0
				for _, p := range a.Passengers {
					if p.ID != 0 {
						n++
					}
				}
				return n
			}
			tileX := func(a actor) int { return (a.Motion.X - 16) / 32 }
			tileY := func(a actor) int { return (a.Motion.Y - 16) / 32 }
			var carrier, blocker, passenger uint32
			for _, a := range decode() {
				if a.Owner != 0 {
					continue
				}
				if a.Kind == 28 || a.Kind == 29 {
					if tileX(a) == 4 {
						carrier = a.ID
					} else {
						blocker = a.ID
					}
				}
				if a.Kind == 2 || a.Kind == 3 {
					passenger = a.ID
				}
			}
			if carrier == 0 || blocker == 0 || passenger == 0 {
				t.Fatal("channel actors missing")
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
			issue(gameOrder{Slot: 0, Command: 18, Entity: passenger, Argument: carrier})
			for i := 0; i < 100 && cargo(lookup(carrier)) != 1; i++ {
				tick()
			}
			if cargo(lookup(carrier)) != 1 {
				t.Fatal("cargo never boarded")
			}
			issue(gameOrder{Slot: 0, Command: 1, Entity: carrier, X: 26, Y: 10})
			for i := 0; i < 400 && lookup(carrier).TransportOrder != 3; i++ {
				tick()
			}
			if lookup(carrier).TransportOrder != 3 {
				t.Fatal("carrier did not cache its normal-water route before the obstruction")
			}
			issue(gameOrder{Slot: 0, Command: 1, Entity: blocker, X: 16, Y: 10})
			stopped := false
			for i := 0; i < 1800; i++ {
				a, b := lookup(carrier), lookup(blocker)
				if cargo(a) != 1 {
					t.Fatal("blocked carrier lost cargo")
				}
				if tileX(b) == 16 && tileY(b) == 10 && tileX(a) >= 16 {
					t.Fatal("carrier crossed an occupied channel", a, b)
				}
				if tileX(a) >= 14 && tileX(a) < 16 && (a.TransportOrder == 2 || a.TransportOrder == 32) {
					stopped = true
					break
				}
				tick()
			}
			if !stopped {
				t.Fatal("carrier did not settle before the channel blocker", lookup(carrier), lookup(blocker))
			}
			before := lookup(carrier)
			for i := 0; i < 30; i++ {
				tick()
			}
			if after := lookup(carrier); after.Motion != before.Motion || cargo(after) != 1 {
				t.Fatal("stopped carrier drifted or lost cargo", before, after)
			}
			issue(gameOrder{Slot: 0, Command: 1, Entity: blocker, X: 16, Y: 12})
			for i := 0; i < 800 && tileY(lookup(blocker)) != 12; i++ {
				tick()
			}
			if tileY(lookup(blocker)) != 12 {
				t.Fatal("blocker did not clear the channel")
			}
			issue(gameOrder{Slot: 0, Command: 1, Entity: carrier, X: 26, Y: 10})
			for i := 0; i < 1800; i++ {
				a := lookup(carrier)
				if tileX(a) == 26 && a.TransportOrder == 2 {
					if cargo(a) != 1 {
						t.Fatal("resumed voyage lost cargo")
					}
					return
				}
				tick()
			}
			t.Fatal("new Move did not resume the voyage after the channel cleared", lookup(carrier))
		})
	}
}

func TestRealWar2TransportsBoardSailUnloadAndKeepCargoPrivate(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	folders, names := []string{"Forest", "Iceland", "Swamp", "XSwamp"}, []string{"forest", "iceland", "swamp", "xswamp"}
	for era := 0; era < 4; era++ {
		for race := 0; race < 2; race++ {
			t.Run(fmt.Sprintf("%d_race%d", era, race), func(t *testing.T) {
				cv4, err := os.ReadFile(filepath.Join(data, "Art", "bgs", folders[era], names[era]+".cv4"))
				if err != nil {
					t.Fatal(err)
				}
				terrain := map[uint16]int{}
				for group := 0; group < len(cv4)/42; group++ {
					flag := binary.LittleEndian.Uint16(cv4[group*42+40:])
					if _, ok := terrain[flag]; !ok && binary.LittleEndian.Uint16(cv4[group*42:]) != 0 {
						terrain[flag] = group * 16
					}
				}
				for _, flag := range []uint16{1, 2, 0x40} {
					if _, ok := terrain[flag]; !ok {
						t.Fatal("missing native terrain", flag)
					}
				}
				folder := t.TempDir()
				t.Setenv("WCA_MAPS_DIR", folder)
				path := writeTransferFixture(t, folder, gameWarcraft2, "Transport coast fixture")
				raw, err := os.ReadFile(path)
				if err != nil {
					t.Fatal(err)
				}
				var doc map[string]any
				if json.Unmarshal(raw, &doc) != nil {
					t.Fatal("fixture")
				}
				tiles, flags := make([]int, 1024), make([]uint16, 1024)
				for y := 0; y < 32; y++ {
					for x := 0; x < 32; x++ {
						flag := uint16(1)
						if x >= 11 && x <= 21 {
							flag = 0x40
						}
						if x == 11 || x == 21 {
							flag = 2
						}
						i := y*32 + x
						tiles[i], flags[i] = terrain[flag], flag
					}
				}
				doc["era"], doc["tiles"], doc["flags"] = era, tiles, flags
				units := []map[string]int{{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 24, "y": 24, "kind": 75, "owner": 1}, {"x": 16, "y": 10, "kind": 28, "owner": 0}, {"x": 12, "y": 10, "kind": 26, "owner": 1}}
				for i := 0; i < 7; i++ {
					kind := 2
					if i == 0 {
						kind = 10
					}
					units = append(units, map[string]int{"x": 7 + i%2, "y": 7 + i, "kind": kind, "owner": 0})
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
				ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
				defer cancel()
				worker, err := startWorker(ctx, exe, data, gameWarcraft2)
				if err != nil {
					t.Fatal(err)
				}
				defer worker.close()
				players := [8]player{{Occupied: true, Name: "Transport owner", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Enemy scout", Team: 1, Race: uint8(1 - race)}}
				state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
				if err != nil {
					t.Fatal(err)
				}
				type passenger struct {
					ID    uint32
					Kind  uint8
					HP    int
					MaxHP int `json:"max_hp"`
				}
				type entity struct {
					ID             uint32
					Kind, Owner    uint8
					HP             int
					Mana           int
					Motion         struct{ X, Y int }
					Passengers     [6]passenger
					TransportOrder int `json:"transport_order"`
				}
				type view struct{ Entities []entity }
				decode := func(raw json.RawMessage) view {
					t.Helper()
					var v view
					if json.Unmarshal(raw, &v) != nil {
						t.Fatal("view")
					}
					return v
				}
				find := func(v view, id uint32) (entity, bool) {
					for _, u := range v.Entities {
						if u.ID == id {
							return u, true
						}
					}
					return entity{}, false
				}
				cargoCount := func(ship entity) int {
					n := 0
					for _, p := range ship.Passengers {
						if p.ID != 0 {
							n++
						}
					}
					return n
				}
				var ship, scout uint32
				var workers []uint32
				initialMageMana := 0
				for _, u := range decode(state.ObserverView).Entities {
					if u.Owner == 0 && (u.Kind == 28 || u.Kind == 29) {
						ship = u.ID
					}
					if u.Owner == 1 && (u.Kind == 26 || u.Kind == 27) {
						scout = u.ID
					}
					if u.Owner == 0 && (u.Kind == 2 || u.Kind == 3 || u.Kind == 10 || u.Kind == 11) {
						workers = append(workers, u.ID)
						if u.Kind == 10 || u.Kind == 11 {
							initialMageMana = u.Mana
						}
					}
				}
				if ship == 0 || scout == 0 || len(workers) != 7 {
					t.Fatal("actors missing")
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
				// Invalid issuers/types/targets cannot mutate another player's cargo.
				tick(gameOrder{Slot: 1, Command: 18, Entity: workers[0], Argument: ship}, gameOrder{Slot: 0, Command: 18, Entity: ship, Argument: ship}, gameOrder{Slot: 0, Command: 18, Entity: workers[0], Argument: scout}, gameOrder{Slot: 0, Command: 19, Entity: ship, Argument: 999999, X: 16, Y: 10})
				for _, ok := range state.Accepted {
					if ok {
						t.Fatal("invalid transport order accepted", state.Accepted)
					}
				}
				for index, id := range workers[:6] {
					issue(gameOrder{Slot: 0, Command: 18, Entity: id, Argument: ship})
					loaded := false
					for tickIndex := 0; tickIndex < 1600; tickIndex++ {
						u, ok := find(decode(state.Views[0]), ship)
						if !ok {
							t.Fatal("owned ship disappeared")
						}
						for _, p := range u.Passengers {
							if p.ID == id {
								loaded = true
								if p.HP <= 0 || p.MaxHP < p.HP {
									t.Fatal("invalid cargo hp", p)
								}
							}
						}
						if loaded {
							if cargoCount(u) != index+1 {
								t.Fatal("cargo capacity mismatch", u)
							}
							break
						}
						tick()
					}
					if !loaded {
						t.Fatal("passenger never boarded", id, index)
					}
					if _, visible := find(decode(state.ObserverView), id); visible {
						t.Fatal("loaded passenger still projected as a map entity")
					}
					tick(gameOrder{Slot: 0, Command: 1, Entity: id, X: 8, Y: 8})
					if state.Accepted[0] {
						t.Fatal("hidden passenger received a move")
					}
				}
				tick(gameOrder{Slot: 0, Command: 18, Entity: workers[6], Argument: ship})
				if state.Accepted[0] {
					t.Fatal("seventh passenger fit in a full ship")
				}
				enemyShip, visible := find(decode(state.Views[1]), ship)
				if !visible {
					t.Fatal("privacy fixture scout cannot see the loaded ship")
				}
				if cargoCount(enemyShip) != 0 || enemyShip.TransportOrder != 0 {
					t.Fatal("enemy cargo information leaked")
				}
				observed, ok := find(decode(state.ObserverView), ship)
				if !ok || cargoCount(observed) != 6 {
					t.Fatal("observer lost cargo metadata")
				}
				// A single portrait unloads only that ID, with no duplicate on retry.
				issue(gameOrder{Slot: 0, Command: 19, Entity: ship, Argument: workers[2], X: int32((observed.Motion.X - 16) / 32), Y: int32((observed.Motion.Y - 16) / 32)})
				if _, present := find(decode(state.ObserverView), workers[2]); !present {
					t.Fatal("individual passenger not unloaded")
				}
				tick(gameOrder{Slot: 0, Command: 19, Entity: ship, Argument: workers[2], X: 11, Y: 10})
				if state.Accepted[0] {
					t.Fatal("individual unload duplicated a passenger")
				}
				issue(gameOrder{Slot: 0, Command: 18, Entity: workers[2], Argument: ship})
				for i := 0; i < 800; i++ {
					u, _ := find(decode(state.Views[0]), ship)
					if cargoCount(u) == 6 {
						break
					}
					tick()
				}
				// Departing a coast uses order 31 before normal sailing. Stop
				// must discard the deferred final goal without losing any cargo.
				issue(gameOrder{Slot: 0, Command: 1, Entity: ship, X: 16, Y: 16})
				departing, _ := find(decode(state.Views[0]), ship)
				if departing.TransportOrder != 31 || cargoCount(departing) != 6 {
					t.Fatal("coast departure did not enter order 31 with cargo", departing)
				}
				issue(gameOrder{Slot: 0, Command: 3, Entity: ship})
				stopped, _ := find(decode(state.Views[0]), ship)
				for i := 0; i < 24; i++ {
					tick()
				}
				still, _ := find(decode(state.Views[0]), ship)
				if still.Motion != stopped.Motion || cargoCount(still) != 6 {
					t.Fatal("Stop resumed the deferred voyage or lost cargo", stopped, still)
				}
				issue(gameOrder{Slot: 0, Command: 1, Entity: ship, X: 16, Y: 16})
				sailed := false
				sawSailing := false
				for i := 0; i < 1800; i++ {
					u, _ := find(decode(state.Views[0]), ship)
					if cargoCount(u) != 6 {
						t.Fatal("cargo lost between movement legs")
					}
					if u.TransportOrder == 3 {
						sawSailing = true
					}
					if (u.Motion.X-16)/32 == 16 && (u.Motion.Y-16)/32 == 16 && u.TransportOrder == 2 {
						sailed = true
						break
					}
					tick()
				}
				if !sailed || !sawSailing {
					t.Fatal("ship failed to resume ordinary open-water sailing", sailed, sawSailing)
				}
				// Clicking well inland clips to that landmass's shoreline. Arena's
				// former radius-6 search could not find a coast from x=29.
				issue(gameOrder{Slot: 0, Command: 1, Entity: ship, X: 29, Y: 16})
				arrived := false
				for i := 0; i < 2400; i++ {
					u, _ := find(decode(state.Views[0]), ship)
					if (u.Motion.X-16)/32 == 21 && (u.Motion.Y-16)/32 == 16 && u.TransportOrder == 32 {
						arrived = true
						break
					}
					tick()
				}
				if !arrived {
					t.Fatal("ship did not reach opposite shoreline")
				}
				issue(gameOrder{Slot: 0, Command: 19, Entity: ship, X: 21, Y: 16})
				u, _ := find(decode(state.Views[0]), ship)
				if cargoCount(u) != 0 {
					t.Fatal("Unload All left passengers aboard")
				}
				ids := map[uint32]bool{}
				for _, unit := range decode(state.ObserverView).Entities {
					if ids[unit.ID] {
						t.Fatal("duplicate entity")
					}
					ids[unit.ID] = true
				}
				for _, id := range workers[:6] {
					unit, present := find(decode(state.ObserverView), id)
					if id == workers[0] && unit.Mana <= initialMageMana {
						t.Fatal("loaded caster mana did not regenerate", initialMageMana, unit.Mana)
					}
					if !present || (unit.Motion.X-16)/32 < 22 {
						t.Fatal("passenger did not land on the opposite region", id, unit, present)
					}
				}
				if _, present := find(decode(state.ObserverView), workers[6]); !present {
					t.Fatal("unboarded seventh worker disappeared")
				}
			})
		}
	}
}

func TestRealWar2TransportLossDoesNotLeaveLiveOrCommandableCargo(t *testing.T) {
	exe, data := os.Getenv("WCA_LADDER_TEST_EXE"), os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
	if exe == "" || data == "" {
		t.Skip("set installed W2 worker/data variables")
	}
	for race := 0; race < 2; race++ {
		t.Run(fmt.Sprintf("race%d", race), func(t *testing.T) {
			folder := t.TempDir()
			t.Setenv("WCA_MAPS_DIR", folder)
			path := writeTransferFixture(t, folder, gameWarcraft2, "Transport loss fixture")
			raw, err := os.ReadFile(path)
			if err != nil {
				t.Fatal(err)
			}
			var doc map[string]any
			if json.Unmarshal(raw, &doc) != nil {
				t.Fatal("fixture")
			}
			tiles, flags := make([]int, 1024), make([]int, 1024)
			for y := 0; y < 32; y++ {
				for x := 0; x < 32; x++ {
					i := y*32 + x
					tiles[i], flags[i] = 80, 1
					if x == 11 {
						tiles[i], flags[i] = 512, 2
					}
					if x > 11 {
						tiles[i], flags[i] = 16, 0x40
					}
				}
			}
			doc["tiles"], doc["flags"] = tiles, flags
			doc["units"] = []map[string]int{{"x": 2, "y": 2, "kind": 74, "owner": 0}, {"x": 2, "y": 25, "kind": 75, "owner": 1}, {"x": 11, "y": 10, "kind": 28, "owner": 0}, {"x": 9, "y": 10, "kind": 2, "owner": 0}, {"x": 4, "y": 20, "kind": 4, "owner": 1}}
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
			ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
			defer cancel()
			worker, err := startWorker(ctx, exe, data, gameWarcraft2)
			if err != nil {
				t.Fatal(err)
			}
			defer worker.close()
			players := [8]player{{Occupied: true, Name: "Carrier", Team: 0, Race: uint8(race)}, {Occupied: true, Name: "Siege", Team: 1, Race: uint8(1 - race)}}
			state, err := worker.call(ctx, map[string]any{"op": "start", "map_id": hashText(string(raw)), "map_path": path, "players": players, "seed": 1, "speed": 5})
			if err != nil {
				t.Fatal(err)
			}
			type entity struct {
				ID          uint32
				Kind, Owner uint8
				Passengers  [6]struct{ ID uint32 }
			}
			decode := func(raw json.RawMessage) []entity {
				t.Helper()
				var v struct{ Entities []entity }
				if json.Unmarshal(raw, &v) != nil {
					t.Fatal("view")
				}
				return v.Entities
			}
			var ship, passenger, siege uint32
			for _, u := range decode(state.ObserverView) {
				if u.Owner == 0 && (u.Kind == 28 || u.Kind == 29) {
					ship = u.ID
				}
				if u.Owner == 0 && (u.Kind == 2 || u.Kind == 3) {
					passenger = u.ID
				}
				if u.Owner == 1 && (u.Kind == 4 || u.Kind == 5) {
					siege = u.ID
				}
			}
			if ship == 0 || passenger == 0 || siege == 0 {
				t.Fatal("missing actors")
			}
			tick := func(orders ...gameOrder) {
				t.Helper()
				var e error
				state, e = worker.call(ctx, map[string]any{"op": "tick", "orders": orders, "snapshot": true})
				if e != nil {
					t.Fatal(e)
				}
			}
			tick(gameOrder{Slot: 0, Command: 18, Entity: passenger, Argument: ship})
			if !state.Accepted[0] {
				t.Fatal("boarding rejected")
			}
			loaded := false
			for i := 0; i < 300 && !loaded; i++ {
				for _, u := range decode(state.Views[0]) {
					if u.ID == ship {
						for _, p := range u.Passengers {
							loaded = loaded || p.ID == passenger
						}
					}
				}
				if !loaded {
					tick()
				}
			}
			if !loaded {
				t.Fatal("passenger never boarded")
			}
			// Move the siege unit into sight before issuing its visible-target attack.
			tick(gameOrder{Slot: 1, Command: 1, Entity: siege, X: 8, Y: 13})
			if !state.Accepted[0] {
				t.Fatal("siege approach rejected")
			}
			visible := false
			for i := 0; i < 1200 && !visible; i++ {
				for _, u := range decode(state.Views[1]) {
					visible = visible || u.ID == ship
				}
				if !visible {
					tick()
				}
			}
			if !visible {
				t.Fatal("siege never saw the carrier")
			}
			tick(gameOrder{Slot: 1, Command: 2, Entity: siege, Argument: ship})
			if !state.Accepted[0] {
				t.Fatal("siege attack rejected")
			}
			sunk := false
			for i := 0; i < 3000; i++ {
				exists := false
				for _, u := range decode(state.ObserverView) {
					if u.ID == ship {
						exists = true
					}
					if u.ID == passenger {
						t.Fatal("hidden passenger became a map entity during transport loss")
					}
				}
				if !exists {
					sunk = true
					break
				}
				tick()
			}
			if !sunk {
				t.Fatal("carrier survived the siege fixture")
			}
			tick(gameOrder{Slot: 0, Command: 1, Entity: passenger, X: 9, Y: 10}, gameOrder{Slot: 0, Command: 19, Entity: ship, Argument: passenger, X: 11, Y: 10})
			for _, accepted := range state.Accepted {
				if accepted {
					t.Fatal("lost cargo or carrier accepted a command")
				}
			}
			for i := 0; i < 40; i++ {
				tick()
			}
			for _, u := range decode(state.ObserverView) {
				if u.ID == passenger || u.ID == ship {
					t.Fatal("lost transport entity reappeared")
				}
			}
		})
	}
}
