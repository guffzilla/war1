package main

// Persistent, account-backed single-elimination tournaments for both games.

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

const (
	tournamentMaxCount    = 256
	tournamentMaxEntrants = 64
)

type arenaTournament struct {
	ID            string                  `json:"id"`
	Name          string                  `json:"name"`
	Game          string                  `json:"game_id"`
	Mode          string                  `json:"mode"`
	Format        string                  `json:"format"`
	Status        string                  `json:"status"`
	Organizer     string                  `json:"organizer"`
	OrganizerName string                  `json:"organizer_name"`
	CreatedAt     time.Time               `json:"created_at"`
	Entrants      []tournamentEntrant     `json:"entrants"`
	Matches       []tournamentMatch       `json:"matches,omitempty"`
	AdminAudit    []tournamentAdminAction `json:"admin_audit,omitempty"`
}
type tournamentEntrant struct {
	ID        string             `json:"entry_id,omitempty"`
	UserID    string             `json:"user_id"`
	Name      string             `json:"name"`
	TeamName  string             `json:"team_name,omitempty"`
	Members   []tournamentMember `json:"members,omitempty"`
	Status    string             `json:"status,omitempty"`
	Seed      int                `json:"seed"`
	CheckedIn bool               `json:"checked_in,omitempty"` // legacy single-player records
	MMR       int                `json:"mmr"`
	League    string             `json:"league"`
	Tier      int                `json:"tier"`
}
type tournamentMember struct {
	UserID    string `json:"user_id"`
	Name      string `json:"name"`
	CheckedIn bool   `json:"checked_in"`
	MMR       int    `json:"mmr"`
}
type tournamentMatch struct {
	ID               string            `json:"id"`
	Round            int               `json:"round"`
	Slot             int               `json:"slot"`
	Players          [2]string         `json:"players"`
	Winner           string            `json:"winner,omitempty"`
	Status           string            `json:"status"`
	Reports          map[string]string `json:"reports,omitempty"`
	Moderated        bool              `json:"moderated,omitempty"`
	ModeratedBy      string            `json:"moderated_by,omitempty"`
	ModerationReason string            `json:"moderation_reason,omitempty"`
}
type tournamentAdminAction struct {
	At     time.Time `json:"at"`
	Actor  string    `json:"actor"`
	Action string    `json:"action"`
	Target string    `json:"target,omitempty"`
	Reason string    `json:"reason,omitempty"`
}
type tournamentDisk struct {
	Version     int                        `json:"version"`
	Tournaments map[string]arenaTournament `json:"tournaments"`
}
type tournamentPublicEntrant struct {
	ID        string                   `json:"id"`
	Name      string                   `json:"name"`
	Captain   string                   `json:"captain"`
	Players   []tournamentPublicMember `json:"players"`
	Capacity  int                      `json:"capacity"`
	CheckedIn bool                     `json:"checked_in"`
	Seed      int                      `json:"seed"`
	MMR       int                      `json:"mmr"`
	League    string                   `json:"league"`
	Tier      int                      `json:"tier"`
	Status    string                   `json:"status,omitempty"`
}
type tournamentPublicMember struct {
	Name      string `json:"name"`
	CheckedIn bool   `json:"checked_in"`
}
type tournamentPublicMatch struct {
	ID               string    `json:"id"`
	Round            int       `json:"round"`
	Slot             int       `json:"slot"`
	Players          [2]string `json:"players"`
	Winner           string    `json:"winner,omitempty"`
	Status           string    `json:"status"`
	ReportCount      int       `json:"report_count"`
	Moderated        bool      `json:"moderated,omitempty"`
	ModeratedBy      string    `json:"moderated_by,omitempty"`
	ModerationReason string    `json:"moderation_reason,omitempty"`
}
type tournamentPublicView struct {
	ID            string                    `json:"id"`
	Name          string                    `json:"name"`
	Game          string                    `json:"game_id"`
	Mode          string                    `json:"mode"`
	Format        string                    `json:"format"`
	Status        string                    `json:"status"`
	OrganizerName string                    `json:"organizer_name"`
	CanManage     bool                      `json:"can_manage,omitempty"`
	CreatedAt     time.Time                 `json:"created_at"`
	Entrants      []tournamentPublicEntrant `json:"entrants"`
	Matches       []tournamentPublicMatch   `json:"matches,omitempty"`
}
type tournamentStore struct {
	path string
	data tournamentDisk // guarded by authService.mu
}

