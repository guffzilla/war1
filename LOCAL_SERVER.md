# Local Arena server

Current assessment: **2026-11-25**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for implementation status, current failures and verification limits. Dated sections below retain their original scope.

The subsequent 2026-11-25 refresh loaded W2 simulation revision 51 with ID
`8401a7a69cb2655cc137726ff83bae30381bdf2ec8d756c7ccf55982b1ac7344`.
All six gateways responded and the three local database hashes matched.

On 2026-11-25 all six loopback gateways responded after the idle service restart.
Both casual W2 gateways and the ranked W2 gateway reported revision 50 ID
`200e8641011da01dba61cc123723c3f0503f0f1f5463ee4e1c3515549b483e1d`.
The three account, ladder and social database files retained their hashes.

On 2026-11-20 the idle loopback service was restarted with the rebuilt client
and helper. All six gateways respond; W2 now reports revision 49 simulation ID
`78787dbf595a74b71a4ea9832fae38be7cdfdd3d4f9fd487f7c199e10f2300d1`.
The account, ladder and social JSON hashes were unchanged by the restart. W1's
simulation ID is unchanged. This is a headless readiness check, not a live
two-client or WAN match.

The local backend was warmed up with the rebuilt client/helper on 2026-11-17.
All six game gateways respond with matching per-game simulation IDs. W2 uses
revision 46 (`0a993678b7a515938d35a42421dde88af3ea33c298b88a61b8cb9f64789816b0`)
for original food admission; W1's ID is unchanged. The account, ladder and social
JSON files have identical before/after SHA256 hashes. This headless readiness
check does not establish a two-client UI match or WAN acceptance.

When Arena starts without an explicit `WRA_AUTH_URL`, it starts or reuses a local test server. Choose **Play Demo** and enter a name. On this local server the name identifies a persistent **local test profile**: the same name restores the same profile after the app or server restarts. No password or external sign-in is required. Anyone with access to this computer can use the same name, so these profiles are for local testing only.

Open **Shared Chat** on the Arena launcher to use the local room. Bios, friend requests, friendships, ignores and up to 512 recent room messages/whispers are stored locally. Profiles and local ladder records are shared between the two games. Open the app twice and select two different demo names to test interactions. Presence and whispers operate between users currently in the room. The separate **Social Test** launcher still supplies simulated players in its own temporary service; the normal local server contains no placeholder accounts.

Local account, social and ladder data are saved as JSON files in `LocalServer` beneath the Warcraft Arena user preferences folder. On Windows this is `%APPDATA%\wcarena\Warcraft Arena\LocalServer`. The folder also contains a service key and a cached service executable. Back up the JSON files if the test data matters.

The local auth service listens on `127.0.0.1:4289`, its game directory on `127.0.0.1:4290`, the Warcraft I and II hosted gateways on `4291` and `4292`, and their ranked gateways on `4293` and `4294`. All are loopback-only. Game gateways need compatible local installations and retry startup if data is unavailable. Each gateway handles one match at a time. The local service provides two casual rooms per game, with additional loopback gateways on 4295 (W1) and 4296 (W2). Empty rooms are capacity for Create Game and do not appear as open games. Local ranked queues use local test profiles and local results; they do not update a public ladder. LAN and Direct Connect remain available separately.

The background service stays running after the launcher closes so multiple Arena windows can share it. On Windows, run `stop-local-server.ps1` from the project to stop the verified local process; the next normal Arena launch starts it again. For a public/hosted service, set `WRA_AUTH_URL` and `WRA_SERVER_URL` before launching; an explicit auth URL prevents the automatic local service from replacing that configuration.

Public VPS, DNS and live OAuth deployment are deferred at the user's request.
The local auth/chat/directory and four W1/W2 game gateways were refreshed and
verified on 2026-11-06 without clearing the database. Use **Play Demo** and a
player name for local profiles; no public domain or provider credentials are needed.

The local database files are a JSON-backed development store, not a production database. Public deployment, external users and multi-machine network access require separately configured services and authentication.

## Restart verification, 2026-11-05

Both optional restart checks now pass with the real helper and both game workers.
The social test queries public and private histories separately and verifies that
unrelated users cannot read saved whispers. The W2 ranked test now configures its
map-validation worker/data/runtime correctly. The 91-second configured Go run
also passes these checks. Tests still skip when their installation variables are
absent; a skipped integration is not a successful integration.

## Two clients on one Windows PC

Double-click **Warcraft Arena - Two Clients.bat** on the desktop, or
**Launch Local Multiplayer.bat** in this project. It starts/reuses the ordinary
persistent local server and opens two labeled, windowed Arena clients side by side.
The first automatically uses **Player One**, the second **Player Two**; both are
real local test profiles. No Google/Discord login or public hosting is needed.

1. Choose the same game in both windows.
2. Open **Multiplayer > Server** in both. Choose **Create Game** in one window; select the created game and **Join Game** in the other.
3. Configure a map and opposing teams, mark both players ready, then start as host.
4. Click a window or use Alt+Tab to control that player. One keyboard/mouse controls
   one client at a time. Both games continue through the shared local game server.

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

Verification on 2026-11-06: both native windows signed in with distinct local
identities and saved separate profiles. The Warcraft I server browser and local
lobby join were exercised through the UI. This exposed and fixed a cross-thread
allocator mismatch in the embedded network client; the same fix is applied to
both engines. Arena (6), W1 (8), W2 (20) and network-buffer (2) tests pass.
This check did not complete a two-human match or establish full gameplay parity.

