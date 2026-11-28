package main

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"
)

func realNetworkPaths(t *testing.T, game string) (string, string) {
	t.Helper()
	exe := os.Getenv("WCA_LADDER_TEST_EXE")
	key := "WCA_LADDER_TEST_WAR1_DATA"
	data := os.Getenv(key)
	if exe == "" || data == "" {
		t.Skip("installed game worker paths not provided")
	}
	return filepath.Clean(exe), filepath.Clean(data)
}
func TestCasualRealWorkersContinueAfterLeaveAndTimeout(t *testing.T) {
	for _, game := range []string{gameWarcraft1} {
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
	for _, game := range []string{gameWarcraft1} {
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

func TestRealHelperEOFCanRejoinCasualSeat(t *testing.T) {
	exe := os.Getenv("WCA_NETWORK_TEST_EXE")
	if exe == "" {
		t.Skip("set WCA_NETWORK_TEST_EXE for helper lifecycle test")
	}
	t.Setenv("WCA_REJOIN_DIR", t.TempDir())
	for _, game := range []string{gameWarcraft1} {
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
