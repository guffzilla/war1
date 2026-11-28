package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func recoveryGame(game string) *gameService {
	return &gameService{ctx: context.Background(), id: "recovery-test", gameID: game, contentProfile: "remastered-content-v3", simulationID: strings.Repeat("a", 64), winnerTeam: -1}
}
func TestCasualLANRejoinUsesPrivateCredentialAndRotatesSession(t *testing.T) {
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			g := recoveryGame(game)
			gateway := httptest.NewServer(g.handler())
			defer gateway.Close()
			dir := t.TempDir()
			q := bridgeRequest{Server: gateway.URL, GameID: game, Name: "Alice", ContentProfile: g.contentProfile, SimulationID: g.simulationID}
			b := desktopBridge{ctx: context.Background(), client: gateway.Client(), resumeDir: dir}
			if err := b.join(q, false); err != nil {
				t.Fatal(err)
			}
			oldToken := b.matchToken
			g.running = true
			attacker := desktopBridge{ctx: context.Background(), client: gateway.Client(), resumeDir: t.TempDir()}
			if err := attacker.join(q, false); err == nil {
				t.Fatal("name alone reclaimed another player's seat")
			}
			resumed := desktopBridge{ctx: context.Background(), client: gateway.Client(), resumeDir: dir}
			if err := resumed.join(q, false); err != nil {
				t.Fatal("saved credential failed", err)
			}
			if resumed.slot != b.slot || resumed.matchToken == oldToken || g.players[0].Name != "Alice" {
				t.Fatal("seat or identity changed")
			}
			if ladderCall(t, g.getState, "GET", "/", oldToken, nil, false).Code != 401 {
				t.Fatal("old connection retained control")
			}
			if ladderCall(t, g.getState, "GET", "/", resumed.matchToken, nil, false).Code != 200 {
				t.Fatal("new connection cannot read state")
			}
			rows := []discoveredServer{{GameID: game, Server: g.id, URL: gateway.URL, Status: "in_progress"}}
			resumed.markRejoinable(rows, game)
			if !rows[0].CanRejoin {
				t.Fatal("browser does not offer rejoin")
			}
			resumed.leave()
			again := desktopBridge{ctx: context.Background(), client: gateway.Client(), resumeDir: dir}
			if err := again.join(q, false); err == nil {
				t.Fatal("explicit surrender was undone")
			}
		})
	}
}
func TestCasualHostedRejoinUsesFreshAccountTicket(t *testing.T) {
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			a := testSocialService(t)
			a.serviceKey = "rejoin-service-secret-0123456789012345"
			mux := http.NewServeMux()
			mux.HandleFunc("POST /v1/tickets", a.ticket)
			mux.HandleFunc("POST /internal/redeem", a.redeem)
			auth := httptest.NewServer(mux)
			defer auth.Close()
			g := recoveryGame(game)
			g.online = true
			g.authURL = auth.URL
			g.serviceKey = a.serviceKey
			g.http = auth.Client()
			gateway := httptest.NewServer(g.handler())
			defer gateway.Close()
			q := bridgeRequest{Server: gateway.URL, Auth: auth.URL, GameID: game, ContentProfile: g.contentProfile, SimulationID: g.simulationID}
			first := desktopBridge{ctx: context.Background(), client: auth.Client(), authURL: auth.URL, authToken: "alice", resumeDir: t.TempDir()}
			if err := first.join(q, true); err != nil {
				t.Fatal(err)
			}
			g.running = true
			second := desktopBridge{ctx: context.Background(), client: auth.Client(), authURL: auth.URL, authToken: "alice", resumeDir: t.TempDir()}
			if err := second.join(q, true); err != nil {
				t.Fatal("account could not reclaim seat", err)
			}
			impostor := desktopBridge{ctx: context.Background(), client: auth.Client(), authURL: auth.URL, authToken: "bob", resumeDir: t.TempDir()}
			if err := impostor.join(q, true); err == nil {
				t.Fatal("different account reclaimed a seat")
			}
			g.members[second.slot].LastSeen = time.Now().Add(-46 * time.Second)
			if err := second.join(q, true); err == nil {
				t.Fatal("expired grace period accepted")
			}
		})
	}
}
func TestListingUsesArmyModeAndRankedAccessPolicy(t *testing.T) {
	g := recoveryGame(gameWarcraft2)
	g.maps = []workerMap{{Slots: [8]bool{true, true}, StartSlots: [8]bool{true, true, true, true, true, true, true, true}}}
	g.players[0] = player{Occupied: true}
	g.players[1] = player{Occupied: true}
	g.settings.Army = 1
	row := g.listing("http://127.0.0.1:4283")
	if row.PlayerCapacity != 8 || !row.CanJoin {
		t.Fatal("worker-mode capacity wrong", row)
	}
	g.settings.Army = 0
	row = g.listing("")
	if row.PlayerCapacity != 2 || row.CanJoin {
		t.Fatal("map-army capacity wrong", row)
	}
	g.ranked = true
	g.running = true
	row = g.listing("")
	if row.CanJoin || row.CanObserve || !row.Ranked {
		t.Fatal("ranked listing advertises unsupported access", row)
	}
}
func TestExecutionReceiptsPersistUntilAcknowledgedAndBoundBacklog(t *testing.T) {
	g := deliveryGame()
	for seq := uint64(1); seq <= 200; seq++ {
		g.members[0].Acks = append(g.members[0].Acks, orderAck{Sequence: seq, Accepted: seq != 1, Tick: seq})
	}
	g.members[0].LastAckSequence = 200
	g.members[0].Unacknowledged = 200
	gateway := httptest.NewServer(g.handler())
	defer gateway.Close()
	b := desktopBridge{ctx: context.Background(), client: gateway.Client(), server: gateway.URL, matchToken: "session", pendingCommandAcks: map[uint64]bool{1: true}}
	// Dropping a snapshot must not remove any server-side receipt.
	_, _ = b.pollState()
	if len(g.members[0].Acks) != 200 {
		t.Fatal("fetch discarded undelivered receipts")
	}
	raw, err := b.pollState()
	if err != nil {
		t.Fatal(err)
	}
	out := b.collectCommandAcks(raw)
	if len(out) != 1 || out[0].Sequence != 1 || out[0].Accepted || b.ackCursor != 200 || len(b.pendingCommandAcks) != 0 {
		t.Fatal("old rejection lost", out, b.ackCursor)
	}
	if _, err = b.pollState(); err != nil {
		t.Fatal(err)
	}
	if len(g.members[0].Acks) != 0 || g.members[0].Unacknowledged != 0 {
		t.Fatal("acknowledged receipts retained")
	}
	g.members[0].Unacknowledged = 512
	orders := map[string]any{"request_id": 1, "orders": []any{map[string]any{"command": 1, "entity": 1}}}
	if ladderCall(t, g.command, "POST", "/", "session", orders, false).Code != 429 {
		t.Fatal("unbounded outstanding receipt backlog")
	}
	if ladderCall(t, g.getState, "GET", "/?acks_through=999", "session", nil, false).Code != 400 {
		t.Fatal("future receipt cursor accepted")
	}
}
func TestRankedHeartbeatExpiryVoidsAndReleasesAllPlayers(t *testing.T) {
	a := testSocialService(t)
	a.serviceKey = "lease-service-secret-0123456789012345"
	match := ladderMatch{ID: "lease-test", GameID: gameWarcraft1, Server: "ranked", Players: [2]string{"alice", "bob"}}
	if err := a.ladder.register(match); err != nil {
		t.Fatal(err)
	}
	a.ladderQueue.assigned = map[string]ladderAssignment{}
	for _, user := range match.Players {
		a.ladderQueue.assigned[user] = ladderAssignment{MatchID: match.ID, GameID: match.GameID, Server: match.Server, Created: time.Now()}
	}
	req := map[string]string{"game_id": match.GameID, "server": match.Server, "match_id": match.ID}
	if ladderCall(t, a.ladderHeartbeat, "POST", "/", "wrong", req, true).Code != 401 {
		t.Fatal("unauthorized heartbeat accepted")
	}
	if w := ladderCall(t, a.ladderHeartbeat, "POST", "/", a.serviceKey, req, true); w.Code != 200 {
		t.Fatal(w.Body.String())
	}
	if err := a.expireRankedAssignmentsLocked(time.Now().Add(30 * time.Second)); err != nil || len(a.ladderQueue.assigned) != 2 {
		t.Fatal("healthy match expired", err)
	}
	if err := a.expireRankedAssignmentsLocked(time.Now().Add(rankedLeaseDuration + time.Second)); err != nil {
		t.Fatal(err)
	}
	if len(a.ladderQueue.assigned) != 0 || !a.ladder.data.Matches[match.ID].Finished || a.ladder.data.Matches[match.ID].Winner != -2 {
		t.Fatal("dead match still blocks queue")
	}
	if a.ladder.standing(gameWarcraft1, "alice").Games != 0 {
		t.Fatal("void changed ratings")
	}
	late := rankedResult{MatchID: match.ID, Server: match.Server, Winner: 0}
	w := ladderCall(t, a.ladderFinish, "POST", "/", a.serviceKey, late, true)
	var completed ladderMatch
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &completed) != nil || completed.Winner != -2 {
		t.Fatal("late outbox could award win or could not retire", w.Body.String())
	}
	reloaded, err := newLadderStore(filepath.Clean(a.ladder.path))
	if err != nil || reloaded.data.Matches[match.ID].Winner != -2 {
		t.Fatal("void not durable", err)
	}
}

