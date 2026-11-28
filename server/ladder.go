package main

// The Arena ladder is intentionally independent from Blizzard's unpublished
// rating implementation. Only service-assigned authoritative results change ratings.
import (
	"encoding/json"
	"errors"
	"math"
	"os"
	"path/filepath"
	"slices"
	"sort"
	"sync"
	"time"
)

const ladderInitialMMR = 1000
const ladderPlacements = 5

func ladderKFactor(games int) float64 {
	switch {
	case games < 10:
		return 40
	case games < 30:
		return 28
	default:
		return 20
	}
}

type ladderStanding struct {
	UserID    string    `json:"user_id"`
	GameID    string    `json:"game_id"`
	Mode      string    `json:"mode,omitempty"`
	MapID     string    `json:"map_id,omitempty"`
	MMR       int       `json:"mmr"`
	Wins      int       `json:"wins"`
	Losses    int       `json:"losses"`
	Draws     int       `json:"draws"`
	Games     int       `json:"games"`
	UpdatedAt time.Time `json:"updated_at"`
}
type ladderMatch struct {
	MapIndex       int             `json:"map_index,omitempty"`
	Army           uint8           `json:"army,omitempty"`
	Seats          [8]int          `json:"seats,omitempty"`
	ContentProfile string          `json:"content_profile,omitempty"`
	SimulationID   string          `json:"simulation_id,omitempty"`
	MapID          string          `json:"map_id,omitempty"`
	MapName        string          `json:"map_name,omitempty"`
	ID             string          `json:"id"`
	GameID         string          `json:"game_id"`
	Server         string          `json:"server"`
	URL            string          `json:"url"`
	Players        [2]string       `json:"players"`
	Races          [2]uint8        `json:"races"`
	CreatedAt      time.Time       `json:"created_at"`
	FinishedAt     time.Time       `json:"finished_at,omitempty"`
	Finished       bool            `json:"finished"`
	Winner         int             `json:"winner"` // 0/1 player, -1 draw, -2 void
	Before         [2]int          `json:"before"`
	After          [2]int          `json:"after"`
	Mode           string          `json:"mode,omitempty"`
	Entrants       []ladderEntrant `json:"entrants,omitempty"`
	Placements     [8]uint64       `json:"placements,omitempty"`
	Forfeits       []string        `json:"forfeits,omitempty"`
}

// Team is zero or one for team modes, and a unique index in free-for-all.
type ladderEntrant struct {
	MapBefore int    `json:"map_before,omitempty"`
	MapAfter  int    `json:"map_after,omitempty"`
	UserID    string `json:"user_id"`
	Race      uint8  `json:"race"`
	Team      int    `json:"team"`
	Before    int    `json:"before"`
	After     int    `json:"after"`
}

func ladderMode(mode string) (string, int, bool) {
	switch mode {
	case "", "1v1":
		return "1v1", 2, true
	case "2v2":
		return mode, 4, true
	case "3v3":
		return mode, 6, true
	case "4v4", "ffa":
		return mode, 8, true
	default:
		return "", 0, false
	}
}

func ladderModeKey(game, mode, user string) string {
	if mode == "" || mode == "1v1" {
		return ladderKey(game, user)
	}
	return game + ":" + mode + ":" + user
}

type ladderData struct {
	MapStandings map[string]ladderStanding  `json:"map_standings,omitempty"`
	Maps         map[string]rankedMapOption `json:"maps,omitempty"`
	Version      int                        `json:"version"`
	Standings    map[string]ladderStanding  `json:"standings"`
	Matches      map[string]ladderMatch     `json:"matches"`
}
type ladderStore struct {
	mu   sync.Mutex
	path string
	data ladderData
}

