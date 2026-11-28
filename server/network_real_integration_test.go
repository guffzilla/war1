package main

import (
	"bufio"
	"context"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func realNetworkPaths(t *testing.T, game string) (string, string) {
	t.Helper()
	exe := os.Getenv("WCA_LADDER_TEST_EXE")
	key := "WCA_LADDER_TEST_WAR1_DATA"
	if game == gameWarcraft2 {
		key = "WCA_LADDER_TEST_WAR2_DATA"
	}
	data := os.Getenv(key)
	if exe == "" || data == "" {
		t.Skip("installed game worker paths not provided")
	}
	return filepath.Clean(exe), filepath.Clean(data)
}
func TestCasualRealWorkersContinueAfterLeaveAndTimeout(t *testing.T) {
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			exe, data := realNetworkPaths(t, game)
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			g := &gameService{ctx: ctx, id: "casual-test", gameID: game, workerPath: exe, dataDir: data, settings: settings{Map: 5, Speed: 5, Seed: 1, SharedVision: true}, winnerTeam: -1, replayDirectory: t.TempDir()}
			if err := g.prepareContent(); err != nil {
				t.Fatal(err)
			}
			index, army, _, ok := g.rankedMap(3)
			if !ok {
				t.Fatal("no three-player scenario")
			}
			g.settings.Map, g.settings.Army = index, army
			tokens := []string{}
			for i := 0; i < 3; i++ {
				w := ladderCall(t, g.join, "POST", "/", "", map[string]string{"game_id": game, "name": fmt.Sprintf("Player %d", i), "content_profile": g.contentProfile, "simulation_id": g.simulationID}, false)
				var joined struct {
					Token string
					Slot  int
				}
				if json.Unmarshal(w.Body.Bytes(), &joined) != nil || w.Code != 200 {
					t.Fatal(w.Code, w.Body.String())
				}
				tokens = append(tokens, joined.Token)
			}
			mapID := ""
			if m := g.selectedMap(g.settings.Map); m != nil {
				mapID = m.ID
			}
			for i, token := range tokens {
				w := ladderCall(t, g.changePlayer, "PATCH", "/", token, map[string]any{"race": g.players[i].Race, "team": i, "ready": true, "map_id": mapID}, false)
				if w.Code != 200 {
					t.Fatal(w.Body.String())
				}
			}

			w := ladderCall(t, g.start, "POST", "/", tokens[0], nil, false)
			if w.Code != 200 {
				t.Fatal(w.Code, w.Body.String())
			}
			// Withhold all snapshots while more than the former receipt
			// window executes. Every receipt must still be recoverable.
			gateway := httptest.NewServer(g.handler())
			defer gateway.Close()
			sender := desktopBridge{ctx: ctx, client: gateway.Client(), server: gateway.URL, matchToken: tokens[0]}
			for remaining := 200; remaining > 0; {
				count := min(12, remaining)
				orders := []map[string]any{}
				for i := 0; i < count; i++ {
					orders = append(orders, map[string]any{"command": 3, "entity": 1})
				}
				raw, _ := json.Marshal(map[string]any{"orders": orders})
				if _, _, err := sender.sendCommands(raw); err != nil {
					t.Fatal(err)
				}
				remaining -= count
				// Leave room for the next batch without acknowledging views.
				deadline := time.Now().Add(3 * time.Second)
				for {
					g.mu.Lock()
					queued := len(g.pending)
					g.mu.Unlock()
					if queued < 24 {
						break
					}
					if time.Now().After(deadline) {
						t.Fatal("worker did not drain orders")
					}
					time.Sleep(10 * time.Millisecond)
				}
			}
			deadlineAck := time.Now().Add(3 * time.Second)
			for {
				g.mu.Lock()
				count := len(g.members[0].Acks)
				g.mu.Unlock()
				if count == 200 {
					break
				}
				if time.Now().After(deadlineAck) {
					t.Fatal("execution receipts were lost", count)
				}
				time.Sleep(10 * time.Millisecond)
			}
			rawState, err := sender.pollState()
			if err != nil {
				t.Fatal(err)
			}
			if len(sender.collectCommandAcks(rawState)) != 200 {
				t.Fatal("helper could not recover every old receipt")
			}
			if _, err = sender.pollState(); err != nil {
				t.Fatal(err)
			}
			g.mu.Lock()
			left := len(g.members[0].Acks)
			g.mu.Unlock()
			if left != 0 {
				t.Fatal("server did not retire acknowledged receipts")
			}
			w = ladderCall(t, g.leave, "POST", "/", tokens[0], nil, false)
			if w.Code != 200 {
				t.Fatal(w.Body.String())
			}
			time.Sleep(200 * time.Millisecond)
			g.mu.Lock()
			running, finished, failure := g.running, g.finished, g.failure
			g.mu.Unlock()
			if !running || finished || failure != "" {
				t.Fatal("first leaver ended three-player match", running, finished, failure)
			}
			for _, token := range tokens[1:] {
				if ladderCall(t, g.getState, "GET", "/", token, nil, false).Code != 200 {
					t.Fatal("remaining player lost access")
				}
			}
			g.mu.Lock()
			g.members[1].LastSeen = time.Now().Add(-46 * time.Second)
			g.mu.Unlock()
			deadline := time.Now().Add(4 * time.Second)
			for {
				g.mu.Lock()
				done, bad := g.finished, g.failure
				g.mu.Unlock()
				if done {
					break
				}
				if bad != "" || time.Now().After(deadline) {
					t.Fatal("timeout did not surrender and finish normally", bad)
				}
				time.Sleep(20 * time.Millisecond)
			}
		})
	}
}
func TestLANHostClientCanExitWhileGatewayKeepsRunning(t *testing.T) {
	t.Setenv("WCA_REJOIN_DIR", t.TempDir())
	service := os.Getenv("WCA_NETWORK_TEST_EXE")
	if service == "" {
		t.Skip("set WCA_NETWORK_TEST_EXE for detached LAN integration")
	}
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			exe, data := realNetworkPaths(t, game)
			listener, err := net.Listen("tcp4", "127.0.0.1:0")
			if err != nil {
				t.Fatal(err)
			}
			address := listener.Addr().String()
			listener.Close()
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			b := desktopBridge{ctx: ctx, client: &http.Client{Timeout: 3 * time.Second}, worker: exe, dataDir: data, hostExecutable: service, hostListen: address, hostDiscovery: "-", hostIdleExit: "1s"}
			metadata, err := startWorker(ctx, exe, data, game)
			if err != nil {
				t.Fatal(err)
			}
			info, err := metadata.call(ctx, map[string]string{"op": "info"})
			metadata.close()
			if err != nil {
				t.Fatal(err)
			}
			q := bridgeRequest{GameID: game, Name: "Host", ContentProfile: info.ContentProfile, SimulationID: info.SimulationID, MapDirectory: t.TempDir()}
			for _, m := range info.Maps {
				q.MapIDs = append(q.MapIDs, m.ID)
			}
			if err = b.host(q); err != nil {
				t.Fatal(err)
			}
			defer func() {
				if b.hostProcess != nil {
					b.hostProcess.Kill()
				}
			}()
			peer := desktopBridge{ctx: context.Background(), client: b.client}
			tokens := []string{b.matchToken}
			for i := 1; i < 3; i++ {
				var joined struct {
					Token string
					Slot  int
				}
				err = peer.request("POST", b.server, "/v1/join", "", map[string]string{"game_id": game, "name": fmt.Sprintf("Peer%d", i), "content_profile": info.ContentProfile, "simulation_id": info.SimulationID}, &joined)
				if err != nil {
					t.Fatal(err)
				}
				tokens = append(tokens, joined.Token)
			}
			var state struct {
				Lobby struct {
					Players  [8]player   `json:"players"`
					Settings settings    `json:"settings"`
					Maps     []workerMap `json:"maps"`
				}
			}
			if err = peer.request("GET", b.server, "/v1/state", tokens[0], nil, &state); err != nil {
				t.Fatal(err)
			}
			mapID := ""
			if game == gameWarcraft2 {
				mapID = state.Lobby.Maps[state.Lobby.Settings.Map].ID
			}
			for i, token := range tokens {
				if err = peer.request("PATCH", b.server, "/v1/player", token, map[string]any{"race": state.Lobby.Players[i].Race, "team": i, "ready": true, "map_id": mapID}, nil); err != nil {
					t.Fatal(err)
				}
			}
			if err = peer.request("POST", b.server, "/v1/start", tokens[0], nil, nil); err != nil {
				t.Fatal(err)
			}
			base := b.server
			b.leave()
			cancel()
			time.Sleep(200 * time.Millisecond)
			var live struct {
				Lobby struct {
					Running bool   `json:"running"`
					Error   string `json:"error"`
				}
				Tick uint64
			}
			if err = peer.request("GET", base, "/v1/state", tokens[1], nil, &live); err != nil || !live.Lobby.Running || live.Lobby.Error != "" || live.Tick == 0 {
				t.Fatal("host client exit killed gateway", err, live)
			}
			for _, token := range tokens[1:] {
				if err = peer.request("POST", base, "/v1/leave", token, nil, nil); err != nil {
					t.Fatal(err)
				}
			}
			deadline := time.Now().Add(8 * time.Second)
			for {
				err = peer.request("GET", base, "/health", "", nil, nil)
				if err != nil {
					break
				}
				if time.Now().After(deadline) {
					t.Fatal("empty detached gateway did not stop")
				}
				time.Sleep(100 * time.Millisecond)
			}
		})
	}
}

