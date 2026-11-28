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
	g.maps = info.Maps
	return nil
}

func (g *gameService) selectedMap(index uint32) *workerMap {
	if index < 26 {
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
	if m := g.selectedMap(s.Map); m != nil {
		return s.Resources == 0 && s.Army == 0 && m.Format == ".wcamap"
	}
	return s.Map >= 5 && s.Map < 26 && s.Resources <= 2 && s.Army <= 2
}
