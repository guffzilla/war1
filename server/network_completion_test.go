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
	"time"
)

func TestRankedClaimRetryAndAuthRestartPreserveReservation(t *testing.T) {
	a := testSocialService(t)
	a.serviceKey = "retry-service-key-01234567890123456789"
	a.users["dave"] = account{ID: "dave", Name: "dave"}
	a.sessions[digest("dave")] = authSession{User: "dave", Expires: time.Now().Add(time.Hour)}
	a.ladderQueue = ladderQueue{entries: map[string]ladderQueueEntry{}, assigned: map[string]ladderAssignment{}}
	id := hashText("wide-index-map")
	pool := []rankedMapOption{{ID: id, GameID: gameWarcraft2, Name: "Map", Index: 300, Army: 1, Seats: [8]int{2, 6}, MaxPlayers: 2, Preview: mapPreview{Width: 64, Height: 64, Terrain: strings.Repeat("1", 4096)}}}
	entry := map[string]any{"game_id": gameWarcraft2, "mode": "1v1", "content_profile": "warcraft2-remastered-pud-v1", "simulation_id": strings.Repeat("a", 64), "map_ids": []string{id}}
	enqueue := func() {
		for _, user := range []string{"carol", "dave"} {
			if w := ladderCall(t, a.ladderEnqueue, "POST", "/", user, entry, false); w.Code != 200 {
				t.Fatal(w.Body.String())
			}
		}
	}
	for _, user := range []string{"alice", "bob"} {
		if w := ladderCall(t, a.ladderEnqueue, "POST", "/", user, entry, false); w.Code != 200 {
			t.Fatal(w.Body.String())
		}
	}
	claim := map[string]any{"game_id": gameWarcraft2, "server": "single-gateway", "url": "http://127.0.0.1:4283", "content_profile": "warcraft2-remastered-pud-v1", "simulation_id": strings.Repeat("a", 64), "maps": pool}
	call := func() ladderAssignment {
		w := ladderCall(t, a.ladderClaim, "POST", "/", a.serviceKey, claim, true)
		var out struct {
			Status     string
			Assignment ladderAssignment
		}
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &out) != nil || out.Status != "matched" {
			t.Fatal(w.Body.String())
		}
		return out.Assignment
	}
	first := call()
	enqueue()
	second := call()
	if first.MatchID != second.MatchID || len(a.ladder.data.Matches) != 1 || len(a.ladderQueue.entries) != 2 {
		t.Fatal("retry consumed another match")
	}
	restored, err := newLadderStore(a.ladder.path)
	if err != nil {
		t.Fatal(err)
	}
	a.ladder = restored
	a.restoreRankedAssignments(time.Now())
	enqueue()
	third := call()
	if third.MatchID != first.MatchID || third.MapIndex != 300 || third.Army != 1 || third.Seats != pool[0].Seats || len(a.ladderQueue.entries) != 2 {
		t.Fatal("restart lost original reservation", third)
	}
	claim["simulation_id"] = strings.Repeat("b", 64)
	if w := ladderCall(t, a.ladderClaim, "POST", "/", a.serviceKey, claim, true); w.Code != 409 {
		t.Fatal("changed worker content reused reservation", w.Body.String())
	}
}
func TestForfeitHistoryMatchesRankedLoss(t *testing.T) {
	for _, winner := range []int{0, -1} {
		t.Run(string(rune('a'+winner+1)), func(t *testing.T) {
			a := testSocialService(t)
			a.users["dave"] = account{ID: "dave", Name: "dave"}
			m := ladderMatch{ID: "forfeit", GameID: gameWarcraft1, Server: "ranked", Mode: "2v2", Entrants: []ladderEntrant{{UserID: "alice", Team: 0}, {UserID: "bob", Team: 0}, {UserID: "carol", Team: 1}, {UserID: "dave", Team: 1}}}
			if err := a.ladder.register(m); err != nil {
				t.Fatal(err)
			}
			if _, err := a.ladder.finishResult(rankedResult{MatchID: m.ID, Server: m.Server, Winner: winner, Forfeits: []string{"alice"}}); err != nil {
				t.Fatal(err)
			}
			w := ladderCall(t, a.socialProfileView, "GET", "/?name=alice", "alice", nil, false)
			var profile struct{ Matches []socialMatch }
			if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &profile) != nil || len(profile.Matches) != 1 || profile.Matches[0].Result != "Loss" || a.ladder.standingMode(gameWarcraft1, "2v2", "alice").Losses != 1 {
				t.Fatal("history disagrees with ranked result", w.Body.String())
			}
		})
	}
}
func TestHostedReplayDownloadAndTicketScope(t *testing.T) {
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			a := testSocialService(t)
			a.serviceKey = "replay-service-key-01234567890123456789"
			mux := http.NewServeMux()
			mux.HandleFunc("GET /v1/replays/{match}", a.replayLink)
			mux.HandleFunc("POST /internal/redeem", a.redeem)
			auth := httptest.NewServer(bounded(mux))
			defer auth.Close()
			g := recoveryGame(game)
			g.online = true
			g.authURL = auth.URL
			g.http = auth.Client()
			g.serviceKey = a.serviceKey
			g.replayDirectory = t.TempDir()
			gateway := httptest.NewServer(bounded(g.handler()))
			defer gateway.Close()
			id := "download-" + game
			match := ladderMatch{ID: id, GameID: game, Server: g.id, URL: gateway.URL, Players: [2]string{"alice", "bob"}}
			if err := a.ladder.register(match); err != nil {
				t.Fatal(err)
			}
			b := desktopBridge{ctx: context.Background(), client: auth.Client(), authURL: auth.URL, authToken: "alice"}
			if _, _, err := b.fetchReplay(id); err == nil {
				t.Fatal("live replay was downloadable")
			}
			lobby, _ := json.Marshal(g.publicLobby())
			recorder, err := newReplayRecorder(g.replayDirectory, replayHeader{Version: 1, MatchID: id, GameID: game, ContentProfile: g.contentProfile, SimulationID: g.simulationID, Created: time.Now().Format(time.RFC3339), Lobby: lobby})
			if err != nil {
				t.Fatal(err)
			}
			recorder.append(0, replayFrame{Tick: 0, View: json.RawMessage(`{"slot":0}`)})
			recorder.append(50, replayFrame{Tick: 1, ViewTick: 1, WinnerTeam: 0, Finished: true, View: json.RawMessage(`{"slot":0}`)})
			recorder.close()
			<-recorder.done
			if _, err = a.ladder.finish(id, g.id, 0); err != nil {
				t.Fatal(err)
			}
			var link struct{ URL, Ticket string }
			if err = b.request("GET", auth.URL, "/v1/replays/"+id, "alice", nil, &link); err != nil {
				t.Fatal(err)
			}
			if _, _, err = g.redeem(context.Background(), link.Ticket); err == nil {
				t.Fatal("replay ticket allowed game join")
			}
			req, _ := http.NewRequest("GET", link.URL, nil)
			req.Header.Set("Authorization", "Bearer "+link.Ticket)
			res, err := auth.Client().Do(req)
			if err != nil {
				t.Fatal(err)
			}
			res.Body.Close()
			if res.StatusCode != 200 {
				t.Fatal(res.StatusCode)
			}
			res, err = auth.Client().Do(req)
			if err != nil {
				t.Fatal(err)
			}
			res.Body.Close()
			if res.StatusCode != 401 {
				t.Fatal("ticket reused", res.StatusCode)
			}
			cache := t.TempDir()
			t.Setenv("WRA_REPLAY_DIR", cache)
			path, gotGame, err := b.fetchReplay(id)
			if err != nil || gotGame != game || filepath.Dir(path) != cache {
				t.Fatal("replay did not reach player cache", path, gotGame, err)
			}
			if err = validateDownloadedReplay(path, game, id); err != nil {
				t.Fatal(err)
			}
			if len(listReplays(game)) != 1 {
				t.Fatal("download not available to normal replay browser")
			}
			// Finished, validated recordings remain playable from cache after server cleanup.
			files, _ := os.ReadDir(g.replayDirectory)
			for _, file := range files {
				_ = os.Remove(filepath.Join(g.replayDirectory, file.Name()))
			}
			if cached, _, err := b.fetchReplay(id); err != nil || cached != path {
				t.Fatal("cache was not reused", err)
			}
		})
	}
}

