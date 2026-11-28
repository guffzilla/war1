# Project audit and remediation record

## Training exit verification, 2026-11-25

All 420 original W2 training exit comparisons passed with the allocator stubbed.
Six worker scenarios passed against the rebuilt arena executable. See the
[verification tooling](maintenance/README.md) for the trace and comparison commands.

## Latest scoped validation — 2026-11-20

W2 training and research now run at recovered building-animation checkpoints.
Two identity-pinned extended traces compare 400 starts / 25,600 updates against
both the isolated scheduler and actual Match_State. Shortened completion cases
stub original completion effects; concurrency, other state transitions and
whole-game parity remain open. W2 simulation revision is 49 and save version 28.
Arena/W1/W2 source tests pass 6/8/243, the native/combat/campaign and save audit
passes, and the configured Go suite passes 124 top-level tests / 465 tests and
subtests. The optional local map-corpus and social-fixture checks skipped. The
idle local service was restarted; account, ladder and social hashes were unchanged.

## Latest scoped validation — 2026-11-17

W2's resource strip/owner-private food summary and original training food gate
are connected. The gate matches 9,680 original admission cases and eight supplied
completion/refund sequences, with four additional installed-worker cases.
All eleven Odin test packages pass (Arena/W1/W2 6/8/237); Arena checking,
streaming tests and Go vet pass. The full configured Go suite passes 123 top-level
tests / 462 tests and subtests in 485.293 seconds. Optional local map-corpus and
social-fixture integrations skip. W2 simulation revision is 46; save format 27
is unchanged. Production checkpoint timing, original AI farm planning and full
visual/session parity remain open. See [PROJECT_STATUS.md](PROJECT_STATUS.md)
and [maintenance tooling](maintenance/README.md) for evidence boundaries.

## Current disposition review — 2026-11-15

This section supersedes the dated finding dispositions below. The original
2026-11-05 audit and subsequent repair notes remain as historical records; their
failures, missing controls and version numbers must not be read as today's state.
The current feature matrix and prioritized work are in
[PROJECT_STATUS.md](PROJECT_STATUS.md). The status review inspected current source
constants and retained evidence. Subsequent implementation passes add fresh
checks explicitly dated below.

| Finding | Current disposition |
|---|---|
| A01 / A13 | Recorded W1 self-check and full dispatcher comparison pass. The dispatcher result is 216 cases, 321 views and 391,330 matching ticks; it does not establish whole-game parity. |
| A02 / A03 | Merged Windows packaging and integrated W2 installation discovery/preparation have local checks. Independent fresh-machine and non-Windows distribution acceptance remain open. The dated package size below describes that historical artifact only. |
| A04 | The listed Attack Ground, attack-move and supported-card Patrol/Stand Ground omissions are connected. Subsequent demolition, wall combat/construction and general transport play are also connected. Full original command coverage and exact scheduling still require an acceptance inventory and native/session comparisons. |
| A05 | Click/box/Shift/control groups, construction cancellation, connected wall terrain and general six-passenger transport input/worker/projection paths are connected and checked. Exact shoreline routing, full containment/death/slot timing and campaign rescue/delivery remain open. |
| A06 | Steady animation visit cadence and gold-miner map containment/exit are connected and checked within the dated scopes below. First-entry checkpoints are connected within supplied committed-order traces. Ground depot and oil tanker entry/credit/wait/exit are also connected within supplied arrival traces. Tanker Move/resource navigation now connects early logical reservations, animation checkpoints, walking Stop/Move/resource interruptions and target loss within dated updater traces. The dated tanker traces also cover exit-hold interruptions, source-memory returns, source/target loss, final loads and contained-parent release. Reservations beyond this controller, broader handoffs/transitions and complete death/list lifecycles remain incomplete. |
| A07 / A08 / A09 / A15 | Social/ranked restart harnesses, W2 Everyone/Allies input/recipient privacy and authoritative resource settings have passing recorded checks. Real multi-machine/network-condition acceptance remains separate. |
| A10 | Tournament permission/bracket/moderation/persistence regressions exist and pass; automatic game provisioning and match/result/replay binding remain open. |
| A11 | Network map auditing and focused Go parser fuzz smokes exist; native-loader OS sandboxing, sustained native fuzzing and direct-editor input hardening remain open. |
| A12 | Source Odin tests/check tooling and CI definitions exist, and the obsolete tracked executable backup was removed. GitHub CI execution and a complete reproducible native-fixture/tool policy remain unverified. |
| A14 | Public deployment remains deferred at the user's request. Live OAuth/HTTPS, capacity allocation, supervision, WAN/load and independent platform/package acceptance are unfinished. |

### Ground resource-building routes — 2026-11-09

Gold source/return and gold/lumber depot approaches now use recovered ground
target orders 23/24 on complete maps. Native clipping, footprint goal updates,
one-tile arrival and shared caches/refills replace the A* perimeter search for
these legs. Timber sources, repair and non-ground approaches keep prior routes.

Failed routes retain a blocked marker instead of appearing to arrive. This
prevents remote resource reservation/deposit, preserves cargo and permits idle
worker retaliation/flee behavior. Save 18 validates the new target/task and
blocked metadata; simulation revision is 32. Mine/depot containment and entry/
exit scheduling remain unfinished.

Native comparisons pass 1,024 complete admissions/clips, arrivals and full
caches/cleaned grids without captured dependencies; the connected Odin
admission checker also passes 1,024 supplied cases. All 108 W2 source tests
pass. Four new real-worker faction cases cover long routes/unreachable mines,
and the earlier four depot/manual-return cases pass. The first full Go run was
interrupted to repair the blocked-worker retaliation interaction and is not
counted as a completed validation. Final configured results are recorded in
the latest PROJECT_STATUS.md section.

Final configured validation passes **110 top-level / 335 Go tests and subtests**
in **428.575 seconds**, with no failures and only the optional corpus skipped.
All 11 source packages, Go vet, streaming tests and the final build pass. All
eight refreshed local endpoints return HTTP 200; W2 prefix is `486864be8e9a`,
with unchanged account/social/ladder file hashes. Evidence:
`analysis/harvest-routes-full-go-summary.json` and
`analysis/harvest-routes-local-refresh.json`.

### Resource-depot selection — 2026-11-09

On complete region maps, delivery and explicit Return Cargo now choose depots
by recovered eligibility and footprint distance rather than A* path length.
Ground eligibility uses the anchor region; naval eligibility scans the entire
refinery footprint. Selection precedes path search, and failed routes retain
cargo without remote deposits. The existing oil-region fixture was corrected:
changing only the anchor does not invalidate a refinery with other matching
footprint cells.

Original checks pass 2,048 full selector/owner-list allocation cases without
captured dependencies. The Odin adapter agrees on 1,024 supplied selections.
All 101 W2 source tests, the native/combat/campaign harness and earlier scoped
comparators pass. Four actual-worker faction cases cover automatic and explicit
Return Cargo delivery via the longer route to a nearer native footprint.

Revision 31 changes simulation behavior; save format stays 17. Native creation
list ties are represented, while ownership-transfer list chronology remains
open. Depot approach routing, mine containment/entry/exit, complete harvesting
lifecycles and original reservation/animation timing are not covered as fixed.
The new PROJECT_STATUS.md section records final configured-suite/local refresh
results for this pass.

Final configured Go validation passes **109 top-level / 330 tests and subtests**
in **414.248 seconds**, with no failures and only the optional corpus skipped.
All 11 source packages, Go vet, streaming tests and the final build pass. All
eight refreshed local endpoints return HTTP 200, W2 prefix `85548c042150`,
with unchanged account/social/ladder checksums. Evidence:
`analysis/depots-full-go-summary.json` and `analysis/depots-local-refresh.json`.

### Ground Patrol routing — 2026-11-08

