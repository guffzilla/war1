# Authentication and authoritative match services

Current assessment: **2026-11-05**. See [project status](../PROJECT_STATUS.md) and [audit results](../AUDIT.md) for current implementation, failing checks and verification limits.

## Current implementation

Both engines use a game-identified authoritative gateway and an Odin worker,
with Server, Direct Connect, LAN, eight player seats, observers, map publishing,
reconnect and ranked result paths. Real worker checks cover both games; this is
not a build-only backend. Warcraft II still lacks some original controls and
simulation transitions. The two formerly failing opt-in local restart harnesses now pass.
See [AUDIT.md](../AUDIT.md) and the [multiplayer architecture](../MULTIPLAYER_ARCHITECTURE.md).

Gateways now record shareable `.wca1` / `.wca2` replay files. Both clients have
offline playback controls; see [replay files and controls](../REPLAYS.md).

The primary services share one Go binary (which also provides directory, local-server and map-audit operations):

- **Auth**: Google/Discord browser sign-in, automatic account creation, player names, eight-hour access sessions, remembered device sessions, logout, and one-use, server-bound join tickets that expire after 60 seconds.
- **Game gateway**: an eight-player lobby, settings, teams, readiness, chat, order admission and state delivery. A private **Odin worker** owns the match simulation. No player acts as the simulation host.

The service uses the Go standard library for HTTP/OAuth; desktop credential storage uses pinned `github.com/zalando/go-keyring` v0.2.6 and its platform dependencies. The provider verifies identity through a server-side authorization-code exchange; no provider password reaches the game or this service. Provider tokens are used once to retrieve the immutable identity and are not saved. Accounts store internal IDs, chosen game names, and provider subject IDs. Access-session and ticket lookup tables hold token hashes in memory. A separate `<accounts database>.devices.json` file persists hashed, revocable device credentials for up to 30 days. Restarting Auth invalidates access sessions but the remembered device can obtain a new one. Leaving a lobby no longer signs out of Arena. Explicit account sign-out revokes the device and its associated access sessions, then removes the local credential. Provider passwords and provider tokens are never stored.

The desktop **Multiplayer** menu now offers **Server**, **Direct Connect**, and **Local LAN**. These choices use the authoritative HTTP protocol, version 2, through the bundled `war1-network.exe` helper. The former TCP lockstep implementation remains in the source for native comparison tooling; these menu choices do not use client lockstep.

- **Server**: the client displays **US East**, **Continue with Google**, and **Continue with Discord**. The default browser opens and the game waits for completion; **Cancel**/Escape cancels the desktop wait. New players choose an available game name before entering the lobby. Tab/Enter can select a provider or submit the name. There are no password or separate signup fields. Planned default addresses are `https://auth.wcarena.com` and `https://us-east.wcarena.com`; `WRA_AUTH_URL` and `WRA_SERVER_URL` in the client's environment override these for development. Regional configuration is separate from Direct Connect and LAN targets. These defaults do not mean the domains/services have been deployed.
- **Direct Connect**: enter an HTTP(S) address and player name, then **Connect**. Account-protected servers direct the player to the Server option.
- **Local LAN**: **Refresh LAN Games**, click a discovered game, or choose **Host LAN Game**. Hosting creates a local authoritative gateway and Odin worker automatically; no account or external Auth service is required.

After joining, all three choices use the same eight-player lobby: choose faction/team, mark Ready, chat, and let the lobby host choose settings and start. Everyone/Allies chat is available during the match. The client renders filtered snapshots and submits intentions; it does not advance the gameplay simulation. Snapshots include terrain/fog, walls/roads, units/corpses, buildings, mines, projectiles, production/research counters, personal economy/food, score, and visibility-filtered basic combat sound events. Movement is interpolated between snapshots. This does not establish full presentation/audio parity.

The 2026-11-05 configured Go run passes both actual game-worker integrations,
including ranked modes/rejoin/forfeit, detached LAN lifetime, authored-map transfer
and hosted replay download. Live provider sign-in, real multi-machine desktop
matches, public WAN/load and full presentation/audio parity remain unverified.
The separately enabled local restart checks now pass; AUDIT.md retains their historical failures and corrections.

