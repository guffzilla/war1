package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"
)

type player struct {
	Occupied bool   `json:"occupied"`
	Name     string `json:"name"`
	Race     uint8  `json:"race"`
	Team     uint8  `json:"team"`
	Ready    bool   `json:"ready"`
}
type settings struct {
	Map          uint32 `json:"map_index"`
	Speed        uint8  `json:"speed"`
	Resources    uint8  `json:"resources"`
	Army         uint8  `json:"army"`
	Seed         uint32 `json:"seed"`
	SharedVision bool   `json:"shared_vision"`
}
type gameOrder struct {
	Slot     uint8  `json:"slot"`
	Command  uint8  `json:"command"`
	Flags    uint16 `json:"flags"`
	Entity   uint32 `json:"entity"`
	X        int32  `json:"x"`
	Y        int32  `json:"y"`
	Argument uint32 `json:"argument"`
}
type queuedOrder struct {
	Order    gameOrder
	Sequence uint64
}
type orderAck struct {
	Sequence uint64 `json:"sequence"`
	Accepted bool   `json:"accepted"`
	Tick     uint64 `json:"tick"`
}
type rankedRatingDisplay struct {
	MapID   string `json:"map_id,omitempty"`
	MapName string `json:"map_name,omitempty"`
	Status  string `json:"status"`
	Mode    string `json:"mode,omitempty"`
	Before  int    `json:"before"`
	After   int    `json:"after"`
	Delta   int    `json:"delta"`
}
type member struct {
	TransferUntil   time.Time
	ResumeToken     [32]byte
	Unacknowledged  int
	LastAckSequence uint64
	LastCommandID   uint64
	CommandReceipts map[uint64]commandReceipt
	Token           [32]byte
	UserID          string
	LastSeen        time.Time
	Acks            []orderAck
	Forfeited       bool
}
type chatLine struct {
	Sequence  uint64 `json:"sequence"`
	Slot      int    `json:"slot"`
	Name      string `json:"name"`
	Text      string `json:"text"`
	Allies    bool   `json:"allies"`
	Team      uint8  `json:"-"`
	Observers bool   `json:"observers"`
}
type gameService struct {
	mapUploading                                       bool
	idleExit                                           time.Duration
	lastActive                                         time.Time
	cancelIdle                                         context.CancelFunc
	mu                                                 sync.Mutex
	ctx                                                context.Context
	id, name, authURL, serviceKey, workerPath, dataDir string
	contentProfile, simulationID                       string
	gameID                                             string
	maps                                               []workerMap
	online                                             bool
	settings                                           settings
	players                                            [8]player
	members                                            [24]member
	observers                                          [16]player
	observerView                                       json.RawMessage
	replayDirectory                                    string
	recorder                                           *replayRecorder
	recordMS                                           uint64
	recordNextMS                                       int
	host                                               int
	starting, running, finished                        bool
	failure                                            string
	worker                                             *matchWorker
	tick, sequence                                     uint64
	generation                                         uint64
	viewTick                                           uint64
	winnerTeam                                         int
	ranked                                             bool
	rankedURL                                          string
	rankedOutbox                                       string
	rankedMatch                                        *ladderAssignment
	rankedSeats                                        [8]int
	rankedClaiming, rankedReporting                    bool
	rankedSurrenders                                   []int
	rankedEliminated                                   [8]uint64
	rankedTeamSeen                                     [8]bool
	rankedRatings                                      [8]rankedRatingDisplay
	views                                              [8]json.RawMessage
	pending                                            []queuedOrder
	chat                                               []chatLine
	limit                                              limiter
	http                                               *http.Client
}

