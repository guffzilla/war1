package main

import (
	"encoding/hex"
	"encoding/json"
	"errors"
	"net/http"
	"os"
	"path/filepath"
	"time"
)

// Only hashes of Arena device credentials are persisted. Provider tokens
// never enter this store. Grants have an absolute lifetime, not sliding expiry.
type deviceGrant struct {
	User    string    `json:"user"`
	Expires time.Time `json:"expires"`
}

func hashText(raw string) string { h := digest(raw); return hex.EncodeToString(h[:]) }
func (a *authService) loadDevices() error {
	a.devices = map[string]deviceGrant{}
	data, err := os.ReadFile(a.dbPath + ".devices.json")
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return err
	}
	if err = json.Unmarshal(data, &a.devices); err != nil {
		return err
	}
	if a.devices == nil {
		return errors.New("invalid device session database")
	}
	for hash, grant := range a.devices {
		decoded, e := hex.DecodeString(hash)
		if e != nil || len(decoded) != 32 || a.users[grant.User].ID == "" {
			return errors.New("invalid stored device session")
		}
	}
	return nil
}
func (a *authService) persistDevices() error {
	data, err := json.Marshal(a.devices)
	if err != nil {
		return err
	}
	dir := filepath.Dir(a.dbPath)
	if err = os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	f, err := os.CreateTemp(dir, "devices-*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	defer f.Close()
	if err = f.Chmod(0600); err != nil {
		return err
	}
	if _, err = f.Write(data); err != nil {
		return err
	}
	if err = f.Sync(); err != nil {
		return err
	}
	if err = f.Close(); err != nil {
		return err
	}
	return os.Rename(f.Name(), a.dbPath+".devices.json")
}
func (a *authService) refreshSession(w http.ResponseWriter, r *http.Request) {
	if !a.limit.allow("refresh:"+remoteIP(r), 60, time.Minute) {
		problem(w, 429, "Too many session requests.")
		return
	}
	var in struct {
		Refresh string `json:"refresh_token"`
	}
	if !body(w, r, &in) {
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	a.prune()
	hash := hashText(in.Refresh)
	grant, ok := a.devices[hash]
	if !ok || len(in.Refresh) < 40 {
		problem(w, 401, "Sign in again to renew this device.")
		return
	}
	if len(a.sessions) >= 8192 {
		problem(w, 503, "Session capacity reached.")
		return
	}
	raw := token()
	expires := time.Now().Add(8 * time.Hour)
	a.sessions[digest(raw)] = authSession{User: grant.User, Expires: expires, Device: hash}
	u := a.users[grant.User]
	reply(w, 200, map[string]any{"token": raw, "expires_at": expires, "user_id": u.ID, "username": u.Name, "profile_required": u.Name == ""})
}
func (a *authService) logout(w http.ResponseWriter, r *http.Request) {
	a.mu.Lock()
	defer a.mu.Unlock()
	a.prune()
	raw := bearer(r)
	sessionHash := digest(raw)
	if session, ok := a.sessions[sessionHash]; ok && a.users[session.User].Guest {
		a.removeGuest(session.User)
	}
	device := a.sessions[sessionHash].Device
	if device == "" {
		device = hashText(raw)
	} // Allows logout after Auth restarted.
	if grant, ok := a.devices[device]; ok {
		delete(a.devices, device)
		if err := a.persistDevices(); err != nil {
			a.devices[device] = grant
			problem(w, 500, "Could not revoke the device session.")
			return
		}
		for hash, s := range a.sessions {
			if s.Device == device {
				delete(a.sessions, hash)
			}
		}
	}
	delete(a.sessions, sessionHash)
	reply(w, 200, map[string]bool{"ok": true})
}
