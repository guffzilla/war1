# Original-game multiplayer parity evidence

This tracks the multiplayer-relevant original-game work. A passing comparison
establishes its recorded scenario, not an entire category. Multiplayer transport,
lobby extensions and dedicated-server features are separate from original-game parity.

## Warcraft II trained-unit exits, 2026-11-25

Simulation revision 50 uses the original building perimeter for training exits.
Both factions' authoritative worker snapshots placed the two newly trained
workers at their respective Town Halls' west exits on the open test map.
Original placement comparisons and remaining limits are in [project status](PROJECT_STATUS.md).

## Warcraft II production dispatcher, 2026-11-20

Training and research use building-script checkpoints, rather than incrementing
on every simulation update. Original comparisons cover 400 normal/shortened
starts and 25,600 updates in isolated single-producer scenarios; research
admission and completion callbacks are supplied or stubbed. Four real-worker
training and two research cadence scenarios pass. The configured backend suite
passes 124 top-level tests / 465 tests and subtests, with the optional local map
corpus and social fixtures skipped. Multi-producer callback ordering and full
original completion effects remain open.

W2 simulation revision is 49, save format is 28, and the protocol number is
unchanged. Both client and server must run matching revisions. The idle local
service was refreshed to the rebuilt executable; WAN and live two-client match
acceptance remain separate.

## Warcraft II training food admission, 2026-11-17

New player and AI training commands now enforce the recovered food check before
payment. The authoritative count includes contained living miners, depot workers,
tankers and passengers. Farms add four capacity and completed town halls add one;
the enhanced admission limit is 200. Queued products reserve no food, and accepted
products finish even after capacity drops or another producer uses the last slot.
Blocked spawning retains the existing full-refund behavior.

Native comparisons cover 9,680 admission cases and eight supplied completion/
refund sequences. Four installed-worker cases cover both factions' full-capacity
rejection and concurrent products. The full configured Go run passes 123 top-level
tests / 462 tests and subtests, with optional map-corpus/social-fixture checks
skipped. This does not establish whole-session production or AI parity.

W2 simulation revision advances from 45 to **46**, so clients and workers need
the rebuilt executable and matching simulation ID. Protocol number and save
format (27) are unchanged. Existing accepted saved training continues; only new
admission changes. Original production checkpoint timing and AI farm planning
remain open. See [PROJECT_STATUS.md](PROJECT_STATUS.md).

## Current assessment, 2026-11-05

Shared authoritative multiplayer is implemented for both engines, with Server,
Direct Connect/LAN, eight player seats, teams, casual observers, ranked parties,
recovery, authored-map sharing and replay downloads. The main configured Go
worker integrations pass. This does not establish original-game parity.
See [PROJECT_STATUS.md](PROJECT_STATUS.md) for the current matrix and
[AUDIT.md](AUDIT.md) for exact results and known failures.

Warcraft I's broad self-check now passes after fixture repairs. The streaming
full dispatcher run passes 216 cases / 321 views / 391,330 matching ticks. Both
optional local restart harnesses now pass. W2 online group selection and allied
chat are connected, and its erroneous double animation advance is removed. New
original traces cover 26 steady-animation cases / 3,328 ticks, including loaded
workers, and 96 advanced-town-hall research prerequisite cases. W2 still lacks
several player orders, contained-worker lifecycle parity and full scheduler
transition comparisons.

The table and dated native totals below principally describe **Warcraft I**
recorded comparisons, not full W2 verification. Historical implementation notes
must not be read as the current authoritative transport's limitations.

## Historical legacy TCP lobby extension (2026-10-24)

This section records the older W1 TCP comparison path. It is not the current
Server/Direct Connect/LAN HTTP gateway. Its protocol-9/disconnect statements are
historical. Current authoritative protocol 2 supports reconnect and individual
surrender, as described above.

Implemented in the W1 `lobby.odin`, `lobby_scenario.odin` and legacy transport:
2–8 independent human slots; host map/speed/resources/army/seed/shared-vision controls;
per-player names, factions, teams and readiness; lobby/in-game Everyone/Allies
chat; connection-bound identities; per-peer loading/readiness barriers; setup
fingerprint; and deterministic multiplayer starts on selected original terrain.
Team relations, eight owner fog fields, wall/road ownership, player-color markers
and global team victory are handled for active lobby matches. Local menus do not
pause the shared simulation. Disconnects stop the match. Protocol is version 9.

Runtime ownership now has nine entries: eight players plus a neutral owner for
lobby matches. Legacy campaign IDs/table formats retain their five-owner layout;
resource, upgrade, depot, score and AI storage have widened capacity. Save format
69 carries the wider arrays; the JSON decoder permits shorter older arrays.
Multiplayer saving/loading remains disabled. The shared 200-entity cap remains.

Build and whitespace checks pass. No live multi-client run or tests were performed
for this implementation. The native comparison totals below are historical results
from before this extension and do not verify the new lobby/transport behavior.
Lobby matches use new multiplayer rules where the original supports only two fog
fields or campaign relations; this is not an original eight-player parity claim.
Outstanding networking includes live verification, desync detection/recovery,
reconnects, discovery/matchmaking, host migration and a dedicated server.

