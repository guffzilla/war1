package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"time"
)

type rankedResult struct {
	MatchID    string    `json:"match_id"`
	Server     string    `json:"server"`
	Winner     int       `json:"winner"`
	Placements [8]uint64 `json:"placements,omitempty"`
	Forfeits   []string  `json:"forfeits,omitempty"`
}

func (g *gameService) rankedEntrants() []ladderEntrant {
	if g.rankedMatch == nil {
		return nil
	}
	if len(g.rankedMatch.Entrants) > 0 {
		return g.rankedMatch.Entrants
	}
	return []ladderEntrant{{UserID: g.rankedMatch.Players[0], Race: g.rankedMatch.Races[0], Team: 0}, {UserID: g.rankedMatch.Players[1], Race: g.rankedMatch.Races[1], Team: 1}}
}

// Choose a catalog map that can actually seat the full match, rather than
// silently assigning extra players to duplicate or unsupported start slots.
func (g *gameService) rankedMap(size int) (uint32, uint8, [8]int, bool) {
	seats := [8]int{}
	if size < 2 || size > 8 {
		return 0, 0, seats, false
	}
	if g.gameID != gameWarcraft2 {
		for i := 0; i < size; i++ {
			seats[i] = i
		}
		return g.settings.Map, g.settings.Army, seats, true
	}
	for _, m := range g.maps {
		for army := uint8(0); army <= 1; army++ {
			n := 0
			for slot, allowed := range m.slotsForArmy(army) {
				if allowed {
					seats[n] = slot
					n++
					if n == size {
						return uint32(m.Index), army, seats, true
					}
				}
			}
		}
	}
	return 0, 0, seats, false
}

func (g *gameService) rankedMapPool() []rankedMapOption {
	out := []rankedMapOption{}
	for _, m := range g.maps {
		if !validMapID(m.ID) || len(m.Preview.Terrain) != 4096 {
			continue
		}
		armies := 2
		if g.gameID == gameWarcraft1 {
			armies = 1
		}
		for army := 0; army < armies; army++ {
			seats := [8]int{}
			n := 0
			for slot, allowed := range m.slotsForArmy(uint8(army)) {
				if allowed {
					seats[n] = slot
					n++
				}
			}
			if n >= 2 {
				out = append(out, rankedMapOption{ID: m.ID, GameID: g.gameID, Name: m.Name, Index: m.Index, Army: uint8(army), Seats: seats, MaxPlayers: n, Preview: m.Preview})
			}
		}
	}
	return out
}