## Server game browser, 2026-11-06

Both games use **Local LAN**, **Direct Connect**, and **Server** as their connection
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

Real local-helper checks pass for both games: create, host assignment, game-list
publication, direct authenticated join, and two separate player seats. Go tests
also cover independent room creation, capacity errors, and atomic concurrent
claims. The local database is preserved across the service refresh.

The 2026-11-06 cursor/Attack Ground build updates W2 simulation revision to 13.
All six game gateways were checked empty before restarting the cached local
service; account/social/rating data was retained. Clients and workers now use
the same revision. The final lobby layout changes are included in the build.


The subsequent targeting/Patrol/Stand Ground build updates W2 simulation revision
to **14** (Arena W2 save version **4**). The configured 88 top-level Go tests /
199 tests and subtests pass, including real-worker tactical orders. All six rooms
were empty before the cached local service was refreshed; its existing account,
social and ladder database was retained. All eight loopback endpoints responded.


The Attack-on-empty-terrain build updates W2 simulation revision to **15** and
Arena W2 saves to **version 5**. Command 2 now distinguishes coordinates
(argument zero) from explicit entity attacks; no new connection mode or command
number is required. Ordinary combat units support attack-move in offline and
hosted matches. Older saves expand their 200-slot effect pools to the original
enhanced engine's 400 slots. The real-worker test covers encounters, destination
resumption/completion and Stop. The configured 89 top-level Go tests / 200 tests
and subtests pass. All six rooms were empty before the cached service refresh;
all eight endpoints responded and the existing local database was retained.


The worker/caster acquisition build updates W2 simulation revision to **16** and
Arena W2 saves to **version 6**. Ground-worker/caster attack-move, first-aggressor
tracking and idle-worker fleeing are shared between offline and hosted matches.
The original differing acquisition policies are retained. Eight actual-worker
subcases and the existing combat-order tests pass; the configured suite totals
90 top-level tests / 209 tests and subtests. All six rooms were empty before
refreshing the cached service; all eight endpoints responded and the existing
account/social/ladder database was retained.


The demolition command/unit-blast build updates W2 simulation revision to **17**
and Arena W2 saves to **version 7**. Both demolition kinds support Demolish,
context-click, attack-move and Patrol through the shared simulation; ordinary
Attack remains melee. Sound delivery retains pre-death visibility for explosion
events. The configured suite passes **93 top-level / 224 tests and subtests**;
the optional map corpus is the only skip. Go vet and the W2 native/combat/campaign
audit also pass. All six rooms were empty before the cached service refresh.
Account, ladder and social database checksums were unchanged afterward. The
refreshed W2 gateways report simulation ID prefix `7bf2a5760d92`.
Demolition terrain mutation and complete native timing/death behavior remain open.


The demolition terrain build updates W2 simulation revision to **18** and Arena
W2 saves to **version 8**. Both offline and hosted play now change rocks, trees
and walls using installed transition tables and update connected regions.
Authored CV4 references and internal changed-terrain cells render correctly in
snapshots/saves; runtime tags are rejected in authored map files. The content
identity includes installed rock tables and the CV4 conversion data actually
consumed by the simulation. Remaining forest supports harvesting and delivery.

The configured suite passes **94 top-level / 241 tests and subtests**, with only
the optional map corpus skipped. The final map/parser/terrain regression run
passes **21 top-level / 100 tests and subtests**. All sixteen installed-worker
terrain cases pass on the final content-identity build. The cached service was
refreshed after all six rooms were confirmed empty; all eight local endpoints
responded. Account/ladder/social database checksums are unchanged. W2 gateways
report simulation ID prefix `bce218caca15`. Ordinary weapon-driven terrain damage,
wall placement/connectivity and complete order/death lifecycle remain separate.


The ordinary-wall-attack build updates W2 simulation revision to **19** and Arena
W2 saves to **version 9**. Command 2/argument zero now distinguishes a wall target
from attack-move. Melee/ranged wall damage, siege Attack Ground, original cross
contacts, partial-damage saves and the updater-2 Catapult/cannon impact transition
are connected. Trees and rocks keep their separate harvesting/demolition paths.

The configured suite passes **95 top-level / 266 tests and subtests**, with only
the optional map corpus skipped; Go vet and the W2 native/combat/campaign audit
pass. Twenty-four actual-worker wall-combat cases cover all four tilesets. All
six rooms were empty before the cached-service refresh, all eight local endpoints
responded, and account/ladder/social database checksums are unchanged. W2 gateways
report simulation ID prefix `fb8e9a00c76e`. Native wall placement/connectivity,
wall-entity lifecycle integration and complete scheduling remain separate work.

The completed-wall build (2026-11-07) updates W2 simulation revision to **20**;
Arena W2 saves remain **version 9**. Wall completion releases its builder, retires
the temporary entity and stamps the original connected terrain artwork. Both
factions pass construction, cancellation/refunds, destruction, movement through
the opening and rebuilding in all four tilesets. Original connection routines
were compared separately; full containment/blocked exits, entity recycling and
construction audiovisual timing remain incomplete or unverified.

The configured Go run passes **96 top-level / 275 tests and subtests**, with only
the optional map corpus skipped; Go vet, the build, source tests (Arena 6, W1 8,
W2 49) and W2 native/combat/campaign audit pass. All six rooms were confirmed
empty before refreshing the cached service. All eight local endpoints returned
HTTP 200; the W2 gateways report simulation ID prefix `12c15572de21`.

