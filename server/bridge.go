package main

// Private desktop subprocess: Go owns HTTP/TLS and account/session tokens.
// Browser sign-in keeps provider credentials and game sessions out of the client.
import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

type bridgeRequest struct {
	Create           bool            `json:"create"`
	MapDirectory     string          `json:"map_directory"`
	Op               string          `json:"op"`
	Role             string          `json:"role"`
	GameID           string          `json:"game_id"`
	Mode             string          `json:"mode"`
	MapID            string          `json:"map_id"`
	MapIDs           []string        `json:"map_ids"`
	PartyCode        string          `json:"party_code"`
	GuestToken       string          `json:"guest_token"`
	GuestMode        bool            `json:"guest_mode"`
	Target           string          `json:"target"`
	Text             string          `json:"text"`
	Action           string          `json:"action"`
	Cursor           uint64          `json:"cursor"`
	Channel          string          `json:"channel"`
	Sequence         uint64          `json:"sequence"`
	ReportID         string          `json:"report_id"`
	Server           string          `json:"server"`
	Auth             string          `json:"auth"`
	Provider         string          `json:"provider"`
	Name             string          `json:"name"`
	TournamentID     string          `json:"tournament_id"`
	TournamentFormat string          `json:"tournament_format"`
	TeamID           string          `json:"team_id"`
	TournamentReason string          `json:"tournament_reason"`
	MatchID          string          `json:"match_id"`
	Winner           string          `json:"winner"`
	Data             json.RawMessage `json:"data"`
	ContentProfile   string          `json:"content_profile"`
	SimulationID     string          `json:"simulation_id"`
	Race             uint8           `json:"race"`
}
type bridgeReply struct {
	MapsReceived    []receivedMap      `json:"maps_received,omitempty"`
	ReplayPath      string             `json:"replay_path,omitempty"`
	ReplayGame      string             `json:"replay_game,omitempty"`
	CommandID       uint64             `json:"command_id,omitempty"`
	Queued          []uint64           `json:"queued,omitempty"`
	OrderAcks       []orderAck         `json:"order_acks,omitempty"`
	Replays         []replayListing    `json:"replays"`
	Op              string             `json:"op"`
	OK              bool               `json:"ok"`
	Error           string             `json:"error"`
	Slot            int                `json:"slot"`
	State           json.RawMessage    `json:"state"`
	Servers         []discoveredServer `json:"servers"`
	ProfileRequired bool               `json:"profile_required"`
	Username        string             `json:"username"`
	UserID          string             `json:"user_id"`
	SignedIn        bool               `json:"signed_in"`
	Remembered      bool               `json:"remembered"`
	Warning         string             `json:"warning"`
	PartyMembers    []string           `json:"party_members,omitempty"`
	PartySize       int                `json:"party_size,omitempty"`
	PartyReady      bool               `json:"party_ready,omitempty"`
	QueueStatus     string             `json:"queue_status"`
	Ladder          json.RawMessage    `json:"ladder,omitempty"`
	Rating          json.RawMessage    `json:"rating,omitempty"`
	RatingAvailable bool               `json:"rating_available,omitempty"`
	PartyCode       string             `json:"party_code,omitempty"`
	Guest           bool               `json:"guest,omitempty"`
	Local           bool               `json:"local,omitempty"`
	GuestToken      string             `json:"guest_token,omitempty"`
	Social          json.RawMessage    `json:"social,omitempty"`
	Tournaments     json.RawMessage    `json:"tournaments,omitempty"`
}
type discoveredServer struct {
	Ranked     bool   `json:"ranked"`
	CanRejoin  bool   `json:"can_rejoin"`
	Status     string `json:"status"`
	Players    int    `json:"players"`
	Observers  int    `json:"observers"`
	CanJoin    bool   `json:"can_join"`
	CanObserve bool   `json:"can_observe"`
	GameID     string `json:"game_id"`
	Server     string `json:"server"`
	Name       string `json:"name"`
	URL        string `json:"url"`
	Protocol   int    `json:"protocol"`
	Accounts   bool   `json:"accounts_required"`
}
type desktopBridge struct {
	mapGame, mapDirectory                                   string
	installedMapIDs                                         map[string]bool
	auditedMapIDs                                           map[string]bool
	receivedMaps                                            []receivedMap
	hostExecutable, hostListen, hostDiscovery, hostIdleExit string
	hostProcess                                             *os.Process
	nextCommandID                                           uint64
	ackCursor                                               uint64
	resumeDir                                               string
	resumeKey                                               string
	pendingCommandAcks                                      map[uint64]bool
	replay                                                  *replaySession
	ctx                                                     context.Context
	client                                                  *http.Client
	server, matchToken, authURL, authToken                  string
	accountRefresh                                          string
	accountExpires                                          time.Time
	accountRemembered                                       bool
	accountWarning                                          string
	slot                                                    int
	stopLocal                                               context.CancelFunc
	worker, dataDir                                         string
	rankedSearching                                         bool
	rankedRequest                                           bridgeRequest
	guestSession                                            bool
}

