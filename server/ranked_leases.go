package main

import (
	"context"
	"log"
	"net/http"
	"time"
)

const rankedLeaseDuration = 90 * time.Second

// A restarted auth service gives persisted active matches a fresh lease so
// live gateways can renew without interrupting their simulations.
func (a *authService) restoreRankedAssignments(now time.Time) {
	a.ladderQueue = ladderQueue{entries: map[string]ladderQueueEntry{}, assigned: map[string]ladderAssignment{}, leases: map[string]time.Time{}}
	for _, match := range a.ladder.data.Matches {
		if match.Finished || match.URL == "" {
			continue
		}
		a.ladderQueue.leases[match.ID] = now.Add(rankedLeaseDuration)
		assignment := ladderAssignment{MatchID: match.ID, GameID: match.GameID, Server: match.Server, URL: match.URL, Players: match.Players, Races: match.Races, Mode: match.Mode, Entrants: match.Entrants, Created: match.CreatedAt, MapIndex: match.MapIndex, Army: match.Army, Seats: match.Seats, MapID: match.MapID, MapName: match.MapName}
		entrants := match.Entrants
		if len(entrants) == 0 {
			entrants = []ladderEntrant{{UserID: match.Players[0]}, {UserID: match.Players[1]}}
		}
		for _, entrant := range entrants {
			a.ladderQueue.assigned[entrant.UserID] = assignment
		}
	}
}

// authService.mu serializes expiry, heartbeat and result commits. A lease loss
// voids the durable match before releasing any of its players for another game.
func (a *authService) expireRankedAssignmentsLocked(now time.Time) error {
	seen := map[string]bool{}
	for _, m := range a.ladderQueue.assigned {
		if seen[m.MatchID] {
			continue
		}
		seen[m.MatchID] = true
		expires, ok := a.ladderQueue.leases[m.MatchID]
		if !ok {
			expires = m.Created.Add(rankedLeaseDuration)
		}
		if now.Before(expires) {
			continue
		}
		completed, err := a.ladder.finishResult(rankedResult{MatchID: m.MatchID, Server: m.Server, Winner: -2})
		if err != nil {
			return err
		}
		a.releaseRankedAssignmentLocked(completed.ID)
	}
	return nil
}

func (a *authService) releaseRankedAssignmentLocked(id string) {
	for user, m := range a.ladderQueue.assigned {
		if m.MatchID == id {
			delete(a.ladderQueue.assigned, user)
		}
	}
	delete(a.ladderQueue.leases, id)
}

func (a *authService) expireRankedAssignments(ctx context.Context) {
	ticker := time.NewTicker(5 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
		a.mu.Lock()
		err := a.expireRankedAssignmentsLocked(time.Now())
		a.mu.Unlock()
		if err != nil {
			log.Printf("ranked lease expiry: %v", err)
		}
	}
}

func (a *authService) ladderHeartbeat(w http.ResponseWriter, r *http.Request) {
	if !equal(r.Header.Get("X-Service-Key"), a.serviceKey) {
		problem(w, 401, "service authentication required")
		return
	}
	var in struct {
		GameID  string `json:"game_id"`
		Server  string `json:"server"`
		MatchID string `json:"match_id"`
	}
	if !body(w, r, &in) {
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	if err := a.expireRankedAssignmentsLocked(time.Now()); err != nil {
		problem(w, 503, "ranked recovery unavailable")
		return
	}
	a.ladder.mu.Lock()
	m, found := a.ladder.data.Matches[in.MatchID]
	a.ladder.mu.Unlock()
	if !found || m.GameID != in.GameID || m.Server != in.Server {
		problem(w, 404, "unknown ranked match")
		return
	}
	status := "active"
	if m.Finished {
		status = "finished"
		if m.Winner == -2 {
			status = "void"
		}
	} else {
		if a.ladderQueue.leases == nil {
			a.ladderQueue.leases = map[string]time.Time{}
		}
		a.ladderQueue.leases[m.ID] = time.Now().Add(rankedLeaseDuration)
	}
	reply(w, 200, map[string]string{"status": status})
}
