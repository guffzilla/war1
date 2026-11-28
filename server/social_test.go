package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"testing"
	"time"
)

func testSocialService(t *testing.T) *authService {
	t.Helper()
	dir := t.TempDir()
	store, err := newLadderStore(filepath.Join(dir, "ladder.json"))
	if err != nil {
		t.Fatal(err)
	}
	social, err := newSocialState(filepath.Join(dir, "social.json"))
	if err != nil {
		t.Fatal(err)
	}
	a := &authService{users: map[string]account{}, sessions: map[[32]byte]authSession{}, tickets: map[[32]byte]joinTicket{}, devices: map[string]deviceGrant{}, flows: map[[32]byte]*browserFlow{}, states: map[[32]byte]*browserFlow{}, ladder: store, social: social}
	for _, name := range []string{"alice", "bob", "carol"} {
		a.users[name] = account{ID: name, Name: name}
		a.sessions[digest(name)] = authSession{User: name, Expires: time.Now().Add(time.Hour)}
	}
	return a
}

func TestSocialRoutesThroughDesktopBridgeHTTP(t *testing.T) {
	a := testSocialService(t)
	mux := http.NewServeMux()
	a.socialRoutes(mux)
	service := httptest.NewServer(mux)
	defer service.Close()
	b := desktopBridge{ctx: context.Background(), client: service.Client()}
	var room json.RawMessage
	if err := b.request("GET", service.URL, "/v1/social/room?after=0", "alice", nil, &room); err != nil {
		t.Fatal(err)
	}
	if err := b.request("POST", service.URL, "/v1/social/message", "alice", map[string]string{"to": "", "text": "hello from arena"}, nil); err != nil {
		t.Fatal(err)
	}
	if err := b.request("GET", service.URL, "/v1/social/room?after=0", "bob", nil, &room); err != nil {
		t.Fatal(err)
	}
	var result struct {
		Messages []struct {
			Text string `json:"text"`
		} `json:"messages"`
	}
	if json.Unmarshal(room, &result) != nil || len(result.Messages) != 1 || result.Messages[0].Text != "hello from arena" {
		t.Fatal("message did not reach second account", string(room))
	}
}
func socialTestCall(t *testing.T, h http.HandlerFunc, method, path, user string, value any) *httptestResponse {
	t.Helper()
	w := ladderCall(t, h, method, path, user, value, false)
	return &httptestResponse{code: w.Code, body: w.Body.Bytes()}
}

type httptestResponse struct {
	code int
	body []byte
}