| Area | Current evidence | Remaining work |
| --- | --- | --- |
| Visibility | Original two-human fog dispatcher matrix: both owners, every mobile order, several sight sizes, friendly/hostile/no targets, repeated dispatches and map edges. Both local-player projections are checked, including fresh-field visibility used by command authorization. Far Seeing owner fields, mana and effect allocation are compared from both views. | Building/mine sources, death/containment transitions, overlapping sources, persistent exploration versus targeting/rendering, and full simulation timing. |
| Crowded movement | Six-unit bottleneck and opposing six-unit crossing scenarios compared with both owners human controlled. Existing routes, movement and occupancy comparisons remain available. | Larger groups, repeated group orders, moving entity targets, formations, map edges and sustained congestion. |
| Combined combat | Six- and twelve-unit human-versus-human melee/ranged/caster scenarios, selected catapult duels, friendly safety/impact, moving targets, pending Stop/Move and target death. | Larger populations, additional layouts/unit mixes, combined statuses and spells, repeated orders and remaining death/retarget interactions. |
| Spells/effects | Individual spell/status/summon traces; elemental/scorpion allocation failures and partial allocation; selected shared-target healing/armor, Raise Dead corpse contention and capacity limits, and interrupted Rain/Poison combat. Effect-pool comparisons cover Rain with 0/1/2/4/98 free slots, catapult exhaustion/release, and concurrent Rain/Poison allocation. | Other mixed casts, corpse layouts/caster orders, partial allocations and effect sources, repeated interruptions and remaining lifecycles. |
| Production/capacity | Two producers complete concurrently for the same/different owners, including full/one-free-slot competition, reversed owner order, natural summon expiry and slot reuse, cancellation and refunds. Food admission, farm/Hall construction, completed structure death and unit death have native comparisons. Selected score/loss timelines also match. | More producers and production kinds, overlapping research/construction, additional lifecycle variants, score migration and other command-time eligibility. |
| Economy/construction | Selected resource/repair/construction comparisons plus two/four-worker shared mines and forests, both-owner competition, last-load/last-tree contention, per-worker retargeting, selected Stop/Move interruptions, worker death and shared-site destruction. | Larger worker populations, other mine/forest layouts, repeated or combined interruptions and losses, simultaneous build jobs and additional terrain/footprint variants. |
| Match initialization | Explicit seed input is available to the custom-map loader; original startup matrix comparison covers placement products, factions/armies and final gameplay RNG state. | Runtime slot identity, loader callbacks/counters, arbitrary seeds/settings, two-human startup overrides and full session identity/data checks. |
| Commands | Existing grouped transport commands and selected Stop/replacement/retaliation timelines; repeated mixed-group Move/Attack/Stop and worker Harvest/Repair/Return traces include formation offsets, native dispatch jitter, target changes/death and casting interruptions. | Further worker group cases, delayed/depleted-target admission, other command classes, selection/admission states, longer repeated sequences, original input/packet scheduling and complete rejection cases. |

## Historical compared pass (2026-10-24)

The dispatcher was rerun on October 24; fog and startup totals below retain the
October 21 comparison results.

- Fog: 5,376 compared player views and eight Far Seeing views pass. Corrected
  cross-player exploration leakage, moving 5x5 stencils/markers, remote-owner
  visibility reconstruction and owner-specific Far Seeing.
- Simulation: 216 original scenarios pass in 321 case/player-view runs across
  391,330 matching replay ticks. The 105 two-human-control cases pass from
  both player perspectives. Corrected ally notification/attack retarget dispatch,
  Rain of Fire intro/reset/release phases and committed attacks on newly dead targets.
- Startup: 192 cases / 9,504 active entity records pass with explicit seeds,
  including zero and 0xffffffff; full runtime slot/counter initialization is open.
- Allocation: full shared entity-pool training/summons and two-slot partial
  scorpion allocation match.
- Food and purchase admission: 204 registration views and 108 sequential
  multiplayer training requests match original registration/purchase calls.
- Lifecycle food/score: 18 scenarios / 36 player-view runs / 50,400 ticks pass.
- Shared resources, including interruptions and order chains: 24 scenarios /
  48 player-view runs / 89,200 ticks pass.
- Combined battles/catapult interactions: 12 scenarios / 24 player-view runs /
  21,800 ticks pass.
- Shared spell targets/corpses: 11 scenarios / 22 player-view runs / 26,200 ticks
  pass, including occupied-slot snapshots throughout final corpse release.
- Group orders: eighteen scenarios / 36 player-view runs / 39,000 ticks
  pass with original Move/Attack/Harvest/Repair/Return group dispatch; Stop uses
  individual native setters.

## Effect dispatch correction (2026-10-22)

The original scans the 100 effect slots in order and allocates impact children
immediately. New children in later slots advance during that same tick; children
in reused earlier slots wait until the next tick. The Odin update now follows
that scan and gives explosions their original hidden intro flag.

The pool comparisons record active slot identity, kind, callback stage, position,
animation PC/wait/frame and Rain/Poison counters alongside combat and RNG state.
Eight pool scenarios pass from both player views: 16 runs / 9,500 matching ticks.
Synthetic fixtures reserve the two shared building flames and occupy other slots
with real sparkle scripts given an initial wait of 255. They cover allocation
failure, partial allocation, expiry and slot reuse; they do not establish every
effect constructor, raw record field, rendering or mixed audio behavior.

## Concurrent production and food (2026-10-22)

