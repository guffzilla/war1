package main

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func deliveryGame() *gameService {
	g := &gameService{ctx: context.Background(), gameID: gameWarcraft1, running: true}
	g.players[0] = player{Occupied: true, Name: "Alice"}
	g.members[0] = member{Token: digest("session"), LastSeen: time.Now()}
	return g
}
func TestCommandsRetryLostResponseWithoutDuplicateExecution(t *testing.T) {
	g := deliveryGame()
	var calls atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		out := &responseBuffer{header: make(http.Header)}
		g.command(out, r)
		if calls.Add(1) == 1 {
			conn, _, err := w.(http.Hijacker).Hijack()
			if err == nil {
				conn.Close()
			}
			return
		}
		w.WriteHeader(out.status)
		w.Write(out.Bytes())
	}))
	defer server.Close()
	b := desktopBridge{ctx: context.Background(), client: server.Client(), server: server.URL, matchToken: "session"}
	id, seq, err := b.sendCommands(json.RawMessage(`{"orders":[{"command":1,"entity":1,"x":10,"y":11}]}`))
	if err != nil || id != 1 || len(seq) != 1 || len(g.pending) != 1 || calls.Load() != 2 {
		t.Fatal("retry duplicated or lost the command", id, seq, err, len(g.pending), calls.Load())
	}
	if len(b.collectCommandAcks(json.RawMessage(`{"acks":[{"sequence":1,"accepted":false,"tick":2}]}`))) != 1 || len(b.collectCommandAcks(json.RawMessage(`{"acks":[{"sequence":1,"accepted":false,"tick":2}]}`))) != 0 {
		t.Fatal("execution acknowledgment not consumed exactly once")
	}
}
func TestCommandReceiptCollisionAndExpiredReplay(t *testing.T) {
	g := deliveryGame()
	order := map[string]any{"command": 1, "entity": 1, "x": 10, "y": 11}
	call := func(id uint64, value any) int {
		return ladderCall(t, g.command, "POST", "/", "session", map[string]any{"request_id": id, "orders": []any{value}}, false).Code
	}
	if call(1, order) != 202 || call(1, order) != 202 || len(g.pending) != 1 {
		t.Fatal("duplicate command executed")
	}
	if call(1, map[string]any{"command": 1, "entity": 1, "x": 12, "y": 11}) != 409 {
		t.Fatal("ID payload collision accepted")
	}
	for id := uint64(2); id < 140; id++ {
		g.pending = nil
		g.limit = limiter{}
		if call(id, order) != 202 {
			t.Fatal("new ID rejected", id)
		}
	}
	g.pending = nil
	if call(1, order) != 409 || len(g.pending) != 0 {
		t.Fatal("evicted receipt was replayed")
	}
	g.finished = true
	if call(139, order) != 202 {
		t.Fatal("committed receipt unavailable after match end")
	}
}
func TestCasualDepartureSurrendersWithoutStoppingOtherPlayers(t *testing.T) {
	g := deliveryGame()
	g.players[1] = player{Occupied: true, Name: "Bob", Team: 1}
	g.members[1] = member{Token: digest("bob"), LastSeen: time.Now()}
	w := ladderCall(t, g.leave, "POST", "/", "session", nil, false)
	if w.Code != 200 || !g.running || g.failure != "" || !g.members[0].Forfeited || len(g.rankedSurrenders) != 1 || g.host != 1 {
		t.Fatal("casual departure stopped match", w.Body.String(), g.failure)
	}
	if ladderCall(t, g.getState, "GET", "/", "bob", nil, false).Code != 200 || ladderCall(t, g.getState, "GET", "/", "session", nil, false).Code != 401 {
		t.Fatal("remaining/departed session authorization incorrect")
	}
}
func TestCommandDeliveryDoesNotRetryPermanentRejection(t *testing.T) {
	var count atomic.Int32
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { count.Add(1); problem(w, 400, "bad order") }))
	defer s.Close()
	b := desktopBridge{ctx: context.Background(), client: s.Client(), server: s.URL, matchToken: "session"}
	_, _, err := b.sendCommands(json.RawMessage(`{"orders":[{"command":1}]}`))
	if err == nil || count.Load() != 1 {
		t.Fatal("permanent error was retried", err, count.Load())
	}
}
func TestRegisteredCatalogClaimsDoNotUploadMapPreviews(t *testing.T) {
	a := testSocialService(t)
	a.serviceKey = "catalog-test-service-key-0123456789"
	pool := []rankedMapOption{{ID: hashText("pool-map"), GameID: gameWarcraft1, Name: "Pool map", Index: 5, MaxPlayers: 2, Seats: [8]int{0, 1}, Preview: mapPreview{Width: 64, Height: 64, Terrain: strings.Repeat("1", 4096)}}}
	id := rankedCatalogID(pool)
	registration := map[string]any{"game_id": gameWarcraft1, "server": "ranked", "content_profile": "remastered-content-v3", "simulation_id": strings.Repeat("a", 64), "catalog_id": id, "maps": pool}
	w := ladderCall(t, a.ladderCatalog, "POST", "/", a.serviceKey, registration, true)
	if w.Code != 200 {
		t.Fatal(w.Body.String())
	}
	claim := map[string]any{"game_id": gameWarcraft1, "server": "ranked", "url": "http://127.0.0.1:4283", "content_profile": "remastered-content-v3", "simulation_id": strings.Repeat("a", 64), "max_players": 2, "catalog_id": id}
	encoded, _ := json.Marshal(claim)
	if len(encoded) > 1024 || strings.Contains(string(encoded), "terrain") {
		t.Fatal("claim still contains previews")
	}
	for i := 0; i < 3; i++ {
		w = ladderCall(t, a.ladderClaim, "POST", "/", a.serviceKey, claim, true)
		if w.Code != 200 {
			t.Fatal(w.Body.String())
		}
	}
	a.ladderQueue.pools = nil
	w = ladderCall(t, a.ladderClaim, "POST", "/", a.serviceKey, claim, true)
	if w.Code != 409 {
		t.Fatal("forgotten cache was silently accepted", w.Code)
	}
	w = ladderCall(t, a.ladderCatalog, "POST", "/", a.serviceKey, registration, true)
	if w.Code != 200 {
		t.Fatal("catalog could not be registered after auth restart")
	}
}
func TestMatchmakingUsesCommonMapRegardlessOfCatalogOrder(t *testing.T) {
	a := testSocialService(t)
	a.serviceKey = "map-test-service-key-0123456789"
	a.ladderQueue = ladderQueue{entries: map[string]ladderQueueEntry{}, assigned: map[string]ladderAssignment{}}
	ids := []string{hashText("map-a"), hashText("map-b")}
	pool := []rankedMapOption{}
	for i, id := range ids {
		pool = append(pool, rankedMapOption{ID: id, GameID: gameWarcraft1, Name: id, Index: i, MaxPlayers: 2, Seats: [8]int{0, 1}, Preview: mapPreview{Width: 64, Height: 64, Terrain: strings.Repeat("1", 4096)}})
	}
	for _, user := range []string{"alice", "bob"} {
		available := ids
		if user == "bob" {
			available = ids[1:]
		}
		w := ladderCall(t, a.ladderEnqueue, "POST", "/", user, map[string]any{"game_id": gameWarcraft1, "mode": "1v1", "map_ids": available, "content_profile": "warcraft1-remastered-test", "simulation_id": strings.Repeat("a", 64)}, false)
		if w.Code != 200 {
			t.Fatal(w.Body.String())
		}
	}
	w := ladderCall(t, a.ladderClaim, "POST", "/", a.serviceKey, map[string]any{"game_id": gameWarcraft1, "server": "ranked", "url": "http://127.0.0.1:4283", "max_players": 2, "content_profile": "warcraft1-remastered-test", "simulation_id": strings.Repeat("a", 64), "maps": pool}, true)
	var result struct {
		Status     string
		Assignment ladderAssignment
	}
	if json.Unmarshal(w.Body.Bytes(), &result) != nil || result.Status != "matched" || result.Assignment.MapID != ids[1] {
		t.Fatal("did not select the common map", w.Body.String())
	}
}

