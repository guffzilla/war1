# Game browser and observers

Current assessment: **2026-11-05**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for current implementation, failing checks and verification limits.

## Implemented

Both engines have Server, Direct Connect and Local LAN lobby interfaces.
The service distinguishes `hosted`, `starting`, `in_progress`, `finished`
and `unavailable` games. Browser rows include player and observer counts.
Selecting an in-progress casual game defaults to joining as an observer.
A game recognized from the player's saved seat shows Rejoin and reconnects as
that player. Ranked gateways are queue-only: public listings advertise neither
ordinary joins nor observation, and the normal browser excludes those rows.
Ranked account rejoin uses the ranked search flow.

Each gateway has eight playing slots and sixteen separate observer seats.
Observers do not consume an army slot or enter the readiness, team, simulation
or victory calculations. The lobby host can also be an observer.

- **Observe / Play** changes your own role in the lobby.
- **Watch / Observer** beside a player moves that participant to an observer
  seat; the host can use it on other players.
- The observer selector cycles through observer names. **Make Player** lets
  the host move the selected observer into an available, map-supported slot.
- Role changes clear readiness and are locked after match startup. Running
  casual matches allow new observer joins and authenticated rejoin of reserved
  seats, but no replacement player joins.
- Observers receive a separate full-map snapshot, including invisible units.
  Creating it does not modify a player's fog, explored terrain or cached view.
- The client blocks observer orders, and the gateway independently rejects
  them. Selecting units and moving the observer camera grant no control.
- Before startup, observer chat is lobby chat. During and after a match,
  observer messages are visible only to observers. Observers cannot send or
  read allied chat. They can read ordinary player chat.
- Observer departure/timeout does not stop a match. The LAN gateway is an
  independent hidden process: closing the hosting client preserves the match
  for remaining participants. The host computer must remain online. An empty
  LAN gateway exits after approximately thirty seconds.
- A player leaving a running casual or ranked match surrenders only their own
  forces. Disconnected players time out after 45 seconds. Remaining players
  continue, and host controls pass to another participant.

The Warcraft II client projects authoritative views without advancing its local
simulation. It supports single-click/box/Shift selection, control groups, owned Move/Attack/Stop, worker
repair/harvest/return, both building pages, production/research/cancellation and
spell-target input. The worker independently validates these intentions.
General transport remains a gap. Construction cancellation is connected through
the unfinished-building Cancel button, editable Cancel hotkey and intention 11;
75% resource refunds, ownership, duplicate rejection and site reuse are checked.
Wall kinds 103/104
use the ordinary Build path; native connected-wall/terrain behavior is unverified.
W2 Enter opens chat; Tab switches Everyone/Allies for players. Observers cannot
send or receive allied chat. Keyboard and gateway audience tests cover these
controls. W2 host resource choices now include Map Default, Random, Low, Medium
and High, with One Worker minimums and deterministic random presets checked
through the actual worker.
See [PROJECT_STATUS.md](PROJECT_STATUS.md) for the complete current distinction.

Warcraft II listing capacity follows the selected army mode: Map Default uses
preplaced army slots, and One Worker uses start locations. This is the same
slot policy enforced by joining and readiness.

## Services and deployment

The new `directory` service combines registered gateways for both games.
This implementation advertises existing gateway processes; it does **not**
allocate a new cloud match process when a player requests hosting.

- `war1-service.exe directory` listens on loopback port 4285 by default.
  Set `WRA_DIRECTORY_KEY` to a secret of at least 32 characters.
- A game gateway registers with `-directory <directory-origin>` and
  `-public-url <gateway-origin>`, using the same `WRA_DIRECTORY_KEY`.
- Each gateway runs one game/match. Run separate gateways with
  `-game warcraft1` or `-game warcraft2`, distinct origins/listeners and the
  unified `Warcraft Arena.exe` as `-worker` for Warcraft II.
- Gateways refresh their listing every ten seconds. Listings expire after
  thirty-five seconds without a refresh, so stopped gateways disappear.
- Clients use `WRA_SERVER_URL` for the directory origin and `WRA_AUTH_URL` for
  authentication. The default proposed origins remain US East and the shared
  Arena auth service. Neither deployment nor DNS/TLS configuration was performed
  by this change.
- Direct Connect can target a gateway directly. A gateway also exposes a
  one-entry browser list. LAN discovery includes the same status and counts.
