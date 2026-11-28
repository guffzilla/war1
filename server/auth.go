package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"sync"
	"time"
)

type account struct {
	ID         string            `json:"id"`
	Name       string            `json:"name"`
	Identities map[string]string `json:"identities,omitempty"`
	Guest      bool              `json:"-"`
	Test       bool              `json:"-"`
	Local      bool              `json:"local,omitempty"`
}
type authSession struct {
	User    string
	Device  string
	Expires time.Time
}
type joinTicket struct {
	Session  [32]byte
	Audience string
	Expires  time.Time
}
type authService struct {
	mu                 sync.Mutex
	dbPath, serviceKey string
	users              map[string]account
	sessions           map[[32]byte]authSession
	tickets            map[[32]byte]joinTicket
	devices            map[string]deviceGrant
	limit              limiter
	publicURL          string
	providers          map[string]identityProvider
	flows              map[[32]byte]*browserFlow
	states             map[[32]byte]*browserFlow
	ladder             *ladderStore
	tournaments        *tournamentStore
	ladderQueue        ladderQueue
	social             *socialState
	guests             map[string]time.Time
	localDev           bool
	localGames         bool
	localDatabaseID    string
}

func validName(s string) bool {
	if len(s) < 3 || len(s) > 24 {
		return false
	}
	for _, c := range s {
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '_') {
			return false
		}
	}
	return true
}
func (a *authService) prune() {
	now := time.Now()
	for id, expiry := range a.guests {
		if now.After(expiry) {
			a.removeGuest(id)
		}
	}
	for k, v := range a.devices {
		if now.After(v.Expires) {
			delete(a.devices, k)
		}
	}
	for k, v := range a.sessions {
		if now.After(v.Expires) || v.Device != "" && a.devices[v.Device].User == "" {
			delete(a.sessions, k)
		}
	}
	for k, v := range a.tickets {
		if now.After(v.Expires) {
			delete(a.tickets, k)
		}
	}
	for key, flow := range a.flows {
		if now.After(flow.Expires) {
			delete(a.flows, key)
			delete(a.states, digest(flow.State))
		}
	}
}
func (a *authService) persist() error {
	permanent := make(map[string]account, len(a.users))
	for id, u := range a.users {
		if !u.Guest && !u.Test {
			permanent[id] = u
		}
	}
	data, e := json.MarshalIndent(permanent, "", "  ")
	if e != nil {
		return e
	}
	if e = os.MkdirAll(filepath.Dir(a.dbPath), 0700); e != nil {
		return e
	}
	f, e := os.CreateTemp(filepath.Dir(a.dbPath), "accounts-*.tmp")
	if e != nil {
		return e
	}
	defer os.Remove(f.Name())
	if e = f.Chmod(0600); e != nil {
		f.Close()
		return e
	}
	if _, e = f.Write(data); e != nil {
		f.Close()
		return e
	}
	if e = f.Sync(); e != nil {
		f.Close()
		return e
	}
	if e = f.Close(); e != nil {
		return e
	}
	return os.Rename(f.Name(), a.dbPath)
}
func (a *authService) me(w http.ResponseWriter, r *http.Request) {
	a.mu.Lock()
	defer a.mu.Unlock()
	a.prune()
	s, ok := a.sessions[digest(bearer(r))]
	if !ok {
		problem(w, 401, "sign in required")
		return
	}
	u := a.users[s.User]
	reply(w, 200, map[string]any{"user_id": u.ID, "username": u.Name, "guest": u.Guest || u.Local, "local": u.Local, "expires_at": s.Expires})
}
func (a *authService) ticket(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Server string `json:"server"`
	}
	if !body(w, r, &in) {
		return
	}
	if len(in.Server) < 1 || len(in.Server) > 128 {
		problem(w, 400, "server identifier required")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	a.prune()
	session := digest(bearer(r))
	s, ok := a.sessions[session]
	if !ok {
		problem(w, 401, "sign in required")
		return
	}
	if a.users[s.User].Name == "" {
		problem(w, 409, "choose a player name first")
		return
	}
	if len(a.tickets) >= 8192 {
		problem(w, 429, "ticket capacity reached")
		return
	}
	raw := token()
	expires := time.Now().Add(time.Minute)
	a.tickets[digest(raw)] = joinTicket{Session: session, Audience: in.Server, Expires: expires}
	reply(w, 200, map[string]any{"ticket": raw, "expires_at": expires})
}
func (a *authService) redeem(w http.ResponseWriter, r *http.Request) {
	if !equal(r.Header.Get("X-Service-Key"), a.serviceKey) {
		problem(w, 401, "service authentication required")
		return
	}
	var in struct {
		Ticket string `json:"ticket"`
		Server string `json:"server"`
	}
	if !body(w, r, &in) {
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	a.prune()
	hash := digest(in.Ticket)
	t, ok := a.tickets[hash]
	if !ok || t.Audience != in.Server {
		problem(w, 401, "invalid ticket")
		return
	}
	delete(a.tickets, hash) // One-use, including concurrent redemption attempts.
	s, ok := a.sessions[t.Session]
	if !ok {
		problem(w, 401, "session expired")
		return
	}
	u := a.users[s.User]
	reply(w, 200, map[string]string{"user_id": u.ID, "username": u.Name})
}
func runAuth(ctx context.Context, args []string) error {
	f := flag.NewFlagSet("auth", flag.ContinueOnError)
	addr, cert, key := commonFlags(f, "127.0.0.1:4282")
	db := f.String("db", "runtime/accounts.json", "account database path")
	socialTestPlayers := f.Bool("social-test-players", false, "add simulated social-room players (loopback only)")
	localDev := f.Bool("local-dev", false, "enable persistent unauthenticated local test profiles (loopback only)")
	localGames := f.Bool("local-games", false, "start local game directory and gateways (requires local-dev)")
	localWorker := f.String("local-worker", "", "Arena executable for local game gateways")
	if e := f.Parse(args); e != nil {
		return e
	}
	secret := os.Getenv("WRA_AUTH_SERVICE_KEY")
	if len(secret) < 32 {
		return errors.New("set WRA_AUTH_SERVICE_KEY to a random secret of at least 32 characters")
	}
	if *localDev {
		host, _, err := net.SplitHostPort(*addr)
		if err != nil || !loopbackHost(host) {
			return errors.New("local test profiles require a loopback-only listener")
		}
	}
	if *localGames && !*localDev {
		return errors.New("local game gateways require local-dev")
	}
	fullDB, err := filepath.Abs(*db)
	if err != nil {
		return err
	}
	a := &authService{dbPath: *db, serviceKey: secret, users: map[string]account{}, sessions: map[[32]byte]authSession{}, tickets: map[[32]byte]joinTicket{}, flows: map[[32]byte]*browserFlow{}, states: map[[32]byte]*browserFlow{}, localDev: *localDev, localGames: *localGames, localDatabaseID: hashText(fullDB)}
	var ladderErr error
	a.ladder, ladderErr = newLadderStore(*db + ".ladder.json")
	if ladderErr != nil {
		return ladderErr
	}
	a.social, ladderErr = newSocialState(*db + ".social.json")
	if ladderErr != nil {
		return ladderErr
	}
	a.tournaments, ladderErr = newTournamentStore(*db + ".tournaments.json")
	if ladderErr != nil {
		return ladderErr
	}
	if a.localDev {
		if err := a.social.enableLocalHistory(); err != nil {
			return err
		}
	}
	a.restoreRankedAssignments(time.Now())
	data, e := os.ReadFile(*db)
	if e == nil {
		if e = json.Unmarshal(data, &a.users); e != nil {
			return e
		}
		if a.users == nil {
			return errors.New("invalid account database")
		}
		// Migrate old name-keyed databases to stable internal account IDs.
		migrated := make(map[string]account, len(a.users))
		identities := map[string]bool{}
		names := map[string]bool{}
		for _, u := range a.users {
			if u.ID == "" || (u.Name != "" && !validName(u.Name)) {
				return errors.New("invalid stored account")
			}
			if _, exists := migrated[u.ID]; exists {
				return errors.New("duplicate account ID")
			}
			if u.Name != "" && names[u.Name] {
				return errors.New("duplicate player name")
			}
			names[u.Name] = true
			for provider, subject := range u.Identities {
				if (provider != "google" && provider != "discord") || subject == "" || identities[provider+":"+subject] {
					return errors.New("invalid stored identity")
				}
				identities[provider+":"+subject] = true
			}
			migrated[u.ID] = u
		}
		a.users = migrated
	} else if !os.IsNotExist(e) {
		return e
	}
	if a.localDev {
		if _, err := os.Stat(*db); os.IsNotExist(err) {
			if err = a.persist(); err != nil {
				return err
			}
		} else if err != nil {
			return err
		}
		if _, err := os.Stat(*db + ".social.json"); os.IsNotExist(err) {
			if err = a.social.save(); err != nil {
				return err
			}
		} else if err != nil {
			return err
		}
		if _, err := os.Stat(*db + ".ladder.json"); os.IsNotExist(err) {
			if err = a.ladder.persist(a.ladder.data); err != nil {
				return err
			}
		} else if err != nil {
			return err
		}
	}
	if e := a.loadDevices(); e != nil {
		return e
	}
	if e := a.configureIdentity(); e != nil {
		return e
	}
	if *socialTestPlayers {
		host, _, err := net.SplitHostPort(*addr)
		if err != nil || !loopbackHost(host) {
			return errors.New("social test players require a loopback-only listener")
		}
		if err = a.addSocialTestPlayers(); err != nil {
			return err
		}
	}
	m := http.NewServeMux()
	a.identityRoutes(m)
	a.socialRoutes(m)
	a.tournamentRoutes(m)
	m.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		data := map[string]any{"service": "auth", "protocol": protocol, "local_dev": a.localDev}
		if a.localDev {
			data["database_id"] = a.localDatabaseID
			data["local_games"] = a.localGames
			data["local_revision"] = 5
		}
		reply(w, 200, data)
	})
	m.HandleFunc("GET /v1/me", a.me)
	m.HandleFunc("POST /v1/guest", a.guestLogin)
	m.HandleFunc("POST /v1/tickets", a.ticket)
	m.HandleFunc("GET /v1/replays/{match}", a.replayLink)
	m.HandleFunc("POST /internal/redeem", a.redeem)
	m.HandleFunc("POST /v1/logout", a.logout)
	m.HandleFunc("POST /v1/sessions/refresh", a.refreshSession)
	m.HandleFunc("GET /v1/ladder", a.ladderLeaderboard)
	m.HandleFunc("GET /v1/ladder/me", a.ladderMe)
	m.HandleFunc("POST /v1/ladder/queue", a.ladderEnqueue)
	m.HandleFunc("POST /v1/ladder/party", a.ladderPartyCreate)
	m.HandleFunc("GET /v1/ladder/queue", a.ladderPoll)
	m.HandleFunc("DELETE /v1/ladder/queue", a.ladderCancel)
	m.HandleFunc("POST /internal/ladder/claim", a.ladderClaim)
	m.HandleFunc("POST /internal/ladder/catalog", a.ladderCatalog)
	m.HandleFunc("POST /internal/ladder/finish", a.ladderFinish)
	m.HandleFunc("POST /internal/ladder/pending", a.ladderPending)
	m.HandleFunc("POST /internal/ladder/heartbeat", a.ladderHeartbeat)
	go a.expireRankedAssignments(ctx)
	if *localGames {
		startLocalGameServices(ctx, secret, "http://"+*addr, *localWorker)
	}
	return serve(ctx, *addr, *cert, *key, m)
}