Ground Patrol now uses the native order 5 point planner on complete maps, with
20-direction cache refill and guarded admission. Arrival records the actual
position as the next return endpoint. Combat resume retains the remembered
pair, clips the active destination again and sets a 40-tick cooldown. Immediate
idle retains memory without repeatedly rebuilding the same route.

Native checks pass 576 full admissions/clips, 576 supplied arrival swaps with
no captured callees, and 288 resume paths with only script initialization
captured. The initialized-point planner (including order 5), earlier transport/
attack-route/target-pointer tools and native/combat/campaign harness also pass.
All 95 W2 source tests pass. Four new actual-worker faction cases pass repeated
legs/Stop and combat resumption, alongside the existing tactical-order test.

Save 17 distinguishes this Patrol memory from earlier fixed-endpoint saves;
older saves retain their legacy routing. Simulation revision is 30. Non-ground/
incomplete-map Patrol, harvest/noncombat follow, full lifecycle/AI/aggressor
behavior and native reservation/list/checkpoint scheduling remain open. The
PROJECT_STATUS.md Patrol section records the final configured-suite and local
refresh results. This is scoped evidence, not full game parity.

Final configured Go run: **108 top-level / 325 tests and subtests pass**,
**436.052 seconds**, with only the optional corpus skipped. All 11 source
packages, Go vet, fixture-streaming tests and the app/helper build pass. Refresh
returns HTTP 200 on all eight endpoints, W2 prefix `69a36d23b90f`, and unchanged
account/social/ladder checksums. The connected Odin Patrol paths also match 192
card-supported admissions, 192 supplied arrivals and 144 supplied resume cases.
Evidence: `analysis/patrol-full-go-summary.json`, `analysis/patrol-oracle.log` and
`analysis/patrol-local-refresh.json`.

### Ground targeted pursuit — 2026-11-08

Ground manual/automatic attacks now use native target-pointer caches (orders
9/12) instead of the A* attack-tile search on complete maps. Building-footprint
and shore-region goals, target-rectangle scratch marking and ground attack range
share the recovered geometry. `004ebe20` repeats the goal getter, which differs
from raw +84 coordinates for building targets. Valid caches survive target moves;
arrival, collision and exhaustion handle invalidation/refill separately.

The manual-attack shortcut formerly skipped visibility validation. Manual ground
pursuit now discards hidden target references, following original
`004d9e40/004f03b0` decisions. It no longer follows an unseen target's changing
coordinates. Save **16** preserves validated target IDs; earlier saves remain
readable. Simulation revision is **29**.

**2,048** target goal/range pairs, **1,536** full target-pointer planner/cache/SQM
cases, **192** cache-retention cases and **2,048** target-reference gates pass.
No dependencies are captured in those groups. **88 W2 source tests** pass,
including target metadata, cache/range transitions, building/shore geometry,
visibility loss and bounded footprint iteration. Six actual-worker scenarios
cover visible moving targets and mounted escapes across both factions. All
earlier transport/initialized-point/attack-route tools and the native/combat/
campaign harness retain their stated passing scopes.

Final configured Go validation passes **106 top-level / 319 tests and subtests**
in **416.774 seconds**, with no failures and only the optional corpus skipped.
All 11 source packages, Go vet and the final app/helper build pass. Local refresh
returns HTTP 200 on all eight endpoints, W2 prefix `f19aa4282332`, with unchanged
account/social/ladder file hashes. Evidence: `analysis/pursuit-full-go-summary.json`
and `analysis/pursuit-local-refresh.json`.

These are routine and scenario comparisons, not full native dispatcher sessions.
Patrol/harvest/noncombat follow, non-ground pursuit, full status/AI/aggressor
blocked branches and logical reservation/checkpoint/list ordering remain open.
The latest PROJECT_STATUS.md section records final configured-suite and local
refresh results for this pass.

### Attack-move routing and relationship initialization correction — 2026-11-08

Ground attack-move now uses recovered coordinate caches on initial and resumed
legs, retaining the raw clicked goal separately from clipped travel coordinates.
Immediate idle, queued completion and cooldown-gated reissue are distinct states.
Save **15**, simulation revision **28**. Two real-worker faction scenarios fight
through an enemy-blocked one-tile corridor that the former A* admission rejected,
then refill, resume and stop at the destination.

**The previous passive planner policy was wrong.** `00919668` is row 15 of the
`00919578` matrix. Original `004d6a60` initializes it to ones. Earlier zero-row
fixtures verified their supplied inputs but could not establish live defaults.
The runtime now supplies the initialized fallback and each player's secondary
row for Move, workers and transports too. Stationary occupants block passive
planning; recovered moving/queued-ally exceptions are handled separately from
step admission. No original data files were changed.

The new initialized-policy comparison passes **1,536** planner/cache/SQM cases,
**10,240** occupant predicates, **384** coordinate Move admissions and **768**
blocked retries. Original matrix setup executes with only unrelated player
setup, network query and final vision refresh captured. The subsequent planner
calls have no captured dependencies; blocked retries capture script initialization.
Another **576** attack-move admissions have no captures; **2,916** finish/reissue
paths capture only script initialization, and **three** supplied immediate-idle
transitions match. These do not prove full dispatcher sessions.

**81 W2 source tests** pass, including pending caches, idle memory/cooldown,
re-clipping, alliance/status policy, worker and ship stationary-blocker detours,
and save validation. The original open-field worker movement fixture now passes
unchanged. Caster combat/resume fixtures bound random worker escape, preserving
their kill/resume assertions; open-field flee coverage remains separate. All six
transport tools, the initialized policy/attack-route tools and the broader native/
combat/campaign harness pass at their stated scopes.

The final configured Go run passes **104 top-level / 311 tests and subtests** in
**400.015 seconds**, with no failures and only the optional corpus skipped. All
11 source packages, Go vet and the final app/helper build pass. Local refresh:
HTTP 200 on all eight endpoints, W2 prefix `9d7225bc05ed`, unchanged account/social/
ladder file hashes. Evidence: `analysis/attack-route-final-go-summary.json` and
`analysis/attack-route-local-refresh.json`.

Targeted pursuit, Patrol/harvest/follow planners, other order-status lifecycles,
AI/aggressor blocked branches and original logical reservation/checkpoint timing
remain incomplete. Non-ground and incomplete-region legacy routes retain their
existing representation. See the latest dated section in PROJECT_STATUS.md for
final configured-suite and local-refresh evidence.

### Explicit ground coordinate movement — 2026-11-08

Player ground Move commands use recovered destination clipping and waypoint
caches in the windowed client and authoritative worker. Twenty-direction cache
endpoints retain the final goal and refill; blocked steps freeze and use native
retry decisions rather than advancing a stale A* path. The destination marker
uses the retained goal. Save format **14** persists caches/goals/retries; simulation
revision **27** requires matching client/helper/worker builds.

New comparisons pass **1,536** unchanged original planner entries and complete
scratch cleanup, **10,240** occupant predicates, and **384** complete coordinate
Move admissions/clips. None of those groups capture dependencies. Another **768**
ground blocked-step cases capture only script initialization; native other-unit
cached-waypoint lookup executes. The policy cases cover ground/air/ship types,
order flags, computer mode, invisibility and live/dead aggressors. Only explicit
player ground Move is connected by this pass; those cases do not establish AI
order integration.

**74 W2 source tests** pass, including goal retention over six caches, blocking,
surface/air admission, hard-building detours and save metadata validation. Four
actual-worker faction/unit scenarios cross a 128 map around water, replace a
Move and Stop without continuing the old cache. The configured Go run passes
**103 top-level / 308 tests and subtests** in **359.553 seconds**, with only the
optional corpus skipped.
All six earlier transport checkers and the broader native/combat/campaign harness
pass. The local refresh returns HTTP 200 on all eight endpoints, with W2 prefix
`3610a6ae6c0a` and unchanged account/social/ladder checksums. Evidence is in ignored `analysis/point-*.log` and `analysis/point-*.jsonl`.