func (g *gameService) identity(r *http.Request) int {
	hash := digest(bearer(r))
	now := time.Now()
	for i, m := range g.members {
		if g.participant(i).Occupied && m.Token == hash {
			g.members[i].LastSeen = now
			return i
		}
	}
	return -1
}
func (g *gameService) publicLobby() any {
	catalog := append([]workerMap(nil), g.maps...)
	for i := range catalog {
		catalog[i].Preview = mapPreview{}
		catalog[i].Path = ""
	}

	return map[string]any{"protocol": protocol, "game_id": g.gameID, "server": g.id, "name": g.name, "accounts_required": g.online, "ranked": g.ranked, "content_profile": g.contentProfile, "simulation_id": g.simulationID, "players": g.players, "settings": g.settings, "host": g.host, "starting": g.starting, "running": g.running, "finished": g.finished, "error": g.failure, "maps": catalog, "observers": g.publicObservers()}
}
func (g *gameService) invalidate() {
	for i := range g.players {
		g.players[i].Ready = false
	}
}
func (g *gameService) redeem(ctx context.Context, ticket string) (string, string, error) {
	return g.redeemAudience(ctx, ticket, g.id)
}
func (g *gameService) redeemAudience(ctx context.Context, ticket, audience string) (string, string, error) {
	data, _ := json.Marshal(map[string]string{"ticket": ticket, "server": audience})
	r, e := http.NewRequestWithContext(ctx, "POST", g.authURL+"/internal/redeem", bytes.NewReader(data))
	if e != nil {
		return "", "", e
	}
	r.Header.Set("X-Service-Key", g.serviceKey)
	r.Header.Set("Content-Type", "application/json")
	res, e := g.http.Do(r)
	if e != nil {
		return "", "", e
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return "", "", errors.New("ticket rejected")
	}
	var user struct {
		ID   string `json:"user_id"`
		Name string `json:"username"`
	}
	if e = json.NewDecoder(io.LimitReader(res.Body, 4096)).Decode(&user); e != nil || user.ID == "" || !validName(user.Name) {
		return "", "", errors.New("invalid identity response")
	}
	return user.ID, user.Name, nil
}
func (g *gameService) join(w http.ResponseWriter, r *http.Request) {
	if !g.limit.allow("join:"+remoteIP(r), 20, time.Minute) {
		problem(w, 429, "try again later")
		return
	}
	var in struct {
		Create         bool   `json:"create"`
		ResumeToken    string `json:"resume_token"`
		Role           string `json:"role"`
		GameID         string `json:"game_id"`
		Name           string `json:"name"`
		Ticket         string `json:"ticket"`
		ContentProfile string `json:"content_profile"`
		SimulationID   string `json:"simulation_id"`
	}
	if !body(w, r, &in) {
		return
	}
	clientGame, gameError := canonicalGame(in.GameID)
	if gameError != nil || clientGame != g.gameID {
		problem(w, 409, "This lobby is for a different Warcraft game.")
		return
	}
	name, id := strings.TrimSpace(in.Name), ""
	if !validContent(in.ContentProfile, in.SimulationID) || in.ContentProfile != g.contentProfile || in.SimulationID != g.simulationID {
		problem(w, 409, "Game data differs from the server. Update the client or choose a compatible installation.")
		return
	}
	if g.online {
		var e error
		id, name, e = g.redeem(r.Context(), in.Ticket)
		if e != nil {
			problem(w, 401, "valid account ticket required")
			return
		}
	} else {
		if len(name) < 1 || len(name) > 24 {
			problem(w, 400, "name must contain 1-24 ASCII characters")
			return
		}
		for _, c := range name {
			if c < 32 || c > 126 {
				problem(w, 400, "name must contain printable ASCII characters")
				return
			}
		}
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	if in.Role != "" && in.Role != "player" && in.Role != "observer" {
		problem(w, 400, "invalid role")
		return
	}
	observing := in.Role == "observer"
	if in.Create {
		if !g.online || g.ranked || observing {
			problem(w, 403, "Create Game requires an account-enabled casual game service")
			return
		}
		for i := range g.members {
			if g.participant(i).Occupied {
				problem(w, 409, hostedClaimConflict)
				return
			}
		}
	}

	rankedIndex := -1
	if g.ranked {
		if g.rankedMatch == nil || observing {
			problem(w, 403, "ranked queue assignment required")
			return
		}
		for i, entrant := range g.rankedEntrants() {
			if entrant.UserID == id {
				rankedIndex = i
			}
		}
		if rankedIndex < 0 {
			problem(w, 403, "ranked queue assignment required")
			return
		}
	}
	if !observing && g.rejoin(w, id, in.ResumeToken) {
		return
	}
	if g.starting || g.finished || g.failure != "" || g.running && !observing {
		problem(w, 409, "match is not accepting this role")
		return
	}
	for i := range g.members {
		p := g.participant(i)
		if p.Occupied && (strings.EqualFold(p.Name, name) || id != "" && g.members[i].UserID == id) {
			problem(w, 409, "player is already present")
			return
		}
	}
	slot := -1
	selectedMap := g.selectedMap(g.settings.Map)
	if rankedIndex >= 0 {
		slot = g.rankedSeats[rankedIndex]
		if g.players[slot].Occupied {
			problem(w, 409, "ranked seat occupied")
			return
		}
	}
	for i := range g.members {
		if slot >= 0 {
			break
		}
		if (i >= 8) != observing {
			continue
		}
		p := g.participant(i)
		if !observing && selectedMap != nil && !selectedMap.slotsForArmy(g.settings.Army)[i] {
			continue
		}
		if !p.Occupied {
			slot = i
			break
		}
	}
	if slot < 0 {
		problem(w, 409, "server is full")
		return
	}
	empty := true
	for i := range g.members {
		if g.participant(i).Occupied {
			empty = false
		}
	}
	raw := token()
	*g.participant(slot) = player{Occupied: true, Name: name, Team: uint8(slot % 8), Race: uint8(slot % 2)}
	if !observing && selectedMap != nil {
		g.players[slot].Race = selectedMap.Races[slot]
	}
	if rankedIndex >= 0 {
		entrant := g.rankedEntrants()[rankedIndex]
		g.players[slot].Race = entrant.Race
		g.players[slot].Team = uint8(entrant.Team)
		g.players[slot].Ready = true
	}
	resume := token()
	g.members[slot] = member{Token: digest(raw), ResumeToken: digest(resume), UserID: id, LastSeen: time.Now()}
	if empty {
		if in.Create {
			g.name = name + "'s Game"
		}
		g.host = slot
	}
	if !observing && !g.ranked {
		g.invalidate()
	}
	reply(w, 200, map[string]any{"token": raw, "resume_token": resume, "slot": slot, "lobby": g.publicLobby()})
	if g.ranked && g.rankedMatch != nil {
		allJoined := true
		for i := range g.rankedEntrants() {
			if !g.players[g.rankedSeats[i]].Occupied {
				allJoined = false
				break
			}
		}
		if allJoined {
			go g.startRanked()
		}
	}
}
func (g *gameService) state(slot int) any {
	observer := slot >= 8
	chat := make([]chatLine, 0, len(g.chat))
	for _, line := range g.chat {
		if line.Observers && !observer || line.Allies && (observer || line.Team != g.players[slot].Team) {
			continue
		}
		chat = append(chat, line)
	}
	view := g.observerView
	if !observer {
		view = g.views[slot]
	}
	state := map[string]any{"lobby": g.publicLobby(), "seat": slot, "role": roleForSeat(slot), "tick": g.tick, "view_tick": g.viewTick, "winner_team": g.winnerTeam, "view": view, "has_view": len(view) > 0 && string(view) != "null", "acks": g.members[slot].Acks, "chat": chat}
	if g.ranked && slot < 8 && g.finished {
		rating := g.rankedRatings[slot]
		if rating.Status == "" {
			rating.Status = "pending"
		}
		state["ranked_result"] = rating
	}
	return state
}
func (g *gameService) authorized(w http.ResponseWriter, r *http.Request, fn func(int)) {
	g.mu.Lock()
	defer g.mu.Unlock()
	slot := g.identity(r)
	if slot < 0 {
		problem(w, 401, "join session required")
		return
	}
	fn(slot)
}
func (g *gameService) getState(w http.ResponseWriter, r *http.Request) {
	through := uint64(0)
	if raw := r.URL.Query().Get("acks_through"); raw != "" {
		var err error
		through, err = strconv.ParseUint(raw, 10, 64)
		if err != nil {
			problem(w, 400, "invalid acknowledgment cursor")
			return
		}
	}
	g.authorized(w, r, func(slot int) {
		m := &g.members[slot]
		if through > m.LastAckSequence {
			problem(w, 400, "acknowledgment cursor exceeds executed orders")
			return
		}
		removed := 0
		for removed < len(m.Acks) && m.Acks[removed].Sequence <= through {
			removed++
		}
		m.Acks = m.Acks[removed:]
		m.Unacknowledged = max(0, m.Unacknowledged-removed)
		reply(w, 200, g.state(slot))
	})
}
func (g *gameService) changePlayer(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Race, Team uint8
		MapID      string `json:"map_id"`
		Ready      bool
	}
	if !body(w, r, &in) {
		return
	}
	g.authorized(w, r, func(slot int) {
		if g.ranked {
			problem(w, 403, "ranked settings are fixed")
			return
		}
		if slot >= 8 {
			problem(w, 403, "observers cannot change player settings")
			return
		}
		if g.running || g.starting || g.finished || g.mapUploading {
			problem(w, 409, "match already started")
			return
		}
		if in.Race > 1 || in.Team >= 8 {
			problem(w, 400, "invalid faction or team")
			return
		}
		if m := g.selectedMap(g.settings.Map); m != nil && in.Ready && in.MapID != m.ID {
			problem(w, 409, "selected map is missing or different; install the same map before readying")
			return
		}
		p := &g.players[slot]
		if p.Race != in.Race || p.Team != in.Team {
			g.invalidate()
		}
		p.Race, p.Team, p.Ready = in.Race, in.Team, in.Ready
		reply(w, 200, g.publicLobby())
	})
}
func (g *gameService) changeSettings(w http.ResponseWriter, r *http.Request) {
	var in settings
	if !body(w, r, &in) {
		return
	}
	g.authorized(w, r, func(slot int) {
		if g.ranked {
			problem(w, 403, "ranked settings are fixed")
			return
		}
		if slot != g.host {
			problem(w, 403, "lobby host required")
			return
		}
		if g.running || g.starting || g.finished || g.mapUploading {
			problem(w, 409, "match already started")
			return
		}
		if !g.validSettings(in) {
			problem(w, 400, "invalid settings")
			return
		}
		if m := g.selectedMap(in.Map); m != nil {
			for slot, player := range g.players {
				if player.Occupied && !m.slotsForArmy(in.Army)[slot] {
					problem(w, 409, "selected map does not support an occupied player slot")
					return
				}
			}
		}
		g.settings = in
		g.invalidate()
		reply(w, 200, g.publicLobby())
	})
}
func (g *gameService) applyReply(result workerReply) {
	if g.ranked && g.rankedMatch != nil && result.TeamsStatus {
		for _, entrant := range g.rankedEntrants() {
			team := entrant.Team
			if result.TeamsAlive[team] {
				g.rankedTeamSeen[team] = true
			} else if g.rankedTeamSeen[team] && g.rankedEliminated[team] == 0 {
				g.rankedEliminated[team] = result.Tick + 1
			}
		}
	}
	g.recordReply(result)
	if len(result.ObserverView) > 0 {
		g.observerView = result.ObserverView
	}
	g.tick = result.Tick
	g.finished = result.Finished
	if result.Finished {
		g.running = false
	}
	g.winnerTeam = result.WinnerTeam
	if result.Finished && g.ranked && g.rankedMatch != nil {
		winner := -1
		if result.WinnerTeam >= 0 && result.WinnerTeam < 8 {
			winner = result.WinnerTeam
		}
		g.reportRankedLocked(winner)
	}
	if len(result.Views) > 0 {
		g.viewTick = result.Tick
	}
	for _, data := range result.Views {
		var v struct {
			Slot int `json:"slot"`
		}
		if json.Unmarshal(data, &v) == nil && v.Slot >= 0 && v.Slot < 8 {
			g.views[v.Slot] = data
		}
	}
}
func (g *gameService) start(w http.ResponseWriter, r *http.Request) {
	g.startMatch(w, r, false)
}
func (g *gameService) startMatch(w http.ResponseWriter, r *http.Request, rankedInternal bool) {
	g.mu.Lock()
	slot := g.host
	if !rankedInternal {
		slot = g.identity(r)
	}
	if g.ranked && !rankedInternal {
		g.mu.Unlock()
		problem(w, 403, "ranked matches start automatically")
		return
	}
	if rankedInternal && (!g.ranked || g.rankedMatch == nil) {
		g.mu.Unlock()
		problem(w, 409, "ranked match unavailable")
		return
	}
	if slot < 0 {
		g.mu.Unlock()
		problem(w, 401, "join session required")
		return
	}
	if slot != g.host {
		g.mu.Unlock()
		problem(w, 403, "lobby host required")
		return
	}
	if g.running || g.starting || g.finished || g.failure != "" || g.mapUploading {
		g.mu.Unlock()
		problem(w, 409, "match unavailable")
		return
	}
	count := 0
	teams := map[uint8]bool{}
	for _, p := range g.players {
		if p.Occupied {
			count++
			teams[p.Team] = true
			if !p.Ready {
				g.mu.Unlock()
				problem(w, 409, "all players must be ready")
				return
			}
		}
	}
	if count < 2 || len(teams) < 2 {
		g.mu.Unlock()
		problem(w, 409, "need two opposing players")
		return
	}
	g.starting = true
	request := struct {
		Op      string    `json:"op"`
		MapID   string    `json:"map_id"`
		MapPath string    `json:"map_path"`
		Players [8]player `json:"players"`
		settings
	}{"start", "", "", g.players, g.settings}
	if m := g.selectedMap(g.settings.Map); m != nil {
		request.MapID = m.ID
		request.MapPath = m.Path
	}
	g.mu.Unlock()
	worker, e := startWorker(g.ctx, g.workerPath, g.dataDir, g.gameID)
	var result workerReply
	if e == nil {
		result, e = worker.call(g.ctx, request)
		if e == nil && request.MapID != "" && result.MapID != request.MapID {
			e = errors.New("worker loaded a different map")
		}
		if e == nil && (result.ContentProfile != g.contentProfile || result.SimulationID != g.simulationID) {
			e = errors.New("worker content changed since server startup; restart with matching builds and data")
		}
		if e == nil && g.ranked {
			if !result.TeamsStatus {
				e = errors.New("worker does not report ranked team status")
			} else {
				for _, p := range request.Players {
					if p.Occupied && !result.TeamsAlive[p.Team] {
						e = errors.New("ranked map did not provide starting forces for every team")
						break
					}
				}
			}
		}
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	g.starting = false
	if e != nil {
		if worker != nil {
			worker.close()
		}
		problem(w, 422, "simulation startup failed: "+e.Error())
		if g.ranked {
			g.failure = "simulation startup failed"
			g.reportRankedLocked(-2)
		}
		return
	}
	g.worker = worker
	g.running = true
	g.startRecording()
	g.generation++
	g.applyReply(result)
	reply(w, 200, g.publicLobby())
	go g.clock(result.NextMS, worker, g.generation)
}
func (g *gameService) clock(nextMS int, ownedWorker *matchWorker, generation uint64) {
	lastView := time.Now()
	deadline := time.Now()
	for {
		deadline = deadline.Add(time.Duration(max(1, nextMS)) * time.Millisecond)
		// Retain elapsed wall-clock scheduling without unbounded catch-up if
		// the machine stalls. Client readiness never releases server ticks.
		if time.Since(deadline) > 250*time.Millisecond {
			deadline = time.Now()
		}
		timer := time.NewTimer(max(time.Duration(0), time.Until(deadline)))
		select {
		case <-g.ctx.Done():
			timer.Stop()
			ownedWorker.close()
			g.mu.Lock()
			if g.generation == generation {
				g.recorder.close()
				g.recorder = nil
			}
			g.mu.Unlock()
			return
		case <-timer.C:
		}
		g.mu.Lock()
		if g.generation != generation {
			ownedWorker.close()
			g.mu.Unlock()
			return
		}
		if !g.running || g.finished {
			ownedWorker.close()
			g.recorder.close()
			g.recorder = nil
			g.mu.Unlock()
			return
		}
		// Client disconnects never control the server clock. Departed players
		// surrender their forces after the reconnect grace period.
		timedOut := []int{}
		for i, p := range g.players {
			if p.Occupied && !g.members[i].Forfeited && time.Since(g.members[i].LastSeen) > 45*time.Second && time.Now().After(g.members[i].TransferUntil) {
				timedOut = append(timedOut, i)
			}
		}
		for _, slot := range timedOut {
			g.forfeitRankedLocked(slot)
		}
		if g.members[g.host].Forfeited {
			g.chooseHost()
		}

		if !g.running {
			ownedWorker.close()
			g.recorder.close()
			g.recorder = nil
			g.mu.Unlock()
			return
		}
		pending := g.pending
		g.pending = nil
		surrenders := g.rankedSurrenders
		g.rankedSurrenders = nil
		worker := g.worker
		g.mu.Unlock()
		orders := make([]gameOrder, len(pending))
		for i, p := range pending {
			orders[i] = p.Order
		}
		snapshot := time.Since(lastView) >= 50*time.Millisecond
		request := struct {
			Op         string      `json:"op"`
			Orders     []gameOrder `json:"orders"`
			Snapshot   bool        `json:"snapshot"`
			Surrenders []int       `json:"surrenders"`
		}{"tick", orders, snapshot, surrenders}
		result, e := worker.call(g.ctx, request)
		g.mu.Lock()
		if g.generation != generation {
			worker.close()
			g.mu.Unlock()
			return
		}
		if e != nil {
			g.failure = "simulation stopped: " + e.Error()
			g.running = false
			if g.ranked {
				g.reportRankedLocked(-2)
			}
			worker.close()
			g.recorder.close()
			g.recorder = nil
			g.mu.Unlock()
			return
		}
		g.applyReply(result)
		for i, p := range pending {
			m := &g.members[p.Order.Slot]
			accepted := i < len(result.Accepted) && result.Accepted[i]
			m.Acks = append(m.Acks, orderAck{p.Sequence, accepted, result.Tick})
			m.LastAckSequence = p.Sequence
		}
		g.mu.Unlock()
		nextMS = result.NextMS
		if snapshot {
			lastView = time.Now()
		}
	}
}
func (g *gameService) command(w http.ResponseWriter, r *http.Request) {
	var in struct {
		RequestID uint64 `json:"request_id"`
		Orders    []struct {
			Command  uint8  `json:"command"`
			Flags    uint16 `json:"flags"`
			Entity   uint32 `json:"entity"`
			X        int32  `json:"x"`
			Y        int32  `json:"y"`
			Argument uint32 `json:"argument"`
		} `json:"orders"`
	}
	if !body(w, r, &in) {
		return
	}
	g.authorized(w, r, func(slot int) {
		if slot >= 8 {
			problem(w, 403, "observers cannot issue commands")
			return
		}
		encoded, _ := json.Marshal(in.Orders)
		fingerprint := digest(string(encoded))
		m := &g.members[slot]
		if in.RequestID != 0 {
			if receipt, found := m.CommandReceipts[in.RequestID]; found {
				if receipt.Fingerprint != fingerprint {
					problem(w, 409, "command ID reused with different orders")
					return
				}
				reply(w, 202, map[string]any{"request_id": in.RequestID, "queued": receipt.Sequences})
				return
			}
			if in.RequestID <= m.LastCommandID {
				problem(w, 409, "command receipt expired; stale order was not replayed")
				return
			}
		}
		if !g.running || g.finished || g.failure != "" {
			problem(w, 409, "match not running")
			return
		}
		if len(in.Orders) < 1 || len(in.Orders) > 12 {
			problem(w, 400, "submit 1-12 orders")
			return
		}
		if !g.limit.allow(fmt.Sprintf("orders:%d", slot), 30, time.Second) || len(g.pending)+len(in.Orders) > 96 || m.Unacknowledged+len(in.Orders) > 512 {
			problem(w, 429, "command queue full")
			return
		}
		for _, o := range in.Orders {
			if o.Command < 1 || o.Command > 15 && !(g.gameID == gameWarcraft2 && (o.Command >= 16 && o.Command <= 19)) || o.Flags > 255 {
				problem(w, 400, "invalid command")
				return
			}
			if g.gameID == gameWarcraft2 && (o.Command > 19 || o.Command != 9 && o.Flags != 0 || o.Command == 9 && (o.Flags == 0 || o.Flags > 17)) {
				problem(w, 400, "unsupported Warcraft II command or flags")
				return
			}
		}
		m.Unacknowledged += len(in.Orders)
		sequences := make([]uint64, 0, len(in.Orders))
		for _, o := range in.Orders {
			g.sequence++
			sequences = append(sequences, g.sequence)
			g.pending = append(g.pending, queuedOrder{gameOrder{uint8(slot), o.Command, o.Flags, o.Entity, o.X, o.Y, o.Argument}, g.sequence})
		}
		if in.RequestID != 0 {
			if m.CommandReceipts == nil {
				m.CommandReceipts = map[uint64]commandReceipt{}
			}
			m.LastCommandID = in.RequestID
			m.CommandReceipts[in.RequestID] = commandReceipt{fingerprint, sequences}
			if len(m.CommandReceipts) > 128 {
				oldest := in.RequestID
				for id := range m.CommandReceipts {
					if id < oldest {
						oldest = id
					}
				}
				delete(m.CommandReceipts, oldest)
			}
		}
		reply(w, 202, map[string]any{"request_id": in.RequestID, "queued": sequences})
	})
}
func (g *gameService) sendChat(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Text   string `json:"text"`
		Allies bool   `json:"allies"`
	}
	if !body(w, r, &in) {
		return
	}
	in.Text = strings.TrimSpace(in.Text)
	if len(in.Text) < 1 || len(in.Text) > 256 {
		problem(w, 400, "chat must contain 1-256 bytes")
		return
	}
	for _, c := range in.Text {
		if c < 32 || c == 127 {
			problem(w, 400, "invalid chat text")
			return
		}
	}
	g.authorized(w, r, func(slot int) {
		if !g.limit.allow(fmt.Sprintf("chat:%d", slot), 4, 2*time.Second) {
			problem(w, 429, "chat rate exceeded")
			return
		}
		g.sequence++
		p := g.participant(slot)
		observer := slot >= 8
		if observer && in.Allies {
			problem(w, 403, "observers have no allied chat")
			return
		}
		g.chat = append(g.chat, chatLine{g.sequence, slot, p.Name, in.Text, in.Allies, p.Team, observer && (g.running || g.finished)})
		if len(g.chat) > 128 {
			g.chat = g.chat[1:]
		}
		reply(w, 200, map[string]bool{"ok": true})
	})
}
func (g *gameService) leave(w http.ResponseWriter, r *http.Request) {
	g.authorized(w, r, func(slot int) {
		if g.starting {
			problem(w, 409, "wait for match startup")
			return
		}
		if g.running && slot < 8 {
			g.forfeitRankedLocked(slot)
			if slot == g.host {
				g.chooseHost()
			}
			reply(w, 200, map[string]bool{"ok": true})
			return
		} else if g.ranked && !g.finished && g.rankedMatch != nil && slot < 8 {
			g.failure = "ranked match cancelled before startup"
			g.reportRankedLocked(-2)
		}
		*g.participant(slot) = player{}
		g.members[slot] = member{}
		if slot < 8 {
			g.views[slot] = nil
			g.invalidate()
		}
		if slot == g.host {
			g.chooseHost()
		}
		g.resetIfEmpty()
		reply(w, 200, map[string]bool{"ok": true})
	})
}
func (g *gameService) events(w http.ResponseWriter, r *http.Request) {
	// Fetch/SSE clients authenticate using the Authorization header, never a URL token.
	f, ok := w.(http.Flusher)
	if !ok {
		problem(w, 500, "streaming unavailable")
		return
	}
	g.mu.Lock()
	slot := g.identity(r)
	g.mu.Unlock()
	if slot < 0 {
		problem(w, 401, "join session required")
		return
	}
	// Bound concurrent streams per session to avoid unbounded idle connections.
	key := "stream:" + fmt.Sprintf("%x", digest(bearer(r)))
	if !g.limit.allow(key, 4, time.Minute) {
		problem(w, 429, "too many stream connections")
		return
	}
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-store")
	timer := time.NewTicker(100 * time.Millisecond)
	defer timer.Stop()
	for {
		g.mu.Lock()
		current := g.identity(r)
		if current != slot {
			g.mu.Unlock()
			return
		}
		data, e := json.Marshal(g.state(slot))
		g.mu.Unlock()
		if e != nil {
			return
		}
		_ = http.NewResponseController(w).SetWriteDeadline(time.Now().Add(5 * time.Second))
		if _, e = fmt.Fprintf(w, "event: state\ndata: %s\n\n", data); e != nil {
			return
		}
		f.Flush()
		select {
		case <-r.Context().Done():
			return
		case <-g.ctx.Done():
			return
		case <-timer.C:
		}
	}
}
func (g *gameService) discovery(ctx context.Context, addr, advertise string) error {
	if g.online {
		return errors.New("LAN discovery is only available in offline mode")
	}
	if len(advertise) > 256 || !strings.HasPrefix(advertise, "http://") && !strings.HasPrefix(advertise, "https://") {
		return errors.New("discovery requires an advertised HTTP(S) URL")
	}
	udp, e := net.ResolveUDPAddr("udp4", addr)
	if e != nil {
		return e
	}
	conn, e := net.ListenUDP("udp4", udp)
	if e != nil {
		return e
	}
	go func() { <-ctx.Done(); conn.Close() }()
	go func() {
		defer conn.Close()
		var buf [128]byte
		for {
			n, from, e := conn.ReadFromUDP(buf[:])
			if e != nil {
				return
			}
			if string(buf[:n]) != arenaDiscovery && string(buf[:n]) != "WAR1ARENA_DISCOVER_1" {
				continue
			}
			if string(buf[:n]) == "WAR1ARENA_DISCOVER_1" && g.gameID != gameWarcraft1 {
				continue
			}
			// A small query/reply with bounded request rate; no game state or tokens.
			if !g.limit.allow("discovery:"+from.IP.String(), 4, time.Second) {
				continue
			}
			replyURL := advertise
			// Reply with the address reachable on this client's interface,
			// including loopback and multi-adapter/VPN hosts.
			if probe, e := net.DialUDP("udp4", nil, from); e == nil {
				local := probe.LocalAddr().(*net.UDPAddr).IP
				probe.Close()
				if u, e := url.Parse(advertise); e == nil {
					port := u.Port()
					if port == "" {
						port = "443"
						if u.Scheme == "http" {
							port = "80"
						}
					}
					u.Host = net.JoinHostPort(local.String(), port)
					replyURL = u.String()
				}
			}
			g.mu.Lock()
			entry := g.listing(replyURL)
			g.mu.Unlock()
			data, _ := json.Marshal(entry)
			_, _ = conn.WriteToUDP(data, from)
		}
	}()
	return nil
}