Account and social database checksums are unchanged. The ladder database checksum
changed during startup map-catalog registration; its current contents have 174
map entries, zero standings and zero matches. The files were retained and were
not reset. This is not a byte-for-byte preservation result for the ladder file.
Local evidence: `analysis/wall-construction-local-refresh.json` and the before/
after checksum reports alongside it (ignored local output).

The transport-exit/trapped-builder build (2026-11-07) updates W2 simulation
revision to **21**; saves remain **version 9**. Construction completion/cancel
now retires builders with no native exit, including old completed attachments.
The campaign transport helper uses the original carrier-centered, region-limited
exit search and shoreline gate. General transport commands, persisted six-slot
cargo and its offline/online UI are still incomplete; the checked slot primitives
are groundwork for that integration.

Configured Go regressions pass **97 top-level / 284 tests and subtests**, with
only the optional local map corpus skipped. Go vet, source tests (Arena 6, W1 8,
W2 52), build and W2 native/combat/campaign audit pass. Eight new actual-worker
cases check both factions' trapped Farm/wall builders on completion/cancellation.
The native exit/cargo trace checks 1,888 scoped cases, with captured dependencies
documented in `maintenance/README.md`.

All six rooms were empty before refresh; all eight local endpoints return HTTP
200. W2 gateways report simulation ID prefix `c7cd57898d3f`. Account/social file
checksums and ladder standings/matches section checksums are unchanged. Only the
ladder map-catalog section changed during startup registration. Database files
were retained without resetting data. Evidence: ignored local
`analysis/transport-exit-local-refresh.json` and adjacent before/after section
checksum reports.

The general W2 transport build (2026-11-07) uses simulation revision **22** and
W2 save format **10**. Older saves load with empty generic transport state and
retain the separate campaign rescue representation. This build connects the
ordinary desktop and authoritative worker transport play loop; exact original
shoreline path/order scheduling remains unverified.

To exercise it with the two local clients, choose Warcraft II > Multiplayer >
Server in both and start a map with ground, coast and water. Select owned ground
units and right-click an owned Human/Orc transport to board (six passengers).
Move docks the ship at a reachable coast. Use Unload/U for all passengers, or
click an individual cargo portrait. Stop cancels pending boarding/docking/unload.
Bindings can be edited in Options, including the QWERTY preset. Owners and
observers receive cargo portraits/HP; opponents do not receive cargo metadata.

Final configured checks pass **100 top-level / 297 Go tests and subtests**;
the optional map corpus is the only skip. Go vet, source tests (Arena 6, W1 8,
W2 59), both transport native-comparison checkers, W2 native/combat/campaign audit,
the build and whitespace checks pass. Human HD/Classic and Orc HD panels were
rendered and inspected. The latest client input also supports Move-then-click
boarding. These checks do not establish complete original naval path/timing or
campaign rescue equivalence.

The service was refreshed after all six rooms were confirmed empty. All eight
endpoints returned HTTP 200; W2 gateways report simulation ID prefix
`ea65b62acba8`. Account/social file hashes and ladder standings/matches section
hashes are unchanged. Only ladder map-catalog metadata changed during startup
registration; records were not reset. Ignored local evidence:
`analysis/transport-full-go.jsonl`, `transport-native-audit.log` and
`transport-local-refresh.json` with adjacent before/after section checksums.


## Shoreline simulation refresh, 2026-11-08

The app/helper and cached local service now include W2 simulation revision **23**,
Arena save format **11**, shoreline departure handling and normal-water sailing.
Six rooms were empty before refreshing. All eight endpoints on 4289–4296 return
HTTP 200; the three W2 gateways report simulation ID prefix `c00e03f90442`.
Account, social and ladder file checksums are unchanged; records were not reset.
Restart any already-open Arena client to load the rebuilt application.

Fresh configured Go validation passes **100 top-level / 297 tests and subtests**,
with only the optional corpus skipped. W2 source tests pass **61** procedures.
Eight faction/tileset worker voyages check departure/Stop/normal sailing and
opposite-shore unload; both ship-loss cases pass. The original shoreline line
gate/departure search matches 640/384 native cases. Full native waypoint planning,
destination normalization, dispatcher timing and campaign rescue remain open.
Evidence: `analysis/shore-full-go.jsonl`, `analysis/shore-local-refresh.json` and
adjacent checksum reports, retained locally and ignored by Git.


## Native destination refresh, 2026-11-08

The rebuilt app/helper and cached local service now use W2 simulation revision
**24**, with the original transport coordinate clipping/shore normalization.
Save format remains **11**. Restart already-open clients to load the new build.
All six rooms were empty before refresh. Eight endpoints on 4289–4296 return
HTTP 200; the W2 gateway simulation prefix is `ce567330b0a6`. Account/social/ladder
file checksums are unchanged; no records were reset.

The configured Go suite passes 100 top-level / 297 tests and subtests, with the
optional corpus skipped. A final rebuilt-app transport run passes all eight
faction/tileset inland-click voyages and both carrier-loss cases. W2 source tests
pass 63 procedures and destination selectors match 3,520 additional native cases.
Native waypoint generation, blocked-route admission/retry, checkpoint scheduling,
moving-target following and campaign rescue remain separate parity work. Evidence:
`analysis/goal-full-go.jsonl`, `analysis/goal-final-focused-go.jsonl`,
`analysis/goal-local-refresh.json` and adjacent checksums, ignored local artifacts.


