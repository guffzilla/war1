package main

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"testing"
	"time"
)

func TestLadderResults(t *testing.T) {
	path := filepath.Join(t.TempDir(), "ladder.json")
	s, e := newLadderStore(path)
	if e != nil {
		t.Fatal(e)
	}
	for i := 0; i < 5; i++ {
		id := string(rune('a' + i))
		if e = s.register(ladderMatch{ID: id, GameID: gameWarcraft1, Server: "ranked-1", Players: [2]string{"alice", "bob"}}); e != nil {
			t.Fatal(e)
		}
		m, e := s.finish(id, "ranked-1", 0)
		if e != nil {
			t.Fatal(e)
		}
		if _, e = s.finish(id, "ranked-1", 0); e != nil {
			t.Fatal(e)
		}
		if _, e = s.finish(id, "ranked-1", 1); e == nil {
			t.Fatal("conflicting result accepted")
		}
		if m.Before[0] >= m.After[0] || m.Before[1] <= m.After[1] {
			t.Fatal(m)
		}
	}
	a, b := s.standing(gameWarcraft1, "alice"), s.standing(gameWarcraft1, "bob")
	if a.Wins != 5 || b.Losses != 5 || a.MMR <= b.MMR || s.standing(gameWarcraft2, "alice").Games != 0 {
		t.Fatal(a, b)
	}
	if league, _ := ladderLeague(a); league == "Placement" {
		t.Fatal("placement failed")
	}
	if e = s.register(ladderMatch{ID: "void", GameID: gameWarcraft1, Server: "ranked-1", Players: [2]string{"alice", "bob"}}); e != nil {
		t.Fatal(e)
	}
	if _, e = s.finish("void", "ranked-1", -2); e != nil {
		t.Fatal(e)
	}
	if s.standing(gameWarcraft1, "alice") != a {
		t.Fatal("void changed rating")
	}
	reloaded, e := newLadderStore(path)
	if e != nil || reloaded.standing(gameWarcraft1, "alice") != a {
		t.Fatal("reload failed", e)
	}
	if len(reloaded.leaderboard(gameWarcraft1, 10)) != 2 || len(reloaded.leaderboard(gameWarcraft2, 10)) != 0 {
		t.Fatal("leaderboard isolation failed")
	}
}
func ladderCall(t *testing.T, h http.HandlerFunc, method, path, credential string, input any, service bool) *httptest.ResponseRecorder {
	t.Helper()
	var b []byte
	if input != nil {
		b, _ = json.Marshal(input)
	}
	r := httptest.NewRequest(method, path, bytes.NewReader(b))
	if service {
		r.Header.Set("X-Service-Key", credential)
	} else if credential != "" {
		r.Header.Set("Authorization", "Bearer "+credential)
	}
	w := httptest.NewRecorder()
	h(w, r)
	return w
}
func TestRankedQueueAndAuthenticatedResult(t *testing.T) {
	s, e := newLadderStore(filepath.Join(t.TempDir(), "ladder.json"))
	if e != nil {
		t.Fatal(e)
	}
	secret := "service-secret-01234567890123456789"
	a := &authService{serviceKey: secret, users: map[string]account{"a": {ID: "a", Name: "alice"}, "b": {ID: "b", Name: "bob"}}, sessions: map[[32]byte]authSession{}, tickets: map[[32]byte]joinTicket{}, devices: map[string]deviceGrant{}, flows: map[[32]byte]*browserFlow{}, states: map[[32]byte]*browserFlow{}, ladder: s, ladderQueue: ladderQueue{entries: map[string]ladderQueueEntry{}, assigned: map[string]ladderAssignment{}}}
	for _, id := range []string{"a", "b"} {
		a.sessions[digest(id)] = authSession{User: id, Expires: time.Now().Add(time.Hour)}
	}
	profile := "remastered-content-v3"
	sim := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	entry := map[string]any{"game_id": gameWarcraft1, "race": 0, "content_profile": profile, "simulation_id": sim}
	if w := ladderCall(t, a.ladderEnqueue, "POST", "/", "", entry, false); w.Code != 401 {
		t.Fatal(w.Code)
	}
	for _, id := range []string{"a", "b"} {
		w := ladderCall(t, a.ladderEnqueue, "POST", "/", id, entry, false)
		if w.Code != 200 {
			t.Fatal(w.Code, w.Body.String())
		}
	}
	claim := map[string]string{"game_id": gameWarcraft1, "server": "ranked-1", "url": "http://127.0.0.1:4283", "content_profile": profile, "simulation_id": sim}
	w := ladderCall(t, a.ladderClaim, "POST", "/", secret, claim, true)
	var response struct {
		Status     string           `json:"status"`
		Assignment ladderAssignment `json:"assignment"`
	}
	if e = json.Unmarshal(w.Body.Bytes(), &response); e != nil || response.Status != "matched" {
		t.Fatal(w.Body.String(), e)
	}
	if w = ladderCall(t, a.ladderCancel, "DELETE", "/", "a", nil, false); w.Code != 409 {
		t.Fatal("assigned player cancelled", w.Code)
	}
	result := rankedResult{MatchID: response.Assignment.MatchID, Server: "ranked-1", Winner: 0}
	if w = ladderCall(t, a.ladderFinish, "POST", "/", "", result, true); w.Code != 401 {
		t.Fatal("untrusted result accepted")
	}
	if w = ladderCall(t, a.ladderFinish, "POST", "/", secret, result, true); w.Code != 200 {
		t.Fatal(w.Code, w.Body.String())
	}
	if s.standing(gameWarcraft1, response.Assignment.Players[0]).Wins != 1 {
		t.Fatal("winner not recorded")
	}
}
func TestRankedOutbox(t *testing.T) {
	if e := rankedWriteResult(filepath.Join(t.TempDir(), "result.json"), rankedResult{MatchID: "m", Server: "s", Winner: 1}); e != nil {
		t.Fatal(e)
	}
}