func (g *gameService) expireLobby() {
	ticker := time.NewTicker(5 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-g.ctx.Done():
			return
		case <-ticker.C:
		}
		g.mu.Lock()
		active := false
		for seat := range g.members {
			if g.participant(seat).Occupied && !g.members[seat].Forfeited {
				active = true
				break
			}
		}
		if active {
			g.lastActive = time.Now()
		} else if g.idleExit > 0 && time.Since(g.lastActive) >= g.idleExit {
			g.mu.Unlock()
			if g.cancelIdle != nil {
				g.cancelIdle()
			}
			return
		}
		for i, p := range g.observers {
			if p.Occupied && time.Since(g.members[i+8].LastSeen) > 60*time.Second && time.Now().After(g.members[i+8].TransferUntil) {
				g.observers[i] = player{}
				g.members[i+8] = member{}
			}
		}
		if !g.participant(g.host).Occupied {
			g.chooseHost()
		}
		if !g.running && !g.starting {
			changed := false
			for i, p := range g.players {
				if p.Occupied && time.Since(g.members[i].LastSeen) > 60*time.Second && time.Now().After(g.members[i].TransferUntil) {
					g.players[i] = player{}
					g.members[i] = member{}
					changed = true
				}
			}
			if changed {
				g.invalidate()
				for i, p := range g.players {
					if p.Occupied {
						g.host = i
						break
					}
				}
			}
			g.resetIfEmpty()
		}
		g.mu.Unlock()
	}
}