## Build

From the repository root, with Odin and Go 1.25 or later installed:

```powershell
.\build-arena.ps1
.\build-servers.ps1
```

Outputs:

- `dist/war1-service.exe`: Auth or Game gateway, chosen by its first argument.
- `war1arena.exe --server-worker`: standalone W1 compatibility worker.
- `Warcraft Arena.exe --server-worker --worker-game=warcraft1|warcraft2`:
  unified worker used by `start-server.ps1`; built separately by `build-arena.ps1`.
- `war1-network.exe`: windowless desktop networking helper, placed beside the game and included by `package.ps1`.

The worker runs without creating an SDL window, renderer, audio mixer or input loop. It currently shares the client executable and its linked SDL runtime DLL dependencies. Server deployment still needs those DLLs beside the worker, and the installed game simulation data (`maps`, `scripts`, `art/bgs`, and other simulation tables). Original game content is never included in Git. Extracting a smaller, independently linked worker executable remains future work.

The worker now validates the simulation subset of the embedded `remastered-content-v3` profile (`art`, `maps`, and `scripts`) before accepting work. Pass the operator's local installation via `-DataDir` / `--data-dir` or `WAR1ARENA_DATA`; the installation root, `x86`, and `x86/data` are accepted. It never opens a folder picker or reads the desktop's saved installation path. Auth does not distribute installed game content. A game gateway can transfer
selected maps and finalized replay data; it does not provide installed graphics,
audio or the rest of the game installation.

Protocol 2 adds a startup worker probe (`info`) before the gateway listens or advertises on LAN. Missing/incompatible server content now fails service startup instead of failing only after players ready up. Worker replies, `/health` and lobby state include `content_profile` and `simulation_id`. The latter is the canonical fingerprint of the simulation manifest described in [content/README.md](../content/README.md). Match startup checks the newly spawned worker against the probed identity too. Ship/update the desktop, helper, gateway and worker together; protocol 1 builds cannot join.

As updated on 2026-11-06, the W2 worker seeds its identity with
`warcraft2-arena-simulation-12`, then hashes its installed/generated simulation
inputs. Older revision-3/9/11 notes are historical. Desktop clients and authoritative
workers must be rebuilt and updated together when those rules change.

This is a compatibility check, not entitlement verification. The server operator's use of original content, the recovered executable tables compiled into the worker, and public multiplayer hosting require their own provenance/permission review. See [SOURCE-PROVENANCE.md](../SOURCE-PROVENANCE.md). No ownership API or publisher authorization has been established by this implementation.

## Offline / direct connect

One local gateway, no accounts or Auth service:

```powershell
.\start-server.ps1 -Mode LAN
```

This defaults to `http://127.0.0.1:4283`. Enter that URL in **Multiplayer > Direct Connect** for a local client. **Local LAN > Host LAN Game** performs local hosting automatically. To expose a standalone offline LAN game and enable discovery, substitute the host's actual LAN IP:

```powershell
.\start-server.ps1 -Mode LAN -Listen '0.0.0.0:4283' `
  -Discovery '0.0.0.0:4284' -Advertise 'http://192.168.1.50:4283'
```

The launcher enables plaintext HTTP only for offline LAN mode. It carries local match session tokens. The UDP discovery protocol accepts `WAR1ARENA_DISCOVER_1` on port 4284 and returns bounded JSON containing `server`, `name`, `url`, `protocol`, and `accounts_required`. **Local LAN** broadcasts that query, validates replies, and lists discovered games. Replies use an address reachable on the requesting client's interface.

## Authenticated online service

The launcher generates a local random service secret at `runtime/auth-service.key` when none is configured, then shares it between local Auth and Online instances. For services on separate machines, set `WRA_AUTH_SERVICE_KEY` to the same randomly generated secret of at least 32 characters in both service environments. It authenticates Game to Auth and must not be shipped to clients or committed. `runtime/` is ignored by Git.

### Google and Discord setup

The planned origins are `https://auth.wcarena.com` (Auth) and `https://us-east.wcarena.com` (Game). Configure DNS, HTTPS and the service/reverse-proxy routing before using them. The browser callback must reach the same Auth process that started the flow.