Ground routing requires complete native region/mask data. Incomplete legacy maps
retain their previous routing. Attack/harvest/follow routes, AI-specific runtime
integration, logical reservations before animation and exact dispatcher cadence
remain open; this is not a complete native movement-session comparison.

### Native passive transport planner — 2026-11-08

Generic transport point routes now consume the port of `004ec6b0` and its complete
planner pipeline (direct line, both edge followers, simplification, 20-entry cache,
cleanup), replacing A*. Refills preserve the final destination. Hard structure SQM
marks are separated from mobile occupancy, and ship-type arrival tolerance applies
on both grid modes. Save format **13**, simulation revision **26**.

**768** unchanged original planner constructions match cache/result/complete SQM
cleanup across 32/64/128 grids, classes 2/3, fine/coarse, obstacle and occupancy
cases. No planner dependencies are captured. **47** hard-footprint grids and **294**
arrival predicates and **384** original step gates match; **69 W2 source tests** pass. Two real-worker 128-map
voyages preserve cargo through refills/island detours. Standard voyages, blocker
and carrier-loss cases pass. Source: [native_waypoints.odin](games/warcraft2/native_waypoints.odin),
[bridge](games/warcraft2/transport_waypoints.odin),
[generator](maintenance/trace_war2_waypoints.py), [checker](maintenance/war2_waypoints/main.odin).
Ignored evidence: `analysis/war2-waypoints.json`, `analysis/waypoint-source.log`,
`analysis/waypoint-focused-final-go.jsonl`, `analysis/waypoint-native-audit.log`.

Scope is passive point destinations with no follow/building target/aggressor and
native neutral relation row. Passenger ground approaches, other unit planners,
logical reservations, exact animation/checkpoint/queue timing, moving-target paths
and Human-10 rescue remain outside full parity. Arena's physical bridge still
checks intermediate cells between coarse logical waypoints. These checks do not
establish a full native movement session or complete original-game parity.

The final gate follows SQM movement masks, permitting air-layer/oil-patch/special
nonblocking marks while rejecting hard structures and surface units. The full Go
run passes **102 top-level / 303 tests and subtests**, no failures, 282.827 seconds;
only the optional corpus skips. Final arrival/mask changes additionally pass a
fresh rebuilt-app transport run (14 worker scenarios, 26.253 seconds). All eleven
source packages, the merged build, six transport checkers and broad W2 native/
combat/campaign checks pass. Arena/W1/W2 source counts are **6/8/69**.

Local refresh: six empty rooms before restart, eight HTTP-200 endpoints afterward,
W2 prefix `0a427b5b8ca2`, all account/social/ladder file checksums unchanged.
Evidence: `analysis/waypoint-full-go.jsonl`, `analysis/waypoint-mask-focused-go.jsonl`,
`analysis/waypoint-mask-build.log`, `analysis/waypoint-other-source.log`,
`analysis/waypoint-local-refresh.json` and adjacent checksums. Complete original-game
or public-release acceptance is not established by this pass.

### Transport blocked-route checks — 2026-11-08

A failed reroute could leave the old route active while the movement interpreter
continued through the obstruction. Transport motion is now gated before animation.
Native retry fields select cache retention/invalidation, 1/15 delay values and a
queued idle at the fifteenth block. No-route intentions are admitted before handler
resolution instead of retaining the previous order. Idle retry counts persist until
a new intention; Stop/replacement/loss clear pending navigation.

The pinned original supplies **576** `004da080` mutations and **96** no-route handler
cases. Scripts/other-unit waypoint lookup and route/exit/order/render dependencies
are captured. AI forest-target/aggressor cases and the full waypoint/dispatcher
pipeline are outside the proof. The five transport checkers pass; **65 W2 source
tests** pass, including movement freezing, moving-ally release, failure limit,
route admission, cargo and save validation. The actual-worker channel test passes
both factions after a blocker enters an already cached route. Eight existing
voyages and both carrier-loss cases also pass.

Save format **12** persists retry/rebuild/pending-idle state, with zero defaults
for older saves. Carrier-loss cleanup preserves living hidden passenger order 36.
Simulation revision is **25**. Native waypoint generation, exact checkpoint/queue
cadence, AI/aggressor-dependent blocked behavior, moving-target boarding and campaign
rescue remain open; the movement guard does not establish collision parity for all
unit types. Source/evidence: [transport_navigation.odin](games/warcraft2/transport_navigation.odin),
[trace generator](maintenance/trace_war2_transport_blocked.py),
`analysis/war2-transport-blocked.json`, `analysis/blocked-source.log`,
`analysis/blocked-focused-final-go.jsonl`, `analysis/blocked-native-audit.log`.
The initial channel fixture blocked path construction before sailing started; the
corrected fixture waits for a cached sailing route before adding its obstruction.

Final configured Go result: **101 top-level / 300 tests and subtests pass**, no
failures, 371.902 seconds; only the optional corpus skips. Go vet, the merged check,
all eleven source packages and final app/helper build pass. Fresh local refresh:
six empty rooms beforehand, all eight endpoints HTTP 200 after gateway startup,
W2 prefix `e6659fa1d225`, all account/social/ladder file checksums unchanged.
The first immediate probe ran before every gateway had bound; the completed
follow-up is recorded. Evidence: `analysis/blocked-full-go.jsonl`,
`analysis/blocked-final-build.log`, `analysis/blocked-other-source.log`,
`analysis/blocked-local-refresh.json` and adjacent checksums. These checks do not
establish full navigation/dispatcher or original-game parity.

### Native transport destination checks — 2026-11-08

Original `004d9910` clipping, `004d9a70` coastal normalization and the coordinate
gate in `004ef210` are now consumed by the shared transport Move/boarding path.
The former radius-6/cost-ranked coast selection is removed. Runtime selectors
receive original occupancy bits through a temporary SQM overlay; blocked native
coordinates do not cause substitution of a cheaper nearby coast. Invalid passenger
anchors are rejected before indexing the selector grid.

Fresh differential results: **2,560** clips, **320** full coastal normalizations,
**640** Move/follow coordinate gates pass. Clip/normalization callees are unchanged;
command-entry cases use idle carrier order 2 and capture the final callback and
order/UI cleanup. Queued/reentrant admission is not compared. Existing
three transport differential checkers still pass. W2 source tests pass **63**
procedures, including inland destinations, correct land region, boarding approaches,
live occupancy, blocked-destination preservation and invalid-anchor rejection.
Simulation revision is **24**; save format remains **11**. Full native waypoint
planning, blocked-route admission/retry, checkpoint scheduling, moving-target follow
and campaign rescue remain open. Evidence: `analysis/war2-transport-goal.json`, `analysis/goal-source.log`,
`analysis/goal-native-audit.log`, [transport_goal.odin](games/warcraft2/transport_goal.odin)
and the [native generator](maintenance/trace_war2_transport_goal.py).

Configured Go run: **100 top-level / 297 tests and subtests pass**, no failures,
352.179 seconds; only the optional corpus skips. The final rebuilt app/helper
passes another transport run (eight inland-click voyages/two carrier losses,
17.159 seconds), including the final invalid-anchor guard checked by source tests.
All eleven Odin packages, the merged type check, Go vet and the W2 native/combat/
campaign harness pass. Local refresh: six empty rooms, eight HTTP-200 endpoints,
W2 simulation prefix `ce567330b0a6`; all account/social/ladder file checksums are
unchanged. Evidence: `analysis/goal-full-go.jsonl`,
`analysis/goal-final-focused-go.jsonl`, `analysis/goal-final-build.log`,
`analysis/goal-other-source.log`, `analysis/goal-local-refresh.json` and adjacent
checksum reports. No complete original-game or public-release acceptance claim.

### Shoreline implementation checks — 2026-11-08

