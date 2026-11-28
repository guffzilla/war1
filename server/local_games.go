package main

import (
	"context"
	"log"
	"os"
	"path/filepath"
	"runtime"
	"time"
)

// Local-only services share the auth process lifetime and its test database.
// Gateways retry while installations are being selected or prepared.
func startLocalGameServices(ctx context.Context, secret, authURL, worker string) {
	_ = os.Setenv("WRA_DIRECTORY_KEY", secret)
	exe, err := os.Executable()
	if err != nil {
		log.Printf("local games unavailable: %v", err)
		return
	}
	if worker == "" {
		client := "warcraft-arena"
		if runtime.GOOS == "windows" {
			client = "Warcraft Arena.exe"
		}
		worker = filepath.Join(filepath.Dir(exe), client)
	}
	retry := func(name string, run func() error) {
		go func() {
			for {
				err := run()
				if ctx.Err() != nil {
					return
				}
				if err != nil {
					log.Printf("%s unavailable: %v", name, err)
				}
				select {
				case <-ctx.Done():
					return
				case <-time.After(15 * time.Second):
				}
			}
		}()
	}
	retry("local directory", func() error { return runDirectory(ctx, []string{"-listen", localDirectoryAddress}) })
	for _, item := range []struct {
		game, id, name, addr string
		ranked               bool
	}{
		{gameWarcraft1, "local-w1", "Local Warcraft I", "127.0.0.1:4291", false},
		{gameWarcraft2, "local-w2", "Local Warcraft II", "127.0.0.1:4292", false},
		{gameWarcraft1, "local-w1-2", "Warcraft I Room 2", "127.0.0.1:4295", false},
		{gameWarcraft2, "local-w2-2", "Warcraft II Room 2", "127.0.0.1:4296", false},
		{gameWarcraft1, "local-w1-ranked", "Local Warcraft I Ranked", "127.0.0.1:4293", true},
		{gameWarcraft2, "local-w2-ranked", "Local Warcraft II Ranked", "127.0.0.1:4294", true},
	} {
		item := item
		retry(item.id, func() error {
			args := []string{"-listen", item.addr, "-id", item.id, "-name", item.name, "-game", item.game, "-worker", worker, "-online", "-auth-url", authURL, "-public-url", "http://" + item.addr}
			if item.ranked {
				args = append(args, "-ranked")
			} else {
				args = append(args, "-directory", "http://"+localDirectoryAddress)
			}
			return runGame(ctx, args)
		})
	}
}