1. Register a Google OAuth **Web application** client: our backend handles the provider callback, rather than the desktop executable. Register this exact redirect URI:
   `https://auth.wcarena.com/v1/browser/callback/google`
2. Register a Discord developer application and add this exact OAuth2 redirect URI:
   `https://auth.wcarena.com/v1/browser/callback/discord`
3. Copy `server/oauth.example.json` to ignored `runtime/auth-oauth.json`, fill in each application's client ID and client secret, and keep that file on the Auth machine. `start-server.ps1 -Mode Auth` automatically loads it. `-OAuthConfig` can specify a different file. Direct service deployments can set the same environment variables instead.
4. Set Google's consent/branding configuration and production publishing status as required for the selected scopes. Google requests only `openid`; Discord requests only `identify`. Neither flow needs email, friends, guild membership, a bot token or a Discord bot installation.
5. Launch Auth and the Online gateway with a shared `WRA_AUTH_SERVICE_KEY`. Only Auth needs the provider client secrets. Clients receive only the Auth/Game origins; the worker explicitly drops service/provider secrets from its inherited environment.

Configuration keys:

| Variable | Where | Value |
|---|---|---|
| `WRA_AUTH_PUBLIC_URL` | Auth | `https://auth.wcarena.com` |
| `WRA_GOOGLE_CLIENT_ID` / `WRA_GOOGLE_CLIENT_SECRET` | Auth | Google web client credentials |
| `WRA_DISCORD_CLIENT_ID` / `WRA_DISCORD_CLIENT_SECRET` | Auth | Discord application credentials |
| `WRA_AUTH_URL` | Desktop override | Defaults to `https://auth.wcarena.com` |
| `WRA_SERVER_URL` | Desktop override | Defaults to `https://us-east.wcarena.com` |

The example JSON contains empty credentials. No credentials, domain registrations, DNS records, certificates, provider applications, consent screens or public services have been created by this change. Copy the template and fill it locally; do not commit the populated file or distribute it with the game.

