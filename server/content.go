package main

import (
	"encoding/hex"
	"errors"
	"fmt"
	"log"
)

func validContent(profile, simulation string) bool {
	if len(profile) < 1 || len(profile) > 96 || len(simulation) != 64 {
		return false
	}
	for _, c := range profile {
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-' || c == '_') {
			return false
		}
	}
	_, err := hex.DecodeString(simulation)
	return err == nil
}

// Obtain identity from the same worker executable and operator-owned data that
// will run matches. The gateway does not ship or download original data.
func (g *gameService) prepareContent() error {
	worker, err := startWorker(g.ctx, g.workerPath, g.dataDir, g.gameID)
	if err != nil {
		return fmt.Errorf("could not start installation check: %w", err)
	}
	defer worker.close()
	info, err := worker.call(g.ctx, struct {
		Op string `json:"op"`
	}{"info"})
	if err != nil {
		return fmt.Errorf("server installation is unavailable or incompatible: %w", err)
	}
	if !validContent(info.ContentProfile, info.SimulationID) {
		return errors.New("worker returned an invalid content identity")
	}
	for _, warning := range info.Warnings {
		log.Printf("map catalog: %s", warning)
	}
	g.contentProfile, g.simulationID = info.ContentProfile, info.SimulationID
	if g.gameID == gameWarcraft1 {
		g.maps = info.Maps
	}
	if g.gameID == gameWarcraft2 {
		if len(info.Maps) == 0 || len(info.Maps) > 4096 {
			return errors.New("Warcraft II worker has no supported map catalog")
		}
		g.maps = info.Maps
		found := false
		for index, m := range g.maps {
			if m.Index != index {
				return errors.New("invalid Warcraft II map catalog")
			}
			for army := uint8(0); army <= 1; army++ {
				count := 0
				for slot, enabled := range m.slotsForArmy(army) {
					if enabled {
						count++
						if m.Races[slot] > 1 {
							return errors.New("invalid map race")
						}
					}
				}
				if !found && count >= 2 {
					g.settings.Map, g.settings.Army = uint32(index), army
					found = true
				}
			}
		}
		if !found {
			return errors.New("Warcraft II requires a map with at least two player slots")
		}
		g.settings.Resources = 0
	}
	return nil
}

func (g *gameService) selectedMap(index uint32) *workerMap {
	if g.gameID == gameWarcraft1 && index < 26 {
		return nil
	}
	for i := range g.maps {
		if uint32(g.maps[i].Index) == index {
			return &g.maps[i]
		}
	}
	return nil
}

func (g *gameService) validSettings(s settings) bool {
	if s.Speed > 6 {
		return false
	}
	if g.gameID == gameWarcraft2 {
		m := g.selectedMap(s.Map)
		if m == nil || s.Resources > 4 || s.Army > 1 {
			return false
		}
		count := 0
		for _, enabled := range m.slotsForArmy(s.Army) {
			if enabled {
				count++
			}
		}
		return count >= 2
	}
	if m := g.selectedMap(s.Map); m != nil {
		return s.Resources == 0 && s.Army == 0 && m.Format == ".wcamap"
	}
	return s.Map >= 5 && s.Map < 26 && s.Resources <= 2 && s.Army <= 2
}
