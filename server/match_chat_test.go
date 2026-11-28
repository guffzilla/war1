package main

import (
	"testing"
	"time"
)

func TestMatchChatAudiencePrivacy(t *testing.T) {
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			g := recoveryGame(game)
			g.running = true
			for slot := 0; slot < 4; slot++ {
				g.players[slot] = player{Occupied: true, Name: "Test", Team: uint8(slot / 2)}
				g.members[slot] = member{Token: digest(string(rune('a' + slot))), LastSeen: time.Now()}
			}
			g.observers[0] = player{Occupied: true, Name: "Observer"}
			g.members[8] = member{Token: digest("observer"), LastSeen: time.Now()}
			w := ladderCall(t, g.sendChat, "POST", "/", "a", map[string]any{"text": "team secret", "allies": true}, false)
			if w.Code != 200 {
				t.Fatal(w.Body.String())
			}
			if w = ladderCall(t, g.sendChat, "POST", "/", "observer", map[string]any{"text": "not allowed", "allies": true}, false); w.Code != 403 {
				t.Fatal("observer allied send allowed", w.Code)
			}
			if w = ladderCall(t, g.sendChat, "POST", "/", "observer", map[string]any{"text": "observer only", "allies": false}, false); w.Code != 200 {
				t.Fatal(w.Body.String())
			}
			for slot := 0; slot < 4; slot++ {
				state := g.state(slot).(map[string]any)
				chat := state["chat"].([]chatLine)
				if len(chat) != (map[bool]int{true: 1, false: 0}[slot < 2]) {
					t.Fatalf("seat %d received wrong chat: %+v", slot, chat)
				}
			}
			chat := g.state(8).(map[string]any)["chat"].([]chatLine)
			if len(chat) != 1 || chat[0].Text != "observer only" {
				t.Fatal("observer received player allied chat", chat)
			}
		})
	}
}
