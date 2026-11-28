package main

import (
	"encoding/json"
	"net/http"
	"slices"
	"time"
)

type rankedCatalog struct {
	Maps []rankedMapOption
	Seen time.Time
}

func catalogKey(game, server, profile, simulation, id string) string {
	b, _ := json.Marshal([5]string{game, server, profile, simulation, id})
	return hashText(string(b))
}
func rankedCatalogID(pool []rankedMapOption) string {
	b, _ := json.Marshal(pool)
	return hashText(string(b))
}
func (a *authService) ladderCatalog(w http.ResponseWriter, r *http.Request) {
	if !equal(r.Header.Get("X-Service-Key"), a.serviceKey) {
		problem(w, 401, "service authentication required")
		return
	}
	var in struct {
		GameID         string            `json:"game_id"`
		Server         string            `json:"server"`
		ContentProfile string            `json:"content_profile"`
		SimulationID   string            `json:"simulation_id"`
		CatalogID      string            `json:"catalog_id"`
		Maps           []rankedMapOption `json:"maps"`
	}
	if !bodyLimit(w, r, &in, 64<<20) {
		return
	}
	if !ladderGame(in.GameID) || in.Server == "" || len(in.Server) > 128 || !validContent(in.ContentProfile, in.SimulationID) || in.CatalogID != rankedCatalogID(in.Maps) {
		problem(w, 400, "invalid catalog identity")
		return
	}
	if err := a.ladder.recordMaps(in.GameID, in.Maps); err != nil {
		problem(w, 400, "invalid ranked map catalog")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.ladderQueue.pools == nil {
		a.ladderQueue.pools = map[string]rankedCatalog{}
	}
	now := time.Now()
	for key, pool := range a.ladderQueue.pools {
		if now.Sub(pool.Seen) > 15*time.Minute {
			delete(a.ladderQueue.pools, key)
		}
	}
	key := catalogKey(in.GameID, in.Server, in.ContentProfile, in.SimulationID, in.CatalogID)
	if _, exists := a.ladderQueue.pools[key]; !exists && len(a.ladderQueue.pools) >= 1024 {
		problem(w, 503, "ranked catalog capacity reached")
		return
	}
	a.ladderQueue.pools[key] = rankedCatalog{in.Maps, now}
	reply(w, 200, map[string]string{"catalog_id": in.CatalogID})
}

func groupSupportsMap(group []ladderQueueEntry, id string) bool {
	if id == "" {
		return true
	}
	for _, e := range group {
		if len(e.MapIDs) > 0 && !slices.Contains(e.MapIDs, id) {
			return false
		}
	}
	return true
}