func rankedWriteResult(path string, result rankedResult) error {
	data, err := json.Marshal(result)
	if err != nil {
		return err
	}
	dir := filepath.Dir(path)
	if err = os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	f, err := os.CreateTemp(dir, "ranked-result-*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if err = f.Chmod(0600); err != nil {
		f.Close()
		return err
	}
	if _, err = f.Write(data); err != nil {
		f.Close()
		return err
	}
	if err = f.Sync(); err != nil {
		f.Close()
		return err
	}
	if err = f.Close(); err != nil {
		return err
	}
	return os.Rename(f.Name(), path)
}
func (g *gameService) rankedOutboxPath() string {
	if g.rankedOutbox != "" {
		return g.rankedOutbox
	}
	return filepath.Join("runtime", "ranked-result-"+hashText(g.gameID+":"+g.id)+".json")
}
func (g *gameService) rankedRequest(ctx context.Context, path string, value any, out any) error {
	data, err := json.Marshal(value)
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, "POST", g.authURL+path, bytes.NewReader(data))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Service-Key", g.serviceKey)
	res, err := g.http.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return errors.New("ranked service rejected request")
	}
	if out != nil {
		return json.NewDecoder(io.LimitReader(res.Body, 16384)).Decode(out)
	}
	return nil
}
func (g *gameService) rankedLoop() {
	pool := g.rankedMapPool()
	catalogID := ""
	catalogRegistered := false
	if len(pool) > 0 {
		catalogID = rankedCatalogID(pool)
	}
	// Replay a durable result before admitting any new ranked match.
	if raw, err := os.ReadFile(g.rankedOutboxPath()); err == nil {
		var result rankedResult
		if json.Unmarshal(raw, &result) != nil || result.Server != g.id || result.MatchID == "" {
			g.mu.Lock()
			g.failure = "invalid ranked result outbox"
			g.mu.Unlock()
			return
		}
		g.mu.Lock()
		g.rankedReporting = true
		g.mu.Unlock()
		go g.deliverRankedResult(result, true)
	}
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
	recovered := false
	for {
		select {
		case <-g.ctx.Done():
			return
		case <-ticker.C:
		}
		if !recovered {
			g.mu.Lock()
			reporting := g.rankedReporting
			g.mu.Unlock()
			if reporting {
				continue
			}
			var pending struct {
				Matches []string `json:"matches"`
			}
			ctx, cancel := context.WithTimeout(g.ctx, 5*time.Second)
			err := g.rankedRequest(ctx, "/internal/ladder/pending", map[string]string{"game_id": g.gameID, "server": g.id}, &pending)
			cancel()
			if err != nil {
				continue
			}
			for _, id := range pending.Matches {
				ctx, cancel = context.WithTimeout(g.ctx, 5*time.Second)
				err = g.rankedRequest(ctx, "/internal/ladder/finish", rankedResult{MatchID: id, Server: g.id, Winner: -2}, nil)
				cancel()
				if err != nil {
					break
				}
			}
			if err != nil {
				continue
			}
			recovered = true
		}
		g.mu.Lock()
		activeMatch := ""
		if g.rankedMatch != nil {
			activeMatch = g.rankedMatch.MatchID
		}
		g.mu.Unlock()
		if activeMatch != "" {
			var lease struct {
				Status string `json:"status"`
			}
			heartbeatCtx, cancel := context.WithTimeout(g.ctx, 5*time.Second)
			err := g.rankedRequest(heartbeatCtx, "/internal/ladder/heartbeat", map[string]string{"game_id": g.gameID, "server": g.id, "match_id": activeMatch}, &lease)
			cancel()
			if err == nil && lease.Status == "void" {
				g.mu.Lock()
				if g.rankedMatch != nil && g.rankedMatch.MatchID == activeMatch && !g.rankedReporting {
					g.failure = "Ranked server connection expired; this match is void."
					g.running = false
					g.finished = true
					g.generation++
					if g.worker != nil {
						g.worker.close()
					}
					g.recorder.close()
					g.recorder = nil
					g.reportRankedLocked(-2)
				}
				g.mu.Unlock()
			}
		}
		g.mu.Lock()
		if g.rankedMatch != nil && !g.running && !g.starting && !g.finished && !g.rankedReporting && time.Since(g.rankedMatch.Created) > 90*time.Second {
			g.failure = "ranked match expired before both players joined"
			g.reportRankedLocked(-2)
		}
		occupied := false
		for _, p := range g.players {
			occupied = occupied || p.Occupied
		}
		idle := !g.running && !g.starting && !g.finished && !g.rankedClaiming && !g.rankedReporting && g.rankedMatch == nil && !occupied && g.failure == ""
		if idle {
			g.rankedClaiming = true
		}
		g.mu.Unlock()
		if !idle {
			continue
		}
		var response struct {
			Status     string           `json:"status"`
			Assignment ladderAssignment `json:"assignment"`
		}
		ctx, cancel := context.WithTimeout(g.ctx, 5*time.Second)
		capacity := 2
		for _, n := range []int{4, 6, 8} {
			if _, _, _, ok := g.rankedMap(n); ok {
				capacity = n
			}
		}
		var err error
		if catalogID != "" && !catalogRegistered {
			err = g.rankedRequest(ctx, "/internal/ladder/catalog", map[string]any{"game_id": g.gameID, "server": g.id, "content_profile": g.contentProfile, "simulation_id": g.simulationID, "catalog_id": catalogID, "maps": pool}, nil)
			catalogRegistered = err == nil
		}
		if err == nil {
			err = g.rankedRequest(ctx, "/internal/ladder/claim", map[string]any{"game_id": g.gameID, "server": g.id, "url": g.rankedURL, "content_profile": g.contentProfile, "simulation_id": g.simulationID, "max_players": capacity, "catalog_id": catalogID}, &response)
		}
		if err != nil {
			catalogRegistered = false
		}

		cancel()
		g.mu.Lock()
		g.rankedClaiming = false
		if err == nil && response.Status == "matched" {
			m := response.Assignment
			_, size, valid := ladderMode(m.Mode)
			if len(m.Entrants) == 0 && size == 2 {
				m.Entrants = []ladderEntrant{{UserID: m.Players[0], Race: m.Races[0], Team: 0}, {UserID: m.Players[1], Race: m.Races[1], Team: 1}}
			}
			mapIndex, army, seats, mapOK := g.rankedMap(size)
			if m.MapID != "" {
				mapOK = false
				for _, option := range g.rankedMapPool() {
					if option.ID == m.MapID && option.Index == m.MapIndex && option.Army == m.Army && option.MaxPlayers >= size && option.Seats == m.Seats {
						mapIndex, army, seats, mapOK = uint32(option.Index), option.Army, option.Seats, true
						break
					}
				}
			}
			seen := map[string]bool{}
			var teams [8]int
			if len(m.Entrants) != size {
				valid = false
			}
			for _, p := range m.Entrants {
				if p.UserID == "" || seen[p.UserID] || p.Race > 1 || p.Team < 0 || p.Team >= 8 {
					valid = false
					break
				}
				seen[p.UserID] = true
				teams[p.Team]++
			}
			if m.Mode == "ffa" {
				for _, count := range teams {
					if count != 1 {
						valid = false
					}
				}
			} else if teams[0] != size/2 || teams[1] != size/2 {
				valid = false
			}
			if valid && mapOK && m.GameID == g.gameID && m.Server == g.id && m.MatchID != "" {
				g.settings.Map = mapIndex
				g.settings.Army = army
				g.rankedSeats = seats
				g.rankedMatch = &m
			}
		}
		g.mu.Unlock()
	}
}
func (g *gameService) startRanked() {
	b := &responseBuffer{header: make(http.Header)}
	g.startMatch(b, nil, true)
}
func (g *gameService) reportRankedLocked(winner int) {
	if g.rankedMatch == nil || g.rankedReporting {
		return
	}
	result := rankedResult{MatchID: g.rankedMatch.MatchID, Server: g.id, Winner: winner}
	if winner != -2 {
		for i, entrant := range g.rankedEntrants() {
			if g.members[g.rankedSeats[i]].Forfeited {
				result.Forfeits = append(result.Forfeits, entrant.UserID)
			}
			if g.rankedMatch.Mode == "ffa" {
				v := g.rankedEliminated[entrant.Team]
				if v == 0 {
					v = g.tick + 2
				}
				result.Placements[entrant.Team] = v
			}
		}
	}
	g.rankedReporting = true
	stored := rankedWriteResult(g.rankedOutboxPath(), result) == nil
	go g.deliverRankedResult(result, stored)
}
func (g *gameService) deliverRankedResult(result rankedResult, alreadyStored bool) {
	path := g.rankedOutboxPath()
	stored := alreadyStored
	for {
		if !stored {
			if err := rankedWriteResult(path, result); err == nil {
				stored = true
			}
		}
		if stored {
			ctx, cancel := context.WithTimeout(g.ctx, 5*time.Second)
			var completed ladderMatch
			err := g.rankedRequest(ctx, "/internal/ladder/finish", result, &completed)
			cancel()
			if err == nil {
				if err = os.Remove(path); err == nil || os.IsNotExist(err) {
					g.mu.Lock()
					if g.rankedMatch != nil && g.rankedMatch.MatchID == result.MatchID {
						for i, entrant := range g.rankedEntrants() {
							rating := rankedRatingDisplay{Status: "void", Mode: completed.Mode, MapID: completed.MapID, MapName: completed.MapName}
							if completed.Winner != -2 {
								found := false
								if completed.Mode == "" || completed.Mode == "1v1" {
									for index, user := range completed.Players {
										if user == entrant.UserID {
											rating.Before = completed.Before[index]
											rating.After = completed.After[index]
											found = true
											break
										}
									}
								} else {
									for _, player := range completed.Entrants {
										if player.UserID == entrant.UserID {
											rating.Before = player.Before
											rating.After = player.After
											found = true
											break
										}
									}
								}
								if found {
									if completed.MapID != "" {
										for _, p := range completed.Entrants {
											if p.UserID == entrant.UserID {
												rating.Before, rating.After = p.MapBefore, p.MapAfter
												break
											}
										}
									}
									rating.Status = "ready"
									rating.Delta = rating.After - rating.Before
								} else {
									rating.Status = "unavailable"
								}
							}
							g.rankedRatings[g.rankedSeats[i]] = rating
						}
						g.rankedMatch = nil
					}
					for slot := 0; slot < 8; slot++ {
						if g.members[slot].Forfeited {
							g.players[slot] = player{}
							g.members[slot] = member{}
						}
					}
					if !g.players[g.host].Occupied {
						g.chooseHost()
					}
					g.rankedReporting = false
					g.resetIfEmpty()
					g.mu.Unlock()
					return
				}
			}
		}
		select {
		case <-g.ctx.Done():
			return
		case <-time.After(2 * time.Second):
		}
	}
}
func (g *gameService) forfeitRankedLocked(slot int) {
	if slot < 0 || slot >= 8 || g.members[slot].Forfeited {
		return
	}
	g.members[slot].Forfeited = true
	g.members[slot].Token = [32]byte{}
	g.rankedSurrenders = append(g.rankedSurrenders, slot)
}
