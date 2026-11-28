package main

import (
	"net/http"
	"slices"
	"sort"
	"time"
)

type ladderQueueEntry struct {
	MapIDs                       []string
	UserID, Name, GameID         string
	Mode                         string
	Party                        string
	ContentProfile, SimulationID string
	Race                         uint8
	Queued, Seen                 time.Time
}
type ladderAssignment struct {
	MapID    string          `json:"map_id,omitempty"`
	MapName  string          `json:"map_name,omitempty"`
	MapIndex int             `json:"map_index,omitempty"`
	Army     uint8           `json:"army,omitempty"`
	Seats    [8]int          `json:"seats,omitempty"`
	MatchID  string          `json:"match_id"`
	GameID   string          `json:"game_id"`
	Server   string          `json:"server"`
	URL      string          `json:"url"`
	Players  [2]string       `json:"players"`
	Races    [2]uint8        `json:"races"`
	Created  time.Time       `json:"created"`
	Mode     string          `json:"mode,omitempty"`
	Entrants []ladderEntrant `json:"entrants,omitempty"`
}
type ladderQueue struct {
	leases   map[string]time.Time
	pools    map[string]rankedCatalog
	entries  map[string]ladderQueueEntry
	assigned map[string]ladderAssignment
	parties  map[string]ladderParty
}
type ladderParty struct {
	Owner, GameID, Mode string
	Expires             time.Time
}

