package main

import (
	"errors"
	"time"
)

// These simulated accounts never receive credentials and are only registered
// when the authentication service is explicitly started on loopback in test mode.
func (a *authService) addSocialTestPlayers() error {
	if a.social == nil {
		return errors.New("social service is unavailable")
	}
	a.social.fixtures = map[string]bool{}
	a.social.fixtureRequests = map[string]bool{}
	for _, entry := range []struct{ id, name, bio string }{
		{"fixture:scout", "test_scout", "Simulated player for testing friend requests, profiles and chat."},
		{"fixture:archer", "test_archer", "Simulated Warcraft I player. My stats are sample data."},
		{"fixture:mage", "test_mage", "Simulated Warcraft II player. Whisper me to test a reply."},
	} {
		if _, exists := a.socialUser(entry.name); exists {
			return errors.New("a social test-player name is already in use")
		}
		a.users[entry.id] = account{ID: entry.id, Name: entry.name, Test: true}
		a.social.fixtures[entry.id] = true
		a.social.guest[entry.id] = true
		p := a.social.profile(entry.id)
		p.Bio = entry.bio
		a.social.data.Profiles[entry.id] = p
	}
	a.social.sequence++
	a.social.messages = append(a.social.messages, socialMessage{Sequence: a.social.sequence, From: "test_scout", Text: "Welcome! These are simulated test players. Whisper us to try chat.", At: time.Now().UTC(), Test: true, fromID: "fixture:scout"})
	return nil
}

func sampleSocialRecords(id string) []socialRecord {
	base := 1650
	if id == "fixture:archer" {
		base = 1840
	} else if id == "fixture:mage" {
		base = 2050
	}
	var records []socialRecord
	for g, game := range []string{gameWarcraft1, gameWarcraft2} {
		for i, mode := range []string{"1v1", "2v2", "3v3", "4v4", "ffa"} {
			mmr := base + g*70 - i*55
			wins, losses := 12+i*2, 8+i
			standing := ladderStanding{MMR: mmr, Games: wins + losses}
			league, tier := ladderLeague(standing)
			records = append(records, socialRecord{Game: game, Mode: mode, MMR: mmr, League: league, Tier: tier, Wins: wins, Losses: losses, Games: wins + losses, Rank: 20 + i*7 + g*4})
		}
	}
	return records
}