func TestAuthRestartRestoresLiveMatchLease(t *testing.T) {
	a := testSocialService(t)
	match := ladderMatch{ID: "surviving-match", GameID: gameWarcraft2, Server: "ranked", URL: "http://127.0.0.1:4283", Players: [2]string{"alice", "bob"}, MapID: hashText("map"), MapName: "Custom map"}
	if err := a.ladder.register(match); err != nil {
		t.Fatal(err)
	}
	// The match may be hours old when auth restarts; age is not evidence that
	// its still-running game gateway has died.
	old := a.ladder.data.Matches[match.ID]
	old.CreatedAt = time.Now().Add(-4 * time.Hour)
	a.ladder.data.Matches[match.ID] = old
	now := time.Now()
	a.restoreRankedAssignments(now)
	if err := a.expireRankedAssignmentsLocked(now.Add(30 * time.Second)); err != nil || len(a.ladderQueue.assigned) != 2 {
		t.Fatal("auth restart voided live match", err)
	}
	if a.ladderQueue.assigned["alice"].MapID != match.MapID {
		t.Fatal("restored assignment lost map identity")
	}
	if err := a.expireRankedAssignmentsLocked(now.Add(rankedLeaseDuration + time.Second)); err != nil || len(a.ladderQueue.assigned) != 0 {
		t.Fatal("orphaned restored match did not expire", err)
	}
}