func TestRealWarcraft2WorkerLoadsMyMapsAndArenaFormat(t *testing.T) {
	exe, data := realNetworkPaths(t, gameWarcraft2)
	root := t.TempDir()
	t.Setenv("WCA_MAPS_DIR", root)
	folder := filepath.Join(root, "Maps", gameWarcraft2, "Nested")
	if err := os.MkdirAll(folder, 0700); err != nil {
		t.Fatal(err)
	}
	var original []byte
	err := filepath.WalkDir(filepath.Join(data, "Maps"), func(path string, d os.DirEntry, err error) error {
		if err == nil && !d.IsDir() && strings.EqualFold(filepath.Ext(path), ".pud") {
			original, err = os.ReadFile(path)
			if err != nil {
				return err
			}
			return filepath.SkipAll
		}
		return err
	})
	if err != nil || len(original) == 0 {
		t.Fatal("no native fixture", err)
	}
	if err = os.WriteFile(filepath.Join(folder, "NativeCopy.pud"), original, 0600); err != nil {
		t.Fatal(err)
	}
	sections := map[string][]byte{}
	chunks := []map[string]any{}
	for offset := 0; offset+8 <= len(original); {
		tag := string(original[offset : offset+4])
		n := int(binary.LittleEndian.Uint32(original[offset+4 : offset+8]))
		offset += 8
		if n > len(original)-offset {
			t.Fatal("invalid fixture")
		}
		payload := original[offset : offset+n]
		sections[tag] = payload
		values := make([]int, len(payload))
		for i, b := range payload {
			values[i] = int(b)
		}
		chunks = append(chunks, map[string]any{"tag": tag, "data": values})
		offset += n
	}
	dim := sections["DIM "]
	if len(dim) != 4 {
		t.Fatal("missing dimensions")
	}
	width, height := int(binary.LittleEndian.Uint16(dim)), int(binary.LittleEndian.Uint16(dim[2:]))
	tiles, flags := make([]uint16, width*height), make([]uint16, width*height)
	for i := range tiles {
		tiles[i] = binary.LittleEndian.Uint16(sections["MTXM"][i*2:])
		if len(sections["SQM "]) == len(tiles)*2 {
			flags[i] = binary.LittleEndian.Uint16(sections["SQM "][i*2:])
		}
	}
	units := []map[string]int{}
	for raw := sections["UNIT"]; len(raw) >= 8; raw = raw[8:] {
		units = append(units, map[string]int{"x": int(binary.LittleEndian.Uint16(raw)), "y": int(binary.LittleEndian.Uint16(raw[2:])), "kind": int(raw[4]), "owner": int(raw[5]), "value": int(binary.LittleEndian.Uint16(raw[6:]))})
	}
	doc := map[string]any{"version": 1, "game_id": gameWarcraft2, "name": "ArenaCopy", "width": width, "height": height, "era": int(binary.LittleEndian.Uint16(sections["ERA "])), "tiles": tiles, "flags": flags, "units": units, "native_chunks": chunks}
	arena, err := json.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(filepath.Join(folder, "ArenaCopy.wcamap"), arena, 0600); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	worker, err := startWorker(ctx, exe, data, gameWarcraft2)
	if err != nil {
		t.Fatal(err)
	}
	defer worker.close()
	info, err := worker.call(ctx, map[string]string{"op": "info"})
	if err != nil {
		t.Fatal(err)
	}
	nativeFound := false
	var custom *workerMap
	for i := range info.Maps {
		m := &info.Maps[i]
		if m.Name == "NativeCopy" {
			nativeFound = true
		}
		if m.Name == "ArenaCopy" {
			custom = m
		}
	}
	if !nativeFound || custom == nil || custom.ID != hashText(string(arena)) {
		t.Fatal("My Maps catalog is missing a supported format")
	}
	var players [8]player
	count := 0
	army := 0
	for ; army < 2; army++ {
		for slot, ok := range custom.slotsForArmy(uint8(army)) {
			if ok {
				players[slot] = player{Occupied: true, Race: custom.Races[slot], Team: uint8(count), Name: "Test"}
				count++
				if count == 2 {
					break
				}
			}
		}
		if count == 2 {
			break
		}
		players = [8]player{}
		count = 0
	}
	if count != 2 {
		t.Fatal("native map fixture cannot seat two players")
	}
	started, err := worker.call(ctx, map[string]any{"op": "start", "map_id": custom.ID, "map_index": 0, "speed": 5, "army": army, "players": players, "seed": 1})
	if err != nil || started.MapID != custom.ID {
		t.Fatal("Arena map could not start by content ID", err, started.MapID)
	}
}