func TestReplayDownloadDoesNotPublishInvalidTransfers(t *testing.T) {
	for _, kind := range []string{"corrupt", "oversize", "truncated"} {
		t.Run(kind, func(t *testing.T) {
			cache := t.TempDir()
			t.Setenv("WRA_REPLAY_DIR", cache)
			source := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if kind == "oversize" {
					w.Header().Set("Content-Length", "1073741825")
				}
				if kind == "truncated" {
					w.Header().Set("Content-Length", "100")
				}
				w.Write([]byte("not a complete recording"))
			}))
			defer source.Close()
			auth := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				reply(w, 200, map[string]string{"game_id": gameWarcraft1, "match_id": "invalid-transfer", "url": source.URL, "ticket": "scoped-ticket"})
			}))
			defer auth.Close()
			b := desktopBridge{ctx: context.Background(), client: auth.Client(), authURL: auth.URL, authToken: "session"}
			if _, _, err := b.fetchReplay("invalid-transfer"); err == nil {
				t.Fatal("invalid recording was accepted")
			}
			if len(listReplays(gameWarcraft1)) != 0 {
				t.Fatal("failed transfer became visible in replay browser")
			}
			partials, _ := os.ReadDir(filepath.Join(cache, ".downloads"))
			if len(partials) != 0 {
				t.Fatal("failed transfer left a partial file")
			}
		})
	}
}
