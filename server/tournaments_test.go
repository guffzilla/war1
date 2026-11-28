package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"path/filepath"
	"reflect"
	"testing"
)

func tournamentFixture(t *testing.T, mode string, count int) (*authService, string) {
	t.Helper()
	a := testSocialService(t)
	store, err := newTournamentStore(filepath.Join(t.TempDir(), "tournaments.json"))
	if err != nil {
		t.Fatal(err)
	}
	a.tournaments = store
	event := arenaTournament{ID: "event", Name: "Fixture", Game: gameWarcraft2, Mode: mode, Format: "single_elimination", Status: "registration_open", Organizer: "alice", OrganizerName: "alice"}
	users := []string{"alice", "bob", "carol"}
	for i := 0; i < count; i++ {
		user := users[i%len(users)]
		event.Entrants = append(event.Entrants, tournamentEntrant{ID: fmt.Sprintf("team-%d", i), UserID: user, TeamName: user, Members: []tournamentMember{{UserID: user, Name: user, CheckedIn: true}}, Seed: i + 1})
	}
	if err := store.commit(event); err != nil {
		t.Fatal(err)
	}
	return a, event.ID
}

func TestTournamentRejectedStartDoesNotMutateRoster(t *testing.T) {
	a, id := tournamentFixture(t, "2v2", 3)
	before := cloneTournament(a.tournaments.data.Tournaments[id])
	// Only the middle team is full; filtering it into the shared slice used to
	// overwrite the first team even though start returned an error.
	event := a.tournaments.data.Tournaments[id]
	event.Entrants[1].Members = append(event.Entrants[1].Members, tournamentMember{UserID: "fourth", CheckedIn: true})
	a.tournaments.data.Tournaments[id] = event
	before = cloneTournament(event)
	response := ladderCall(t, a.tournamentRoute, http.MethodPost, "/v1/tournaments/"+id+"/start", "alice", map[string]any{}, false)
	if response.Code != 409 {
		t.Fatal(response.Code, response.Body.String())
	}
	if !reflect.DeepEqual(before, a.tournaments.data.Tournaments[id]) {
		t.Fatal("rejected start changed saved rosters")
	}
}

func TestTournamentReportsModerationAndPersistence(t *testing.T) {
	a, id := tournamentFixture(t, "1v1", 2)
	call := func(user, action string, in any, want int) {
		t.Helper()
		w := ladderCall(t, a.tournamentRoute, "POST", "/v1/tournaments/"+id+"/"+action, user, in, false)
		if w.Code != want {
			t.Fatalf("%s %s: %d %s", user, action, w.Code, w.Body.String())
		}
	}
	call("bob", "start", map[string]any{}, 403)
	call("alice", "start", map[string]any{}, 200)
	match := a.tournaments.data.Tournaments[id].Matches[0]
	report := map[string]any{"match_id": match.ID, "winner": match.Players[0]}
	call("carol", "report", report, 403)
	call("alice", "report", report, 200)
	report["winner"] = match.Players[1]
	call("bob", "report", report, 200)
	if a.tournaments.data.Tournaments[id].Matches[0].Status != "disputed" {
		t.Fatal("conflicting reports did not dispute match")
	}
	call("bob", "resolve", report, 403)
	call("alice", "resolve", report, 200)
	event := a.tournaments.data.Tournaments[id]
	if event.Status != "completed" || event.Matches[0].Winner != match.Players[1] || !event.Matches[0].Moderated || len(event.AdminAudit) != 1 {
		t.Fatal("moderated final did not finish event", event)
	}
	restored, err := newTournamentStore(a.tournaments.path)
	if err != nil {
		t.Fatal(err)
	}
	raw, _ := json.Marshal(restored.data)
	original, _ := json.Marshal(a.tournaments.data)
	if string(raw) != string(original) {
		t.Fatal("tournament changed across restart")
	}
}

func TestTournamentBracketByesCorrectionsAndRoundRobin(t *testing.T) {
	for _, count := range []int{2, 3, 4, 5, 8, 16, 64} {
		t.Run(fmt.Sprint(count), func(t *testing.T) {
			event := arenaTournament{Status: "registration_open", Mode: "1v1", Format: "single_elimination"}
			for i := 0; i < count; i++ {
				event.Entrants = append(event.Entrants, tournamentEntrant{ID: fmt.Sprint(i), UserID: fmt.Sprint(i)})
			}
			if err := generateTournamentBracket(&event); err != nil {
				t.Fatal(err)
			}
			for i := range event.Matches {
				if event.Matches[i].Status == "awaiting_result" {
					advanceTournamentWinner(&event, i, event.Matches[i].Players[0])
				}
			}
			if event.Status != "completed" || event.Matches[len(event.Matches)-1].Winner == "" {
				t.Fatal("bracket did not reach final", event)
			}
			for i, m := range event.Matches {
				if m.Players[0] != "" && m.Players[1] != "" && m.Round < event.Matches[len(event.Matches)-1].Round {
					correctCompletedTournamentResult(&event, i, m.Players[1])
					if event.Status != "in_progress" || event.Matches[len(event.Matches)-1].Winner != "" {
						t.Fatal("correction retained invalid downstream final")
					}
					break
				}
			}
		})
	}
	for _, count := range []int{3, 4, 5, 8} {
		event := arenaTournament{Format: "round_robin"}
		for i := 0; i < count; i++ {
			event.Entrants = append(event.Entrants, tournamentEntrant{ID: fmt.Sprint(i)})
		}
		generateRoundRobin(&event)
		pairs := map[[2]string]bool{}
		for i, m := range event.Matches {
			p := m.Players
			if p[0] > p[1] {
				p[0], p[1] = p[1], p[0]
			}
			if p[0] == p[1] || pairs[p] {
				t.Fatal("duplicate round robin pairing", p)
			}
			pairs[p] = true
			advanceTournamentWinner(&event, i, m.Players[0])
		}
		if len(pairs) != count*(count-1)/2 || event.Status != "completed" {
			t.Fatal("incomplete round robin", count, len(pairs))
		}
	}
}