func (g *gameService) resetIfEmpty() {
	if g.starting {
		return
	}
	for i := range g.members {
		if g.participant(i).Occupied {
			return
		}
	}
	if g.worker != nil {
		g.worker.close()
		g.recorder.close()
		g.recorder = nil
		g.worker = nil
	}
	g.generation++
	g.running = false
	g.finished = false
	g.failure = ""
	g.tick = 0
	g.viewTick = 0
	g.winnerTeam = -1
	g.pending = nil
	g.rankedSurrenders = nil
	g.rankedEliminated = [8]uint64{}
	g.rankedTeamSeen = [8]bool{}
	g.rankedRatings = [8]rankedRatingDisplay{}
	g.views = [8]json.RawMessage{}
	g.observerView = nil
	g.chat = nil
	g.host = 0
}
func runGame(ctx context.Context, args []string) error {
	ctx, cancelIdle := context.WithCancel(ctx)
	defer cancelIdle()
	f := flag.NewFlagSet("game", flag.ContinueOnError)
	idleExit := f.Duration("idle-exit", 0, "stop a local LAN gateway after this duration with no active participants")
	addr, cert, key := commonFlags(f, "127.0.0.1:4283")
	online := f.Bool("online", false, "require account tickets")
	requestedGame := f.String("game", gameWarcraft1, "Arena game: warcraft1 or warcraft2")
	id := f.String("id", "local", "unique server identifier / ticket audience")
	name := f.String("name", "War1 Arena", "display name")
	auth := f.String("auth-url", "https://localhost:4282", "authentication service URL")
	worker := f.String("worker", "war1arena.exe", "Odin worker executable")
	data := f.String("data-dir", "", "installed x86/data directory")
	discovery := f.String("discovery", "", "optional offline UDP discovery listen address (e.g. :4284)")
	advertise := f.String("advertise", "", "HTTP(S) URL advertised to LAN clients")
	directory := f.String("directory", "", "optional Arena game directory HTTPS origin")
	replayDirectory := f.String("replay-dir", defaultReplayDirectory(), "record shared .wca1/.wca2 files here; empty disables recording")
	publicURL := f.String("public-url", "", "public HTTPS origin of this game gateway")
	ranked := f.Bool("ranked", false, "dedicate this account gateway to automatically matched ranked 1v1 games")
	lanHTTP := f.Bool("lan-http", false, "allow plaintext HTTP for offline LAN only")
	if e := f.Parse(args); e != nil {
		return e
	}
	gameID, gameError := canonicalGame(*requestedGame)
	if gameError != nil {
		return gameError
	}
	if len(*id) < 1 || len(*id) > 128 || len(*name) < 1 || len(*name) > 64 {
		return errors.New("invalid server identifier or name")
	}
	secret := os.Getenv("WRA_AUTH_SERVICE_KEY")
	if *online && (!trustedURL(*auth) || len(secret) < 32) {
		return errors.New("online mode requires HTTPS (or loopback HTTP) auth-url and WRA_AUTH_SERVICE_KEY")
	}
	if *online && *lanHTTP {
		return errors.New("lan-http cannot be used for online accounts")
	}
	if *ranked && (!*online || !trustedURL(*publicURL)) {
		return errors.New("ranked mode requires an online account gateway and a public HTTPS (or loopback HTTP) URL")
	}
	g := &gameService{idleExit: *idleExit, lastActive: time.Now(), cancelIdle: cancelIdle, ctx: ctx, gameID: gameID, id: *id, name: *name, online: *online, authURL: strings.TrimRight(*auth, "/"), serviceKey: secret, workerPath: *worker, dataDir: *data, settings: settings{Map: 5, Speed: 5, Seed: 1, SharedVision: true}, http: &http.Client{Timeout: 5 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return errors.New("auth redirects are disabled") }}}
	g.ranked = *ranked
	g.rankedURL = strings.TrimRight(*publicURL, "/")
	g.replayDirectory = *replayDirectory
	if e := g.prepareContent(); e != nil {
		return e
	}
	if *directory != "" && !g.ranked {
		if e := g.advertiseDirectory(ctx, *directory, *publicURL, os.Getenv("WRA_DIRECTORY_KEY")); e != nil {
			return e
		}
	}
	if *discovery != "" {
		if e := g.discovery(ctx, *discovery, *advertise); e != nil {
			return e
		}
	}
	g.winnerTeam = -1
	if g.ranked {
		go g.rankedLoop()
	}
	go g.expireLobby()
	m := g.handler()
	if *lanHTTP && *cert == "" && *key == "" {
		srv := &http.Server{Addr: *addr, Handler: bounded(m), ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, IdleTimeout: 60 * time.Second, MaxHeaderBytes: 8192}
		go func() {
			<-ctx.Done()
			c, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			_ = srv.Shutdown(c)
		}()
		e := srv.ListenAndServe()
		if errors.Is(e, http.ErrServerClosed) {
			return nil
		}
		return e
	}
	return serve(ctx, *addr, *cert, *key, m)
}

