package main

// The Arena social hub is shared by both games and uses account IDs internally.
// Presence is process-local; local test mode also saves its bounded chat history.
import (
	"encoding/json"
	"errors"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"sort"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"
)

type socialProfile struct {
	Bio      string          `json:"bio,omitempty"`
	Friends  map[string]bool `json:"friends,omitempty"`
	Requests map[string]bool `json:"requests,omitempty"` // incoming
	Ignored  map[string]bool `json:"ignored,omitempty"`
}
type socialDisk struct {
	Version      int                          `json:"version"`
	Profiles     map[string]socialProfile     `json:"profiles"`
	Sequence     uint64                       `json:"sequence,omitempty"`
	History      []socialStoredMessage        `json:"history,omitempty"`
	Restrictions map[string]socialRestriction `json:"restrictions,omitempty"`
	Reports      []socialReport               `json:"reports,omitempty"`
	Audit        []socialAuditEntry           `json:"moderation_audit,omitempty"`
}
type socialRestriction struct {
	Until  time.Time `json:"until"`
	Ban    bool      `json:"ban,omitempty"`
	Reason string    `json:"reason,omitempty"`
}
type socialReport struct {
	ID              string    `json:"id"`
	Reporter        string    `json:"reporter"`
	Target          string    `json:"target"`
	TargetName      string    `json:"target_name"`
	MessageSequence uint64    `json:"message_sequence,omitempty"`
	Message         string    `json:"message,omitempty"`
	Reason          string    `json:"reason,omitempty"`
	CreatedAt       time.Time `json:"created_at"`
	Resolved        bool      `json:"resolved,omitempty"`
}
type socialAuditEntry struct {
	At              time.Time `json:"at"`
	Moderator       string    `json:"moderator"`
	Action          string    `json:"action"`
	Target          string    `json:"target"`
	ReportID        string    `json:"report_id,omitempty"`
	MessageSequence uint64    `json:"message_sequence,omitempty"`
}
type socialStoredMessage struct {
	Sequence       uint64 `json:"sequence"`
	From, To, Text string
	Channel        string    `json:"channel,omitempty"`
	At             time.Time `json:"at"`
	FromID         string    `json:"from_id"`
	ToID           string    `json:"to_id,omitempty"`
}
type socialRecord struct {
	Game   string `json:"game"`
	Mode   string `json:"mode"`
	MMR    int    `json:"mmr"`
	League string `json:"league"`
	Tier   int    `json:"tier"`
	Wins   int    `json:"wins"`
	Losses int    `json:"losses"`
	Draws  int    `json:"draws"`
	Games  int    `json:"games"`
	Rank   int    `json:"rank"`
}
type socialMatch struct {
	ReplayAvailable bool     `json:"replay_available"`
	MapID           string   `json:"map_id,omitempty"`
	MapName         string   `json:"map_name,omitempty"`
	MapMMRChange    int      `json:"map_mmr_change,omitempty"`
	ID              string   `json:"id"`
	Game            string   `json:"game"`
	Mode            string   `json:"mode"`
	Date            string   `json:"date"`
	Result          string   `json:"result"`
	MMRChange       int      `json:"mmr_change"`
	Opponents       []string `json:"opponents"`
}
type socialTournamentSummary struct {
	ID        string    `json:"id"`
	Name      string    `json:"name"`
	Game      string    `json:"game_id"`
	Mode      string    `json:"mode"`
	Format    string    `json:"format"`
	Status    string    `json:"status"`
	Result    string    `json:"result"`
	TeamName  string    `json:"team_name"`
	CreatedAt time.Time `json:"created_at"`
	Seed      int       `json:"seed"`
	Wins      int       `json:"wins"`
	Losses    int       `json:"losses"`
	Placement int       `json:"placement"`
}
type socialMessage struct {
	Sequence     uint64    `json:"sequence"`
	From         string    `json:"from"`
	To           string    `json:"to,omitempty"`
	Text         string    `json:"text"`
	Channel      string    `json:"channel,omitempty"`
	At           time.Time `json:"at"`
	Guest        bool      `json:"guest,omitempty"`
	Test         bool      `json:"test,omitempty"`
	fromID, toID string
}
type socialState struct {
	path            string
	data            socialDisk
	online          map[string]time.Time
	messages        []socialMessage
	sequence        uint64
	guest           map[string]bool
	fixtures        map[string]bool
	fixtureRequests map[string]bool
	persistMessages bool
}

