# Ranked ladder

Current assessment: **2026-11-05**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for implementation status, current failures and verification limits. Dated sections below retain their original scope.

This is an Arena rating system inspired by StarCraft's ladder, not Blizzard's unpublished rating algorithm. Players start at 1000 MMR and play five placement matches in each ladder. An Elo-style calculation uses K=40 for the first ten games, K=28 through game thirty, and K=20 afterward. Bronze through Grandmaster and divisions 3 through 1 use fixed Arena MMR thresholds. Matchmaking initially accepts a 100-point difference, widening by 2 points per second to 600, subject to every player's range. Team scores compare players with opposing players. In free-for-all, pairwise scores follow the server's elimination order; eliminations in the same simulation tick tie. Only completed, server-assigned ranked games affect MMR. LAN, direct-connect and hosted casual games are unranked.

Leaving an active ranked match surrenders that player's forces, and the match continues. In team modes a surrendering player receives a loss even if their remaining teammates win. In free-for-all, a surrender counts as elimination at that point. A lost connection can reclaim its reserved seat within 45 seconds using the same account: launch the same game and mode and start a ranked search again. When the grace period expires, the server surrenders that player. Matches cancelled before startup or interrupted by a server failure are void.

## Running the services

Build the launcher/worker and service using `build-arena.ps1` and `build-servers.ps1`. Update the authentication service, every ranked gateway, and client helpers together: the expanded matchmaking protocol is not compatible with an older service. Configure the authentication service's OAuth providers and public URL as described in the existing server documentation. Run one authentication service and at least one dedicated ranked gateway for each game. For example, from the project directory, with the same `WRA_AUTH_SERVICE_KEY` on all three services:

These loopback URLs are for local development. For public service, configure reachable HTTPS URLs, OAuth callbacks and TLS/reverse proxies, provide each gateway with a unique stable server ID, and set `-AuthUrl` to the authentication service URL. Each ranked gateway hosts one match at a time; run additional gateways for concurrency. The server's installed game data and simulation version must match the players' clients. Players must be able to reach the gateway's advertised URL.

The account database's adjacent `.ladder.json` file stores ratings and match records; back up both files. Each gateway stores a pending-result outbox in `runtime` and retries results after restart. It voids interrupted matches for that gateway on recovery. Searches waiting for a match are in memory and must be restarted if authentication restarts. Keep the authentication database and gateway outboxes on persistent storage and restrict access to the service key.

## Map-specific ladders

Ranked results update two independent records: the existing overall ladder and
an individual map ladder. Both remain separate by game and by mode (1v1, 2v2,
3v3, 4v4, FFA). Each map starts at 1,000 MMR and uses the existing five-match
placement requirement, league tiers and Elo rules. Approved authoritative
results commit overall and map ratings in one transaction; duplicate or void
results cannot award a second map result.

The game worker identifies installed maps by SHA-256 content, not their display
name or their position in the catalog. A map revision creates a different map
ladder; renaming a file keeps its identity when its bytes are unchanged.
Warcraft I's generated templates identify the template and its terrain data.
Old match records without map identity retain their overall results and are not
assigned speculative map ratings.

The ranked gateway publishes its valid map pool and preview data to the auth
service. Matchmaking uses the chosen map's MMR, including when balancing
parties, and the gateway verifies the assigned map and starting seats before
launching. The end-game rating animation shows the map-specific rating change.

Player profiles include a Map Rankings tab. Match history also carries map
identity and map-specific rating changes. Existing overall ratings are retained;
per-map records build from newly recorded ranked matches.

## Catalog registration and map compatibility

Gateways register map pools and previews once using the service-authenticated
`POST /internal/ladder/catalog` endpoint. The ordinary two-second claim sends a
catalog hash rather than the full previews. Claims refresh the fifteen-minute
cache lease; expired/missing registrations return 409 and the gateway registers
again before its next claim, including after an authentication-service restart.

## Active-match leases

A ranked gateway renews its active match every two seconds through the signed
`POST /internal/ladder/heartbeat` endpoint. After ninety seconds without renewal,
the authentication service durably voids the match and releases all assigned
players. This runs in a five-second background sweep and before queue actions.
No MMR is awarded for an expired lease. A returning gateway stops an expired
simulation and retires a late result outbox using the authoritative void result.

After authentication restarts, persisted unfinished matches receive a fresh
ninety-second lease so surviving gateways can renew. A gateway restart still
uses the existing pending-match recovery path to void its interrupted match.
Update authentication, gateway, helper and client builds together. Ranked games
remain queue-only and do not advertise public spectator access.

## Match reservation retries and history

A gateway's claim returns its existing unfinished reservation instead of
allocating another match after an uncertain HTTP response. Reservations persist
the selected map index, army mode, seats and simulation identity; authentication
restart reconstructs the same assignment. A gateway with changed simulation
content cannot consume that old reservation. Players who forfeit a team match
see Loss in history even if their former team wins or draws, matching the
committed ladder result. Completed hosted matches can download their recording
from the Replay action as described in [REPLAYS.md](REPLAYS.md).