Seven two-producer scenarios pass in 14 player-view runs / 19,600 matching ticks.
At simultaneous completion, the earlier native slot wins the last free entity
record; the losing producer receives its full refund. Reversing owner order
retains slot priority. A scorpion's natural decay/death releases a slot that is
then reused for training. Pending cancellation and owner-specific resources are
also compared. These dispatcher fixtures exercise purchase callbacks directly;
they do not establish every input/packet eligibility path.

Separate original registration and purchase traces exposed three multiplayer
food errors: Town Halls/castles were missing their one-food contribution, kinds
19–31 incorrectly consumed food, and pending jobs incorrectly reserved food.
Those rules are corrected. Registration covers kinds 0–50 for both owners;
sequential purchase cases cover no food, Hall/castle/farm combinations,
below/at/over-cap populations, exempt creatures and repeated busy-producer
requests. Both local-player views call the real multiplayer training function.
Purchase error localization returns a nonzero sentinel; the original population
and resource guards remain active. Other request prerequisites remain separate
work; selected construction/death timelines are covered below.

## Construction, death and score (2026-10-22)

Eighteen lifecycle scenarios pass from both player views: 36 runs / 50,400 ticks.
Food is compared before dispatch and after every tick. Farm/Hall construction
for each faction adds food at completion (tick 1,062 in these scenarios).
Completed farms, Halls and castles lose food at death start, while their
footprints and shared slots follow their later cleanup checkpoints. Normal and
food-exempt unit deaths and destruction of an occupied unfinished site are
also included. Native constructor, construction, registration and death routines
remain real; the direct construction-completion audio output is isolated.

Four scenarios additionally compare score totals, shared score pool and unit/
building loss counters every tick. They exposed early construction credit and
late unit-loss accounting. New construction now receives score at completion;
unit loss is recorded at death start. Unfinished-site destruction retains the
killed worker's primary site pointer. All compared lifecycle states then match.

These cover fresh lifecycle state. Credits already awarded by older recreation
saves are retained; their exact historical correction is not established. Other
score interactions, cancellations and more simultaneous lifecycle transitions
remain open.

## Shared resources (2026-10-22)

Eight resource scenarios pass in 16 player-view runs / 42,000 ticks. Comparisons
include each worker's cargo, containment, retained target, work counter, owner
resources/deliveries/score, script, position and occupancy, plus gameplay RNG,
wind and the affected forest tile/flag region. Cases cover two-worker mine
cycles, four-worker depletion, both owners sharing a mine, two/four-worker tree
contention, both owners harvesting a forest and competition for the last tree.

Mine exhaustion now clears every contained miner's primary target, matching
00509fc0 before the mine death callback. Approaching workers whose mine has died
consume their arrival/idle callbacks without resetting the original path cursor.
Forest retargeting preserves the displayed frame and resumes work in the same
visit when the replacement tree is already in range. With no replacement tree,
idle entry also retains that frame. These differences were found in original
dispatcher comparisons, not inferred from desired behavior.

The fixtures use synthetic layouts and resolved harvest orders. They do not
establish original input scheduling, all map layouts, mixed audio or a live
two-process session. Larger populations and additional interruption patterns remain
open.

## Shared-resource interruptions (2026-10-22)

Eight additional scenarios pass from both player views: 16 runs / 31,200 ticks.
Two miners share a mine while one dies inside, the mine is destroyed, the depot
is destroyed with one worker inside and another approaching, or a carrying
worker receives Stop/Move. Two workers share a three-tree row while one receives
Stop/Move or dies. The other worker continues through the recorded resource
cycles. Worker state, owner totals, terrain, occupancy, scripts and gameplay RNG
are compared every tick.

Three runtime corrections follow the original routines: death preserves a
contained worker's hidden state and structure target; invalid depot arrival
clears the primary without resetting the route cursor; pending Stop retains the
return depot until its animation checkpoint. A replacement order clears that
retained depot immediately. The pending target is stored in normal runtime
state, with validation for its transition flag.

Commands and deaths are injected through the original order/death routines.
These cases do not establish input/packet timing, deaths caused by an integrated
battle, every interruption checkpoint, save/resume behavior or live network play.

## Resource order chains (2026-10-22)

Eight additional two-worker scenarios pass from both player views: 16 runs /
16,000 ticks. Returning workers receive repeated Stop, Stop then Move, Move then
Stop, or depot destruction during pending Stop. Approaching miners receive Stop,
repeated Stop, Stop then Move, or mine destruction during pending Stop. The other
worker continues its recorded resource cycle.

Approaching miners now retain their mine primary until the pending Stop reaches
its animation checkpoint, matching 0050a600 and 0050a2f0. Replacement orders
discard that retained primary immediately. The existing return-depot behavior
and the new mine behavior are represented in runtime state and save validation.
Save/resume comparison remains open.

Four exploratory raw injections delivered Stop/Move directly to hidden workers
inside mines/depots. Those internal states differ: the original can leave a
worker contained after its pending order replaces the exit callback; Odin's
internal stop helper releases it. They are excluded from the accepted-command
scenario total. Separate native group-dispatch captures confirm that Move skips
hidden workers of both kinds 2 and 3; Odin's player/network command guards also
reject contained workers. Full original packet admission, including stale Stop
commands, remains unverified. The raw probes remain local evidence of that limit.

## Combined battles and catapult impacts (2026-10-22)

