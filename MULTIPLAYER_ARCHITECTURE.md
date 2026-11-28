# Shared Warcraft Arena multiplayer

Original audit: **2026-11-05**, updated through **2026-11-09**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for current implementation, failing checks and verification limits.

## Target player flow

Both games expose the same choices and lobby flow:

| Choice | Account | Transport and host |
|---|---|---|
| Server | Shared Arena Google/Discord identity | HTTPS to an authoritative gateway and game worker |
| Direct Connect | Optional, according to server policy | HTTP(S) over TCP to a named host |
| Local LAN | Not required | UDP discovery, then the same authoritative HTTP protocol over TCP |

All modes use the same lobby/settings/readiness/team/chat message envelope.
The LAN host starts the gateway and worker locally. Server mode runs them on
the operator's machine. Clients submit intentions; workers validate ownership,
advance simulation and return player-filtered snapshots. The old W1 raw TCP
lockstep implementation is a separate comparison path, not the active menu
transport. Original Warcraft II network-protocol compatibility is not implemented.

## Changes made to the common layer

- `shared/network/protocol.odin` defines Arena protocol and game identifiers.
- `game_id` is carried in health, lobby state, LAN announcements, join requests
  and worker replies. `warcraft1` and `warcraft2` are separate game families.
- Gateways reject a join for a different game before redeeming an account ticket.
- LAN discovery is filtered by game. The common query is
  `WARCRAFT_ARENA_DISCOVER_1`; the previous W1 query is accepted only by W1
  gateways, and W1 clients also send it to find older W1 servers.
- The protocol remains version 2 with additive game identity fields. Legacy
  clients/servers without an identifier are W1-only. The helper omits the new
  join field for older W1 servers. Updated gateways require matching updated
  worker identity; deploy gateway and worker together.
- The service's `-game` option selects its worker family. Workers receive
  `--worker-game=...`; their declared identity is checked on every reply.
- The worker JSONL envelope now uses `@arena`; the gateway also understands the
  previous `@war1` prefix. Snapshot contents remain specific to each engine.
- Arena routes W2 worker requests to `warcraft2.Run_Server_Worker`, before SDL
  initialization. The W2 runtime directory comes from `arena.json`; configured
  arguments are defaults and gateway arguments override them.

W1 retains its gateway/client path. W2 has lobby, authoritative rendering/input,
basic/advanced building-card and spell-target paths, plus game-browser/observer
integration, online box/Shift/control-group selection and general ship transport
commands. Further command classes and exact original behavior/timing comparisons
remain incomplete.
See [MULTIPLAYER_LOBBIES.md](MULTIPLAYER_LOBBIES.md) and the current
[PROJECT_STATUS.md](PROJECT_STATUS.md). Real-worker verification is described
below and in [AUDIT.md](AUDIT.md); it does not establish original-game parity.

## Warcraft II worker implemented

- `games/warcraft2/match.odin` owns renderer-independent simulation state and
  stepping. The existing windowed session now calls that same step. Movement,
  combat, production, harvesting, spell timers and construction retain the
  existing engine behavior, including its documented cadence approximations.
- Headless `info`, `start` and `tick` operations use the common JSONL envelope.
  No SDL window, mixer or renderer is initialized. SDL DLL linkage remains.
- The simulation identity hashes the revision, installed rules/script/terrain
  data and generated rule/movement/sprite metadata for all four tilesets.
  PUD files have separate SHA-256 content IDs. Adding unrelated maps, renaming
  files or changing catalog order does not change the simulation identity.
  Clients resolve the selected server map to their local file by content ID;
  readiness rejects missing or different map content. The worker independently
  resolves and confirms that identity when starting the match.
- The map catalog reports separate preplaced-army and starting-location slots,
  plus default races. Hosts choose map armies or one worker per start marker.
  Players can choose either faction; the original UNIT conversion rules map
  paired units/buildings to that faction and preserve heroes/neutral types.
  The catalog accepts installed PUDs and nested My Maps PUD/Arena documents,
  uses wide indices with a 4,096-entry limit and reports invalid maps separately.
  At least two supported player slots are required for the chosen army mode.
  Offline native resource presets exist, but the authoritative gateway currently
  accepts only Map Default resources (`Resources == 0`). Online resource controls
  and original multiplayer setup comparisons remain unfinished.
