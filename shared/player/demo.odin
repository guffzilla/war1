package player

// Process-local selection shared by the launcher and both embedded games.
// This name is not an account credential or proof of identity.
Demo_Active: bool
Demo_Name: string
// The short-lived capability is passed to each embedded game's helper only
// over its private pipe; it is never saved or placed in command arguments.
Demo_Token: string
// Set by the launcher when a profile match-history replay is selected.
// The game-specific multiplayer menu consumes these values to open playback.
Replay_Path: string
Replay_Game: string
