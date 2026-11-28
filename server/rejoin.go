package main

import (
	"encoding/json"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"time"
)

type savedMatchResume struct {
	Endpoint   string `json:"endpoint"`
	Server     string `json:"server"`
	GameID     string `json:"game_id"`
	Credential string `json:"resume_token"`
}

// Hosting joins loopback, while LAN discovery may report this computer's
// private interface. Only local aliases of the same listener may share a secret.
func resumeEndpointsMatch(first, second string) bool {
	if first == second {
		return true
	}
	a, err := url.Parse(first)
	if err != nil {
		return false
	}
	b, err := url.Parse(second)
	if err != nil || a.Scheme != b.Scheme || a.Port() != b.Port() {
		return false
	}
	local := func(host string) bool {
		if loopbackHost(host) {
			return true
		}
		ip := net.ParseIP(host)
		if ip == nil {
			return false
		}
		addresses, _ := net.InterfaceAddrs()
		for _, address := range addresses {
			other, _, err := net.ParseCIDR(address.String())
			if err == nil && ip.Equal(other) {
				return true
			}
		}
		return false
	}
	return local(a.Hostname()) && local(b.Hostname())
}

func (b *desktopBridge) resumePath(game string) string {
	root := b.resumeDir
	if root == "" {
		root = os.Getenv("WCA_REJOIN_DIR")
	}
	if root == "" {
		if dir, err := os.UserConfigDir(); err == nil {
			root = filepath.Join(dir, "Warcraft Arena", "Rejoin")
		}
	}
	if root == "" || !ladderGame(game) {
		return ""
	}
	return filepath.Join(root, game+".json")
}
func (b *desktopBridge) savedResume(endpoint, server, game string) savedMatchResume {
	var saved savedMatchResume
	raw, err := os.ReadFile(b.resumePath(game))
	if err == nil && len(raw) < 4096 && json.Unmarshal(raw, &saved) == nil && resumeEndpointsMatch(saved.Endpoint, endpoint) && saved.Server == server && saved.GameID == game {
		return saved
	}
	return savedMatchResume{}
}
func (b *desktopBridge) saveResume(saved savedMatchResume) {
	path := b.resumePath(saved.GameID)
	if path == "" || os.MkdirAll(filepath.Dir(path), 0700) != nil {
		return
	}
	raw, _ := json.Marshal(saved)
	f, err := os.CreateTemp(filepath.Dir(path), "resume-*.tmp")
	if err != nil {
		return
	}
	defer os.Remove(f.Name())
	if f.Chmod(0600) != nil {
		f.Close()
		return
	}
	if _, err = f.Write(raw); err != nil {
		f.Close()
		return
	}
	if f.Close() != nil {
		return
	}
	if os.Rename(f.Name(), path) == nil {
		b.resumeKey = path
	}
}
func (b *desktopBridge) markRejoinable(entries []discoveredServer, game string) {
	for i := range entries {
		saved := b.savedResume(entries[i].URL, entries[i].Server, game)
		entries[i].CanRejoin = entries[i].Status == "in_progress" && saved.Server != ""
	}
}

// Called under the match lock, after account redemption/content validation.
// Names are never credentials. LAN reconnect uses a separately stored secret;
// hosted reconnect requires a fresh ticket for the original account.
func (g *gameService) rejoin(w http.ResponseWriter, id, credential string) bool {
	for seat := 0; seat < 8; seat++ {
		m := &g.members[seat]
		matches := g.online && id != "" && m.UserID == id
		if !g.online {
			matches = credential != "" && m.ResumeToken == digest(credential)
		}
		if !g.players[seat].Occupied || !matches {
			continue
		}
		if m.Forfeited || g.finished || g.failure != "" || g.running && time.Since(m.LastSeen) > 45*time.Second {
			problem(w, 409, "reconnect window expired")
			return true
		}
		raw := token()
		m.Token = digest(raw)
		m.LastCommandID = 0
		m.CommandReceipts = nil
		m.LastSeen = time.Now()
		reply(w, 200, map[string]any{"token": raw, "resume_token": credential, "slot": seat, "lobby": g.publicLobby(), "reconnected": true})
		return true
	}
	if credential != "" && !g.online {
		problem(w, 401, "resume session expired")
		return true
	}
	return false
}