- Eight occupied human slots, teams, shared vision, per-player resources and
  independent explored/current visibility are represented. Inactive player
  armies are excluded before entity state and counters are initialized. Current victory logic is surviving-team elimination;
  this is not a claim of original multiplayer victory-rule parity.
- Orders are processed from slot 7 down to 0, preserving each sender's order.
  Acknowledgments retain the incoming order indices. Entity IDs are stable
  unit indices plus one. Ownership, target visibility, prerequisites and costs
  are checked in the worker, with gateway sessions supplying the issuer.
- Command numbers match the shared intentions: 1 move, 2 attack, 3 stop,
  4 harvest, 5 repair, 6 build, 7 train, 8 research, 9 cast, 10 return cargo,
  11 cancel construction, 12 cancel training, 13 cancel research; W2 adds
  14 Attack Ground, 15 Patrol, 16 Stand Ground, 17 Demolish, 18 Board Transport
  and 19 Unload. Build/train/research arguments are
  native item IDs; target arguments are entity IDs. Coordinates are tiles.
  Cast flags select `Spell_Target_Mode` (1–17); its argument is a target ID
  for targeted spells. Other commands require zero flags. Unsupported
  intentions are rejected explicitly. W2 walls use ordinary Build (6). Boarding
  carries a visible owned carrier ID; Unload carries zero plus coast x/y, or a
  passenger ID from the issuer carrier's own manifest.
- Casts reuse the local engine's spell handlers, research and mana checks.
  Original multiplayer spell range, approach, alliance and order behavior
  still needs tracing; immediate local-handler behavior is not full parity.
- Views contain current visible entities, own resources/queues/mana/cargo,
  upgrades, last-observed terrain, visible projectiles/effects and sequenced
  recent sounds. Hidden enemy entities and resources are excluded. Sound
  recipients are fixed when the event is observed; sequence IDs support
  deduplication across snapshots.
- The gateway validates W2 settings against that catalog, allocates valid
  slots for the army mode, and exposes the catalog in health/lobby replies.
  Clicking your name/faction in the W2 lobby changes your faction.

## Warcraft II original-code evidence

The local executable exports were inspected read-only. Addresses refer to the
original Warcraft II build analyzed in the adjacent project's Ghidra exports.
Imported symbol names are labels; the observations below come from the actual
decompiled bodies, with assembly available beside them.

| Routine | Observed behavior | Use in the new engine adapter |
|---|---|---|
| `0049ec10` / QueueCommand | Appends command bytes into a bounded outgoing turn buffer; buffer capacity/backlog can defer admission. | Preserve command boundaries, order and bounded queues. Recover each gameplay command before mapping it to an Arena intention. |
| `0049ea20` / ProcessNetworkTurn | Gathers eight slots, returns without advancing when turns are unavailable, then dispatches active slots from 7 down to 0 with slot-to-player mapping and issuer changes; increments the turn counter after processing. | Recover deterministic issuer/slot ordering and the simulation boundary, rather than treating network arrival order as gameplay order. |
| `0049e260` / command dispatcher | Validates lengths before dispatching fixed/variable records. Record 5 increments the per-turn completion counter, which the turn processor requires to equal one. | Trace record semantics and malformed/duplicate handling. Original record numbers are not automatically Arena command numbers. |
| `00497e60` / lobby team handler | Gates on the network context's `+0x18` flag, resolves slot value 8 through the sender mapping, stores the team and refreshes the slot. | Trace the context flag's ownership meaning and map validated team changes into the shared host-controlled lobby. |
| `004a1810` / SyncCheck | Checks a high-nibble-selected entry against a 16-bit value and a low-nibble value. | Trace the associated sync ring and checksum producer before claiming original desync equivalence. |
| `004d1d60` / UNIT loader | In custom/network mode, flag `0x200` selects start markers instead of preplaced player units; neutral records bypass this filter. Each created record goes through a faction conversion table. | Army 0 loads map armies; army 1 converts markers 94/95 to workers 2/3. Exclude closed player records before initializing counters. |
| `0083f578` / `0083f5e8` | Orc/Human conversion tables in executable SHA-256 `1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162`; marker entries map directly to Peon/Peasant. | Use paired-kind conversion only for the observed ranges; preserve hero and neutral kinds. No town hall or extra starting units are invented. |

