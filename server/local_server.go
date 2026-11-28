package main

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

const localAuthAddress = "127.0.0.1:4289"
const localDirectoryAddress = "127.0.0.1:4290"

func localServerKey(path string) (string, error) {
	data, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		raw := make([]byte, 32)
		if _, err = rand.Read(raw); err != nil {
			return "", err
		}
		value := base64.RawStdEncoding.EncodeToString(raw)
		f, e := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
		if e == nil {
			if _, e = f.WriteString(value); e == nil {
				e = f.Sync()
			}
			if closeErr := f.Close(); e == nil {
				e = closeErr
			}
			if e != nil {
				return "", e
			}
			return value, nil
		}
		if !os.IsExist(e) {
			return "", e
		}
		for tries := 0; tries < 20; tries++ {
			data, err = os.ReadFile(path)
			if err == nil && len(data) >= 32 {
				break
			}
			time.Sleep(25 * time.Millisecond)
		}
	}
	if err != nil {
		return "", err
	}
	value := strings.TrimSpace(string(data))
	if len(value) < 32 {
		return "", errors.New("invalid local test service key")
	}
	return value, nil
}

func localServerProbe(origin, databaseID string) (bool, error) {
	client := http.Client{Timeout: 500 * time.Millisecond}
	res, err := client.Get(origin + "/health")
	if err != nil {
		return false, nil
	}
	defer res.Body.Close()
	var health struct {
		Service       string `json:"service"`
		Local         bool   `json:"local_dev"`
		DatabaseID    string `json:"database_id"`
		Protocol      int    `json:"protocol"`
		LocalGames    bool   `json:"local_games"`
		LocalRevision int    `json:"local_revision"`
	}
	if res.StatusCode != 200 || json.NewDecoder(io.LimitReader(res.Body, 4096)).Decode(&health) != nil || health.Service != "auth" || !health.Local || !health.LocalGames || health.LocalRevision != 5 || health.DatabaseID != databaseID || health.Protocol != protocol {
		return false, errors.New("local test port is occupied by a different service")
	}
	return true, nil
}

// A cached copy keeps the running background service from locking the
// development helper executable when the project is rebuilt on Windows.
func localServiceExecutable(source, dir string) (string, error) {
	data, err := os.ReadFile(source)
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256(data)
	target := filepath.Join(dir, fmt.Sprintf("service-%x%s", sum[:8], filepath.Ext(source)))
	check := func() bool { existing, e := os.ReadFile(target); return e == nil && sha256.Sum256(existing) == sum }
	if check() {
		return target, nil
	}
	if _, err = os.Stat(target); err == nil {
		return "", errors.New("local service cache file does not match its content hash")
	} else if !os.IsNotExist(err) {
		return "", err
	}
	f, err := os.CreateTemp(dir, "service-*.tmp")
	if err != nil {
		return "", err
	}
	defer os.Remove(f.Name())
	if err = f.Chmod(0700); err != nil {
		f.Close()
		return "", err
	}
	if _, err = f.Write(data); err != nil {
		f.Close()
		return "", err
	}
	if err = f.Sync(); err != nil {
		f.Close()
		return "", err
	}
	if err = f.Close(); err != nil {
		return "", err
	}
	if err = os.Rename(f.Name(), target); err != nil && !check() {
		return "", err
	}
	return target, nil
}

func runLocalServer(args []string) error {
	f := flag.NewFlagSet("local-server", flag.ContinueOnError)
	dir := f.String("data-dir", "", "local Arena data directory")
	if err := f.Parse(args); err != nil {
		return err
	}
	if *dir == "" {
		return errors.New("local data directory is required")
	}
	root, err := filepath.Abs(*dir)
	if err != nil {
		return err
	}
	root = filepath.Join(root, "LocalServer")
	if err = os.MkdirAll(root, 0700); err != nil {
		return err
	}
	db := filepath.Join(root, "accounts.json")
	origin := "http://" + localAuthAddress
	if ready, err := localServerProbe(origin, hashText(db)); err != nil {
		return err
	} else if ready {
		return json.NewEncoder(os.Stdout).Encode(map[string]string{"auth_url": origin})
	}
	secret, err := localServerKey(filepath.Join(root, "service.key"))
	if err != nil {
		return err
	}
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	serviceExe, err := localServiceExecutable(exe, root)
	if err != nil {
		return err
	}
	client := "warcraft-arena"
	if filepath.Ext(exe) == ".exe" {
		client = "Warcraft Arena.exe"
	}
	worker := filepath.Join(filepath.Dir(exe), client)
	cmd := exec.Command(serviceExe, "auth", "-listen", localAuthAddress, "-db", db, "-local-dev", "-local-games", "-local-worker", worker)
	cmd.Dir = root
	for _, entry := range os.Environ() {
		key, _, _ := strings.Cut(entry, "=")
		upper := strings.ToUpper(key)
		if upper == "WRA_AUTH_SERVICE_KEY" || upper == "WRA_GOOGLE_CLIENT_ID" || upper == "WRA_GOOGLE_CLIENT_SECRET" || upper == "WRA_DISCORD_CLIENT_ID" || upper == "WRA_DISCORD_CLIENT_SECRET" || upper == "WRA_AUTH_PUBLIC_URL" {
			continue
		}
		cmd.Env = append(cmd.Env, entry)
	}
	cmd.Env = append(cmd.Env, "WRA_AUTH_SERVICE_KEY="+secret)
	hideLocalService(cmd)
	if err = cmd.Start(); err != nil {
		return fmt.Errorf("start local service: %w", err)
	}
	_ = cmd.Process.Release()
	deadline := time.Now().Add(6 * time.Second)
	for time.Now().Before(deadline) {
		if ready, probeErr := localServerProbe(origin, hashText(db)); probeErr != nil {
			return probeErr
		} else if ready {
			return json.NewEncoder(os.Stdout).Encode(map[string]string{"auth_url": origin})
		}
		time.Sleep(75 * time.Millisecond)
	}
	return errors.New("local test service did not start")
}