The runtime consumes the checked destination-order predicate, ported shoreline
line gate and original departure-anchor spiral. Shore departure now has its own
order-31/class-3 leg; normal-water sailing resumes under the ordinary ship mask.
Stop/replacement/loss clear deferred travel. Save format **11** preserves this
phase/final goal; simulation revision is **23**. A* waypoint generation,
destination normalization and exact native dispatcher timing remain incomplete.

Fresh evidence: **640** original line gates and **384** original departure
searches match, with no captured dependencies inside those selectors. Both
preceding transport checkers still pass. **61 W2 source tests** pass, including
phase persistence, normal-water masks, replacement/Stop and blocked exits.
Eight real-worker voyages additionally cover order-31 departure, Stop, order-3
sailing with six passengers and opposite-shore unload; two carrier-loss cases
remain passing. The W2 native-derived/combat/campaign harness passes. Evidence:
`analysis/war2-transport-shore.json`, `analysis/shore-source.log`,
`analysis/shore-focused-go.jsonl` and `analysis/shore-native-audit.log` (ignored).
See [transport_shore.odin](games/warcraft2/transport_shore.odin) and the
[trace generator](maintenance/trace_war2_transport_shore.py).

Final configured run: **100 top-level / 297 Go tests and subtests pass**, no
failures, 338.861 seconds; only the optional corpus test skips. Go vet, the merged
type check, all eleven Odin packages and the final app/helper build pass. Recorded
local refresh: eight HTTP-200 endpoints, W2 simulation prefix `c00e03f90442`, all
account/social/ladder file checksums unchanged, no data reset. Evidence:
`analysis/shore-full-go.jsonl`, `analysis/shore-other-source.log`,
`analysis/shore-build.log`, `analysis/shore-local-refresh.json` and adjacent
checksum reports. Neither full original-game parity nor public-release acceptance
is established by these checks.

### Preceding recorded checks — 2026-11-07

- Configured Go run: **100 top-level tests passed / 297 passing tests and
  subtests**, no failures. `TestMapAuditLocalCorpus` skipped because its optional
  corpus was not configured; the skip is not counted as a pass.
- Arena/W1/W2 source tests: **6 / 8 / 59 passing**. Go vet, the W2
  native-derived/combat/campaign harness and the final Arena/helper build pass.
- W2 transport differential checks cover **1,236** boarding/card/timer cases and
  **1,888** exit/construction/cargo cases. Captured route/script/render/sound
  dependencies limit these to routine-level evidence. Actual-worker integrations
  cover eight faction/tileset voyages and two loaded-carrier loss cases.
- W2 source currently identifies simulation revision **22** and save format **10**.
  Full native shoreline planning, order-30/31 dispatcher timing and the separate
  Human-10 rescue helper are not established as equivalent by these tests.
- The recorded local refresh checked eight endpoints on ports **4289–4296**,
  all HTTP 200, with W2 simulation ID prefix `ea65b62acba8`. Account/social files
  and ladder standings/matches were unchanged; only the map catalog changed.

Evidence retained locally, excluded from Git: `analysis/transport-full-go.jsonl`,
`analysis/transport-native-audit.log`, `analysis/war2-transport.json`,
`analysis/war2-transport-exit.json`, `analysis/transport-local-refresh.json` and
its adjacent before/after checksum reports. Source paths include
[transport.odin](games/warcraft2/transport.odin),
[transport_exit.odin](games/warcraft2/transport_exit.odin),
[transport integration tests](server/transport_integration_test.go),
[savegame.odin](games/warcraft2/savegame.odin) and
[server_worker.odin](games/warcraft2/server_worker.odin).

**Neither original game has established complete parity.** The retained evidence
supports specific comparisons and play loops, not a percentage of the complete
games or a public-release claim.

## Historical updates

The sections below retain the versions and results recorded on their stated dates.

## Local controls update — 2026-11-06

The user chose to defer VPS/DNS/public authentication setup and continue locally.
The existing database was preserved while the local service was refreshed.
Auth, shared social, directory and W1/W2 casual/ranked services are healthy and
listening on **127.0.0.1 only**, ports 4289–4294. No remote deployment was made.

W2 construction cancellation is now connected through its visible Cancel icon,
editable Cancel hotkey and authoritative intention **11**. Original 004ee6a0
traces cover **96 cases**: unfinished/live/structure eligibility, rounded 75%
gold/lumber refunds, multiplayer-only oil refunds and builder unlink/wakeup.
Destruction and exit placement are stubs in that trace; their full native
lifecycles remain outside its proof. The implementation calls the existing
native builder placement helper and excludes walls from the ordinary building
death effect, following the 004ee380 branch.

The real W2 worker test authors a map with custom native costs of 70 gold,
90 lumber and 50 oil, builds a farm, rejects another owner's cancellation,
refunds **52/67/37**, rejects a second refund and successfully builds again at
the same site. This exposed and fixed a route-arrival error: the eight-pixel
tolerance could complete a waypoint on the preceding logical tile and cause a
builder to replan forever. Arrival now also requires the requested logical tile.
This is a checked functional correction, not a new claim of full native pathing.

Validation:

- Cancel card screenshot inspected; both the mouse Cancel click and Escape pass
  through the actual SDL input loop, remove the structure, refund resources and
  consume the command without opening the pause menu.
- All nine Odin packages pass; W2 reports **20** test procedures. The merged app
  builds, Go vet passes, and all **82 configured top-level Go checks / 191
  test/subtest events** pass in 91.291 seconds. The optional PUD corpus check
  skips without its path; no skipped check is counted as a pass.
- Broad W2 native/combat/campaign checks, the 26-case/3,328-tick steady dispatcher
  comparison and the 96-case research prerequisite comparison still pass.
- W2 simulation revision is now **12**. Clients, helper/gateway and workers were
  rebuilt together. The historical 2026-11-05 package is revision 11; the current
  local executables contain these revision-12 changes.

Local evidence: `analysis/local-full-go-2026-11-06.jsonl`,
`local-construction-cancel-2026-11-06.log`, `local-odin-2026-11-06.log`,
`local-war2-native-2026-11-06.log`, `local-final-build-2026-11-06.log`,
`war2-construction-cancel.json` and the construction Cancel card/click/key PNGs
and logs. Original traces and generated images remain ignored.

A05's construction-cancel omission is resolved. General transport, A04's other
missing orders, full worker containment/lifecycle comparisons, tournament server
binding and native-parser OS sandboxing remain open. Public deployment is deferred,
not represented as completed or a prerequisite for continued local development.

## Remediation update — 2026-11-05

The baseline audit below is retained as history. Subsequent working-tree fixes
have changed these results; current unresolved work is in PROJECT_STATUS.md.
This update does **not** claim full parity or public release readiness.

