package main

// Browser authorization terminates here. Only our own short-lived sessions and
// one-use match tickets reach the desktop; provider tokens are never persisted.
import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"
)

type identityProvider struct{ ClientID, Secret, Authorize, Token, UserInfo, Scope string }
type browserFlow struct {
	State, Provider, Challenge, ProviderVerifier, LinkUser, User, Error string
	Cookie                                                              [32]byte
	LinkSession                                                         [32]byte
	Expires                                                             time.Time
	Opened, Processing, Done                                            bool
}

func challenge(verifier string) string {
	sum := sha256.Sum256([]byte(verifier))
	return base64.RawURLEncoding.EncodeToString(sum[:])
}
func (a *authService) configureIdentity() error {
	a.publicURL = strings.TrimRight(os.Getenv("WRA_AUTH_PUBLIC_URL"), "/")
	a.providers = map[string]identityProvider{}
	for _, name := range []string{"google", "discord"} {
		prefix := "WRA_" + strings.ToUpper(name)
		id, secret := os.Getenv(prefix+"_CLIENT_ID"), os.Getenv(prefix+"_CLIENT_SECRET")
		if id == "" && secret == "" {
			continue
		}
		if id == "" || secret == "" {
			return errors.New(prefix + "_CLIENT_ID and _CLIENT_SECRET must both be set")
		}
		if _, err := validEndpoint(a.publicURL); err != nil || !trustedURL(a.publicURL) {
			return errors.New("set WRA_AUTH_PUBLIC_URL to the public HTTPS auth origin (loopback HTTP is allowed for development)")
		}
		p := identityProvider{ClientID: id, Secret: secret}
		if name == "google" {
			p.Authorize = "https://accounts.google.com/o/oauth2/v2/auth"
			p.Token = "https://oauth2.googleapis.com/token"
			p.UserInfo = "https://openidconnect.googleapis.com/v1/userinfo"
			p.Scope = "openid"
		} else {
			p.Authorize = "https://discord.com/oauth2/authorize"
			p.Token = "https://discord.com/api/oauth2/token"
			p.UserInfo = "https://discord.com/api/v10/users/@me"
			p.Scope = "identify"
		}
		a.providers[name] = p
	}
	return nil
}