func newTournamentStore(path string) (*tournamentStore, error) {
	s := &tournamentStore{path: path, data: tournamentDisk{Version: 1, Tournaments: map[string]arenaTournament{}}}
	b, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	if err = json.Unmarshal(b, &s.data); err != nil || s.data.Version != 1 || s.data.Tournaments == nil {
		return nil, errors.New("invalid tournament database")
	}
	migrated := false
	for id, t := range s.data.Tournaments {
		if id == "" || t.ID != id || len(t.Entrants) > tournamentMaxEntrants || (!ladderGame(t.Game) && t.Game != gameWarcraft2) || !validTournamentMode(t.Mode) {
			return nil, errors.New("invalid stored tournament")
		}
		for i := range t.Entrants {
			entrant := &t.Entrants[i]
			if entrant.ID == "" {
				entrant.ID = token()
				migrated = true
			}
			if len(entrant.Members) == 0 {
				entrant.Members = []tournamentMember{{UserID: entrant.UserID, Name: entrant.Name, CheckedIn: entrant.CheckedIn, MMR: entrant.MMR}}
				migrated = true
			}
			if entrant.TeamName == "" {
				entrant.TeamName = entrant.Name
				migrated = true
			}
		}
		// Old brackets stored account IDs in match slots; replace them with the
		// opaque entrant IDs introduced for roster-based events.
		entryByAccount := make(map[string]string, len(t.Entrants))
		for _, entrant := range t.Entrants {
			if entrant.UserID != "" {
				entryByAccount[entrant.UserID] = entrant.ID
			}
		}
		for i := range t.Matches {
			for side, accountID := range t.Matches[i].Players {
				if entryID := entryByAccount[accountID]; entryID != "" {
					t.Matches[i].Players[side] = entryID
					migrated = true
				}
			}
			if entryID := entryByAccount[t.Matches[i].Winner]; entryID != "" {
				t.Matches[i].Winner = entryID
				migrated = true
			}
			for reporter, accountID := range t.Matches[i].Reports {
				if entryID := entryByAccount[accountID]; entryID != "" {
					t.Matches[i].Reports[reporter] = entryID
					migrated = true
				}
			}
		}
		s.data.Tournaments[id] = t
	}
	if migrated {
		if err := s.persist(s.data); err != nil {
			return nil, fmt.Errorf("persist tournament roster migration: %w", err)
		}
	}
	return s, nil
}
func (s *tournamentStore) persist(next tournamentDisk) error {
	b, err := json.MarshalIndent(next, "", "  ")
	if err != nil {
		return err
	}
	if err = os.MkdirAll(filepath.Dir(s.path), 0700); err != nil {
		return err
	}
	f, err := os.CreateTemp(filepath.Dir(s.path), "tournaments-*.tmp")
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
func (s *tournamentStore) commit(t arenaTournament) error {
	next := tournamentDisk{Version: 1, Tournaments: make(map[string]arenaTournament, len(s.data.Tournaments)+1)}
	for id, old := range s.data.Tournaments {
		next.Tournaments[id] = old
	}
	next.Tournaments[t.ID] = t
	if err := s.persist(next); err != nil {
		return err
	}
	s.data = next
	return nil
}
func validTournamentMode(mode string) bool {
	_, _, valid := ladderMode(mode)
	return valid
}
func publicTournament(t arenaTournament) tournamentPublicView {
	view := tournamentPublicView{ID: t.ID, Name: t.Name, Game: t.Game, Mode: t.Mode, Format: t.Format, Status: t.Status, OrganizerName: t.OrganizerName, CreatedAt: t.CreatedAt, Entrants: make([]tournamentPublicEntrant, 0, len(t.Entrants)), Matches: make([]tournamentPublicMatch, 0, len(t.Matches))}
	for _, entrant := range t.Entrants {
		publicPlayers := make([]tournamentPublicMember, 0, len(entrant.Members))
		captain := entrant.Name
		for i, member := range entrant.Members {
			publicPlayers = append(publicPlayers, tournamentPublicMember{Name: member.Name, CheckedIn: member.CheckedIn})
			if i == 0 {
				captain = member.Name
			}
		}
		capacity := tournamentTeamSize(t.Mode)
		view.Entrants = append(view.Entrants, tournamentPublicEntrant{ID: entrant.ID, Name: entrant.TeamName, Captain: captain, Players: publicPlayers, Capacity: capacity, CheckedIn: tournamentReady(entrant, t.Mode), Seed: entrant.Seed, MMR: entrant.MMR, League: entrant.League, Tier: entrant.Tier, Status: entrant.Status})
	}
	for _, match := range t.Matches {
		view.Matches = append(view.Matches, tournamentPublicMatch{ID: match.ID, Round: match.Round, Slot: match.Slot, Players: match.Players, Winner: match.Winner, Status: match.Status, ReportCount: len(match.Reports), Moderated: match.Moderated, ModeratedBy: match.ModeratedBy, ModerationReason: match.ModerationReason})
	}
	return view
}
func tournamentEntrantByID(t arenaTournament, id string) *tournamentEntrant {
	for i := range t.Entrants {
		if t.Entrants[i].ID == id {
			return &t.Entrants[i]
		}
	}
	return nil
}
func tournamentPlayerEnrolled(t arenaTournament, user string) bool {
	for _, entrant := range t.Entrants {
		for _, member := range entrant.Members {
			if member.UserID == user {
				return true
			}
		}
	}
	return false
}
func tournamentTeamSize(mode string) int {
	_, players, ok := ladderMode(mode)
	if !ok || mode == "ffa" {
		return 0
	}
	return players / 2
}
func tournamentReady(entrant tournamentEntrant, mode string) bool {
	if len(entrant.Members) != tournamentTeamSize(mode) {
		return false
	}
	for _, m := range entrant.Members {
		if !m.CheckedIn {
			return false
		}
	}
	return true
}
func (a *authService) tournamentCanManage(u account, t arenaTournament) bool {
	return t.Organizer == u.ID || a.socialModerator(u)
}
func (a *authService) tournamentCanManageSession(r *http.Request, t arenaTournament) bool {
	a.prune()
	session, ok := a.sessions[digest(bearer(r))]
	if !ok {
		return false
	}
	u, ok := a.users[session.User]
	return ok && !u.Guest && !u.Test && a.tournamentCanManage(u, t)
}
func tournamentRankForTeam(store *ladderStore, game, mode string, members []tournamentMember) (int, string, int) {
	if len(members) == 0 {
		return ladderInitialMMR, "Placement", 0
	}
	total, games := 0, 0
	for _, member := range members {
		total += member.MMR
		if store != nil {
			games += store.standingMode(game, mode, member.UserID).Games
		}
	}
	mmr := total / len(members)
	league, tier := ladderLeague(ladderStanding{MMR: mmr, Games: games / len(members)})
	return mmr, league, tier
}
func tournamentRank(store *ladderStore, game, mode, user string) (int, string, int) {
	if store == nil {
		return ladderInitialMMR, "Placement", 0
	}
	standing := store.standingMode(game, mode, user)
	league, tier := ladderLeague(standing)
	return standing.MMR, league, tier
}
func tournamentTeamName(captain, mode string) string {
	if mode == "1v1" {
		return captain
	}
	return captain + "'s team"
}
func refreshTournamentEntrantRank(store *ladderStore, t *arenaTournament, entrant *tournamentEntrant) {
	entrant.MMR, entrant.League, entrant.Tier = tournamentRankForTeam(store, t.Game, t.Mode, entrant.Members)
}
func (a *authService) tournamentUser(w http.ResponseWriter, r *http.Request) (account, bool) {
	a.prune()
	session, ok := a.sessions[digest(bearer(r))]
	if !ok {
		problem(w, 401, "sign in to use tournaments")
		return account{}, false
	}
	u, ok := a.users[session.User]
	if !ok || u.Name == "" {
		problem(w, 401, "choose an Arena player name first")
		return account{}, false
	}
	if u.Guest || u.Test {
		problem(w, 403, "tournaments require a registered account")
		return account{}, false
	}
	return u, true
}
func (a *authService) tournamentList(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodPost {
		a.tournamentCreate(w, r)
		return
	}
	if r.Method != http.MethodGet {
		problem(w, 405, "method not allowed")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.tournaments == nil {
		reply(w, 200, []arenaTournament{})
		return
	}
	list := make([]tournamentPublicView, 0, len(a.tournaments.data.Tournaments))
	for _, t := range a.tournaments.data.Tournaments {
		if !ladderGame(t.Game) {
			continue
		}
		view := publicTournament(t)
		view.CanManage = a.tournamentCanManageSession(r, t)
		list = append(list, view)
	}
	// Newest first; keep the response bounded for the launcher.
	for i := 0; i < len(list); i++ {
		for j := i + 1; j < len(list); j++ {
			if list[j].CreatedAt.After(list[i].CreatedAt) {
				list[i], list[j] = list[j], list[i]
			}
		}
	}
	if len(list) > 100 {
		list = list[:100]
	}
	reply(w, 200, list)
}
func (a *authService) tournamentCreate(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Name   string `json:"name"`
		GameID string `json:"game_id"`
		Mode   string `json:"mode"`
		Format string `json:"format"`
	}
	if !body(w, r, &in) {
		return
	}
	in.Name = strings.TrimSpace(in.Name)
	mode, _, valid := ladderMode(in.Mode)
	if len(in.Name) < 3 || len(in.Name) > 48 || !valid || tournamentTeamSize(mode) == 0 || !ladderGame(in.GameID) {
		problem(w, 400, "enter a 3-48 character name and choose Warcraft I/II 1v1, 2v2, 3v3 or 4v4")
		return
	}
	if in.Format == "" {
		in.Format = "single_elimination"
	}
	if in.Format != "single_elimination" && in.Format != "round_robin" {
		problem(w, 400, "choose single elimination or round robin")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	u, ok := a.tournamentUser(w, r)
	if !ok {
		return
	}
	if a.tournaments == nil {
		problem(w, 503, "tournament service is not initialized")
		return
	}
	if len(a.tournaments.data.Tournaments) >= tournamentMaxCount {
		problem(w, 503, "tournament capacity reached")
		return
	}
	id := token()
	t := arenaTournament{ID: id, Name: in.Name, Game: in.GameID, Mode: mode, Format: in.Format, Status: "registration_open", Organizer: u.ID, OrganizerName: u.Name, CreatedAt: time.Now().UTC(), Entrants: []tournamentEntrant{}, Matches: []tournamentMatch{}}
	mmr, league, tier := tournamentRank(a.ladder, t.Game, t.Mode, u.ID)
	teamID := token()
	member := tournamentMember{UserID: u.ID, Name: u.Name, CheckedIn: true, MMR: mmr}
	t.Entrants = append(t.Entrants, tournamentEntrant{ID: teamID, UserID: u.ID, Name: u.Name, TeamName: tournamentTeamName(u.Name, mode), Members: []tournamentMember{member}, Seed: 1, MMR: mmr, League: league, Tier: tier})
	if err := a.tournaments.commit(t); err != nil {
		problem(w, 500, "could not save tournament")
		return
	}
	view := publicTournament(t)
	view.CanManage = true
	reply(w, 201, view)
}
func (a *authService) tournamentRoute(w http.ResponseWriter, r *http.Request) {
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	if len(parts) < 3 || parts[0] != "v1" || parts[1] != "tournaments" {
		problem(w, 404, "tournament not found")
		return
	}
	id := parts[2]
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.tournaments == nil {
		problem(w, 503, "tournament service is not initialized")
		return
	}
	t, ok := a.tournaments.data.Tournaments[id]
	if !ok || !ladderGame(t.Game) {
		problem(w, 404, "tournament not found")
		return
	}
	// Routes stage changes until commit succeeds. A shallow struct copy shares
	// rosters/reports with the stored event and leaks failed actions into it.
	t = cloneTournament(t)
	if len(parts) == 3 && r.Method == http.MethodGet {
		view := publicTournament(t)
		view.CanManage = a.tournamentCanManageSession(r, t)
		reply(w, 200, view)
		return
	}
	if len(parts) != 4 || r.Method != http.MethodPost {
		problem(w, 404, "tournament action not found")
		return
	}
	u, ok := a.tournamentUser(w, r)
	if !ok {
		return
	}
	t.Entrants = append([]tournamentEntrant(nil), t.Entrants...)
	for i := range t.Entrants {
		t.Entrants[i].Members = append([]tournamentMember(nil), t.Entrants[i].Members...)
	}
	t.Matches = cloneTournamentMatches(t.Matches)
	switch parts[3] {
	case "join":
		if t.Status != "registration_open" {
			problem(w, 409, "registration is closed")
			return
		}
		for _, e := range t.Entrants {
			for _, member := range e.Members {
				if member.UserID == u.ID {
					view := publicTournament(t)
					view.CanManage = a.tournamentCanManage(u, t)
					reply(w, 200, view)
					return
				}
			}
		}
		if len(t.Entrants) >= tournamentMaxEntrants {
			problem(w, 409, "tournament is full")
			return
		}
		mmr, league, tier := tournamentRank(a.ladder, t.Game, t.Mode, u.ID)
		teamID := token()
		member := tournamentMember{UserID: u.ID, Name: u.Name, MMR: mmr}
		t.Entrants = append(t.Entrants, tournamentEntrant{ID: teamID, UserID: u.ID, Name: u.Name, TeamName: tournamentTeamName(u.Name, t.Mode), Members: []tournamentMember{member}, Seed: len(t.Entrants) + 1, MMR: mmr, League: league, Tier: tier})
	case "team-join":
		if t.Status != "registration_open" {
			problem(w, 409, "registration is closed")
			return
		}
		var in struct {
			TeamID string `json:"team_id"`
		}
		if !body(w, r, &in) {
			return
		}
		if tournamentPlayerEnrolled(t, u.ID) {
			problem(w, 409, "you already belong to a tournament team")
			return
		}
		team := tournamentEntrantByID(t, in.TeamID)
		if team == nil {
			problem(w, 404, "team not found")
			return
		}
		if len(team.Members) >= tournamentTeamSize(t.Mode) {
			problem(w, 409, "that team is full")
			return
		}
		mmr, _, _ := tournamentRank(a.ladder, t.Game, t.Mode, u.ID)
		team.Members = append(team.Members, tournamentMember{UserID: u.ID, Name: u.Name, MMR: mmr})
		refreshTournamentEntrantRank(a.ladder, &t, team)
	case "leave":
		if t.Status != "registration_open" {
			problem(w, 409, "cannot leave after the bracket starts")
			return
		}
		if u.ID == t.Organizer {
			problem(w, 409, "organizer cannot leave their own tournament")
			return
		}
		for i := 0; i < len(t.Entrants); i++ {
			entrant := &t.Entrants[i]
			memberAt := -1
			for j, m := range entrant.Members {
				if m.UserID == u.ID {
					memberAt = j
					break
				}
			}
			if memberAt < 0 {
				continue
			}
			if entrant.UserID == u.ID {
				t.Entrants = append(t.Entrants[:i], t.Entrants[i+1:]...)
			} else {
				entrant.Members = append(entrant.Members[:memberAt], entrant.Members[memberAt+1:]...)
				refreshTournamentEntrantRank(a.ladder, &t, entrant)
			}
			break
		}
		for i := range t.Entrants {
			t.Entrants[i].Seed = i + 1
		}
	case "remove-team":
		if !a.tournamentCanManage(u, t) {
			problem(w, 403, "tournament organizer or moderator access required")
			return
		}
		if t.Status != "registration_open" {
			problem(w, 409, "teams can only be removed before the bracket starts")
			return
		}
		var in struct {
			TeamID string `json:"team_id"`
			Reason string `json:"reason"`
		}
		if !body(w, r, &in) {
			return
		}
		at := -1
		for i := range t.Entrants {
			if t.Entrants[i].ID == in.TeamID {
				at = i
				break
			}
		}
		if at < 0 {
			problem(w, 404, "team not found")
			return
		}
		teamName := t.Entrants[at].TeamName
		t.Entrants = append(t.Entrants[:at], t.Entrants[at+1:]...)
		for i := range t.Entrants {
			t.Entrants[i].Seed = i + 1
		}
		a.appendTournamentAudit(&t, u, "remove_team", teamName, in.Reason)
	case "remove-player":
		if !a.tournamentCanManage(u, t) {
			problem(w, 403, "tournament organizer or moderator access required")
			return
		}
		if t.Status != "registration_open" {
			problem(w, 409, "rosters can only be edited before the bracket starts")
			return
		}
		var in struct {
			TeamID     string `json:"team_id"`
			MemberName string `json:"member_name"`
			Reason     string `json:"reason"`
		}
		if !body(w, r, &in) {
			return
		}
		team := tournamentEntrantByID(t, in.TeamID)
		if team == nil {
			problem(w, 404, "team not found")
			return
		}
		memberAt := -1
		for i, member := range team.Members {
			if strings.EqualFold(member.Name, strings.TrimSpace(in.MemberName)) {
				memberAt = i
				break
			}
		}
		if memberAt < 0 {
			problem(w, 404, "team member not found")
			return
		}
		removed := team.Members[memberAt]
		team.Members = append(team.Members[:memberAt], team.Members[memberAt+1:]...)
		if len(team.Members) == 0 {
			for i := range t.Entrants {
				if t.Entrants[i].ID == team.ID {
					t.Entrants = append(t.Entrants[:i], t.Entrants[i+1:]...)
					break
				}
			}
		} else {
			if removed.UserID == team.UserID {
				team.UserID = team.Members[0].UserID
				team.Name = team.Members[0].Name
				team.TeamName = tournamentTeamName(team.Name, t.Mode)
			}
			for i := range team.Members {
				team.Members[i].CheckedIn = false
			}
			refreshTournamentEntrantRank(a.ladder, &t, team)
		}
		for i := range t.Entrants {
			t.Entrants[i].Seed = i + 1
		}
		a.appendTournamentAudit(&t, u, "remove_player", removed.Name, in.Reason)
	case "disqualify-team":
		if !a.tournamentCanManage(u, t) {
			problem(w, 403, "tournament organizer or moderator access required")
			return
		}
		if t.Status != "in_progress" {
			problem(w, 409, "only an active tournament team can be disqualified")
			return
		}
		var in struct {
			TeamID string `json:"team_id"`
			Reason string `json:"reason"`
		}
		if !body(w, r, &in) {
			return
		}
		team := tournamentEntrantByID(t, in.TeamID)
		if team == nil {
			problem(w, 404, "team not found")
			return
		}
		matchAt, opponent := -1, ""
		for i := range t.Matches {
			m := &t.Matches[i]
			if m.Status != "awaiting_result" && m.Status != "reported" && m.Status != "disputed" {
				continue
			}
			if m.Players[0] == team.ID {
				matchAt, opponent = i, m.Players[1]
				break
			}
			if m.Players[1] == team.ID {
				matchAt, opponent = i, m.Players[0]
				break
			}
		}
		if matchAt < 0 || opponent == "" {
			problem(w, 409, "that team has no active match to disqualify from")
			return
		}
		team.Status = "disqualified"
		if strings.TrimSpace(in.Reason) == "" {
			in.Reason = "Team disqualified by tournament staff."
		}
		advanceTournamentWinner(&t, matchAt, opponent)
		m := &t.Matches[matchAt]
		m.Moderated = true
		m.ModeratedBy = u.Name
		m.ModerationReason = strings.TrimSpace(in.Reason)
		a.appendTournamentAudit(&t, u, "disqualify_team", team.TeamName, in.Reason)
	case "check-in":
		if t.Status != "registration_open" {
			problem(w, 409, "check-in is closed")
			return
		}
		found := false
		for i := range t.Entrants {
			for j := range t.Entrants[i].Members {
				if t.Entrants[i].Members[j].UserID == u.ID {
					t.Entrants[i].Members[j].CheckedIn = true
					found = true
				}
			}
		}
		if !found {
			problem(w, 403, "join this tournament before checking in")
			return
		}
	case "start":
		if t.Organizer != u.ID {
			problem(w, 403, "only the organizer can start the tournament")
			return
		}
		if t.Status != "registration_open" || len(t.Entrants) < 2 {
			problem(w, 409, "at least two entrants are needed and registration must be open")
			return
		}
		checkedIn := t.Entrants[:0]
		for _, entrant := range t.Entrants {
			if tournamentReady(entrant, t.Mode) {
				checkedIn = append(checkedIn, entrant)
			}
		}
		t.Entrants = checkedIn
		sort.Slice(t.Entrants, func(i, j int) bool {
			if t.Entrants[i].MMR != t.Entrants[j].MMR {
				return t.Entrants[i].MMR > t.Entrants[j].MMR
			}
			return strings.ToLower(t.Entrants[i].TeamName) < strings.ToLower(t.Entrants[j].TeamName)
		})
		for i := range t.Entrants {
			t.Entrants[i].Seed = i + 1
		}
		if len(t.Entrants) < 2 {
			problem(w, 409, "at least two full teams must check in")
			return
		}
		if err := generateTournamentBracket(&t); err != nil {
			problem(w, 500, "could not generate bracket")
			return
		}
	case "report":
		if t.Status != "in_progress" {
			problem(w, 409, "tournament is not in progress")
			return
		}
		var in struct {
			MatchID string `json:"match_id"`
			Winner  string `json:"winner"`
		}
		if !body(w, r, &in) {
			return
		}
		matchAt := -1
		for i := range t.Matches {
			if t.Matches[i].ID == in.MatchID {
				matchAt = i
				break
			}
		}
		if matchAt < 0 {
			problem(w, 404, "match not found")
			return
		}
		m := &t.Matches[matchAt]
		if m.Status != "awaiting_result" && m.Status != "reported" && m.Status != "disputed" {
			problem(w, 409, "match is not awaiting a result")
			return
		}
		teamA, teamB := tournamentEntrantByID(t, m.Players[0]), tournamentEntrantByID(t, m.Players[1])
		if teamA == nil || teamB == nil || teamA.UserID != u.ID && teamB.UserID != u.ID {
			problem(w, 403, "only a team captain can report a tournament match")
			return
		}
		if in.Winner != m.Players[0] && in.Winner != m.Players[1] {
			problem(w, 400, "winner must be one of the match teams")
			return
		}
		if m.Reports == nil {
			m.Reports = map[string]string{}
		}
		m.Reports[u.ID] = in.Winner
		resolveTournamentReports(&t, matchAt)
	case "resolve":
		if !a.tournamentCanManage(u, t) {
			problem(w, 403, "tournament organizer or moderator access required")
			return
		}
		var in struct {
			MatchID string `json:"match_id"`
			Winner  string `json:"winner"`
		}
		if !body(w, r, &in) {
			return
		}
		matchAt := -1
		for i := range t.Matches {
			if t.Matches[i].ID == in.MatchID {
				matchAt = i
				break
			}
		}
		if matchAt < 0 {
			problem(w, 404, "match not found")
			return
		}
		m := &t.Matches[matchAt]
		if m.Status != "disputed" || in.Winner != m.Players[0] && in.Winner != m.Players[1] {
			problem(w, 409, "select a team as winner of a disputed match")
			return
		}
		advanceTournamentWinner(&t, matchAt, in.Winner)
		m.Moderated = true
		m.ModeratedBy = u.Name
		m.ModerationReason = "Resolved by tournament organizer or moderator."
		a.appendTournamentAudit(&t, u, "resolve_result", m.ID, m.ModerationReason)
	case "moderate-result":
		if !a.tournamentCanManage(u, t) {
			problem(w, 403, "tournament organizer or moderator access required")
			return
		}
		var in struct {
			MatchID string `json:"match_id"`
			Winner  string `json:"winner"`
			Reason  string `json:"reason"`
		}
		if !body(w, r, &in) {
			return
		}
		in.Reason = strings.TrimSpace(in.Reason)
		if len(in.Reason) < 8 || len(in.Reason) > 240 {
			problem(w, 400, "moderation reason must be 8-240 characters")
			return
		}
		matchAt := -1
		for i := range t.Matches {
			if t.Matches[i].ID == in.MatchID {
				matchAt = i
				break
			}
		}
		if matchAt < 0 {
			problem(w, 404, "match not found")
			return
		}
		m := &t.Matches[matchAt]
		if m.Status != "awaiting_result" && m.Status != "reported" && m.Status != "disputed" && m.Status != "completed" {
			problem(w, 409, "match is not eligible for moderation")
			return
		}
		if in.Winner != m.Players[0] && in.Winner != m.Players[1] {
			problem(w, 400, "winner must be one of the match teams")
			return
		}
		if m.Status == "completed" {
			correctCompletedTournamentResult(&t, matchAt, in.Winner)
		} else {
			advanceTournamentWinner(&t, matchAt, in.Winner)
		}
		m.Moderated = true
		m.ModeratedBy = u.Name
		m.ModerationReason = in.Reason
		a.appendTournamentAudit(&t, u, "moderate_result", m.ID, in.Reason)
	default:
		problem(w, 404, "tournament action not found")
		return
	}
	if err := a.tournaments.commit(t); err != nil {
		problem(w, 500, "could not save tournament")
		return
	}
	view := publicTournament(t)
	view.CanManage = a.tournamentCanManage(u, t)
	reply(w, 200, view)
}
func (a *authService) appendTournamentAudit(t *arenaTournament, actor account, action, target, reason string) {
	t.AdminAudit = append(t.AdminAudit, tournamentAdminAction{At: time.Now().UTC(), Actor: actor.Name, Action: action, Target: target, Reason: strings.TrimSpace(reason)})
	if len(t.AdminAudit) > 512 {
		t.AdminAudit = append([]tournamentAdminAction(nil), t.AdminAudit[len(t.AdminAudit)-512:]...)
	}
}
func generateTournamentBracket(t *arenaTournament) error {
	if len(t.Entrants) < 2 || len(t.Entrants) > tournamentMaxEntrants {
		return fmt.Errorf("invalid entrant count")
	}
	if t.Format == "round_robin" {
		generateRoundRobin(t)
		return nil
	}
	n := 1
	for n < len(t.Entrants) {
		n *= 2
	}
	rounds := 1
	for (1 << rounds) < n {
		rounds++
	}
	t.Matches = nil
	byRound := make([][]int, rounds)
	for r := 0; r < rounds; r++ {
		count := n >> (r + 1)
		byRound[r] = make([]int, count)
		for slot := 0; slot < count; slot++ {
			byRound[r][slot] = len(t.Matches)
			t.Matches = append(t.Matches, tournamentMatch{ID: token(), Round: r + 1, Slot: slot + 1, Status: "waiting", Reports: map[string]string{}})
		}
	}
	seedOrder := tournamentSeedOrder(n)
	for slot := 0; slot < n/2; slot++ {
		i := byRound[0][slot]
		leftSeed, rightSeed := seedOrder[slot*2], seedOrder[slot*2+1]
		if leftSeed <= len(t.Entrants) {
			t.Matches[i].Players[0] = t.Entrants[leftSeed-1].ID
		}
		if rightSeed <= len(t.Entrants) {
			t.Matches[i].Players[1] = t.Entrants[rightSeed-1].ID
		}
		switch {
		case t.Matches[i].Players[0] == "":
			t.Matches[i].Winner = t.Matches[i].Players[1]
			t.Matches[i].Status = "bye"
		case t.Matches[i].Players[1] == "":
			t.Matches[i].Winner = t.Matches[i].Players[0]
			t.Matches[i].Status = "bye"
		default:
			t.Matches[i].Status = "awaiting_result"
		}
	}
	for r := 1; r < rounds; r++ {
		for _, matchAt := range byRound[r] {
			t.Matches[matchAt].Status = "waiting"
		}
	}
	for i := range t.Matches {
		if t.Matches[i].Status == "bye" {
			advanceTournamentWinner(t, i, t.Matches[i].Winner)
		}
	}
	if rounds == 1 && len(t.Matches) == 1 && t.Matches[0].Status == "completed" {
		t.Status = "completed"
	} else {
		t.Status = "in_progress"
	}
	return nil
}
func generateRoundRobin(t *arenaTournament) {
	players := make([]string, len(t.Entrants))
	for i, entrant := range t.Entrants {
		players[i] = entrant.ID
	}
	if len(players)%2 != 0 {
		players = append(players, "")
	}
	t.Matches = nil
	for round := 0; round < len(players)-1; round++ {
		slot := 1
		for i := 0; i < len(players)/2; i++ {
			left, right := players[i], players[len(players)-1-i]
			if left != "" && right != "" {
				t.Matches = append(t.Matches, tournamentMatch{ID: token(), Round: round + 1, Slot: slot, Players: [2]string{left, right}, Status: "awaiting_result", Reports: map[string]string{}})
				slot++
			}
		}
		last := players[len(players)-1]
		copy(players[2:], players[1:len(players)-1])
		players[1] = last
	}
	t.Status = "in_progress"
}
func tournamentSeedOrder(size int) []int {
	order := []int{1, 2}
	for len(order) < size {
		maximum := len(order)*2 + 1
		next := make([]int, 0, len(order)*2)
		for _, seed := range order {
			next = append(next, seed, maximum-seed)
		}
		order = next
	}
	return order
}
func cloneTournamentMatches(in []tournamentMatch) []tournamentMatch {
	if in == nil {
		return nil
	}
	out := make([]tournamentMatch, len(in))
	for i, match := range in {
		out[i] = match
		if match.Reports != nil {
			out[i].Reports = make(map[string]string, len(match.Reports))
			for user, winner := range match.Reports {
				out[i].Reports[user] = winner
			}
		}
	}
	return out
}
func cloneTournament(in arenaTournament) arenaTournament {
	out := in
	out.Entrants = append([]tournamentEntrant(nil), in.Entrants...)
	for i := range out.Entrants {
		out.Entrants[i].Members = append([]tournamentMember(nil), in.Entrants[i].Members...)
	}
	out.Matches = cloneTournamentMatches(in.Matches)
	out.AdminAudit = append([]tournamentAdminAction(nil), in.AdminAudit...)
	return out
}
func resolveTournamentReports(t *arenaTournament, matchAt int) {
	m := &t.Matches[matchAt]
	teamA, teamB := tournamentEntrantByID(*t, m.Players[0]), tournamentEntrantByID(*t, m.Players[1])
	if teamA == nil || teamB == nil {
		m.Status = "disputed"
		return
	}
	first, hasFirst := m.Reports[teamA.UserID]
	second, hasSecond := m.Reports[teamB.UserID]
	if hasFirst && hasSecond {
		if first == second {
			advanceTournamentWinner(t, matchAt, first)
		} else {
			m.Status = "disputed"
		}
	} else {
		m.Status = "reported"
	}
}
func advanceTournamentWinner(t *arenaTournament, matchAt int, winner string) {
	m := &t.Matches[matchAt]
	m.Winner = winner
	m.Status = "completed"
	if t.Format == "round_robin" {
		for _, match := range t.Matches {
			if match.Status != "completed" {
				return
			}
		}
		t.Status = "completed"
		return
	}
	if matchAt == len(t.Matches)-1 {
		if m.Players[0] != "" && m.Players[1] != "" {
			t.Status = "completed"
		}
		return
	}
	for i := range t.Matches {
		next := &t.Matches[i]
		if next.Round != m.Round+1 || next.Slot != (m.Slot+1)/2 {
			continue
		}
		if m.Slot%2 == 1 {
			next.Players[0] = winner
		} else {
			next.Players[1] = winner
		}
		if next.Players[0] != "" && next.Players[1] != "" {
			next.Status = "awaiting_result"
		} else {
			next.Status = "waiting"
		}
		return
	}
}
func correctCompletedTournamentResult(t *arenaTournament, matchAt int, winner string) {
	m := &t.Matches[matchAt]
	oldWinner := m.Winner
	m.Winner = winner
	m.Status = "completed"
	if oldWinner == winner || t.Format == "round_robin" {
		return
	}
	maxRound := m.Round
	for _, match := range t.Matches {
		if match.Round > maxRound {
			maxRound = match.Round
		}
	}
	ancestorSlot := m.Slot
	for round := m.Round + 1; round <= maxRound; round++ {
		ancestorSlot = (ancestorSlot + 1) / 2
		parentAt := -1
		leftWinner, rightWinner := "", ""
		for i := range t.Matches {
			child := &t.Matches[i]
			if child.Round == round-1 && child.Status == "completed" {
				if child.Slot == ancestorSlot*2-1 {
					leftWinner = child.Winner
				}
				if child.Slot == ancestorSlot*2 {
					rightWinner = child.Winner
				}
			}
			if child.Round == round && child.Slot == ancestorSlot {
				parentAt = i
			}
		}
		if parentAt < 0 {
			continue
		}
		parent := &t.Matches[parentAt]
		parent.Players = [2]string{leftWinner, rightWinner}
		parent.Winner = ""
		parent.Reports = map[string]string{}
		parent.Moderated = false
		parent.ModeratedBy = ""
		parent.ModerationReason = ""
		if leftWinner != "" && rightWinner != "" {
			parent.Status = "awaiting_result"
		} else {
			parent.Status = "waiting"
		}
	}
	if m.Round < maxRound {
		t.Status = "in_progress"
	}
}
func (a *authService) tournamentRoutes(m *http.ServeMux) {
	m.HandleFunc("GET /v1/tournaments", a.tournamentList)
	m.HandleFunc("POST /v1/tournaments", a.tournamentList)
	m.HandleFunc("GET /v1/tournaments/{id}", a.tournamentRoute)
	m.HandleFunc("POST /v1/tournaments/{id}/{action}", a.tournamentRoute)
}
