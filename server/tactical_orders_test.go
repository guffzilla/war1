package main

import "testing"

func TestWar2TacticalCommandAdmission(t *testing.T) {
	g := deliveryGame()
	g.gameID = gameWarcraft2
	for _, command := range []int{15, 16} {
		w := ladderCall(t, g.command, "POST", "/", "session", map[string]any{"orders": []map[string]any{{"command": command, "entity": 1, "x": 8, "y": 8}}}, false)
		if w.Code != 202 || len(g.pending) == 0 || g.pending[len(g.pending)-1].Order.Command != uint8(command) || g.pending[len(g.pending)-1].Order.Slot != 0 {
			t.Fatal(command, w.Code, w.Body.String(), g.pending)
		}
	}
	for _, bad := range [][2]int{{15, 1}, {16, 1}, {20, 0}} {
		w := ladderCall(t, g.command, "POST", "/", "session", map[string]any{"orders": []map[string]any{{"command": bad[0], "flags": bad[1], "entity": 1}}}, false)
		if w.Code != 400 {
			t.Fatal(bad, w.Code, w.Body.String())
		}
	}
	g.gameID = gameWarcraft1
	w := ladderCall(t, g.command, "POST", "/", "session", map[string]any{"orders": []map[string]any{{"command": 16, "entity": 1}}}, false)
	if w.Code != 400 || len(g.pending) != 2 {
		t.Fatal("W2-only command or invalid flags admitted", w.Code, g.pending)
	}
}