func validEndpoint(raw string) (string, error) {
	if !strings.Contains(raw, "://") {
		raw = "http://" + raw
	}
	u, e := url.Parse(raw)
	if e != nil || u.Hostname() == "" || u.User != nil || u.RawQuery != "" || u.Fragment != "" || u.Path != "" && u.Path != "/" || u.Scheme != "http" && u.Scheme != "https" {
		return "", errors.New("enter an HTTP(S) server address")
	}
	return strings.TrimRight(u.String(), "/"), nil
}
func (b *desktopBridge) request(method, base, path, session string, data any, out any) error {
	var encoded []byte
	var e error
	if data != nil {
		encoded, e = json.Marshal(data)
		if e != nil {
			return e
		}
	}
	ctx, cancel := context.WithTimeout(b.ctx, 35*time.Second)
	defer cancel()
	r, e := http.NewRequestWithContext(ctx, method, base+path, bytes.NewReader(encoded))
	if e != nil {
		return e
	}
	r.Header.Set("Content-Type", "application/json")
	if session != "" {
		r.Header.Set("Authorization", "Bearer "+session)
	}
	res, e := b.client.Do(r)
	if e != nil {
		return e
	}
	defer res.Body.Close()
	payload, e := io.ReadAll(io.LimitReader(res.Body, 8<<20))
	if e != nil {
		return e
	}
	if res.StatusCode < 200 || res.StatusCode >= 300 {
		var p struct {
			Error string `json:"error"`
		}
		_ = json.Unmarshal(payload, &p)
		if p.Error == "" {
			p.Error = fmt.Sprintf("server returned HTTP %d", res.StatusCode)
		}
		return &httpProblem{status: res.StatusCode, message: p.Error}
	}
	if out != nil {
		return json.Unmarshal(payload, out)
	}
	return nil
}
func (b *desktopBridge) join(q bridgeRequest, online bool) error {
	endpoint, e := validEndpoint(q.Server)
	if e != nil {
		return e
	}
	gameID, gameError := canonicalGame(q.GameID)
	if gameError != nil {
		return gameError
	}
	var health struct {
		GameID         string `json:"game_id"`
		Server         string `json:"server"`
		Accounts       bool   `json:"accounts_required"`
		Protocol       int    `json:"protocol"`
		ContentProfile string `json:"content_profile"`
		SimulationID   string `json:"simulation_id"`
	}
	if e = b.request("GET", endpoint, "/health", "", nil, &health); e != nil {
		return e
	}
	serverGame, gameError := canonicalGame(health.GameID)
	if gameError != nil || serverGame != gameID {
		return errors.New("This server is for a different Warcraft game.")
	}
	if health.Protocol != protocol {
		return errors.New("This server requires a different client version.")
	}
	if !validContent(q.ContentProfile, q.SimulationID) || q.ContentProfile != health.ContentProfile || q.SimulationID != health.SimulationID {
		return errors.New("Game data differs from the server. Update the client or choose a compatible installation.")
	}
	if health.Accounts && !online {
		return errors.New("this server requires an account; choose Server")
	}
	if online && !health.Accounts {
		return errors.New("The online game service is not configured for account play.")
	}
	join := map[string]any{"name": q.Name, "content_profile": q.ContentProfile, "simulation_id": q.SimulationID}
	if q.Create {
		join["create"] = true
	}
	if health.GameID != "" {
		join["game_id"] = gameID
		if q.Role != "" {
			join["role"] = q.Role
		}
	}
	if online {
		auth, e := validEndpoint(q.Auth)
		if e != nil || !trustedURL(auth) {
			return errors.New("account service must use HTTPS or loopback HTTP")
		}
		if !trustedURL(endpoint) {
			return errors.New("account games require HTTPS or loopback HTTP")
		}
		if b.authURL != auth || b.authToken == "" {
			return errors.New("sign in required")
		}
		var ticket struct {
			Ticket string `json:"ticket"`
		}
		if e = b.request("POST", auth, "/v1/tickets", b.authToken, map[string]string{"server": health.Server}, &ticket); e != nil {
			return e
		}
		delete(join, "name")
		join["ticket"] = ticket.Ticket
	}
	saved := b.savedResume(endpoint, health.Server, gameID)
	if !online && q.Role != "observer" && saved.Credential != "" {
		join["resume_token"] = saved.Credential
	}
	var result struct {
		Token       string          `json:"token"`
		ResumeToken string          `json:"resume_token"`
		Slot        int             `json:"slot"`
		Lobby       json.RawMessage `json:"lobby"`
	}
	e = b.request("POST", endpoint, "/v1/join", "", join, &result)
	var rejected *httpProblem
	if errors.As(e, &rejected) && rejected.status == 401 && join["resume_token"] != nil && join["resume_token"] != "" {
		delete(join, "resume_token")
		_ = os.Remove(b.resumePath(gameID))
		e = b.request("POST", endpoint, "/v1/join", "", join, &result)
	}
	if e != nil {
		return e
	}
	if result.Token == "" || result.Slot < 0 || result.Slot >= maxSeats {
		return errors.New("invalid join response")
	}
	b.server, b.matchToken, b.slot = endpoint, result.Token, result.Slot
	if result.Slot < 8 {
		b.saveResume(savedMatchResume{endpoint, health.Server, gameID, result.ResumeToken})
	}
	b.mapGame = gameID
	b.mapDirectory = q.MapDirectory
	b.installedMapIDs = map[string]bool{}
	b.auditedMapIDs = map[string]bool{}
	for _, id := range q.MapIDs {
		b.installedMapIDs[id] = true
	}
	if err := b.ensureSelectedMap(result.Lobby); err != nil {
		return err
	}
	b.nextCommandID = 0
	b.ackCursor = 0
	b.pendingCommandAcks = map[uint64]bool{}
	return nil
}
func (b *desktopBridge) leave() {
	if b.rankedSearching && b.authToken != "" {
		_ = b.request("DELETE", b.authURL, "/v1/ladder/queue", b.authToken, nil, nil)
		b.rankedSearching = false
	}
	if b.replay != nil {
		b.replay.file.Close()
		b.replay = nil
	}
	if b.matchToken != "" {
		_ = b.request("POST", b.server, "/v1/leave", b.matchToken, nil, nil)
		if b.resumeKey != "" {
			_ = os.Remove(b.resumeKey)
			b.resumeKey = ""
		}
	}
	b.matchToken = ""
	if b.stopLocal != nil {
		b.stopLocal()
		b.stopLocal = nil
	}
}
func (b *desktopBridge) host(q bridgeRequest) error {
	gameID, err := canonicalGame(q.GameID)
	if err != nil {
		return err
	}
	exe, err := os.Executable()
	if b.hostExecutable != "" {
		exe = b.hostExecutable
		err = nil
	}
	if err != nil {
		return err
	}
	worker, err := filepath.Abs(b.worker)
	if err != nil {
		return err
	}
	serverID := "lan-" + token()
	listen := b.hostListen
	if listen == "" {
		listen = "0.0.0.0:4283"
	}
	_, port, err := net.SplitHostPort(listen)
	if err != nil {
		return err
	}
	idle := b.hostIdleExit
	if idle == "" {
		idle = "30s"
	}
	discovery := b.hostDiscovery
	if discovery == "" {
		discovery = "0.0.0.0:4284"
	}
	args := []string{"game", "-listen", listen, "-lan-http", "-idle-exit", idle, "-id", serverID, "-name", q.Name + "'s game", "-game", gameID, "-worker", worker}
	if discovery != "-" {
		args = append(args, "-discovery", discovery, "-advertise", lanAdvertiseURL(port))
	}

	if b.dataDir != "" {
		data, err := filepath.Abs(b.dataDir)
		if err != nil {
			return err
		}
		args = append(args, "-data-dir", data)
	}
	cmd := exec.Command(exe, args...)
	hideChildWindow(cmd)
	cmd.Dir = filepath.Dir(worker)
	// Do not assign the gateway to the bridge's worker job: it must outlive
	// client shutdown. It exits after the last participant has left.
	if err = cmd.Start(); err != nil {
		return err
	}
	b.hostProcess = cmd.Process
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	q.Server = "http://" + net.JoinHostPort("127.0.0.1", port)
	for attempt := 0; attempt < 100; attempt++ {
		select {
		case err := <-done:
			return fmt.Errorf("LAN gateway stopped before joining: %v", err)
		case <-b.ctx.Done():
			return b.ctx.Err()
		default:
		}
		var health struct {
			Server string `json:"server"`
		}
		probeContext, cancel := context.WithTimeout(b.ctx, 500*time.Millisecond)
		probe := *b
		probe.ctx = probeContext
		err = probe.request("GET", q.Server, "/health", "", nil, &health)
		cancel()
		if err == nil && health.Server == serverID {
			if err = b.join(q, false); err == nil {
				return nil
			}
		}
		time.Sleep(100 * time.Millisecond)
	}
	return errors.New("LAN gateway did not become ready; check the selected installation and hosting port")
}
func lanAdvertiseURL(port string) string {
	ifs, _ := net.Interfaces()
	for _, iface := range ifs {
		if iface.Flags&net.FlagUp == 0 || iface.Flags&net.FlagLoopback != 0 {
			continue
		}
		addresses, _ := iface.Addrs()
		for _, a := range addresses {
			ip, _, _ := net.ParseCIDR(a.String())
			if ip.To4() != nil && ip.IsPrivate() {
				return "http://" + net.JoinHostPort(ip.String(), port)
			}
		}
	}
	return "http://" + net.JoinHostPort("127.0.0.1", port)
}