func TestRankedRatingPresentationUsesCommittedPlayerResults(t *testing.T) {
	store, err := newLadderStore(filepath.Join(t.TempDir(), "ratings.json"))
	if err != nil {
		t.Fatal(err)
	}
	secret := "service-secret-01234567890123456789"
	a := &authService{serviceKey: secret, ladder: store, ladderQueue: ladderQueue{assigned: map[string]ladderAssignment{}}}
	m := ladderMatch{ID: "display", GameID: gameWarcraft1, Server: "ranked", Players: [2]string{"a", "b"}}
	if err = store.register(m); err != nil {
		t.Fatal(err)
	}
	assignment := &ladderAssignment{MatchID: m.ID, GameID: m.GameID, Server: m.Server, Players: m.Players}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /internal/ladder/finish", a.ladderFinish)
	auth := httptest.NewServer(mux)
	defer auth.Close()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	g := &gameService{ctx: ctx, id: "ranked", gameID: gameWarcraft1, online: true, ranked: true, rankedMatch: assignment, rankedSeats: [8]int{0, 1}, rankedOutbox: filepath.Join(t.TempDir(), "outbox.json"), authURL: auth.URL, serviceKey: secret, http: auth.Client(), finished: true}
	for slot, id := range []string{"a", "b"} {
		g.players[slot] = player{Occupied: true, Name: id, Team: uint8(slot)}
		g.members[slot] = member{UserID: id, Token: digest("token-" + id), LastSeen: time.Now()}
	}
	g.mu.Lock()
	g.reportRankedLocked(1)
	g.mu.Unlock()
	deadline := time.Now().Add(3 * time.Second)
	for {
		g.mu.Lock()
		pending := g.rankedReporting
		g.mu.Unlock()
		if !pending {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("result was not committed")
		}
		time.Sleep(10 * time.Millisecond)
	}
	for slot, id := range []string{"a", "b"} {
		w := ladderCall(t, g.getState, "GET", "/", "token-"+id, nil, false)
		var state struct {
			Result rankedRatingDisplay `json:"ranked_result"`
		}
		if err = json.Unmarshal(w.Body.Bytes(), &state); err != nil || state.Result.Status != "ready" {
			t.Fatal(w.Code, w.Body.String(), err)
		}
		standing := store.standing(gameWarcraft1, id)
		if state.Result.Before != ladderInitialMMR || state.Result.After != standing.MMR || state.Result.Delta != standing.MMR-ladderInitialMMR || slot == 0 && state.Result.Delta >= 0 || slot == 1 && state.Result.Delta <= 0 {
			t.Fatal("incorrect rating", id, state.Result, standing)
		}
	}
}