We can retain original gameplay ordering and rules while replacing the peer
transport with the shared authoritative service. Packet encoding, Battle.net
provider behavior and the meaning of all status bits remain separate traces.

## Work still required for Warcraft II

1. Finish original randomized/fixed start-location policy and victory rules.
   W2 online resource presets and One Worker minimums now pass actual-worker checks. Map armies, marker-only starts and faction conversion
   are implemented; source inspection/build success does not establish runtime parity.
2. Finish native gameplay parity for spell order/range behavior, transport
   loading/unloading, passengers, oil-platform construction and cancellation.
   The local simulation's existing cadence approximations also remain.
3. Finish exact W2 naval route/order scheduling and broader lifecycle comparisons.
   General six-passenger transport play and native wall placement/damage paths
   are connected and checked; isolated routine cases do not prove whole sessions.
   Online group/control-group selection, allied chat and construction cancellation
   are connected and checked. Basic/advanced building cards and spell targeting
   still require full original behavior/range/timing comparison.
4. Add automatic hosted-match allocation and a shared LAN responder. A leased
   directory now lists existing gateways for both games. Separate
   game gateways cannot both bind the same LAN discovery port without a shared
   responder or explicit port configuration.
5. Complete deployment verification for disconnect/rejoin/result handling.
   Ranked account reconnect, authoritative results and game-separated records
   are implemented; no client may award itself a ranked win.

## Command delivery and gateway lifetime

Both client adapters alternate pending snapshots and input requests when both
are available. Only one snapshot may be queued or in flight, and snapshot HTTP
requests have a two-second deadline. Warcraft II accumulates selected-unit
orders into batches of up to twelve, preserving order inside each batch.
Queues remain bounded and report overflow instead of silently discarding input.

The helper assigns increasing per-session command request IDs and retries
uncertain delivery up to three times, with a two-second deadline per attempt.
Retries reuse the same ID and payload. The gateway returns the original queue
sequences for duplicates, rejects reuse with different orders, and never executes
stale IDs after its 128-receipt cache evicts them. Session-token rotation resets
that session's ID namespace. Legacy requests without IDs remain supported but
cannot receive these retry guarantees. Queue acceptance is separate from worker
execution: snapshots carry execution acknowledgments, and both clients display
rejected orders. Execution receipts remain on the gateway until the helper
confirms its highest received sequence with `acks_through` on the next state
poll. A lost snapshot never deletes receipts. Each player is limited to 512
unacknowledged orders, including pending/in-flight execution; a full backlog
rejects new batches explicitly instead of evicting outcomes. Exhausted retries
report uncertain delivery explicitly.

In casual and ranked matches, leaving surrenders only that player's forces.
A disconnected player times out after 45 seconds; the server continues advancing
for other players. Casual hosted players reclaim their seats with a fresh
account ticket. LAN/direct-connect players use a separate private resume secret
saved by the helper in the user's configuration directory. Both flows rotate
the connection token, preserve the army/team and reject expired or surrendered
seats. Helper EOF/crash preserves the reconnect grace period; explicit Leave
surrenders immediately and removes the local resume record. The browser labels
recognized active games Rejoin. Names alone cannot reclaim a seat.
A departing lobby host passes control to another participant.
LAN gateways run as independent hidden processes: closing the hosting client
leaves the gateway and worker serving the remaining participants. The host
computer must remain online. Empty LAN gateways stop after approximately thirty
seconds; this is process independence, not migration to another computer.

## Network verification (2026-11-04)