| Finding | Current status and evidence |
|---|---|
| A01 | Resolved fixture failure. `--selfcheck` exits 0 through all 24 initial missions, actual food-cap/cost/training boundaries, save validation, movement, original battle oracle, mana and live projectile/resumption/capacity checks. Fixtures now initialize the native script, IDs, slots, grid and valid mission state. No food-cap rule was relaxed. |
| A02 | Merged package implemented and manifest verified: Arena with both engines/editors, helper, SDL, FFmpeg, required rank/medal art, preparation source and a pinned offline runtime. The 20261105-184030 artifact contains 231 manifest/accounted files, 164.8 MiB unpacked / 68.5 MiB zipped. Independent fresh-machine acceptance remains open. |
| A03 | W2 Scan/Browse/confirm and staged preparation are integrated. A clean isolated profile was prepared using only packaged tools and the owned installation; visible progress, cancellation/retry, saved-location reuse, intro and title menu were checked. System Python is unnecessary for players. Non-Windows preparation packaging remains open. |
| A05 | Online click/box/Shift and ten control groups are implemented, with ownership/liveness/fog/invisibility/observer, box exclusions and Shift-toggle tests. Construction cancellation and general transport remain open. Wall kinds 103/104 already flow through ordinary Build; native connected-wall/terrain equivalence remains unverified. |
| A06 | Original 004eea80 traces confirm one steady interpreter visit per unit/projectile per simulation visit. Removed blanket 2x movement/projectile updates and connected loaded-worker wait handling. All 26 cases / 3,328 ticks pass; order-transition callbacks and complete worker containment/depot lifecycles remain outside this trace. |
| A07/A08 | Both opt-in local social/ranked restart harnesses pass. Public/DM histories are queried separately with unrelated-user privacy checks; the W2 test bridge now has the actual worker/data/map-library configuration. |
| A09 | W2 Enter/Tab Everyone/Allies selection is connected. Keyboard behavior and both games' gateway allied/observer recipient exclusion pass. |
| A10 | Partial. Added tournament permission/report/dispute/moderation/restart, 2–64 entrant/byes/correction and round-robin regression checks. Fixed failed-start roster mutation through shared slices by staging a deep copy. Automatic game provisioning/result/replay binding remains open. |
| A11 | Open OS/native isolation work. Added focused Go Arena/PUD parser fuzz targets; bounded smokes pass 66,364 Arena and 252,320 PUD executions. These do not sandbox or fuzz the native engine loader. |
| A12 | Odin test source is no longer ignored; local check tooling and Windows/Linux source CI are added. The obsolete tracked executable backup is removed. GitHub execution, redistributable native-fixture policy and full tool coverage remain open. |
| A13 | Resolved runner limit. `maintenance/run_parity.py` streams the original 706,602,544-byte fixture without altering expected fields. Fresh result: **216 cases, 321 views, 391,330 matching ticks**. Streaming chunk/escape/truncation/size tests pass. |
| A15 | W2 authoritative lobby now exposes Map Default/Random/Low/Medium/High resources. Actual workers pass all ten resource/army combinations, deterministic random selection and One Worker resource minimums. |

Additional traced correction: original 004ad500 reads Keep/Stronghold and
Castle/Fortress counts. Ranger/Berserker research incorrectly required an existing
Archer/Axethrower. It now reads the recovered native counters; 96 original-code
prerequisite cases pass, and the broad W2 native/combat/campaign harness passes.
Its hand-built research fixtures now seed the actual prerequisite counts.
Clarification of A05: rejecting W1-specific command IDs 14/15 does not prove
W2 wall placement is absent. The worker accepts wall building kinds 103/104
through command 6, the recovered worker build menu and generic construction
path. Native wall connectivity/terrain behavior still needs comparison.

W2 simulation revision is **11**; update clients, helper/gateway and workers together.

Validation after the repairs:

- Full configured Go run: **78 passing top-level tests, 178 passing test/subtest
  events**, no failures, 91.344 seconds. One corpus test skipped without its path;
  the baseline's separate corpus audit remains scoped evidence for that corpus.
- After the final W2 cadence/research changes, real ranked workers across both
  games/all modes, resource presets, chat privacy and tournament regressions pass
  again (43.558 seconds).
- Nine source Odin packages pass (52 procedures at the combined run; the added
  box/Shift test then brings W2 to 17 procedures, all passing). Go vet and Python
  streaming tests pass. Linux Go test-binary cross-compilation succeeds; it was
  not executed on Linux. CI is checked in but has not run on GitHub.
- W1 broad self-check exits 0. W2 native-derived/combat/campaign harnesses return
  success. New native cadence/prerequisite traces pass with executable/script
  identity checks and the scope limits above.
- Preparation output: 47 of 55 generated files are byte-identical to the prior
  developer cache, including rules/movement metadata, Classic output and terrain.
  Eight HD PNG/team-index outputs differ after moving from the developer's Pillow
  12.3.0 to bundled 13.0.0; the forest HD atlas differs at 18,935 of 25,946,112 pixels
  (same dimensions). This is not a claim of byte-identical HD resampling or
  original rendering. The bundled version is pinned and recorded in its manifest.

Current local logs: `analysis/audit-repair-go-suite.jsonl`,
`audit-repair-final-workers.log`, `audit-repair-war1-selfcheck.log`,
`audit-repair-full-dispatcher.log`, `full-interaction-report.json`,
`audit-repair-war2-native.log`, `audit-repair-war2-cadence-check.log`,
`audit-repair-source-checks.log`, `audit-repair-package-final.log` and the map-fuzz
logs. Original traces, generated images and logs remain outside Git/packages.
See maintenance/README.md for reproducible commands and dependencies.

No live public service deployment, native-parser OS sandbox, complete original
campaign playthroughs, full audiovisual parity, or native Linux/macOS client
acceptance was established by these repairs. A04 and A14 remain open, along with
the partial items above.

## Original audit (before the repairs above)

## Scope and baseline

This is a source, documentation and local-validation audit of the merged Arena
application, both game engines, the shared editor/map layer, Go services/helper,
and build/package entry points. It is not an exhaustive line-by-line security
review, a full playthrough or a live original-game comparison.

Baseline: `9386232cb2b91e12865b8db779da89ca5396ac23`, plus existing tournament UI
working changes. This audit changes documentation; it does not fix the runtime
or test defects identified below. Current feature status is in
[PROJECT_STATUS.md](PROJECT_STATUS.md).

Environment: Windows/amd64, Odin `dev-2026-09-nightly:a2fb372`, Go `1.27.2`.
The installed local Remastered content, generated W2 runtime and ignored native
fixtures were available. Results cannot be reproduced from a source-only clone
without those prerequisites.

| Executable used | SHA-256 |
|---|---|
| `Warcraft Arena.exe` | `dd71b7f662059bde5817dfdc46f798b6a67cb47259b829f860cde03f257b5530` |
| `war1arena.exe` | `56e6eb854de050e1d2f9644070e9fc0d1f245d8db161f7f06a896a4bdea491f8` |
| `war1-network.exe` | `de5a019fdf3b627936666b0def94aafc8aefccfadfffe766c5ec2472c09f60ff` |

These identify local tested artifacts, not distributable release builds.

## Fresh validation results

| Check | Result | What it establishes |
|---|---|---|
| `odin check arena` | Pass | Merged source type-checks. |
| Nine Odin test packages | All commands pass; 49 reported test procedures | Local unit checks. Arena's interactive preview procedure does no work without its preview define; this is not 49 original-game comparisons. |
| `go vet ./...` in `server` | Pass | No diagnostics from this static check. |
| Go suite with installed-worker/network-helper variables | Pass: 67 top-level checks, five skips; 156 passing test/subtest events | Both actual workers run ranked mode/rejoin/forfeit checks; map upload/download/cache/start, recovery, replay and service logic are covered. Skips are explicit below. |
| Targeted rerun of the five skipped checks with additional variables | Three top-level passes, two top-level failures | Guest helper, social fixture service and map corpus pass. Local restart checks are not green. W1's local ranked subtest passes; W2's fails before validation can finish. |
| Map structural audit | 2,897 war24ever PUD copies and 153 installed PUDs pass, zero rejected | Policy compatibility for 3,050 files, not 3,050 unique maps or gameplay acceptance. |
| W1 selected native/check commands | 13 pass, one failure, one timeout | Exact scope in the next table. |
| W2 native-derived, combat and campaign-logic harnesses | All three return success | Recorded fixtures and focused engine assertions; not a complete original session. |

Odin packages: `arena` (6 reported procedures), `games/warcraft1` (8),
`games/warcraft2` (13), `shared/maps` (4), `shared/editor` (12),
`shared/hotkeys` (3), `shared/feedback` (1), `shared/process` (1),
`shared/transition` (1).

### Warcraft I command results