Reference flows: [Google server authorization](https://developers.google.com/identity/protocols/oauth2/web-server), [Discord OAuth2](https://docs.discord.com/developers/topics/oauth2).

### Local development

To use local services, register separate development callback URLs with the providers, set `WRA_AUTH_PUBLIC_URL` to `http://127.0.0.1:4282` in the Auth configuration, and set `WRA_AUTH_URL=http://127.0.0.1:4282` and `WRA_SERVER_URL=http://127.0.0.1:4283` in the desktop's environment. The public URL and desktop Auth origin must match; the helper only opens sign-in URLs on its configured Auth origin.

For local development, run in separate terminals:

```powershell
.\start-server.ps1 -Mode Auth
.\start-server.ps1 -Mode Online -ServerId 'arena-1'
```

Auth listens on loopback port 4282; Game on loopback port 4283. Public account listeners require `-Certificate` and `-PrivateKey`. Game's `-AuthUrl` must use HTTPS except for an Auth service on loopback. Standard certificate verification is enabled; there is no skip-verification option.

For a public Game instance, for example:

```powershell
.\start-server.ps1 -Mode Online -ServerId 'arena-1' `
  -Listen '0.0.0.0:4283' -AuthUrl 'https://auth.example.com:4282' `
  -Certificate 'C:\server-config\fullchain.pem' -PrivateKey 'C:\server-config\key.pem'
```

Auth stores accounts in `runtime/accounts.json` using a temporary file and replacement. Run one Auth process per database file; shared/multi-instance database access is not implemented. The initial store caps registration at 10,000 accounts. Auth sessions and tickets are capped at 8,192 each. Browser sign-in starts have per-source limits; pending flows expire after five minutes and are capped at 2,048. Player-name changes are rate limited per account.

## API flow

Ordinary requests/responses are JSON, generally limited to 16 KiB request bodies.
Protected endpoints use `Authorization: Bearer <token>`; tokens never belong in
query strings. Selected-map upload/download and replay download are bounded binary
routes with their own limits; see [MAP_SECURITY.md](../MAP_SECURITY.md) and
[REPLAYS.md](../REPLAYS.md).

### Authentication

| Method | Path | Request / purpose |
|---|---|---|
| POST | `/v1/browser/start` | `{"provider":"google","challenge":"<base64url SHA256 of verifier>"}`; returns private flow handle and browser authorization URL. `discord` is also supported. |
| GET | `/v1/browser/authorize?state=...` | Browser only; sets a short-lived HttpOnly, SameSite cookie and redirects to the provider. |
| GET | `/v1/browser/callback/{provider}` | Registered provider callback; validates state/cookie, exchanges code and retrieves provider subject. |
| POST | `/v1/browser/poll` | `{"flow":"...","verifier":"..."}`; returns pending or consumes the completed flow and returns a War1Arena session. |
| POST | `/v1/profile` | Authenticated `{"name":"player_one"}`; chooses/updates a unique game name. |
| GET | `/v1/me` | Account identity and session expiry. |
| POST | `/v1/logout` | Revokes session, also invalidating its unused join tickets. |
| POST | `/v1/tickets` | `{"server":"us-east"}` with account token; returns one-use join ticket. Requires a chosen game name. |
| POST | `/internal/redeem` | Trusted Game service only, `X-Service-Key` header; atomically consumes ticket. |

Game names are normalized to lowercase and contain 3-24 letters, digits or underscores. The desktop generates its own random verifier; the browser URL never carries that verifier, the private flow handle, or game session tokens. Google uses PKCE on the provider exchange; Discord uses its documented confidential authorization-code flow with a server-held client secret. Both flows use a separate desktop proof for one-use session delivery. State and a browser-bound cookie protect the callback; HTTPS is required outside loopback development. Provider denial, expired flows, unavailable configuration, unavailable names and desktop cancellation are handled without joining a match.

Account identity is `(provider, immutable subject)`, never email or display name. Authenticated callers may explicitly link an additional provider by adding `"link":true` to `/v1/browser/start` with their current War1Arena bearer token, then completing that provider's browser flow and polling with the corresponding verifier. Linking requires a live original session and rejects identities already attached to another account or replacement of an existing provider identity. There is currently no in-game account-linking management screen; signing in with two unlinked providers creates separate accounts.

Old password endpoints (`/v1/login` and `/v1/register`) have been removed. Old name-keyed databases load into stable-ID storage, but password-only accounts need a verified administrative identity migration before they can sign in again; they are never automatically claimed by matching an email/name. Old hash fields are not loaded or written by the new account model.

Account tokens are accepted only by Auth. A Game instance redeems a join ticket and issues its own independent match token, binding player identity to a server-assigned slot.

### Game

| Method | Path | Request / purpose |
|---|---|---|
| GET | `/health` | Service/protocol/server identity plus `content_profile` and `simulation_id`; no token required |
| POST | `/v1/join` | Offline: `{"name":"Player","content_profile":"remastered-content-v3","simulation_id":"<64 lowercase hex characters>"}`. Online: replace `name` with `ticket`. Returns match token and slot. |
| GET | `/v1/state` | Caller-filtered lobby, snapshot, command acknowledgments, chat |
| GET | `/v1/events` | Same state over SSE every 100 ms; authenticate using header |
| PATCH | `/v1/player` | `{"race":0,"team":0,"ready":true}` for the caller only |
| PATCH | `/v1/settings` | Host only; complete settings object below |
| POST | `/v1/start` | Host only; requires 2–8 ready players on at least two teams |
| POST | `/v1/commands` | `{"orders":[{"command":1,"entity":42,"x":20,"y":22}]}` |
| POST | `/v1/chat` | `{"text":"Hello","allies":false}`; allies chat is filtered on the server |
| POST | `/v1/leave` | Surrenders only this player during an active match; remaining players continue |

Settings:

```json
{"map_index":5,"speed":5,"resources":0,"army":0,"seed":1,"shared_vision":true}
```

Map indices are 5–25 (the 21 named custom maps), speed 0–6, resources/army 0–2, faction 0–1, and team 0–7. Setting/faction/team/membership changes invalidate readiness. The first member is lobby host; the host is a settings/start role only and cannot supply simulation results. All players, including the host, must mark themselves ready.

The helper compares content identities before requesting a join ticket. The gateway independently rejects absent/mismatched declarations before redeeming a ticket or allocating a slot. These client declarations are compatibility metadata, not proof of installed files, purchase, or Blizzard entitlement; a modified client can forge them. Authentication and server-authoritative order validation remain separate concerns.

Clients must poll state or keep their authenticated event stream open. Abandoned lobby memberships expire after 60 seconds. During a match, a disconnected seat is reserved for 45 seconds, then that
player surrenders; other players continue. The server does not stall each tick
waiting for client readiness. One game gateway currently manages one lobby/match at a time. Once everyone leaves or expired memberships are removed, it resets for another match.

### Orders and authority

Each command references a server entity ID. Clients never send a slot, tick, resource balance, health, hit, or position update. The gateway binds the issuing slot from its match session and queues at most 96 individual orders. W1 applies them in arrival order; W2 visits slots from 7 down to 0, preserving order within each sender. Batch size is 1–12. A queued response is **not** an acceptance: check `acks` for the worker's decision and tick. Execution receipts remain until acknowledged by the helper through `acks_through`.
A 512-order unacknowledged backlog limit rejects new input instead of discarding
outcomes. The separate 128-request receipt cache handles retry deduplication.

| ID | Command | ID | Command |
|---|---|---|---|
| 1 | Move | 9 | Cast Spell |
| 2 | Attack | 10 | Return Goods |
| 3 | Stop | 11 | Cancel Construction |
| 4 | Harvest | 12 | Cancel Training |
| 5 | Repair | 13 | Cancel Research |
| 6 | Build | 14 | Cancel Wall |
| 7 | Train | 15 | Wall Approach |
| 8 | Research | | |

The table above is the W1 intention set. W2 handles IDs 1–13 with game-specific
argument/flag validation: 11 cancels an owned unfinished structure, refunding
75% of gold/lumber/oil and releasing its builder. Completed/foreign/dead entities
and repeated cancellations are rejected. W2 wall kinds 103/104 travel through
ordinary Build (6). W2's higher intentions are game-specific:

| ID | W2 command | Arguments |
|---|---|---|
| 14 | Attack Ground | Tile x/y; argument zero |
| 15 | Patrol | Tile x/y; argument zero |
| 16 | Stand Ground | Argument zero |
| 17 | Demolish | Visible target entity ID or tile x/y with argument zero |
| 18 | Board Transport | Visible owned carrier entity ID in argument |
| 19 | Unload | Argument zero: explored coast x/y; nonzero: this carrier's loaded passenger ID |

All these commands require zero flags. Boarding checks ownership, mobile ground
movement, six-slot capacity and reachable shore/ground approaches. Loaded units
cannot issue map commands. Individual unloading validates manifest membership and
carrier readiness, without probing an arbitrary target's visibility. Move (1)
also docks transports through native shore movement class 3. Stop cancels pending
boarding/docking/unloading. Unload All uses original reverse-slot order and the
region-limited native exit search. Exact original path/scheduler parity is not
established by this integration. See `games/warcraft2/worker_orders.odin`,
`transport.odin`, `transport_exit.odin` and `worker_spells.odin`.

Optional fields: `flags` (default 0), `argument` (default 0), `x`, `y`. Existing command-specific meanings and validation come from `Net_Command_Kind`, `net_command_valid` and `net_apply_command` in `multiplayer.odin`; actor-building flag is 2, target-building flag is 1. There is no client-controlled actor owner field in the public request.

The Odin worker advances the existing original speed intervals and simulation callbacks, independent of client state. Snapshots are produced at approximately 20 Hz; SSE delivery remains 10 Hz. Ordinary large JSON responses support gzip compression. `tick` is the latest server tick, while `view_tick` identifies the snapshot's tick. Each view contains only its player's resources, fog/current vision, last-observed terrain, own non-contained units and currently visible entities. W2 transport manifests and passenger HP/kinds are included only for the owner and full-map observers; loaded passengers are absent from map entities and vision sources. Hidden enemy positions, orders, resources and cargo are not included. `winner_team` is -1 until match completion determines a surviving team.

## Remaining integration and deployment work

- Maintain the repaired W1 checks and both configured local restart harnesses;
  see current dated results in [PROJECT_STATUS.md](../PROJECT_STATUS.md).
- Real multi-client/multi-machine acceptance, live OAuth/keyrings, WAN/load and
  long-session testing. Current installed-worker tests do not replace these.
- Complete original W2 command/group behavior and integrated simulation timing;
  exact presentation/audio parity across snapshots remains open for both games.
- Production storage, account administration, automatic match process allocation,
  retention, supervision and operational monitoring. Directory listing,
  reconnect and ranked result recovery exist already.
- Merged client packaging/W2 content preparation, native platform acceptance and
  an independently packaged worker without client SDL linkage.

Public deployment was not verified by this audit. This backend does not establish
full gameplay or presentation parity.


## Shared Arena account sessions

The shared launcher and Warcraft I use the same credential namespace,
`Warcraft Arena`, keyed by the canonical authentication origin. No saved account
is reused against another origin. The launcher's private helper handles tokens;
its JSON replies contain account display state, not credentials. No credential
is passed through command-line arguments, environment variables or config files.

- Windows: Credential Manager.
- macOS: Keychain (the library supplies secrets to `security -i` through stdin).
- Linux: Secret Service through the user's D-Bus session, such as GNOME Keyring
  or a compatible KDE Wallet configuration.
- If the secure store is missing, locked or denied, login remains in the current
  helper's memory and the launcher displays a session-only message. There is no
  plaintext-file fallback. Separate game processes cannot reuse that in-memory
  login without a secure store; they need their own browser login in this case.

The keyring entry contains our access token, expiry and device refresh credential.
The access token lasts eight hours; the device credential has an absolute 30-day
expiry. It is reusable by concurrent Arena/game helpers and is not rotated on
refresh. The server stores its SHA-256 hash, never its raw value. Expired/revoked
credentials require browser sign-in again. Transport failures do not erase a
valid remembered credential. Sign-out requires the auth service to acknowledge
revocation before reporting success; a failed secure-store deletion is reported.

New authenticated endpoints:

- `POST /v1/sessions/refresh`: body `refresh_token`, returns an access session.
- `POST /v1/logout`: accepts an access bearer or device credential bearer and
  revokes that device's sessions. This also works after Auth has restarted.

Private helper operations `account_restore`, `account_login`, `account_profile`
and `account_logout` expose the shared account flow to either frontend.
`resume` restores an account and joins the Warcraft I gateway. The existing
`login`/`profile` operations remain available. Account sign-in is independent
of owning/launching either game's assets and never gates offline or LAN play.

The launcher restores the account at startup and after a game closes. Warcraft I
restores it on entering Multiplayer and offers Join US East for a signed-in
player. Warcraft II's initial multiplayer client also uses this account API.
Leaderboards, server-committed ranked results, overall/per-map records and
remote replay history downloads are implemented; see [RANKED_LADDER.md](../RANKED_LADDER.md)
and [REPLAYS.md](../REPLAYS.md).

Live provider OAuth and actual credential-store behavior were not verified.
Installed-worker multiplayer integrations were run; see the dated audit. Cross-platform
Go builds establish compilation only. Native launcher/client builds, platform
installation dialogs, distribution, signing and live credential-store behavior
still need work on macOS and Linux. Production DNS, HTTPS, provider credentials
and service deployment remain required.

## Custom maps and validation

Casual lobby hosts can upload `.wcamap` for W1 or `.wcamap`/`.pud` for W2.
Selected-map downloads are session-scoped and content-hashed. The helper handles
missing maps on join and map switches, including observers. Strict Go structural
auditing occurs before native parsing, including for cached/local matches; fresh
received maps also pass a separate real-loader worker before atomic promotion.
The worker has crash separation and a timeout, not an OS security sandbox.
See [MAP_SECURITY.md](../MAP_SECURITY.md), [MAP_COMPATIBILITY.md](../MAP_COMPATIBILITY.md)
and [MULTIPLAYER_LOBBIES.md](../MULTIPLAYER_LOBBIES.md).