func TestSnapshotDeadlineReleasesQueuedInput(t *testing.T) {
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		<-r.Context().Done()
	}))
	defer s.Close()
	b := desktopBridge{ctx: context.Background(), client: s.Client(), server: s.URL, matchToken: "session"}
	started := time.Now()
	_, err := b.pollState()
	if err == nil || time.Since(started) > 3*time.Second {
		t.Fatal("stalled snapshot blocked the command queue", err, time.Since(started))
	}
}

func TestReadyRequiresSelectedCustomMapContent(t *testing.T) {
	g := deliveryGame()
	g.running, g.gameID = false, gameWarcraft1
	g.settings.Map = 26
	g.maps = []workerMap{{Index: 26, ID: hashText("selected-map")}}
	for _, id := range []string{"", hashText("different-map")} {
		w := ladderCall(t, g.changePlayer, "PATCH", "/", "session", map[string]any{"ready": true, "map_id": id}, false)
		if w.Code != 409 || g.players[0].Ready {
			t.Fatal("ready accepted missing or different map", w.Code, w.Body.String())
		}
	}
	w := ladderCall(t, g.changePlayer, "PATCH", "/", "session", map[string]any{"ready": true, "map_id": g.maps[0].ID}, false)
	if w.Code != 200 || !g.players[0].Ready {
		t.Fatal("shared map could not ready", w.Code, w.Body.String())
	}
}