- LAN discovery still has one listener per address/port; simultaneous gateways
  on one machine need a shared discovery responder or explicit port management.

## HTTP additions

Shareable `.wca1` / `.wca2` recordings and playback controls are described in
[REPLAYS.md](REPLAYS.md). Their playback clock does not change live match timing.

| Endpoint | Meaning |
|---|---|
| `GET /v1/games?game_id=warcraft1` | Directory list; use `warcraft2` for the other engine |
| `POST /internal/games` | Gateway lease registration, requiring `X-Directory-Key` |
| `POST /v1/join` with `role: "observer"` | Join without owning an army, including during a running match |
| `PATCH /v1/role` with `seat`, `role` | Self role change, or host role assignment, before startup |

Authenticated state now supplies `seat` and `role`; public lobbies supply an
observer roster. Player seats are 0–7, observer seats 8–23. A role change moves
the participant's session, so clients read the current seat from subsequent
state, rather than treating the original join slot as permanent.

Worker replies carry `observer_view` separately from player `views`. Neither
the directory nor player sessions receive the observer view. Deploy the updated
clients, helper, gateway and workers together.

## Build evidence

The 2026-11-05 installed-worker Go checks pass for both games, including
ranked mode/rejoin/forfeit, casual departure/recovery, detached LAN hosting,
custom-map transfer and hosted replay download. Live browser OAuth, real
multi-machine client/observer play, WAN/load and original-game audiovisual
comparisons remain release checks. Both formerly failing opt-in local restart
tests now pass; the historical failures and their repairs remain in AUDIT.md.

## Automatic custom-map transfer

Players and observers automatically receive a missing selected map when joining,
and again if the host changes maps while the lobby is open. A matching local
file or verified cache entry is reused by content hash. Downloaded files appear
under `My Maps/Downloaded` for the corresponding game, so the editor and later
custom games can use them too. Installed graphics/audio remain local.

The host's **My Maps** button cycles through local authored maps and publishes
the selected file to the gateway. This also works in Server mode when the file
was not already on the dedicated server. Only the casual lobby host may upload;
ranked map pools remain operator-controlled. The gateway validates the map with
the actual game loader, stores its own copy, selects it and clears readiness.
Peers download that selection automatically before their client completes
joining or can ready against the new map identity.

Warcraft I supports authored `.wcamap` armies using Map Default; its authored
format currently provides four army owners. Its generated templates still
support up to eight players. Warcraft II transfers native `.pud` and `.wcamap`
files. Map slots must support every occupied player seat; map switches never
silently move players to different armies.

Transfers are capped at 8 MiB and two minutes. Files use their SHA-256 identity,
not a remote-supplied filesystem name. Downloads reject redirects, partial data,
changed content and unsupported formats, and a separate native worker parses
a new received file before atomic cache promotion. Temporary incoming files do
not enter map catalogs. Active transfers retain the player's reconnect grace;
readiness and match startup are locked during host upload validation.

`POST /v1/maps?id=...&format=...&name=...` uploads a host-selected binary map;
`GET /v1/maps/{id}` downloads only the current selected map. Both require the
existing lobby session. Account gateways, Direct Connect and Local LAN use the
same routes. Deploy the client, helper, gateway and worker updates together.

Real-worker tests cover both games' cold downloads, local cache reuse, map
changes, host-only publishing and match startup, plus Warcraft II native PUD
transfer. Tests also cover authorization, changed host files, bad/oversized
responses, redirects, upload timeouts and wide authored Warcraft I indices.

Before native parsing, structural policy also rejects unknown/duplicate JSON
fields, unsupported PUD sections and malformed/oversized map structures. Cached
files are audited too. Process separation does not sandbox the parser; see
[MAP_SECURITY.md](MAP_SECURITY.md) for policy, operator checks and limitations.

## Unified Server browser, 2026-11-06

In both engines, Server opens the game browser directly. Create Game claims an
idle casual gateway; Join Game and Observe Game enter the selected room using
the Arena launcher's identity, without a second sign-in/join-server screen.
Idle gateways are hidden server capacity. Creation is checked atomically under
the gateway lock, and a creator becomes host only in an empty room. Local testing
now provisions two casual rooms per game; deployment capacity is the set of
operator-provisioned gateways, rather than arbitrary client-spawned servers.
The browser refreshes every two seconds. See LOCAL_SERVER.md for the two-client flow.
