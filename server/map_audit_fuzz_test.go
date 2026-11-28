package main

import (
	"encoding/json"
	"testing"
)

func FuzzArenaMapAudit(f *testing.F) {
	for _, game := range []string{gameWarcraft1} {
		doc := map[string]any{"version": 1, "game_id": game, "name": "Fuzz seed", "width": 32, "height": 32, "tiles": make([]uint16, 1024), "flags": make([]uint16, 1024)}
		raw, err := json.Marshal(doc)
		if err != nil {
			f.Fatal(err)
		}
		if err = auditMap(raw, game, ".wcamap"); err != nil {
			f.Fatal("invalid valid-map seed", err)
		}
		f.Add(raw)
	}
	f.Add([]byte(`{"version":1,"version":2}`))
	f.Add([]byte(`{"native_chunks":[{"tag":"EXEC","data":[1]}]}`))
	f.Add([]byte(`{"tiles":[[[[[[[[[[[[[[0]]]]]]]]]]]]]]}`))
	f.Fuzz(func(t *testing.T, raw []byte) {
		// Inputs are opaque map data. This target never executes a native worker,
		// opens a supplied path, or uploads a corpus to an external service.
		if len(raw) > maxTransferredMap {
			return
		}
		_ = auditMap(raw, gameWarcraft1, ".wcamap")
	})
}