Go tests cover a lost HTTP response after command acceptance, duplicate/stale
request rejection, one-time execution-ack forwarding, snapshot deadlines,
selected-map readiness, common-map matchmaking and cached catalog recovery.
Installed-worker tests pass for both engines across all five ranked modes, plus
casual leave/timeout and detached LAN gateway lifetime. Additional tests cover
casual rejoin ownership, helper EOF/restart, ranked lease renewal/expiry and auth
restart grace, and receipt recovery after 200 executed orders without polling.
The actual W2 worker catalogs both PUD and Arena maps from a nested My Maps
folder and starts the Arena map by content ID. Odin tests cover Warcraft
II batch boundaries, fair request scheduling and content-ID map resolution.
A two-library worker check confirms that renamed/reordered maps and an extra
unrelated PUD preserve the simulation identity and select the correct map.
These checks do not establish public-WAN/load performance or original-game parity.

## Authored map transport

Worker map metadata includes a private source path for the gateway and a public
format/content identity. Filesystem paths are removed from lobby and health
responses. Private `map_info` operations parse staged maps in separate worker processes.
Start requests bind selected custom files by content ID and private source path;
workers confirm the loaded map ID. Warcraft I authored maps use the existing
editor loader, exclude closed player armies and map neutral ownership into the
network neutral slot. The raw legacy TCP lobby keeps its original byte indices;
the authoritative Warcraft I adapter carries wide map indices separately.

The helper handles map transfer before returning join/state replies. Received
file paths travel only over the local helper pipe; both game adapters register
them before projecting authoritative views. Warcraft II resolves them into its
local map catalog by content ID, and Warcraft I routes authored snapshots to the
received `.wcamap` loader. The per-game shared map folder and `WCA_MAPS_DIR`
override apply to the downloaded cache and uploaded gateway copies.

## Audit update, 2026-11-05

The configured installed-worker suite passes the network/recovery/map/replay
checks above. Two additionally enabled local restart harnesses fail: an obsolete
social-channel expectation and missing W2 client worker configuration. The W1
broad self-check also fails, and its large dispatcher rerun timed out. These are
recorded separately from networking successes in [AUDIT.md](AUDIT.md).
Map transfers now undergo the strict structural policy in [MAP_SECURITY.md](MAP_SECURITY.md)
before native parsing. Neither a matching hash nor a separate parser process is
an OS security guarantee. Automatic gateway process allocation and public
multi-machine deployment acceptance remain unfinished.


## Transport destination update, 2026-11-08

W2 offline/worker transport orders now select the destination using the ported
native coordinate gate, line clipping and land-region-constrained shore search.
The A* route planner runs after this selection; it no longer ranks nearby coasts
by route cost. Simulation revision 24 supersedes revision 23; clients/helpers/
workers need matching builds. Native waypoint and checkpoint scheduling, full
moving-target boarding and campaign rescue comparisons remain open. See
[project status](PROJECT_STATUS.md) for scoped tests and current runtime evidence.


## Transport collision/retry update, 2026-11-08

Transport animation now waits at blocked waypoints instead of advancing an old
path after rerouting fails. Both authoritative/offline paths consume traced native
retry/cache/no-route decisions. Save format 12 persists pending navigation and
simulation revision 25 supersedes 24. The two-faction loaded-channel worker check
covers stopping before a newly entered blocker and a fresh voyage after clearance.
The A* bridge and exact original checkpoint/queue cadence remain incomplete; this
transport guard does not establish all-unit pathfinding/collision parity.


## Passive transport planner update, 2026-11-08

Generic transport point routing now uses the native 20-entry waypoint planner
instead of A*, with cache refills toward the retained goal. Hard-structure SQM
marks are separate from ignorable mobile occupancy. Simulation revision 26 and
save format 13 supersede 25/12; clients/helpers/workers need matching builds.
Ground-passenger/other-unit planners, logical tile reservation and exact checkpoint/
queue timing remain separate work. See [project status](PROJECT_STATUS.md) and
[verification tooling](maintenance/README.md) for original/worker comparison scope.