## Transport collision/retry refresh, 2026-11-08

The app/helper and cached service now use W2 simulation revision **25**, save
format **12**. Transport motion freezes at blocked waypoints, with traced retry/
cache/no-route decisions. Restart already-open clients to load the rebuilt app.
Six rooms were empty before refresh. The completed health check returns HTTP 200
from all eight endpoints on 4289–4296; W2 simulation prefix is `e6659fa1d225`.
Account/social/ladder file checksums are unchanged; no records were reset.

Configured validation: 101 top-level / 300 Go tests and subtests pass, optional
corpus skipped, and 65 W2 source tests pass. Both factions pass the real-worker
blocked-channel case with loaded cargo, hold position and a fresh voyage after
clearance. Existing eight voyages and two carrier-loss cases pass. Native retry/
no-route cases add 576/96 matching comparisons. The full native waypoint planner,
checkpoint/queue cadence, AI/aggressor-dependent blocks and campaign rescue remain
open. The initial immediate health probe raced gateway startup; the following
completed report confirms all endpoints. Evidence: `analysis/blocked-full-go.jsonl`,
`analysis/blocked-local-refresh.json` and adjacent checksum reports (ignored).


## Native passive point planner refresh, 2026-11-08

The app/helper and cached worker now use W2 simulation revision **26**, save format
**13**. Generic transport point routes use the native direct/edge-follow/simplified
20-entry planner and refill caches toward the retained goal. Hard footprint marks
and mask-based step gates keep structures separate from mobile/air/oil occupancy.
Restart already-open clients to load the rebuilt app.

Six rooms were empty before refresh. All eight endpoints on 4289–4296 return
HTTP 200; W2 simulation prefix is `0a427b5b8ca2`. Account/social/ladder file hashes
are unchanged; no records were reset. Configured Go checks pass 102 top-level /
303 tests and subtests, corpus optional/skipped. Final rebuilt transport checks
pass 14 actual-worker scenarios, including loaded 128-map detours in both factions.
W2 source tests pass 69 procedures. Original checks add 768 complete planner calls,
47 structure grids, 294 arrival predicates and 384 step gates without captured
callee dependencies. Other unit/follow planners, logical tile reservations,
checkpoint/animation timing and campaign rescue remain open. Ignored local evidence:
`analysis/waypoint-full-go.jsonl`, `analysis/waypoint-mask-focused-go.jsonl`,
`analysis/waypoint-local-refresh.json` and adjacent checksum reports.

## Ground coordinate Move refresh, 2026-11-08

The app/helper and cached workers now use W2 simulation revision **27**, save
format **14**. Player ground Move uses recovered destination clipping, cached
waypoints, refill and blocked-step decisions when native region/mask data is
complete. This applies to the local authoritative worker too. Attack/harvest/follow,
other-unit planners and exact native reservation/dispatcher timing remain open.
Restart already-open clients after this refresh so their simulation IDs match.

The refresh evidence is `analysis/point-local-refresh.json`, with before/after
account/social/ladder checksums in the ignored `analysis/point-local-db-*.json`.
No account or record reset is part of this update. Public hosting is still deferred.

Verified after refresh: all eight endpoints return HTTP 200; W2 simulation prefix
is `3610a6ae6c0a`. All account/social/ladder file hashes are unchanged.
The configured Go run passes 103 top-level / 308 tests and subtests; the optional
local-map corpus check remains skipped.

## Attack-move and relationship-policy refresh, 2026-11-08

The app/helper and cached workers now use W2 simulation revision **28**, save
format **15**. Ground attack-move uses native point caches and re-clips the original
remembered destination after combat. Move, workers and ships also use the corrected
initialized fallback relationship row; earlier zero-row fixtures did not establish
that live default. Targeted pursuit and exact native reservation/cadence remain
separate work. Versions through 14 remain readable.

All six local rooms were empty before refresh. All eight endpoints return HTTP
200; account/social/ladder files have unchanged checksums, with no record reset.
W2 simulation prefix: `9d7225bc05ed`. Configured Go validation passes 104 top-level /
311 tests and subtests, with only the optional corpus skipped. Evidence:
`analysis/attack-route-local-refresh.json` and
`analysis/attack-route-final-go-summary.json`. Restart already-open clients.

## Ground pursuit refresh, 2026-11-08

The app/helper and cached workers use W2 simulation revision **29**, save format
**16**. Ground manual/automatic target attacks use native footprint-aware waypoint
caches, live target goals and ground range geometry. Manual targets that leave
vision are discarded. Older saves remain readable; non-ground/incomplete-map
pursuit and native logical reservation/checkpoint timing remain separate work.
Restart already-open clients so simulation IDs match.

All six rooms were empty before refresh. All eight endpoints return HTTP 200;
account/social/ladder checksums are unchanged, with no record reset.
W2 prefix: `f19aa4282332`. Configured Go validation passes 106 top-level /
319 tests and subtests, with only the optional local-map corpus check skipped.
Evidence: `analysis/pursuit-local-refresh.json` and
`analysis/pursuit-full-go-summary.json`.

## Ground Patrol refresh, 2026-11-08

App/helper/workers now use W2 simulation revision **30**, save format **17**.
Ground Patrol uses native order 5 clipping/cache/refill, actual-arrival endpoint
swaps and remembered combat resume with a 40-tick cooldown. Earlier Patrol saves
keep their legacy routing. Non-ground and incomplete-map routes remain separate.

