# Shared Warcraft Arena multiplayer

Original audit: **2026-11-05**, updated through **2026-11-09**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for current implementation, failing checks and verification limits.

## Target player flow

Warcraft I expose the same choices and lobby flow:

| Choice | Account | Transport and host |
|---|---|---|
| Server | Shared Arena Google/Discord identity | HTTPS to an authoritative gateway and game worker |
| Direct Connect | Optional, according to server policy | HTTP(S) over TCP to a named host |
| Local LAN | Not required | UDP discovery, then the same authoritative HTTP protocol over TCP |

## Changes made to the common layer

- `shared/network/protocol.odin` defines Arena protocol and game identifiers.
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

- Headless `info`, `start` and `tick` operations use the common JSONL envelope.
  No SDL window, mixer or renderer is initialized. SDL DLL linkage remains.
- Eight occupied human slots, teams, shared vision, per-player resources and
  independent explored/current visibility are represented. Inactive player
  armies are excluded before entity state and counters are initialized. Current victory logic is surviving-team elimination;
  this is not a claim of original multiplayer victory-rule parity.
- Orders are processed from slot 7 down to 0, preserving each sender's order.
  Acknowledgments retain the incoming order indices. Entity IDs are stable
  unit indices plus one. Ownership, target visibility, prerequisites and costs
  are checked in the worker, with gateway sessions supplying the issuer.
- Casts reuse the local engine's spell handlers, research and mana checks.
  Original multiplayer spell range, approach, alliance and order behavior
  still needs tracing; immediate local-handler behavior is not full parity.
- Views contain current visible entities, own resources/queues/mana/cargo,
  upgrades, last-observed terrain, visible projectiles/effects and sequenced
  recent sounds. Hidden enemy entities and resources are excluded. Sound
  recipients are fixed when the event is observed; sequence IDs support
  deduplication across snapshots.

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

## Command delivery and gateway lifetime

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

## Authored map transport

Worker map metadata includes a private source path for the gateway and a public
format/content identity. Filesystem paths are removed from lobby and health
responses. Private `map_info` operations parse staged maps in separate worker processes.
Start requests bind selected custom files by content ID and private source path;
workers confirm the loaded map ID. Warcraft I authored maps use the existing
editor loader, exclude closed player armies and map neutral ownership into the
network neutral slot. The raw legacy TCP lobby keeps its original byte indices;
the authoritative Warcraft I adapter carries wide map indices separately.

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

Human fog receives the mine footprint/radius while occupied. Offline campaigns
also retain contained workers in living-unit objectives. Save 19 serializes and
validates containment/exit wait, and older saves remain readable. Matching
revision-33 clients/helpers/workers are required. First-entry animation/logical
reservation timing and depot/oil containment remain incomplete; scoped native
callbacks and live-worker checks do not prove full original scheduling.

## First mine-entry sequence revision 34, 2026-11-09

The controller uses the recovered three-visit commit delay and walking-script
checkpoint restart/extra visit, with slow/haste timing. Save 20 validates stage,
phase, cargo, live presence and incompatible simultaneous orders. Death clears
entry state. Revision-34 clients/helpers/workers must match. Native sequence
comparisons start at a supplied committed order; the entire approach dispatcher
and depot/oil containment remain separate work.

## Ground depot lifecycle revision 35, 2026-11-10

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
