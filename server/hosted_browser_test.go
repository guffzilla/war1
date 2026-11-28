package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
)

func TestHostedBrowserCreateAndDirectJoinBothGames(t *testing.T) {
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			a := testSocialService(t)
			a.serviceKey = "service-secret-01234567890123456789"
			mux := http.NewServeMux()
			mux.HandleFunc("GET /v1/me", a.me)
			mux.HandleFunc("POST /v1/tickets", a.ticket)
			mux.HandleFunc("POST /internal/redeem", a.redeem)
			auth := httptest.NewServer(mux)
			defer auth.Close()
			const profile = "remastered-content-v3"
			sim := strings.Repeat("a", 64)
			games := make([]*gameService, 2)
			endpoints := make([]string, 2)
			for i := range games {
				g := &gameService{ctx: context.Background(), id: token(), name: "Unused Capacity", gameID: game, online: true, authURL: auth.URL, serviceKey: a.serviceKey, http: auth.Client(), contentProfile: profile, simulationID: sim}
				games[i] = g
				gateway := httptest.NewServer(g.handler())
				defer gateway.Close()
				endpoints[i] = gateway.URL
			}
			directory := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				rows := make([]gameListing, 0)
				for i, g := range games {
					g.mu.Lock()
					rows = append(rows, g.listing(endpoints[i]))
					g.mu.Unlock()
				}
				reply(w, 200, map[string]any{"games": rows})
			}))
			defer directory.Close()
			newPlayer := func(name string) (*desktopBridge, bridgeRequest) {
				w := ladderCall(t, a.guestLogin, "POST", "/", "", map[string]string{"name": name}, false)
				var session sessionResult
				if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &session) != nil || session.Token == "" {
					t.Fatal(w.Body.String())
				}
				b := &desktopBridge{ctx: context.Background(), client: auth.Client(), resumeDir: t.TempDir()}
				return b, bridgeRequest{Server: directory.URL, Auth: auth.URL, GameID: game, ContentProfile: profile, SimulationID: sim, GuestMode: true, GuestToken: session.Token}
			}
			first, q := newPlayer("Host")
			rows, err := first.browseHosted(q, false)
			if err != nil || len(rows) != 0 {
				t.Fatal("idle infrastructure leaked into game browser", rows, err)
			}
			if err = first.createHosted(q); err != nil {
				t.Fatal("Create Game", err)
			}
			if first.slot != games[0].host || games[0].name != "guest_host's Game" {
				t.Fatal("creator was not named host", first.slot, games[0].name)
			}
			rows, err = first.browseHosted(q, false)
			if err != nil || len(rows) != 1 || rows[0].Players != 1 || rows[0].Name != "guest_host's Game" {
				t.Fatal("created room not listed", rows, err)
			}
			second, q2 := newPlayer("Joiner")
			if _, err = second.useGuest(q2.Auth, q2.GuestToken); err != nil {
				t.Fatal(err)
			}
			q2.Server = rows[0].URL
			if err = second.join(q2, true); err != nil {
				t.Fatal("Join Game should enter directly with launcher identity", err)
			}
			if second.slot == first.slot || !games[0].players[second.slot].Occupied {
				t.Fatal("join did not allocate a separate player")
			}
			q2.Create = true
			if err = second.join(q2, true); err == nil {
				t.Fatal("Create Game stole an occupied room")
			}
			if games[0].host != first.slot || games[0].name != "guest_host's Game" {
				t.Fatal("failed create changed host or name")
			}
			third, q3 := newPlayer("OtherHost")
			if err = third.createHosted(q3); err != nil {
				t.Fatal("independent room", err)
			}
			fourth, q4 := newPlayer("NoRoom")
			if err = fourth.createHosted(q4); err == nil || !strings.Contains(err.Error(), "occupied") {
				t.Fatal("capacity must return an actionable error", err)
			}
			first.leave()
			second.leave()
			third.leave()
		})
	}
}

func TestHostedCreateClaimIsAtomic(t *testing.T) {
	a := testSocialService(t)
	a.serviceKey = "service-secret-01234567890123456789"
	mux := http.NewServeMux()
	mux.HandleFunc("GET /v1/me", a.me)
	mux.HandleFunc("POST /v1/tickets", a.ticket)
	mux.HandleFunc("POST /internal/redeem", a.redeem)
	auth := httptest.NewServer(mux)
	defer auth.Close()
	g := &gameService{ctx: context.Background(), id: "room", gameID: gameWarcraft1, online: true, authURL: auth.URL, serviceKey: a.serviceKey, http: auth.Client(), contentProfile: "remastered-content-v3", simulationID: strings.Repeat("a", 64)}
	gateway := httptest.NewServer(g.handler())
	defer gateway.Close()
	var group sync.WaitGroup
	results := make(chan error, 2)
	for _, name := range []string{"First", "Second"} {
		w := ladderCall(t, a.guestLogin, "POST", "/", "", map[string]string{"name": name}, false)
		var session sessionResult
		_ = json.Unmarshal(w.Body.Bytes(), &session)
		b := &desktopBridge{ctx: context.Background(), client: auth.Client(), resumeDir: t.TempDir()}
		if _, err := b.useGuest(auth.URL, session.Token); err != nil {
			t.Fatal(err)
		}
		group.Add(1)
		go func(b *desktopBridge) {
			defer group.Done()
			results <- b.join(bridgeRequest{Server: gateway.URL, Auth: auth.URL, GameID: gameWarcraft1, ContentProfile: g.contentProfile, SimulationID: g.simulationID, Create: true}, true)
		}(b)
	}
	group.Wait()
	close(results)
	success := 0
	for err := range results {
		if err == nil {
			success++
		}
	}
	if success != 1 {
		t.Fatal("exactly one creator must claim a room", success)
	}
}