| Command | Observed result |
|---|---|
| `--native-navigation-check` | 250/250 recorded routes match. |
| `--native-movement-parity-check` | 7/7 cases, 2,130 matching ticks; occupancy/removal/migration assertions pass. |
| `--multiplayer-visibility-parity-check` | 5,376 views and eight Far Seeing views; zero reported failures. |
| `--custom-startup-parity-check` | 192/192 cases; 9,504 entity records compared. |
| `--native-training-capacity-check` | 204 registration views and 108 requests; zero mismatches. |
| `--native-shared-resources-check` | 16/16 views; 16,000 matching ticks. |
| `--native-combined-battle-check` | 24/24 views; 21,800 matching ticks. |
| `--native-concurrent-spell-check` | 22/22 views; 26,200 matching ticks. |
| `--native-group-order-check` | 36/36 views; 39,000 matching ticks. |
| `--native-sound-check` | 32/32 table entries; variants/carrying aliases checked. |
| `--native-motion-check` | 4,560/4,560 frames match. |
| `--native-combat-check` | 3,600 attack frames, 750 damage cases, 600 target/range cases and 3,200 mana frames match. |
| `--native-projectile-check` | 40 constructors, 5,600 projectile frames and 768 wall-damage cases pass. |
| `--native-interaction-parity-check` | Stopped at the 90-second per-command limit. Fixture is 706,602,544 bytes. No complete current result. |
| `--selfcheck` | Exit 1 after loading all 24 initial campaign states: `FAIL food cap was ignored`. Later self-check stages were not reached. |

These checks replay previously captured native results against Odin. The original
game was not freshly traced or played alongside Arena during this audit. Fixtures
can stub fog, audio, rendering and scheduling; a matching scalar field or frame
does not establish a matching full session.

W2 checks include native building/worker descriptors, 1,525 selection-voice
fixtures, 4,096 attack-range fixtures, RNG and AI traces, construction/training/
research/spells/harvesting, motion/projectile updates, upgraded damage/splash,
visibility, save round trips and campaign objectives. Some checks are engine
invariants rather than external oracle comparisons. The printed passes do not
remove the approximation comments in `match.odin`, `harvest.odin`,
`motion_order.odin` or `research.odin`.

## Findings and priorities

| ID | Priority | Finding and evidence | Required follow-up |
|---|---|---|---|
| A01 | High | W1 broad self-check fails. [verification.odin](games/warcraft1/verification.odin), `run_selfcheck`, expects a first Peasant training request to leave gold unchanged; it does not. The focused network-capacity oracle passes through a different setup/path. | Establish the intended initial food/selection state against the supported original, then fix the product or stale assertion. Do not call the whole self-check successful. |
| A02 | High | [package.ps1](package.ps1) builds/copies `war1arena.exe` and never builds/stages `Warcraft Arena.exe`. Its installation instructions are W1-only and still named the old content profile. | Build a merged-product package and perform a clean-machine install. The instruction profile reference is corrected by this documentation audit; packaging behavior is unchanged. |
| A03 | High | [arena_entry.odin](games/warcraft2/arena_entry.odin), `Run`, requires generated `analysis/units/rules.json` and `analysis/terrain`; [games.odin](arena/games.odin) defaults to a separate W2 runtime/adjacent checkout. | Version the required preparation tooling and integrate W2 installation discovery/preparation without distributing original content. |
| A04 | High | [hud_commands.odin](games/warcraft2/hud_commands.odin), `hud_target_selection`, explicitly lacks attack-ground/attack-move; hotkey docs acknowledge absent patrol/hold-position. | Maintain an original command matrix and implement the missing behavior, not just buttons/bindings. |
| A05 | High | [online_match.odin](games/warcraft2/online_match.odin), `online_match_input`, replaces selection with one clicked target; no box/Shift/control-group input path appears there. [worker_orders.odin](games/warcraft2/worker_orders.odin) has no general transport, construction-cancel or wall command handling. | Finish local/online control coverage and authoritative intentions with ownership/visibility tests. |
| A15 | Medium | [content.go](server/content.go), `validSettings`, rejects W2 resource settings other than zero/Map Default. Offline custom scenarios have native resource presets, but those choices are not exposed by the authoritative lobby. | Add the agreed online resource controls and worker setup semantics, then compare original multiplayer startup. |
| A06 | High | [match.odin](games/warcraft2/match.odin) advances moving scripts twice per visit; [harvest.odin](games/warcraft2/harvest.odin) calls routing/work timing approximate. | Trace and compare integrated scheduling and contained worker/depot lifecycles. Individual callback passes do not settle cadence. |
| A07 | Medium | `TestLocalServerPersistsRealProfilesAcrossRestart` fails a combined assertion expecting a private whisper in `/v1/social/room?after=0`. [social.go](server/social.go), `socialRoom`, defaults to `general` and excludes whispers there. The observed response contains the saved friend and public message; the bio check passed. | Update the test to query the DM channel/peer, then verify private history and privacy after restart. This output does not prove friendship loss. |
| A08 | Medium | `TestLocalRankedMatchesPersistAcrossRestart/warcraft2` constructs `desktopBridge{ctx, client}` without worker/data fields. New map validation calls `startWorker` with an empty path, resolving to the server source directory and failing execution. | Configure the test bridge's worker/data/map library, then rerun. The real configured W2 worker/map integrations pass separately; this local restart path remains unverified. |
| A09 | Medium | W2 online chat sends `allies:false` and has no Tab/Allies input branch, although the gateway supports allied chat. | Add the W2 channel control and recipient/observer privacy checks. |
| A10 | Medium | [tournaments.go](server/tournaments.go) manages brackets/reports but has no gateway provisioning/result binding. No tournament-specific Go test references were found. | Add bracket/moderation regression tests, then explicit tournament game/result/replay integration. |
| A11 | Medium | Native map parsing runs as the current user. [child_windows.go](server/child_windows.go) adds kill-on-close ownership, not a restricted token/AppContainer; [child_unix.go](server/child_unix.go) has no equivalent isolation. Direct editor opens bypass the Go network audit. | Add OS sandboxing and sustained native-parser fuzzing; keep [MAP_SECURITY.md](MAP_SECURITY.md)'s limits explicit. |
| A12 | Medium | `.gitignore` excludes `*_test.odin`, most reverse-engineering tools and fixtures; no tracked CI workflow was found. `war1-network.exe~` remains tracked. | Establish a reproducible, redistributable test/tool policy and clean source/deployment inventory. No files are removed by this audit. |
| A13 | Coverage | The full W1 dispatcher run has no result within this audit's time budget. Historical totals in old notes cannot be promoted to a fresh pass. | Record a suitable full-run time/memory budget or split verified fixture sets without changing their expectations. |
| A14 | Release | JSON-backed single-process account storage, one-match gateways, proposed service origins and platform scaffolding exist; production deployment, live OAuth, cross-platform and public-WAN acceptance were not verified. | Complete operational configuration/testing and merged installer work. Refer to the existing provenance review before distribution. |

## Documentation corrections

- Added the current feature/parity matrix and this evidence report.
- Replaced the oversized, contradictory README with current build/runtime/status
  guidance; preserved its earlier prose in `docs/history`.
- Corrected claims that reconnect, ranked results, map sharing and hosted replay
  download were absent. They are implemented; their verification limits remain.
- Corrected W1 editor dimensions and removed obsolete fixed-catalog/no-transfer
  statements. Clarified the W2 editor-versus-play/export dimension limit.
- Corrected W2 control descriptions: advanced build/spell paths exist, while
  group selection, absent orders and allied-chat UI remain gaps.
- Marked old parity totals and earlier build-only claims as historical. No
  decompiler coverage figure is used as a gameplay completion metric.

## Reproduction

From the root, type-check and run the local Odin suites:

