package main

import (
	"encoding/json"
	"testing"
)

func FuzzArenaMapAudit(f *testing.F) {
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		doc := map[string]any{"version": 1, "game_id": game, "name": "Fuzz seed", "width": 32, "height": 32, "tiles": make([]uint16, 1024), "flags": make([]uint16, 1024)}
		raw, err := json.Marshal(doc)
		if err != nil {
			f.Fatal(err)
		}
		if err = auditMap(raw, game, ".wcamap"); err != nil {
			f.Fatal("invalid valid-map seed", err)
		}
		f.Add(raw, game == gameWarcraft2)
	}
	f.Add([]byte(`{"version":1,"version":2}`), true)
	f.Add([]byte(`{"native_chunks":[{"tag":"EXEC","data":[1]}]}`), true)
	f.Add([]byte(`{"tiles":[[[[[[[[[[[[[[0]]]]]]]]]]]]]]}`), false)
	f.Fuzz(func(t *testing.T, raw []byte, war2 bool) {
		// Inputs are opaque map data. This target never executes a native worker,
		// opens a supplied path, or uploads a corpus to an external service.
		if len(raw) > maxTransferredMap {
			return
		}
		game := gameWarcraft1
		if war2 {
			game = gameWarcraft2
		}
		_ = auditMap(raw, game, ".wcamap")
	})
}

func FuzzPUDMapAudit(f *testing.F) {
	f.Add(smallAuditPUD())
	f.Add([]byte("TYPE\x10\x00\x00\x00WAR2 MAP\x00\x00\x00\x00\x00\x00\x00\x00"))
	f.Add([]byte("DIM \xff\xff\xff\xff"))
	f.Add([]byte("EXEC\x01\x00\x00\x00\x00"))
	f.Fuzz(func(t *testing.T, raw []byte) {
		if len(raw) <= maxTransferredMap {
			_ = auditMap(raw, gameWarcraft2, ".pud")
		}
	})
}
