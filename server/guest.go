package main

import (
	"net/http"
	"strings"
	"time"
)

func (a *authService) removeGuest(id string) {
	delete(a.guests, id)
	delete(a.users, id)
	if a.social != nil {
		delete(a.social.online, id)
		delete(a.social.data.Profiles, id)
		delete(a.social.guest, id)
		kept := a.social.messages[:0]
		for _, m := range a.social.messages {
			if m.fromID != id && m.toID != id {
				kept = append(kept, m)
			}
		}
		a.social.messages = kept
		for user, p := range a.social.data.Profiles {
			delete(p.Friends, id)
			delete(p.Requests, id)
			delete(p.Ignored, id)
			a.social.data.Profiles[user] = p
		}
	}
}

// Demo players receive a short-lived bearer session, without an identity
// provider, password, durable credential, or reserved account name.
func (a *authService) guestLogin(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Name string `json:"name"`
	}
	if !body(w, r, &in) {
		return
	}
	name := strings.TrimSpace(in.Name)
	if len(name) < 1 || len(name) > 24 {
		problem(w, 400, "choose a demo name of 1-24 printable characters")
		return
	}
	for _, c := range name {
		if c < 32 || c > 126 {
			problem(w, 400, "demo names must use printable characters")
			return
		}
	}
	if !a.limit.allow("guest:"+remoteIP(r), 10, time.Minute) {
		problem(w, 429, "too many demo sessions")
		return
	}
	var clean strings.Builder
	for _, c := range strings.ToLower(name) {
		if c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '_' {
			clean.WriteRune(c)
		} else {
			clean.WriteByte('_')
		}
	}
	base := strings.Trim(clean.String(), "_")
	if base == "" {
		base = "player"
	}
	if len(base) > 18 {
		base = base[:18]
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	a.prune()
	if a.localDev {
		id := "local-" + hashText(strings.ToLower(name))
		user, exists := a.users[id]
		if !exists {
			public := "local_" + base
			if _, used := a.socialUser(public); used {
				short := base
				if len(short) > 13 {
					short = short[:13]
				}
				public = "local_" + short + "_" + hashText(id)[:4]
				if _, used = a.socialUser(public); used {
					problem(w, 409, "choose a different local test name")
					return
				}
			}
			user = account{ID: id, Name: public, Local: true}
			a.users[id] = user
			if err := a.persist(); err != nil {
				delete(a.users, id)
				problem(w, 500, "could not save local test account")
				return
			}
		} else if !user.Local {
			problem(w, 409, "invalid local test identity")
			return
		}
		if len(a.sessions) >= 8192 {
			problem(w, 503, "local session capacity reached")
			return
		}
		raw := token()
		expires := time.Now().Add(8 * time.Hour)
		a.sessions[digest(raw)] = authSession{User: id, Expires: expires}
		reply(w, 200, map[string]any{"token": raw, "user_id": id, "username": user.Name, "guest": true, "local": true, "expires_at": expires})
		return
	}
	if a.guests == nil {
		a.guests = map[string]time.Time{}
	}
	if len(a.guests) >= 4096 || len(a.sessions) >= 8192 {
		problem(w, 503, "demo session capacity reached")
		return
	}
	public := "guest_" + base
	if _, exists := a.socialUser(public); exists {
		if len(base) > 13 {
			base = base[:13]
		}
		public = "guest_" + base + "_" + strings.ToLower(token()[:4])
		if _, exists = a.socialUser(public); exists {
			problem(w, 409, "try that demo name again")
			return
		}
	}
	id := "demo-" + token()
	raw := token()
	expires := time.Now().Add(8 * time.Hour)
	a.users[id] = account{ID: id, Name: public, Guest: true}
	a.guests[id] = expires
	a.sessions[digest(raw)] = authSession{User: id, Expires: expires}
	if a.social != nil {
		if a.social.guest == nil {
			a.social.guest = map[string]bool{}
		}
		a.social.guest[id] = true
	}
	reply(w, 200, map[string]any{"token": raw, "user_id": id, "username": public, "guest": true, "expires_at": expires})
}
