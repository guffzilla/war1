# Local Arena server

Current assessment: **2026-11-25**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for implementation status, current failures and verification limits. Dated sections below retain their original scope.

When Arena starts without an explicit `WRA_AUTH_URL`, it starts or reuses a local test server. Choose **Play Demo** and enter a name. On this local server the name identifies a persistent **local test profile**: the same name restores the same profile after the app or server restarts. No password or external sign-in is required. Anyone with access to this computer can use the same name, so these profiles are for local testing only.

Open **Shared Chat** on the Arena launcher to use the local room. Bios, friend requests, friendships, ignores and up to 512 recent room messages/whispers are stored locally. Open the app twice and select two different demo names to test interactions. Presence and whispers operate between users currently in the room. The separate **Social Test** launcher still supplies simulated players in its own temporary service; the normal local server contains no placeholder accounts.

Local account, social and ladder data are saved as JSON files in `LocalServer` beneath the Warcraft Arena user preferences folder. On Windows this is `%APPDATA%\wcarena\Warcraft Arena\LocalServer`. The folder also contains a service key and a cached service executable. Back up the JSON files if the test data matters.

The background service stays running after the launcher closes so multiple Arena windows can share it. On Windows, run `stop-local-server.ps1` from the project to stop the verified local process; the next normal Arena launch starts it again. For a public/hosted service, set `WRA_AUTH_URL` and `WRA_SERVER_URL` before launching; an explicit auth URL prevents the automatic local service from replacing that configuration.

The local database files are a JSON-backed development store, not a production database. Public deployment, external users and multi-machine network access require separately configured services and authentication.

## Two clients on one Windows PC

Double-click **Warcraft Arena - Two Clients.bat** on the desktop, or
**Launch Local Multiplayer.bat** in this project. It starts/reuses the ordinary
persistent local server and opens two labeled, windowed Arena clients side by side.
The first automatically uses **Player One**, the second **Player Two**; both are
real local test profiles. No Google/Discord login or public hosting is needed.

1. Open Warcraft I in both windows.
2. Open **Multiplayer > Server** in both. Choose **Create Game** in one window; select the created game and **Join Game** in the other.
3. Configure a map and opposing teams, mark both players ready, then start as host.
4. Click a window or use Alt+Tab to control that player. One keyboard/mouse controls
   one client at a time. Both clients connect to the local game server.

Each instance has its own saved demo name and reconnect credentials in
`%APPDATA%\wcarena\Warcraft Arena\Clients\1` or `Clients\2`. Installed game
content and custom maps are shared; the normal launcher's profile is untouched.
Other game preferences remain shared, so avoid editing options simultaneously.
Local client launches force loopback service selection and start Warcraft I
windowed without mouse capture. Ordinary launches retain their existing behavior.
Close both clients before using the launcher again. Closing clients leaves the
local service running, as with a normal launch. No firewall/router changes needed.

Developers can launch a single test instance with
`"Warcraft Arena.exe" --local-client=1` (or `2`). Run
`powershell -NoProfile -ExecutionPolicy Bypass -File .\start-local-multiplayer.ps1 -CheckOnly`
to check the local backend without opening windows.

## Server game browser, 2026-11-06

Warcraft I use **Local LAN**, **Direct Connect**, and **Server** as their connection
choices. **Server** opens the player game browser directly, with **Create Game**,
**Join Game**, **Observe Game**, and **Refresh**. The Arena launcher supplies the
account or local/demo identity. There is no separate Join Local Server, Join US
East, or per-game provider sign-in screen. Missing authentication produces an
instruction to sign in or choose Play Demo on the launcher.

Create Game claims an available account-enabled casual gateway and makes the
creator host. Its name is based on the authenticated player. Concurrent creators
cannot claim the same room or take over an existing game. Empty gateway capacity
is hidden from the browser, which refreshes automatically. Observing uses the same
account and enters the selected game directly. LAN hosting and manual addresses
remain in their corresponding modes.

Real local-helper checks pass for Warcraft I: create, host assignment, game-list
publication, direct authenticated join, and two separate player seats. Go tests
also cover independent room creation, capacity errors, and atomic concurrent
claims. The local database is preserved across the service refresh.

Account and social database checksums are unchanged. The ladder database checksum
changed during startup map-catalog registration; its current contents have 174
map entries, zero standings and zero matches. The files were retained and were
not reset. This is not a byte-for-byte preservation result for the ladder file.
Local evidence: `analysis/wall-construction-local-refresh.json` and the before/
after checksum reports alongside it (ignored local output).

## Ground coordinate Move refresh, 2026-11-08

The refresh evidence is `analysis/point-local-refresh.json`, with before/after
account/social/ladder checksums in the ignored `analysis/point-local-db-*.json`.
No account or record reset is part of this update. Public hosting is still deferred.

## Tanker reservation/checkpoint refresh, 2026-11-13

Initial pre-commit combinations, repeated commands and parent loss during holds,
remembered source policy after interruption, other movers, full AI/death/list
behavior, command-card visuals and complete audiovisual sessions remain open.

Remembered source policy after interrupted trips, parent loss during holds,
broader blocked-wait replacements, idle ship fidget presentation, other movers,
full AI/death/list behavior and complete mission/audiovisual sessions remain open.

Stop/Move now cancel the job while retaining a surviving remembered oil source;
later Return resumes collection. Nearby oil commands still commit before entry.
Targets lost during an exit hold remain queued through commit and are validated
at the following checkpoint. Pending held saves accept the lost target. Internal
exit reissue clears its sound byte. Save remains 25; simulation revision is 42.

PROJECT_STATUS.md records capture/supplied-state limits. Source loss before
reissued Return, death during contained work, depletion, broader blocked-wait
replacements, idle ship presentation, other movers, full AI/death/list behavior
and mission/audiovisual acceptance remain open. Older discarded source references
cannot be recovered from cargo alone. Public deployment remains deferred.

PROJECT_STATUS.md records captures, supplied state and exclusions. Multi-source
last-load interactions, larger simultaneous queues, full AI/death/list behavior,
other movers, idle presentation and mission/audiovisual acceptance remain open.
Restart open clients. Public deployment remains deferred.

See [PROJECT_STATUS.md](PROJECT_STATUS.md) and
[maintenance/README.md](maintenance/README.md) for exact capture limits and
evidence. Ground reservation/interruption scheduling, full shared random-stream
consumers/mixer behavior, repair/follow, interacting resource/death/AI lifecycles
and complete original sessions remain open. Public deployment remains deferred.

[PROJECT_STATUS.md](PROJECT_STATUS.md) and
[maintenance/README.md](maintenance/README.md) record capture limits and evidence.
Arrival and upstream worker sound are supplied; playback/render/warnings are
captured. Ground reservation/approach and broader replacement scheduling,
aggressor/owner/AI interactions, resource-source memory across repair orders,
actual warning/audio presentation, noncombat follow and full original sessions remain open.
