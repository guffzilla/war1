package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestMapRatingsIsolationDurabilityAndIdempotency(t *testing.T) {
	store, err := newLadderStore(filepath.Join(t.TempDir(), "ladder.json"))
	if err != nil {
		t.Fatal(err)
	}
	idA, idB := hashText("map-a"), hashText("map-b")
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		for _, mode := range []string{"1v1", "2v2", "3v3", "4v4", "ffa"} {
			_, size, _ := ladderMode(mode)
			entrants := make([]ladderEntrant, size)
			for i := range entrants {
				team := i / (size / 2)
				if mode == "ffa" {
					team = i
				}
				entrants[i] = ladderEntrant{UserID: fmt.Sprint(i), Team: team}
			}
			for n := 0; n < 6; n++ {
				id := fmt.Sprintf("%s-%s-%d", game, mode, n)
				mapID := idA
				winner := 0
				if n == 5 {
					mapID = idB
					winner = 1
				}
				m := ladderMatch{ID: id, GameID: game, Server: "ranked", Mode: mode, MapID: mapID, MapName: "Test map", Entrants: entrants, Players: [2]string{"0", "1"}}
				if err := store.register(m); err != nil {
					t.Fatal(err)
				}
				result, err := store.finish(id, "ranked", winner)
				if err != nil {
					t.Fatal(err)
				}
				before := store.mapStanding(game, mode, mapID, "0")
				if _, err = store.finish(id, "ranked", winner); err != nil {
					t.Fatal(err)
				}
				if store.mapStanding(game, mode, mapID, "0") != before {
					t.Fatal("duplicate result changed map MMR")
				}
				if len(result.Entrants) != size || result.Entrants[0].MapBefore < 1 || result.Entrants[0].MapAfter < 1 {
					t.Fatal("missing map result", result)
				}
			}
			a, b := store.mapStanding(game, mode, idA, "0"), store.mapStanding(game, mode, idB, "0")
			if a.Games != 5 || a.Wins != 5 || a.MMR <= ladderInitialMMR || b.Games != 1 || b.Losses != 1 || b.MMR >= ladderInitialMMR {
				t.Fatal("map results mixed", a, b)
			}
			if len(store.mapLeaderboard(game, mode, idA, 10)) != size || len(store.mapLeaderboard(game, mode, idB, 10)) != 0 {
				t.Fatal("placement isolation")
			}
		}
	}
	reloaded, err := newLadderStore(store.path)
	if err != nil {
		t.Fatal(err)
	}
	if reloaded.mapStanding(gameWarcraft1, "1v1", idA, "0") != store.mapStanding(gameWarcraft1, "1v1", idA, "0") {
		t.Fatal("map standings lost on restart")
	}
	m := ladderMatch{ID: "void", GameID: gameWarcraft1, Server: "ranked", MapID: idA, Players: [2]string{"0", "1"}}
	if err = store.register(m); err != nil {
		t.Fatal(err)
	}
	old := store.mapStanding(gameWarcraft1, "1v1", idA, "0")
	if _, err = store.finish("void", "ranked", -2); err != nil {
		t.Fatal(err)
	}
	if store.mapStanding(gameWarcraft1, "1v1", idA, "0") != old {
		t.Fatal("void match changed map rating")
	}
	m.ID = "failure"
	if err = store.register(m); err != nil {
		t.Fatal(err)
	}
	blocker := filepath.Join(t.TempDir(), "file")
	if err = os.WriteFile(blocker, []byte("block"), 0600); err != nil {
		t.Fatal(err)
	}
	store.path = filepath.Join(blocker, "ladder.json")
	if _, err = store.finish("failure", "ranked", 0); err == nil {
		t.Fatal("expected failed commit")
	}
	if store.mapStanding(gameWarcraft1, "1v1", idA, "0") != old || store.data.Matches["failure"].Finished {
		t.Fatal("failed commit mutated state")
	}
}
func TestRankedMapPoolAndMapMMRMatchmaking(t *testing.T) {
	a := testSocialService(t)
	a.serviceKey = "service-secret-01234567890123456789"
	a.ladderQueue = ladderQueue{entries: map[string]ladderQueueEntry{}, assigned: map[string]ladderAssignment{}}
	mapID := hashText("test-map")
	option := rankedMapOption{ID: mapID, Name: "Mine preview", GameID: gameWarcraft1, Index: 5, MaxPlayers: 2, Seats: [8]int{0, 1}, Preview: mapPreview{Width: 64, Height: 64, Terrain: strings.Repeat("1", 4096), Markers: []mapMarker{{Kind: "gold", X: 10, Y: 20, Owner: 4, Amount: 50000}}}}
	claim := map[string]any{"game_id": gameWarcraft1, "server": "ranked", "url": "http://127.0.0.1:4283", "content_profile": "remastered-content-v3", "simulation_id": strings.Repeat("a", 64), "max_players": 2, "maps": []rankedMapOption{option}}
	for _, user := range []string{"alice", "bob"} {
		w := ladderCall(t, a.ladderEnqueue, "POST", "/", user, map[string]any{"game_id": gameWarcraft1, "mode": "1v1", "content_profile": "remastered-content-v3", "simulation_id": strings.Repeat("a", 64)}, false)
		if w.Code != 200 {
			t.Fatal(w.Body.String())
		}
	}
	a.ladder.data.MapStandings = map[string]ladderStanding{ladderMapKey(gameWarcraft1, "1v1", mapID, "bob"): {UserID: "bob", GameID: gameWarcraft1, Mode: "1v1", MapID: mapID, MMR: 1250}}
	w := ladderCall(t, a.ladderClaim, "POST", "/", a.serviceKey, claim, true)
	var response struct {
		Status     string
		Assignment ladderAssignment
	}
	if json.Unmarshal(w.Body.Bytes(), &response) != nil || response.Status != "empty" {
		t.Fatal("matchmaking ignored map MMR", w.Code, w.Body.String())
	}
	for id, e := range a.ladderQueue.entries {
		e.Queued = time.Now().Add(-120 * time.Second)
		a.ladderQueue.entries[id] = e
	}
	w = ladderCall(t, a.ladderClaim, "POST", "/", a.serviceKey, claim, true)
	if json.Unmarshal(w.Body.Bytes(), &response) != nil || response.Status != "matched" || response.Assignment.MapID != mapID || response.Assignment.MapIndex != 5 {
		t.Fatal("map assignment lost", w.Code, w.Body.String())
	}
	if _, err := a.ladder.finish(response.Assignment.MatchID, "ranked", 0); err != nil {
		t.Fatal(err)
	}
	profile := ladderCall(t, a.socialProfileView, "GET", "/?name=alice", "bob", nil, false)
	var records struct {
		Maps    []socialMapRecord `json:"map_records"`
		Matches []socialMatch     `json:"matches"`
	}
	if json.Unmarshal(profile.Body.Bytes(), &records) != nil || len(records.Maps) != 1 || records.Maps[0].MapID != mapID || records.Maps[0].MapName != "Mine preview" || len(records.Matches) != 1 || records.Matches[0].MapID != mapID || records.Matches[0].MapMMRChange == 0 {
		t.Fatal("profile lost map ratings or history", profile.Body.String())
	}
	w = ladderCall(t, a.ladderLeaderboard, "GET", "/?game_id=warcraft1&mode=1v1&map_id="+mapID, "", nil, false)
	var board struct{ Maps []rankedMapOption }
	if json.Unmarshal(w.Body.Bytes(), &board) != nil || len(board.Maps) != 1 || len(board.Maps[0].Preview.Markers) != 1 {
		t.Fatal("map catalog/preview missing", w.Code, w.Body.String())
	}
}