func (a *authService) ladderPartyCreate(w http.ResponseWriter, r *http.Request) {
	var in struct {
		GameID string `json:"game_id"`
		Mode   string `json:"mode"`
	}
	if !body(w, r, &in) {
		return
	}
	mode, _, valid := ladderMode(in.Mode)
	if !valid || !ladderGame(in.GameID) || mode == "1v1" || mode == "ffa" {
		problem(w, 400, "parties require a team mode")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.ladderSession(r)
	if !ok {
		problem(w, 401, "sign in required")
		return
	}
	if u.Guest {
		problem(w, 403, "ranked matchmaking requires a registered account")
		return
	}
	if a.ladderQueue.parties == nil {
		a.ladderQueue.parties = map[string]ladderParty{}
	}
	now := time.Now()
	for code, p := range a.ladderQueue.parties {
		if now.After(p.Expires) {
			delete(a.ladderQueue.parties, code)
		}
	}
	if len(a.ladderQueue.parties) >= 4096 {
		problem(w, 503, "party capacity reached")
		return
	}
	code := token()
	a.ladderQueue.parties[code] = ladderParty{Owner: u.ID, GameID: in.GameID, Mode: mode, Expires: now.Add(15 * time.Minute)}
	reply(w, 200, map[string]any{"party_code": code, "expires_in": 900})
}

// authService.mu protects queue operations and account/session membership.
func (a *authService) ladderSession(r *http.Request) (account, bool) {
	a.prune()
	session, ok := a.sessions[digest(bearer(r))]
	if !ok {
		return account{}, false
	}
	user, ok := a.users[session.User]
	return user, ok && user.Name != ""
}
func (a *authService) ladderPruneQueue(now time.Time) {
	for user, e := range a.ladderQueue.entries {
		if now.Sub(e.Seen) > 45*time.Second {
			delete(a.ladderQueue.entries, user)
		}
	}
}

// Called with a.mu held. Party membership is the live queue roster, never a
// client-supplied team assignment.
func (a *authService) ladderQueueReply(e ladderQueueEntry, now time.Time) map[string]any {
	result := map[string]any{"status": "searching", "queued_at": e.Queued}
	if e.Party == "" {
		return result
	}
	party, ok := a.ladderQueue.parties[e.Party]
	if !ok {
		return result
	}
	party.Expires = now.Add(15 * time.Minute)
	a.ladderQueue.parties[e.Party] = party
	members := []string{}
	owner := false
	for _, member := range a.ladderQueue.entries {
		if member.Party == e.Party {
			members = append(members, member.Name)
			owner = owner || member.UserID == party.Owner
		}
	}
	sort.Strings(members)
	_, size, _ := ladderMode(e.Mode)
	result["party_members"] = members
	result["party_size"] = size / 2
	result["party_ready"] = owner && len(members) == size/2
	return result
}

func (a *authService) ladderEnqueue(w http.ResponseWriter, r *http.Request) {
	var in struct {
		MapIDs         []string `json:"map_ids"`
		GameID         string   `json:"game_id"`
		Mode           string   `json:"mode"`
		Party          string   `json:"party_code"`
		Race           uint8    `json:"race"`
		ContentProfile string   `json:"content_profile"`
		SimulationID   string   `json:"simulation_id"`
	}
	if !bodyLimit(w, r, &in, 512<<10) {
		return
	}
	if len(in.MapIDs) > 4096 {
		problem(w, 400, "too many map identities")
		return
	}
	for _, id := range in.MapIDs {
		if !validMapID(id) {
			problem(w, 400, "invalid map identity")
			return
		}
	}
	mode, _, valid := ladderMode(in.Mode)
	if !ladderGame(in.GameID) || !valid || in.Race > 1 || !validContent(in.ContentProfile, in.SimulationID) {
		problem(w, 400, "choose a game and race")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.ladderSession(r)
	if !ok {
		problem(w, 401, "sign in and choose a name first")
		return
	}
	if u.Guest {
		problem(w, 403, "ranked matchmaking requires a registered account")
		return
	}
	now := time.Now()
	a.ladderPruneQueue(now)
	if err := a.expireRankedAssignmentsLocked(now); err != nil {
		problem(w, 503, "ranked recovery unavailable")
		return
	}
	if assigned, exists := a.ladderQueue.assigned[u.ID]; exists {
		reply(w, 200, map[string]any{"status": "matched", "assignment": assigned})
		return
	}
	if in.Party != "" {
		party, ok := a.ladderQueue.parties[in.Party]
		if !ok || now.After(party.Expires) || party.GameID != in.GameID || party.Mode != mode {
			problem(w, 400, "invalid or expired party code for this game and mode")
			return
		}
		_, size, _ := ladderMode(mode)
		count := 0
		for user, e := range a.ladderQueue.entries {
			if e.Party == in.Party && user != u.ID {
				if e.ContentProfile != in.ContentProfile || e.SimulationID != in.SimulationID {
					problem(w, 409, "party members must use the same game content and version")
					return
				}
				count++
			}
		}
		if count >= size/2 {
			problem(w, 409, "party is full")
			return
		}
	}
	if old, exists := a.ladderQueue.entries[u.ID]; exists && (old.GameID != in.GameID || old.Mode != mode || old.Party != in.Party || old.Race != in.Race || old.ContentProfile != in.ContentProfile || old.SimulationID != in.SimulationID || !slices.Equal(old.MapIDs, in.MapIDs)) {
		problem(w, 409, "cancel the existing search first")
		return
	}
	if len(a.ladderQueue.entries) >= 4096 {
		problem(w, 503, "ranked queue is full")
		return
	}
	e, exists := a.ladderQueue.entries[u.ID]
	if !exists {
		e = ladderQueueEntry{MapIDs: append([]string(nil), in.MapIDs...), UserID: u.ID, Name: u.Name, GameID: in.GameID, Mode: mode, Party: in.Party, Race: in.Race, Queued: now, ContentProfile: in.ContentProfile, SimulationID: in.SimulationID}
	}
	e.Seen = now
	a.ladderQueue.entries[u.ID] = e
	reply(w, 200, a.ladderQueueReply(e, now))
}
func (a *authService) ladderPoll(w http.ResponseWriter, r *http.Request) {
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.ladderSession(r)
	if !ok {
		problem(w, 401, "sign in required")
		return
	}
	now := time.Now()
	a.ladderPruneQueue(now)
	if err := a.expireRankedAssignmentsLocked(now); err != nil {
		problem(w, 503, "ranked recovery unavailable")
		return
	}
	if m, found := a.ladderQueue.assigned[u.ID]; found {
		reply(w, 200, map[string]any{"status": "matched", "assignment": m})
		return
	}
	if e, found := a.ladderQueue.entries[u.ID]; found {
		e.Seen = now
		a.ladderQueue.entries[u.ID] = e
		reply(w, 200, a.ladderQueueReply(e, now))
		return
	}
	reply(w, 200, map[string]string{"status": "idle"})
}
func (a *authService) ladderCancel(w http.ResponseWriter, r *http.Request) {
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.ladderSession(r)
	if !ok {
		problem(w, 401, "sign in required")
		return
	}
	if err := a.expireRankedAssignmentsLocked(time.Now()); err != nil {
		problem(w, 503, "ranked recovery unavailable")
		return
	}
	if _, found := a.ladderQueue.assigned[u.ID]; found {
		problem(w, 409, "match already assigned")
		return
	}
	delete(a.ladderQueue.entries, u.ID)
	reply(w, 200, map[string]string{"status": "idle"})
}
func ladderRange(wait time.Duration) int { return min(600, 100+int(wait.Seconds())*2) }
func (a *authService) ladderClaim(w http.ResponseWriter, r *http.Request) {
	if !equal(r.Header.Get("X-Service-Key"), a.serviceKey) {
		problem(w, 401, "service authentication required")
		return
	}
	var in struct {
		GameID         string            `json:"game_id"`
		Server         string            `json:"server"`
		URL            string            `json:"url"`
		ContentProfile string            `json:"content_profile"`
		SimulationID   string            `json:"simulation_id"`
		MaxPlayers     int               `json:"max_players"`
		Maps           []rankedMapOption `json:"maps"`
		CatalogID      string            `json:"catalog_id"`
	}
	if !bodyLimit(w, r, &in, 64<<20) {
		return
	}
	if !ladderGame(in.GameID) || in.Server == "" || len(in.Server) > 128 || !trustedURL(in.URL) || !validContent(in.ContentProfile, in.SimulationID) {
		problem(w, 400, "invalid ranked server")
		return
	}
	if in.CatalogID != "" {
		a.mu.Lock()
		entry, found := a.ladderQueue.pools[catalogKey(in.GameID, in.Server, in.ContentProfile, in.SimulationID, in.CatalogID)]
		if found && time.Since(entry.Seen) < 15*time.Minute {
			entry.Seen = time.Now()
			a.ladderQueue.pools[catalogKey(in.GameID, in.Server, in.ContentProfile, in.SimulationID, in.CatalogID)] = entry
			in.Maps = entry.Maps
		} else {
			found = false
		}
		a.mu.Unlock()
		if !found {
			problem(w, 409, "ranked map catalog must be registered")
			return
		}
	} else if err := a.ladder.recordMaps(in.GameID, in.Maps); err != nil {
		problem(w, 400, "invalid ranked map pool")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	now := time.Now()
	a.ladderPruneQueue(now)
	if err := a.expireRankedAssignmentsLocked(now); err != nil {
		problem(w, 503, "ranked recovery unavailable")
		return
	}
	// A gateway owns one match. Recover the exact reservation after a lost
	// reply instead of consuming a second set of queued players.
	for _, existing := range a.ladderQueue.assigned {
		if existing.Server == in.Server && existing.GameID == in.GameID {
			a.ladder.mu.Lock()
			reserved := a.ladder.data.Matches[existing.MatchID]
			a.ladder.mu.Unlock()
			if reserved.ContentProfile != "" && (reserved.ContentProfile != in.ContentProfile || reserved.SimulationID != in.SimulationID) {
				problem(w, 409, "gateway already owns a match with different content")
				return
			}
			reply(w, 200, map[string]any{"status": "matched", "assignment": existing})
			return
		}
	}
	entries := []ladderQueueEntry{}
	for _, e := range a.ladderQueue.entries {
		if e.GameID == in.GameID && e.ContentProfile == in.ContentProfile && e.SimulationID == in.SimulationID {
			entries = append(entries, e)
		}
	}
	sort.Slice(entries, func(i, j int) bool { return entries[i].Queued.Before(entries[j].Queued) })
	capacity := in.MaxPlayers
	if capacity == 0 {
		capacity = 2
	}
	if capacity < 2 || capacity > 8 {
		problem(w, 400, "invalid server capacity")
		return
	}
	// A full invited party is an indivisible matchmaking group. Incomplete
	// parties wait until all teammates, including the creator, are queued.
	groups := [][]ladderQueueEntry{}
	seenParty := map[string]bool{}
	for _, e := range entries {
		if e.Party == "" {
			groups = append(groups, []ladderQueueEntry{e})
			continue
		}
		if seenParty[e.Party] {
			continue
		}
		seenParty[e.Party] = true
		party, ok := a.ladderQueue.parties[e.Party]
		if !ok || now.After(party.Expires) {
			continue
		}
		_, size, _ := ladderMode(e.Mode)
		group := []ladderQueueEntry{}
		owner := false
		for _, other := range entries {
			if other.Party == e.Party {
				group = append(group, other)
				owner = owner || other.UserID == party.Owner
			}
		}
		if owner && len(group) == size/2 {
			groups = append(groups, group)
		}
	}
	var chosen []ladderQueueEntry
	var selectedGroups [][]ladderQueueEntry
	var selectedMap rankedMapOption
	for i, anchor := range groups {
		_, size, valid := ladderMode(anchor[0].Mode)
		if !valid || size > capacity {
			continue
		}
		eligible := []rankedMapOption{}
		for _, m := range in.Maps {
			if m.MaxPlayers >= size && groupSupportsMap(anchor, m.ID) {
				eligible = append(eligible, m)
			}
		}
		if len(in.Maps) > 0 && len(eligible) == 0 {
			continue
		}
		if len(in.Maps) == 0 {
			eligible = append(eligible, rankedMapOption{})
		}
		offset := int(now.Unix()/30) % len(eligible)
		for choice := 0; choice < len(eligible); choice++ {
			candidateMap := eligible[(offset+choice)%len(eligible)]
			rating := func(user string) int {
				if candidateMap.ID != "" {
					return a.ladder.mapStanding(in.GameID, anchor[0].Mode, candidateMap.ID, user).MMR
				}
				return a.ladder.standingMode(in.GameID, anchor[0].Mode, user).MMR
			}
			group := append([]ladderQueueEntry(nil), anchor...)
			selected := [][]ladderQueueEntry{anchor}
			for _, candidates := range groups[i+1:] {
				if candidates[0].Mode != anchor[0].Mode || len(group)+len(candidates) > size || !groupSupportsMap(candidates, candidateMap.ID) {
					continue
				}
				compatible := true
				for _, candidate := range candidates {
					for _, existing := range group {
						diff := rating(candidate.UserID) - rating(existing.UserID)
						if diff < 0 {
							diff = -diff
						}
						if diff > min(ladderRange(now.Sub(candidate.Queued)), ladderRange(now.Sub(existing.Queued))) {
							compatible = false
							break
						}
					}
					if !compatible {
						break
					}
				}
				if compatible {
					group = append(group, candidates...)
					selected = append(selected, candidates)
				}
				if len(group) == size {
					chosen = group
					selectedGroups = selected
					selectedMap = candidateMap
					break
				}
			}
			if len(chosen) > 0 {
				break
			}
		}
		if len(chosen) > 0 {
			break
		}
	}
	if len(chosen) == 0 {
		reply(w, 200, map[string]any{"status": "empty"})
		return
	}
	mode := chosen[0].Mode
	// Enumerate the small set of group partitions to minimize the team MMR
	// difference while keeping every party together.
	bestMask, bestDiff := 0, int(^uint(0)>>1)
	if mode != "ffa" {
		for mask := 0; mask < (1 << len(selectedGroups)); mask++ {
			count, sum0, sum1 := 0, 0, 0
			for i, group := range selectedGroups {
				for _, p := range group {
					mmr := a.ladder.standingMode(in.GameID, mode, p.UserID).MMR
					if selectedMap.ID != "" {
						mmr = a.ladder.mapStanding(in.GameID, mode, selectedMap.ID, p.UserID).MMR
					}
					if mask&(1<<i) != 0 {
						count++
						sum0 += mmr
					} else {
						sum1 += mmr
					}
				}
			}
			if count != len(chosen)/2 {
				continue
			}
			diff := sum0 - sum1
			if diff < 0 {
				diff = -diff
			}
			if diff < bestDiff {
				bestMask, bestDiff = mask, diff
			}
		}
	}
	entrants := make([]ladderEntrant, 0, len(chosen))
	for groupIndex, group := range selectedGroups {
		for _, p := range group {
			team := len(entrants)
			if mode != "ffa" {
				team = 1
				if bestMask&(1<<groupIndex) != 0 {
					team = 0
				}
			}
			entrants = append(entrants, ladderEntrant{UserID: p.UserID, Race: p.Race, Team: team})
		}
	}
	m := ladderMatch{MapIndex: selectedMap.Index, Army: selectedMap.Army, Seats: selectedMap.Seats, ContentProfile: in.ContentProfile, SimulationID: in.SimulationID, MapID: selectedMap.ID, MapName: selectedMap.Name, ID: token(), GameID: in.GameID, Server: in.Server, URL: in.URL, Mode: mode, Entrants: entrants, Players: [2]string{entrants[0].UserID, entrants[1].UserID}, Races: [2]uint8{entrants[0].Race, entrants[1].Race}}
	if err := a.ladder.register(m); err != nil {
		problem(w, 500, "could not reserve ranked match")
		return
	}
	assignment := ladderAssignment{MapID: selectedMap.ID, MapName: selectedMap.Name, MapIndex: selectedMap.Index, Army: selectedMap.Army, Seats: selectedMap.Seats, MatchID: m.ID, GameID: in.GameID, Server: in.Server, URL: in.URL, Mode: mode, Entrants: entrants, Players: m.Players, Races: m.Races, Created: now}
	if a.ladderQueue.leases == nil {
		a.ladderQueue.leases = map[string]time.Time{}
	}
	a.ladderQueue.leases[m.ID] = now.Add(rankedLeaseDuration)
	for _, entrant := range entrants {
		delete(a.ladderQueue.entries, entrant.UserID)
		a.ladderQueue.assigned[entrant.UserID] = assignment
	}
	for _, e := range chosen {
		if e.Party != "" {
			delete(a.ladderQueue.parties, e.Party)
		}
	}
	reply(w, 200, map[string]any{"status": "matched", "assignment": assignment})
}
func (a *authService) ladderFinish(w http.ResponseWriter, r *http.Request) {
	if !equal(r.Header.Get("X-Service-Key"), a.serviceKey) {
		problem(w, 401, "service authentication required")
		return
	}
	var in rankedResult
	if !body(w, r, &in) {
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	if err := a.expireRankedAssignmentsLocked(time.Now()); err != nil {
		problem(w, 503, "ranked recovery unavailable")
		return
	}
	m, err := a.ladder.finishResult(in)
	if err != nil {
		// Expired leases are terminal. Let a returning gateway retire its outbox
		// and show the void result, without accepting a late rating award.
		a.ladder.mu.Lock()
		existing, found := a.ladder.data.Matches[in.MatchID]
		a.ladder.mu.Unlock()
		if found && existing.Server == in.Server && existing.Finished && existing.Winner == -2 {
			m = existing
		} else {
			problem(w, 409, err.Error())
			return
		}
	}
	a.releaseRankedAssignmentLocked(m.ID)
	reply(w, 200, m)
}
func (a *authService) ladderPending(w http.ResponseWriter, r *http.Request) {
	if !equal(r.Header.Get("X-Service-Key"), a.serviceKey) {
		problem(w, 401, "service authentication required")
		return
	}
	var in struct {
		GameID string `json:"game_id"`
		Server string `json:"server"`
	}
	if !body(w, r, &in) {
		return
	}
	if !ladderGame(in.GameID) || in.Server == "" || len(in.Server) > 128 {
		problem(w, 400, "invalid ranked server")
		return
	}
	a.ladder.mu.Lock()
	defer a.ladder.mu.Unlock()
	ids := []string{}
	for _, m := range a.ladder.data.Matches {
		if !m.Finished && m.GameID == in.GameID && m.Server == in.Server {
			ids = append(ids, m.ID)
		}
	}
	reply(w, 200, map[string]any{"matches": ids})
}
func (a *authService) ladderMe(w http.ResponseWriter, r *http.Request) {
	game := r.URL.Query().Get("game_id")
	mapID := r.URL.Query().Get("map_id")
	if mapID != "" && !validMapID(mapID) {
		problem(w, 400, "invalid map")
		return
	}
	mode, _, valid := ladderMode(r.URL.Query().Get("mode"))
	if !ladderGame(game) || !valid {
		problem(w, 400, "invalid game")
		return
	}
	a.mu.Lock()
	u, ok := a.ladderSession(r)
	a.mu.Unlock()
	if !ok {
		problem(w, 401, "sign in required")
		return
	}
	if u.Guest {
		problem(w, 403, "ranked ratings require a registered account")
		return
	}
	standing := a.ladder.standingMode(game, mode, u.ID)
	if mapID != "" {
		standing = a.ladder.mapStanding(game, mode, mapID, u.ID)
	}
	league, tier := ladderLeague(standing)
	reply(w, 200, map[string]any{"standing": standing, "league": league, "tier": tier, "placement_remaining": max(0, ladderPlacements-standing.Games)})
}
func (a *authService) ladderLeaderboard(w http.ResponseWriter, r *http.Request) {
	game := r.URL.Query().Get("game_id")
	mapID := r.URL.Query().Get("map_id")
	if mapID != "" && !validMapID(mapID) {
		problem(w, 400, "invalid map")
		return
	}
	mode, _, valid := ladderMode(r.URL.Query().Get("mode"))
	if !ladderGame(game) || !valid {
		problem(w, 400, "invalid game")
		return
	}
	standings := a.ladder.leaderboardMode(game, mode, 10)
	if mapID != "" {
		standings = a.ladder.mapLeaderboard(game, mode, mapID, 10)
	}
	maps := a.ladder.mapCatalog(game)
	type row struct {
		Rank     int    `json:"rank"`
		Username string `json:"username"`
		MMR      int    `json:"mmr"`
		Wins     int    `json:"wins"`
		Losses   int    `json:"losses"`
		League   string `json:"league"`
		Tier     int    `json:"tier"`
	}
	result := make([]row, 0, len(standings))
	a.mu.Lock()
	defer a.mu.Unlock()
	for i, s := range standings {
		u, ok := a.users[s.UserID]
		if !ok || u.Name == "" {
			continue
		}
		league, tier := ladderLeague(s)
		result = append(result, row{i + 1, u.Name, s.MMR, s.Wins, s.Losses, league, tier})
	}
	reply(w, 200, map[string]any{"game_id": game, "mode": mode, "entries": result, "map_id": mapID, "maps": maps})
}