Twelve additional scenarios pass from both player views: 24 runs / 21,800 ticks.
They cover a twelve-unit melee/ranged/caster layout with catapults, a four-unit
catapult duel, moving allies/targets, catapult Stop/Move and target death, worker
escape from melee, and friendly splash damage for both owners. In the splash
cases a worker enters the impact region after launch and dies at tick 68. These
cases compare the resulting food, score and loss counters as well as combat,
movement, effects and RNG. The twelve-unit layout's friendly safety guards
prevent catapult fire there; the separate duel and splash cases exercise stones.
Some actors deliberately use 1,000 HP to sustain the recorded interactions.

Two timing corrections follow the native dispatcher: an out-of-range human
melee unit can requeue order 8 and initialize its attack script in that same
checkpoint visit; a walking worker that retreats from an aggressor likewise
initializes the new walking script immediately. Both previously retained an
inactive or completed old animation instead.

The synthetic maps use the real original dispatcher, animations, targeting,
damage, effects, occupancy and seeded gameplay RNG with the existing output
stubs. Commands/deaths are injected at the routine boundary. The comparisons
do not establish every battle layout, packet/input scheduling, rendering,
mixed audio, save/resume behavior or a live two-process session.

## Shared spell targets and corpse contention (2026-10-23)

Eleven scenarios cover two casters raising the same corpse (same/different
owners), two corpses, pending Stop/Move, allocation failure and one remaining
entity slot, raised-corpse cleanup, simultaneous Heal/Unholy Armor on one target,
and interrupted casting alongside a persistent Poison Cloud. All compare combat,
effects, spawns, food, score/losses, scripts, occupancy and gameplay RNG. Casts
are injected below UI/research/packet admission; both local views are checked.

Raise Dead now hides the consumed corpse while retaining its slot and decay
script until normal release, and emits its direct positional cue without
allocating a sparkle. Final corpse removal no longer adds a second unit loss.
The cleanup case runs 4,500 ticks and includes final release at tick 3,706.
Allocation snapshots include every occupied entity slot: the corpse remains
allocated through tick 3,705 and is removed at tick 3,706 while the skeleton stays.
Full-pool Raise creates nothing and charges no mana; one free slot permits one
skeleton while both corpse records remain allocated.

Score scaling now sums owners 0–3, following the original four-counter loads;
neutral corpse counters are not opposing forces. Target-bound spell sparkles use
the native sprite pixels/extents instead of tile centers. Lingering damage can
register a dead caster as aggressor until target validation runs. Registration
also uses the victim's relation row and the original status mask for its existing
aggressor. A separate 500-case original-only registration matrix covers
asymmetric relations and live/dead/contained/reserved source/victim states;
it is a routine/formula comparison, not 500 additional Odin scenarios.

The native harness additionally isolates Raise Dead's direct mixer call at
004e8614; corpse scanning, placement, allocation and dispatch remain real.
Mixer behavior, full input admission, older-save correction and live networking
remain unverified. These scenarios do not establish all corpse or spell behavior.

## Repeated mixed-group orders (2026-10-23)

Six scenarios pass from both player views: 12 runs / 11,400 ticks. They cover
mixed-speed movement through a narrow gap, repeated target changes, close-range
attacks, replacing a cast, opposing owner groups, and map-edge destination
clamping. Original Move/Attack actions execute 004f2ee0 with a fixed selected
pointer array; Stop calls each selected unit's original order setter. Scripts,
positions, ownership/occupancy, combat, effects, food/score and RNG are compared.

Move/Attack now clear the aggressor pointer and retain the original group marker
until pending-order dispatch, where one gameplay RNG draw sets a 1–8 tick script
wait. Local and network application use that same behavior. Explicit entity
Attack now initializes order 3/suborder 6, or pending order 6 when already in
range, through a shared helper. Replacing an attack no longer runs the old attack
callback at its checkpoint; the original skips it when a pending order exists.
Committed animation effects retain their separate execution/suppression rules.
Invalid attack targets still consume their arrival callback and enter Stop
without prematurely resetting the path cursor.

The group marker is stored in unit save data, with a false default for older
saves; save/resume has not been compared. Additional group command cases and input,
selection, packet admission/transport, and live networking remain open. These
fixtures supply resolved groups/targets and do not establish those layers.

## Worker group commands (2026-10-23)

Eight additional original dispatcher scenarios cover repeated mine harvesting,
in-range harvest, return orders during walking and beside the depot, replacement
forest harvesting, repair replacement, destroyed repair targets and both owners
sharing a mine. All eight match from both player views: 16 runs / 17,200 ticks.
The original October 23 run used the Odin network validator/application for
seven cases and direct helper injection for forest destinations. The October 24
rerun routes all eight through grouped packet encoding/decoding and command
validation/application; owner-1 packets also pass host authorization.
These are synthetic routine-boundary comparisons, with the existing output stubs.

Local/network worker orders now retain the original group delay and clear the
aggressor pointer. Immediate range success consumes the work suborder before the
interrupted script finishes. Range uses the committed logical cell, and mine
projection is retained for remembered harvest coordinates and later depot exits.
Invalid repair approach initializes its arrival script before stopping at the
following checkpoint, preserving the path cursor. Explicit local Harvest clicks use the
existing group destination calculation; ordinary right-click retains the clicked
tree coordinate, as traced below.

Remaining command scope includes delayed/depleted-target admission, UI selection,
entry/contained-worker rejections, no-depot Return, other command classes, original
packet scheduling and live sessions. Neither these fixtures nor their passing
results establish complete command parity or save/resume behavior.