func TestRealHelperEOFCanRejoinCasualSeat(t *testing.T) {
	exe := os.Getenv("WCA_NETWORK_TEST_EXE")
	if exe == "" {
		t.Skip("set WCA_NETWORK_TEST_EXE for helper lifecycle test")
	}
	t.Setenv("WCA_REJOIN_DIR", t.TempDir())
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			g := recoveryGame(game)
			gateway := httptest.NewServer(g.handler())
			defer gateway.Close()
			join := func() int {
				cmd := exec.Command(exe, "bridge")
				in, err := cmd.StdinPipe()
				if err != nil {
					t.Fatal(err)
				}
				out, err := cmd.StdoutPipe()
				if err != nil {
					t.Fatal(err)
				}
				if err = cmd.Start(); err != nil {
					t.Fatal(err)
				}
				defer cmd.Process.Kill()
				req := bridgeRequest{Op: "join", GameID: game, Name: "Alice", Server: gateway.URL, ContentProfile: g.contentProfile, SimulationID: g.simulationID}
				if err = json.NewEncoder(in).Encode(req); err != nil {
					t.Fatal(err)
				}
				raw, err := bufio.NewReader(out).ReadBytes('\n')
				if err != nil {
					t.Fatal(err)
				}
				var reply bridgeReply
				if json.Unmarshal(raw, &reply) != nil || !reply.OK {
					t.Fatal(string(raw))
				}
				g.mu.Lock()
				g.running = true
				g.mu.Unlock()
				in.Close()
				done := make(chan error, 1)
				go func() { done <- cmd.Wait() }()
				select {
				case err = <-done:
					if err != nil {
						t.Fatal(err)
					}
				case <-time.After(3 * time.Second):
					t.Fatal("helper did not exit on EOF")
				}
				g.mu.Lock()
				forfeited := g.members[reply.Slot].Forfeited
				g.mu.Unlock()
				if forfeited {
					t.Fatal("helper EOF surrendered the reserved seat")
				}
				return reply.Slot
			}
			if first, second := join(), join(); first != second {
				t.Fatal("helper restart changed seats", first, second)
			}
		})
	}
}

