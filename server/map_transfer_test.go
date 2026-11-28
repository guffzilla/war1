package main

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func writeTransferFixture(t *testing.T, folder, game, name string) string {
	t.Helper()
	units := []map[string]int{{"x": 4, "y": 4, "kind": 40, "owner": 0}, {"x": 24, "y": 24, "kind": 41, "owner": 1}, {"x": 8, "y": 8, "kind": 2, "owner": 0}, {"x": 20, "y": 20, "kind": 3, "owner": 1}, {"x": 14, "y": 14, "kind": 50, "owner": 4, "value": 10000}}
	if game == gameWarcraft2 {
		units[0]["kind"] = 74
		units[1]["kind"] = 75
		units[4]["kind"] = 92
		units[4]["owner"] = 15
	}
	resources := make([]map[string]int, 8)
	for i := range resources {
		resources[i] = map[string]int{"gold": 1000, "lumber": 500}
	}
	flags := make([]uint16, 1024)
	if game == gameWarcraft2 {
		for i := range flags {
			flags[i] = 1
		}
	}
	doc := map[string]any{"version": 1, "game_id": game, "name": name, "era": 0, "width": 32, "height": 32, "tiles": make([]uint16, 1024), "flags": flags, "units": units, "resources": resources}
	data, err := json.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	if err = os.MkdirAll(folder, 0700); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(folder, name+".wcamap")
	if err = os.WriteFile(path, data, 0600); err != nil {
		t.Fatal(err)
	}
	return path
}

func TestRealAutomaticMapTransferCacheAndHostMapChange(t *testing.T) {
	t.Setenv("WCA_REJOIN_DIR", t.TempDir())
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			exe, data := realNetworkPaths(t, game)
			hostRoot := t.TempDir()
			t.Setenv("WCA_MAPS_DIR", hostRoot)
			folder := filepath.Join(hostRoot, "Maps", game)
			writeTransferFixture(t, folder, game, "Transfer Alpha")
			writeTransferFixture(t, folder, game, "Transfer Beta")
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			g := &gameService{ctx: ctx, id: "transfer-host", gameID: game, workerPath: exe, dataDir: data, settings: settings{Map: 5, Speed: 5, Seed: 1, SharedVision: true}, winnerTeam: -1}
			if err := g.prepareContent(); err != nil {
				t.Fatal(err)
			}
			var alpha, beta workerMap
			for _, m := range g.maps {
				if m.Name == "Transfer Alpha" {
					alpha = m
				}
				if m.Name == "Transfer Beta" {
					beta = m
				}
			}
			if alpha.ID == "" || beta.ID == "" {
				t.Fatal("authored maps missing from host catalog")
			}
			g.settings.Map = uint32(alpha.Index)
			var downloads atomic.Int32
			gateway := httptest.NewServer(bounded(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if strings.HasPrefix(r.URL.Path, "/v1/maps/") {
					downloads.Add(1)
				}
				g.handler().ServeHTTP(w, r)
			})))
			defer gateway.Close()
			dirA, dirB := t.TempDir(), t.TempDir()
			q := bridgeRequest{GameID: game, Server: gateway.URL, Name: "Alice", MapDirectory: dirA, ContentProfile: g.contentProfile, SimulationID: g.simulationID}
			first := desktopBridge{ctx: ctx, client: gateway.Client(), worker: exe, dataDir: data, resumeDir: t.TempDir()}
			if err := first.join(q, false); err != nil {
				t.Fatal("first player did not download map", err)
			}
			if len(first.receivedMaps) != 1 || first.receivedMaps[0].ID != alpha.ID {
				t.Fatal("client was not told where its received map is")
			}
			copied, err := os.ReadFile(first.receivedMaps[0].Path)
			if err != nil || hashText(string(copied)) != alpha.ID {
				t.Fatal("cached map differs", err)
			}
			q.Name = "Bob"
			q.MapDirectory = dirB
			second := desktopBridge{ctx: ctx, client: gateway.Client(), worker: exe, dataDir: data, resumeDir: t.TempDir()}
			if err = second.join(q, false); err != nil {
				t.Fatal(err)
			}
			if downloads.Load() != 2 {
				t.Fatal("cold joins did not fetch the selected map", downloads.Load())
			}
			q.Name = "Watcher"
			q.Role = "observer"
			q.MapDirectory = dirA
			observer := desktopBridge{ctx: ctx, client: gateway.Client(), worker: exe, dataDir: data, resumeDir: t.TempDir()}
			if err = observer.join(q, false); err != nil {
				t.Fatal(err)
			}
			if downloads.Load() != 2 {
				t.Fatal("cached map was downloaded again")
			}
			first.receivedMaps = nil
			second.receivedMaps = nil
			changed := g.settings
			changed.Map = uint32(beta.Index)
			if w := ladderCall(t, g.changeSettings, "PATCH", "/", first.matchToken, changed, false); w.Code != 200 {
				t.Fatal(w.Body.String())
			}
			if _, err = first.pollState(); err != nil {
				t.Fatal(err)
			}
			if _, err = second.pollState(); err != nil {
				t.Fatal(err)
			}
			if len(first.receivedMaps) != 1 || first.receivedMaps[0].ID != beta.ID || downloads.Load() != 4 {
				t.Fatal("host's new map was not synchronized")
			}
			for i, b := range []*desktopBridge{&first, &second} {
				w := ladderCall(t, g.changePlayer, "PATCH", "/", b.matchToken, map[string]any{"race": g.players[b.slot].Race, "team": i, "ready": true, "map_id": beta.ID}, false)
				if w.Code != 200 {
					t.Fatal("received map could not ready", w.Body.String())
				}
			}
			if w := ladderCall(t, g.start, "POST", "/", first.matchToken, nil, false); w.Code != 200 {
				t.Fatal("custom game did not start", w.Body.String())
			}
			if _, err = first.pollState(); err != nil {
				t.Fatal("started custom game lost client state", err)
			}
			// A lobby/health response must never expose the server's filesystem path.
			lobby, _ := json.Marshal(g.publicLobby())
			if strings.Contains(string(lobby), hostRoot) {
				t.Fatal("server map path leaked to clients")
			}
		})
	}
}

