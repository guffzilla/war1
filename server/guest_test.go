package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestDemoSharedChatAndAccountIsolation(t *testing.T) {
	a := testSocialService(t)
	a.dbPath = filepath.Join(t.TempDir(), "accounts.json")
	w := ladderCall(t, a.guestLogin, "POST", "/", "", map[string]string{"name": "Archer 42"}, false)
	var guest struct {
		Token    string `json:"token"`
		UserID   string `json:"user_id"`
		Username string `json:"username"`
		Guest    bool   `json:"guest"`
	}
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &guest) != nil || !guest.Guest || guest.Token == "" || guest.Username != "guest_archer_42" {
		t.Fatal(w.Code, w.Body.String())
	}
	if w = ladderCall(t, a.me, "GET", "/", guest.Token, nil, false); w.Code != 200 {
		t.Fatal("guest session", w.Body.String())
	}
	for _, token := range []string{"alice", guest.Token} {
		if w = ladderCall(t, a.socialRoom, "GET", "/", token, nil, false); w.Code != 200 {
			t.Fatal("enter chat", w.Body.String())
		}
	}
	if w = ladderCall(t, a.socialMessage, "POST", "/", guest.Token, map[string]string{"text": "hello from demo"}, false); w.Code != 200 {
		t.Fatal("send", w.Body.String())
	}
	w = ladderCall(t, a.socialRoom, "GET", "/", "alice", nil, false)
	var room struct {
		Messages []struct {
			From, Text string
			Guest      bool
		}
		Players []struct {
			Name  string
			Guest bool
		}
	}
	if json.Unmarshal(w.Body.Bytes(), &room) != nil || len(room.Messages) != 1 || room.Messages[0].Text != "hello from demo" || !room.Messages[0].Guest {
		t.Fatal("guest not visible", w.Body.String())
	}
	if w = ladderCall(t, a.socialMessage, "POST", "/", "alice", map[string]string{"to": guest.Username, "text": "welcome"}, false); w.Code != 200 {
		t.Fatal("whisper to guest", w.Body.String())
	}
	w = ladderCall(t, a.socialRoom, "GET", "/?channel=dm&peer=alice", guest.Token, nil, false)
	var guestRoom struct {
		Messages []struct{ From, To, Text string }
	}
	if json.Unmarshal(w.Body.Bytes(), &guestRoom) != nil || len(guestRoom.Messages) != 1 || guestRoom.Messages[0].Text != "welcome" {
		t.Fatal("guest did not receive whisper", w.Body.String())
	}
	if w = ladderCall(t, a.socialBio, "POST", "/", guest.Token, map[string]string{"bio": "temporary bio"}, false); w.Code != 200 {
		t.Fatal("guest bio", w.Body.String())
	}
	if w = ladderCall(t, a.socialRelation, "POST", "/", "alice", map[string]string{"name": guest.Username, "action": "friend"}, false); w.Code != 200 {
		t.Fatal("guest friend request", w.Body.String())
	}
	if err := a.persist(); err != nil {
		t.Fatal(err)
	}
	accounts, err := os.ReadFile(a.dbPath)
	if err != nil || strings.Contains(string(accounts), guest.UserID) {
		t.Fatal("demo account persisted", err)
	}
	social, err := os.ReadFile(a.social.path)
	if err != nil || strings.Contains(string(social), guest.UserID) || strings.Contains(string(social), "temporary bio") {
		t.Fatal("demo social data persisted", err)
	}
	if w = ladderCall(t, a.profile, "POST", "/", guest.Token, map[string]string{"name": "alice"}, false); w.Code != 403 {
		t.Fatal("guest renamed", w.Code)
	}
	if w = ladderCall(t, a.ladderEnqueue, "POST", "/", guest.Token, map[string]any{"game_id": gameWarcraft1, "race": 0, "content_profile": "remastered-content-v3", "simulation_id": strings.Repeat("a", 64)}, false); w.Code != 403 {
		t.Fatal("guest entered ranked", w.Code, w.Body.String())
	}
	if w = ladderCall(t, a.logout, "POST", "/", guest.Token, nil, false); w.Code != 200 {
		t.Fatal("guest logout", w.Code)
	}
	if w = ladderCall(t, a.me, "GET", "/", guest.Token, nil, false); w.Code != 401 {
		t.Fatal("guest token not revoked", w.Code)
	}
}

func TestDemoJoinsAccountHostedGamesInBothEngines(t *testing.T) {
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			a := testSocialService(t)
			a.serviceKey = "service-secret-01234567890123456789"
			w := ladderCall(t, a.guestLogin, "POST", "/", "", map[string]string{"name": "Tester"}, false)
			var guest struct{ Token, Username string }
			if json.Unmarshal(w.Body.Bytes(), &guest) != nil || guest.Token == "" {
				t.Fatal(w.Body.String())
			}
			mux := http.NewServeMux()
			mux.HandleFunc("GET /v1/me", a.me)
			mux.HandleFunc("POST /v1/tickets", a.ticket)
			mux.HandleFunc("POST /internal/redeem", a.redeem)
			auth := httptest.NewServer(mux)
			defer auth.Close()
			sim := strings.Repeat("a", 64)
			profile := "remastered-content-v3"
			g := &gameService{ctx: context.Background(), id: "server", name: "demo-host", gameID: game, online: true, authURL: auth.URL, serviceKey: a.serviceKey, http: auth.Client(), contentProfile: profile, simulationID: sim}
			gateway := httptest.NewServer(g.handler())
			defer gateway.Close()
			b := desktopBridge{ctx: context.Background(), client: auth.Client(), resumeDir: t.TempDir()}
			if _, err := b.useGuest(auth.URL, guest.Token); err != nil {
				t.Fatal("restore demo", err)
			}
			if err := b.join(bridgeRequest{Server: gateway.URL, Auth: auth.URL, GameID: game, ContentProfile: profile, SimulationID: sim}, true); err != nil {
				t.Fatal("join hosted game", err)
			}
			if !g.players[b.slot].Occupied || g.players[b.slot].Name != guest.Username {
				t.Fatal("wrong guest identity", g.players[b.slot])
			}
		})
	}
}

func TestDemoNameCollisionDoesNotClaimRegisteredIdentity(t *testing.T) {
	a := testSocialService(t)
	a.users["registered"] = account{ID: "registered", Name: "guest_tester"}
	w := ladderCall(t, a.guestLogin, "POST", "/", "", map[string]string{"name": "Tester"}, false)
	var session struct {
		Username string `json:"username"`
		Token    string `json:"token"`
	}
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &session) != nil || session.Username == "guest_tester" || !strings.HasPrefix(session.Username, "guest_tester_") {
		t.Fatal("demo claimed registered name", w.Body.String())
	}
	w = ladderCall(t, a.profile, "POST", "/", "alice", map[string]string{"name": "guest_impersonator"}, false)
	if w.Code != 400 {
		t.Fatal("reserved demo prefix accepted", w.Code)
	}
}
