package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
)

func TestPreparedWar2RejectsCorruptionAndEscape(t *testing.T) {
	root := t.TempDir()
	if err := os.MkdirAll(filepath.Join(root, "analysis", "units"), 0700); err != nil {
		t.Fatal(err)
	}
	content := []byte("generated metadata")
	sum := sha256.Sum256(content)
	name := "analysis/units/rules.json"
	path := filepath.Join(root, filepath.FromSlash(name))
	if err := os.WriteFile(path, content, 0600); err != nil {
		t.Fatal(err)
	}
	stamp := map[string]any{"Version": 1, "Data": "installed-data", "Executable": war2ExecutableHash, "Files": map[string]string{name: hex.EncodeToString(sum[:])}}
	write := func() {
		raw, _ := json.Marshal(stamp)
		if err := os.WriteFile(filepath.Join(root, "analysis", "preparation.json"), raw, 0600); err != nil {
			t.Fatal(err)
		}
	}
	write()
	if !preparedWar2(root, "installed-data") {
		t.Fatal("valid preparation rejected")
	}
	if preparedWar2(root, "different-install") {
		t.Fatal("another installation accepted")
	}
	if err := os.WriteFile(path, []byte("changed"), 0600); err != nil {
		t.Fatal(err)
	}
	if preparedWar2(root, "installed-data") {
		t.Fatal("corrupted preparation accepted")
	}
	stamp["Files"] = map[string]string{"../outside": hex.EncodeToString(sum[:])}
	write()
	if preparedWar2(root, "installed-data") {
		t.Fatal("path escaping cache accepted")
	}
}

func TestPreparationLockReleasesAndExcludesConcurrentWriter(t *testing.T) {
	path := filepath.Join(t.TempDir(), "prepare.lock")
	release, err := lockPreparation(path)
	if err != nil {
		t.Fatal(err)
	}
	other, err := lockPreparation(path)
	if err == nil {
		other()
		release()
		t.Fatal("concurrent preparation writer acquired lock")
	}
	release()
	again, err := lockPreparation(path)
	if err != nil {
		t.Fatal("lock failed after release", err)
	}
	again()
}
