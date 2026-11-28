package main

import "testing"

func TestWar2ConstructionCancelCommandAdmission(t *testing.T) {
	g := deliveryGame()
	g.gameID = gameWarcraft2
	send := func(command, flags int) int {
		return ladderCall(t, g.command, "POST", "/", "session", map[string]any{"orders": []map[string]any{{"command": command, "flags": flags, "entity": 1}}}, false).Code
	}
	if got := send(11, 0); got != 202 {
		t.Fatal("construction cancel rejected", got)
	}
	if len(g.pending) != 1 || g.pending[0].Order.Slot != 0 || g.pending[0].Order.Command != 11 {
		t.Fatal("client supplied an issuer or cancel was not queued", g.pending)
	}
	for _, bad := range [][2]int{{11, 1}, {14, 1}, {20, 0}, {9, 18}} {
		if got := send(bad[0], bad[1]); got != 400 {
			t.Fatal("unsupported intention accepted", bad, got)
		}
	}
	if len(g.pending) != 1 {
		t.Fatal("invalid cancellation changed pending queue")
	}
}
