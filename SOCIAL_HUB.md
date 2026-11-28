# Warcraft Arena shared chat

Current assessment: **2026-11-05**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for implementation status, current failures and verification limits. Dated sections below retain their original scope.

Sign in on the Arena launcher and choose **Shared Chat**. This room is shared across Warcraft I and Warcraft II accounts. Choose **#general**, **#warcraft-i** or **#warcraft-ii** from the channel list; these are separate public conversations. Right-click a member or a message author to view their profile, open a direct message, add them as a friend, or ignore them. Direct messages appear as private channels in the sidebar. The member panel keeps room members, friends, requests and ignored players available. **My Profile** opens your cross-game ladder records and bio editor.

Players may also choose **Play Demo**, enter a name and use shared chat and hosted games without an external sign-in. On the public-style service, demo names are marked `[demo]` and use a `guest_` prefix; unsupported characters become underscores and a short suffix is added if needed to avoid collisions. The service issues an eight-hour temporary session. Public-style demo social data and sessions do not survive service restart or sign-out, and those demo players cannot enter ranked matchmaking. The automatic local test server instead keeps name-based local profiles and local ranked records; see [LOCAL_SERVER.md](LOCAL_SERVER.md). LAN and direct-connect play use the chosen local name.

Friend requests require acceptance. Ignoring a player removes the friendship and pending requests, hides their room messages and presence, and prevents whispers and profile access in both directions. Profiles show a compact record table for every mode in each game, the latest 20 ranked matches, and a tournament history tab. Tournament entries show the player's team, seed, record and result; gold, silver and bronze cup icons mark first, second and third place where the format determines that placement. Selecting an event loads its bracket and match results. A **Replay** action can open a matching local recording or download an available completed hosted recording using a scoped ticket, then launch the correct game's playback. The gateway must remain reachable and retain the finalized file; see [REPLAYS.md](REPLAYS.md).

Moderators can review submitted reports, remove a reported chat message, apply a 10-minute chat timeout or suspend chat access for 24 hours. These actions are enforced by the authentication service and written to its moderation audit log. For the public service, configure trusted account IDs in the server's `WRA_MODERATOR_IDS` environment variable before starting it. Local testing can use the demo name **Arena Mod**; local profiles are unauthenticated and only safe for loopback testing.

The authentication service stores bios, friendships, requests and ignores in the adjacent `.social.json` file. Back it up alongside the account and ladder databases. On the public-style service, room presence and the most recent 512 messages are held in memory. The automatic local test server also saves up to 512 messages across restarts; see [LOCAL_SERVER.md](LOCAL_SERVER.md). Whispers can be sent only while the recipient is in the shared room. The room shows at most 256 players, with the total displayed when more are present. Presence indicates membership in the room rather than whether someone is playing a match.

The room is currently accessed from the launcher; it is not an in-match overlay. Running it publicly requires deploying the updated authentication service and configuring the existing account/OAuth service. Client, service, OAuth and cross-platform behavior still need testing against the actual deployment.

## Local placeholder players

On Windows, run `Launch Social Test.bat` from the project, or the **Warcraft Arena - Social Test** batch file on the desktop. Choose **Play Demo**, enter a name, wait for the online demo session, and open **Shared Chat**. Three simulated `[test]` players appear with sample profiles and ranks. Whisper one for an automatic reply; one sends an initial friend request. Friend, ignore and unignore controls work against them during that test session.

The launcher starts an isolated loopback-only authentication service with a fresh temporary database, then stops it when the game exits. The real account database, production room and leaderboard are not populated with fake players. This mode is for testing the social room; it does not start a hosted game server. Developers can alternatively run the authentication service with `-social-test-players` on a loopback listener. The option refuses public listeners.

## Current verification limits

Service/helper social and fixture checks pass. The opt-in local restart test
currently expects a private whisper in the default general room, contrary to the
channel-filtered API, and fails that assertion. The observed friend list and bio
survive the restart; private history must be rechecked through `channel=dm&peer=...`.
This is recorded in [AUDIT.md](AUDIT.md), not presented as a green persistence
suite. Production provider, moderation and multi-machine acceptance remain open.