func (a *authService) browserStart(w http.ResponseWriter, r *http.Request) {
	if !a.limit.allow("browser:"+remoteIP(r), 20, time.Minute) {
		problem(w, 429, "Too many sign-in attempts. Try again shortly.")
		return
	}
	var in struct {
		Provider  string `json:"provider"`
		Challenge string `json:"challenge"`
		Link      bool   `json:"link"`
	}
	if !body(w, r, &in) {
		return
	}
	if _, ok := a.providers[in.Provider]; !ok {
		problem(w, 503, "This sign-in provider has not been configured on the server yet.")
		return
	}
	decoded, err := base64.RawURLEncoding.DecodeString(in.Challenge)
	if err != nil || len(decoded) != 32 {
		problem(w, 400, "invalid sign-in challenge")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	a.prune()
	linkUser := ""
	if in.Link {
		s, ok := a.sessions[digest(bearer(r))]
		if !ok {
			problem(w, 401, "sign in before linking an account")
			return
		}
		if a.users[s.User].Guest || a.users[s.User].Local {
			problem(w, 403, "demo sessions cannot link provider accounts")
			return
		}
		linkUser = s.User
	}
	if len(a.flows) >= 2048 {
		problem(w, 503, "Sign-in is busy. Try again shortly.")
		return
	}
	flowKey, state := token(), token()
	f := &browserFlow{State: state, Provider: in.Provider, Challenge: in.Challenge, ProviderVerifier: token(), LinkUser: linkUser, Expires: time.Now().Add(5 * time.Minute)}
	if in.Link {
		f.LinkSession = digest(bearer(r))
	}
	a.flows[digest(flowKey)] = f
	a.states[digest(state)] = f
	reply(w, 200, map[string]any{"flow": flowKey, "authorize_url": a.publicURL + "/v1/browser/authorize?state=" + url.QueryEscape(state), "expires_in": 300})
}

func browserPage(w http.ResponseWriter, success bool) {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Referrer-Policy", "no-referrer")
	w.Header().Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
	message := "Sign-in could not be completed. Return to War1Arena and try again."
	if success {
		message = "Sign-in complete. Return to War1Arena to continue. You can close this tab."
	}
	_, _ = io.WriteString(w, `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>War1Arena sign-in</title><style>body{margin:0;background:#0b111c;color:#e9dfc9;font:18px system-ui;display:grid;min-height:100vh;place-items:center}main{max-width:440px;margin:24px;padding:40px;border:1px solid #786849;background:#111c2b}h1{font-size:28px}p{line-height:1.6;color:#bdc7d5}</style><main><h1>War1Arena</h1><p>`+message+`</p></main></html>`)
}
func cookieName(state string) string { return "wra_signin_" + state[:12] }
func (a *authService) browserAuthorize(w http.ResponseWriter, r *http.Request) {
	state := r.URL.Query().Get("state")
	a.mu.Lock()
	a.prune()
	f, ok := a.states[digest(state)]
	if !ok || f.Processing || f.Done {
		a.mu.Unlock()
		browserPage(w, false)
		return
	}
	cookie := token()
	if f.Opened {
		old, err := r.Cookie(cookieName(f.State))
		if err != nil || digest(old.Value) != f.Cookie {
			a.mu.Unlock()
			browserPage(w, false)
			return
		}
		cookie = old.Value
	}
	f.Opened = true
	f.Cookie = digest(cookie)
	p := a.providers[f.Provider]
	query := url.Values{"client_id": {p.ClientID}, "redirect_uri": {a.publicURL + "/v1/browser/callback/" + f.Provider}, "response_type": {"code"}, "scope": {p.Scope}, "state": {f.State}}
	// Google supports PKCE on its confidential web flow. Discord's documented
	// web flow uses a server-held client secret; the desktop handoff has its own proof.
	if f.Provider == "google" {
		query.Set("code_challenge", challenge(f.ProviderVerifier))
		query.Set("code_challenge_method", "S256")
	}
	a.mu.Unlock()
	http.SetCookie(w, &http.Cookie{Name: cookieName(state), Value: cookie, Path: "/v1/browser/", HttpOnly: true, Secure: strings.HasPrefix(a.publicURL, "https://"), SameSite: http.SameSiteLaxMode, MaxAge: 300})
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Referrer-Policy", "no-referrer")
	http.Redirect(w, r, p.Authorize+"?"+query.Encode(), http.StatusFound)
}

func providerSubject(ctx context.Context, p identityProvider, provider, code, redirect, verifier string) (string, error) {
	client := &http.Client{Timeout: 20 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	form := url.Values{"client_id": {p.ClientID}, "client_secret": {p.Secret}, "code": {code}, "grant_type": {"authorization_code"}, "redirect_uri": {redirect}}
	if provider == "google" {
		form.Set("code_verifier", verifier)
	}
	req, err := http.NewRequestWithContext(ctx, "POST", p.Token, strings.NewReader(form.Encode()))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	res, err := client.Do(req)
	if err != nil {
		return "", err
	}
	var result struct {
		AccessToken string `json:"access_token"`
		TokenType   string `json:"token_type"`
	}
	err = json.NewDecoder(io.LimitReader(res.Body, 65536)).Decode(&result)
	res.Body.Close()
	if err != nil || res.StatusCode != 200 || result.AccessToken == "" || !strings.EqualFold(result.TokenType, "Bearer") {
		return "", errors.New("provider token exchange failed")
	}
	req, err = http.NewRequestWithContext(ctx, "GET", p.UserInfo, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("Authorization", "Bearer "+result.AccessToken)
	res, err = client.Do(req)
	if err != nil {
		return "", err
	}
	defer res.Body.Close()
	var identity struct {
		Subject string `json:"sub"`
		ID      string `json:"id"`
	}
	err = json.NewDecoder(io.LimitReader(res.Body, 65536)).Decode(&identity)
	subject := identity.Subject
	if provider == "discord" {
		subject = identity.ID
	}
	if err != nil || res.StatusCode != 200 || subject == "" || len(subject) > 256 {
		return "", errors.New("provider identity lookup failed")
	}
	return subject, nil
}

func (a *authService) browserCallback(w http.ResponseWriter, r *http.Request) {
	state := r.URL.Query().Get("state")
	provider := r.PathValue("provider")
	a.mu.Lock()
	a.prune()
	f, ok := a.states[digest(state)]
	if !ok || !f.Opened || f.Provider != provider || f.Processing || f.Done {
		a.mu.Unlock()
		browserPage(w, false)
		return
	}
	cookie, err := r.Cookie(cookieName(f.State))
	if err != nil || digest(cookie.Value) != f.Cookie {
		a.mu.Unlock()
		browserPage(w, false)
		return
	}
	f.Processing = true
	p := a.providers[provider]
	verifier := f.ProviderVerifier
	a.mu.Unlock()
	http.SetCookie(w, &http.Cookie{Name: cookieName(state), Value: "", Path: "/v1/browser/", MaxAge: -1, HttpOnly: true, Secure: strings.HasPrefix(a.publicURL, "https://"), SameSite: http.SameSiteLaxMode})
	code := r.URL.Query().Get("code")
	subject := ""
	if r.URL.Query().Get("error") != "" || code == "" || len(code) > 4096 {
		err = errors.New("Sign-in was cancelled. Please try again.")
	} else {
		ctx, cancel := context.WithTimeout(r.Context(), 25*time.Second)
		defer cancel()
		subject, err = providerSubject(ctx, p, provider, code, a.publicURL+"/v1/browser/callback/"+provider, verifier)
		if err != nil {
			err = errors.New("The provider could not verify sign-in. Please try again.")
		}
	}
	a.mu.Lock()
	f.Done = true
	f.ProviderVerifier = ""
	if time.Now().After(f.Expires) {
		err = errors.New("Sign-in expired. Please try again.")
	}
	if f.LinkUser != "" {
		s, ok := a.sessions[f.LinkSession]
		if !ok || s.User != f.LinkUser || time.Now().After(s.Expires) {
			err = errors.New("Your session expired. Sign in again before linking.")
		}
	}
	if err == nil {
		f.User, err = a.resolveIdentity(provider, subject, f.LinkUser)
	}
	if err != nil {
		f.Error = err.Error()
	}
	a.mu.Unlock()
	browserPage(w, err == nil)
}

// Caller holds the account mutex. Match identities by provider + immutable
// subject, never email, provider display name, or the player's chosen name.
func (a *authService) resolveIdentity(provider, subject, linkUser string) (string, error) {
	for id, u := range a.users {
		if u.Identities[provider] == subject {
			if linkUser != "" && linkUser != id {
				return "", errors.New("This provider is already linked to another account.")
			}
			return id, nil
		}
	}
	if linkUser != "" {
		u, ok := a.users[linkUser]
		if !ok {
			return "", errors.New("Account no longer exists.")
		}
		if u.Identities[provider] != "" {
			return "", errors.New("A different identity from this provider is already linked.")
		}
		next := map[string]string{}
		for k, v := range u.Identities {
			next[k] = v
		}
		next[provider] = subject
		old := u
		u.Identities = next
		a.users[linkUser] = u
		if err := a.persist(); err != nil {
			a.users[linkUser] = old
			return "", errors.New("Account storage failed.")
		}
		return linkUser, nil
	}
	if len(a.users) >= 10000 {
		return "", errors.New("Account capacity reached.")
	}
	id := token()
	a.users[id] = account{ID: id, Identities: map[string]string{provider: subject}}
	if err := a.persist(); err != nil {
		delete(a.users, id)
		return "", errors.New("Account storage failed.")
	}
	return id, nil
}

func (a *authService) browserPoll(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Flow     string `json:"flow"`
		Verifier string `json:"verifier"`
	}
	if !body(w, r, &in) {
		return
	}
	if len(in.Verifier) < 43 || len(in.Verifier) > 128 {
		problem(w, 400, "invalid sign-in proof")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	a.prune()
	key := digest(in.Flow)
	f, ok := a.flows[key]
	if !ok || !equal(challenge(in.Verifier), f.Challenge) {
		problem(w, 401, "Sign-in expired. Please try again.")
		return
	}
	if !f.Done {
		reply(w, 200, map[string]string{"status": "pending"})
		return
	}
	delete(a.flows, key)
	delete(a.states, digest(f.State))
	if f.Error != "" {
		problem(w, 401, f.Error)
		return
	}
	if f.LinkUser != "" {
		s, ok := a.sessions[f.LinkSession]
		if !ok || s.User != f.LinkUser {
			problem(w, 401, "Your session expired. Sign in again.")
			return
		}
	}
	if len(a.sessions) >= 8192 {
		problem(w, 503, "Sign-in session capacity reached.")
		return
	}
	if len(a.devices) >= 8192 {
		problem(w, 503, "Device session capacity reached.")
		return
	}
	refresh := token()
	device := hashText(refresh)
	a.devices[device] = deviceGrant{User: f.User, Expires: time.Now().Add(30 * 24 * time.Hour)}
	if err := a.persistDevices(); err != nil {
		delete(a.devices, device)
		problem(w, 500, "Could not save device session.")
		return
	}
	raw := token()
	expires := time.Now().Add(8 * time.Hour)
	a.sessions[digest(raw)] = authSession{User: f.User, Expires: expires, Device: device}
	u := a.users[f.User]
	reply(w, 200, map[string]any{"status": "complete", "token": raw, "refresh_token": refresh, "user_id": u.ID, "username": u.Name, "profile_required": u.Name == "", "expires_at": expires})
}

func (a *authService) profile(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Name string `json:"name"`
	}
	if !body(w, r, &in) {
		return
	}
	in.Name = strings.ToLower(strings.TrimSpace(in.Name))
	if !validName(in.Name) {
		problem(w, 400, "Use 3-24 letters, digits or underscores for your player name.")
		return
	}
	if strings.HasPrefix(in.Name, "guest_") {
		problem(w, 400, "Names beginning with guest_ are reserved for demo sessions.")
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	a.prune()
	s, ok := a.sessions[digest(bearer(r))]
	if !ok {
		problem(w, 401, "sign in required")
		return
	}
	if a.users[s.User].Guest || a.users[s.User].Local {
		problem(w, 403, "demo names cannot be changed on the server")
		return
	}
	if !a.limit.allow("profile:"+s.User, 10, time.Minute) {
		problem(w, 429, "Too many name changes. Try again shortly.")
		return
	}
	for id, u := range a.users {
		if id != s.User && u.Name == in.Name {
			problem(w, 409, "That player name is taken. Choose another.")
			return
		}
	}
	old := a.users[s.User]
	u := old
	u.Name = in.Name
	a.users[s.User] = u
	if err := a.persist(); err != nil {
		a.users[s.User] = old
		problem(w, 500, "Could not save your player name.")
		return
	}
	reply(w, 200, map[string]string{"username": u.Name})
}
func (a *authService) identityRoutes(m *http.ServeMux) {
	m.HandleFunc("POST /v1/browser/start", a.browserStart)
	m.HandleFunc("GET /v1/browser/authorize", a.browserAuthorize)
	m.HandleFunc("GET /v1/browser/callback/{provider}", a.browserCallback)
	m.HandleFunc("POST /v1/browser/poll", a.browserPoll)
	m.HandleFunc("POST /v1/profile", a.profile)
}