## Explicit forest Harvest versus right-click (2026-10-24)

The original 004f2ee0 has two paths. With an explicit 004ec5f0 callback,
Harvest uses per-axis group formation offsets and map-edge clamping. With a null
callback, 004ecd60 selects the contextual action; 004f3107–004f3118 then restores
the original click coordinate for callbacks other than Move. Local contextual
forest harvesting now follows that second path instead of spreading destinations.

Network explicit Harvest carries resolved x/y separately from the clicked tree
cell, using a dedicated forest flag and the existing argument field. Validation
checks the clicked tree rather than requiring the resolved destination itself to
be a tree. Application clips that resolved destination through the native worker
setter. Ordinary right-click keeps its existing unspread coordinate representation;
mine commands retain entity IDs. This is recreation protocol version 7, not a claim
to reproduce the original wire encoding; both peers need the updated build.

Four new original dispatcher scenarios cover contextual harvesting, four workers
spread over more than four tiles, map-edge explicit harvesting and two owners
issuing explicit Harvest on the same forest. Together with the previous forest
replacement case, five forest scenarios pass from both views: 10 runs / 13,600
ticks. The full group subset passes 18 scenarios / 36 runs / 39,000 ticks. Forest
packets use actual encoding/decoding, command validation/application and owner-1
host authorization. Positions, scripts, occupancy, per-worker resources, affected
tree tiles/flags and gameplay RNG match. Existing output stubs remain in place.

These routine-boundary scenarios supply selected members and click coordinates.
They do not establish UI hit testing/selection, source-click validation after
network delay or tree depletion, rejected entry/contained orders, original packet
scheduling, save/resume or a live two-process session.

## Completion requirements

- Record the original executable routine, inputs, stubs and source hash for each native comparison.
- Preserve entity order, gameplay RNG, resource totals and lifecycle state when fixing a difference.
- Check both player perspectives; local UI, camera or audio must not change shared simulation outcomes.
- Keep original assets and non-redistributable traces out of Git/deployment.
  Establish which test code/tooling and safe fixture metadata can be versioned;
  the current blanket exclusions are a reproducibility gap.
- Do not mark a category complete until its remaining scope above has been resolved and the evidence recorded.

Current commands, numerical results and failures are maintained in [AUDIT.md](AUDIT.md).

## W2 ship transport integration, 2026-11-07

General six-passenger boarding/unloading is now connected to the shared offline/
authoritative simulation, command admission/application, desktop controls, cargo
portraits, save format 10 and owner/observer snapshots. Enemy snapshots omit cargo
and carrier order metadata. Real-worker voyages cover both factions/all tilesets;
separate siege tests cover loaded-ship destruction. Source cases check persisted
manifests, duplicate/foreign IDs, orders to hidden passengers, Stop and projection.

Original routine comparisons cover boarding eligibility/range/slot mutations,
exit search and regions, mana/buff progression while hidden, cargo-card predicates
and installed icons. Their exact captured dependencies and totals are recorded in
maintenance/README.md. This does not establish the complete native shoreline path
solver, original order/packet scheduling, allocator/death timing, mixer behavior
or Human-10 rescue/delivery mission equivalence. Arena uses its existing route
planner and retains the campaign compatibility helper separately.


## W2 shoreline movement integration, 2026-11-08

The shared offline/authoritative simulation now uses the ported shoreline line
gate and native departure-anchor search, with 640/384 original comparisons.
The checked destination predicate selects the carrier phase; an order-31 shore
exit retains its final goal before reissuing sailing. Normal open-water voyages
use the ship mask, rather than using the shore mask for the complete route.

Eight real-worker faction/tileset voyages additionally check departure order 31,
Stop without deferred resumption, sailing order 3, retained six-passenger cargo
and opposite-shore unload. The two ship-loss scenarios remain passing.
Save format 11 retains the phase/goal; simulation revision 23 requires matched
client/helper/worker builds. The underlying A* route, destination normalization,
full native dispatcher and Human-10 rescue behavior remain outside these proofs.


## W2 transport destination coordinates, 2026-11-08

The shared simulation now consumes original `004ef210`/`004d9a70` coordinate
normalization and `004d9910` clipping, backed by 2,560/320/640 native comparisons.
An inland click resolves to a shoreline in the requested land region using native
line and spiral rules, not a nearest-route coast heuristic. Static terrain remains
separate from the live SQM occupancy overlay. Both offline and worker intentions
use this same implementation. Actual-worker voyages now click well inland on the
opposite landmass before landing. Simulation revision 24 requires matching
client/helper/worker builds; save format remains 11. Native waypoint generation,
full scheduling/moving-target behavior and campaign rescue remain unverified.


## W2 transport blocked-route integration, 2026-11-08

Both offline and authoritative transports now freeze at occupied waypoints instead
of animating through the old route after a failed replan. The ported retry nibble,
1/15 waits, cache invalidation/moving-ally wait and fifteenth-failure idle decision
match 576 original routine cases. Ninety-six supplied-no-route handler decisions
cover idle/boarding-platform/unload/reissue outcomes. A valid coordinate intention
is admitted before path construction is resolved. This supersedes the preceding
pass's failed-route rejection policy.

Actual-worker channel cases cover both factions, loaded cargo, a blocker entering
an already planned route, no overlap/drift and resumed travel under a new Move.
The existing eight voyages/two carrier losses also pass. Save format 12 persists
pending waits/rebuilds/idle and reads previous saves; simulation revision is 25.
Native waypoint generation, full checkpoint/queue cadence, moving-target timing,
AI/aggressor-dependent blocked behavior and campaign rescue remain incomplete.


