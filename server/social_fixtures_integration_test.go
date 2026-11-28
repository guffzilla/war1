package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"
)

func TestSocialFixturesRealService(t *testing.T) {
	exe := os.Getenv("WCA_SOCIAL_TEST_SERVICE")
	if exe == "" {
		t.Skip("set WCA_SOCIAL_TEST_SERVICE to the built service")
	}
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	addr := listener.Addr().String()
	listener.Close()
	cmd := exec.Command(exe, "auth", "-listen", addr, "-db", filepath.Join(t.TempDir(), "accounts.json"), "-social-test-players")
	cmd.Env = append(os.Environ(), "WRA_AUTH_SERVICE_KEY=service-secret-01234567890123456789", "WRA_GOOGLE_CLIENT_ID=", "WRA_GOOGLE_CLIENT_SECRET=", "WRA_DISCORD_CLIENT_ID=", "WRA_DISCORD_CLIENT_SECRET=")
	if err = cmd.Start(); err != nil {
		t.Fatal(err)
	}
	defer func() { _ = cmd.Process.Kill(); _ = cmd.Wait() }()
	base := "http://" + addr
	client := &http.Client{Timeout: time.Second}
	deadline := time.Now().Add(8 * time.Second)
	for {
		response, e := client.Get(base + "/health")
		if e == nil {
			response.Body.Close()
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("local service did not start", e)
		}
		time.Sleep(50 * time.Millisecond)
	}
	b := desktopBridge{ctx: context.Background(), client: client}
	var guest sessionResult
	if err = b.request("POST", base, "/v1/guest", "", map[string]string{"name": "tester"}, &guest); err != nil {
		t.Fatal(err)
	}
	var raw json.RawMessage
	if err = b.request("GET", base, "/v1/social/room?after=0", guest.Token, nil, &raw); err != nil {
		t.Fatal(err)
	}
	var room struct {
		Players []struct {
			Name string `json:"name"`
			Test bool   `json:"test"`
		} `json:"players"`
		Requests []string `json:"requests"`
	}
	if err = json.Unmarshal(raw, &room); err != nil {
		t.Fatal(err)
	}
	count := 0
	for _, p := range room.Players {
		if p.Test {
			count++
		}
	}
	if count != 3 || len(room.Requests) != 1 {
		t.Fatal(fmt.Sprintf("unexpected local test room: %s", raw))
	}
}
