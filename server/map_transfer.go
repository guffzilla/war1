package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"time"
	"unicode"
)

const maxTransferredMap = 8 << 20

type receivedMap struct {
	ID     string `json:"id"`
	Path   string `json:"path"`
	Name   string `json:"name"`
	Format string `json:"format"`
}

func transferableMap(game, format string) bool {
	return format == ".wcamap" && ladderGame(game) || format == ".pud" && game == gameWarcraft2
}

func (g *gameService) uploadMap(w http.ResponseWriter, r *http.Request) {
	if controller, ok := r.Context().Value(transferControllerKey{}).(*http.ResponseController); ok {
		_ = controller.SetReadDeadline(time.Now().Add(2 * time.Minute))
	}
	format := strings.ToLower(r.URL.Query().Get("format"))
	id := r.URL.Query().Get("id")
	name := strings.TrimSpace(r.URL.Query().Get("name"))
	if !validMapID(id) || !transferableMap(g.gameID, format) || name == "" || len(name) > 240 || strings.ContainsFunc(name, unicode.IsControl) {
		problem(w, 400, "invalid hosted map information")
		return
	}
	g.mu.Lock()
	seat := g.identity(r)
	if seat < 0 || seat != g.host || g.ranked {
		g.mu.Unlock()
		problem(w, 403, "casual lobby host required")
		return
	}
	if g.running || g.starting || g.finished || g.mapUploading {
		g.mu.Unlock()
		problem(w, 409, "map selection is locked")
		return
	}
	session := g.members[seat].Token
	g.members[seat].TransferUntil = time.Now().Add(2 * time.Minute)
	g.mapUploading = true
	g.invalidate()
	g.mu.Unlock()
	defer func() {
		g.mu.Lock()
		g.mapUploading = false
		if g.members[seat].Token == session {
			g.members[seat].TransferUntil = time.Time{}
			g.members[seat].LastSeen = time.Now()
		}
		g.mu.Unlock()
	}()
	if !g.limit.allow("map-upload:"+remoteIP(r), 12, time.Minute) {
		problem(w, 429, "too many map uploads; try again shortly")
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, maxTransferredMap)
	data, err := io.ReadAll(r.Body)
	if err != nil || hashText(string(data)) != id {
		problem(w, 400, "map upload is incomplete or differs from its identity")
		return
	}
	if err := auditMap(data, g.gameID, format); err != nil {
		problem(w, 422, "map audit failed: "+err.Error())
		return
	}
	storage := desktopBridge{mapGame: g.gameID}
	dir, err := storage.downloadedMapDirectory()
	if err != nil {
		problem(w, 500, "map storage unavailable")
		return
	}
	incoming := filepath.Join(dir, ".incoming")
	if os.MkdirAll(incoming, 0700) != nil {
		problem(w, 500, "map storage unavailable")
		return
	}
	f, err := os.CreateTemp(incoming, "hosted-*"+format)
	if err != nil {
		problem(w, 500, "map storage unavailable")
		return
	}
	temporary := f.Name()
	defer os.Remove(temporary)
	_, err = f.Write(data)
	closeErr := f.Close()
	if err != nil || closeErr != nil {
		problem(w, 500, "could not stage map")
		return
	}
	worker, err := startWorker(r.Context(), g.workerPath, g.dataDir, g.gameID)
	if err != nil {
		problem(w, 422, "could not validate map")
		return
	}
	defer worker.close()
	info, err := worker.call(r.Context(), map[string]string{"op": "map_info", "map_path": temporary})
	if err != nil || len(info.Maps) != 1 || info.Maps[0].ID != id || info.ContentProfile != g.contentProfile || info.SimulationID != g.simulationID {
		problem(w, 422, "map failed game-data validation")
		return
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.host != seat || g.members[seat].Token != session || g.running || g.starting {
		problem(w, 409, "lobby host or state changed during upload")
		return
	}
	m := info.Maps[0]
	army := uint8(0)
	supports := func(mode uint8) bool {
		for slot, p := range g.players {
			if p.Occupied && !m.slotsForArmy(mode)[slot] {
				return false
			}
		}
		return true
	}
	if !supports(0) {
		if g.gameID == gameWarcraft2 && supports(1) {
			army = 1
		} else {
			problem(w, 409, "map cannot support all occupied player slots")
			return
		}
	}
	index, existing := 0, -1
	for i, known := range g.maps {
		if known.Index >= index {
			index = known.Index + 1
		}
		if known.ID == id {
			existing = i
		}
	}
	if existing < 0 && index >= 4096 {
		problem(w, 409, "server map catalog is full")
		return
	}
	final := filepath.Join(dir, id+format)
	if os.Rename(temporary, final) != nil {
		problem(w, 500, "could not save hosted map")
		return
	}
	m.Path = final
	m.Name = name
	m.Format = format
	if existing >= 0 {
		m.Index = g.maps[existing].Index
		g.maps[existing] = m
	} else {
		m.Index = index
		g.maps = append(g.maps, m)
	}
	g.settings.Map = uint32(m.Index)
	g.settings.Resources = 0
	g.settings.Army = army
	g.invalidate()
	reply(w, 200, g.publicLobby())
}

func (b *desktopBridge) publishMap(raw json.RawMessage) error {
	var in struct{ Path, Name string }
	if json.Unmarshal(raw, &in) != nil {
		return errors.New("invalid local map selection")
	}
	format := strings.ToLower(filepath.Ext(in.Path))
	if !transferableMap(b.mapGame, format) {
		return errors.New("choose a compatible map file")
	}
	f, err := os.Open(in.Path)
	if err != nil {
		return err
	}
	defer f.Close()
	data, err := io.ReadAll(io.LimitReader(f, maxTransferredMap+1))
	if err != nil || len(data) > maxTransferredMap {
		return errors.New("map exceeds 8 MiB")
	}
	if err := auditMap(data, b.mapGame, format); err != nil {
		return errors.New("map audit failed: " + err.Error())
	}
	id := hashText(string(data))
	ctx, cancel := context.WithTimeout(b.ctx, 2*time.Minute)
	defer cancel()
	query := "/v1/maps?id=" + id + "&format=" + url.QueryEscape(format) + "&name=" + url.QueryEscape(in.Name)
	req, err := http.NewRequestWithContext(ctx, "POST", b.server+query, bytes.NewReader(data))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+b.matchToken)
	req.Header.Set("Content-Type", "application/octet-stream")
	client := *b.client
	client.Timeout = 2 * time.Minute
	client.CheckRedirect = func(*http.Request, []*http.Request) error { return errors.New("map redirects are disabled") }
	res, err := client.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		var p struct {
			Error string `json:"error"`
		}
		_ = json.NewDecoder(io.LimitReader(res.Body, 16384)).Decode(&p)
		if p.Error == "" {
			p.Error = "could not host the selected map"
		}
		return errors.New(p.Error)
	}
	b.rememberReceivedMap(workerMap{ID: id, Name: in.Name}, in.Path, format)
	return nil
}

