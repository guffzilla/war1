package main

import (
	"errors"
	"net/url"
	"time"
)

func (b *desktopBridge) browserLogin(q bridgeRequest) (bool, string, error) {
	auth, err := validEndpoint(q.Auth)
	if err != nil || !trustedURL(auth) {
		return false, "", errors.New("account service must use HTTPS or loopback HTTP")
	}
	if q.Server != "" {
		endpoint, e := validEndpoint(q.Server)
		if e != nil || !trustedURL(endpoint) {
			return false, "", errors.New("account games require HTTPS or loopback HTTP")
		}
	}
	verifier := token()
	var start struct {
		Flow string `json:"flow"`
		URL  string `json:"authorize_url"`
	}
	if err = b.request("POST", auth, "/v1/browser/start", "", map[string]string{"provider": q.Provider, "challenge": challenge(verifier)}, &start); err != nil {
		return false, "", err
	}
	// Never let a server response launch file:, executable paths, or a different
	// website. The authentication origin owns the browser redirect to the provider.
	origin, _ := url.Parse(auth)
	destination, e := url.Parse(start.URL)
	if e != nil || destination.Scheme != origin.Scheme || destination.Host != origin.Host || destination.User != nil || destination.Path != "/v1/browser/authorize" || destination.Fragment != "" || start.Flow == "" {
		return false, "", errors.New("invalid browser sign-in response")
	}
	if err = openBrowser(start.URL); err != nil {
		return false, "", errors.New("Could not open your browser. Check your default browser and try again.")
	}
	deadline := time.NewTimer(5 * time.Minute)
	defer deadline.Stop()
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-b.ctx.Done():
			return false, "", b.ctx.Err()
		case <-deadline.C:
			return false, "", errors.New("Sign-in timed out. Try again.")
		case <-ticker.C:
			var result struct {
				sessionResult
				Status string `json:"status"`
			}
			if err = b.request("POST", auth, "/v1/browser/poll", "", map[string]string{"flow": start.Flow, "verifier": verifier}, &result); err != nil {
				return false, "", err
			}
			if result.Status == "pending" {
				continue
			}
			if result.Status != "complete" || result.Token == "" {
				return false, "", errors.New("invalid sign-in completion")
			}
			b.authURL = auth
			b.remember(result.sessionResult)
			return result.ProfileRequired, result.Username, nil
		}
	}
}