func newSocialState(path string) (*socialState, error) {
	s := &socialState{path: path, data: socialDisk{Version: 1, Profiles: map[string]socialProfile{}}, online: map[string]time.Time{}, guest: map[string]bool{}}
	b, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	if json.Unmarshal(b, &s.data) != nil || s.data.Version != 1 || s.data.Profiles == nil {
		return nil, errors.New("invalid social database")
	}
	return s, nil
}
func (s *socialState) enableLocalHistory() error {
	if len(s.data.History) > 512 {
		return errors.New("invalid local chat history")
	}
	var last uint64
	for _, m := range s.data.History {
		if m.Sequence == 0 || m.Sequence <= last || m.Sequence > s.data.Sequence || m.FromID == "" || len(m.Text) > 256 {
			return errors.New("invalid local chat history")
		}
		last = m.Sequence
		if m.Channel == "" {
			m.Channel = "general"
		}
		s.messages = append(s.messages, socialMessage{Sequence: m.Sequence, From: m.From, To: m.To, Text: m.Text, Channel: m.Channel, At: m.At, fromID: m.FromID, toID: m.ToID})
	}
	s.sequence = s.data.Sequence
	s.persistMessages = true
	return nil
}
func (s *socialState) save() error {
	permanent := socialDisk{Version: s.data.Version, Profiles: map[string]socialProfile{}, Restrictions: s.data.Restrictions, Reports: s.data.Reports, Audit: s.data.Audit}
	for id, p := range s.data.Profiles {
		if s.guest[id] {
			continue
		}
		clean := socialProfile{Bio: p.Bio, Friends: map[string]bool{}, Requests: map[string]bool{}, Ignored: map[string]bool{}}
		for target, v := range p.Friends {
			if !s.guest[target] {
				clean.Friends[target] = v
			}
		}
		for target, v := range p.Requests {
			if !s.guest[target] {
				clean.Requests[target] = v
			}
		}
		for target, v := range p.Ignored {
			if !s.guest[target] {
				clean.Ignored[target] = v
			}
		}
		permanent.Profiles[id] = clean
	}
	if s.persistMessages {
		permanent.Sequence = s.sequence
		for _, m := range s.messages {
			if !s.guest[m.fromID] && (m.toID == "" || !s.guest[m.toID]) && !m.Test {
				permanent.History = append(permanent.History, socialStoredMessage{Sequence: m.Sequence, From: m.From, To: m.To, Text: m.Text, Channel: m.Channel, At: m.At, FromID: m.fromID, ToID: m.toID})
			}
		}
	}
	b, err := json.MarshalIndent(permanent, "", "  ")
	if err != nil {
		return err
	}
	dir := filepath.Dir(s.path)
	if err = os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	f, err := os.CreateTemp(dir, "social-*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if err = f.Chmod(0600); err != nil {
		f.Close()
		return err
	}
	if _, err = f.Write(b); err != nil {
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
	return os.Rename(f.Name(), s.path)
}
func (s *socialState) mutate(fn func()) error {
	backup, err := json.Marshal(s.data)
	if err != nil {
		return err
	}
	fn()
	if err = s.save(); err != nil {
		var prior socialDisk
		if json.Unmarshal(backup, &prior) == nil {
			s.data = prior
		}
		return err
	}
	return nil
}
func (s *socialState) profile(id string) socialProfile {
	p := s.data.Profiles[id]
	if p.Friends == nil {
		p.Friends = map[string]bool{}
	}
	if p.Requests == nil {
		p.Requests = map[string]bool{}
	}
	if p.Ignored == nil {
		p.Ignored = map[string]bool{}
	}
	return p
}
func (s *socialState) blocked(a, b string) bool {
	return s.profile(a).Ignored[b] || s.profile(b).Ignored[a]
}
func (a *authService) socialUser(name string) (account, bool) {
	name = strings.ToLower(strings.TrimSpace(name))
	for _, u := range a.users {
		if u.Name == name && name != "" {
			return u, true
		}
	}
	return account{}, false
}
func (a *authService) socialSession(w http.ResponseWriter, r *http.Request) (account, bool) {
	u, ok := a.ladderSession(r)
	if !ok {
		problem(w, 401, "sign in and choose a player name")
		return account{}, false
	}
	if a.social == nil {
		problem(w, 503, "social service unavailable")
		return account{}, false
	}
	return u, true
}

func (a *authService) socialModerator(u account) bool {
	if u.Local && (u.Name == "local_arena_mod" || u.Name == "local_moderator") {
		return true
	}
	for _, id := range strings.FieldsFunc(os.Getenv("WRA_MODERATOR_IDS"), func(r rune) bool { return r == ',' || r == ';' || r == ' ' || r == '\n' }) {
		if strings.TrimSpace(id) != "" && strings.TrimSpace(id) == u.ID {
			return true
		}
	}
	return false
}

func (a *authService) activeRestriction(id string, now time.Time) (socialRestriction, bool) {
	r, ok := a.social.data.Restrictions[id]
	if !ok || !r.Until.After(now) {
		return socialRestriction{}, false
	}
	return r, true
}

func (s *socialState) audit(entry socialAuditEntry) {
	s.data.Audit = append(s.data.Audit, entry)
	if len(s.data.Audit) > 1000 {
		s.data.Audit = append([]socialAuditEntry(nil), s.data.Audit[len(s.data.Audit)-1000:]...)
	}
}

func (a *authService) socialRoom(w http.ResponseWriter, r *http.Request) {
	after, err := strconv.ParseUint(r.URL.Query().Get("after"), 10, 64)
	if err != nil && r.URL.Query().Get("after") != "" {
		problem(w, 400, "invalid message cursor")
		return
	}
	channel := strings.TrimSpace(r.URL.Query().Get("channel"))
	if channel == "" {
		channel = "general"
	}
	if channel != "general" && channel != "warcraft1" && channel != "warcraft2" && channel != "dm" {
		problem(w, 400, "unknown chat channel")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.socialSession(w, r)
	if !ok {
		return
	}
	s := a.social
	peerID := ""
	if channel == "dm" {
		peer, found := a.socialUser(r.URL.Query().Get("peer"))
		if !found || peer.ID == u.ID || s.blocked(u.ID, peer.ID) {
			problem(w, 404, "direct message unavailable")
			return
		}
		peerID = peer.ID
	}
	now := time.Now()
	if restriction, active := a.activeRestriction(u.ID, now); active && restriction.Ban {
		problem(w, 403, "chat access is suspended until "+restriction.Until.UTC().Format(time.RFC3339))
		return
	}
	for id := range s.fixtures {
		s.online[id] = now
	}
	if len(s.fixtures) > 0 && !s.fixtureRequests[u.ID] {
		p := s.profile(u.ID)
		for id := range s.fixtures {
			p.Requests[id] = true
			break
		}
		s.data.Profiles[u.ID] = p
		if s.fixtureRequests == nil {
			s.fixtureRequests = map[string]bool{}
		}
		s.fixtureRequests[u.ID] = true
	}
	s.online[u.ID] = now
	for id, seen := range s.online {
		if now.Sub(seen) > 45*time.Second {
			delete(s.online, id)
		}
	}
	type person struct {
		Name      string `json:"name"`
		Friend    bool   `json:"friend"`
		Guest     bool   `json:"guest"`
		Test      bool   `json:"test"`
		Moderator bool   `json:"moderator,omitempty"`
	}
	people := []person{}
	p := s.profile(u.ID)
	for id := range s.online {
		other, exists := a.users[id]
		if exists && other.Name != "" && !s.blocked(u.ID, id) {
			people = append(people, person{Name: other.Name, Friend: p.Friends[id], Guest: other.Guest, Test: other.Test, Moderator: a.socialModerator(other)})
		}
	}
	sort.Slice(people, func(i, j int) bool { return people[i].Name < people[j].Name })
	playerTotal := len(people)
	if len(people) > 256 {
		people = people[:256]
	}
	messages := []socialMessage{}
	for _, m := range s.messages {
		if m.Sequence <= after || s.blocked(u.ID, m.fromID) {
			continue
		}
		if channel == "dm" {
			if m.toID == "" || !((m.fromID == u.ID && m.toID == peerID) || (m.fromID == peerID && m.toID == u.ID)) {
				continue
			}
		} else if m.Channel != channel || m.toID != "" {
			continue
		}
		messages = append(messages, m)
	}
	nextCursor := s.sequence
	if len(messages) > 30 {
		messages = messages[:30]
		nextCursor = messages[len(messages)-1].Sequence
	}
	friends, requests, ignored := []string{}, []string{}, []string{}
	for id := range p.Friends {
		if v, ok := a.users[id]; ok && v.Name != "" {
			friends = append(friends, v.Name)
		}
	}
	for id := range p.Requests {
		if v, ok := a.users[id]; ok && v.Name != "" && !s.blocked(u.ID, id) {
			requests = append(requests, v.Name)
		}
	}
	for id := range p.Ignored {
		if v, ok := a.users[id]; ok && v.Name != "" {
			ignored = append(ignored, v.Name)
		}
	}
	sort.Strings(friends)
	sort.Strings(requests)
	sort.Strings(ignored)
	moderator := a.socialModerator(u)
	pendingReports := 0
	if moderator {
		for _, report := range s.data.Reports {
			if !report.Resolved {
				pendingReports++
			}
		}
	}
	reply(w, 200, map[string]any{"players": people, "player_total": playerTotal, "messages": messages, "cursor": nextCursor, "friends": friends, "requests": requests, "ignored": ignored, "moderator": moderator, "moderation_pending": pendingReports})
}
func (a *authService) socialLeave(w http.ResponseWriter, r *http.Request) {
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.socialSession(w, r)
	if !ok {
		return
	}
	delete(a.social.online, u.ID)
	reply(w, 200, map[string]bool{"ok": true})
}
func (a *authService) socialMessage(w http.ResponseWriter, r *http.Request) {
	var in struct {
		To      string `json:"to"`
		Text    string `json:"text"`
		Channel string `json:"channel"`
	}
	if !body(w, r, &in) {
		return
	}
	in.Text = strings.TrimSpace(in.Text)
	if len(in.Text) < 1 || len(in.Text) > 256 || !utf8.ValidString(in.Text) || strings.ContainsAny(in.Text, "\r\n\x00") {
		problem(w, 400, "message must be 1-256 bytes on one line")
		return
	}
	if in.Channel == "" {
		in.Channel = "general"
	}
	if in.Channel != "general" && in.Channel != "warcraft1" && in.Channel != "warcraft2" {
		problem(w, 400, "unknown chat channel")
		return
	}
	for _, c := range in.Text {
		if c < 32 || c == 127 {
			problem(w, 400, "message contains control characters")
			return
		}
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.socialSession(w, r)
	if !ok {
		return
	}
	if restriction, active := a.activeRestriction(u.ID, time.Now()); active {
		if restriction.Ban || restriction.Until.After(time.Now()) {
			problem(w, 403, "you cannot chat until "+restriction.Until.UTC().Format(time.RFC3339))
			return
		}
	}
	if !a.limit.allow("social-message:"+u.ID, 8, 4*time.Second) {
		problem(w, 429, "sending too quickly")
		return
	}
	to := ""
	target := ""
	if strings.TrimSpace(in.To) != "" {
		v, found := a.socialUser(in.To)
		if !found || v.ID == u.ID || a.social.blocked(u.ID, v.ID) {
			problem(w, 404, "player unavailable")
			return
		}
		if time.Since(a.social.online[v.ID]) > 45*time.Second {
			problem(w, 409, "player is not in the shared room")
			return
		}
		target = v.ID
		to = v.Name
	}
	s := a.social
	var oldMessages []socialMessage
	oldSequence := s.sequence
	if s.persistMessages {
		oldMessages = append([]socialMessage(nil), s.messages...)
	}
	s.sequence++
	channel := in.Channel
	if target != "" {
		channel = "dm"
	}
	s.messages = append(s.messages, socialMessage{Sequence: s.sequence, From: u.Name, To: to, Text: in.Text, Channel: channel, At: time.Now().UTC(), Guest: u.Guest, fromID: u.ID, toID: target})
	if s.fixtures[target] {
		s.sequence++
		s.messages = append(s.messages, socialMessage{Sequence: s.sequence, From: to, To: u.Name, Text: "This is an automatic reply from a test player.", At: time.Now().UTC(), Test: true, fromID: target, toID: u.ID})
	}
	if len(s.messages) > 512 {
		s.messages = append([]socialMessage(nil), s.messages[len(s.messages)-512:]...)
	}
	if s.persistMessages {
		if err := s.save(); err != nil {
			s.messages = oldMessages
			s.sequence = oldSequence
			problem(w, 500, "could not save local chat message")
			return
		}
	}
	reply(w, 200, map[string]any{"sequence": s.sequence})
}
func (a *authService) socialRelation(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Name   string `json:"name"`
		Action string `json:"action"`
	}
	if !body(w, r, &in) {
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.socialSession(w, r)
	if !ok {
		return
	}
	other, found := a.socialUser(in.Name)
	if !found || other.ID == u.ID {
		problem(w, 404, "player unavailable")
		return
	}
	if !a.limit.allow("social-relation:"+u.ID, 30, time.Minute) {
		problem(w, 429, "too many requests")
		return
	}
	s := a.social
	p, q := s.profile(u.ID), s.profile(other.ID)
	if in.Action != "unignore" && in.Action != "ignore" && s.blocked(u.ID, other.ID) {
		problem(w, 404, "player unavailable")
		return
	}
	switch in.Action {
	case "friend":
		if len(q.Requests) >= 128 || len(p.Friends) >= 256 || len(q.Friends) >= 256 {
			problem(w, 409, "friend limit reached")
			return
		}
	case "accept":
		if !p.Requests[other.ID] || len(p.Friends) >= 256 || len(q.Friends) >= 256 {
			problem(w, 409, "friend request unavailable")
			return
		}
	case "ignore":
		if !p.Ignored[other.ID] && len(p.Ignored) >= 256 {
			problem(w, 409, "ignore list is full")
			return
		}
	case "remove", "unignore":
	default:
		problem(w, 400, "invalid social action")
		return
	}
	err := s.mutate(func() {
		switch in.Action {
		case "friend":
			if p.Requests[other.ID] || s.fixtures[other.ID] {
				delete(p.Requests, other.ID)
				p.Friends[other.ID] = true
				q.Friends[u.ID] = true
			} else if !p.Friends[other.ID] {
				q.Requests[u.ID] = true
			}
		case "accept":
			delete(p.Requests, other.ID)
			p.Friends[other.ID] = true
			q.Friends[u.ID] = true
		case "remove":
			delete(p.Friends, other.ID)
			delete(q.Friends, u.ID)
			delete(p.Requests, other.ID)
			delete(q.Requests, u.ID)
		case "ignore":
			p.Ignored[other.ID] = true
			delete(p.Friends, other.ID)
			delete(q.Friends, u.ID)
			delete(p.Requests, other.ID)
			delete(q.Requests, u.ID)
		case "unignore":
			delete(p.Ignored, other.ID)
		}
		s.data.Profiles[u.ID] = p
		s.data.Profiles[other.ID] = q
	})
	if err != nil {
		problem(w, 500, "could not save social settings")
		return
	}
	reply(w, 200, map[string]bool{"ok": true})
}
func (a *authService) socialBio(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Bio string `json:"bio"`
	}
	if !body(w, r, &in) {
		return
	}
	in.Bio = strings.TrimSpace(in.Bio)
	if len(in.Bio) > 512 || !utf8.ValidString(in.Bio) {
		problem(w, 400, "bio must be at most 512 bytes")
		return
	}
	for _, c := range in.Bio {
		if c < 32 && c != '\n' || c == 127 {
			problem(w, 400, "invalid bio")
			return
		}
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.socialSession(w, r)
	if !ok {
		return
	}
	if !a.limit.allow("social-bio:"+u.ID, 10, time.Minute) {
		problem(w, 429, "too many edits")
		return
	}
	p := a.social.profile(u.ID)
	p.Bio = in.Bio
	if err := a.social.mutate(func() { a.social.data.Profiles[u.ID] = p }); err != nil {
		problem(w, 500, "could not save bio")
		return
	}
	reply(w, 200, map[string]bool{"ok": true})
}
func (a *authService) socialProfileView(w http.ResponseWriter, r *http.Request) {
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.socialSession(w, r)
	if !ok {
		return
	}
	target, found := a.socialUser(r.URL.Query().Get("name"))
	if !found || a.social.blocked(u.ID, target.ID) {
		problem(w, 404, "player unavailable")
		return
	}
	records := []socialRecord{}
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		if !target.Guest || target.Local {
			for _, mode := range []string{"1v1", "2v2", "3v3", "4v4", "ffa"} {
				v := a.ladder.standingMode(game, mode, target.ID)
				league, tier := ladderLeague(v)
				records = append(records, socialRecord{game, mode, v.MMR, league, tier, v.Wins, v.Losses, v.Draws, v.Games, a.ladder.rankMode(game, mode, target.ID)})
			}
		}
	}
	p := a.social.profile(u.ID)
	if target.Test {
		records = sampleSocialRecords(target.ID)
	}
	matches := make([]socialMatch, 0, 20)
	if (!target.Guest || target.Local) && !target.Test {
		for _, match := range a.ladder.history(target.ID, 20) {
			entry := socialMatch{ReplayAvailable: match.Finished && match.Winner != -2 && trustedURL(match.URL), MapID: match.MapID, MapName: match.MapName, ID: match.ID, Game: match.GameID, Mode: match.Mode, Date: match.FinishedAt.Format(time.RFC3339), Result: "Draw"}
			if match.Winner == -2 {
				entry.Result = "Void"
			}
			for _, entrant := range match.Entrants {
				if entrant.UserID == target.ID {
					if match.Winner >= 0 && (match.Mode == "ffa" && entrant.Team == match.Winner || match.Mode != "ffa" && entrant.Team == match.Winner) {
						entry.Result = "Win"
						if slices.Contains(match.Forfeits, target.ID) {
							entry.Result = "Loss"
						}
					} else if match.Winner >= 0 {
						entry.Result = "Loss"
					}
					if match.Mode != "ffa" && slices.Contains(match.Forfeits, target.ID) {
						entry.Result = "Loss"
					}
					entry.MMRChange = entrant.After - entrant.Before
					entry.MapMMRChange = entrant.MapAfter - entrant.MapBefore
				} else if name := a.users[entrant.UserID].Name; name != "" {
					entry.Opponents = append(entry.Opponents, name)
				}
			}
			matches = append(matches, entry)
		}
	}
	tournaments := tournamentHistoryForProfile(a.tournaments, target.ID)
	reply(w, 200, map[string]any{"username": target.Name, "guest": target.Guest, "local": target.Local, "test": target.Test, "moderator": a.socialModerator(target), "bio": a.social.profile(target.ID).Bio, "online": time.Since(a.social.online[target.ID]) <= 45*time.Second, "friend": p.Friends[target.ID], "request": p.Requests[target.ID], "records": records, "map_records": a.ladder.mapProfile(target.ID), "matches": matches, "tournaments": tournaments})
}

func tournamentHistoryForProfile(store *tournamentStore, userID string) []socialTournamentSummary {
	if store == nil || userID == "" {
		return []socialTournamentSummary{}
	}
	history := make([]socialTournamentSummary, 0, 20)
	for _, t := range store.data.Tournaments {
		var team *tournamentEntrant
		for i := range t.Entrants {
			for _, member := range t.Entrants[i].Members {
				if member.UserID == userID {
					team = &t.Entrants[i]
					break
				}
			}
			if team != nil {
				break
			}
		}
		if team == nil {
			continue
		}
		entry := socialTournamentSummary{ID: t.ID, Name: t.Name, Game: t.Game, Mode: t.Mode, Format: t.Format, Status: t.Status, Result: "Registered", TeamName: team.TeamName, CreatedAt: t.CreatedAt, Seed: team.Seed}
		if t.Status == "in_progress" {
			entry.Result = "In progress"
		}
		if team.Status == "disqualified" {
			entry.Result = "Disqualified"
		}
		finalRound, finalWinner := 0, ""
		for _, match := range t.Matches {
			if match.Round > finalRound {
				finalRound, finalWinner = match.Round, match.Winner
			}
			if match.Status != "completed" || match.Players[0] == "" || match.Players[1] == "" {
				continue
			}
			if match.Players[0] == team.ID || match.Players[1] == team.ID {
				if match.Winner == team.ID {
					entry.Wins++
				} else {
					entry.Losses++
				}
			}
		}
		if t.Status == "completed" && team.Status != "disqualified" {
			if t.Format == "round_robin" {
				type standing struct {
					ID        string
					Wins, MMR int
					Name      string
				}
				standings := make([]standing, 0, len(t.Entrants))
				for _, candidate := range t.Entrants {
					if candidate.Status == "disqualified" {
						continue
					}
					wins := 0
					for _, match := range t.Matches {
						if match.Status == "completed" && match.Winner == candidate.ID {
							wins++
						}
					}
					standings = append(standings, standing{ID: candidate.ID, Wins: wins, MMR: candidate.MMR, Name: candidate.TeamName})
				}
				sort.Slice(standings, func(i, j int) bool {
					if standings[i].Wins != standings[j].Wins {
						return standings[i].Wins > standings[j].Wins
					}
					if standings[i].MMR != standings[j].MMR {
						return standings[i].MMR > standings[j].MMR
					}
					return strings.ToLower(standings[i].Name) < strings.ToLower(standings[j].Name)
				})
				for i, standing := range standings {
					if standing.ID == team.ID {
						entry.Placement = i + 1
						break
					}
				}
				switch entry.Placement {
				case 1:
					entry.Result = "Champion"
				case 2:
					entry.Result = "Runner-up"
				case 3:
					entry.Result = "Third place"
				default:
					entry.Result = "Completed"
				}
			} else if finalWinner == team.ID {
				entry.Placement = 1
				entry.Result = "Champion"
			} else if finalRound > 0 {
				for _, match := range t.Matches {
					if match.Round == finalRound && match.Winner == finalWinner && (match.Players[0] == team.ID || match.Players[1] == team.ID) {
						entry.Placement = 2
						entry.Result = "Runner-up"
						break
					}
				}
				if entry.Result == "Registered" {
					entry.Result = "Completed"
				}
			}
		}
		history = append(history, entry)
	}
	sort.Slice(history, func(i, j int) bool { return history[i].CreatedAt.After(history[j].CreatedAt) })
	if len(history) > 20 {
		history = history[:20]
	}
	return history
}

func (a *authService) socialReports(w http.ResponseWriter, r *http.Request) {
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.socialSession(w, r)
	if !ok {
		return
	}
	if !a.socialModerator(u) {
		problem(w, 403, "moderator access required")
		return
	}
	pending := make([]socialReport, 0, 32)
	for i := len(a.social.data.Reports) - 1; i >= 0 && len(pending) < 50; i-- {
		if !a.social.data.Reports[i].Resolved {
			pending = append(pending, a.social.data.Reports[i])
		}
	}
	reply(w, 200, map[string]any{"reports": pending, "moderator": true})
}

func (a *authService) socialModerate(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Action   string `json:"action"`
		Target   string `json:"target"`
		Sequence uint64 `json:"sequence"`
		ReportID string `json:"report_id"`
		Reason   string `json:"reason"`
	}
	if !body(w, r, &in) {
		return
	}
	in.Reason = strings.TrimSpace(in.Reason)
	if len(in.Reason) > 240 || !utf8.ValidString(in.Reason) {
		problem(w, 400, "reason must be at most 240 bytes")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	actor, ok := a.socialSession(w, r)
	if !ok {
		return
	}
	target, found := a.socialUser(in.Target)
	if in.Action == "report" {
		if !found || target.ID == actor.ID {
			problem(w, 404, "player unavailable")
			return
		}
		if !a.limit.allow("social-report:"+actor.ID, 5, 10*time.Minute) {
			problem(w, 429, "too many reports")
			return
		}
		if len(a.social.data.Reports) >= 1000 {
			problem(w, 503, "report queue is full")
			return
		}
		report := socialReport{ID: token(), Reporter: actor.Name, Target: target.ID, TargetName: target.Name, Reason: in.Reason, CreatedAt: time.Now().UTC(), MessageSequence: in.Sequence}
		if in.Sequence != 0 {
			for _, message := range a.social.messages {
				if message.Sequence == in.Sequence && message.fromID == target.ID && (message.toID == "" || message.toID == actor.ID || message.fromID == actor.ID) {
					report.Message = message.Text
					break
				}
			}
			if report.Message == "" {
				problem(w, 404, "message unavailable for report")
				return
			}
		}
		a.social.data.Reports = append(a.social.data.Reports, report)
		if err := a.social.save(); err != nil {
			a.social.data.Reports = a.social.data.Reports[:len(a.social.data.Reports)-1]
			problem(w, 500, "could not save report")
			return
		}
		reply(w, 200, map[string]any{"ok": true})
		return
	}
	if !a.socialModerator(actor) {
		problem(w, 403, "moderator access required")
		return
	}
	s := a.social
	if in.Action == "resolve" {
		for i := range s.data.Reports {
			if s.data.Reports[i].ID == in.ReportID && !s.data.Reports[i].Resolved {
				s.data.Reports[i].Resolved = true
				s.audit(socialAuditEntry{At: time.Now().UTC(), Moderator: actor.Name, Action: "resolve_report", Target: s.data.Reports[i].TargetName, ReportID: in.ReportID})
				if err := s.save(); err != nil {
					s.data.Reports[i].Resolved = false
					problem(w, 500, "could not save moderation action")
					return
				}
				reply(w, 200, map[string]any{"ok": true})
				return
			}
		}
		problem(w, 404, "report not found")
		return
	}
	if !found || target.ID == actor.ID || a.socialModerator(target) {
		problem(w, 404, "player unavailable for moderation")
		return
	}
	if in.Action == "delete" {
		if in.Sequence == 0 {
			problem(w, 400, "message sequence required")
			return
		}
		for i, message := range s.messages {
			if message.Sequence == in.Sequence && message.fromID == target.ID {
				old := s.messages
				s.messages = append(append([]socialMessage(nil), s.messages[:i]...), s.messages[i+1:]...)
				s.audit(socialAuditEntry{At: time.Now().UTC(), Moderator: actor.Name, Action: "delete_message", Target: target.Name, MessageSequence: in.Sequence})
				if err := s.save(); err != nil {
					s.messages = old
					problem(w, 500, "could not save moderation action")
					return
				}
				reply(w, 200, map[string]any{"ok": true})
				return
			}
		}
		problem(w, 404, "message unavailable")
		return
	}
	duration := time.Duration(0)
	ban := false
	switch in.Action {
	case "timeout":
		duration = 10 * time.Minute
	case "ban":
		duration = 24 * time.Hour
		ban = true
	default:
		problem(w, 400, "unknown moderation action")
		return
	}
	if s.data.Restrictions == nil {
		s.data.Restrictions = map[string]socialRestriction{}
	}
	old, had := s.data.Restrictions[target.ID]
	s.data.Restrictions[target.ID] = socialRestriction{Until: time.Now().UTC().Add(duration), Ban: ban, Reason: in.Reason}
	action := in.Action
	s.audit(socialAuditEntry{At: time.Now().UTC(), Moderator: actor.Name, Action: action, Target: target.Name})
	if err := s.save(); err != nil {
		if had {
			s.data.Restrictions[target.ID] = old
		} else {
			delete(s.data.Restrictions, target.ID)
		}
		s.data.Audit = s.data.Audit[:len(s.data.Audit)-1]
		problem(w, 500, "could not save moderation action")
		return
	}
	reply(w, 200, map[string]any{"ok": true, "until": s.data.Restrictions[target.ID].Until})
}

func (a *authService) socialRoutes(m *http.ServeMux) {
	m.HandleFunc("GET /v1/social/room", a.socialRoom)
	m.HandleFunc("POST /v1/social/leave", a.socialLeave)
	m.HandleFunc("POST /v1/social/message", a.socialMessage)
	m.HandleFunc("POST /v1/social/relation", a.socialRelation)
	m.HandleFunc("POST /v1/social/bio", a.socialBio)
	m.HandleFunc("GET /v1/social/profile", a.socialProfileView)
	m.HandleFunc("GET /v1/social/reports", a.socialReports)
	m.HandleFunc("POST /v1/social/moderate", a.socialModerate)
}