```powershell
odin check arena
$packages = @('arena','games/warcraft1','games/warcraft2','shared/maps',
  'shared/editor','shared/hotkeys','shared/feedback','shared/process','shared/transition')
foreach ($package in $packages) {
  $name = $package.Replace('/','-')
  odin test $package -o:none -define:ODIN_TEST_THREADS=1 "-out:analysis/audit-$name.exe"
  if ($LASTEXITCODE -ne 0) { throw "Failed: $package" }
}
```

These Odin test files are currently local/ignored. A fresh clone will not contain
the same suites. The interactive tournament preview is disabled by default.

For Go, set actual absolute paths, then run from `server`:

```powershell
$env:WCA_LADDER_TEST_EXE = '<repo>/Warcraft Arena.exe'
$env:WCA_NETWORK_TEST_EXE = '<repo>/war1-network.exe'
$env:WCA_LADDER_TEST_WAR1_DATA = '<W1 installation>/x86/data'
$env:WCA_LADDER_TEST_WAR2_DATA = '<W2 installation>/x86/Data'
go vet ./...
go test ./... -json -count=1 -timeout 240s
```

The main run skips five opt-in checks unless the following are also set:

```powershell
$env:WCA_GUEST_TEST_HELPER = '<repo>/war1-network.exe'
$env:WCA_LOCAL_TEST_HELPER = '<repo>/war1-network.exe'
$env:WCA_LOCAL_TEST_WORKER = '<repo>/Warcraft Arena.exe'
$env:WCA_SOCIAL_TEST_SERVICE = '<repo>/war1-network.exe'
$env:WCA_AUDIT_CORPUS = '<PUD collection>'
go test -run '^(TestDemoThroughRealDesktopHelper|TestLocalServerPersistsRealProfilesAcrossRestart|TestLocalRankedMatchesPersistAcrossRestart|TestSocialFixturesRealService|TestMapAuditLocalCorpus)$' -json -count=1 -timeout 120s
```

At the original audit it failed as described in A07/A08. Those harnesses are now
repaired and pass with real worker/helper variables; see the remediation update.

W1 commands use `war1arena.exe <check> --data-dir '<W1 installation>'` from the
project root. Native comparison commands require the local `analysis` fixtures.
W2 was checked through a local console audit driver importing
`games/warcraft2` and calling `verify_native(data_dir)`, `verify_native_combat()`
and `verify_campaign_logic()` from the configured W2 runtime folder. That driver
and its fixtures are local, not packaged or checked in.

## Local evidence and excluded checks

Ignored logs in this workspace:

- `analysis/project-audit-go-tests-2026-11-05.jsonl`
- `analysis/project-audit-go-extra-2026-11-05.jsonl`
- `analysis/project-audit-stock-pud.log`
- `analysis/project-audit-odin-check.log` and `project-audit-<package>.log`
- `analysis/project-audit-war1-results.json` and per-command logs
- `analysis/project-audit-war2-native.log`

No live Google/Discord browser login, publisher entitlement verification, public
DNS/TLS/service deployment, multi-machine WAN session, exhaustive security scan,
native OS sandbox test, release installer test, macOS/Linux execution, full
campaign playthrough or frame/audio comparison against the original was performed.
Go race instrumentation was not run. Earlier UI work on this date visually
checked tournament navigation/dropdowns with a populated local fixture; this
documentation audit did not repeat that GUI work.

### Gold-mine containment — 2026-11-09

W2 miners now leave map occupancy/selection/targeting while working and retain
HP, population and army membership. Original exit geometry/search and the
25-visit exit hold are connected; blocked exits retire once. Mine-centered
human vision, occupied frame, depletion and campaign counts are integrated.
Save 19 validates hidden/exit-wait state; simulation revision is 33.

Native checks compare 256 supplied second-entry visits and 512 exit selections
or failures. Visibility/selection/depletion/retirement callbacks are captured;
first-entry animation and full dispatcher timing are not established. Ten new
source cases cover containment, multiple miners, save/resume and failed exits;
four live-worker faction cases cover exit/last-army/surrender. First-entry
logical reservations, depot/oil containment and full lifecycle/session parity
remain open. Final regression and local-refresh results are recorded in the
latest PROJECT_STATUS.md section.

Final containment-pass validation: **111 top-level / 340 Go tests and subtests**
pass in **434.424 seconds**, with no failures and only the optional corpus skipped.
All 11 source packages, Go vet, three streaming tests, the final build, 13 scoped
native comparison tools and native/combat/campaign checks pass. Eight refreshed
local endpoints return HTTP 200 with unchanged account/social/ladder checksums;
W2 prefix is `0f1edf3d438c`. See `analysis/mine-full-go-summary.json` and
`analysis/mine-local-refresh.json`.

### First gold-mine entry sequence — 2026-11-09

W2 now separates the visible entry walk from hidden work/reservation. The
original order-25 commit delay, checkpoint restart/extra interpreter visit,
logical step/occupancy release and subsequent hide/reserve are connected.
Entry rejects new commands; invalidation either cancels before the step or
retires after it. Save 20 validates/resumes this state; simulation revision is 34.

192 original sequences / 3,408 updater visits compare with the connected Odin
controller, including eight octants, both workers, slow/haste and invalidation.
Visibility/selection/depletion/retirement/final render callbacks are captured;
retired cargo is outside that comparison. Seven new source cases bring W2 to 125,
with a full entry save roundtrip. Existing live-worker checks now require the
visible entry and command rejection before containment; delivery cases pass.
Approach-to-entry handoff, broader logical reservations, depot/oil containment
and complete dispatcher/death/selection-list behavior remain open. Final suite
and local-refresh evidence are in the latest PROJECT_STATUS.md section.

Final entry-pass validation: **111 top-level / 340 Go tests and subtests** pass
in **435.132 seconds**, no failures, with only the optional corpus skipped.
All 11 source packages, Go vet, streaming tests, the final build, 14 scoped native
comparison tools and native/combat/campaign checks pass. W2 source count is 125.
Eight refreshed endpoints return HTTP 200; W2 prefix is `b1e12e993746`, with
unchanged account/social/ladder checksums. See
`analysis/mine-entry-full-go-summary.json` and
`analysis/mine-entry-local-refresh.json`.

### Ground depot entry, deposit and exit — 2026-11-10

Gold/lumber delivery and explicit Return Cargo now connect the visible entry,
second-checkpoint credit, 150-update hidden wait, native 4x4/3x3 exit search and
25-update hold. Hidden workers retain HP/army/campaign counts and are included
in surrender. Manual return finishes idle; automatic gold return queues native
order 23 before exit. Lumber preserves the queued goal for exit placement and
then keeps its existing source approach. Save 21 validates these states;
simulation revision is 35.

168 supplied arrived-order sequences / 26,130 original updater visits compare
with the connected controller. Captures cover visibility/selection/temporary
sight, retirement and final rendering, with post-retirement hidden/cargo/queued
metadata excluded. Ten new source cases bring W2 to 135, including simultaneous
workers and full saves at four lifecycle checkpoints for gold/lumber. Eight new
live-worker faction cases pass, plus twelve earlier harvesting scenarios.
Remaining includes oil containment, timber source routing, broader queued-order
handoffs, reorders during exit holds, AI return policy and full parent-death/list
chronology. Final regression and local-refresh results are recorded in the
latest PROJECT_STATUS.md section.

Final depot-pass validation: **112 top-level / 349 Go tests and subtests** pass
in **434.782 seconds**, no failures and only the optional corpus skipped.
All 11 source packages, Go vet, streaming tests, the final build, 15 scoped native
comparison tools and native/combat/campaign checks pass; W2 source count is 135.
The rebuilt app passes all eight depot worker cases again. Eight refreshed local
endpoints return HTTP 200, W2 prefix is `cbfd78814b21`, and account/social/ladder
checksums are unchanged. See `analysis/depot-work-full-go-summary.json`,
`analysis/depot-work-final-worker-go.jsonl` and
`analysis/depot-work-local-refresh.json`.

