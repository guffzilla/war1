package main

import (
	"encoding/hex"
	"errors"
	"math"
	"slices"
	"sort"
	"time"
)

type mapMarker struct {
	Kind   string `json:"kind"`
	X      int    `json:"x"`
	Y      int    `json:"y"`
	Owner  int    `json:"owner"`
	Amount int    `json:"amount"`
}
type mapPreview struct {
	Width   int         `json:"width"`
	Height  int         `json:"height"`
	Era     int         `json:"era"`
	Terrain string      `json:"terrain"`
	Markers []mapMarker `json:"markers"`
}
type rankedMapOption struct {
	ID         string     `json:"id"`
	GameID     string     `json:"game_id"`
	Name       string     `json:"name"`
	Index      int        `json:"index"`
	Army       uint8      `json:"army"`
	Seats      [8]int     `json:"seats"`
	MaxPlayers int        `json:"max_players"`
	Preview    mapPreview `json:"preview"`
}

func validMapID(id string) bool {
	if len(id) != 64 {
		return false
	}
	_, e := hex.DecodeString(id)
	return e == nil
}
func ladderMapKey(game, mode, id, user string) string {
	return game + ":" + mode + ":" + id + ":" + user
}
func (s *ladderStore) mapStandingLocked(game, mode, id, user string) ladderStanding {
	if v, ok := s.data.MapStandings[ladderMapKey(game, mode, id, user)]; ok {
		return v
	}
	return ladderStanding{UserID: user, GameID: game, Mode: mode, MapID: id, MMR: ladderInitialMMR}
}
func (s *ladderStore) mapStanding(game, mode, id, user string) ladderStanding {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.mapStandingLocked(game, mode, id, user)
}
func (s *ladderStore) mapLeaderboard(game, mode, id string, limit int) []ladderStanding {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := []ladderStanding{}
	for _, v := range s.data.MapStandings {
		if v.GameID == game && v.Mode == mode && v.MapID == id && v.Games >= ladderPlacements {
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
func (s *ladderStore) mapCatalog(game string) []rankedMapOption {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := []rankedMapOption{}
	for _, m := range s.data.Maps {
		if m.GameID == game {
			out = append(out, m)
		}
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Name != out[j].Name {
			return out[i].Name < out[j].Name
		}
		return out[i].ID < out[j].ID
	})
	return out
}
func validateRankedMaps(game string, pool []rankedMapOption) error {
	if len(pool) > 8192 {
		return errors.New("excessive map pool")
	}
	for _, m := range pool {
		p := m.Preview
		if !validMapID(m.ID) || m.GameID != game || len(m.Name) < 1 || len(m.Name) > 240 || m.Index < 0 || m.Index > 4095 || m.Army > 2 || m.MaxPlayers < 2 || m.MaxPlayers > 8 || p.Width < 16 || p.Width > 256 || p.Height < 16 || p.Height > 256 || p.Era < 0 || p.Era > 3 || len(p.Terrain) != 64*64 || len(p.Markers) > 10000 {
			return errors.New("invalid ranked map")
		}
		for _, point := range p.Markers {
			if point.X < 0 || point.Y < 0 || point.X >= p.Width || point.Y >= p.Height || point.Owner < 0 || point.Owner > 15 || point.Amount < 0 || point.Amount > 100000000 || point.Kind != "gold" && point.Kind != "oil" && point.Kind != "start" {
				return errors.New("invalid map marker")
			}
		}
		seen := map[int]bool{}
		for _, seat := range m.Seats[:m.MaxPlayers] {
			if seat < 0 || seat > 7 || seen[seat] {
				return errors.New("invalid map seats")
			}
			seen[seat] = true
		}
	}
	return nil
}
func (s *ladderStore) recordMaps(game string, pool []rankedMapOption) error {
	if err := validateRankedMaps(game, pool); err != nil {
		return err
	}
	if len(pool) == 0 {
		return nil
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	next := s.data
	next.Maps = make(map[string]rankedMapOption, len(s.data.Maps)+len(pool))
	changed := false
	for k, v := range s.data.Maps {
		next.Maps[k] = v
	}
	incoming := map[string]rankedMapOption{}
	for _, m := range pool {
		key := game + ":" + m.ID
		old, ok := incoming[key]
		if !ok || m.MaxPlayers > old.MaxPlayers || m.MaxPlayers == old.MaxPlayers && m.Army < old.Army {
			incoming[key] = m
		}
	}
	for key, m := range incoming {
		if old, ok := next.Maps[key]; !ok || old.Name != m.Name || old.Preview.Terrain != m.Preview.Terrain || old.MaxPlayers != m.MaxPlayers {
			next.Maps[key] = m
			changed = true
		}
	}
	if !changed {
		return nil
	}
	if err := s.persist(next); err != nil {
		return err
	}
	s.data = next
	return nil
}

// Both overall and per-map standings commit together. Repeated result delivery
// returns the already committed match before entering this function.
func (s *ladderStore) applyMapRatings(next *ladderData, m *ladderMatch, winner int) {
	if m.MapID == "" || winner == -2 {
		return
	}
	next.MapStandings = make(map[string]ladderStanding, len(s.data.MapStandings)+len(m.Entrants))
	for k, v := range s.data.MapStandings {
		next.MapStandings[k] = v
	}
	values := make([]ladderStanding, len(m.Entrants))
	for i, e := range m.Entrants {
		values[i] = s.mapStandingLocked(m.GameID, m.Mode, m.MapID, e.UserID)
	}
	for i, e := range m.Entrants {
		expected, actual, count := 0.0, 0.0, 0
		forfeited := slices.Contains(m.Forfeits, e.UserID)
		for j, o := range m.Entrants {
			if i == j || e.Team == o.Team {
				continue
			}
			count++
			expected += 1 / (1 + math.Pow(10, float64(values[j].MMR-values[i].MMR)/400))
			score := 0.0
			if m.Mode == "ffa" && m.Placements != [8]uint64{} {
				if m.Placements[e.Team] > m.Placements[o.Team] {
					score = 1
				} else if m.Placements[e.Team] == m.Placements[o.Team] {
					score = 0.5
				}
			} else if winner == -1 || m.Mode == "ffa" && e.Team != winner && o.Team != winner {
				score = 0.5
			} else if e.Team == winner {
				score = 1
			}
			if m.Mode != "ffa" && forfeited {
				score = 0
			}
			if m.Mode == "1v1" && winner == -1 && !forfeited && slices.Contains(m.Forfeits, o.UserID) {
				score = 1
			}
			actual += score
		}
		if count == 0 {
			continue
		}
		v := values[i]
		score, expectation := actual/float64(count), expected/float64(count)
		delta := int(math.Round(ladderKFactor(v.Games) * (score - expectation)))
		if delta == 0 && score != expectation {
			if score > expectation {
				delta = 1
			} else {
				delta = -1
			}
		}
		v.MMR = max(0, v.MMR+delta)
		v.Games++
		v.UpdatedAt = time.Now().UTC()
		if forfeited {
			v.Losses++
		} else if winner == -1 {
			if m.Mode == "1v1" && score == 1 {
				v.Wins++
			} else {
				v.Draws++
			}
		} else if e.Team == winner {
			v.Wins++
		} else {
			v.Losses++
		}
		m.Entrants[i].MapBefore, m.Entrants[i].MapAfter = values[i].MMR, v.MMR
		next.MapStandings[ladderMapKey(m.GameID, m.Mode, m.MapID, e.UserID)] = v
	}
}

// Return only maps actually played by this user; unplayed maps retain placement
// defaults without creating thousands of empty profile rows.
type socialMapRecord struct {
	socialRecord
	MapID   string `json:"map_id"`
	MapName string `json:"map_name"`
}

func (s *ladderStore) mapProfile(user string) []socialMapRecord {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := []socialMapRecord{}
	scopes := map[string]int{}
	for _, v := range s.data.MapStandings {
		if !ladderGame(v.GameID) || v.UserID != user || v.Games == 0 {
			continue
		}
		league, tier := ladderLeague(v)
		rank := 0
		if v.Games >= ladderPlacements {
			rank = 1
		}
		name := s.data.Maps[v.GameID+":"+v.MapID].Name
		if name == "" {
			name = "Unknown map"
		}
		scopes[v.GameID+":"+v.Mode+":"+v.MapID] = len(out)
		out = append(out, socialMapRecord{socialRecord: socialRecord{v.GameID, v.Mode, v.MMR, league, tier, v.Wins, v.Losses, v.Draws, v.Games, rank}, MapID: v.MapID, MapName: name})
	}
	// A single pass computes ranks for every map on the profile.
	for _, other := range s.data.MapStandings {
		index, ok := scopes[other.GameID+":"+other.Mode+":"+other.MapID]
		if !ok || other.Games < ladderPlacements || out[index].Rank == 0 {
			continue
		}
		if other.MMR > out[index].MMR || other.MMR == out[index].MMR && other.UserID < user {
			out[index].Rank++
		}
	}
	sort.Slice(out, func(i, j int) bool {
		a, b := out[i], out[j]
		if a.Game != b.Game {
			return a.Game < b.Game
		}
		if a.MapName != b.MapName {
			return a.MapName < b.MapName
		}
		return a.Mode < b.Mode
	})
	return out
}
