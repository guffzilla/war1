package main

import (
	"encoding/json"
	"errors"
	"net/http"
	"time"

	"github.com/zalando/go-keyring"
)

const credentialService = "Warcraft Arena"

type savedAccount struct {
	Access  string    `json:"access_token"`
	Refresh string    `json:"refresh_token"`
	Expires time.Time `json:"expires_at"`
}
type sessionResult struct {
	Token           string    `json:"token"`
	Refresh         string    `json:"refresh_token"`
	Expires         time.Time `json:"expires_at"`
	UserID          string    `json:"user_id"`
	Username        string    `json:"username"`
	ProfileRequired bool      `json:"profile_required"`
	Guest           bool      `json:"guest"`
	Local           bool      `json:"local"`
}

func (b *desktopBridge) useGuest(raw, credential string) (sessionResult, error) {
	var out sessionResult
	auth, err := validEndpoint(raw)
	if err != nil || !trustedURL(auth) || credential == "" {
		return out, errors.New("demo session unavailable")
	}
	if err = b.request("GET", auth, "/v1/me", credential, nil, &out); err != nil {
		return out, err
	}
	if !out.Guest || out.Username == "" {
		return out, errors.New("invalid demo session")
	}
	b.authURL = auth
	b.authToken = credential
	b.guestSession = true
	b.accountRefresh = ""
	b.accountExpires = out.Expires
	b.accountRemembered = false
	b.accountWarning = ""
	return out, nil
}

type httpProblem struct {
	status  int
	message string
}

func (e *httpProblem) Error() string   { return e.message }
func credentialKey(auth string) string { return "account/" + hashText(auth) }
func (b *desktopBridge) remember(result sessionResult) {
	b.authToken = result.Token
	b.guestSession = false
	b.accountRefresh = result.Refresh
	b.accountExpires = result.Expires
	data, _ := json.Marshal(savedAccount{result.Token, result.Refresh, result.Expires})
	b.accountRemembered = keyring.Set(credentialService, credentialKey(b.authURL), string(data)) == nil
	b.accountWarning = ""
	if !b.accountRemembered {
		b.accountWarning = "Secure storage unavailable. Signed in for this app session only."
	}
}
func (b *desktopBridge) restoreAccount(raw string) (sessionResult, error) {
	var out sessionResult
	auth, err := validEndpoint(raw)
	if err != nil || !trustedURL(auth) {
		return out, errors.New("account service must use HTTPS or loopback HTTP")
	}
	saved := savedAccount{}
	if b.authURL == auth && b.authToken != "" {
		saved = savedAccount{b.authToken, b.accountRefresh, b.accountExpires}
	} else {
		data, e := keyring.Get(credentialService, credentialKey(auth))
		if e != nil {
			return out, errors.New("sign in required")
		}
		if json.Unmarshal([]byte(data), &saved) != nil || saved.Refresh == "" {
			return out, errors.New("sign in required")
		}
		b.accountRemembered = true
	}
	// Reuse a still-valid access session between both game helpers. This avoids
	// consuming device grants or issuing an access token for every lobby visit.
	if saved.Access != "" && time.Until(saved.Expires) > time.Minute {
		if err = b.request("GET", auth, "/v1/me", saved.Access, nil, &out); err == nil {
			out.Token = saved.Access
			out.Refresh = saved.Refresh
			out.Expires = saved.Expires
			out.ProfileRequired = out.Username == ""
			b.authURL = auth
			b.authToken = saved.Access
			b.guestSession = false
			b.accountRefresh = saved.Refresh
			b.accountExpires = saved.Expires
			return out, nil
		} else {
			var p *httpProblem
			if !errors.As(err, &p) || p.status != http.StatusUnauthorized {
				return out, err
			}
		}
	}
	err = b.request("POST", auth, "/v1/sessions/refresh", "", map[string]string{"refresh_token": saved.Refresh}, &out)
	if err != nil {
		var p *httpProblem
		if errors.As(err, &p) && p.status == http.StatusUnauthorized {
			_ = keyring.Delete(credentialService, credentialKey(auth))
			b.authToken = ""
			b.accountRefresh = ""
			b.accountRemembered = false
		}
		return out, err
	}
	if out.Token == "" {
		return out, errors.New("invalid session response")
	}
	out.Refresh = saved.Refresh
	b.authURL = auth
	b.remember(out)
	return out, nil
}
func (b *desktopBridge) signOut(raw string) error {
	auth, err := validEndpoint(raw)
	if err != nil || !trustedURL(auth) {
		return errors.New("invalid account service")
	}
	refresh := ""
	if b.authURL == auth {
		refresh = b.accountRefresh
	}
	if refresh == "" {
		if data, e := keyring.Get(credentialService, credentialKey(auth)); e == nil {
			var s savedAccount
			_ = json.Unmarshal([]byte(data), &s)
			refresh = s.Refresh
		}
	}
	credential := refresh
	if credential == "" {
		if b.authURL == auth {
			credential = b.authToken
		}
	}
	// Do not claim server revocation succeeded during an outage.
	if credential != "" {
		if err = b.request("POST", auth, "/v1/logout", credential, nil, nil); err != nil {
			return err
		}
	}
	err = keyring.Delete(credentialService, credentialKey(auth))
	if err != nil && !errors.Is(err, keyring.ErrNotFound) && b.accountRemembered {
		return errors.New("Could not remove the saved account from secure storage.")
	}
	b.authToken = ""
	b.accountRefresh = ""
	b.accountRemembered = false
	b.accountWarning = ""
	return nil
}
func (b *desktopBridge) accountReply(res *bridgeReply, result sessionResult) {
	res.SignedIn = b.authToken != ""
	res.Username = result.Username
	res.UserID = result.UserID
	res.ProfileRequired = result.ProfileRequired
	res.Remembered = b.accountRemembered
	res.Warning = b.accountWarning
	res.Guest = result.Guest
	res.Local = result.Local
}