func TestRealWarcraft2CatalogSkipsBadMapsAndSupportsWideIndices(t *testing.T) {
	exe, data := realNetworkPaths(t, gameWarcraft2)
	root := t.TempDir()
	t.Setenv("WCA_MAPS_DIR", root)
	folder := filepath.Join(root, "Maps", gameWarcraft2)
	if err := os.MkdirAll(folder, 0700); err != nil {
		t.Fatal(err)
	}
	var native []byte
	err := filepath.WalkDir(filepath.Join(data, "Maps"), func(path string, d os.DirEntry, err error) error {
		if err == nil && !d.IsDir() && strings.EqualFold(filepath.Ext(path), ".pud") {
			native, err = os.ReadFile(path)
			if err != nil {
				return err
			}
			return filepath.SkipAll
		}
		return err
	})
	if err != nil || len(native) == 0 {
		t.Fatal("native map fixture unavailable", err)
	}
	for i := 0; i < 300; i++ {
		// An unknown native section gives each fixture an independent content ID
		// while preserving the original map's terrain, starts and unit records.
		content := append([]byte(nil), native...)
		content = append(content, 'A', 'U', 'D', 'T', 4, 0, 0, 0, byte(i), byte(i>>8), 0, 0)
		if err = os.WriteFile(filepath.Join(folder, fmt.Sprintf("Wide-%04d.pud", i)), content, 0600); err != nil {
			t.Fatal(err)
		}
	}
	if err = os.WriteFile(filepath.Join(folder, "Broken.wcamap"), []byte(`{"version":1}`), 0600); err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(filepath.Join(folder, "Broken.pud"), []byte("not a PUD"), 0600); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	g := &gameService{ctx: ctx, gameID: gameWarcraft2, workerPath: exe, dataDir: data}
	if err = g.prepareContent(); err != nil {
		t.Fatal("bad custom map blocked gateway", err)
	}
	if len(g.maps) <= 300 {
		t.Fatal("wide catalog was truncated", len(g.maps))
	}
	var chosen workerMap
	found := false
	for _, m := range g.maps {
		if m.Index > 255 && strings.HasPrefix(m.Name, "Wide-") {
			n := 0
			for _, enabled := range m.Slots {
				if enabled {
					n++
				}
			}
			if n >= 2 {
				chosen = m
				found = true
				break
			}
		}
	}
	if !found {
		t.Fatal("no selectable map beyond old 8-bit boundary")
	}
	var players [8]player
	count := 0
	for slot, enabled := range chosen.Slots {
		if enabled {
			players[slot] = player{Occupied: true, Name: "Test", Race: chosen.Races[slot], Team: uint8(count)}
			count++
			if count == 2 {
				break
			}
		}
	}
	worker, err := startWorker(ctx, exe, data, gameWarcraft2)
	if err != nil {
		t.Fatal(err)
	}
	defer worker.close()
	info, err := worker.call(ctx, map[string]string{"op": "info"})
	if err != nil || info.SkippedMaps != 2 || len(info.Warnings) != 2 {
		t.Fatal("invalid maps were not isolated with diagnostics", err, info.SkippedMaps)
	}
	started, err := worker.call(ctx, map[string]any{"op": "start", "map_index": chosen.Index, "players": players, "speed": 5, "army": 0, "seed": 1})
	if err != nil || started.MapID != chosen.ID {
		t.Fatal("wide numeric map index loaded wrong scenario", chosen.Index, err)
	}
}
