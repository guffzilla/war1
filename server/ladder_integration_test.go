package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestRealRankedWorkers(t *testing.T) {
	exe := os.Getenv("WCA_LADDER_TEST_EXE")
	if exe == "" {
		t.Skip("set WCA_LADDER_TEST_EXE and the game data paths to run the installed-game integration test")
	}
	exe = filepath.Clean(exe)
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		for _, mode := range []string{"1v1", "2v2", "3v3", "4v4", "ffa"} {
			t.Run(game+"/"+mode, func(t *testing.T) {
				_, size, _ := ladderMode(mode)
				ids := make([]string, size)
				for i := range ids {
					ids[i] = string(rune('a' + i))
				}
				data := os.Getenv("WCA_LADDER_TEST_WAR1_DATA")
				if game == gameWarcraft2 {
					data = os.Getenv("WCA_LADDER_TEST_WAR2_DATA")
				}
				if data == "" {
					t.Skip("game installation path not supplied")
				}
				if _, e := os.Stat(data); e != nil {
					t.Fatal(e)
				}
				store, e := newLadderStore(filepath.Join(t.TempDir(), "ladder.json"))
				if e != nil {
					t.Fatal(e)
				}
				secret := "service-secret-01234567890123456789"
				a := &authService{serviceKey: secret, users: map[string]account{}, sessions: map[[32]byte]authSession{}, tickets: map[[32]byte]joinTicket{}, devices: map[string]deviceGrant{}, flows: map[[32]byte]*browserFlow{}, states: map[[32]byte]*browserFlow{}, ladder: store, ladderQueue: ladderQueue{entries: map[string]ladderQueueEntry{}, assigned: map[string]ladderAssignment{}}}
				for _, id := range ids {
					a.users[id] = account{ID: id, Name: "player_" + id}
					a.sessions[digest("session-"+id)] = authSession{User: id, Expires: time.Now().Add(time.Hour)}
					a.tickets[digest("ticket-"+id)] = joinTicket{Session: digest("session-" + id), Audience: "ranked-" + game, Expires: time.Now().Add(time.Minute)}
				}
				mux := http.NewServeMux()
				mux.HandleFunc("POST /internal/redeem", a.redeem)
				mux.HandleFunc("GET /v1/replays/{match}", a.replayLink)
				mux.HandleFunc("POST /internal/ladder/finish", a.ladderFinish)
				mux.HandleFunc("POST /internal/ladder/pending", a.ladderPending)
				mux.HandleFunc("POST /internal/ladder/claim", a.ladderClaim)
				mux.HandleFunc("POST /internal/ladder/catalog", a.ladderCatalog)
				mux.HandleFunc("POST /internal/ladder/heartbeat", a.ladderHeartbeat)
				auth := httptest.NewServer(mux)
				defer auth.Close()
				ctx, cancel := context.WithCancel(context.Background())
				defer cancel()
				g := &gameService{ctx: ctx, id: "ranked-" + game, name: "test", gameID: game, online: true, ranked: true, rankedOutbox: filepath.Join(t.TempDir(), "outbox.json"), workerPath: exe, dataDir: data, authURL: auth.URL, serviceKey: secret, http: auth.Client(), settings: settings{Map: 5, Speed: 5, Seed: 1, SharedVision: true}, winnerTeam: -1}
				if mode == "1v1" {
					g.replayDirectory = t.TempDir()
				}
				if e = g.prepareContent(); e != nil {
					t.Fatal("worker info", e)
				}
				gateway := httptest.NewServer(g.handler())
				defer gateway.Close()
				g.rankedURL = gateway.URL
				partyCode := ""
				if mode == "2v2" || mode == "3v3" || mode == "4v4" {
					w := ladderCall(t, a.ladderPartyCreate, "POST", "/", "session-a", map[string]string{"game_id": game, "mode": mode}, false)
					var party struct {
						Code string `json:"party_code"`
					}
					if json.Unmarshal(w.Body.Bytes(), &party) != nil || party.Code == "" {
						t.Fatal("create party", w.Body.String())
					}
					partyCode = party.Code
				}
				for i, id := range ids {
					code := ""
					if i < size/2 {
						code = partyCode
					}
					w := ladderCall(t, a.ladderEnqueue, "POST", "/", "session-"+id, map[string]any{"game_id": game, "mode": mode, "party_code": code, "race": 0, "content_profile": g.contentProfile, "simulation_id": g.simulationID}, false)
					if w.Code != 200 {
						t.Fatal(w.Body.String())
					}
				}
				go g.rankedLoop()
				deadline := time.Now().Add(20 * time.Second)
				for {
					g.mu.Lock()
					ready := g.rankedMatch != nil
					g.mu.Unlock()
					if ready {
						break
					}
					if time.Now().After(deadline) {
						t.Fatal("match not assigned")
					}
					time.Sleep(50 * time.Millisecond)
				}
				tokens := make([]string, size)
				for i, id := range ids {
					w := ladderCall(t, g.join, "POST", "/", "", map[string]string{"game_id": game, "ticket": "ticket-" + id, "content_profile": g.contentProfile, "simulation_id": g.simulationID}, false)
					if w.Code != 200 {
						t.Fatal("join", id, w.Code, w.Body.String())
					}
					var x struct {
						Token string `json:"token"`
					}
					json.Unmarshal(w.Body.Bytes(), &x)
					tokens[i] = x.Token
				}
				for {
					g.mu.Lock()
					running, failed := g.running, g.failure
					g.mu.Unlock()
					if running {
						break
					}
					if failed != "" || time.Now().After(deadline) {
						t.Fatal("worker start", failed)
					}
					time.Sleep(50 * time.Millisecond)
				}
				// Wait for a real simulation snapshot, including the optional observer
				// object. Starting alone does not exercise snapshot serialization.
				for {
					g.mu.Lock()
					view, failure := len(g.observerView), g.failure
					g.mu.Unlock()
					if view > 0 {
						break
					}
					if failure != "" || time.Now().After(deadline) {
						t.Fatal("worker snapshot", failure)
					}
					time.Sleep(50 * time.Millisecond)
				}
				// Reclaim the running seat using a fresh, one-use account ticket.
				a.mu.Lock()
				a.tickets[digest("reconnect-a")] = joinTicket{Session: digest("session-a"), Audience: "ranked-" + game, Expires: time.Now().Add(time.Minute)}
				a.mu.Unlock()
				rejoin := ladderCall(t, g.join, "POST", "/", "", map[string]string{"game_id": game, "ticket": "reconnect-a", "content_profile": g.contentProfile, "simulation_id": g.simulationID}, false)
				if rejoin.Code != 200 {
					t.Fatal("reconnect", rejoin.Code, rejoin.Body.String())
				}
				var rejoined struct {
					Token string `json:"token"`
				}
				if json.Unmarshal(rejoin.Body.Bytes(), &rejoined) != nil || rejoined.Token == "" {
					t.Fatal("reconnect token")
				}
				old := ladderCall(t, g.getState, "GET", "/", tokens[0], nil, false)
				if old.Code != 401 {
					t.Fatal("old connection token retained", old.Code)
				}
				tokens[0] = rejoined.Token
				if dir := os.Getenv("WCA_LADDER_FIXTURE_DIR"); dir != "" {
					g.mu.Lock()
					fixture, err := json.Marshal(map[string]any{"op": "poll", "ok": true, "state": g.state(g.rankedSeats[0])})
					g.mu.Unlock()
					if err != nil {
						t.Fatal(err)
					}
					if err = os.WriteFile(filepath.Join(dir, game+"-state.json"), fixture, 0600); err != nil {
						t.Fatal(err)
					}
				}
				g.mu.Lock()
				entrants := append([]ladderEntrant(nil), g.rankedEntrants()...)
				g.mu.Unlock()
				if mode == "2v2" {
					teamA, teamB := -1, -1
					for _, e := range entrants {
						if e.UserID == "a" {
							teamA = e.Team
						}
						if e.UserID == "b" {
							teamB = e.Team
						}
					}
					if teamA < 0 || teamA != teamB {
						t.Fatal("premade split", entrants)
					}
				}
				var winner string
				loserTeam := -1
				if mode == "ffa" {
					winner = entrants[0].UserID
				} else {
					for _, entrant := range entrants {
						if entrant.UserID == ids[0] {
							loserTeam = entrant.Team
						}
					}
					for _, entrant := range entrants {
						if entrant.Team != loserTeam {
							winner = entrant.UserID
							break
						}
					}
				}
				leftCount := 0
				for _, entrant := range entrants {
					if mode == "ffa" && entrant.UserID == winner || mode != "ffa" && entrant.Team != loserTeam {
						continue
					}
					index := int([]rune(entrant.UserID)[0] - 'a')
					w := ladderCall(t, g.leave, "POST", "/", tokens[index], nil, false)
					if w.Code != 200 {
						t.Fatal("leave", entrant.UserID, w.Code, w.Body.String())
					}
					leftCount++
					if mode != "ffa" && size > 2 && leftCount == 1 {
						for {
							g.mu.Lock()
							pending := len(g.rankedSurrenders)
							running := g.running
							failure := g.failure
							g.mu.Unlock()
							if !running || failure != "" {
								t.Fatal("one teammate ended the match", failure)
							}
							if pending == 0 {
								break
							}
							if time.Now().After(deadline) {
								t.Fatal("surrender was not processed")
							}
							time.Sleep(50 * time.Millisecond)
						}
					}
					if mode == "ffa" {
						for {
							g.mu.Lock()
							eliminated := g.rankedEliminated[entrant.Team] > 0
							finished := g.finished
							failure := g.failure
							g.mu.Unlock()
							if eliminated || finished {
								break
							}
							if failure != "" || time.Now().After(deadline) {
								t.Fatal("elimination", failure)
							}
							time.Sleep(50 * time.Millisecond)
						}
					}
				}
				for {
					s := store.standingMode(game, mode, winner)
					if s.Wins == 1 {
						break
					}
					if time.Now().After(deadline) {
						g.mu.Lock()
						t.Logf("running=%v finished=%v failure=%q tick=%d eliminations=%v reporting=%v", g.running, g.finished, g.failure, g.tick, g.rankedEliminated, g.rankedReporting)
						g.mu.Unlock()
						t.Fatal("result not recorded", s)
					}
					time.Sleep(50 * time.Millisecond)
				}
				loser := ids[0]
				if mode == "ffa" {
					loser = entrants[1].UserID
				}
				history := store.history(winner, 1)
				if len(history) != 1 || !validMapID(history[0].MapID) || history[0].MapName == "" {
					t.Fatal("ranked match lost its map identity", history)
				}
				mapRating := store.mapStanding(game, mode, history[0].MapID, winner)
				if mapRating.Wins != 1 || mapRating.Games != 1 || mapRating.MMR <= ladderInitialMMR {
					t.Fatal("real match did not commit map MMR", mapRating)
				}
				if len(store.mapProfile(winner)) != 1 {
					t.Fatal("map result missing from profile")
				}
				if store.standingMode(game, mode, loser).Losses != 1 {
					t.Fatal("loser not recorded")
				}
				winnerIndex := int([]rune(winner)[0] - 'a')
				for {
					response := ladderCall(t, g.getState, "GET", "/", tokens[winnerIndex], nil, false)
					var state struct {
						RankedResult struct {
							Status string `json:"status"`
							Before int    `json:"before"`
							After  int    `json:"after"`
							Delta  int    `json:"delta"`
						} `json:"ranked_result"`
					}
					if response.Code == 200 && json.Unmarshal(response.Body.Bytes(), &state) == nil && state.RankedResult.Status == "ready" {
						if state.RankedResult.Before != ladderInitialMMR || state.RankedResult.After != store.standingMode(game, mode, winner).MMR || state.RankedResult.Delta != state.RankedResult.After-state.RankedResult.Before {
							t.Fatal("invalid match rating", state.RankedResult)
						}
						break
					}
					if time.Now().After(deadline) {
						t.Fatal("rating presentation not available", response.Code, response.Body.String())
					}
					time.Sleep(50 * time.Millisecond)
				}
				if mode == "1v1" {
					store.mu.Lock()
					matchID := ""
					for id := range store.data.Matches {
						matchID = id
					}
					store.mu.Unlock()
					ready := time.Now().Add(3 * time.Second)
					for {
						files, _ := os.ReadDir(g.replayDirectory)
						found := false
						for _, file := range files {
							if filepath.Ext(file.Name()) == replayExtension(game) {
								found = true
							}
						}
						if found {
							break
						}
						if time.Now().After(ready) {
							t.Fatal("actual match recording did not finalize")
						}
						time.Sleep(10 * time.Millisecond)
					}
					t.Setenv("WRA_REPLAY_DIR", t.TempDir())
					downloader := desktopBridge{ctx: ctx, client: auth.Client(), authURL: auth.URL, authToken: "session-a"}
					downloaded, downloadGame, err := downloader.fetchReplay(matchID)
					if err != nil || downloadGame != game {
						t.Fatal("actual match replay download failed", err)
					}
					if err = validateDownloadedReplay(downloaded, game, matchID); err != nil {
						t.Fatal("actual match replay was not playable", err)
					}
				}
				if mode == "ffa" {
					store.mu.Lock()
					var completed ladderMatch
					for _, m := range store.data.Matches {
						completed = m
					}
					store.mu.Unlock()
					previous := uint64(0)
					for _, entrant := range entrants[1:] {
						stamp := completed.Placements[entrant.Team]
						if stamp <= previous {
							t.Fatal("elimination order not preserved", completed.Placements)
						}
						previous = stamp
					}
					if completed.Placements[entrants[0].Team] <= previous {
						t.Fatal("winner placement invalid", completed.Placements)
					}
				}
			})
		}
	}
}