func ladderKey(game, user string) string { return game + ":" + user }
func ladderGame(game string) bool        { return game == gameWarcraft1 }
func newLadderStore(path string) (*ladderStore, error) {
	s := &ladderStore{path: path, data: ladderData{Version: 1, Standings: map[string]ladderStanding{}, Matches: map[string]ladderMatch{}}}
	b, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	if err = json.Unmarshal(b, &s.data); err != nil {
		return nil, err
	}
	if s.data.Version != 1 || s.data.Standings == nil || s.data.Matches == nil {
		return nil, errors.New("invalid ladder database")
	}
	for key, v := range s.data.Standings {
		mode, _, valid := ladderMode(v.Mode)
		if !valid || (!ladderGame(v.GameID) && v.GameID != gameWarcraft2) || v.UserID == "" || key != ladderModeKey(v.GameID, mode, v.UserID) || v.MMR < 0 || v.Games < 0 || v.Wins < 0 || v.Losses < 0 || v.Draws < 0 || v.Wins+v.Losses+v.Draws != v.Games {
			return nil, errors.New("invalid ladder standing")
		}
	}
	for key, v := range s.data.MapStandings {
		mode, _, ok := ladderMode(v.Mode)
		if !ok || !validMapID(v.MapID) || (!ladderGame(v.GameID) && v.GameID != gameWarcraft2) || v.UserID == "" || key != ladderMapKey(v.GameID, mode, v.MapID, v.UserID) || v.MMR < 0 || v.Games < 0 || v.Wins < 0 || v.Losses < 0 || v.Draws < 0 || v.Wins+v.Losses+v.Draws != v.Games {
			return nil, errors.New("invalid map ladder standing")
		}
	}
	return s, nil
}
func (s *ladderStore) persist(d ladderData) error {
	b, err := json.MarshalIndent(d, "", "  ")
	if err != nil {
		return err
	}
	dir := filepath.Dir(s.path)
	if err = os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	f, err := os.CreateTemp(dir, "ladder-*.tmp")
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
func (s *ladderStore) standingLocked(game, user string) ladderStanding {
	return s.standingModeLocked(game, "1v1", user)
}
func (s *ladderStore) standingModeLocked(game, mode, user string) ladderStanding {
	if v, ok := s.data.Standings[ladderModeKey(game, mode, user)]; ok {
		return v
	}
	return ladderStanding{UserID: user, GameID: game, Mode: mode, MMR: ladderInitialMMR}
}
func (s *ladderStore) standing(game, user string) ladderStanding {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.standingLocked(game, user)
}
func (s *ladderStore) standingMode(game, mode, user string) ladderStanding {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.standingModeLocked(game, mode, user)
}

func (s *ladderStore) history(user string, limit int) []ladderMatch {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make([]ladderMatch, 0)
	for _, match := range s.data.Matches {
		if !ladderGame(match.GameID) || !match.Finished || match.Winner == -2 {
			continue
		}
		participated := match.Players[0] == user || match.Players[1] == user
		for _, entrant := range match.Entrants {
			participated = participated || entrant.UserID == user
		}
		if participated {
			out = append(out, match)
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].FinishedAt.After(out[j].FinishedAt) })
	if limit > 0 && len(out) > limit {
		out = out[:limit]
	}
	return out
}
func (s *ladderStore) rankMode(game, mode, user string) int {
	s.mu.Lock()
	defer s.mu.Unlock()
	standing := s.standingModeLocked(game, mode, user)
	if standing.Games < ladderPlacements {
		return 0
	}
	rank := 1
	for _, other := range s.data.Standings {
		otherMode, _, _ := ladderMode(other.Mode)
		if other.GameID == game && otherMode == mode && other.Games >= ladderPlacements && (other.MMR > standing.MMR || other.MMR == standing.MMR && other.UserID < user) {
			rank++
		}
	}
	return rank
}
func ladderLeague(s ladderStanding) (string, int) {
	if s.Games < ladderPlacements {
		return "Placement", 0
	}
	type threshold struct {
		minimum int
		league  string
		tier    int
	}
	// Thresholds mirror the source project's ranked-name/MRR table.
	thresholds := [...]threshold{
		{2200, "Grandmaster", 0},
		{2100, "Master", 1}, {2000, "Master", 2}, {1900, "Master", 3},
		{1800, "Diamond", 1}, {1700, "Diamond", 2}, {1600, "Diamond", 3},
		{1500, "Platinum", 1}, {1450, "Platinum", 2}, {1400, "Platinum", 3},
		{1350, "Gold", 1}, {1300, "Gold", 2}, {1250, "Gold", 3},
		{1200, "Silver", 1}, {1150, "Silver", 2}, {1100, "Silver", 3},
		{1050, "Bronze", 1}, {1000, "Bronze", 2}, {0, "Bronze", 3},
	}
	for _, rank := range thresholds {
		if s.MMR >= rank.minimum && (rank.league != "Grandmaster" || s.Games >= 40) {
			return rank.league, rank.tier
		}
	}
	return "Master", 1
}
func (s *ladderStore) leaderboard(game string, limit int) []ladderStanding {
	return s.leaderboardMode(game, "1v1", limit)
}
func (s *ladderStore) leaderboardMode(game, mode string, limit int) []ladderStanding {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := []ladderStanding{}
	for _, v := range s.data.Standings {
		standingMode, _, _ := ladderMode(v.Mode)
		if v.GameID == game && standingMode == mode && v.Games >= ladderPlacements {
			out = append(out, v)
		}
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].MMR != out[j].MMR {
			return out[i].MMR > out[j].MMR
		}
		return out[i].UserID < out[j].UserID
	})
	if len(out) > limit {
		out = out[:limit]
	}
	return out
}
func (s *ladderStore) register(match ladderMatch) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	mode, size, valid := ladderMode(match.Mode)
	if len(match.Entrants) == 0 && mode == "1v1" {
		match.Entrants = []ladderEntrant{{UserID: match.Players[0], Team: 0, Race: match.Races[0]}, {UserID: match.Players[1], Team: 1, Race: match.Races[1]}}
	}
	if match.MapID != "" && !validMapID(match.MapID) || len(match.MapName) > 240 || match.ID == "" || match.Server == "" || !ladderGame(match.GameID) || !valid || len(match.Entrants) != size {
		return errors.New("invalid ranked match")
	}
	seen := map[string]bool{}
	var teams [8]int
	for _, entrant := range match.Entrants {
		if entrant.UserID == "" || seen[entrant.UserID] || entrant.Race > 1 || entrant.Team < 0 || entrant.Team >= 8 {
			return errors.New("invalid ranked participant")
		}
		seen[entrant.UserID] = true
		teams[entrant.Team]++
	}
	if mode == "ffa" {
		for _, count := range teams {
			if count != 1 {
				return errors.New("free-for-all requires distinct teams")
			}
		}
	} else {
		if teams[0] != size/2 || teams[1] != size/2 {
			return errors.New("ranked teams must be balanced")
		}
		for _, count := range teams[2:] {
			if count != 0 {
				return errors.New("invalid ranked team")
			}
		}
	}
	match.Mode = mode
	if _, exists := s.data.Matches[match.ID]; exists {
		return errors.New("ranked match already exists")
	}
	next := ladderData{Version: 1, MapStandings: s.data.MapStandings, Maps: s.data.Maps, Standings: s.data.Standings, Matches: make(map[string]ladderMatch, len(s.data.Matches)+1)}
	for k, v := range s.data.Matches {
		next.Matches[k] = v
	}
	match.CreatedAt = time.Now().UTC()
	match.Winner = -2
	next.Matches[match.ID] = match
	if err := s.persist(next); err != nil {
		return err
	}
	s.data = next
	return nil
}
func (s *ladderStore) finish(id, server string, winner int) (ladderMatch, error) {
	return s.finishResult(rankedResult{MatchID: id, Server: server, Winner: winner})
}
func (s *ladderStore) finishResult(result rankedResult) (ladderMatch, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	id, server, winner := result.MatchID, result.Server, result.Winner
	result.Forfeits = append([]string(nil), result.Forfeits...)
	slices.Sort(result.Forfeits)
	m, ok := s.data.Matches[id]
	if !ok || m.Server != server {
		return ladderMatch{}, errors.New("unknown ranked match")
	}
	mode, _, valid := ladderMode(m.Mode)
	if mode == "1v1" && len(m.Entrants) == 0 {
		m.Entrants = []ladderEntrant{{UserID: m.Players[0], Team: 0}, {UserID: m.Players[1], Team: 1}}
	}
	maxWinner := 1
	if mode == "ffa" {
		maxWinner = 7
	}
	if !valid || winner < -2 || winner > maxWinner {
		return ladderMatch{}, errors.New("invalid result")
	}
	if m.Finished {
		if m.Winner != winner || m.Placements != result.Placements || !slices.Equal(m.Forfeits, result.Forfeits) {
			return ladderMatch{}, errors.New("ranked result already recorded")
		}
		return m, nil
	}
	seen := map[string]bool{}
	for _, user := range result.Forfeits {
		if seen[user] {
			return ladderMatch{}, errors.New("duplicate forfeiting player")
		}
		seen[user] = true
		found := false
		for _, entrant := range m.Entrants {
			if entrant.UserID == user {
				found = true
				break
			}
		}
		if !found {
			return ladderMatch{}, errors.New("unknown forfeiting player")
		}
	}
	if winner == -2 && (len(result.Forfeits) > 0 || result.Placements != [8]uint64{}) {
		return ladderMatch{}, errors.New("void result includes standings")
	}
	if mode == "ffa" && result.Placements != [8]uint64{} {
		for _, entrant := range m.Entrants {
			if result.Placements[entrant.Team] == 0 {
				return ladderMatch{}, errors.New("incomplete free-for-all placements")
			}
		}
		if winner >= 0 {
			for _, entrant := range m.Entrants {
				if entrant.Team != winner && result.Placements[entrant.Team] >= result.Placements[winner] {
					return ladderMatch{}, errors.New("invalid winning placement")
				}
			}
		}
	}
	m.Entrants = append([]ladderEntrant(nil), m.Entrants...)
	m.Placements = result.Placements
	m.Forfeits = result.Forfeits
	if mode != "1v1" {
		return s.finishMultiplayerLocked(m, winner)
	}
	next := ladderData{Version: 1, MapStandings: s.data.MapStandings, Maps: s.data.Maps, Standings: make(map[string]ladderStanding, len(s.data.Standings)+2), Matches: make(map[string]ladderMatch, len(s.data.Matches))}
	for k, v := range s.data.Standings {
		next.Standings[k] = v
	}
	for k, v := range s.data.Matches {
		next.Matches[k] = v
	}
	a, b := s.standingLocked(m.GameID, m.Players[0]), s.standingLocked(m.GameID, m.Players[1])
	m.Before = [2]int{a.MMR, b.MMR}
	m.After = m.Before
	if winner != -2 {
		score := 0.5
		if winner == 0 {
			score = 1
		} else if winner == 1 {
			score = 0
		}
		expected := 1 / (1 + math.Pow(10, float64(b.MMR-a.MMR)/400))
		ka, kb := ladderKFactor(a.Games), ladderKFactor(b.Games)
		scoreA, scoreB := score, 1-score
		forfeitA, forfeitB := slices.Contains(m.Forfeits, a.UserID), slices.Contains(m.Forfeits, b.UserID)
		if forfeitA {
			scoreA = 0
			if winner == -1 && !forfeitB {
				scoreB = 1
			}
		}
		if forfeitB {
			scoreB = 0
			if winner == -1 && !forfeitA {
				scoreA = 1
			}
		}
		deltaA, deltaB := int(math.Round(ka*(scoreA-expected))), int(math.Round(kb*(scoreB-(1-expected))))
		if deltaA == 0 && scoreA != expected {
			if scoreA > expected {
				deltaA = 1
			} else {
				deltaA = -1
			}
		}
		if deltaB == 0 && scoreB != 1-expected {
			if scoreB > 1-expected {
				deltaB = 1
			} else {
				deltaB = -1
			}
		}
		a.MMR = max(0, a.MMR+deltaA)
		b.MMR = max(0, b.MMR+deltaB)
		a.Games++
		b.Games++
		if scoreA == 1 {
			a.Wins++
		} else if scoreA == 0 {
			a.Losses++
		} else {
			a.Draws++
		}
		if scoreB == 1 {
			b.Wins++
		} else if scoreB == 0 {
			b.Losses++
		} else {
			b.Draws++
		}
		now := time.Now().UTC()
		a.UpdatedAt = now
		b.UpdatedAt = now
		next.Standings[ladderKey(m.GameID, a.UserID)] = a
		next.Standings[ladderKey(m.GameID, b.UserID)] = b
		m.After = [2]int{a.MMR, b.MMR}
		for i := range m.Entrants {
			if m.Entrants[i].UserID == a.UserID {
				m.Entrants[i].Before, m.Entrants[i].After = m.Before[0], m.After[0]
			}
			if m.Entrants[i].UserID == b.UserID {
				m.Entrants[i].Before, m.Entrants[i].After = m.Before[1], m.After[1]
			}
		}
	}
	m.Finished = true
	m.FinishedAt = time.Now().UTC()
	m.Winner = winner
	s.applyMapRatings(&next, &m, winner)
	next.Matches[id] = m
	if err := s.persist(next); err != nil {
		return ladderMatch{}, err
	}
	s.data = next
	return m, nil
}

