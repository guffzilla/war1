package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"net/http"
	"os"
	"sort"
	"strings"
	"sync"
	"time"
)

type gameListing struct {
	Ranked           bool   `json:"ranked"`
	Protocol         int    `json:"protocol"`
	GameID           string `json:"game_id"`
	Server           string `json:"server"`
	Name             string `json:"name"`
	URL              string `json:"url"`
	Status           string `json:"status"`
	Accounts         bool   `json:"accounts_required"`
	Players          int    `json:"players"`
	Observers        int    `json:"observers"`
	PlayerCapacity   int    `json:"player_capacity"`
	ObserverCapacity int    `json:"observer_capacity"`
	CanJoin          bool   `json:"can_join"`
	CanObserve       bool   `json:"can_observe"`
}

// Caller holds the game lock; public listings expose no tokens or views.
func (g *gameService) listing(endpoint string) gameListing {
	entry := gameListing{Protocol: protocol, GameID: g.gameID, Ranked: g.ranked, Server: g.id, Name: g.name, URL: endpoint, Accounts: g.online, Status: "hosted", PlayerCapacity: 8, ObserverCapacity: 16}
	if m := g.selectedMap(g.settings.Map); m != nil {
		entry.PlayerCapacity = 0
		for _, enabled := range m.slotsForArmy(g.settings.Army) {
			if enabled {
				entry.PlayerCapacity++
			}
		}
	}
	for _, p := range g.players {
		if p.Occupied {
			entry.Players++
		}
	}
	for _, p := range g.observers {
		if p.Occupied {
			entry.Observers++
		}
	}
	if g.starting {
		entry.Status = "starting"
	} else if g.running {
		entry.Status = "in_progress"
	} else if g.finished {
		entry.Status = "finished"
	} else if g.failure != "" {
		entry.Status = "unavailable"
	}
	entry.CanJoin = !g.ranked && entry.Status == "hosted" && entry.Players < entry.PlayerCapacity
	entry.CanObserve = !g.ranked && (entry.Status == "hosted" || entry.Status == "in_progress") && entry.Observers < 16
	return entry
}
func (g *gameService) listGames(w http.ResponseWriter, r *http.Request) {
	g.mu.Lock()
	entry := g.listing("")
	g.mu.Unlock()
	// A gateway is one hosted match; a directory combines multiple gateways.
	reply(w, 200, map[string]any{"games": []gameListing{entry}})
}
func (g *gameService) advertiseDirectory(ctx context.Context, directory, endpoint, key string) error {
	if !trustedURL(directory) || !trustedURL(endpoint) || len(key) < 32 {
		return errors.New("directory registration requires HTTPS origins and WRA_DIRECTORY_KEY (32+ characters)")
	}
	client := &http.Client{Timeout: 5 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return errors.New("directory redirects are disabled") }}
	publish := func() {
		g.mu.Lock()
		entry := g.listing(endpoint)
		g.mu.Unlock()
		data, _ := json.Marshal(entry)
		req, err := http.NewRequestWithContext(ctx, "POST", strings.TrimRight(directory, "/")+"/internal/games", bytes.NewReader(data))
		if err != nil {
			return
		}
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Directory-Key", key)
		if res, err := client.Do(req); err == nil {
			res.Body.Close()
		}
	}
	go func() {
		publish()
		timer := time.NewTicker(2 * time.Second)
		defer timer.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-timer.C:
				publish()
			}
		}
	}()
	return nil
}
func runDirectory(ctx context.Context, args []string) error {
	f := flag.NewFlagSet("directory", flag.ContinueOnError)
	addr, cert, tlsKey := commonFlags(f, "127.0.0.1:4285")
	if err := f.Parse(args); err != nil {
		return err
	}
	key := os.Getenv("WRA_DIRECTORY_KEY")
	if len(key) < 32 {
		return errors.New("set WRA_DIRECTORY_KEY to at least 32 characters")
	}
	type lease struct {
		Entry   gameListing
		Expires time.Time
	}
	var mu sync.Mutex
	entries := map[string]lease{}
	prune := func() {
		for id, record := range entries {
			if !record.Expires.After(time.Now()) {
				delete(entries, id)
			}
		}
	}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /internal/games", func(w http.ResponseWriter, r *http.Request) {
		if !equal(r.Header.Get("X-Directory-Key"), key) {
			problem(w, 401, "directory registration key required")
			return
		}
		var entry gameListing
		if !body(w, r, &entry) {
			return
		}
		game, err := canonicalGame(entry.GameID)
		validStatus := entry.Status == "hosted" || entry.Status == "starting" || entry.Status == "in_progress" || entry.Status == "finished" || entry.Status == "unavailable"
		if err != nil || game != entry.GameID || entry.Protocol != protocol || !trustedURL(entry.URL) || len(entry.Server) < 1 || len(entry.Server) > 128 || len(entry.Name) < 1 || len(entry.Name) > 64 || !validStatus || entry.Players < 0 || entry.Players > 8 || entry.Observers < 0 || entry.Observers > 16 || entry.PlayerCapacity < 0 || entry.PlayerCapacity > 8 || entry.ObserverCapacity != 16 {
			problem(w, 400, "invalid game listing")
			return
		}
		mu.Lock()
		defer mu.Unlock()
		prune()
		id := entry.GameID + ":" + entry.Server
		if _, ok := entries[id]; !ok && len(entries) >= 1024 {
			problem(w, 503, "directory is full")
			return
		}
		entries[id] = lease{entry, time.Now().Add(35 * time.Second)}
		reply(w, 200, map[string]bool{"ok": true})
	})
	mux.HandleFunc("GET /v1/games", func(w http.ResponseWriter, r *http.Request) {
		game := r.URL.Query().Get("game_id")
		if game != "" && game != gameWarcraft1 && game != gameWarcraft2 {
			problem(w, 400, "invalid game")
			return
		}
		mu.Lock()
		prune()
		result := make([]gameListing, 0, len(entries))
		for _, record := range entries {
			if game == "" || record.Entry.GameID == game {
				result = append(result, record.Entry)
			}
		}
		mu.Unlock()
		sort.Slice(result, func(i, j int) bool {
			if result[i].GameID != result[j].GameID {
				return result[i].GameID < result[j].GameID
			}
			if result[i].Name != result[j].Name {
				return result[i].Name < result[j].Name
			}
			return result[i].Server < result[j].Server
		})
		reply(w, 200, map[string]any{"games": result})
	})
	return serve(ctx, *addr, *cert, *tlsKey, mux)
}