All six rooms were empty immediately before refresh. All eight endpoints on
4289–4296 return HTTP 200. W2 simulation prefix is `69a36d23b90f`; W1 remains
`82e1f23f8282`. Account, social and ladder checksums are unchanged; no records were
reset. Restart already-open Arena clients so they match the refreshed workers.

Configured validation passes **108 top-level / 325 Go tests and subtests** in
**436.052 seconds**, with no failures and only the optional corpus test skipped.
All 11 source packages pass; Arena/W1/W2 counts are 6/8/95. Go vet, three fixture-
streaming tests, app/helper build, native/combat/campaign harness and scoped
native comparisons pass. Evidence: `analysis/patrol-full-go-summary.json` and
`analysis/patrol-local-refresh.json`. Public deployment remains deferred.

## Resource-depot refresh, 2026-11-09

App/helper/workers use W2 simulation revision **31**; save format remains **17**.
Delivery and Return Cargo choose depots by traced eligibility/footprint distance
before route planning. Refineries accept matching regions anywhere in their
footprints. Approach routing and full mine entry/exit lifecycles remain partial.

All six rooms were empty immediately before refresh. All eight endpoints on
4289–4296 return HTTP 200. W2 simulation prefix is `85548c042150`; W1 remains
`82e1f23f8282`. Account/social/ladder file hashes are unchanged; no records were
reset. Restart already-open Arena clients to match the refreshed workers.

Configured checks pass **109 top-level / 330 Go tests and subtests**, no failures,
**414.248 seconds**, with only the optional corpus skipped. All 11 source packages
pass; Arena/W1/W2 counts are 6/8/101. Go vet, streaming tests, the final build and
scoped native tools pass. See `analysis/depots-full-go-summary.json` and
`analysis/depots-local-refresh.json`. Public deployment remains deferred.

## Ground resource-route refresh, 2026-11-09

App/helper/workers use W2 simulation revision **32**, save format **18**.
Ground gold source/return and gold/lumber depot approaches use native orders
23/24 with target goals, one-tile arrival and cached routing. Failed routes
preserve cargo without remote mining/deposit; blocked workers retain idle
retaliation/flee behavior. Mine containment and entry/exit scheduling remain open.

All six rooms were empty immediately before refresh. All eight endpoints on
4289–4296 return HTTP 200. W2 prefix is `486864be8e9a`; W1 remains `82e1f23f8282`.
Account/social/ladder files have unchanged checksums; no records were reset.
Restart already-open clients to match the refreshed workers.

Configured validation passes **110 top-level / 335 Go tests and subtests**,
**428.575 seconds**, no failures, with only the optional corpus skipped. All 11
source packages pass; Arena/W1/W2 counts are 6/8/108. Go vet, streaming tests,
the final build and scoped native comparisons pass. Evidence:
`analysis/harvest-routes-full-go-summary.json` and
`analysis/harvest-routes-local-refresh.json`. Public deployment stays deferred.

## Gold-mine containment refresh, 2026-11-09

App/helper/workers use W2 simulation revision **33**, save format **19**.
Working gold miners become map-absent while retaining army membership; exit
restores the same ID through the recovered search and 25-visit hold. Surrender
also retires hidden miners. First-entry animation and depot/oil containment
remain incomplete.

All six rooms were empty immediately before refresh. All eight endpoints on
4289–4296 return HTTP 200. W2 prefix is `0f1edf3d438c`; W1 remains `82e1f23f8282`.
Account/social/ladder checksums are unchanged; no records were reset. Restart
already-open clients to match the refreshed workers.

Configured validation passes **111 top-level / 340 Go tests and subtests**,
**434.424 seconds**, no failures, with only the optional corpus skipped. All 11
source packages pass; Arena/W1/W2 counts are 6/8/118. Go vet, streaming tests,
the final build, 13 scoped native comparison tools and native/combat/campaign
harness pass. Evidence: `analysis/mine-full-go-summary.json` and
`analysis/mine-local-refresh.json`. Public deployment stays deferred.

## First mine-entry sequence refresh, 2026-11-09

App/helper/workers use W2 simulation revision **34**, save format **20**.
Workers visibly enter before hiding/reserving; the old occupancy releases while
the sprite steps toward the mine. Command locking, invalidated entries and
mid-entry saves are connected. Snapshots carry a bounded logical entry tile
separately from sprite pixels, including observer/replay projection. General
approach handoff/reservation timing and depot/oil containment remain incomplete.

All six rooms were empty immediately before refresh. All eight endpoints on
4289–4296 return HTTP 200. W2 prefix is `b1e12e993746`; W1 remains `82e1f23f8282`.
Account/social/ladder checksums are unchanged; no records were reset. Restart
already-open clients to match the refreshed workers.

Configured validation passes **111 top-level / 340 Go tests and subtests** in
**435.132 seconds**, with no failures and only the optional corpus skipped.
All 11 source packages pass; Arena/W1/W2 counts are 6/8/125. Go vet, streaming
tests, the final build, 14 scoped native comparison tools and the native/combat/
campaign harness pass. Evidence: `analysis/mine-entry-full-go-summary.json`
and `analysis/mine-entry-local-refresh.json`. Public deployment stays deferred.

## Ground depot lifecycle refresh, 2026-11-10