func (g *gameService) handler() http.Handler {
	m := http.NewServeMux()
	m.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		g.mu.Lock()
		defer g.mu.Unlock()
		reply(w, 200, map[string]any{"service": "game", "protocol": protocol, "game_id": g.gameID, "server": g.id, "accounts_required": g.online, "ranked": g.ranked, "content_profile": g.contentProfile, "simulation_id": g.simulationID, "maps": g.publicLobby().(map[string]any)["maps"], "observers": g.publicObservers()})
	})
	m.HandleFunc("GET /v1/games", g.listGames)
	m.HandleFunc("POST /v1/join", g.join)
	m.HandleFunc("POST /v1/leave", g.leave)
	m.HandleFunc("GET /v1/state", g.getState)
	m.HandleFunc("GET /v1/events", g.events)
	m.HandleFunc("GET /v1/replays/{match}", g.downloadReplay)
	m.HandleFunc("GET /v1/maps/{map}", g.downloadMap)
	m.HandleFunc("POST /v1/maps", g.uploadMap)
	m.HandleFunc("PATCH /v1/player", g.changePlayer)
	m.HandleFunc("PATCH /v1/role", g.changeRole)
	m.HandleFunc("PATCH /v1/settings", g.changeSettings)
	m.HandleFunc("POST /v1/start", g.start)
	m.HandleFunc("POST /v1/commands", g.command)
	m.HandleFunc("POST /v1/chat", g.sendChat)
	return m
}