func TestMultiplayerLadderIsolationAndResults(t *testing.T) {
	path := filepath.Join(t.TempDir(), "ladder.json")
	s, err := newLadderStore(path)
	if err != nil {
		t.Fatal(err)
	}
	for _, mode := range []string{"2v2", "3v3", "4v4", "ffa"} {
		_, size, _ := ladderMode(mode)
		entrants := make([]ladderEntrant, size)
		for i := range entrants {
			team := i / (size / 2)
			if mode == "ffa" {
				team = i
			}
			entrants[i] = ladderEntrant{UserID: string(rune('a' + i)), Team: team}
		}
		m := ladderMatch{ID: mode, GameID: gameWarcraft1, Server: "ranked", Mode: mode, Entrants: entrants}
		if err = s.register(m); err != nil {
			t.Fatal(mode, err)
		}
		if _, err = s.finish(mode, "ranked", 0); err != nil {
			t.Fatal(mode, err)
		}
		if _, err = s.finish(mode, "ranked", 0); err != nil {
			t.Fatal("idempotency", err)
		}
		winner, loser := s.standingMode(gameWarcraft1, mode, "a"), s.standingMode(gameWarcraft1, mode, string(rune('a'+size-1)))
		if winner.Wins != 1 || loser.Losses != 1 || winner.MMR <= ladderInitialMMR || loser.MMR >= ladderInitialMMR {
			t.Fatal(mode, winner, loser)
		}
		if s.standingMode(gameWarcraft2, mode, "a").Games != 0 {
			t.Fatal("game ratings leaked", mode)
		}
	}
	if s.standing(gameWarcraft1, "a").Games != 0 {
		t.Fatal("mode ratings leaked into 1v1")
	}
	reloaded, err := newLadderStore(path)
	if err != nil || reloaded.standingMode(gameWarcraft1, "ffa", "a").Wins != 1 {
		t.Fatal("reload", err)
	}
}

func TestMultiplayerLadderRejectsMalformedTeams(t *testing.T) {
	s, err := newLadderStore(filepath.Join(t.TempDir(), "ladder.json"))
	if err != nil {
		t.Fatal(err)
	}
	m := ladderMatch{ID: "bad", GameID: gameWarcraft1, Server: "ranked", Mode: "2v2", Entrants: []ladderEntrant{{UserID: "a"}, {UserID: "b"}, {UserID: "c"}, {UserID: "d", Team: 1}}}
	if s.register(m) == nil {
		t.Fatal("unbalanced teams accepted")
	}
	m.Mode = "ffa"
	if s.register(m) == nil {
		t.Fatal("undersized FFA accepted")
	}
}

func TestFreeForAllLastSeatCanWin(t *testing.T) {
	s, err := newLadderStore(filepath.Join(t.TempDir(), "ladder.json"))
	if err != nil {
		t.Fatal(err)
	}
	m := ladderMatch{ID: "ffa", GameID: gameWarcraft2, Server: "ranked", Mode: "ffa"}
	for i := 0; i < 8; i++ {
		m.Entrants = append(m.Entrants, ladderEntrant{UserID: string(rune('a' + i)), Team: i})
	}
	if err = s.register(m); err != nil {
		t.Fatal(err)
	}
	if _, err = s.finish(m.ID, m.Server, 7); err != nil {
		t.Fatal(err)
	}
	if got := s.standingMode(gameWarcraft2, "ffa", "h"); got.Wins != 1 {
		t.Fatal(got)
	}
	if got := s.standingMode(gameWarcraft2, "ffa", "a"); got.Losses != 1 {
		t.Fatal(got)
	}
}

func TestPartyQueuesTogetherAndCannotSplit(t *testing.T) {
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		for i, mode := range []string{"2v2", "3v3", "4v4"} {
			t.Run(game+"/"+mode, func(t *testing.T) { testPartyQueuesTogether(t, game, mode, i+2) })
		}
	}
}

