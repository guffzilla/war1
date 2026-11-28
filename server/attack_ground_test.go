package main

import "testing"

func TestWar2AttackGroundCommandAdmission(t *testing.T) {
	g := deliveryGame()
	g.gameID = gameWarcraft2
	for _, flags := range []int{0, 1} {
		w := ladderCall(t, g.command, "POST", "/", "session", map[string]any{"orders": []map[string]any{{"command": 14, "flags": flags, "entity": 1, "x": 8, "y": 8}}}, false)
		want := 202
		if flags != 0 {
			want = 400
		}
		if w.Code != want {
			t.Fatal(flags, w.Code, w.Body.String())
		}
	}
	if len(g.pending) != 1 || g.pending[0].Order.Command != 14 || g.pending[0].Order.Slot != 0 {
		t.Fatal("ground attack did not preserve server issuer", g.pending)
	}
}