App/helper/workers use W2 simulation revision **35**, save format **21**.
Ground gold/lumber depot entry credits cargo once at its second checkpoint,
retains the worker hidden for 150 updates, and restores it through native
4x4/3x3 exit geometry with a 25-update hold. Automatic gold return resumes its
queued source job; explicit manual return finishes idle. Hidden workers remain
part of the army and are included in surrender. Online selection drops once
at depot arrival and allows later inspection during the visible entry walk.
Oil containment, timber source routing and full dispatcher/death/list timing
remain separate parity work.

All six rooms were empty immediately before refresh. All eight endpoints on
4289–4296 return HTTP 200. W2 prefix is `cbfd78814b21`; W1 remains `82e1f23f8282`.
Account/social/ladder file hashes are unchanged; no records were reset. Restart
already-open clients to match the refreshed workers.

Configured validation passes **112 top-level / 349 Go tests and subtests** in
**434.782 seconds**, no failures, with only the optional corpus skipped.
All 11 source packages pass; Arena/W1/W2 counts are 6/8/135. Go vet, streaming
tests, the final build, 15 scoped native tools and native/combat/campaign checks
pass. The rebuilt app also passes all eight depot worker scenarios in 11.083
seconds. Evidence: `analysis/depot-work-full-go-summary.json`,
`analysis/depot-work-final-worker-go.jsonl` and
`analysis/depot-work-local-refresh.json`. Public deployment stays deferred.

## Oil tanker lifecycle refresh, 2026-11-10

App/helper/workers use W2 simulation revision **36**, save format **22**.
Tankers hide at their first entry callback, work for 150 updates in platforms
and delivery buildings, and restore onto free even water tiles with a 25-update
hold. Shipyard/refinery credit is 100/125 oil. Manual/automatic return, no-depot
loaded idle, hidden surrender and legacy/full save support are connected.
Online platform right-click sends Harvest; remappable H/G tanker orders work.
Native naval approaches, queued-order/reorder/AI/death/list behavior and tanker
command-card visuals remain separate parity work.

All six rooms were empty immediately before refresh. All eight endpoints on
4289–4296 return HTTP 200. W2 prefix is `df4ab290bd23`; W1 remains `82e1f23f8282`.
Account/social/ladder file hashes are unchanged; no records were reset. Restart
already-open clients to match the refreshed workers. Full W2 simulation ID:
`df4ab290bd23cf0b54383e2de6613445f044ac12c49d5558b9b80bbdcdad8c7e`.

Configured validation passes **113 top-level / 368 Go tests and subtests** in
**472.2 seconds**, no failures, with only the optional corpus skipped.
All 11 source packages pass; Arena/W1/W2 counts are 6/8/148. Go vet, three streaming
tests, the final build, 16 scoped native tools and native/combat/campaign checks
pass. Eighteen new live-worker oil cases cover both factions and surrender.
Evidence: `analysis/oil-work-full-go-summary.json`,
`analysis/oil-work-focused-go.jsonl` and `analysis/oil-work-local-refresh.json`.
Public deployment stays deferred.

## Tanker resource-route refresh, 2026-11-10

App/helper/workers use W2 simulation revision **37**, save format **23**.
Tanker Harvest/Return/automatic legs use native target goals, 20-direction cache
refills, two-tile waypoints and two-tile arrival range from legal even naval
anchors. Source/depot containment and deferred routing from an exit remain
connected. Blocked legs cannot reserve or credit remotely. Pending/warm/mid-step
route saves validate. Legacy/interrupted odd-anchor legs retain their old helper
until a legal naval exit; original logical reservation/interruption timing,
full queued-order/AI/death/list behavior and command-card visuals remain open.

All six rooms were empty immediately before refresh. All eight endpoints on
4289–4296 return HTTP 200. W2 prefix is `ac7b4fb6dcf4`; W1 remains `82e1f23f8282`.
Account/social/ladder file hashes are unchanged; no records were reset. Restart
already-open clients to match the refreshed workers. Full W2 simulation ID:
`ac7b4fb6dcf4a563384c837b678862fc7ce5cf3a2882772e2c1d26ffda785d28`.

Configured validation passes **114 top-level / 375 Go tests and subtests** in
**476.247 seconds**, no failures, with only the optional corpus skipped.
All 11 source packages pass (Arena/W1/W2 6/8/156), plus Go vet, streaming tests,
final build, 17 scoped native tools and native/combat/campaign checks. Six new
64x64 route cases and the prior 18 oil-worker cases pass. A separate 128x128
Human voyage also passes with a larger tick allowance. Evidence:
`analysis/oil-routes-full-go-summary.json`, `analysis/oil-routes-large-go.jsonl`
and `analysis/oil-routes-local-refresh.json`. Public deployment stays deferred.

## Oil delivery target-loss refresh, 2026-11-11

App/helper/workers use W2 simulation revision **38**, save format **23**.
Manual and automatic oil delivery reselect a ready same-region depot when the
current target is removed. Cargo and manual/source-return policy survive;
without an eligible depot the tanker idles loaded. Queued exit delivery and
arrived target-loss boundaries use the same helper. No serialized fields were
added. Original early logical reservation and command checkpoint timing remain
on the existing sprite bridge and are not established by the decision trace.

All six rooms were empty immediately before refresh. All eight endpoints on
4289–4296 return HTTP 200. W2 prefix is `755336116947`; W1 remains `82e1f23f8282`.
Account/social/ladder hashes are unchanged; no records were reset. Restart open
clients to match the refreshed workers. Full W2 simulation ID:
`755336116947741e747b444a0bf6ec7e51663560dc22f30f3ed52048fc57ec8e`.