func testPartyQueuesTogether(t *testing.T, game, mode string, teamSize int) {
	s, err := newLadderStore(filepath.Join(t.TempDir(), "ladder.json"))
	if err != nil {
		t.Fatal(err)
	}
	secret := "service-secret-01234567890123456789"
	a := &authService{serviceKey: secret, users: map[string]account{}, sessions: map[[32]byte]authSession{}, tickets: map[[32]byte]joinTicket{}, devices: map[string]deviceGrant{}, flows: map[[32]byte]*browserFlow{}, states: map[[32]byte]*browserFlow{}, ladder: s, ladderQueue: ladderQueue{entries: map[string]ladderQueueEntry{}, assigned: map[string]ladderAssignment{}}}
	for _, id := range []string{"a", "b", "c", "d", "e", "f", "g", "h", "i"} {
		a.users[id] = account{ID: id, Name: "player_" + id}
		a.sessions[digest(id)] = authSession{User: id, Expires: time.Now().Add(time.Hour)}
	}
	w := ladderCall(t, a.ladderPartyCreate, "POST", "/", "a", map[string]string{"game_id": game, "mode": mode}, false)
	var created struct {
		Code string `json:"party_code"`
	}
	if json.Unmarshal(w.Body.Bytes(), &created) != nil || created.Code == "" {
		t.Fatal(w.Code, w.Body.String())
	}
	profile := "remastered-content-v3"
	sim := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	enqueue := func(id, code string) int {
		return ladderCall(t, a.ladderEnqueue, "POST", "/", id, map[string]any{"game_id": game, "mode": mode, "party_code": code, "content_profile": profile, "simulation_id": sim}, false).Code
	}
	for i := 0; i < teamSize-1; i++ {
		if enqueue(string(rune('a'+i)), created.Code) != 200 {
			t.Fatal("enqueue party")
		}
	}
	for i := teamSize; i < 2*teamSize; i++ {
		if enqueue(string(rune('a'+i)), "") != 200 {
			t.Fatal("enqueue opponent")
		}
	}
	claim := map[string]any{"game_id": game, "server": "ranked", "url": "http://127.0.0.1:4283", "content_profile": profile, "simulation_id": sim, "max_players": 8}
	w = ladderCall(t, a.ladderClaim, "POST", "/", secret, claim, true)
	var response struct {
		Status     string           `json:"status"`
		Assignment ladderAssignment `json:"assignment"`
	}
	_ = json.Unmarshal(w.Body.Bytes(), &response)
	if response.Status != "empty" {
		t.Fatal("incomplete party was matched", w.Body.String())
	}
	poll := ladderCall(t, a.ladderPoll, "GET", "/", "a", nil, false)
	var status struct {
		Members []string `json:"party_members"`
		Size    int      `json:"party_size"`
		Ready   bool     `json:"party_ready"`
	}
	if json.Unmarshal(poll.Body.Bytes(), &status) != nil || status.Size != teamSize || len(status.Members) != teamSize-1 || status.Ready {
		t.Fatal("incorrect waiting roster", poll.Body.String())
	}
	incompatible := ladderCall(t, a.ladderEnqueue, "POST", "/", string(rune('a'+teamSize-1)), map[string]any{"game_id": game, "mode": mode, "party_code": created.Code, "content_profile": profile, "simulation_id": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}, false)
	if incompatible.Code != 409 {
		t.Fatal("incompatible party accepted", incompatible.Code, incompatible.Body.String())
	}
	// Active party searches must survive the original invite expiration.
	party := a.ladderQueue.parties[created.Code]
	party.Expires = time.Now().Add(time.Second)
	a.ladderQueue.parties[created.Code] = party
	_ = ladderCall(t, a.ladderPoll, "GET", "/", "a", nil, false)
	if time.Until(a.ladderQueue.parties[created.Code].Expires) < 14*time.Minute {
		t.Fatal("active party expired")
	}
	if enqueue(string(rune('a'+teamSize-1)), created.Code) != 200 {
		t.Fatal("joining party failed")
	}
	poll = ladderCall(t, a.ladderPoll, "GET", "/", "a", nil, false)
	if json.Unmarshal(poll.Body.Bytes(), &status) != nil || !status.Ready || len(status.Members) != teamSize {
		t.Fatal("complete party not ready", poll.Body.String())
	}
	if enqueue("i", created.Code) != 409 {
		t.Fatal("overfull party accepted")
	}
	w = ladderCall(t, a.ladderClaim, "POST", "/", secret, claim, true)
	_ = json.Unmarshal(w.Body.Bytes(), &response)
	if response.Status != "matched" {
		t.Fatal(w.Body.String())
	}
	team := -1
	counts := map[int]int{}
	for _, e := range response.Assignment.Entrants {
		counts[e.Team]++
		if e.UserID < string(rune('a'+teamSize)) {
			if team < 0 {
				team = e.Team
			} else if team != e.Team {
				t.Fatal("party split", response.Assignment)
			}
		}
	}
	if len(response.Assignment.Entrants) != 2*teamSize || counts[0] != teamSize || counts[1] != teamSize {
		t.Fatal("unbalanced teams", response.Assignment)
	}
}

