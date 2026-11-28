package main

import "errors"

const (
	gameWarcraft1  = "warcraft1"
	gameWarcraft2  = "warcraft2"
	arenaDiscovery = "WARCRAFT_ARENA_DISCOVER_1"
)

// Protocol-2 clients predating Arena have no game field and are W1-only.
// Never infer W2 from its map, content fingerprint or executable filename.
func canonicalGame(raw string) (string, error) {
	switch raw {
	case "", gameWarcraft1:
		return gameWarcraft1, nil
	case gameWarcraft2:
		return gameWarcraft2, nil
	default:
		return "", errors.New("unknown Arena game")
	}
}
