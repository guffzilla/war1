package main

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestSocialTestPlayersAreIsolatedAndInteractive(t *testing.T) {
	a := testSocialService(t)
	a.dbPath = filepath.Join(t.TempDir(), "accounts.json")
	if err := a.addSocialTestPlayers(); err != nil {
		t.Fatal(err)
	}
	w := ladderCall(t, a.socialRoom, "GET", "/", "alice", nil, false)
	var room struct {
		Players []struct {
			Name string `json:"name"`
			Test bool   `json:"test"`
		} `json:"players"`
		Requests []string `json:"requests"`
	}
	if json.Unmarshal(w.Body.Bytes(), &room) != nil || len(room.Players) != 4 || len(room.Requests) != 1 {
		t.Fatal("fixture room", w.Body.String())
	}
	tests := 0
	for _, p := range room.Players {
		if p.Test {
			tests++
		}
	}
	if tests != 3 {
		t.Fatal("test labels missing", w.Body.String())
	}
	w = ladderCall(t, a.socialMessage, "POST", "/", "alice", map[string]string{"to": "test_mage", "text": "hello"}, false)
	if w.Code != 200 {
		t.Fatal(w.Body.String())
	}
	w = ladderCall(t, a.socialRoom, "GET", "/?channel=dm&peer=test_mage", "alice", nil, false)
	var chat struct {
		Messages []struct {
			From, To, Text string
			Test           bool
		} `json:"messages"`
	}
	if json.Unmarshal(w.Body.Bytes(), &chat) != nil || len(chat.Messages) != 2 || chat.Messages[1].From != "test_mage" || !chat.Messages[1].Test || chat.Messages[1].To != "alice" {
		t.Fatal("whisper reply", w.Body.String())
	}
	w = ladderCall(t, a.socialProfileView, "GET", "/?name=test_mage", "alice", nil, false)
	var profile struct {
		Test    bool           `json:"test"`
		Records []socialRecord `json:"records"`
	}
	if json.Unmarshal(w.Body.Bytes(), &profile) != nil || !profile.Test || len(profile.Records) != 10 || profile.Records[0].Games == 0 {
		t.Fatal("sample profile", w.Body.String())
	}
	w = ladderCall(t, a.socialRelation, "POST", "/", "alice", map[string]string{"name": "test_mage", "action": "friend"}, false)
	if w.Code != 200 || !a.social.profile("alice").Friends["fixture:mage"] {
		t.Fatal("fixture friend", w.Body.String())
	}
	if err := a.persist(); err != nil {
		t.Fatal(err)
	}
	accounts, err := os.ReadFile(a.dbPath)
	if err != nil || strings.Contains(string(accounts), "test_mage") {
		t.Fatal("test account persisted", err)
	}
	social, err := os.ReadFile(a.social.path)
	if err != nil || strings.Contains(string(social), "fixture:mage") {
		t.Fatal("test friendship persisted", err)
	}
	w = ladderCall(t, a.socialRelation, "POST", "/", "alice", map[string]string{"name": "test_mage", "action": "ignore"}, false)
	if w.Code != 200 {
		t.Fatal(w.Body.String())
	}
	w = ladderCall(t, a.socialMessage, "POST", "/", "alice", map[string]string{"to": "test_mage", "text": "blocked"}, false)
	if w.Code != 404 {
		t.Fatal("ignored fixture accepted whisper", w.Code)
	}
}

func TestSocialTestModeRejectsPublicListener(t *testing.T) {
	t.Setenv("WRA_AUTH_SERVICE_KEY", "service-secret-01234567890123456789")
	for _, key := range []string{"WRA_GOOGLE_CLIENT_ID", "WRA_GOOGLE_CLIENT_SECRET", "WRA_DISCORD_CLIENT_ID", "WRA_DISCORD_CLIENT_SECRET"} {
		t.Setenv(key, "")
	}
	err := runAuth(context.Background(), []string{"-listen", "0.0.0.0:0", "-db", filepath.Join(t.TempDir(), "accounts.json"), "-social-test-players"})
	if err == nil || !strings.Contains(err.Error(), "loopback") {
		t.Fatal("public test mode not rejected", err)
	}
}