func TestFFAPlacementChangesRatingBySurvivalOrder(t *testing.T) {
	path := filepath.Join(t.TempDir(), "ladder.json")
	s, err := newLadderStore(path)
	if err != nil {
		t.Fatal(err)
	}
	m := ladderMatch{ID: "placed", GameID: gameWarcraft1, Server: "ranked", Mode: "ffa"}
	for i := 0; i < 8; i++ {
		m.Entrants = append(m.Entrants, ladderEntrant{UserID: string(rune('a' + i)), Team: i})
	}
	if err = s.register(m); err != nil {
		t.Fatal(err)
	}
	result := rankedResult{MatchID: m.ID, Server: m.Server, Winner: 7, Placements: [8]uint64{1, 2, 3, 4, 5, 6, 7, 8}, Forfeits: []string{"a"}}
	if _, err = s.finishResult(result); err != nil {
		t.Fatal(err)
	}
	for i := 1; i < 8; i++ {
		prev := s.standingMode(gameWarcraft1, "ffa", string(rune('a'+i-1))).MMR
		current := s.standingMode(gameWarcraft1, "ffa", string(rune('a'+i))).MMR
		if current <= prev {
			t.Fatal("placement ratings not ordered", i, prev, current)
		}
	}
	reloaded, err := newLadderStore(path)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = reloaded.finishResult(result); err != nil {
		t.Fatal("replayed durable result", err)
	}
	if reloaded.standingMode(gameWarcraft1, "ffa", "a").Games != 1 {
		t.Fatal("result applied twice")
	}
	result.Placements[0] = 2
	if _, err = s.finishResult(result); err == nil {
		t.Fatal("conflicting placement accepted")
	}
}

func TestTeamForfeitDoesNotEndOrRewardThePlayer(t *testing.T) {
	s, err := newLadderStore(filepath.Join(t.TempDir(), "ladder.json"))
	if err != nil {
		t.Fatal(err)
	}
	m := ladderMatch{ID: "team", GameID: gameWarcraft1, Server: "ranked", Mode: "2v2", Entrants: []ladderEntrant{{UserID: "a", Team: 0}, {UserID: "b", Team: 0}, {UserID: "c", Team: 1}, {UserID: "d", Team: 1}}}
	if err = s.register(m); err != nil {
		t.Fatal(err)
	}
	if _, err = s.finishResult(rankedResult{MatchID: m.ID, Server: m.Server, Winner: 0, Forfeits: []string{"a"}}); err != nil {
		t.Fatal(err)
	}
	if a := s.standingMode(gameWarcraft1, "2v2", "a"); a.Losses != 1 || a.MMR >= ladderInitialMMR {
		t.Fatal("forfeit rewarded", a)
	}
	if b := s.standingMode(gameWarcraft1, "2v2", "b"); b.Wins != 1 || b.MMR <= ladderInitialMMR {
		t.Fatal("remaining teammate not rewarded", b)
	}
}

func TestSimultaneousForfeitsDoNotAwardDraws(t *testing.T) {
	s, err := newLadderStore(filepath.Join(t.TempDir(), "ladder.json"))
	if err != nil {
		t.Fatal(err)
	}
	m := ladderMatch{ID: "draw", GameID: gameWarcraft1, Server: "ranked", Players: [2]string{"a", "b"}}
	if err = s.register(m); err != nil {
		t.Fatal(err)
	}
	if _, err = s.finishResult(rankedResult{MatchID: m.ID, Server: m.Server, Winner: -1, Forfeits: []string{"a", "b"}}); err != nil {
		t.Fatal(err)
	}
	for _, id := range []string{"a", "b"} {
		v := s.standing(gameWarcraft1, id)
		if v.Losses != 1 || v.Draws != 0 || v.MMR >= ladderInitialMMR {
			t.Fatal(id, v)
		}
	}
}