func discoverLAN(ctx context.Context, gameID string) ([]discoveredServer, error) {
	conn, e := net.ListenUDP("udp4", &net.UDPAddr{Port: 0})
	if e != nil {
		return nil, e
	}
	defer conn.Close()
	if e = enableBroadcast(conn); e != nil {
		return nil, e
	}
	targets := []net.IP{net.IPv4(255, 255, 255, 255), net.IPv4(127, 0, 0, 1)}
	ifs, _ := net.Interfaces()
	for _, iface := range ifs {
		if iface.Flags&net.FlagUp == 0 || iface.Flags&net.FlagLoopback != 0 {
			continue
		}
		addresses, _ := iface.Addrs()
		for _, a := range addresses {
			ip, network, e := net.ParseCIDR(a.String())
			if e != nil || ip.To4() == nil {
				continue
			}
			v4 := ip.To4()
			broadcast := make(net.IP, 4)
			for i := 0; i < 4; i++ {
				broadcast[i] = v4[i] | ^network.Mask[i]
			}
			targets = append(targets, broadcast)
		}
	}
	for _, ip := range targets {
		_, _ = conn.WriteToUDP([]byte(arenaDiscovery), &net.UDPAddr{IP: ip, Port: 4284})
		if gameID == gameWarcraft1 {
			_, _ = conn.WriteToUDP([]byte("WAR1ARENA_DISCOVER_1"), &net.UDPAddr{IP: ip, Port: 4284})
		}
	}
	_ = conn.SetReadDeadline(time.Now().Add(1500 * time.Millisecond))
	result := []discoveredServer{}
	seen := map[string]bool{}
	var buf [2048]byte
	for len(result) < 16 {
		n, from, e := conn.ReadFromUDP(buf[:])
		if e != nil {
			break
		}
		var entry discoveredServer
		if json.Unmarshal(buf[:n], &entry) != nil || entry.Protocol != protocol || entry.Accounts || len(entry.Name) > 64 {
			continue
		}
		u, e := url.Parse(entry.URL)
		if e != nil || u.User != nil || u.Scheme != "http" && u.Scheme != "https" || !net.ParseIP(u.Hostname()).Equal(from.IP) {
			continue
		}
		entryGame, err := canonicalGame(entry.GameID)
		if err != nil || entryGame != gameID {
			continue
		}
		entry.GameID = entryGame
		if !seen[entry.Server] {
			seen[entry.Server] = true
			result = append(result, entry)
		}
		select {
		case <-ctx.Done():
			return result, ctx.Err()
		default:
		}
	}
	return result, nil
}
func runBridge(ctx context.Context, args []string) error {
	f := flag.NewFlagSet("bridge", flag.ContinueOnError)
	worker := f.String("worker", "war1arena.exe", "worker executable")
	data := f.String("data-dir", "", "game data")
	if e := f.Parse(args); e != nil {
		return e
	}
	b := &desktopBridge{ctx: ctx, worker: *worker, dataDir: *data, client: &http.Client{Timeout: 35 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return errors.New("redirects disabled") }}}
	// EOF or helper loss preserves the seat for its reconnect grace period.
	// Explicit Leave remains the only client request that surrenders immediately.
	scan := bufio.NewScanner(os.Stdin)
	scan.Buffer(make([]byte, 65536), 512<<10)
	enc := json.NewEncoder(os.Stdout)
	for scan.Scan() {
		var q bridgeRequest
		var e error
		if e = json.Unmarshal(scan.Bytes(), &q); e != nil {
			_ = enc.Encode(bridgeReply{Error: "invalid request"})
			continue
		}
		res := bridgeReply{Op: q.Op, Slot: b.slot}
		switch q.Op {
		case "replay_folder":
			e = openReplayFolder()
		case "replay_list":
			gameID, err := canonicalGame(q.GameID)
			e = err
			if e == nil {
				res.Replays = listReplays(gameID)
			}
		case "replay_open":
			b.leave()
			gameID, err := canonicalGame(q.GameID)
			e = err
			if e == nil {
				b.replay, e = openReplay(q.Server, gameID, q.ContentProfile, q.SimulationID)
			}
			if e == nil {
				b.slot = 8
				res.State, e = b.replay.state()
			}
		case "replay_control":
			if b.replay == nil {
				e = errors.New("no replay is open")
			} else {
				e = b.replay.control(q.Data)
			}
		case "browse":
			res.Servers, e = b.browseHosted(q, false)
		case "create":
			b.leave()
			e = b.createHosted(q)
		case "discover":
			var gameID string
			gameID, e = canonicalGame(q.GameID)
			if e == nil {
				res.Servers, e = discoverLAN(ctx, gameID)
				b.markRejoinable(res.Servers, gameID)
			}
		case "join":
			b.leave()
			e = b.join(q, false)
		case "guest_login":
			if b.guestSession && b.authToken != "" {
				e = b.request("POST", b.authURL, "/v1/logout", b.authToken, nil, nil)
				if e != nil {
					break
				}
				b.authToken = ""
				b.guestSession = false
			}
			var auth string
			auth, e = validEndpoint(q.Auth)
			if e == nil && !trustedURL(auth) {
				e = errors.New("account service must use HTTPS or loopback HTTP")
			}
			if e == nil {
				var result sessionResult
				e = b.request("POST", auth, "/v1/guest", "", map[string]string{"name": q.Name}, &result)
				if e == nil && result.Guest && result.Token != "" {
					b.authURL = auth
					b.authToken = result.Token
					b.guestSession = true
					b.accountRefresh = ""
					b.accountExpires = result.Expires
					b.accountRemembered = false
					b.accountWarning = ""
					b.accountReply(&res, result)
					res.GuestToken = result.Token
				} else if e == nil {
					e = errors.New("invalid demo session")
				}
			}
		case "guest_logout":
			if b.authToken != "" {
				e = b.request("POST", b.authURL, "/v1/logout", b.authToken, nil, nil)
			}
			if e == nil {
				b.authToken = ""
				b.guestSession = false
				b.accountExpires = time.Time{}
				b.authURL = ""
			}
		case "account_restore", "account_login":
			var result sessionResult
			if q.Op == "account_restore" {
				if q.GuestMode {
					result, e = b.useGuest(q.Auth, q.GuestToken)
				} else {
					result, e = b.restoreAccount(q.Auth)
				}
			} else {
				res.ProfileRequired, res.Username, e = b.browserLogin(q)
				if e == nil {
					result, e = b.restoreAccount(q.Auth)
				}
			}
			if e == nil {
				b.accountReply(&res, result)
			}
		case "account_logout":
			e = b.signOut(q.Auth)
		case "account_profile":
			if b.authToken == "" {
				e = errors.New("sign in required")
			} else {
				e = b.request("POST", b.authURL, "/v1/profile", b.authToken, map[string]string{"name": q.Name}, nil)
				if e == nil {
					var result sessionResult
					result, e = b.restoreAccount(b.authURL)
					if e == nil {
						b.accountReply(&res, result)
					}
				}
			}
		case "resume":
			b.leave()
			var result sessionResult
			if q.GuestMode {
				result, e = b.useGuest(q.Auth, q.GuestToken)
			} else {
				result, e = b.restoreAccount(q.Auth)
			}
			if e == nil {
				b.accountReply(&res, result)
				if !res.ProfileRequired {
					e = b.join(q, true)
				}
			}
		case "login":
			b.leave()
			res.ProfileRequired, res.Username, e = b.browserLogin(q)
			if e == nil && !res.ProfileRequired {
				e = b.join(q, true)
			}
		case "profile":
			if b.authToken == "" {
				e = errors.New("sign in required")
			} else {
				var profile struct {
					Username string `json:"username"`
				}
				e = b.request("POST", b.authURL, "/v1/profile", b.authToken, map[string]string{"name": q.Name}, &profile)
				if e == nil {
					res.Username = profile.Username
					e = b.join(q, true)
				}
			}
		case "host":
			b.leave()
			e = b.host(q)
		case "leave":
			b.leave()
		case "tournament_list", "tournament_create", "tournament_join", "tournament_team_join", "tournament_leave", "tournament_checkin", "tournament_start", "tournament_report", "tournament_resolve", "tournament_moderate_result", "tournament_remove_team", "tournament_remove_player", "tournament_disqualify_team":
			if q.Op != "tournament_list" {
				_, e = b.restoreAccount(q.Auth)
			} else if b.authURL == "" {
				b.authURL, e = validEndpoint(q.Auth)
				if e == nil && !trustedURL(b.authURL) {
					e = errors.New("account service must use HTTPS or loopback HTTP")
				}
			} else if b.authToken != "" && !b.guestSession {
				_, e = b.restoreAccount(q.Auth)
			}
			if e != nil {
				break
			}
			var result json.RawMessage
			if q.Op == "tournament_list" {
				e = b.request("GET", b.authURL, "/v1/tournaments", b.authToken, nil, &result)
			} else if q.Op == "tournament_create" {
				e = b.request("POST", b.authURL, "/v1/tournaments", b.authToken, map[string]string{"name": q.Name, "game_id": q.GameID, "mode": q.Mode, "format": q.TournamentFormat}, &result)
			} else {
				endpoint := "/v1/tournaments/" + url.PathEscape(q.TournamentID)
				var payload any
				switch q.Op {
				case "tournament_join":
					endpoint += "/join"
				case "tournament_team_join":
					endpoint += "/team-join"
					payload = map[string]string{"team_id": q.TeamID}
				case "tournament_remove_team":
					endpoint += "/remove-team"
					payload = map[string]string{"team_id": q.TeamID, "reason": q.TournamentReason}
				case "tournament_remove_player":
					endpoint += "/remove-player"
					payload = map[string]string{"team_id": q.TeamID, "member_name": q.Name, "reason": q.TournamentReason}
				case "tournament_disqualify_team":
					endpoint += "/disqualify-team"
					payload = map[string]string{"team_id": q.TeamID, "reason": q.TournamentReason}
				case "tournament_leave":
					endpoint += "/leave"
				case "tournament_checkin":
					endpoint += "/check-in"
				case "tournament_start":
					endpoint += "/start"
				case "tournament_report":
					endpoint += "/report"
					payload = map[string]string{"match_id": q.MatchID, "winner": q.Winner}
				case "tournament_resolve":
					endpoint += "/resolve"
					payload = map[string]string{"match_id": q.MatchID, "winner": q.Winner}
				case "tournament_moderate_result":
					endpoint += "/moderate-result"
					payload = map[string]string{"match_id": q.MatchID, "winner": q.Winner, "reason": q.TournamentReason}
				}
				e = b.request("POST", b.authURL, endpoint, b.authToken, payload, &result)
			}
			if e == nil && q.Op != "tournament_list" {
				res.Tournaments, e = json.Marshal([]json.RawMessage{result})
			} else if e == nil {
				res.Tournaments = result
			}
		case "social_replay_download", "social_poll", "social_leave", "social_message", "social_relation", "social_bio", "social_profile", "social_tournament_detail", "social_moderate", "social_reports":
			if b.guestSession && time.Until(b.accountExpires) <= time.Minute {
				e = errors.New("demo session expired; choose your demo name again")
			} else if b.authURL == "" || b.authToken == "" || time.Until(b.accountExpires) <= time.Minute {
				_, e = b.restoreAccount(q.Auth)
			}
			if e != nil {
				break
			}
			switch q.Op {
			case "social_replay_download":
				res.ReplayPath, res.ReplayGame, e = b.fetchReplay(q.Target)
			case "social_poll":
				channel := q.Channel
				if channel == "" {
					channel = "general"
				}
				endpoint := fmt.Sprintf("/v1/social/room?after=%d&channel=%s", q.Cursor, url.QueryEscape(channel))
				if channel == "dm" {
					endpoint += "&peer=" + url.QueryEscape(q.Target)
				}
				e = b.request("GET", b.authURL, endpoint, b.authToken, nil, &res.Social)
			case "social_leave":
				e = b.request("POST", b.authURL, "/v1/social/leave", b.authToken, nil, nil)
			case "social_message":
				e = b.request("POST", b.authURL, "/v1/social/message", b.authToken, map[string]string{"to": q.Target, "text": q.Text, "channel": q.Channel}, nil)
			case "social_relation":
				e = b.request("POST", b.authURL, "/v1/social/relation", b.authToken, map[string]string{"name": q.Target, "action": q.Action}, nil)
			case "social_bio":
				e = b.request("POST", b.authURL, "/v1/social/bio", b.authToken, map[string]string{"bio": q.Text}, nil)
			case "social_profile":
				e = b.request("GET", b.authURL, "/v1/social/profile?name="+url.QueryEscape(q.Target), b.authToken, nil, &res.Social)
				if e == nil {
					var profile map[string]json.RawMessage
					if json.Unmarshal(res.Social, &profile) == nil {
						files := append(listReplays(gameWarcraft1), listReplays(gameWarcraft2)...)
						replays, _ := json.Marshal(files)
						profile["replays"] = replays
						res.Social, e = json.Marshal(profile)
					}
				}
			case "social_tournament_detail":
				endpoint := "/v1/tournaments/" + url.PathEscape(q.TournamentID)
				var detail json.RawMessage
				e = b.request("GET", b.authURL, endpoint, b.authToken, nil, &detail)
				if e == nil {
					res.Tournaments, e = json.Marshal([]json.RawMessage{detail})
				}
			case "social_moderate":
				e = b.request("POST", b.authURL, "/v1/social/moderate", b.authToken, map[string]any{"action": q.Action, "target": q.Target, "sequence": q.Sequence, "report_id": q.ReportID, "reason": q.Text}, nil)
			case "social_reports":
				e = b.request("GET", b.authURL, "/v1/social/reports", b.authToken, nil, &res.Social)
			}
		case "ladder_party_create":
			if q.GuestMode {
				var session sessionResult
				session, e = b.useGuest(q.Auth, q.GuestToken)
				if e == nil && !session.Local {
					e = errors.New("ranked matchmaking requires a registered account")
				}
			} else {
				_, e = b.restoreAccount(q.Auth)
			}
			if e == nil {
				var party struct {
					Code string `json:"party_code"`
				}
				e = b.request("POST", b.authURL, "/v1/ladder/party", b.authToken, map[string]string{"game_id": q.GameID, "mode": q.Mode}, &party)
				res.PartyCode = party.Code
			}
		case "ladder_queue":
			b.leave()
			var account sessionResult
			if q.GuestMode {
				account, e = b.useGuest(q.Auth, q.GuestToken)
				if e == nil && !account.Local {
					e = errors.New("ranked matchmaking requires a registered account")
				}
			} else {
				account, e = b.restoreAccount(q.Auth)
			}
			if e == nil && account.ProfileRequired {
				e = errors.New("choose an Arena player name first")
			}
			if e == nil {
				var response struct {
					Status       string   `json:"status"`
					PartyMembers []string `json:"party_members"`
					PartySize    int      `json:"party_size"`
					PartyReady   bool     `json:"party_ready"`
				}
				e = b.request("POST", b.authURL, "/v1/ladder/queue", b.authToken, map[string]any{"game_id": q.GameID, "mode": q.Mode, "party_code": q.PartyCode, "race": q.Race, "map_ids": q.MapIDs, "content_profile": q.ContentProfile, "simulation_id": q.SimulationID}, &response)
				if e == nil {
					b.rankedSearching = true
					b.rankedRequest = q
					res.QueueStatus = response.Status
					res.PartyMembers, res.PartySize, res.PartyReady = response.PartyMembers, response.PartySize, response.PartyReady
				}
			}
		case "ladder_poll":
			if !b.rankedSearching {
				e = errors.New("no ranked search is active")
				break
			}
			var response struct {
				Status       string           `json:"status"`
				PartyMembers []string         `json:"party_members"`
				PartySize    int              `json:"party_size"`
				PartyReady   bool             `json:"party_ready"`
				Assignment   ladderAssignment `json:"assignment"`
			}
			e = b.request("GET", b.authURL, "/v1/ladder/queue", b.authToken, nil, &response)
			if e == nil {
				res.QueueStatus = response.Status
				res.PartyMembers, res.PartySize, res.PartyReady = response.PartyMembers, response.PartySize, response.PartyReady
			}
			if e == nil && response.Status == "matched" {
				if response.Assignment.GameID != b.rankedRequest.GameID || !trustedURL(response.Assignment.URL) {
					e = errors.New("invalid ranked server assignment")
					break
				}
				join := b.rankedRequest
				join.Server = response.Assignment.URL
				e = b.join(join, true)
				if e == nil {
					b.rankedSearching = false
					res.QueueStatus = "joined"
				}
			}
			if e == nil && response.Status == "idle" {
				b.rankedSearching = false
			}
		case "ladder_cancel":
			if b.rankedSearching {
				e = b.request("DELETE", b.authURL, "/v1/ladder/queue", b.authToken, nil, nil)
				if e == nil {
					b.rankedSearching = false
					res.QueueStatus = "idle"
				}
			}
		case "ladder_info":
			game, gameErr := canonicalGame(q.GameID)
			mode, _, modeOK := ladderMode(q.Mode)
			auth, authErr := validEndpoint(q.Auth)
			if gameErr != nil || !modeOK || authErr != nil || !trustedURL(auth) {
				e = errors.New("invalid ladder service")
				break
			}
			e = b.request("GET", auth, "/v1/ladder?game_id="+game+"&mode="+mode+"&map_id="+url.QueryEscape(q.MapID), "", nil, &res.Ladder)
			if e == nil && b.authURL == auth && b.authToken != "" {
				var rating json.RawMessage
				if b.request("GET", auth, "/v1/ladder/me?game_id="+game+"&mode="+mode+"&map_id="+url.QueryEscape(q.MapID), b.authToken, nil, &rating) == nil {
					res.Rating = rating
					res.RatingAvailable = true
				}
			}
		case "poll":
			if b.replay != nil {
				res.State, e = b.replay.state()
			} else {

				res.State, e = b.pollState()
				if e == nil {
					var session struct {
						Seat int `json:"seat"`
					}
					if json.Unmarshal(res.State, &session) == nil {
						b.slot = session.Seat
					}
				}
			}
		case "host_map":
			e = b.publishMap(q.Data)
		case "commands":
			res.CommandID, res.Queued, e = b.sendCommands(q.Data)
		case "player", "settings", "role", "start", "chat":
			if b.replay != nil {
				e = errors.New("replays are read-only")
				break
			}
			method := "POST"
			if q.Op == "player" || q.Op == "settings" || q.Op == "role" {
				method = "PATCH"
			}
			e = b.request(method, b.server, "/v1/"+q.Op, b.matchToken, q.Data, nil)
		default:
			e = errors.New("unknown operation")
		}
		if e == nil && q.Op == "poll" && b.replay == nil {
			res.OrderAcks = b.collectCommandAcks(res.State)
		}

		res.MapsReceived = b.receivedMaps
		b.receivedMaps = nil
		res.OK = e == nil
		res.Slot = b.slot
		if e != nil {
			res.Error = e.Error()
		}
		if e = enc.Encode(res); e != nil {
			return e
		}
	}
	return scan.Err()
}