### Oil tanker entry, contained work and exit — 2026-11-10

The tanker controller now connects first-callback hiding, platform reservation,
150-update platform/depot work, shipyard/refinery bank credit, even-water 3x3 exit
search and 25-update hold. Manual/automatic return, no-depot loaded idle, retained
army/campaign counts, surrender, selection and full save/resume are wired.
Remappable H/G tanker orders and online right-click Harvest are connected.
Save format is 22; W2 simulation revision is 36.

234 supplied arrived-order sequences / 33,102 original updater visits pass
against the controller. The fixtures use stock 20, human workers and supplied
matching regions. Visibility/selection/sight/depletion/retirement/render callbacks
are captured; post-retirement metadata and cancelled-entry goals are excluded.
The general queued-order dispatcher and full depletion/parent-death behavior are
outside this trace. Thirteen new source cases bring W2 to 148; 18 live-worker
cases cover both factions, automatic/manual delivery and hidden surrender.

Naval approaches retain Arena A*, now planned from the actual exit after its
hold. Original naval routing/reservations, queued-order handoffs/reorders, AI
next-job policy, tanker command-card visuals, full selection/control-group/death
chronology and full session/audio/visual acceptance remain open. See the latest
PROJECT_STATUS.md section for final regression and local service evidence.

Final oil-pass validation: **113 top-level / 368 Go tests and subtests**
pass in **472.2 seconds**, with no failures and only the optional corpus skip.
All 11 source packages pass (Arena/W1/W2 6/8/148), along with Go vet, streaming
tests, final app/helper build, 16 scoped native tools and native/combat/campaign
checks. Eight refreshed endpoints return HTTP 200; W2 prefix is `df4ab290bd23`.
Account/social/ladder hashes are unchanged. See
`analysis/oil-work-full-go-summary.json` and `analysis/oil-work-local-refresh.json`.

### Tanker resource target caches — 2026-11-10

Harvest/Return/automatic tanker legs now connect ship-mask admission clipping,
footprint goals, 20-direction cache refills, two-tile steps/range, destination
admission and source/depot handoff on legal even anchors. Intermediate odd sprite
tiles cannot cause early containment. Blocked/no-cache legs preserve cargo and
cannot remotely reserve or credit. Eight new source cases bring W2 to 156,
including six full pending/warm/mid-step save roundtrips. Save 23 validates native
tanker cache state; simulation revision is 37.

768 native admission/arrival/cache/SQM cases and 256 chains / 3,260 supplied
logical-anchor visits / 355 cache chunks compare with the connected planner.
No native dependencies are captured. Logical relocation is explicitly supplied
through original map unlink/link calls after admission; native pixel movement,
destination-reservation cadence, blocked retries and full queued-order dispatch
are not executed. Legal even class-2 starts and initialized relations are used.

Legacy/interrupted odd-anchor approaches still retain Arena's helper pending
native logical reservation/interruption timing. This does not establish full
naval scheduling, AI/parent-death/list behavior, command-card visuals or full
session/audio/visual equivalence. Final regressions and local refresh are in the
latest PROJECT_STATUS.md section.

Final route-pass validation: **114 top-level / 375 Go tests and subtests**
pass in **476.247 seconds**, no failures, with only the optional corpus skip.
All 11 source packages pass (Arena/W1/W2 6/8/156), plus Go vet, streaming tests,
final build, 17 scoped native tools and native/combat/campaign checks. Six new
64x64 real-worker cases pass, and a separate 128x128 Human round trip passes with
its larger tick allowance. The first 128x128 run had stopped at 5,500 ticks before
source resumption; it is not recorded as a pass. Eight refreshed endpoints return
HTTP 200; W2 prefix is `ac7b4fb6dcf4`, with unchanged account/social/ladder hashes.
See `analysis/oil-routes-full-go-summary.json`, `analysis/oil-routes-large-go.jsonl`
and `analysis/oil-routes-local-refresh.json`.

### Oil delivery target loss and native reservation evidence — 2026-11-11

Manual tanker Return Cargo now reselects after depot removal, as automatic
delivery does. Cargo/source/manual policy survive; no eligible replacement gives
loaded idle. Lost queued exit deliveries and already-arrived target loss use the
same helper. Four new source cases bring W2 to 160, including replacement/idle
save states; an existing full route-save checkpoint now follows replacement.
Simulation revision is 38; save format remains 23.

96 native sequences / 2,336 updater visits cover both tanker kinds, both delivery
policies, shipyard/refinery parents, four replacement eligibility states and
three loss moments. Native movement/interpreter/selector/reissue execute;
visibility/sound/selection/render callbacks are captured. Building removal flags
and owner-list changes are supplied, with the old footprint retained. Full native
death/rubble, AI and subsequent delivery are outside the trace. The connected
checker compares decisions/admission goals from supplied native logical anchors,
not Arena's update-by-update motion. Eight live-worker demolition cases verify
actual game-side destruction and replacement/no-replacement behavior.

The native trace records reserved even logical destinations before sprite
arrival, including odd-tile sprite positions. Arena's earlier logical
reservation/command checkpoint timing is still unimplemented. Do not read the
96 decision comparisons as full reservation or interruption parity. Final
regression/local-service results are in the latest PROJECT_STATUS.md section.

Final target-loss validation: **115 top-level / 384 Go tests and subtests**
pass in **526.722 seconds**, no failures, with only the optional corpus skipped.
All 11 source packages pass (Arena/W1/W2 6/8/160), plus Go vet, streaming tests,
final build, 18 scoped native tools and native/combat/campaign checks. Eight
focused destruction-worker cases pass in 53.19 seconds. Eight refreshed endpoints
return HTTP 200; W2 prefix is `755336116947`, with unchanged account/social/ladder
hashes. See `analysis/oil-retarget-full-go-summary.json` and
`analysis/oil-retarget-local-refresh.json`.

### Tanker reservations and walking command timing — 2026-11-13

The tanker controller now separates reserved logical tiles from sprite pixels,
uses original checkpoint/commit cadence, and handles walking Stop/Move/resource
changes, blocked retries and depot loss. The logical coordinate feeds occupancy
and targeting; death clears the reservation. Save 24 validates and restores this
split and pending commands. Online snapshots preserve it, while enemy views
redact order/target/goal/Stop details. Simulation revision is 39.

576 native sequences / 90,716 updater visits pass with connected raw animation,
logical/pixel positions, moving occupancy, orders, cargo and goals. Original
initial orders are committed; vision/selection/sound/render callbacks captured
and the per-unit sound byte supplied. Blocked cases supply a persistent allied
mover; target-loss cases supply parent removal and retain its old footprint.
This extends the earlier decision-only target-loss evidence to controller timing
for the recorded cases. It does not emulate full building death, AI, selection
lists, rendering or mixing.

Eleven added source cases bring W2 to 171, with 14 full save checkpoints and a
two-tanker crossing. Eight new live-worker command cases pass, as do 32 prior
oil-worker cases. Exit-hold interruptions, initial pre-commit command combinations,
legacy odd imports, reservations beyond this controller, full sessions and
audiovisual acceptance remain open. Final regression and local refresh results
are in the latest PROJECT_STATUS.md section.

Final tanker-controller validation: **116 top-level / 393 Go tests and
subtests** pass in **635.391 seconds**, no failures, with only the optional corpus
skipped. All 11 source packages pass (Arena/W1/W2 6/8/171), plus Go vet, streaming
tests, final build, 19 scoped native tools and native/combat/campaign checks.
Eight new worker cases pass in 66.72 seconds; 32 prior oil cases pass in 101.650
seconds. Eight refreshed endpoints return HTTP 200; W2 prefix is `e4357e17e596`,
with unchanged account/social/ladder hashes. See
`analysis/tanker-steps-full-go-summary.json` and `analysis/tanker-steps-local-refresh.json`.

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