func TestRankedQueueReservesFullModeAndHonorsCapacity(t *testing.T) {
	s, err := newLadderStore(filepath.Join(t.TempDir(), "ladder.json"))
	if err != nil {
		t.Fatal(err)
	}
	secret := "service-secret-01234567890123456789"
	a := &authService{serviceKey: secret, users: map[string]account{}, sessions: map[[32]byte]authSession{}, tickets: map[[32]byte]joinTicket{}, devices: map[string]deviceGrant{}, flows: map[[32]byte]*browserFlow{}, states: map[[32]byte]*browserFlow{}, ladder: s, ladderQueue: ladderQueue{entries: map[string]ladderQueueEntry{}, assigned: map[string]ladderAssignment{}}}
	profile := "remastered-content-v3"
	sim := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	for i := 0; i < 8; i++ {
		id := string(rune('a' + i))
		a.users[id] = account{ID: id, Name: "player_" + id}
		a.sessions[digest(id)] = authSession{User: id, Expires: time.Now().Add(time.Hour)}
		w := ladderCall(t, a.ladderEnqueue, "POST", "/", id, map[string]any{"game_id": gameWarcraft1, "mode": "4v4", "content_profile": profile, "simulation_id": sim}, false)
		if w.Code != 200 {
			t.Fatal(w.Body.String())
		}
	}
	claim := map[string]any{"game_id": gameWarcraft1, "server": "ranked", "url": "http://127.0.0.1:4283", "content_profile": profile, "simulation_id": sim, "max_players": 6}
	w := ladderCall(t, a.ladderClaim, "POST", "/", secret, claim, true)
	var response struct {
		Status     string           `json:"status"`
		Assignment ladderAssignment `json:"assignment"`
	}
	if json.Unmarshal(w.Body.Bytes(), &response) != nil || response.Status != "empty" {
		t.Fatal("undersized server claimed match", w.Body.String())
	}
	claim["max_players"] = 8
	w = ladderCall(t, a.ladderClaim, "POST", "/", secret, claim, true)
	if json.Unmarshal(w.Body.Bytes(), &response) != nil || response.Status != "matched" || len(response.Assignment.Entrants) != 8 {
		t.Fatal(w.Body.String())
	}
	var teams [2]int
	for _, entrant := range response.Assignment.Entrants {
		teams[entrant.Team]++
		if _, ok := a.ladderQueue.assigned[entrant.UserID]; !ok {
			t.Fatal("missing assignment", entrant.UserID)
		}
	}
	if teams != [2]int{4, 4} {
		t.Fatal("unbalanced teams", teams)
	}
	for _, entrant := range response.Assignment.Entrants {
		w = ladderCall(t, a.ladderCancel, "DELETE", "/", entrant.UserID, nil, false)
		if w.Code != 409 {
			t.Fatal("assigned player cancelled", w.Code)
		}
	}
	w = ladderCall(t, a.ladderFinish, "POST", "/", secret, rankedResult{MatchID: response.Assignment.MatchID, Server: "ranked", Winner: 1}, true)
	if w.Code != 200 || len(a.ladderQueue.assigned) != 0 {
		t.Fatal("assignments not released", w.Body.String())
	}
}