func TestSharedSocialWhispersAndIgnore(t *testing.T) {
	a := testSocialService(t)
	for _, u := range []string{"alice", "bob", "carol"} {
		if w := socialTestCall(t, a.socialRoom, "GET", "/", u, nil); w.code != 200 {
			t.Fatal(w.code, string(w.body))
		}
	}
	if w := socialTestCall(t, a.socialMessage, "POST", "/", "alice", map[string]string{"to": "bob", "text": "secret"}); w.code != 200 {
		t.Fatal(w.code, string(w.body))
	}
	if w := socialTestCall(t, a.socialMessage, "POST", "/", "alice", map[string]string{"text": "hello"}); w.code != 200 {
		t.Fatal(w.code, string(w.body))
	}
	for _, tc := range []struct {
		user  string
		count int
	}{{"alice", 1}, {"bob", 1}, {"carol", 1}} {
		w := socialTestCall(t, a.socialRoom, "GET", "/", tc.user, nil)
		var out struct {
			Messages []socialMessage `json:"messages"`
		}
		if json.Unmarshal(w.body, &out) != nil || len(out.Messages) != tc.count {
			t.Fatal(tc.user, string(w.body))
		}
	}
	for _, user := range []string{"alice", "bob"} {
		peer := "alice"
		if user == "alice" {
			peer = "bob"
		}
		w := socialTestCall(t, a.socialRoom, "GET", "/?channel=dm&peer="+peer, user, nil)
		var out struct{ Messages []socialMessage }
		if json.Unmarshal(w.body, &out) != nil || len(out.Messages) != 1 || out.Messages[0].Text != "secret" {
			t.Fatal("missing private conversation", string(w.body))
		}
	}
	// A third player must not see somebody else's private conversation.
	private := socialTestCall(t, a.socialRoom, "GET", "/?channel=dm&peer=alice", "carol", nil)
	var outsider struct{ Messages []socialMessage }
	if json.Unmarshal(private.body, &outsider) != nil || len(outsider.Messages) != 0 {
		t.Fatal("private conversation leaked", string(private.body))
	}
	w := socialTestCall(t, a.socialRelation, "POST", "/", "bob", map[string]string{"name": "alice", "action": "ignore"})
	if w.code != 200 {
		t.Fatal(w.code, string(w.body))
	}
	w = socialTestCall(t, a.socialRoom, "GET", "/", "bob", nil)
	var out struct {
		Messages []socialMessage `json:"messages"`
		Players  []struct {
			Name string `json:"name"`
		} `json:"players"`
	}
	if json.Unmarshal(w.body, &out) != nil || len(out.Messages) != 0 {
		t.Fatal("ignored messages visible", string(w.body))
	}
	for _, p := range out.Players {
		if p.Name == "alice" {
			t.Fatal("ignored player visible")
		}
	}
	w = socialTestCall(t, a.socialMessage, "POST", "/", "alice", map[string]string{"to": "bob", "text": "blocked"})
	if w.code != 404 {
		t.Fatal("ignored whisper accepted", w.code)
	}
	if socialTestCall(t, a.socialRoom, "GET", "/", "", nil).code != 401 {
		t.Fatal("anonymous room accepted")
	}
}
func TestSocialFriendsBiosAndProfilesPersist(t *testing.T) {
	a := testSocialService(t)
	call := func(user, action, target string) int {
		return socialTestCall(t, a.socialRelation, "POST", "/", user, map[string]string{"name": target, "action": action}).code
	}
	if call("alice", "friend", "bob") != 200 || call("bob", "accept", "alice") != 200 {
		t.Fatal("friend flow")
	}
	if !a.social.profile("alice").Friends["bob"] || !a.social.profile("bob").Friends["alice"] {
		t.Fatal("friendship is not mutual")
	}
	w := socialTestCall(t, a.socialBio, "POST", "/", "alice", map[string]string{"bio": "Ready for battle"})
	if w.code != 200 {
		t.Fatal(w.code, string(w.body))
	}
	w = socialTestCall(t, a.socialProfileView, "GET", "/?name=alice", "bob", nil)
	var profile struct {
		Username, Bio string
		Friend        bool
		Records       []struct{ Game, Mode string }
	}
	if err := json.Unmarshal(w.body, &profile); err != nil || profile.Bio != "Ready for battle" || !profile.Friend || len(profile.Records) != 10 {
		t.Fatal(w.code, string(w.body), err)
	}
	loaded, err := newSocialState(a.social.path)
	if err != nil || loaded.profile("alice").Bio != "Ready for battle" || !loaded.profile("bob").Friends["alice"] {
		t.Fatal("social data not persisted", err)
	}
	if call("bob", "ignore", "alice") != 200 || a.social.profile("alice").Friends["bob"] || a.social.profile("bob").Friends["alice"] {
		t.Fatal("ignore did not remove friendship")
	}
	if socialTestCall(t, a.socialProfileView, "GET", "/?name=bob", "alice", nil).code != 404 {
		t.Fatal("ignored profile visible")
	}
}

func TestSocialProfileReportsPlacedLadderPosition(t *testing.T) {
	a := testSocialService(t)
	for i := 0; i < 5; i++ {
		id := string(rune('a' + i))
		if err := a.ladder.register(ladderMatch{ID: id, GameID: gameWarcraft2, Server: "ranked", Players: [2]string{"alice", "bob"}}); err != nil {
			t.Fatal(err)
		}
		if _, err := a.ladder.finish(id, "ranked", 0); err != nil {
			t.Fatal(err)
		}
	}
	w := socialTestCall(t, a.socialProfileView, "GET", "/?name=alice", "bob", nil)
	var result struct {
		Records []struct {
			Game, Mode string
			Rank, Wins int
		}
	}
	if err := json.Unmarshal(w.body, &result); err != nil {
		t.Fatal(err)
	}
	for _, r := range result.Records {
		if r.Game == gameWarcraft2 && r.Mode == "1v1" {
			if r.Rank != 1 || r.Wins != 5 {
				t.Fatal("incorrect ladder rank", r)
			}
			return
		}
	}
	t.Fatal("missing rank record")
}

func TestSocialMessagePaginationDoesNotSkipEvents(t *testing.T) {
	a := testSocialService(t)
	for i := 0; i < 35; i++ {
		a.social.sequence++
		a.social.messages = append(a.social.messages, socialMessage{Sequence: a.social.sequence, From: "alice", Text: "hello", Channel: "general", fromID: "alice"})
	}
	w := socialTestCall(t, a.socialRoom, "GET", "/", "bob", nil)
	var result struct {
		Cursor   uint64
		Messages []socialMessage
	}
	if json.Unmarshal(w.body, &result) != nil || len(result.Messages) != 30 || result.Cursor != 30 {
		t.Fatal("first page", string(w.body))
	}
	w = socialTestCall(t, a.socialRoom, "GET", "/?after=30", "bob", nil)
	result = struct {
		Cursor   uint64
		Messages []socialMessage
	}{}
	if json.Unmarshal(w.body, &result) != nil || len(result.Messages) != 5 || result.Cursor != 35 {
		t.Fatal("second page", string(w.body))
	}
}