func TestRankedGatewayRegistersCatalogOnceAndRecoversForgottenCache(t *testing.T) {
	var registrations, claims atomic.Int32
	finished := make(chan struct{}, 1)
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/internal/ladder/pending":
			reply(w, 200, map[string]any{"matches": []string{}})
		case "/internal/ladder/catalog":
			registrations.Add(1)
			reply(w, 200, map[string]any{})
		case "/internal/ladder/claim":
			raw, _ := io.ReadAll(r.Body)
			var claim struct {
				CatalogID string `json:"catalog_id"`
			}
			if json.Unmarshal(raw, &claim) != nil || claim.CatalogID == "" || len(raw) > 1024 || strings.Contains(string(raw), "terrain") {
				t.Error("gateway still uploads catalog with every claim", string(raw))
			}
			count := claims.Add(1)
			if count <= 3 && registrations.Load() != 1 {
				t.Error("healthy polling registered the catalog more than once")
			}
			if count == 3 {
				problem(w, 409, "catalog forgotten after auth restart")
				return
			}
			reply(w, 200, map[string]string{"status": "idle"})
			if count == 4 {
				finished <- struct{}{}
			}
		default:
			t.Error("unexpected ranked route", r.URL.Path)
			problem(w, 404, "unexpected route")
		}
	}))
	defer s.Close()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	g := &gameService{ctx: ctx, gameID: gameWarcraft1, id: "cache-test", authURL: s.URL, rankedURL: "http://127.0.0.1:4283", http: s.Client(), contentProfile: "remastered-content-v3", simulationID: strings.Repeat("a", 64), rankedOutbox: t.TempDir() + "/outbox.json"}
	g.maps = []workerMap{{ID: hashText("map"), Name: "Test map", Index: 5, Slots: [8]bool{true, true}, Preview: mapPreview{Width: 64, Height: 64, Terrain: strings.Repeat("1", 4096)}}}
	done := make(chan struct{})
	go func() { defer close(done); g.rankedLoop() }()
	defer func() { cancel(); <-done }()
	select {
	case <-finished:
		if registrations.Load() != 2 {
			t.Fatal("forgotten catalog was not registered again")
		}
	case <-time.After(12 * time.Second):
		t.Fatal("gateway did not recover catalog registration")
	}
}