## Ground Move simulation revision 27, 2026-11-08

Explicit player ground Move now shares recovered clipping and native waypoint
caches between offline input and the authoritative worker. Twenty-entry cache
refills preserve the final goal. Admission freezes blocked movement and is checked
again when the current waypoint is consumed. Original logical reservation before
animation is still separate work. Other order families retain their current routes;
legacy maps without complete region/mask grids also retain previous routing.

Save format 14 persists the ground goal/cache/retry state and reads earlier saves
without that metadata. Simulation revision 27 supersedes 26, so all client/helper/
worker binaries must match. Native policy and actual-worker evidence is documented
in PROJECT_STATUS.md and MULTIPLAYER_PARITY.md. Public deployment remains deferred.

## Coordinate attack-move simulation revision 28, 2026-11-08

Ground coordinate attack-move shares native clipping/cache/refill behavior between
windowed input and authoritative workers. Clicked memory and clipped travel goals
are separate, including after combat. Immediate idle, queued completion and
cooldown-gated reissue are represented separately. Save 15 adds coordinate order
identity, pending-order state and idle remembered-attack state; older saves remain
readable. Clients/helpers/workers must use the matching revision-28 build.

The preceding passive-planner fallback policy was wrong: `00919668` is initialized
relationship row 15, containing ones, not a zero constant. Runtime ground Move,
worker and transport caches now resolve that row plus the player's secondary row.
The new native trace executes relationship initialization before planning; the
older zero-row traces remain scoped artificial inputs. Targeted pursuit, complete
status lifecycles and native reservation/scheduler timing are still unfinished.

## Ground pursuit simulation revision 29, 2026-11-08

Ground targeted attacks share native target-pointer caches between windowed play
and authoritative workers. Stable target IDs connect goal updates to live entities;
manual/automatic policies use orders 9/12. Target movement updates the goal while
retaining a valid cache, and target footprints/shore-region corners drive planning
and ground range checks. Manual targets that leave vision are discarded.

Save format 16 adds validated pursuit target references; older saves remain
readable. Simulation revision 29 requires matching client/helper/worker binaries.
Non-ground and incomplete-map pursuits retain existing routes. Patrol/harvest/
noncombat follow, full status/AI/aggressor blocked behavior and native reservation/
checkpoint/list scheduling remain separate work. Public deployment stays deferred.

## Ground Patrol simulation revision 30, 2026-11-08

Ground Patrol shares native order 5 clipping, initialized relationship policy,
20-direction caches and guarded refill between windowed and authoritative play.
Each arrival stores the actual position as the next return endpoint. Remembered
combat resumption retains that pair, clips the active goal again and uses the
original 40-tick cooldown. Missing-route immediate idle and queued idle differ;
cooldown expiry alone does not restart movement.

Save format 17 records whether Patrol uses this native memory representation.
Earlier saves keep their legacy fixed endpoints. Non-ground/incomplete-map
Patrol keeps its existing route. Matching revision-30 binaries are required.
Native logical reservations, full status/AI/aggressor branches and original
dispatcher/list/checkpoint timing are not established by the routine comparisons
or the four new actual-worker Patrol cases. Public deployment remains deferred.

## Resource-depot selection revision 31, 2026-11-09

Automatic gold/lumber/oil delivery and worker Return Cargo share native depot
eligibility and footprint-distance selection on maps with REGM data. Refineries
accept the worker region anywhere inside their footprint; ground depots use the
anchor region. Route search occurs after selection and cannot silently select
another depot. Missing routes retain cargo without remote deposits.

Simulation revision 31 requires matching app/helper/workers; save format stays
17. Approach paths remain A*. The stable-slot adapter matches native creation
list ties, but ownership-transfer list chronology remains open. Mine containment,
entry/exit timing and native logical reservations are not resolved by this pass.
Original selector comparisons and four actual-worker delivery cases have scoped
coverage; public deployment remains deferred.

## Ground resource approach revision 32, 2026-11-09

