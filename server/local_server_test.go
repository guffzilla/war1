package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestLocalProfilesSurviveServerReload(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "accounts.json")
	makeService := func() *authService {
		users := map[string]account{}
		if data, err := os.ReadFile(path); err == nil {
			if json.Unmarshal(data, &users) != nil {
				t.Fatal("accounts corrupted")
			}
		} else if !os.IsNotExist(err) {
			t.Fatal(err)
		}
		ladder, err := newLadderStore(path + ".ladder.json")
		if err != nil {
			t.Fatal(err)
		}
		social, err := newSocialState(path + ".social.json")
		if err != nil {
			t.Fatal(err)
		}
		return &authService{localDev: true, dbPath: path, users: users, sessions: map[[32]byte]authSession{}, tickets: map[[32]byte]joinTicket{}, devices: map[string]deviceGrant{}, flows: map[[32]byte]*browserFlow{}, states: map[[32]byte]*browserFlow{}, ladder: ladder, social: social}
	}
	login := func(a *authService, name string) (string, string, string) {
		w := ladderCall(t, a.guestLogin, "POST", "/", "", map[string]string{"name": name}, false)
		var result struct {
			Token string `json:"token"`
			ID    string `json:"user_id"`
			Name  string `json:"username"`
			Local bool   `json:"local"`
		}
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &result) != nil || !result.Local || result.Token == "" {
			t.Fatal("local login", w.Body.String())
		}
		return result.Token, result.ID, result.Name
	}
	a := makeService()
	alice, aliceID, aliceName := login(a, "Alice Test")
	bob, bobID, bobName := login(a, "Bob Test")
	if aliceID == bobID || !strings.HasPrefix(aliceName, "local_") {
		t.Fatal("bad identities")
	}
	if w := ladderCall(t, a.socialBio, "POST", "/", alice, map[string]string{"bio": "My persistent test bio"}, false); w.Code != 200 {
		t.Fatal(w.Body.String())
	}
	if w := ladderCall(t, a.socialRelation, "POST", "/", alice, map[string]string{"name": bobName, "action": "friend"}, false); w.Code != 200 {
		t.Fatal(w.Body.String())
	}
	if w := ladderCall(t, a.socialRelation, "POST", "/", bob, map[string]string{"name": aliceName, "action": "accept"}, false); w.Code != 200 {
		t.Fatal(w.Body.String())
	}
	restarted := makeService()
	alice2, aliceID2, _ := login(restarted, "Alice Test")
	_, bobID2, _ := login(restarted, "Bob Test")
	if aliceID2 != aliceID || bobID2 != bobID || restarted.social.profile(aliceID).Bio != "My persistent test bio" || !restarted.social.profile(aliceID).Friends[bobID] {
		t.Fatal("local data did not survive reload")
	}
	if w := ladderCall(t, restarted.me, "GET", "/", alice2, nil, false); w.Code != 200 {
		t.Fatal(w.Body.String())
	}
}

func TestLocalServerProbeRejectsForeignService(t *testing.T) {
	foreign := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		reply(w, 200, map[string]any{"service": "auth", "protocol": protocol})
	}))
	defer foreign.Close()
	if ready, err := localServerProbe(foreign.URL, "expected"); ready || err == nil {
		t.Fatal("foreign service accepted")
	}
}

func TestLocalServiceCacheUsesContentAddressedCopy(t *testing.T) {
	dir := t.TempDir()
	source := filepath.Join(dir, "helper.exe")
	if err := os.WriteFile(source, []byte("first binary"), 0600); err != nil {
		t.Fatal(err)
	}
	first, err := localServiceExecutable(source, dir)
	if err != nil {
		t.Fatal(err)
	}
	again, err := localServiceExecutable(source, dir)
	if err != nil || again != first {
		t.Fatal("cache not reused", err)
	}
	if err = os.WriteFile(source, []byte("second binary"), 0600); err != nil {
		t.Fatal(err)
	}
	second, err := localServiceExecutable(source, dir)
	if err != nil || second == first {
		t.Fatal("changed helper reused old cache", err)
	}
	if err = os.WriteFile(second, []byte("corrupt"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err = localServiceExecutable(source, dir); err == nil {
		t.Fatal("corrupt cache accepted")
	}
}

func TestLocalProfilesRejectPublicListener(t *testing.T) {
	t.Setenv("WRA_AUTH_SERVICE_KEY", "service-secret-01234567890123456789")
	err := runAuth(context.Background(), []string{"-listen", "0.0.0.0:0", "-db", filepath.Join(t.TempDir(), "accounts.json"), "-local-dev"})
	if err == nil || !strings.Contains(err.Error(), "loopback") {
		t.Fatal("local profiles exposed publicly", err)
	}
}
