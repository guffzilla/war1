package main

import "errors"

const hostedClaimConflict = "This game was just created by another player. Refresh and try again."

// Idle gateways are server capacity, not player-created games. Keep them out of
// the browser, but allow Create Game to claim one atomically at its join handler.
func (b *desktopBridge) browseHosted(q bridgeRequest, includeIdle bool) ([]discoveredServer, error) {
	endpoint, err := validEndpoint(q.Server)
	if err != nil {
		return nil, err
	}
	game, err := canonicalGame(q.GameID)
	if err != nil {
		return nil, err
	}
	if !trustedURL(endpoint) {
		return nil, errors.New("game directory must use HTTPS or loopback HTTP")
	}
	var result struct {
		Games []discoveredServer `json:"games"`
	}
	if err = b.request("GET", endpoint, "/v1/games?game_id="+game, "", nil, &result); err != nil {
		return nil, err
	}
	entries := make([]discoveredServer, 0)
	for _, entry := range result.Games {
		if entry.GameID != game || entry.Protocol != protocol || entry.Ranked {
			continue
		}
		if entry.URL == "" {
			entry.URL = endpoint
		}
		target, e := validEndpoint(entry.URL)
		if e != nil || entry.Accounts && !trustedURL(target) {
			continue
		}
		if !includeIdle && entry.Accounts && entry.Status == "hosted" && entry.Players == 0 && entry.Observers == 0 {
			continue
		}
		entry.URL = target
		entries = append(entries, entry)
		if len(entries) >= 16 {
			break
		}
	}
	b.markRejoinable(entries, game)
	return entries, nil
}

func (b *desktopBridge) createHosted(q bridgeRequest) error {
	var session sessionResult
	var err error
	if q.GuestMode {
		session, err = b.useGuest(q.Auth, q.GuestToken)
	} else {
		session, err = b.restoreAccount(q.Auth)
	}
	if err != nil {
		return errors.New("Sign in or choose Play Demo on the Arena launcher before creating a game.")
	}
	if session.ProfileRequired {
		return errors.New("Choose your player name on the Arena launcher first.")
	}
	entries, err := b.browseHosted(q, true)
	if err != nil {
		return err
	}
	for _, entry := range entries {
		if !entry.Accounts || entry.Status != "hosted" || entry.Players != 0 || entry.Observers != 0 || !entry.CanJoin {
			continue
		}
		request := q
		request.Server = entry.URL
		request.Role = "player"
		request.Create = true
		err = b.join(request, true)
		if err == nil {
			return nil
		}
		var problem *httpProblem
		if !errors.As(err, &problem) || problem.status != 409 || problem.message != hostedClaimConflict {
			return err
		}
	}
	return errors.New("All game rooms are occupied. Join an existing game or try Create Game again later.")
}