Configured validation passes **115 top-level / 384 Go tests and subtests** in
**526.722 seconds**, no failures, with only the optional corpus skipped.
All 11 source packages pass (Arena/W1/W2 6/8/160), plus Go vet, streaming tests,
final build, 18 scoped native tools and native/combat/campaign checks. Eight
new worker cases destroy the current shipyard with demolition units during
delivery and check replacement/no-replacement behavior. Evidence:
`analysis/oil-retarget-full-go-summary.json`, `analysis/oil-retarget-focused-go.jsonl`
and `analysis/oil-retarget-local-refresh.json`. Public deployment stays deferred.

## Tanker reservation/checkpoint refresh, 2026-11-13

App/helper/workers use W2 simulation revision **39**, save format **24**.
Tanker Move/resource legs reserve even logical tiles before sprite movement,
advance/commit at walking-script checkpoints, and preserve an in-flight step
across Stop/Move/Harvest/Return changes. Blocked retries and depot-loss timing
use the same controller. Saves and worker/observer/replay projection preserve
logical and visible positions; enemy snapshots redact command/goal details.
Legacy odd imports, commands during economic exit holds, first pre-commit command
combinations, other movers and broader AI/death/list/session behavior remain open.

All six rooms were empty immediately before refresh. All eight endpoints on
4289–4296 return HTTP 200. W2 prefix is `e4357e17e596`; W1 remains `82e1f23f8282`.
Account/social/ladder hashes are unchanged; no records were reset. Restart open
clients to match the refreshed workers. Full W2 simulation ID:
`e4357e17e596d75d88c9013051e65fba214affe82ed0b52bd040db5ef53c8c52`.

Configured validation passes **116 top-level / 393 Go tests and subtests** in
**635.391 seconds**, no failures, with only the optional corpus skipped.
All 11 source packages pass (Arena/W1/W2 6/8/171), plus Go vet, streaming tests,
final build, 19 scoped native tools and native/combat/campaign checks. Eight new
walking-command cases and 32 previous oil-worker cases pass. Evidence:
`analysis/tanker-steps-full-go-summary.json`, `analysis/tanker-steps-focused-go.jsonl`
and `analysis/tanker-steps-local-refresh.json`. Public deployment stays deferred.

## W2 exit-hold command pass - 2026-11-13

Tanker exit holds now survive task replacement. Stop/resource commands retain
the native delay; human Move caps the remainder at ten, then commits at the
checkpoint with wait three. Animation, positions, orders, live goals, cargo and
oil totals agree in 432 original cases / 9,972 post-exit visits, plus 66,096
repeated contained-work history comparisons. PROJECT_STATUS.md records captures
and supplied-state boundaries. Save format is 25; W2 simulation revision is 40.

Source suites pass 6/8/173, including twenty complete navigation/hold save
checkpoints. Twelve new actual-worker scenarios pass. Configured Go suite:
117 top-level / 406 tests and subtests pass in 663.699s; only the
optional corpus skips. All 20 scoped native tools, native/combat/campaign harness,
Go vet, Python checks and final build pass. Local refresh checked six empty
rooms, eight HTTP 200 endpoints and unchanged account/social/ladder hashes.
W2 simulation prefix: `3b1ef612578b`. Restart open clients for the refreshed workers.

Initial pre-commit combinations, repeated commands and parent loss during holds,
remembered source policy after interruption, other movers, full AI/death/list
behavior, command-card visuals and complete audiovisual sessions remain open.

## W2 initial/repeated tanker queue pass - 2026-11-13

Stop now queues without resetting the interpreter before the first order commit,
using the same helper for HUD and worker commands. Move caps supported tanker
script waits at ten, including blocked walking waits. Later commands replace
queued Stop. Native comparisons pass 1,728 queue cases / 19,176 updates and 432
exit-hold replacement cases / 6,984 post-exit updates (plus repeated contained
histories). PROJECT_STATUS.md records captured dependencies and supplied state.
Save remains 25; W2 simulation revision is 41.

Source suites pass 6/8/176, with 24 complete save checkpoints. Twelve new actual
worker command-batch cases pass. Full configured suite: 118 top-level / 419
tests and subtests in 715.141s, no failures; optional corpus only skipped.
All 21 scoped native tools, replacement trace run, native/combat/campaign harness,
Go vet, Python checks and app/helper build pass. Local refresh checked six empty
rooms, eight HTTP 200 endpoints and unchanged account/social/ladder checksums.
W2 simulation prefix: `6a78945c7243`. Restart already-open clients.

Remembered source policy after interrupted trips, parent loss during holds,
broader blocked-wait replacements, idle ship fidget presentation, other movers,
full AI/death/list behavior and complete mission/audiovisual sessions remain open.

## W2 oil memory and exit-hold target-loss pass - 2026-11-13

Stop/Move now cancel the job while retaining a surviving remembered oil source;
later Return resumes collection. Nearby oil commands still commit before entry.
Targets lost during an exit hold remain queued through commit and are validated
at the following checkpoint. Pending held saves accept the lost target. Internal
exit reissue clears its sound byte. Save remains 25; simulation revision is 42.