Ground gold source and ground gold/lumber return routes use original target
orders 23/24 on complete region/mask maps, for both windowed and authoritative
play. Admission clips the raw goal; live target geometry feeds one-tile arrival
and native caches/refills. Depot choice remains the recovered footprint-distance
selector. Timber source, repair and non-ground approaches remain separate.

A failed route cannot count as source/depot arrival. Blocked tasks preserve cargo,
allow idle retaliation/flee behavior, and can be replaced or explicitly reissued.
Save 18 validates resource target IDs/task agreement and blocked-state metadata.
Previous saves remain readable; matching revision-32 binaries are required.
Full mine/depot containment, entry/exit scheduling and logical reservations are
not resolved by these routine and worker checks.

## Gold-mine containment revision 33, 2026-11-09

Map presence and living-army membership are separate for contained W2 miners.
The authoritative worker omits their entities from map views and rejects commands
while retaining HP/counters and team-alive status. Mine exit restores the same
entity ID, uses the recovered 3x3/12-step search oriented by the queued depot
goal, and holds movement for 25 visits. Failed exits retire once; surrender
includes hidden miners without double-counting transport passenger cleanup.

Human fog receives the mine footprint/radius while occupied. Offline campaigns
also retain contained workers in living-unit objectives. Save 19 serializes and
validates containment/exit wait, and older saves remain readable. Matching
revision-33 clients/helpers/workers are required. First-entry animation/logical
reservation timing and depot/oil containment remain incomplete; scoped native
callbacks and live-worker checks do not prove full original scheduling.

## First mine-entry sequence revision 34, 2026-11-09

W2 authoritative and offline matches share an Entering_Mine phase. A motion
entry stage distinguishes committed/waiting from the visible walk whose old
occupancy has been released. The latter keeps its logical destination separate
from sprite pixels; movement SQM/occupant and fallback route checks omit it.
It remains a visible living entity until the second script checkpoint hides it
and reserves gold. Worker snapshots include a bounded logical entry tile
separately from sprite pixels; online play, observers and replay projection
retain that distinction. All authoritative commands reject order-locked entrants;
offline input/start helpers, Stop and boarding honor the same lock.

The controller uses the recovered three-visit commit delay and walking-script
checkpoint restart/extra visit, with slow/haste timing. Save 20 validates stage,
phase, cargo, live presence and incompatible simultaneous orders. Death clears
entry state. Revision-34 clients/helpers/workers must match. Native sequence
comparisons start at a supplied committed order; the entire approach dispatcher
and depot/oil containment remain separate work.

## Ground depot lifecycle revision 35, 2026-11-10

W2 adds Entering_Depot, Depositing and Exiting_Depot harvest phases. Arrival
starts the shared locked entry script; its second checkpoint credits cargo once
and removes map presence for 150 updates while keeping positive HP, counters
and army membership. Hidden depot workers are included in surrender and offline
campaign living counts; they do not receive the mine-specific fog contribution.

The exit queues return work before selecting its 4x4 town-hall or 3x3 mill
perimeter, restores draw order and holds motion for 25 updates. Manual return
then clears its job. Native pending gold routes remain deferred until the hold
ends; lumber's pending coordinate is used only for exit geometry, after which
its existing timber approach runs. Save 21 validates these states, including the
narrow lumber order-23 coordinate exception while Exiting_Depot. Older saves
remain readable; revision-35 app/helper/workers must match.

The existing mine_entry_stage/mine_entry_tile snapshot fields also carry ground
depot entry, preserving logical and pixel positions for online/observer/replay
projection. Online depot-entry transition clears local selection once, while
subsequent deliberate inspection remains selected. Original queued-order
handoffs and reorders during holds, AI-specific
next-job decisions, oil containment and complete building-death/list effects
remain outside the recorded depot sequence checks.

## Oil tanker lifecycle revision 36, 2026-11-10

Oil jobs share the entry marker and harvest phase infrastructure but use a
dedicated controller. Naval entry hides on its first script callback, reserves
or credits once, and retains positive-HP army membership during 150-update
contained work. Snapshot projection accepts tanker entry and deselects once;
hidden tankers are included in surrender and campaign living counts.