## W2 passive point-planner integration, 2026-11-08

Generic authoritative/offline transport point routes now use the recovered native
planner instead of A*: direct ray, two edge searches, simplification, 20-direction
cache and scratch cleanup. Native cache refills retain the final destination and
cargo. Original routine comparisons pass 768 complete constructions, 47 structure
footprint grids and 294 arrival predicates; planner callees are not captured.

Both factions pass a real-worker loaded voyage across a 128 map with cache refills
and an island detour, alongside the eight standard voyages/two blockage/two loss
cases. Save format 13 retains stride/cache metadata and reads previous saves;
simulation revision 26 requires matching clients/helpers/workers. Passenger ground
routes, other unit planners, logical reservation/checkpoint timing and follow/
campaign rescue remain open. Physical collision admission still uses Arena's
motion bridge, including intermediate checks between coarse logical waypoints.

## W2 explicit ground coordinate Move, 2026-11-08

Windowed and authoritative player ground Move share original destination clipping,
20-direction caches/refills and blocked-step retry decisions on maps with complete
native region/mask data. Ordinary Move does not use A* on this path. Both cached
and newly selected waypoints are admitted before pixel animation; blocked steps
freeze. Save **14** retains final goals/caches/retries; simulation revision **27**
requires matching clients/helpers/workers.

The new checker passes 1,536 original point-planner entry/cache/SQM cases, 10,240
occupant predicates and 384 complete coordinate Move admissions, with no captured
callees. Another 768 ground blocked-step cases capture script initialization only.
Policy cases include computer, invisibility and aggressor inputs, but only explicit
player ground Move is connected to this runtime path. Four real-worker cases
(two factions, fighter/worker) traverse a 128 map around water, replace a Move and
Stop. Barrier tests check physical exclusion, not an A* admission rejection.

Attack/harvest/follow and other-unit routes, maps without complete native region/
mask data, logical reservation/checkpoint timing and AI runtime wiring remain
separate work. These are routine/scenario results, not whole-session parity.

## W2 ground attack-move and initialized planner rows, 2026-11-08

Ground coordinate attack-move uses original clipping and 20-direction caches on
initial and resumed legs. The clicked memory survives clipping/combat and is
clipped again when reissued. Missing-route immediate idle retains memory without
continuous retries; queued completion follows the original cooldown/near-goal
rules. Two real-worker factions fight through an enemy-blocked one-tile corridor,
refill, resume and stop; the previous A* admission rejected this case.

An initialization error in the preceding movement ports is corrected: fallback
address `00919668` is relationship row 15, initialized to ones by `004d6a60`.
Historical zero-row comparisons described artificial inputs, not live defaults.
The corrected fallback and secondary player row now feed ground Move, workers
and transports too. Stationary surface occupants block passive planning, while
the recovered moving/queued-ally exceptions remain distinct from step admission.
An original-initialization trace and full initialized-policy planner comparisons
pass; original setup/reissue comparison capture scopes are in PROJECT_STATUS.md.

Save 15 preserves order identity, pending coordinate orders and idle memory;
simulation revision 28 requires matching builds. Targeted/follow/Patrol/harvest
routes, non-ground/incomplete-map routes, other status lifecycles and original
reservation/dispatcher cadence remain separate work. This is scoped movement
parity evidence, not whole-session acceptance.

## W2 ground targeted pursuit, 2026-11-08

Manual and automatically acquired ground attacks now use native orders 9/12's
target-pointer cache policy on complete maps, replacing the A* attack-tile search.
Original building-footprint/shore-region goals and target-rectangle marking feed
the planner. Movement retains a valid cache when the target moves, updates its
live goal and invalidates on arrival; admission and exhaustion still govern
refills. Native ground attack range uses the same target-goal geometry.

Manual pursuit now drops a reference that loses visibility. Its former early
shortcut skipped that check and could follow a hidden target. The new native
comparisons cover 2,048 goal/range pairs, 1,536 full target-pointer plans/cleaned
SQM grids, 192 warm-cache retentions and 2,048 target-validity decisions, with no
captured callees. Six real-worker cases cover moving targets and escaping mounts.

Save 16 retains/validates stable target IDs and reads previous saves. Simulation
revision 29 requires matching clients/helpers/workers. Runtime non-ground and
incomplete-region/mask pursuits retain their previous paths. Native logical
reservation, full status/AI/aggressor blocked behavior and dispatcher/list cadence
remain separate acceptance work; these comparisons are not whole-session parity.

## W2 ground Patrol, 2026-11-08

Order 5 now uses recovered clipping, initialized relation rows, native 20-entry
waypoint caches, refill and guarded step admission on complete ground maps. The
arrival callback swaps the destination with the actual arrival position, rather
than maintaining a fixed pair of requested endpoints. Combat resume restores
remembered coordinates, re-clips travel and sets a 40-tick cooldown. Immediate
idle retains memory without polling for another route.

**576** full admissions/clips, **576** supplied arrival callbacks (no captures),
and **288** remembered resume paths (only script initialization captured) pass.
The initialized-point planner, including order 5, retains its passing scope.
Four new actual-worker faction cases pass round trips/Stop and combat/resume;
the existing Patrol/Stand Ground case also passes. All **95 W2 source tests**
pass. These do not execute the full original animation/order dispatcher.

