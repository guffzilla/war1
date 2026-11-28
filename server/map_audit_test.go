package main

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func auditFixture(t *testing.T, game string) []byte {
	t.Helper()
	data, err := os.ReadFile(writeTransferFixture(t, t.TempDir(), game, "Audit fixture"))
	if err != nil {
		t.Fatal(err)
	}
	return data
}

func TestMapAuditStrictArenaSchema(t *testing.T) {
	for _, game := range []string{gameWarcraft1} {
		t.Run(game, func(t *testing.T) {
			good := auditFixture(t, game)
			if err := auditMap(good, game, ".wcamap"); err != nil {
				t.Fatal(err)
			}
			var doc map[string]any
			if err := json.Unmarshal(good, &doc); err != nil {
				t.Fatal(err)
			}
			tests := map[string][]byte{
				"unknown script hook":   append([]byte(`{"on_load":"cmd /c payload",`), good[1:]...),
				"unknown nested field":  bytes.Replace(good, []byte(`"kind":`), []byte(`"path":"../../payload.exe","kind":`), 1),
				"duplicate key":         append([]byte(`{"version":2,`), good[1:]...),
				"escaped duplicate key": append([]byte(`{"vers\u0069on":2,`), good[1:]...),
				"case variant":          append([]byte(`{"Version":1,`), good[1:]...),
				"trailing document":     append(append([]byte{}, good...), []byte(` {}`)...),
				"float integer":         bytes.Replace(good, []byte(`"version":1`), []byte(`"version":1.0`), 1),
				"null scalar":           bytes.Replace(good, []byte(`"version":1`), []byte(`"version":null`), 1),
				"base64 terrain":        bytes.Replace(good, []byte(`"tiles":[`), []byte(`"tiles":"AAAA","ignored":[`), 1),
			}
			mutations := map[string]func(){
				"invalid dimension":     func() { doc["width"] = 2147483647 },
				"bad resource":          func() { doc["resources"].([]any)[0].(map[string]any)["gold"] = 1000001 },
				"bad owner":             func() { doc["units"].([]any)[0].(map[string]any)["owner"] = 16 },
				"missing terrain":       func() { doc["tiles"] = []int{1} },
				"oversized fixed array": func() { doc["resources"] = make([]map[string]int, 9) },
				"bad UTF16":             func() { doc["name"] = "control\nname" },
				"unknown native chunk":  func() { doc["native_chunks"] = []any{map[string]any{"tag": "EXEC", "data": []int{1}}} },
				"byte overflow":         func() { doc["wall_owners"] = []int{256} },
				"excess objects":        func() { doc["units"] = make([]map[string]int, 10001) },
			}
			for name, mutate := range mutations {
				_ = json.Unmarshal(good, &doc)
				mutate()
				raw, _ := json.Marshal(doc)
				tests[name] = raw
			}
			for name, raw := range tests {
				t.Run(name, func(t *testing.T) {
					if err := auditMap(raw, game, ".wcamap"); err == nil {
						t.Fatal("unsafe or ambiguous map accepted")
					}
				})
			}
			// Text is never evaluated. Code-looking descriptions are harmless data.
			raw := bytes.Replace(good, []byte("Audit fixture"), []byte("<script>alert(1)</script>"), 1)
			if err := auditMap(raw, game, ".wcamap"); err != nil {
				t.Fatal("inert name rejected", err)
			}
		})
	}
}

func TestMapAuditStopsUploadAndServingBeforeNativeLoader(t *testing.T) {
	data := []byte(`{"version":1,"on_load":"payload"}`)
	g := recoveryGame(gameWarcraft1)
	g.players[0] = player{Occupied: true}
	g.members[0] = member{Token: digest("session")}
	g.workerPath = "must-not-execute.exe"
	req := httptest.NewRequest("POST", "/v1/maps?format=.wcamap&name=Unsafe&id="+hashText(string(data)), bytes.NewReader(data))
	req.Header.Set("Authorization", "Bearer session")
	w := httptest.NewRecorder()
	g.uploadMap(w, req)
	if w.Code != 422 || !strings.Contains(w.Body.String(), "map audit failed") {
		t.Fatal(w.Code, w.Body.String())
	}
	if g.mapUploading || !g.members[0].TransferUntil.IsZero() {
		t.Fatal("failed audit retained upload lease")
	}
	path := filepath.Join(t.TempDir(), "bad.wcamap")
	if err := os.WriteFile(path, data, 0600); err != nil {
		t.Fatal(err)
	}
	g.settings.Map = 26
	g.maps = []workerMap{{Index: 26, ID: hashText(string(data)), Path: path, Format: ".wcamap"}}
	req = httptest.NewRequest("GET", "/v1/maps/"+g.maps[0].ID, nil)
	req.SetPathValue("map", g.maps[0].ID)
	req.Header.Set("Authorization", "Bearer session")
	w = httptest.NewRecorder()
	g.downloadMap(w, req)
	if w.Code != 422 {
		t.Fatal("direct filesystem map bypassed audit", w.Code)
	}
}

func TestMapAuditStopsHostileServerAndOldCacheBeforeNativeLoader(t *testing.T) {
	data := []byte(`{"version":1,"on_load":"payload"}`)
	id := hashText(string(data))
	source := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = w.Write(data) }))
	defer source.Close()
	dir := t.TempDir()
	cache := filepath.Join(dir, "Downloaded")
	if err := os.MkdirAll(cache, 0700); err != nil {
		t.Fatal(err)
	}
	final := filepath.Join(cache, id+".wcamap")
	if err := os.WriteFile(final, data, 0600); err != nil {
		t.Fatal(err)
	}
	b := desktopBridge{ctx: context.Background(), client: source.Client(), server: source.URL, matchToken: "session", mapGame: gameWarcraft1, mapDirectory: dir, worker: "must-not-execute.exe", installedMapIDs: map[string]bool{id: true}}
	if b.findLocalMap(dir, id, ".wcamap") != "" {
		t.Fatal("old cache bypassed audit")
	}
	raw, _ := json.Marshal(map[string]any{"settings": settings{Map: 26}, "maps": []workerMap{{Index: 26, ID: id, Format: ".wcamap"}}})
	err := b.ensureSelectedMap(raw)
	if err == nil || !strings.Contains(err.Error(), "audit failed") {
		t.Fatal("native loader reached before audit", err)
	}
	if len(b.receivedMaps) != 0 {
		t.Fatal("rejected map exposed to game")
	}
	if _, err = os.Stat(filepath.Join(cache, ".incoming")); !os.IsNotExist(err) {
		t.Fatal("unaudited input staged", err)
	}
}

// Optional compatibility corpus. All rejected files are counted and reported;
// a reviewed expected-rejection manifest can be supplied by the corpus runner.