func TestResumeSecretScopeAllowsOnlyLocalListenerAliases(t *testing.T) {
	if !resumeEndpointsMatch("http://127.0.0.1:4283", "http://localhost:4283") {
		t.Fatal("LAN host could not rejoin its own listener alias")
	}
	for _, other := range []string{"http://localhost:4284", "https://localhost:4283", "http://192.0.2.10:4283"} {
		if resumeEndpointsMatch("http://127.0.0.1:4283", other) {
			t.Fatal("resume secret crossed endpoint boundary", other)
		}
	}
	b := desktopBridge{resumeDir: t.TempDir()}
	b.saveResume(savedMatchResume{"http://127.0.0.1:4283", "original", gameWarcraft1, "private"})
	if b.savedResume("http://127.0.0.1:4283", "other", gameWarcraft1).Credential != "" {
		t.Fatal("resume secret crossed server identity")
	}
}

func TestExpiredLeaseStopsReturningGatewayAndRetiresOutbox(t *testing.T) {
	a := testSocialService(t)
	a.serviceKey = "lease-service-secret-0123456789012345"
	match := ladderMatch{ID: "expired-gateway", GameID: gameWarcraft1, Server: "ranked", Players: [2]string{"alice", "bob"}}
	if err := a.ladder.register(match); err != nil {
		t.Fatal(err)
	}
	if _, err := a.ladder.finish(match.ID, match.Server, -2); err != nil {
		t.Fatal(err)
	}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /internal/ladder/pending", a.ladderPending)
	mux.HandleFunc("POST /internal/ladder/heartbeat", a.ladderHeartbeat)
	mux.HandleFunc("POST /internal/ladder/finish", a.ladderFinish)
	auth := httptest.NewServer(mux)
	defer auth.Close()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	g := &gameService{ctx: ctx, id: match.Server, gameID: match.GameID, ranked: true, running: true, authURL: auth.URL, http: auth.Client(), serviceKey: a.serviceKey, rankedMatch: &ladderAssignment{MatchID: match.ID, GameID: match.GameID, Server: match.Server, Players: match.Players, Created: time.Now()}, rankedSeats: [8]int{0, 1}, rankedOutbox: filepath.Join(t.TempDir(), "outbox.json")}
	for slot, id := range match.Players {
		g.players[slot] = player{Occupied: true, Name: id, Team: uint8(slot)}
		g.members[slot] = member{UserID: id, LastSeen: time.Now()}
	}
	done := make(chan struct{})
	go func() { defer close(done); g.rankedLoop() }()
	defer func() { cancel(); <-done }()
	deadline := time.Now().Add(5 * time.Second)
	for {
		g.mu.Lock()
		stopped := !g.running && g.finished && g.failure != "" && !g.rankedReporting && g.rankedMatch == nil
		g.mu.Unlock()
		if stopped {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("gateway kept an expired match or outbox alive")
		}
		time.Sleep(10 * time.Millisecond)
	}
	if a.ladder.standing(gameWarcraft1, "alice").Games != 0 {
		t.Fatal("expired gateway awarded ratings")
	}
}
