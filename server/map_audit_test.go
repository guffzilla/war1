package main

import (
	"bytes"
	"context"
	"encoding/binary"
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
	for _, game := range []string{gameWarcraft1, gameWarcraft2} {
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

func smallAuditPUD() []byte {
	var out []byte
	add := func(tag string, data []byte) {
		out = append(out, []byte(tag)...)
		var n [4]byte
		binary.LittleEndian.PutUint32(n[:], uint32(len(data)))
		out = append(out, n[:]...)
		out = append(out, data...)
	}
	add("TYPE", append([]byte("WAR2 MAP"), make([]byte, 8)...))
	add("VER ", []byte{0x13, 0})
	add("DIM ", []byte{16, 0, 16, 0})
	add("ERA ", []byte{0, 0})
	for _, tag := range []string{"MTXM", "SQM ", "REGM"} {
		add(tag, make([]byte, 512))
	}
	add("OILM", make([]byte, 256))
	add("OWNR", make([]byte, 16))
	add("SIDE", make([]byte, 16))
	for _, tag := range []string{"SGLD", "SLBR", "SOIL"} {
		add(tag, make([]byte, 32))
	}
	add("UNIT", []byte{1, 0, 1, 0, 2, 0, 0, 0})
	return out
}

func TestMapAuditNativeSections(t *testing.T) {
	good := smallAuditPUD()
	if err := auditMap(good, gameWarcraft2, ".pud"); err != nil {
		t.Fatal(err)
	}
	tests := map[string][]byte{
		"unknown chunk":      append(append([]byte{}, good...), []byte{'E', 'X', 'E', 'C', 0, 0, 0, 0}...),
		"duplicate section":  append(append([]byte{}, good...), good[:24]...),
		"truncated header":   append(append([]byte{}, good...), 1),
		"truncated body":     good[:len(good)-1],
		"huge declared size": append([]byte("TYPE"), 255, 255, 255, 255),
		"oversize map":       make([]byte, maxTransferredMap+1),
	}
	for name, data := range tests {
		t.Run(name, func(t *testing.T) {
			if auditMap(data, gameWarcraft2, ".pud") == nil {
				t.Fatal("bad PUD accepted")
			}
		})
	}
	for _, tag := range []string{"UDTA", "UGRD", "ALOW"} {
		if auditPUDSection(tag, []byte{1, 0, 1}, 16, 16) == nil {
			t.Fatal("bad rules accepted", tag)
		}
	}
	if auditPUDSection("UNIT", []byte{16, 0, 1, 0, 2, 0, 0, 0}, 16, 16) == nil {
		t.Fatal("out of bounds unit accepted")
	}
	if auditPUDSection("UNIT", []byte{1, 0, 1, 0, 255, 0, 0, 0}, 16, 16) == nil {
		t.Fatal("invalid unit ID accepted")
	}
	// Preserve supported custom unit and research rules, not arbitrary extensions.
	if err := auditPUDSection("UDTA", make([]byte, 5696), 16, 16); err != nil {
		t.Fatal(err)
	}
	if err := auditPUDSection("UGRD", make([]byte, 782), 16, 16); err != nil {
		t.Fatal(err)
	}
	if auditMap(good, gameWarcraft1, ".pud") == nil || auditMap(good, gameWarcraft2, ".exe") == nil {
		t.Fatal("wrong format accepted")
	}
}

func TestMapAuditStopsUploadAndServingBeforeNativeLoader(t *testing.T) {
	data := []byte(`{"version":1,"on_load":"payload"}`)
	g := recoveryGame(gameWarcraft2)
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
	g.maps = []workerMap{{ID: hashText(string(data)), Path: path, Format: ".wcamap"}}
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
	b := desktopBridge{ctx: context.Background(), client: source.Client(), server: source.URL, matchToken: "session", mapGame: gameWarcraft2, mapDirectory: dir, worker: "must-not-execute.exe", installedMapIDs: map[string]bool{id: true}}
	if b.findLocalMap(dir, id, ".wcamap") != "" {
		t.Fatal("old cache bypassed audit")
	}
	raw, _ := json.Marshal(map[string]any{"settings": settings{}, "maps": []workerMap{{ID: id, Format: ".wcamap"}}})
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

func FuzzMapAudit(f *testing.F) {
	f.Add(smallAuditPUD(), true)
	f.Add([]byte(`{"version":1,"game_id":"warcraft1"}`), false)
	f.Add([]byte(`{"native_chunks":[{"tag":"EXEC","data":[256]}]}`), false)
	f.Fuzz(func(t *testing.T, data []byte, pud bool) {
		format, game := ".wcamap", gameWarcraft1
		if pud {
			format, game = ".pud", gameWarcraft2
		}
		_ = auditMap(data, game, format)
	})
}

// Optional compatibility corpus. All rejected files are counted and reported;
// a reviewed expected-rejection manifest can be supplied by the corpus runner.
func TestMapAuditLocalCorpus(t *testing.T) {
	root := os.Getenv("WCA_AUDIT_CORPUS")
	if root == "" {
		t.Skip("WCA_AUDIT_CORPUS not set")
	}
	checked, rejected := 0, 0
	err := filepath.WalkDir(root, func(path string, e os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if e.IsDir() || !strings.EqualFold(filepath.Ext(path), ".pud") {
			return nil
		}
		checked++
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if err = auditMap(data, gameWarcraft2, ".pud"); err != nil {
			rejected++
			t.Logf("REJECT %s: %s", path, err)
		}
		return nil
	})
	if err != nil || checked == 0 {
		t.Fatal("corpus unavailable", checked, err)
	}
	t.Logf("audit corpus: checked=%d passed=%d rejected=%d", checked, checked-rejected, rejected)
	if checked == rejected {
		t.Fatal("every corpus map rejected")
	}
}