func TestMapEndpointRequiresSessionSelectedMapAndStableBytes(t *testing.T) {
	path := writeTransferFixture(t, t.TempDir(), gameWarcraft2, "Endpoint map")
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	g := recoveryGame(gameWarcraft2)
	g.maps = []workerMap{{ID: hashText(string(data)), Path: path, Format: ".wcamap"}}
	g.players[0] = player{Occupied: true}
	g.members[0] = member{Token: digest("session")}
	gateway := httptest.NewServer(bounded(g.handler()))
	defer gateway.Close()
	request := func(id, credential string) int {
		req, _ := http.NewRequest("GET", gateway.URL+"/v1/maps/"+id, nil)
		if credential != "" {
			req.Header.Set("Authorization", "Bearer "+credential)
		}
		res, err := gateway.Client().Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer res.Body.Close()
		return res.StatusCode
	}
	if request(g.maps[0].ID, "") != 401 {
		t.Fatal("anonymous map export allowed")
	}
	if request(hashText("other"), "session") != 404 {
		t.Fatal("arbitrary map export allowed")
	}
	if request(g.maps[0].ID, "session") != 200 {
		t.Fatal("selected map unavailable")
	}
	if err := os.WriteFile(path, []byte("changed"), 0600); err != nil {
		t.Fatal(err)
	}
	if request(g.maps[0].ID, "session") != 409 {
		t.Fatal("changed host map was served under stale identity")
	}
}