func TestRankedGatewayBindsAssignmentAndReportsForfeit(t *testing.T) {
	store, e := newLadderStore(filepath.Join(t.TempDir(), "ratings.json"))
	if e != nil {
		t.Fatal(e)
	}
	secret := "service-secret-01234567890123456789"
	a := &authService{serviceKey: secret, users: map[string]account{"a": {ID: "a", Name: "alice"}, "b": {ID: "b", Name: "bob"}, "x": {ID: "x", Name: "intruder"}}, sessions: map[[32]byte]authSession{}, tickets: map[[32]byte]joinTicket{}, devices: map[string]deviceGrant{}, flows: map[[32]byte]*browserFlow{}, states: map[[32]byte]*browserFlow{}, ladder: store, ladderQueue: ladderQueue{entries: map[string]ladderQueueEntry{}, assigned: map[string]ladderAssignment{}}}
	for _, id := range []string{"a", "b", "x"} {
		a.sessions[digest("session-"+id)] = authSession{User: id, Expires: time.Now().Add(time.Hour)}
		a.tickets[digest("ticket-"+id)] = joinTicket{Session: digest("session-" + id), Audience: "ranked-1", Expires: time.Now().Add(time.Minute)}
	}
	match := ladderMatch{ID: "match-1", GameID: gameWarcraft1, Server: "ranked-1", Players: [2]string{"a", "b"}}
	if e = store.register(match); e != nil {
		t.Fatal(e)
	}
	assignment := ladderAssignment{MatchID: match.ID, GameID: match.GameID, Server: match.Server, Players: match.Players, Races: [2]uint8{0, 1}, Created: time.Now()}
	a.ladderQueue.assigned["a"] = assignment
	a.ladderQueue.assigned["b"] = assignment
	mux := http.NewServeMux()
	mux.HandleFunc("POST /internal/redeem", a.redeem)
	mux.HandleFunc("POST /internal/ladder/finish", a.ladderFinish)
	auth := httptest.NewServer(mux)
	defer auth.Close()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	sim := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	profile := "remastered-content-v3"
	g := &gameService{ctx: ctx, id: "ranked-1", gameID: gameWarcraft1, online: true, ranked: true, rankedMatch: &assignment, rankedSeats: [8]int{0, 1}, rankedOutbox: filepath.Join(t.TempDir(), "result.json"), authURL: auth.URL, serviceKey: secret, http: auth.Client(), contentProfile: profile, simulationID: sim, settings: settings{Map: 5}}
	join := func(ticket string) *httptest.ResponseRecorder {
		return ladderCall(t, g.join, "POST", "/v1/join", "", map[string]string{"game_id": gameWarcraft1, "ticket": ticket, "content_profile": profile, "simulation_id": sim}, false)
	}
	if w := join("ticket-x"); w.Code != 403 {
		t.Fatal("unassigned account joined", w.Code, w.Body.String())
	}
	w := join("ticket-a")
	if w.Code != 200 {
		t.Fatal(w.Code, w.Body.String())
	}
	var joined struct {
		Token string `json:"token"`
		Slot  int    `json:"slot"`
	}
	if e = json.Unmarshal(w.Body.Bytes(), &joined); e != nil || joined.Slot != 0 {
		t.Fatal(e, w.Body.String())
	}
	// A new account ticket replaces the previous connection on the same seat.
	a.tickets[digest("ticket-reconnect")] = joinTicket{Session: digest("session-a"), Audience: "ranked-1", Expires: time.Now().Add(time.Minute)}
	reconnected := join("ticket-reconnect")
	if reconnected.Code != 200 {
		t.Fatal("reconnect", reconnected.Code, reconnected.Body.String())
	}
	if e = json.Unmarshal(reconnected.Body.Bytes(), &joined); e != nil || joined.Slot != 0 {
		t.Fatal("reconnected seat", e)
	}
	w = ladderCall(t, g.changePlayer, "PATCH", "/v1/player", joined.Token, map[string]any{"race": 1, "team": 1, "ready": false}, false)
	if w.Code != 403 {
		t.Fatal("ranked player changed settings", w.Code)
	}
	g.mu.Lock()
	g.players[1] = player{Occupied: true, Name: "bob", Team: 1, Ready: true}
	g.members[1] = member{UserID: "b", LastSeen: time.Now()}
	g.running = true
	g.forfeitRankedLocked(0)
	if !g.running || !g.members[0].Forfeited || len(g.rankedSurrenders) != 1 {
		t.Fatal("forfeit must leave the match running until simulated")
	}
	g.applyReply(workerReply{Finished: true, WinnerTeam: 1, Tick: 1})
	g.mu.Unlock()
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		g.mu.Lock()
		pending := g.rankedReporting
		g.mu.Unlock()
		if !pending {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if got := store.standing(gameWarcraft1, "b"); got.Wins != 1 {
		t.Fatal("forfeit not recorded", got)
	}
	if got := store.standing(gameWarcraft1, "a"); got.Losses != 1 {
		t.Fatal("forfeit loss not recorded", got)
	}
}