96 complete delivery/exit comparisons cover 18,704 original updates; 72 target-loss
cases compare 2,016 post-exit visits plus 11,016 repeated contained histories.
Four actual-worker cases return to another extraction after Stop/Move; eight
demolition cases assert target death during the hold. The old Stop-then-Return
"manual" cases now correctly require source resumption. Source suites pass
6/8/179, including 30 complete save checkpoints. Full Go suite: 120 top-level /
433 tests and subtests in 923.917s, no failures; optional corpus skipped.
All 23 scoped native tools, extra replacement run, native/combat/campaign checks,
vet, Python checks and build pass. Local refresh checked six empty rooms, eight
HTTP 200 endpoints and unchanged account/social/ladder hashes. W2 prefix:
`311091f9306d`. Restart open clients.

PROJECT_STATUS.md records capture/supplied-state limits. Source loss before
reissued Return, death during contained work, depletion, broader blocked-wait
replacements, idle ship presentation, other movers, full AI/death/list behavior
and mission/audiovisual acceptance remain open. Older discarded source references
cannot be recovered from cargo alone. Public deployment remains deferred.

## W2 dead-source/depletion/contained-release pass - 2026-11-15

Dead remembered sources survive Return until exit admission validates them.
Entry preserves cargo flags rather than inventing a return flag. The last oil
load delivers once, then stays idle; destruction of either platform or depot
releases its contained tankers on their next update. Release checkpoints survive
saves; exhausted platforms use the existing retirement/selection/bookkeeping path.
Legacy delivery policy is normalized from cargo on entry. Save remains 25; W2 simulation revision is 43.

Native checks pass 96 dead-source cases / 18,704 updates and 84 final-reservation/
parent-loss cases / 3,930 updates. Source suites pass 6/8/184, with 38 full save
checkpoints and a two-tanker release test. Eight actual-worker cases cover 25-load
depletion, source loss before Return and both contained-parent destruction paths.
Full Go suite: 121 top-level / 442 tests and subtests in 948.650s, no
failures; optional corpus skipped. All 24 scoped native tools, additional trace
runs, native/combat/campaign harness, vet, Python checks and build pass. Six empty
rooms were checked before refresh; all eight endpoints return HTTP 200 and
account/social/ladder hashes are unchanged. W2 prefix: `2239ed15af86`.

PROJECT_STATUS.md records captures, supplied state and exclusions. Multi-source
last-load interactions, larger simultaneous queues, full AI/death/list behavior,
other movers, idle presentation and mission/audiovisual acceptance remain open.
Restart open clients. Public deployment remains deferred.


## W2 lumber checkpoint/search pass — 2026-11-15

New timber jobs use native ordered retarget searches, tree-region claims,
animation checkpoints, chopping sound/RNG and terrain mutation. Depot exits
retain the queued remembered tree; idle loaded workers do not poll for a depot.
Save 26 retains claim/work/sound/RNG; older jobs remain legacy until reissued.
W2 simulation revision is 44, ID prefix `9b7c491b3969`. Restart clients.

512 native searches and 48 arrived chopping sequences / 68,688 updates agree.
Eight worker scenarios cover both factions/four terrain sets, Stop/reissue and
repeated lumber-mill delivery. W2 source suite: 192 tests; three added full-save
checkpoints bring the resource/navigation matrix to 41. Full configured Go suite:
122 top-level / 451 tests and subtests in 950.189s, all pass, optional
corpus skipped. The final save-only validator allowance was checked with source
tests and a rebuilt worker run after that suite. All source packages, 25 scoped
native tools, native/combat/campaign harness, vet, Python checks and build pass.
Six rooms were empty before refresh; eight endpoints return HTTP 200 and
account/social/ladder hashes remain unchanged.

See [PROJECT_STATUS.md](PROJECT_STATUS.md) and
[maintenance/README.md](maintenance/README.md) for exact capture limits and
evidence. Ground reservation/interruption scheduling, full shared random-stream
consumers/mixer behavior, repair/follow, interacting resource/death/AI lifecycles
and complete original sessions remain open. Public deployment remains deferred.


## W2 repair work/Stop pass — 2026-11-15

New repair jobs use order-27 target caches and original animation checkpoints,
not four HP every simulation update. Building credit is shared: one gold and
one lumber on every second successful callback. Completion, resource loss and
target loss resolve at work checkpoints; Stop queues and prevents another heal.
Save 27 preserves repair phase/queued Stop and target credit; old jobs remain
legacy until reissued. W2 simulation revision is 45, ID prefix `d20b7bbbc9d4`.

864 arrived original sequences / 37,368 updates agree across both factions,
three building types, speed modifiers, cargo, credit and terminal/Stop states.
Six real-worker cases check full repair/shared costs, exact normal-speed Stop
followed by restart and two-worker resource exhaustion. W2 source suite: 200
tests, with 44 resource/navigation/hold full-save checkpoints. Full configured
Go suite: 123 top-level / 458 tests and subtests in 886.717s, all pass;
optional corpus skipped. All source packages, 26 scoped native tools, the native/
combat/campaign harness, vet, Python checks and app/helper build pass. Six rooms
were empty before refresh; eight endpoints return HTTP 200 and account/social/
ladder hashes are unchanged. Restart clients. Public deployment stays deferred.

[PROJECT_STATUS.md](PROJECT_STATUS.md) and
[maintenance/README.md](maintenance/README.md) record capture limits and evidence.
Arrival and upstream worker sound are supplied; playback/render/warnings are
captured. Ground reservation/approach and broader replacement scheduling,
aggressor/owner/AI interactions, resource-source memory across repair orders,
actual warning/audio presentation, noncombat follow and full original sessions remain open.