func TestRealHostUploadsLocalMapAndOtherPlayersReceiveIt(t *testing.T) {
	t.Setenv("WCA_REJOIN_DIR", t.TempDir())
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
		t.Run(game, func(t *testing.T) {
			exe, data := realNetworkPaths(t, game)
			serverRoot := t.TempDir()
			t.Setenv("WCA_MAPS_DIR", serverRoot)
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			g := &gameService{ctx: ctx, id: "upload-host", gameID: game, workerPath: exe, dataDir: data, settings: settings{Map: 5, Speed: 5, Seed: 1, SharedVision: true}, winnerTeam: -1}
			if err := g.prepareContent(); err != nil {
				t.Fatal(err)
			}
			gateway := httptest.NewServer(bounded(g.handler()))
			defer gateway.Close()
			q := bridgeRequest{GameID: game, Server: gateway.URL, Name: "Host", MapDirectory: t.TempDir(), ContentProfile: g.contentProfile, SimulationID: g.simulationID}
			host := desktopBridge{ctx: ctx, client: gateway.Client(), worker: exe, dataDir: data, resumeDir: t.TempDir()}
			if err := host.join(q, false); err != nil {
				t.Fatal(err)
			}
			q.Name = "Peer"
			q.MapDirectory = t.TempDir()
			peer := desktopBridge{ctx: ctx, client: gateway.Client(), worker: exe, dataDir: data, resumeDir: t.TempDir()}
			if err := peer.join(q, false); err != nil {
				t.Fatal(err)
			}
			peer.receivedMaps = nil
			localFile := writeTransferFixture(t, t.TempDir(), game, "Uploaded scenario")
			raw, _ := json.Marshal(map[string]string{"path": localFile, "name": "Uploaded scenario"})
			if err := peer.publishMap(raw); err == nil {
				t.Fatal("non-host uploaded map")
			}
			if err := host.publishMap(raw); err != nil {
				t.Fatal("host map upload failed", err)
			}
			selected := g.selectedMap(g.settings.Map)
			if selected == nil || selected.Path == localFile || selected.Name != "Uploaded scenario" {
				t.Fatal("server did not retain its own map copy", selected)
			}
			firstIndex := selected.Index
			if err := host.publishMap(raw); err != nil || int(g.settings.Map) != firstIndex {
				t.Fatal("same map upload was not idempotent", err)
			}
			if _, err := peer.pollState(); err != nil {
				t.Fatal(err)
			}
			if len(peer.receivedMaps) != 1 || peer.receivedMaps[0].ID != selected.ID {
				t.Fatal("waiting player did not receive new hosted map")
			}
			for i, b := range []*desktopBridge{&host, &peer} {
				w := ladderCall(t, g.changePlayer, "PATCH", "/", b.matchToken, map[string]any{"race": g.players[b.slot].Race, "team": i, "ready": true, "map_id": selected.ID}, false)
				if w.Code != 200 {
					t.Fatal(w.Body.String())
				}
			}
			if w := ladderCall(t, g.start, "POST", "/", host.matchToken, nil, false); w.Code != 200 {
				t.Fatal("uploaded scenario failed to start", w.Body.String())
			}
		})
	}
}

func TestRealAutomaticNativePUDTransfer(t *testing.T) {
	exe, data := realNetworkPaths(t, gameWarcraft2)
	t.Setenv("WCA_MAPS_DIR", t.TempDir())
	t.Setenv("WCA_REJOIN_DIR", t.TempDir())
	var native []byte
	err := filepath.WalkDir(filepath.Join(data, "Maps"), func(path string, d os.DirEntry, err error) error {
		if err == nil && !d.IsDir() && strings.EqualFold(filepath.Ext(path), ".pud") {
			native, err = os.ReadFile(path)
			if err != nil {
				return err
			}
			return filepath.SkipAll
		}
		return err
	})
	if err != nil || len(native) == 0 {
		t.Fatal(err)
	}
	// Change supported description data to give the fixture a distinct identity.
	for at := 0; at+8 <= len(native); {
		size := int(binary.LittleEndian.Uint32(native[at+4:]))
		if string(native[at:at+4]) == "DESC" {
			copy(native[at+8:at+8+size], "Transfer fixture")
			break
		}
		at += 8 + size
	}
	local := filepath.Join(t.TempDir(), "CustomNative.pud")
	if err = os.WriteFile(local, native, 0600); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	g := &gameService{ctx: ctx, id: "pud-transfer", gameID: gameWarcraft2, workerPath: exe, dataDir: data, settings: settings{Map: 5, Speed: 5, Seed: 1}, winnerTeam: -1}
	if err = g.prepareContent(); err != nil {
		t.Fatal(err)
	}
	gateway := httptest.NewServer(bounded(g.handler()))
	defer gateway.Close()
	q := bridgeRequest{GameID: gameWarcraft2, Name: "Host", Server: gateway.URL, ContentProfile: g.contentProfile, SimulationID: g.simulationID, MapDirectory: t.TempDir()}
	host := desktopBridge{ctx: ctx, client: gateway.Client(), worker: exe, dataDir: data, resumeDir: t.TempDir()}
	if err = host.join(q, false); err != nil {
		t.Fatal(err)
	}
	raw, _ := json.Marshal(map[string]string{"path": local, "name": "Custom native map"})
	if err = host.publishMap(raw); err != nil {
		t.Fatal(err)
	}
	q.Name = "Peer"
	q.MapDirectory = t.TempDir()
	peer := desktopBridge{ctx: ctx, client: gateway.Client(), worker: exe, dataDir: data, resumeDir: t.TempDir()}
	if err = peer.join(q, false); err != nil {
		t.Fatal(err)
	}
	if len(peer.receivedMaps) != 1 || peer.receivedMaps[0].Format != ".pud" || peer.receivedMaps[0].ID != hashText(string(native)) {
		t.Fatal("native map transfer did not retain file format/content")
	}
}