func (g *gameService) downloadMap(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("map")
	if !validMapID(id) {
		problem(w, 400, "invalid map identity")
		return
	}
	g.mu.Lock()
	seat := g.identity(r)
	if seat < 0 {
		g.mu.Unlock()
		problem(w, 401, "join session required")
		return
	}
	m := g.selectedMap(g.settings.Map)
	if m == nil || m.ID != id || !transferableMap(g.gameID, strings.ToLower(m.Format)) || m.Path == "" {
		g.mu.Unlock()
		problem(w, 404, "selected map is not transferable")
		return
	}
	path, format, session := m.Path, strings.ToLower(m.Format), g.members[seat].Token
	g.members[seat].TransferUntil = time.Now().Add(2 * time.Minute)
	g.mu.Unlock()
	defer func() {
		g.mu.Lock()
		if g.members[seat].Token == session {
			g.members[seat].TransferUntil = time.Time{}
			g.members[seat].LastSeen = time.Now()
		}
		g.mu.Unlock()
	}()
	if !g.limit.allow("map-download:"+remoteIP(r), 60, time.Minute) {
		problem(w, 429, "too many map requests")
		return
	}
	f, err := os.Open(path)
	if err != nil {
		problem(w, 404, "host map is unavailable")
		return
	}
	defer f.Close()
	data, err := io.ReadAll(io.LimitReader(f, maxTransferredMap+1))
	if err != nil || len(data) > maxTransferredMap {
		problem(w, 422, "map exceeds transfer size limit")
		return
	}
	if hashText(string(data)) != id {
		problem(w, 409, "host map changed; refresh the hosted map before playing")
		return
	}
	if err := auditMap(data, g.gameID, format); err != nil {
		problem(w, 422, "map audit failed: "+err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/octet-stream")
	w.Header().Set("Cache-Control", "private, no-store")
	w.Header().Set("Content-Disposition", `attachment; filename="`+id+format+`"`)
	http.ServeContent(replayStreamWriter{w}, r, id+format, time.Time{}, bytes.NewReader(data))
}

func (b *desktopBridge) downloadedMapDirectory() (string, error) {
	root := b.mapDirectory
	if root == "" {
		base := os.Getenv("WCA_MAPS_DIR")
		if base == "" {
			dir, err := os.UserConfigDir()
			if err != nil {
				return "", err
			}
			base = filepath.Join(dir, "wcarena", "Warcraft Arena")
		}
		root = filepath.Join(base, "Maps", b.mapGame)
	}
	dir := filepath.Join(root, "Downloaded")
	return dir, os.MkdirAll(dir, 0700)
}

func (b *desktopBridge) ensureSelectedMap(raw json.RawMessage) error {
	if b.mapGame == "" || len(raw) == 0 {
		return nil
	}
	var state struct {
		Lobby    json.RawMessage `json:"lobby"`
		Settings settings        `json:"settings"`
		Maps     []workerMap     `json:"maps"`
	}
	if json.Unmarshal(raw, &state) != nil {
		return errors.New("invalid lobby map information")
	}
	if len(state.Lobby) > 0 {
		return b.ensureSelectedMap(state.Lobby)
	}
	for _, m := range state.Maps {
		if m.Index != int(state.Settings.Map) || m.Format == "" {
			continue
		}
		if !validMapID(m.ID) || !transferableMap(b.mapGame, strings.ToLower(m.Format)) {
			return errors.New("unsupported hosted map format")
		}
		if b.auditedMapIDs[m.ID] {
			return nil
		}
		dir, err := b.downloadedMapDirectory()
		if err != nil {
			return err
		}
		format := strings.ToLower(m.Format)
		if local := b.findLocalMap(filepath.Dir(dir), m.ID, format); local != "" {
			b.rememberReceivedMap(m, local, format)
			return nil
		}
		if b.installedMapIDs[m.ID] && b.dataDir != "" {
			if local := b.findLocalMap(b.dataDir, m.ID, format); local != "" {
				b.rememberReceivedMap(m, local, format)
				return nil
			}
		}
		final := filepath.Join(dir, m.ID+format)
		f, openErr := os.Open(final)
		var cached []byte
		var readErr error
		if openErr == nil {
			cached, readErr = io.ReadAll(io.LimitReader(f, maxTransferredMap+1))
			_ = f.Close()
		}
		if openErr == nil && readErr == nil && hashText(string(cached)) == m.ID && auditMap(cached, b.mapGame, format) == nil {
			b.rememberReceivedMap(m, final, format)
			return nil
		}
		if err = b.receiveMap(m, final, format); err != nil {
			return err
		}
		return nil
	}
	return nil
}

func (b *desktopBridge) rememberReceivedMap(m workerMap, path, format string) {
	if b.auditedMapIDs == nil {
		b.auditedMapIDs = map[string]bool{}
	}
	b.auditedMapIDs[m.ID] = true
	if b.installedMapIDs == nil {
		b.installedMapIDs = map[string]bool{}
	}
	b.installedMapIDs[m.ID] = true
	b.receivedMaps = append(b.receivedMaps, receivedMap{m.ID, path, m.Name, format})
}

func (b *desktopBridge) receiveMap(m workerMap, final, format string) error {
	ctx, cancel := context.WithTimeout(b.ctx, 2*time.Minute)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, "GET", b.server+"/v1/maps/"+m.ID, nil)
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+b.matchToken)
	client := *b.client
	client.Timeout = 2 * time.Minute
	client.CheckRedirect = func(*http.Request, []*http.Request) error { return errors.New("map redirects are disabled") }
	res, err := client.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return errors.New("could not download the selected map from the host")
	}
	if res.ContentLength > maxTransferredMap {
		return errors.New("host map exceeds 8 MiB")
	}
	data, err := io.ReadAll(io.LimitReader(res.Body, maxTransferredMap+1))
	if err != nil {
		return err
	}
	if len(data) > maxTransferredMap || res.ContentLength >= 0 && int64(len(data)) != res.ContentLength || hashText(string(data)) != m.ID {
		return errors.New("host map transfer is incomplete or its content differs")
	}
	if err := auditMap(data, b.mapGame, format); err != nil {
		return errors.New("downloaded map audit failed: " + err.Error())
	}
	incoming := filepath.Join(filepath.Dir(final), ".incoming")
	if err = os.MkdirAll(incoming, 0700); err != nil {
		return err
	}
	f, err := os.CreateTemp(incoming, "map-*"+format)
	if err != nil {
		return err
	}
	temporary := f.Name()
	defer os.Remove(temporary)
	defer f.Close()
	if _, err = f.Write(data); err != nil {
		return err
	}
	if err = f.Close(); err != nil {
		return err
	}
	// Parse with the real game loader in a separate worker before making the
	// file available to the renderer, editor, or future hosted games.
	worker, err := startWorker(ctx, b.worker, b.dataDir, b.mapGame)
	if err != nil {
		return errors.New("could not validate downloaded map: " + err.Error())
	}
	defer worker.close()
	info, err := worker.call(ctx, map[string]string{"op": "map_info", "map_path": temporary})
	if err != nil || len(info.Maps) != 1 || info.Maps[0].ID != m.ID {
		return errors.New("downloaded map failed game-data validation")
	}
	if err = os.Rename(temporary, final); err != nil {
		return err
	}
	b.rememberReceivedMap(m, final, format)
	return nil
}

func (b *desktopBridge) findLocalMap(root, id, format string) string {
	found := ""
	examined := 0
	_ = filepath.WalkDir(root, func(path string, entry os.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		if entry.IsDir() {
			if entry.Name() == ".incoming" {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.EqualFold(filepath.Ext(entry.Name()), format) {
			return nil
		}
		examined++
		if examined > 4096 {
			return filepath.SkipAll
		}
		info, err := entry.Info()
		if err != nil || !info.Mode().IsRegular() || info.Size() > maxTransferredMap {
			return nil
		}
		f, err := os.Open(path)
		if err != nil {
			return nil
		}
		data, err := io.ReadAll(io.LimitReader(f, maxTransferredMap+1))
		_ = f.Close()
		if err == nil && hashText(string(data)) == id && auditMap(data, b.mapGame, format) == nil {
			found = path
			return filepath.SkipAll
		}
		return nil
	})
	return found
}