// Team ratings compare average team strength. Free-for-all uses pairwise Elo:
// the winner beats each opponent and all non-winners tie one another.
func (s *ladderStore) finishMultiplayerLocked(m ladderMatch, winner int) (ladderMatch, error) {
	mode, size, valid := ladderMode(m.Mode)
	if !valid || len(m.Entrants) != size {
		return ladderMatch{}, errors.New("invalid stored match")
	}
	next := ladderData{Version: 1, MapStandings: s.data.MapStandings, Maps: s.data.Maps, Standings: make(map[string]ladderStanding, len(s.data.Standings)+size), Matches: make(map[string]ladderMatch, len(s.data.Matches))}
	for k, v := range s.data.Standings {
		next.Standings[k] = v
	}
	for k, v := range s.data.Matches {
		next.Matches[k] = v
	}
	// Copy the slice before changing it so a failed disk write does not alter
	// the in-memory committed match through the shared backing array.
	m.Entrants = append([]ladderEntrant(nil), m.Entrants...)
	standings := make([]ladderStanding, size)
	for i, e := range m.Entrants {
		standings[i] = s.standingModeLocked(m.GameID, mode, e.UserID)
		m.Entrants[i].Before = standings[i].MMR
		m.Entrants[i].After = standings[i].MMR
	}
	if winner != -2 {
		now := time.Now().UTC()
		for i, e := range m.Entrants {
			expected, actual, opponents := 0.0, 0.0, 0
			for j, other := range m.Entrants {
				if i == j || e.Team == other.Team {
					continue
				}
				opponents++
				expected += 1 / (1 + math.Pow(10, float64(standings[j].MMR-standings[i].MMR)/400))
				if mode == "ffa" && m.Placements != [8]uint64{} {
					if m.Placements[e.Team] > m.Placements[other.Team] {
						actual++
					} else if m.Placements[e.Team] == m.Placements[other.Team] {
						actual += 0.5
					}
				} else if winner == -1 || (mode == "ffa" && e.Team != winner && other.Team != winner) {
					actual += 0.5
				} else if e.Team == winner {
					actual++
				}
			}
			if mode != "ffa" && slices.Contains(m.Forfeits, e.UserID) {
				actual = 0
			}
			if opponents == 0 {
				return ladderMatch{}, errors.New("ranked match has no opponents")
			}
			k := ladderKFactor(standings[i].Games)
			v := standings[i]
			score, expectation := actual/float64(opponents), expected/float64(opponents)
			delta := int(math.Round(k * (score - expectation)))
			if delta == 0 && score != expectation {
				if score > expectation {
					delta = 1
				} else {
					delta = -1
				}
			}
			v.MMR = max(0, v.MMR+delta)
			v.Games++
			v.UpdatedAt = now
			if slices.Contains(m.Forfeits, e.UserID) {
				v.Losses++
			} else if winner == -1 {
				v.Draws++
			} else if e.Team == winner {
				v.Wins++
			} else {
				v.Losses++
			}
			m.Entrants[i].After = v.MMR
			next.Standings[ladderModeKey(m.GameID, mode, e.UserID)] = v
		}
	}
	m.Finished = true
	m.FinishedAt = time.Now().UTC()
	m.Winner = winner
	s.applyMapRatings(&next, &m, winner)
	next.Matches[m.ID] = m
	if err := s.persist(next); err != nil {
		return ladderMatch{}, err
	}
	s.data = next
	return m, nil
}