Save 17 preserves native Patrol metadata and reads previous saves with their
legacy Patrol behavior. Simulation revision 30 requires matching builds.
Harvest/noncombat follow, non-ground Patrol/pursuit, logical reservations, full
status/AI/aggressor blocked decisions and dispatcher/list timing remain open.

## W2 resource-depot selection, 2026-11-09

Gold/lumber/oil delivery and explicit Return Cargo now use recovered resource-
depot eligibility and footprint distance before route search. Refineries check
all footprint cells for a matching region; ground depots compare the anchor.
An unreachable selection does not trigger a remote deposit or an implicit
replacement by a farther depot. Approach routing remains Arena's A* helper.

**2,048** complete original selectors with native owner-list allocation pass
without captured dependencies. Another **1,024** supplied cases agree through
the Odin adapter, comparing selection separately from path success. Six new
source cases and four actual-worker faction/delivery scenarios pass. The latter
require a longer detour to the nearer native footprint and the correct bank
increase, including Stop/Return Cargo.

Original creation-list tie handling is represented; ownership-transfer list
reordering is still missing. Mine containment/entry/exit, complete harvesting
route/state behavior and native reservation/animation timing remain open.
Simulation revision is 31; save format remains 17.

Harvesting acceptance inventory for the next trace passes:

| Transition | Current evidence | Still required |
|---|---|---|
| Depot eligibility/distance | Original selectors, supplied lists/regions, Odin adapter and real-worker delivery checks pass. | Ownership-transfer list chronology and complete original sessions. |
| Travel to source/depot | Ground gold source and gold/lumber return orders 23/24 now use native goals, cache refill and arrival checks; named worker integrations pass. | Timber/repair/non-ground approaches and original reservation/dispatcher timing. |
| Mine entry | Both checkpoint visits, visible walk with occupancy release, later reservation/hide, mine vision, command locking and mid-entry saves are connected; supplied committed entries and second-entry visits are compared. | Approach-to-entry dispatcher handoff, full selection-list chronology and general reservation timing. |
| Contained work | The 150-update work phase retains HP/army membership; source/save and real-worker checks pass. | Complete original dispatcher/list/checkpoint cadence and control-group lifecycle. |
| Mine exit | Original 3x3/12-step search, queued-goal orientation, occupied exits, 25-visit hold and failed-exit retirement are connected and checked. | Full native death/animation scheduling and session comparisons. |
| Deposit | Ground gold/lumber and oil tanker entry, credit, 150-update contained work, queued return, exit geometry and 25-update hold have scoped native/source/live-worker checks. Legal even-anchor tanker resource legs use traced target caches and arrival rules. | Naval logical reservations/interrupted odd-anchor legs, approach/queued-order handoffs and full interruption/AI/parent-death/list behavior. |
| Repeated cycles | Named workers deliver successfully; source checks include depletion, multiple miners, blocked exits and full hidden-worker save/resume. | Destruction/interruption and repeated-cycle comparisons across the full original lifecycle. |

This is a harvesting-specific inventory, not a complete acceptance inventory
for either game or a basis for a whole-game completion percentage.

## W2 ground resource-building approaches, 2026-11-09

Complete ground maps use original target orders 23/24 for gold-mine approach,
source return and gold/lumber depot delivery, including explicit Return Cargo.
The port connects raw-goal clipping, footprint goal updates, one-tile arrival,
20-direction caches, refill and blocked-step admission. Failure remains separate
from arrival, retaining cargo and preventing remote mining/deposits. Blocked
workers can use idle retaliation/flee behavior without losing their load.

**1,024** original admissions/clips, arrivals and full caches/SQM results pass
without captured dependencies. The connected Odin admission/metadata checker
also passes 1,024 supplied cases. Four new real-worker faction cases cover long
source/return paths and unreachable island mines; four existing depot/manual-
return cases still pass. All **108 W2 source tests** pass. Save 18 records the
new route metadata; simulation revision is 32. These are not full dispatcher
or containment comparisons. Timber source, repair, non-ground approaches,
entry/exit lifecycles and native reservation/animation scheduling remain open.

## W2 gold-mine containment, 2026-11-09

Working miners are now absent from map occupancy, selection, command admission
and acquisition while retaining their HP/population/army status. Human vision
uses the mine footprint/radius, and the mine's occupied frame remains set until
the last occupant leaves. Original 3x3/12-step exit selection, failed-exit
retirement and the 25-visit exit hold are connected. Source checks cover depleted
mines, multiple occupants, blocked exits and full save/resume. Real workers
cover both factions' exit and last-worker surrender without false defeat.

256 supplied second-entry visits and 512 exits agree with the pinned original
within recorded capture boundaries; this excludes first-entry animation and
full dispatcher/death scheduling. Source suites now include 118 W2 tests.
Save 19 validates hidden/exit state; simulation revision is 33. Depot/oil
containment, logical reservations and full native session cadence remain open.

## W2 first mine-entry animation, 2026-11-09

Order 25 now runs its visible script step before hiding/reserving. The worker's
old occupancy is free while its logical tile advances and its sprite walks.
Original commit/checkpoint timing, slow/haste, command locking and invalidation
branches are connected. Save 20 resumes the mid-walk checkpoint; revision is 34.

