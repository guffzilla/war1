package main

import (
	"bufio"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"testing"
)

func TestDemoThroughRealDesktopHelper(t *testing.T) {
	exe := os.Getenv("WCA_GUEST_TEST_HELPER")
	if exe == "" {
		t.Skip("set WCA_GUEST_TEST_HELPER to the built network helper")
	}
	a := testSocialService(t)
	mux := http.NewServeMux()
	mux.HandleFunc("POST /v1/guest", a.guestLogin)
	mux.HandleFunc("GET /v1/me", a.me)
	a.socialRoutes(mux)
	server := httptest.NewServer(mux)
	defer server.Close()
	cmd := exec.Command(exe, "bridge")
	stdin, err := cmd.StdinPipe()
	if err != nil {
		t.Fatal(err)
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err = cmd.Start(); err != nil {
		t.Fatal(err)
	}
	defer func() { stdin.Close(); _ = cmd.Process.Kill(); _ = cmd.Wait() }()
	reader := bufio.NewReader(stdout)
	send := func(value any) bridgeReply {
		t.Helper()
		data, e := json.Marshal(value)
		if e != nil {
			t.Fatal(e)
		}
		data = append(data, '\n')
		if _, e = stdin.Write(data); e != nil {
			t.Fatal(e)
		}
		line, e := reader.ReadBytes('\n')
		if e != nil {
			t.Fatal(e)
		}
		var out bridgeReply
		if e = json.Unmarshal(line, &out); e != nil {
			t.Fatal(e, string(line))
		}
		if !out.OK {
			t.Fatal(out.Op, out.Error)
		}
		return out
	}
	login := send(map[string]any{"op": "guest_login", "auth": server.URL, "name": "Demo Player"})
	if !login.Guest || !login.SignedIn || login.GuestToken == "" || login.Username != "guest_demo_player" {
		t.Fatal("guest login", login)
	}
	send(map[string]any{"op": "social_poll", "auth": server.URL, "cursor": 0})
	send(map[string]any{"op": "social_message", "auth": server.URL, "text": "Hello shared chat"})
	room := send(map[string]any{"op": "social_poll", "auth": server.URL, "cursor": 0})
	var content struct {
		Messages []struct {
			Text  string `json:"text"`
			Guest bool   `json:"guest"`
		} `json:"messages"`
	}
	if json.Unmarshal(room.Social, &content) != nil || len(content.Messages) != 1 || content.Messages[0].Text != "Hello shared chat" || !content.Messages[0].Guest {
		t.Fatal("guest chat", string(room.Social))
	}
}
