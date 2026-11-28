package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

func validReplayMatchID(id string) bool {
	if len(id) == 0 || len(id) > 128 {
		return false
	}
	for _, c := range id {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-' || c == '_') {
			return false
		}
	}
	return true
}
func replayAudience(server, id string) string { return "replay:" + server + ":" + id }

// The account service supplies the recorded gateway address and a one-use,
// match-scoped credential. Live and void matches never issue replay links.
func (a *authService) replayLink(w http.ResponseWriter, r *http.Request) {
	buffer := &responseBuffer{header: make(http.Header)}
	a.mu.Lock()
	a.replayLinkLocked(buffer, r)
	a.mu.Unlock()
	for key, value := range buffer.header {
		w.Header()[key] = value
	}
	w.WriteHeader(buffer.status)
	_, _ = w.Write(buffer.Bytes())
}
func (a *authService) replayLinkLocked(w http.ResponseWriter, r *http.Request) {
	u, ok := a.ladderSession(r)
	if !ok {
		problem(w, 401, "sign in required")
		return
	}
	if !a.limit.allow("replay-link:"+u.ID, 30, time.Minute) {
		problem(w, 429, "too many replay requests")
		return
	}
	id := r.PathValue("match")
	if !validReplayMatchID(id) {
		problem(w, 400, "invalid match ID")
		return
	}
	a.ladder.mu.Lock()
	m, found := a.ladder.data.Matches[id]
	a.ladder.mu.Unlock()
	if !found || !m.Finished || m.Winner == -2 || !trustedURL(m.URL) {
		problem(w, 404, "completed hosted replay unavailable")
		return
	}
	raw := token()
	a.tickets[digest(raw)] = joinTicket{Session: digest(bearer(r)), Audience: replayAudience(m.Server, id), Expires: time.Now().Add(time.Minute)}
	reply(w, 200, map[string]string{"game_id": m.GameID, "match_id": id, "url": strings.TrimRight(m.URL, "/") + "/v1/replays/" + id, "ticket": raw})
}

type replayStreamWriter struct{ http.ResponseWriter }

func (w replayStreamWriter) Write(p []byte) (int, error) {
	_ = http.NewResponseController(w.ResponseWriter).SetWriteDeadline(time.Now().Add(15 * time.Second))
	return w.ResponseWriter.Write(p)
}

func (g *gameService) downloadReplay(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("match")
	if !validReplayMatchID(id) {
		problem(w, 400, "invalid match ID")
		return
	}
	if !g.online {
		problem(w, 403, "hosted replay downloads require an account gateway")
		return
	}
	if _, _, err := g.redeemAudience(r.Context(), bearer(r), replayAudience(g.id, id)); err != nil {
		problem(w, 401, "valid replay ticket required")
		return
	}
	if !g.limit.allow("replay-download:"+remoteIP(r), 30, time.Minute) {
		problem(w, 429, "too many replay downloads")
		return
	}
	entries, err := os.ReadDir(g.replayDirectory)
	if err != nil {
		problem(w, 404, "recording unavailable")
		return
	}
	for _, entry := range entries {
		if entry.IsDir() || !strings.EqualFold(filepath.Ext(entry.Name()), replayExtension(g.gameID)) {
			continue
		}
		file, err := os.Open(filepath.Join(g.replayDirectory, entry.Name()))
		if err != nil {
			continue
		}
		header, err := readReplayHeader(file)
		if err != nil || header.MatchID != id || header.GameID != g.gameID {
			file.Close()
			continue
		}
		info, err := file.Stat()
		if err != nil || !info.Mode().IsRegular() || info.Size() > replayMaxFile {
			file.Close()
			continue
		}
		defer file.Close()
		_, _ = file.Seek(0, io.SeekStart)
		w.Header().Set("Content-Type", "application/octet-stream")
		w.Header().Set("Cache-Control", "private, no-store")
		w.Header().Set("Content-Disposition", `attachment; filename="`+id+replayExtension(g.gameID)+`"`)
		http.ServeContent(replayStreamWriter{w}, r, id+replayExtension(g.gameID), info.ModTime(), file)
		return
	}
	problem(w, 404, "recording is unavailable or still being finalized; try again shortly")
}

func validateDownloadedReplay(path, game, id string) error {
	file, err := os.Open(path)
	if err != nil {
		return err
	}
	header, err := readReplayHeader(file)
	file.Close()
	if err != nil {
		return err
	}
	if header.MatchID != id || header.GameID != game {
		return errors.New("downloaded replay belongs to a different match")
	}
	session, err := openReplay(path, game, header.ContentProfile, header.SimulationID)
	if err != nil {
		return err
	}
	defer session.file.Close()
	session.position = float64(session.index[len(session.index)-1].MS)
	raw, err := session.state()
	if err != nil {
		return err
	}
	var state struct {
		Lobby struct {
			Finished bool `json:"finished"`
		} `json:"lobby"`
	}
	if json.Unmarshal(raw, &state) != nil || !state.Lobby.Finished {
		return errors.New("downloaded replay is incomplete")
	}
	return nil
}

func (b *desktopBridge) fetchReplay(id string) (string, string, error) {
	if !validReplayMatchID(id) {
		return "", "", errors.New("invalid match ID")
	}
	var link struct {
		GameID      string `json:"game_id"`
		MatchID     string `json:"match_id"`
		URL, Ticket string
	}
	if err := b.request("GET", b.authURL, "/v1/replays/"+id, b.authToken, nil, &link); err != nil {
		return "", "", err
	}
	if !ladderGame(link.GameID) || link.MatchID != id || !trustedURL(link.URL) || link.Ticket == "" {
		return "", "", errors.New("invalid replay download link")
	}
	dir := defaultReplayDirectory()
	if err := os.MkdirAll(filepath.Join(dir, ".downloads"), 0700); err != nil {
		return "", "", err
	}
	final := filepath.Join(dir, "match-"+hashText(id)+replayExtension(link.GameID))
	if validateDownloadedReplay(final, link.GameID, id) == nil {
		return final, link.GameID, nil
	}
	file, err := os.CreateTemp(filepath.Join(dir, ".downloads"), "download-*"+replayExtension(link.GameID))
	if err != nil {
		return "", "", err
	}
	temporary := file.Name()
	defer os.Remove(temporary)
	defer file.Close()
	ctx, cancel := context.WithTimeout(b.ctx, 5*time.Minute)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, "GET", link.URL, nil)
	if err != nil {
		return "", "", err
	}
	req.Header.Set("Authorization", "Bearer "+link.Ticket)
	client := *b.client
	client.Timeout = 5 * time.Minute
	client.CheckRedirect = func(*http.Request, []*http.Request) error { return errors.New("replay redirects are disabled") }
	res, err := client.Do(req)
	if err != nil {
		return "", "", err
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return "", "", errors.New("recording unavailable; the game server may still be finalizing it")
	}
	if res.ContentLength > replayMaxFile {
		return "", "", errors.New("replay exceeds download size limit")
	}
	written, err := io.Copy(file, io.LimitReader(res.Body, replayMaxFile+1))
	if err != nil {
		return "", "", err
	}
	if written > replayMaxFile || res.ContentLength >= 0 && written != res.ContentLength {
		return "", "", errors.New("replay transfer was incomplete or too large")
	}
	if err = file.Sync(); err != nil {
		return "", "", err
	}
	if err = file.Close(); err != nil {
		return "", "", err
	}
	if err = validateDownloadedReplay(temporary, link.GameID, id); err != nil {
		return "", "", err
	}
	if err = os.Rename(temporary, final); err != nil {
		return "", "", err
	}
	return final, link.GameID, nil
}