func TestMapTransfersRejectBadResponsesWithoutCaching(t *testing.T) {
	for _, kind := range []string{"changed", "oversize", "redirect"} {
		t.Run(kind, func(t *testing.T) {
			var redirected atomic.Int32
			target := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { redirected.Add(1); w.Write([]byte("data")) }))
			defer target.Close()
			source := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if kind == "redirect" {
					http.Redirect(w, r, target.URL, 302)
					return
				}
				if kind == "oversize" {
					w.Header().Set("Content-Length", "8388609")
				}
				w.Write([]byte("changed map"))
			}))
			defer source.Close()
			directory := t.TempDir()
			b := desktopBridge{ctx: context.Background(), client: source.Client(), server: source.URL, matchToken: "session", mapGame: gameWarcraft2, mapDirectory: directory}
			raw, _ := json.Marshal(map[string]any{"settings": settings{}, "maps": []workerMap{{ID: hashText("expected map"), Format: ".pud"}}})
			if err := b.ensureSelectedMap(raw); err == nil {
				t.Fatal("bad map response accepted")
			}
			if len(b.receivedMaps) != 0 || redirected.Load() != 0 {
				t.Fatal("bad transfer was exposed or followed a redirect")
			}
			entries, _ := os.ReadDir(filepath.Join(directory, "Downloaded"))
			for _, entry := range entries {
				if !entry.IsDir() {
					t.Fatal("bad map cached", entry.Name())
				}
			}
		})
	}
}

func TestMapUploadExtendsBodyDeadlineWithoutHoldingLobbyLock(t *testing.T) {
	t.Setenv("WCA_MAPS_DIR", t.TempDir())
	g := recoveryGame(gameWarcraft2)
	g.players[0] = player{Occupied: true}
	g.members[0] = member{Token: digest("session")}
	server := httptest.NewUnstartedServer(bounded(g.handler()))
	server.Config.ReadTimeout = 30 * time.Millisecond
	server.Start()
	defer server.Close()
	data := []byte(`{"version":1}`)
	reader, writer := io.Pipe()
	defer reader.Close()
	go func() { defer writer.Close(); time.Sleep(120 * time.Millisecond); _, _ = writer.Write(data) }()
	endpoint := server.URL + "/v1/maps?id=" + hashText(string(data)) + "&format=.wcamap&name=" + url.QueryEscape("Slow upload")
	req, _ := http.NewRequest("POST", endpoint, reader)
	req.Header.Set("Authorization", "Bearer session")
	req.ContentLength = int64(len(data))
	response, err := server.Client().Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer response.Body.Close()
	// Parsing fails because this intentionally incomplete fixture has no game
	// data. A body timeout would instead reject the upload before validation.
	if response.StatusCode != 422 {
		t.Fatal("slow map body was rejected before validation", response.StatusCode)
	}
	if g.mapUploading || !g.members[0].TransferUntil.IsZero() {
		t.Fatal("failed upload left lobby locked")
	}
}
