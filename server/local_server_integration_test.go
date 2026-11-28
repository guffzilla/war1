package main

import (
	"bufio"
	"context"
	"encoding/json"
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

func TestLocalServerPersistsRealProfilesAcrossRestart(t *testing.T) {
	exe := os.Getenv("WCA_LOCAL_TEST_HELPER")
	if exe == "" {
		t.Skip("set WCA_LOCAL_TEST_HELPER to the built network helper")
	}
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	addr := listener.Addr().String()
	listener.Close()
	db := filepath.Join(t.TempDir(), "accounts.json")
	base := "http://" + addr
	client := &http.Client{Timeout: time.Second}
	start := func() *exec.Cmd {
		cmd := exec.Command(exe, "auth", "-listen", addr, "-db", db, "-local-dev")
		hideLocalService(cmd)
		cmd.Env = append(os.Environ(), "WRA_AUTH_SERVICE_KEY=service-secret-01234567890123456789", "WRA_GOOGLE_CLIENT_ID=", "WRA_GOOGLE_CLIENT_SECRET=", "WRA_DISCORD_CLIENT_ID=", "WRA_DISCORD_CLIENT_SECRET=")
		if err := cmd.Start(); err != nil {
			t.Fatal(err)
		}
		deadline := time.Now().Add(8 * time.Second)
		for {
			res, e := client.Get(base + "/health")
			if e == nil {
				res.Body.Close()
				return cmd
			}
			if time.Now().After(deadline) {
				_ = cmd.Process.Kill()
				_ = cmd.Wait()
				t.Fatal("service failed to start", e)
			}
			time.Sleep(50 * time.Millisecond)
		}
	}
	stop := func(cmd *exec.Cmd) { _ = cmd.Process.Kill(); _ = cmd.Wait() }
	b := desktopBridge{ctx: context.Background(), client: client}
	login := func(name string) sessionResult {
		var result sessionResult
		if err := b.request("POST", base, "/v1/guest", "", map[string]string{"name": name}, &result); err != nil {
			t.Fatal(err)
		}
		if !result.Guest || !result.Local || result.Token == "" {
			t.Fatal("invalid local login")
		}
		return result
	}
	first := start()
	alice := login("Alice Test")
	bob := login("Bob Test")
	// Exercise the actual desktop-helper protocol with a local-only profile.
	helper := exec.Command(exe, "bridge")
	hideLocalService(helper)
	in, e := helper.StdinPipe()
	if e != nil {
		stop(first)
		t.Fatal(e)
	}
	out, e := helper.StdoutPipe()
	if e != nil {
		stop(first)
		t.Fatal(e)
	}
	if e = helper.Start(); e != nil {
		stop(first)
		t.Fatal(e)
	}
	reader := bufio.NewReader(out)
	send := func(value any) bridgeReply {
		t.Helper()
		data, e := json.Marshal(value)
		if e != nil {
			t.Fatal(e)
		}
		if _, e = in.Write(append(data, '\n')); e != nil {
			t.Fatal(e)
		}
		line, e := reader.ReadBytes('\n')
		if e != nil {
			t.Fatal(e)
		}
		var response bridgeReply
		if json.Unmarshal(line, &response) != nil || !response.OK {
			t.Fatal("local helper", string(line))
		}
		return response
	}
	local := send(map[string]any{"op": "guest_login", "auth": base, "name": "Charlie Test"})
	queued := send(map[string]any{"op": "ladder_queue", "auth": base, "game_id": gameWarcraft1, "mode": "1v1", "guest_mode": true, "guest_token": local.GuestToken, "content_profile": "remastered-content-v3", "simulation_id": strings.Repeat("a", 64)})
	if queued.QueueStatus != "searching" {
		t.Fatal("local ranked queue", queued.QueueStatus)
	}
	send(map[string]any{"op": "ladder_cancel"})
	_ = in.Close()
	_ = helper.Process.Kill()
	_ = helper.Wait()
	var scratch json.RawMessage
	for _, token := range []string{alice.Token, bob.Token} {
		if err = b.request("GET", base, "/v1/social/room?after=0", token, nil, &scratch); err != nil {
			stop(first)
			t.Fatal(err)
		}
	}
	if err = b.request("POST", base, "/v1/social/message", alice.Token, map[string]string{"to": "", "text": "persistent room message"}, nil); err != nil {
		stop(first)
		t.Fatal(err)
	}
	if err = b.request("POST", base, "/v1/social/message", alice.Token, map[string]string{"to": bob.Username, "text": "persistent private whisper"}, nil); err != nil {
		stop(first)
		t.Fatal(err)
	}
	if err = b.request("POST", base, "/v1/social/bio", alice.Token, map[string]string{"bio": "real persistent test data"}, nil); err != nil {
		stop(first)
		t.Fatal(err)
	}
	if err = b.request("POST", base, "/v1/social/relation", alice.Token, map[string]string{"name": bob.Username, "action": "friend"}, nil); err != nil {
		stop(first)
		t.Fatal(err)
	}
	if err = b.request("POST", base, "/v1/social/relation", bob.Token, map[string]string{"name": alice.Username, "action": "accept"}, nil); err != nil {
		stop(first)
		t.Fatal(err)
	}
	stop(first)
	second := start()
	defer stop(second)
	again := login("Alice Test")
	if again.UserID != alice.UserID {
		t.Fatal("local account identity changed")
	}
	var raw json.RawMessage
	if err = b.request("GET", base, "/v1/social/profile?name="+alice.Username, again.Token, nil, &raw); err != nil {
		t.Fatal(err)
	}
	var profile struct {
		Bio string `json:"bio"`
	}
	if json.Unmarshal(raw, &profile) != nil || profile.Bio != "real persistent test data" {
		t.Fatal("bio did not survive restart", string(raw))
	}
	if err = b.request("GET", base, "/v1/social/room?after=0", again.Token, nil, &raw); err != nil {
		t.Fatal(err)
	}
	var room struct {
		Friends  []string `json:"friends"`
		Messages []struct {
			Text string `json:"text"`
			To   string `json:"to"`
		} `json:"messages"`
	}
	if json.Unmarshal(raw, &room) != nil || len(room.Friends) != 1 || room.Friends[0] != bob.Username || len(room.Messages) != 1 || room.Messages[0].Text != "persistent room message" || room.Messages[0].To != "" {
		t.Fatal("friendship or public room history did not survive restart", string(raw))
	}
	if err = b.request("GET", base, "/v1/social/room?after=0&channel=dm&peer="+bob.Username, again.Token, nil, &raw); err != nil {
		t.Fatal(err)
	}
	if json.Unmarshal(raw, &room) != nil || len(room.Messages) != 1 || room.Messages[0].Text != "persistent private whisper" || room.Messages[0].To != bob.Username {
		t.Fatal("private conversation did not survive restart", string(raw))
	}
	for _, check := range []struct {
		name        string
		wantWhisper bool
	}{{"Bob Test", true}, {"Unrelated Test", false}} {
		user := login(check.name)
		if err = b.request("GET", base, "/v1/social/room?after=0&channel=dm&peer="+alice.Username, user.Token, nil, &raw); err != nil {
			t.Fatal(err)
		}
		var visible struct {
			Messages []struct {
				Text string `json:"text"`
			} `json:"messages"`
		}
		if json.Unmarshal(raw, &visible) != nil {
			t.Fatal("invalid room", string(raw))
		}
		found := false
		for _, message := range visible.Messages {
			if message.Text == "persistent private whisper" {
				found = true
			}
		}
		if found != check.wantWhisper {
			t.Fatalf("whisper visibility for %s: %s", check.name, raw)
		}
	}
}

func TestLocalRankedMatchesPersistAcrossRestart(t *testing.T) {
	helper := os.Getenv("WCA_LOCAL_TEST_HELPER")
	worker := os.Getenv("WCA_LOCAL_TEST_WORKER")
	if helper == "" || worker == "" {
		t.Skip("set WCA_LOCAL_TEST_HELPER and WCA_LOCAL_TEST_WORKER")
	}
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			data := os.Getenv("WCA_LADDER_TEST_WAR1_DATA")
			if game == gameWarcraft2 {
				data = os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
			}
			if data == "" {
				t.Skip("game data path not supplied")
			}
			listener, err := net.Listen("tcp", "127.0.0.1:0")
			if err != nil {
				t.Fatal(err)
			}
			addr := listener.Addr().String()
			listener.Close()
			base := "http://" + addr
			db := filepath.Join(t.TempDir(), "accounts.json")
			client := &http.Client{Timeout: 3 * time.Second}
			secret := "service-secret-01234567890123456789"
			start := func() *exec.Cmd {
				cmd := exec.Command(helper, "auth", "-listen", addr, "-db", db, "-local-dev")
				hideLocalService(cmd)
				cmd.Env = append(os.Environ(), "WRA_AUTH_SERVICE_KEY="+secret, "WRA_GOOGLE_CLIENT_ID=", "WRA_GOOGLE_CLIENT_SECRET=", "WRA_DISCORD_CLIENT_ID=", "WRA_DISCORD_CLIENT_SECRET=")
				if err := cmd.Start(); err != nil {
					t.Fatal(err)
				}
				deadline := time.Now().Add(8 * time.Second)
				for {
					res, e := client.Get(base + "/health")
					if e == nil {
						res.Body.Close()
						return cmd
					}
					if time.Now().After(deadline) {
						_ = cmd.Process.Kill()
						_ = cmd.Wait()
						t.Fatal(e)
					}
					time.Sleep(50 * time.Millisecond)
				}
			}
			stop := func(cmd *exec.Cmd) { _ = cmd.Process.Kill(); _ = cmd.Wait() }
			service := start()
			defer func() {
				if service != nil {
					stop(service)
				}
			}()
			b := desktopBridge{ctx: context.Background(), client: client}
			login := func(name string) sessionResult {
				var result sessionResult
				if err := b.request("POST", base, "/v1/guest", "", map[string]string{"name": name}, &result); err != nil {
					t.Fatal(err)
				}
				return result
			}
			first, second := login("Local Alpha"), login("Local Beta")
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			g := &gameService{ctx: ctx, id: "local-ranked-test", name: "local-test", gameID: game, online: true, ranked: true, rankedOutbox: filepath.Join(t.TempDir(), "outbox.json"), workerPath: worker, dataDir: data, authURL: base, serviceKey: secret, http: client, settings: settings{Map: 5, Speed: 5, Seed: 1, SharedVision: true}, winnerTeam: -1}
			if err = g.prepareContent(); err != nil {
				t.Fatal("worker content", err)
			}
			gateway := httptest.NewServer(g.handler())
			defer gateway.Close()
			g.rankedURL = gateway.URL
			queue := map[string]any{"game_id": game, "mode": "1v1", "race": 0, "content_profile": g.contentProfile, "simulation_id": g.simulationID}
			for _, session := range []sessionResult{first, second} {
				if err = b.request("POST", base, "/v1/ladder/queue", session.Token, queue, nil); err != nil {
					t.Fatal("ranked queue", err)
				}
			}
			go g.rankedLoop()
			deadline := time.Now().Add(25 * time.Second)
			for {
				g.mu.Lock()
				assigned := g.rankedMatch != nil
				g.mu.Unlock()
				if assigned {
					break
				}
				if time.Now().After(deadline) {
					t.Fatal("local ranked match not assigned")
				}
				time.Sleep(50 * time.Millisecond)
			}
			players := []sessionResult{first, second}
			bridges := make([]desktopBridge, 2)
			for i, player := range players {
				bridges[i] = desktopBridge{ctx: ctx, client: client, worker: worker, dataDir: data, mapDirectory: t.TempDir(), resumeDir: t.TempDir()}
				if _, err = bridges[i].useGuest(base, player.Token); err != nil {
					t.Fatal(err)
				}
				if err = bridges[i].join(bridgeRequest{Server: gateway.URL, Auth: base, GameID: game, ContentProfile: g.contentProfile, SimulationID: g.simulationID}, true); err != nil {
					t.Fatal("local join", err)
				}
			}
			for {
				g.mu.Lock()
				running, failure := g.running, g.failure
				g.mu.Unlock()
				if running {
					break
				}
				if failure != "" || time.Now().After(deadline) {
					t.Fatal("local match startup", failure)
				}
				time.Sleep(50 * time.Millisecond)
			}
			if err = bridges[0].request("POST", gateway.URL, "/v1/leave", bridges[0].matchToken, nil, nil); err != nil {
				t.Fatal("forfeit", err)
			}
			var rating struct {
				Standing struct{ MMR, Wins, Games int } `json:"standing"`
			}
			for {
				if err = b.request("GET", base, "/v1/ladder/me?game_id="+game+"&mode=1v1", second.Token, nil, &rating); err != nil {
					t.Fatal(err)
				}
				if rating.Standing.Wins == 1 {
					break
				}
				if time.Now().After(deadline) {
					g.mu.Lock()
					failure := g.failure
					g.mu.Unlock()
					t.Fatal("local result missing", rating, failure)
				}
				time.Sleep(50 * time.Millisecond)
			}
			stop(service)
			service = nil
			service = start()
			restored := login("Local Beta")
			if restored.UserID != second.UserID {
				t.Fatal("local player identity changed")
			}
			var after struct {
				Standing struct{ MMR, Wins, Games int } `json:"standing"`
			}
			if err = b.request("GET", base, "/v1/ladder/me?game_id="+game+"&mode=1v1", restored.Token, nil, &after); err != nil || after.Standing != rating.Standing {
				t.Fatal("local ladder not persisted", after, err)
			}
		})
	}
}
