package main

import "net/http"

const maxSeats = 24 // Eight players and sixteen observers; observers own no army.

func roleForSeat(seat int) string {
	if seat >= 8 {
		return "observer"
	}
	return "player"
}
func (g *gameService) participant(seat int) *player {
	if seat >= 8 {
		return &g.observers[seat-8]
	}
	return &g.players[seat]
}
func (g *gameService) chooseHost() {
	for seat := 0; seat < maxSeats; seat++ {
		if g.participant(seat).Occupied && !g.members[seat].Forfeited {
			g.host = seat
			return
		}
	}
	g.host = 0
}

type observerEntry struct {
	Seat int    `json:"seat"`
	Name string `json:"name"`
}

func (g *gameService) publicObservers() []observerEntry {
	result := make([]observerEntry, 0, 16)
	for index, p := range g.observers {
		if p.Occupied {
			result = append(result, observerEntry{index + 8, p.Name})
		}
	}
	return result
}
func (g *gameService) changeRole(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Seat int    `json:"seat"`
		Role string `json:"role"`
	}
	if !body(w, r, &in) {
		return
	}
	g.authorized(w, r, func(actor int) {
		if g.ranked {
			problem(w, 403, "ranked roles are fixed")
			return
		}
		if g.running || g.starting || g.finished {
			problem(w, 409, "roles are locked after match startup")
			return
		}
		if in.Seat < 0 || in.Seat >= maxSeats || !g.participant(in.Seat).Occupied {
			problem(w, 400, "invalid participant")
			return
		}
		if actor != in.Seat && actor != g.host {
			problem(w, 403, "only the host can change another participant's role")
			return
		}
		if in.Role != "player" && in.Role != "observer" {
			problem(w, 400, "invalid role")
			return
		}
		if roleForSeat(in.Seat) == in.Role {
			reply(w, 200, g.state(actor))
			return
		}
		destination := -1
		for seat := 0; seat < maxSeats; seat++ {
			if (seat >= 8) != (in.Role == "observer") || g.participant(seat).Occupied {
				continue
			}
			if m := g.selectedMap(g.settings.Map); m != nil && seat < 8 && !m.slotsForArmy(g.settings.Army)[seat] {
				continue
			}
			destination = seat
			break
		}
		if destination < 0 {
			problem(w, 409, "no free seat for this role")
			return
		}
		p := *g.participant(in.Seat)
		p.Ready = false
		if destination < 8 {
			p.Team = uint8(destination)
			if m := g.selectedMap(g.settings.Map); m != nil {
				p.Race = m.Races[destination]
			}
		}
		*g.participant(destination) = p
		g.members[destination] = g.members[in.Seat]
		*g.participant(in.Seat) = player{}
		g.members[in.Seat] = member{}
		if g.host == in.Seat {
			g.host = destination
		}
		g.invalidate()
		if actor == in.Seat {
			actor = destination
		}
		reply(w, 200, g.state(actor))
	})
}