Oil pending-route and clipped-goal fields preserve exit orientation. The native
3x3/limit-12 class-2 search restores the tanker on an even water tile with a
25-update hold. Approach planning starts from that exit after the hold. Manual
Return finishes idle; automatic work remembers its platform. Missing depots
leave loaded human tankers idle, with a valid remembered source available to a
later Return. Save 22 validates these states and adopts older visible-work
checkpoints without reserving twice. Revision-36 app/helper/workers must match.

Online platform right-click now emits Harvest; tanker Harvest/Return reuse the
shared editable bindings and authoritative Return Cargo packet. Naval approach
routes still use Arena A*. Original queued-order dispatch, reorders during the
hold, AI-specific choices, full parent-death/list behavior and tanker command-card
visuals remain separate parity work.

## Tanker resource caches revision 37, 2026-11-10

Resource orders 23/24 now share target-cache infrastructure between ground
workers and oil tankers. Native tanker admission requires full SQM/REGM and
movement metadata plus a legal even class-2 anchor. It clips with mask 0x903,
uses target-footprint goals, preserves a final target across 20-direction cache
chunks and consumes two-tile waypoints. Tanker arrival range is two tiles.

The pixel bridge does not check arrival while crossing an intermediate odd tile.
Coarse waypoint admission checks the even destination, matching 004ec8d0. Cache
failure marks a blocked harvest leg rather than source/depot arrival. Automatic
delivery target loss returns to depot selection. Exit legs remain deferred until
their 25-update hold ends and are planned from the actual exit.

Save 23 admits/validates tanker resource targets and even two-tile cache paths,
including pending, warm and mid-step checkpoints. Revision-37 clients/helpers/
workers must match. Legacy odd placements and sprite-interrupted odd-anchor legs
retain their previous route helper until a legal naval exit; full original
logical destination reservations/order scheduling are still required to remove
that fallback. Native coordinate traces do not prove those timing behaviors.

## Oil target-loss revision 38, 2026-11-11

Native resource-target validation now sends every lost oil delivery target,
including manual Return Cargo, through one replacement selector. It clears the
stale route, retains cargo/source/return policy and either queues a selected
depot's route or becomes inactive loaded idle. The oil lifecycle invokes the
same selector if a queued exit delivery loses its parent before route admission,
or if a target disappears at an arrived boundary. Selection remains separate
from path success; a replacement does not permit remote bank credit.

Simulation revision is 38; clients/helpers/workers must match. Save format 23
already represents these replacement and loaded-idle states. No wire or save
fields were added. The new native updater trace exposes early logical tile
reservations, but the connected comparison covers replacement/idle decisions
from supplied logical anchors. Arena occupancy and command checkpoint timing
remain on the existing sprite bridge and require a separate controller change.

## Tanker reservation/checkpoint revision 39, 2026-11-13

Native_Motion now carries tanker logical reservation, current-order and pending
Stop metadata independently of visible x/y. motion_tile_anchor resolves the
reservation while active, so SQM occupancy and target/fog queries use the native
destination before the sprite arrives. A dedicated tanker updater runs the
interpreter first, commits queued orders at checkpoints, admits/refills coarse
caches and reserves a destination before another animation step. Walking Stop,
Move, Harvest and Return retain the current step; newer commands replace Stop.
Deaths/effects clear reservation metadata.

Save 24 validates the coordinate/order/offset relationships and resumes pending,
walking, dead-target and retry states. Format-23 saves cannot carry these new
fields. Worker snapshots carry public logical and visible positions; enemy
snapshots redact current order, target, goal and queued Stop. Online validation
rejects malformed reservations before projection; owners/observers retain full
state. Revision-39 clients/helpers/workers must match.

The old sprite bridge remains for unsupported/legacy odd placements until a
legal anchor. Economic exit-hold command interruptions, first pre-commit command
combinations, other movers and full AI/death/list interactions remain separate
controller work. Native updater comparisons have the capture/supplied-state
boundaries recorded in PROJECT_STATUS.md.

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