192 supplied committed-entry sequences / 3,408 updater visits compare with the
connected controller. Visibility/selection/temporary vision/depletion/retirement
and final render callbacks are captured. Seven new source cases bring W2 to 125;
live-worker containment cases require visible entry and rejected Stop, and the
existing eight resource-route/depot cases pass. Approach-to-entry dispatcher
handoff, general reservations, depot/oil containment and full sessions remain
unproven. See PROJECT_STATUS.md for final regression/refresh results.

## W2 ground depot containment and return, 2026-11-10

Ground gold/lumber delivery and Return Cargo now step into the depot, credit at
the second checkpoint, wait hidden for 150 updates and exit through native
4x4/3x3 geometry with a 25-update hold. HP/army membership, surrender, selection,
occupancy, queued return goals and save/resume are connected. Manual return
stays idle after exit; automatic gold return resumes its native source route.
Timber source approach retains its existing helper after the exit hold.

168 native sequences / 26,130 updater visits pass within documented capture
boundaries. Ten added source cases bring W2 to 135. Eight new real-worker
faction cases pass automatic/manual return, precise containment duration, exit
hold, source resumption and surrender; twelve prior harvesting cases pass too.
Save 21 and simulation revision 35 require matching builds. Oil containment,
source timber routing, full queued-order/reorder/AI decisions and parent-death/
selection-list chronology remain open. These checks do not establish full
session or audiovisual parity.

## W2 oil tanker platform and delivery work, 2026-11-10

Tankers now enter platforms and delivery buildings through the original first
naval callback, stay hidden for 150 updates and exit onto free even water tiles
through a 3x3/limit-12 search, followed by a 25-update hold. Shipyard credit is
100 oil; refinery ownership gives 125. Hidden ships retain HP/army/campaign
membership and participate in surrender. Manual Return ends idle; automatic
work returns to its remembered platform. No depot leaves the tanker idle with
cargo, and a later Return can preserve its remembered source.

234 native arrived-order sequences / 33,102 updater visits pass within the
capture boundaries in PROJECT_STATUS.md. Thirteen added source cases bring W2
to 148, including six full save checkpoints and online/remappable controls.
Eighteen real-worker faction cases pass. Save 22 and simulation revision 36
require matching builds. Naval approaches remain Arena A*, deferred from the
actual exit; original routing/reservations, full queued-order/reorder/AI/parent-
death/list behavior, command-card visuals and full audiovisual sessions remain
unproven.

## W2 tanker resource approach routing, 2026-11-10

Legal even-anchor tanker Harvest/Return/automatic legs now use original-derived
admission clipping, footprint target goals, 20-direction refills, two-tile steps,
destination admission and two-tile arrival range. Blocked legs cannot reserve or
credit remotely; intermediate odd sprite positions cannot become arrival.

768 exact native admission/arrival/cache/SQM cases and 256 chains / 3,260
supplied-anchor visits / 355 cache chunks pass against connected commands and
waypoints, with no captured dependencies. Logical anchors are explicitly moved
after admission; pixel animation, reservation cadence and dispatcher behavior
are outside the trace. Eight added source cases bring W2 to 156, with six full
route save checkpoints. Save 23 and simulation revision 37 require matching builds.

Legacy/interrupted odd-anchor routes retain the old helper until a legal naval
exit. Naval reservation/interruption timing, AI choices, full parent-death/list
chronology, tanker card visuals and complete audiovisual sessions remain open.

## W2 manual/automatic oil delivery target loss, 2026-11-11

Manual Return Cargo now survives removal of its current depot by selecting a
ready same-region alternative, preserving its load and manual return policy.
Automatic delivery preserves its remembered source. With no eligible depot,
both idle loaded; a later Return keeps the correct source policy. Queued exit
and already-arrived target-loss boundaries share this behavior.

96 original decision sequences / 2,336 updater visits cover both factions,
manual/automatic work, shipyard/refinery targets, replacement readiness/region
states and losses before/during a step or on an odd sprite tile. Native death
is supplied and audiovisual callbacks captured. Connected comparison covers
decisions and admission goals using the native decision's supplied logical
anchor. It does not compare Arena movement/reservation timing. Four added source
cases bring W2 to 160; eight live-worker demolition cases exercise actual parent
destruction. Simulation revision is 38; save remains 23.

Original early logical reservations and command/checkpoint chronology remain
open, along with full AI/parent-death/list, card-visual and audiovisual sessions.

## W2 tanker reservations and walking commands, 2026-11-13

Tanker Move/resource orders now reserve even logical destinations before sprite
motion and consume waypoints/commit changes at native script checkpoints.
Walking Stop/Move/Harvest/Return, retry exhaustion and depot-loss timing connect
through the dedicated updater. Saves and worker/observer/replay projection retain
the logical/pixel split; enemy snapshots redact command details. Save is 24 and
simulation revision 39.

576 original sequences / 90,716 updater visits compare connected animation,
logical/pixel positions, occupancy, orders, cargo and goals. Initial orders are
committed; audiovisual/selection callbacks captured, sound byte supplied,
persistent blocking mover supplied and parent death/list removal supplied.
Eleven source cases bring W2 to 171, with 14 full save checkpoints and two ships
crossing. Eight new live-worker command cases and 32 previous oil cases pass.

Commands during exit holds and initial pre-commit combinations, legacy odd
imports, reservations for other movers, full AI/parent-death/list behavior,
command-card visuals and complete audiovisual sessions remain open.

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
