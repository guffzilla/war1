# Verification tooling

## Warcraft II trained-unit exits (2026-11-25)

```powershell
python maintenance/trace_war2_training_exit.py --exe ORIGINAL_W2_EXE --output analysis/war2-training-exit.json
C:/odin/odin.exe run maintenance/war2_training_exit -out:analysis/war2-training-exit-check.exe -- analysis/war2-training-exit.json
```

The original training completion and placement search run against known SQM
flags and installed unitdata. The tracer records coordinates at the allocator
boundary. The Odin check compares them to the production entry point, rebuilding
supplied ground occupancy from live units. The configured Go training test also
checks the worker positions delivered to the client by two simultaneous producers.

## Warcraft II production dispatcher (2026-11-20)

```powershell
python maintenance/trace_war2_production_dispatch.py --exe ORIGINAL_W2_EXE --script ORIGINAL_SCRIPT_BIN --output analysis/war2-production-dispatch-native.json
C:/odin/odin.exe run maintenance/war2_production_dispatch -out:analysis/war2-production-dispatch-check.exe -o:speed -- ABSOLUTE_TRACE_JSON ORIGINAL_SCRIPT_BIN ORIGINAL_UNITDATA RUNTIME_DIR DATA_DIR
python maintenance/trace_war2_production_dispatch.py --exe ORIGINAL_W2_EXE --script ORIGINAL_SCRIPT_BIN --output analysis/war2-production-dispatch-completion.json --shortened-completion
C:/odin/odin.exe run maintenance/war2_production_dispatch -out:analysis/war2-production-completion-check.exe -o:speed -- ABSOLUTE_COMPLETION_TRACE_JSON ORIGINAL_SCRIPT_BIN ORIGINAL_UNITDATA RUNTIME_DIR DATA_DIR
python maintenance/trace_war2_production_dispatch.py --exe ORIGINAL_W2_EXE --script ORIGINAL_SCRIPT_BIN --output analysis/war2-production-dispatch-extended.json --extended
python maintenance/trace_war2_production_dispatch.py --exe ORIGINAL_W2_EXE --script ORIGINAL_SCRIPT_BIN --output analysis/war2-production-completion-extended.json --extended --shortened-completion
```

The identity-pinned tracer runs the original production start, animation
interpreter, order commit, dispatcher and production visit. It captures 80
training/research starts for Human/Orc producers, two owners and five supplied
idle-animation phases over 64 updates each. Research eligibility and cost are
supplied; sound, visibility, map and unrelated callbacks are stubbed. The Odin
checker compares all 5,120 updates against both the recovered primitives and
actual `Match_State` updates, with pinned installed script/unitdata. It does not
cover completion, cancellation, capture, destruction, multi-producer ordering,
other producer classes or whole-game timing. The separate shortened-duration
run captures another 80 starts / 5,120 updates through completion and idle
transition. It supplies duration 2 and stubs the original completion callback,
so it verifies dispatch and animation state, not spawn/refund effects. The two
extended runs cover 200 starts / 12,800 updates each, adding shipyards, foundries,
workshops and spell-research buildings; use the same checker for each output.
The worker research-cadence integration checks both factions' first 34 updates;
the worker training test covers concurrent production and food admission.

The live engine now uses animation checkpoints for both production classes.
Active jobs record whether their production animation has started; save version
28 persists the flag. Older saves load existing jobs with the flag unset and
re-enter the production animation at the next checkpoint. Network protocol is
unchanged and W2 simulation revision is 49.

The configured 2026-11-20 backend run passed 124 top-level Go tests / 465 tests
and subtests in 444.139 seconds. The optional local map-corpus and social-fixture
checks skipped. Arena/W1/W2 source packages passed 6/8/243 tests; the native,
combat and campaign audit and save round-trip passed. No public/WAN acceptance
is implied by these local checks.

## Warcraft II production visit timing (2026-11-19)

```powershell
python maintenance/trace_war2_training_progress.py --exe ORIGINAL_W2_EXE --output analysis/war2-training-progress-native.json
C:/odin/odin.exe run maintenance/war2_training_progress -out:analysis/war2-training-progress-check.exe -o:speed -- analysis/war2-training-progress-native.json
```

The executable-pinned trace compares 136 individual 004ad250 visits, including
ordinary/fast advancement, 16-bit counters, progress display and the completion
boundary. It supplies producer state and stubs completion callbacks and UI.
Both training and research now stay active for the visit reaching full progress,
then complete on their next visit. Fast mode is checked as a pure primitive; no
fast-production cheat is connected. Arena currently visits jobs once per match
update; the original dispatcher's invocation schedule and callback lifecycle
are not established by these comparisons. W2 simulation revision is 48.

## Warcraft II AI farm threshold (2026-11-19)

```powershell
python maintenance/trace_war2_ai_farm.py --exe ORIGINAL_W2_EXE --output analysis/war2-ai-farm-native.json
C:/odin/odin.exe run maintenance/war2_ai_farm -out:analysis/war2-ai-farm-check.exe -o:speed -- analysis/war2-ai-farm-native.json
```

The identity-pinned x86 trace compares 11,088 branch decisions at 004daf3f,
covering both farm kinds, four owners, capacity, food and pending farm counters,
including 16-bit wraparound and the 200-capacity cutoff. The Odin checker reads
those original outcomes and compares the actual implementation. The trace supplies
all counters: it does not establish original worker selection, pending-counter
lifecycle, placement or strategic scheduling. Source tests cover both faction
farm orders and pending-construction deduplication. AI farm placement still uses
Arena's provisional idle-worker scheduler. W2 simulation revision is 47.

Run `./maintenance/check.ps1` for the merged type check, eleven Odin test packages,
standard-library fixture streaming tests and Go vet/tests. Optional installed
integrations use the `WCA_*` variables described in AUDIT.md; skipped checks are
not installed-content passes. GitHub source CI runs Go and streaming tests on
Windows/Linux; its first hosted run remains pending.

Odin test source is versioned. Original executables, assets, trace JSON and local
logs stay ignored. Generated state files come from `maintenance/arena_state`.

For the full W1 trace, run from the repository root:

```powershell
python maintenance/run_parity.py --data-dir $env:WAR1ARENA_DATA
```

Do not rebuild/overwrite the selected worker executable during a comparison.
Use a separately compiled binary and `--worker` when running checks alongside
development builds. The runner streams cases with a per-value memory cap,
checks all original expected ticks/player views, and writes an aggregate report
under ignored `analysis/`. Its case timeout defaults to 120 seconds.

The W2 tracing scripts require `requirements-tracing.txt`, the supported original
executable, and its `Rez/script.bin`. They execute recovered x86 routines locally
using Unicorn; they do not upload content. Output names below are local examples:

```powershell
python maintenance/trace_war2_cadence.py --exe $war2Exe --script $war2Script --output analysis/war2-dispatcher-cadence.json
python maintenance/trace_war2_ranged_prerequisite.py --exe $war2Exe --output analysis/war2-ranged-prerequisite.json
C:/odin/odin.exe run maintenance/war2_cadence -- $war2Data $war2Runtime $cadenceTrace $researchTrace
```

The cadence trace isolates steady unit/projectile interpreter visits through
004eea80. Order/visibility/effect callbacks are stubbed; it does not establish
order-transition scheduling, projectile damage or complete worker lifecycles.
The research trace isolates Keep/Castle counts in 004ad500 with other gates
enabled. Both generators reject an unexpected executable hash. The Odin checker
checks source/script identities, all 26 cadence cases and all 96 research cases.

Construction cancellation has a separate 96-case original trace:

```powershell
python maintenance/trace_war2_construction_cancel.py --exe $war2Exe --output analysis/war2-construction-cancel.json
C:/odin/odin.exe run maintenance/war2_cancel -- analysis/war2-construction-cancel.json
```

This isolates 004ee6a0 eligibility/refund/builder unlink behavior; destruction and
exit placement callbacks are stubbed. The real-worker Go integration separately
checks custom gold/lumber/oil costs, issuer ownership, duplicate refunds and
building again on the cancelled site. W2's development render switches
`--hud-construction-cancel-card-check`, `--hud-construction-cancel-check` and
`--hud-construction-cancel-key-check` exercise the card and mouse/Escape input
with a selected owned structure (`--map PATH --select INDEX`). They do not open
the campaign frontend or modify the map file.

Parser fuzz targets use generated data, not original assets:

```powershell
cd server
go test -run '^$' -fuzz '^FuzzArenaMapAudit$' -fuzztime=60s
go test -run '^$' -fuzz '^FuzzPUDMapAudit$' -fuzztime=60s
```

Short fuzz smoke runs do not replace sustained native-parser fuzzing or OS
sandboxing. Only the Go structural admission layer is exercised by these targets.

The `maintenance/network_buffers` package exercises each game's actual network
I/O thread under the launcher's tracking allocator, for successful and broken-pipe
replies. It checks that requests and replies can cross threads and be freed without
foreign frees or leaks. Run it alone with:

```powershell
C:/odin/odin.exe test maintenance/network_buffers -define:ODIN_TEST_THREADS=1
```

Installed custom cursor verification (no artwork is copied into the repo):

```powershell
C:/odin/odin.exe run maintenance/cursor_assets -- $war1Data $war2Data $war2Runtime
```

It creates hidden SDL cursors, checks selection for all loaded states and restores
the default cursor after each engine. The W2 native `.cur` decoder validates the
header, hotspot, dimensions and palette size; its unit tests include transparency
and malformed/truncated input. W2 cursor context tests cover fog, invisibility,
alliance, menu suppression and faction-specific arrows.

Combat command tracing and comparison:

```powershell
python maintenance/trace_war2_combat_orders.py --exe $war2Exe --output analysis/war2-combat-orders.json
C:/odin/odin.exe run maintenance/war2_orders -- analysis/war2-combat-orders.json
```

This records six original UI wrappers and all 110 Attack Ground kind predicates.
Downstream targeting, network dispatch and simulation are stubbed. The separate
`TestRealWar2GroundAttackFiresWithoutEntityAndDamagesArea` uses the installed Odin
worker and tests the actual coordinate projectile, friendly/enemy splash and
issuer/kind/coordinate admission. It uses the same `WCA_LADDER_TEST_EXE` and
`WCA_LADDER_TEST_WAR2_DATA` settings as the existing installed-worker tests.


Original target acquisition comparison (no native callees stubbed):

```powershell
python maintenance/trace_war2_targeting.py --exe $war2Exe --output analysis/war2-targeting.json
C:/odin/odin.exe run maintenance/war2_targeting -- analysis/war2-targeting.json
```

The hash-pinned original supplies 48,400 attack masks, 900 distances, 2,500
priorities and 1,000 complete scans. It receives synthetic entity/diplomacy,
visibility and terrain state. All calls have a 500,000-instruction limit; the
large targeting matrix disables Unicorn's per-call wall timer to avoid Windows
timer-thread overhead. Other oracle callers retain their two-second default.
No original binary or installed assets are copied to source control.

`TestRealWar2PatrolAndStandGround` uses the installed worker to check stationary
firing, retreating targets, patrol combat/resumption/return, issuer/kind/coordinate
rejection and replacement Move. It uses the same W2 worker/data environment
variables as the ground-attack check. The ground-attack fixture uses worker
victims so ordinary idle combat cannot masquerade as splash damage. Odin source
tests cover fog/invisibility/allied/air filters, patrol endpoints, Original/grid
hotkeys, authoritative intention dispatch, PUD rules and range research. These
checks do not establish original acquisition cooldowns or whole-order scheduling.


Original Attack-on-terrain dispatch and remembered destination:

```powershell
python maintenance/trace_war2_attack_move.py --exe $war2Exe --output analysis/war2-attack-move.json
C:/odin/odin.exe run maintenance/war2_attack_move -- analysis/war2-attack-move.json
```

The startup check reaches 004c4960(1), stubbing the preceding UI reset and stopping
before graphics initialization. It confirms enhanced behavior and the 400-slot
projectile/effect pool for this executable, independently of match connectivity.
The 32 initial callback decisions execute the original terrain test and order
setter unchanged. The 486 resume decisions capture animation/path setup calls;
they check the one-tile threshold, destination callback and cooldown rather than
claiming original path/timing equivalence.

`TestRealWar2AttackMoveFightsResumesAndStopsAtDestination` uses the same configured
Odin worker/data variables as the other W2 integrations. It distinguishes Move
from attack-move, fights two encounters, checks route resumption/completion/Stop
and rejects foreign entities, buildings, invalid coordinates and hidden/stale
explicit targets. Source tests cover fog, offline and connected input, native
completion rules and the 400th shared effect slot. The native audit's save check
round-trips interrupted intent and imports a version-4 200-slot save into
version 5 with 400 slots; the existing version-1 oil migration remains checked.


Worker/caster acquisition, first aggressor and flee decisions:

```powershell
python maintenance/trace_war2_acquisition_policy.py --exe $war2Exe --output analysis/war2-acquisition-policy.json
C:/odin/odin.exe run maintenance/war2_acquisition_policy -- analysis/war2-acquisition-policy.json
```

This compares 17,380 policy branches in 004a8a10, 440 worker-retaliation decisions,
5,280 first-aggressor assignments in 004a9260, and 2,048 flee decisions/destinations/
RNG states in 004a8bb0. Scan results, economy, neighbor assistance and destination
setup use capture stubs; the flee RNG/table arithmetic itself executes unchanged.
The trace invalidates Unicorn's translated blocks after modifying return stubs.
It does not claim original AI, path or dispatcher timing equivalence.

`TestRealWar2WorkerAndCasterAttackMove` exercises the installed worker with eight
subcases: idle worker fleeing, worker movement, worker retaliation/Stop, each of
the four caster kinds, and caster military filtering/manual Attack. Source checks
also cover post-selection filtering, invisibility, first-threat retention,
ally/building gates, and fleeing from a received hit outside vision. The save
harness preserves the new first-aggressor field in version 6 and accepts older
versions. Complete worker interruptions, idle-caster integration, neighbor
assistance, spell-specific threats and demolition behavior remain separate work.


W2 demolition command and unit-blast checks:

```powershell
python maintenance/trace_war2_demolition.py --exe $war2Exe --output analysis/war2-demolition.json
C:/odin/odin.exe run maintenance/war2_demolition -- analysis/war2-demolition.json
```

The checker pins the original executable hash and compares wrapper/card metadata,
84 target/terrain order decisions, 512 deduplicated eight-cell blasts, eight
context-click classifications and 1,024 ordinary building target points. Original
004a9d70/004a9fc0/004bd8f0 execute with terrain mutation, effect/audio calls,
threat/UI bookkeeping and entity removal captured; removal clears the fixture's
occupancy cells. Full terrain/death/dispatcher/mixer parity is outside this trace.
The blast matrix includes allied/enemy owners, invulnerability, repeated occupants
and HP values around both 200-damage boundaries.

`TestRealWar2DemolitionOrders` runs both kinds through manual entity/coordinate
Demolish, attack-move, Patrol, Stop and ordinary melee Attack. It also checks
post-removal explosion audio and invalid issuers/entities/coordinates. The separate
hidden-target check rejects an explicit fog-hidden ID without changing the match.
`TestWar2DemolitionCommandAdmission` allows wire command 17 only for W2. W2 save
version 7 round-trips demolition intent and retains previous-version migration.
That unit-blast trace does not cover terrain destruction; the complete terrain
comparison below covers it. Richer building-corner approach selection remains open.


W2 complete demolition terrain, worker stencil and CV4 conversion comparisons:

```powershell
python maintenance/trace_war2_demolition_terrain.py --exe $war2Exe --output analysis/war2-demolition-terrain.json
C:/odin/odin.exe run maintenance/war2_demolition_terrain -- analysis/war2-demolition-terrain.json $war2Data
```

Set `$war2Data` to the original installed `x86/data` folder. The pinned executable
runs 320 complete 004eab10 terrain mutations across four tilesets, 128 worker
004eb040 patches and 16,384 004c5da0 conversions. Terrain/stencil/region/wall
callees execute unchanged; the diagnostic logger is trapped and any use fails.
Only the converter's installed file read and free are supplied/captured. Generated
traces stay in ignored `analysis/`; installed tables and graphics are not shipped
with this checker. The Odin checker loads those tables from the supplied folder.

`TestRealWar2DemolitionOpensTerrainAndProjectsGraphics` uses installed worker/data
variables. Sixteen subcases verify that a complete barrier blocks a movement
command, demolition changes graphics/flags in observer and player snapshots,
and movement succeeds across the opening. The four forest cases also deliver
lumber from remaining authored forest. Set `WCA_TERRAIN_CAPTURE_DIR` to an ignored
local folder to retain before/after view JSON for visual inspection. Runtime
native-index tags are internal snapshot/save state; authored map formats do not
change. Save version 8 checks preserve these cells and region/passability state.


W2 wall damage, coordinate damage, projectile impact and terminal-boundary checks:

```powershell
python maintenance/trace_war2_wall_damage.py --exe $war2Exe --output analysis/war2-wall-damage.json
C:/odin/odin.exe run maintenance/war2_wall_damage -- analysis/war2-wall-damage.json $war2Data
```

The pinned original executable supplies 30,720 accumulator decisions, 128 complete
point/splash terrain cases, 4,620 null-target damage/RNG rolls, 192 impact routes,
256 updater-2 flight/impact boundaries and 24 fighter context-click classifications.
The arithmetic matrix captures transition calls; the complete terrain cases run
native stage, propagation and region routines unchanged. Impact routing captures
unit-damage/effect/sound dependencies. The updater-2 comparison captures animation
setup while checking its transition byte, position, counters and RNG unchanged.
No complete dispatcher, mixer or unit-splash scheduling parity is inferred.

`TestRealWar2WallAttacksOpenRoutes` uses installed worker/data variables. Twenty-four
subcases exercise melee/Archer/Ballista/Catapult attacks and siege Attack Ground
across all four tilesets, including Stop, issuer/target validation, projected
terrain and passage through the opening. Projected projectiles intentionally
omit internal attacker/target IDs and payload; the test checks their visible
presence. Save version 9 preserves separate per-cell wall accumulators and active
wall orders. Authored maps keep their prior format. Ordinary wall damage uses
SQM bits 0xc; trees/rocks retain their distinct chop/demolition paths.


W2 completed-wall connections and construction-completion ordering:

```powershell
python maintenance/trace_war2_wall_construction.py --exe $war2Exe --output analysis/war2-wall-construction.json
C:/odin/odin.exe run maintenance/war2_wall_construction -- analysis/war2-wall-construction.json
```

The pinned original runs 24,768 004eb6e0 connection cases, 128 complete 004eb9d0
stamping maps and 144 004ed4e0 completion cases. Terrain functions run unchanged.
Completion cases capture exit/retirement/counter/UI/audio/script dependencies,
checking their critical order and incomplete/dead/non-wall controls while retaining
the original terrain stamp. The emulator map width is restored after unitdata
setup, whose player-table clearing overlaps the width global. Captured retirement
marks the fixture entity dead so a second native completion invocation must not
stamp again. Full original containment/death scheduling is outside this trace.

`TestRealWar2WallsBuildConnectCancelAndRebuild` uses installed worker/data settings.
Eight cases cover both factions/all tilesets, exact connected shapes, stock
construction, costs, cancellation/refund, rejection of retired-wall refunds and
blocked placement, siege destruction, passage and rubble-site rebuilding. Enemy
siege is kept away/moving during non-combat checks so native idle acquisition
cannot kill the builder and confound those assertions. Save schema stays at 9;
completed entities from older Arena builds convert idempotently on match advance.

W2 transport exit geometry, cargo primitives and failed construction exits:

```powershell
python maintenance/trace_war2_transport_exit.py --exe $war2Exe --output analysis/war2-transport-exit.json
C:/odin/odin.exe run maintenance/war2_transport_exit -- analysis/war2-transport-exit.json
```

The pinned original supplies 480 004e2e40 searches with native 004ee080 movement
tables, limits 6/12, alignment/required-marker flags, edges and optional region
constraints. 160 004ee9f0 construction exits and 480 004ee820 individual unloads
retain real searches and wrapper field mutations while capturing retirement,
occupancy writes, script setup, worker cleanup and UI dependencies. A failed
construction exit requests retirement; a failed unload keeps its cargo slot.
The raw selector deliberately reports the original starting point on failure;
comparison checks returned coordinates only when the native search succeeds.

384 004ee600 cases cover six-slot masks and carrier order gates. 384 004be360
dispatches capture per-passenger calls to check SQM flag 2, descending cargo-slot
order and transition back to order 32. These latter primitives are checked library
groundwork, not general transport commands, persisted cargo or networking/UI.
The existing Human-10 helper consumes the native exit geometry and shoreline gate
but retains its separate rescue/delivery implementation.

`TestRealWar2TrappedBuildersRetireOnCompletionAndCancel` uses installed worker/data
settings. Eight cases cover both factions, Farm/wall sites and completion/cancel,
stock costs and refunds, retirement, rejection of later worker commands and
resource stability. The synthetic map intentionally leaves only the worker and
building footprint clear. It isolates the no-exit branch rather than testing a
whole original containment/death dispatcher. Source cases also cover attached
workers in older Arena saves whose completion callback flag was already set.

Recovered call sites for continuing general transport integration (not yet ported
as a connected command system):

- `004d8690`: Move/follow becomes passenger order 34 when its movement class is
  zero, the target carries type flag `0x400`, and the owners match. It also asks
  the carrier to approach unless the carrier current/queued order is 30.
- `004d8120`: carrier shoreline/region routing transitions among orders 30/31/32;
  this is not equivalent to ordinary follow pathing.
- `004be150`/`004be570`: passenger update checks anchor deltas strictly below 3,
  reserves through `004ee600`, hides the unit and enters order 36. The original
  retains a living hidden entity and a six-slot carrier list; Arena's existing
  campaign `alive=false` representation does not establish this lifecycle.
- `004ee820`: individual unload accepts carrier orders 29/32, retains a failed
  slot and clears a successful slot. The shoreline-flag-2 gate is in Unload All's
  `004be360`, not this individual-unload entry.
- `004ee380` -> `004ed860`: transport retirement visits hidden mobile entities
  whose target points at that carrier. Full passenger death/counter/slot handling
  must be connected before generic cargo is exposed to gameplay or the gateway.

The above ownership, hidden-state and order transitions still need a combined
original dispatcher trace. Do not treat the isolated reservation/exit/dispatch
checks as proof of boarding, movement, transport loss or delivery scheduling.

W2 connected transport order/boarding/timer/card checks:

```powershell
python maintenance/trace_war2_transport.py --exe $war2Exe --output analysis/war2-transport.json
C:/odin/odin.exe run maintenance/war2_transport -- analysis/war2-transport.json
```

The pinned original provides 72 `004d8690` boarding gates, 486 `004be570`
boarding mutations (with real slot reservation), 384 `004d8120` destination-order
decisions, 36 `004ef480` visible/hidden/dead timer updates and 256 `004e4850`
cargo-card predicates. Two original UI descriptors check slot 2/icons 162/163.
Route/occupancy/render/script/sound/retirement dependencies are captured; no full
native path planner, dispatcher or ship-loss scheduling comparison is implied.
The generic runtime now consumes the six-slot, range, hidden-timer, region-exit
and card rules. The destination predicate is separately checked; intermediate
native shoreline order visits still differ from the reused Arena route pipeline.

`TestRealWar2TransportsBoardSailUnloadAndKeepCargoPrivate` exercises eight voyages
with installed rules/art in both factions/all tilesets. It checks remote ground/
ship approaches, six passengers/capacity rejection, individual unloading/reloading,
opposite-shore sailing/unloading, owner/enemy/observer projections and loaded
caster mana regeneration. `TestRealWar2TransportLossDoesNotLeaveLiveOrCommandableCargo`
checks both factions against real siege fire. These tests use native-compatible
ground/coast/water tile groups and region rebuilding, not a fake passable ocean.

At the 2026-11-07 pass, W2 saves were version 10 and the simulation revision
was 22 (superseded below). Source cases validate
manifest cross-references, persistence/pending actions, hidden living units,
renderer re-entry and client input/projection. The Human-10 rescue helper retains
its older representation; mixing it with generic cargo is rejected. Unload UI
render checks use `--hud-transport-check` with a supplied fixture map; the flag
seeds cargo for a screenshot and does not stand in for worker voyage coverage.


W2 shoreline gates and departure coordinate search (2026-11-08):

```powershell
python maintenance/trace_war2_transport_shore.py --exe $war2Exe --output analysis/war2-transport-shore.json
C:/odin/odin.exe run maintenance/war2_transport_shore -- analysis/war2-transport-shore.json
```

The pinned original supplies 640 `004d9f80` line gates (including its real
`004ce760`/`004ce500` walker) and 384 `004e2e40` departure searches with the real
`004d93e0` callback, size 1x1 and limit 10. The port preserves even anchors,
class-2 masking and the callback's absence of a separate water-bit requirement.
These two selectors run without captured callees; they do not execute the full
native path planner or dispatcher.

The runtime consumes the destination predicate and both coordinate selectors:
order-31 departure retains its final goal, then reissues normal sailing under
the ordinary ship mask. Boarding and unloading retain their manifests across
legs. Stop/replacement/loss clear deferred travel. Save format 11 persists this
phase; simulation revision 23 supersedes the preceding revision-22 notes.
Source and actual-worker voyage cases check departure, Stop, ordinary sailing,
cargo and opposite-shore unload. Native waypoint generation, exact checkpoint
scheduling and destination normalization remain open comparisons.


W2 original transport destination coordinates (2026-11-08):

```powershell
python maintenance/trace_war2_transport_goal.py --exe $war2Exe --output analysis/war2-transport-goal.json
C:/odin/odin.exe run maintenance/war2_transport_goal -- analysis/war2-transport-goal.json
```

The original supplies 2,560 `004d9910` clip cases across masks/classes 2/3,
region-restricted/unrestricted kinds and forced/optional clipping; 320 complete
`004d9a70` coastal normalizations; and 640 coordinate/follow requests through
`004ef210`. The clip/normalization callees run unchanged. The command-entry cases
capture only the final callback and order/UI cleanup, not the coordinate gate or
follow-pointer clearing. Command-entry cases use idle carrier order 2; queued/
reentrant admission is not compared. Adversarial grids and coherent opposing coasts are both
included; native source identity is pinned.

The runtime now selects the native coordinate before route construction, replacing
Arena's radius-6/cost-ranked coast selection. The fallback is the native 1x1,
limit-8 spiral around the requested point, restricted to that point's REGM and
class-3 mask, without the worker callback's even/water flags. A live SQM overlay
provides original occupancy bits without editing static terrain. A blocked native
coordinate is not silently replaced with a cheaper beach. Native waypoint routing,
blocked-route admission/retry, checkpoint scheduling, following a moving target and campaign rescue remain
separate comparisons. Simulation revision 24 supersedes 23; save format remains 11.


W2 transport blocked-step and no-route decisions (2026-11-08):

```powershell
python maintenance/trace_war2_transport_blocked.py --exe $war2Exe --output analysis/war2-transport-blocked.json
C:/odin/odin.exe run maintenance/war2_transport_blocked -- analysis/war2-transport-blocked.json
```

The pinned original supplies 576 `004da080` mutations across both transport kinds,
orders 3/30/31, all retry nibbles and static/enemy/stationary/moving/swapping/dead
occupants. These cases have no aggressor or AI forest-target branch. Scripts and
other-unit waypoint lookup are captured; retry-word/delay/path-cache/queued-order
mutations execute unchanged. Another 96 cases run `004d9670`/`004d97d0` with supplied
no-path/arrival/exit results, initial movement class 3 and captured scripts/render/
order dependencies. They
check parity, shore/deep-water, unload and queued/immediate/reissue decisions;
they do not execute the full path planner or unit dispatcher.

The runtime freezes the transport movement interpreter at blocked waypoints.
Native retries preserve a moving ally's cached route or invalidate it, delay by
1/15 visits and queue idle on the fifteenth failure. Missing-route commands are
admitted, then resolved by the no-route branch instead of retaining a previous
intention. Native counters can remain in idle until the next intention; stop,
replacement and carrier loss clear pending navigation. Legacy campaign transports
get a collision guard but retain their separate task representation.

Save format 12 persists waits, counters, path rebuilding and pending idle; older
saves default those fields to zero. Simulation revision 25 supersedes 24. Source
checks include cargo/hidden-state preservation, movement freezing, moving-ally
release, failure limit, blocked exit and save validation. The real-worker channel
test first caches a sailing route, then moves another ship into its bottleneck;
it checks stopping without overlap/cargo loss and a new voyage after clearance.
Native waypoint generation, exact checkpoint/queue cadence and AI/aggressor-specific
blocked behavior remain separate comparisons.


W2 native passive-transport waypoint construction (2026-11-08):

```powershell
python maintenance/trace_war2_waypoints.py --exe $war2Exe --output analysis/war2-waypoints.json
C:/odin/odin.exe run maintenance/war2_waypoints -- analysis/war2-waypoints.json
```

The pinned executable executes `004ec6b0` and its original direct ray, both edge
searches, route simplification, 20-direction cache and SQM scratch cleanup without
capturing planner dependencies. **768** cases cover square 32/64/128 grids, classes
2/3, fine/coarse strides, islands/barriers/scattered terrain, mobile occupancy and
long partial caches. Fixtures use point destinations, no target/aggressor and the
historical supplied zero neutral row. That row is not the initialized live-match
default; the later initialized-row comparison corrects this interpretation. The checker compares all
20 cache bytes, the result and every cleaned SQM cell. All six transport checkers
remain local; original executables/data/trace JSON are not tracked.

Another **47** unchanged `004b4910` structure/special-kind/oil-patch footprint grids check
the hard `0x800`, special `0x10` and skipped marking cases. These are distinct from
mobile `0x100`/air `0x200` occupancy, which the point planner can ignore. **294**
`004d9420` arrival predicates cover orders 3/6/30 with both navigation flag modes:
ship-type tolerance applies to ordinary movement even without the coarse bit;
docking uses the exact order-32 range entry.

The runtime replaces A* for generic transport Move/docking/departure/unload point
routes. Cache endpoints trigger refill toward the retained destination, not order
completion. Fine/coarse stride persists in save format 13 (previous saves retain
zero legacy metadata); simulation revision is 26. Source cases check three-cache
travel, hard-building detours, stride/save validation and arrival tolerance.
Actual-worker tests carry a passenger across a 128 map, refill caches and detour
around an island in both factions. The existing voyages/blocker/loss cases pass.

This does not port every unit's planner: passenger ground approaches and other
unit types still use their existing routes. Native logical-tile reservations,
animation/checkpoint scheduling, moving-target/follow/building-target paths and
Human-10 rescue remain separate comparisons. Arena's physical collision guard
still checks intermediate tiles between coarse waypoints until reservation timing
is implemented. Its admission mask ignores air/oil/special nonblocking marks but
blocks surface units and hard structures. Another 384 unchanged `004ec8d0` cases
check direction/stride/clear and native cache-index/facing updates; actual logical
reservation/cache consumption timing is not implied. This bridge is not a full
native movement-session comparison.

W2 coordinate waypoint policy and player ground Move (2026-11-08):

```powershell
python maintenance/trace_war2_point_waypoints.py --exe $war2Exe --output analysis/war2-point-waypoints.json
C:/odin/odin.exe run maintenance/war2_point_waypoints -- analysis/war2-point-waypoints.json
```

The pinned original executes **1,536** point-target `004ec6b0` entries with every
planner callee unchanged. Cases vary unit kinds/classes, order flags, navigation
stride, player status, computer mode, invisibility, aggressors, relationship rows,
existing caches and obstacles. Compare cache bytes/index/result, effective mask,
selected relation row, stale aggressor cleanup and every final SQM cell.
**10,240** direct `004ec530` cases cover pointers, all 16 owners, relationship
rows, animation state and navigation/status flags. Another **384** complete
coordinate Move admissions execute `004ef210 -> 004d8690 -> 004d9b60`, including
destination clipping, with no captured dependencies. All these comparisons pass.

A separate **768** ground blocked-step group captures only `004dfee0` script
initialization. Native `004ec930` other-unit cache lookup executes. Retry words,
waits, invalidation and queued idle match the helper also used by transports.
Those results do not establish dispatcher timing or AI forest/aggressor branches.

`point_waypoints.odin` ports the entry policy. `point_navigation.odin` connects
explicit player ground Move to the existing native constructor, masks, clipping,
20-entry cache refill and blocked-step decisions. Windowed HUD/right-click and
authoritative commands share the route entry; Stop/replacement clears metadata.
Save format **14** preserves final goals, caches and retry state and validates
them; older saves import with no native point metadata. Simulation revision is
**27**. The waypoint marker displays the final goal, not a partial-cache endpoint.

Five source cases cover multi-cache travel, blockers, layer/building admission,
serialization validation and admission after consuming a waypoint. Four actual-worker cases (two factions, fighter
and worker) traverse a 128 map around water, then replace a Move and Stop.
Attack/harvest/follow and non-ground routes retain existing representations.
Maps without complete native region/mask data also retain their prior routing.
Policy fixtures with AI inputs do not mean AI runtime orders have been connected.
Logical destination reservation, visual/checkpoint cadence and complete native
sessions remain separate work. Original executable/data/JSON stay untracked.

W2 attack-move route setup/resume and initialized fallback rows (2026-11-08):

```powershell
python maintenance/trace_war2_attack_routes.py --exe $war2Exe --output analysis/war2-attack-routes.json
C:/odin/odin.exe run maintenance/war2_attack_routes -- analysis/war2-attack-routes.json
python maintenance/trace_war2_point_waypoints.py --exe $war2Exe --output analysis/war2-initialized-waypoints.json --initialized-relationships
C:/odin/odin.exe run maintenance/war2_point_waypoints -- analysis/war2-initialized-waypoints.json
```

**Important correction:** the fallback pointer `00919668` equals
`00919578 + 15*16`. Original `004d6a60` performs `memset(..., 1, 256)` and does
not overwrite row 15. The older zero-row fixtures still establish their supplied
input cases; they did not establish real-match initialization and must not be
used to justify ignoring all passive mobile occupancy. Runtime Move, worker and
transport planners now use the initialized row and secondary player relation.

The initialized trace captures only pre-matrix player setup, network-mode query
and post-matrix vision refresh. Matrix initialization/CRT memset execute, then
planner calls execute without captured dependencies. The comparison checks 1,536
entries and cleaned grids, 10,240 occupant predicates, 384 Move admissions and
768 blocked retries. Only script initialization is captured in the blocked group.
The request/helper now represent both primary fallback and secondary rows.

The attack-route tool checks 576 original admissions through `004ef210` and
`004d8250`, including the raw remembered goal and clipped travel goal. No callees
are captured. Another 2,916 `004a9f10 -> 004ef080` finish/reissue cases capture only
script initialization, retaining original re-clipping. Three supplied immediate
idle transitions check retained memory without invoking the full dispatcher.

The ground attack-move runtime defers first planning until live relationships and
known movement/retry/queued-order flags are available. Native cache refills retain
the clipped leg goal; combat resume re-clips the original request. Cooldown expiry
alone does not reissue idle memory. Save 15 persists order identity, pending-cache
state and idle memory; simulation revision is 28. Version-14 Move metadata remains
readable. Five attack-route source cases and worker/ship stationary-blocker cases
augment the prior suites. Two faction worker scenarios fight through an occupied
one-tile corridor that the old A* setup rejected, then resume and stop.

Targeted pursuit, all other status lifecycles, AI/aggressor-specific blocked
branches and logical reservation/checkpoint cadence remain unverified. The
historical zero-row checker and all six transport checkers still pass at their
explicit scopes. Original executable/data/trace JSON remain ignored.

W2 ground target-pointer goals, ranges and cache retention (2026-11-08):

```powershell
python maintenance/trace_war2_target_waypoints.py --exe $war2Exe --output analysis/war2-target-waypoints.json
C:/odin/odin.exe run maintenance/war2_target_waypoints -- analysis/war2-target-waypoints.json
```

The pinned original runs goal getters `004c3c80/004c3c10`, footprint/region helpers,
attack arrival `004d9420`, target validation `004d9e40/004f03b0` and complete
`004ec6b0` target-pointer construction without captured dependencies. Inputs use
native unitdata and initialized relationship rows, with supplied SQM/REGM and
occupant grids. Compare **2,048** goal/range pairs, **1,536** complete cache/result/
cleaned-grid cases, **192** warm-cache target moves and **2,048** reference gates.
The pure planner cases also cover non-ground/coarse inputs; runtime wiring in
this pass is ground combat, not all follow/transport/worker orders.

`target_waypoints.odin` implements building edge/center and shore-region-corner
geometry and target visibility/validity. `native_waypoints.odin` marks the actual
target rectangle, bounded to map cells. `004ebe20` repeats the goal getter before
coarse snapping, which differs from using raw +84 for building targets. Existing
point/transport fixtures remain valid at their recorded scopes.

`pursuit_navigation.odin` connects ground manual/automatic target orders 9/12 to
the shared constructor, initialized relationship policy and collision guard. A
moving target updates the goal without discarding an unconsumed cache. Arrival,
blocking and cache exhaustion act separately. Manual targets that lose vision
are discarded; the old manual shortcut skipped validation.

Seven new source cases cover target motion/arrival, cache refill, footprint/shore
goals, save references, no-route memory, visibility loss and bounded malformed
footprints. Six actual-worker cases test visible moving targets and mounted
escapes. Save 16 preserves validated target IDs; previous saves remain readable.
Simulation revision is 29. Full native logical reservations, list/order/checkpoint
cadence, status lifecycles and AI/aggressor blocked branches remain outside these
fixtures. Original executable/data/trace JSON stay ignored.

W2 ground Patrol admission, arrival memory and combat resume (2026-11-08):

```powershell
python maintenance/trace_war2_patrol.py --exe $war2Exe --output analysis/war2-patrol.json
C:/odin/odin.exe run maintenance/war2_patrol -- analysis/war2-patrol.json
```

The pinned original executes `004ef210/004d8860/004d9b60` for **576** admissions
and clips, then `004a9f30` for **576** explicitly supplied arrival positions.
Neither group captures dependencies. Another **288** remembered resume cases
execute `004ef080/004d8bd0`, capturing only script initialization `004dfee0`.
The checker compares active/clipped goal, return point, both remembered points,
remembered order, cooldown, queued order, cache invalidation and cleared target/
auxiliary state. Native order flags are 0x20e and arrival range is zero.

`patrol_navigation.odin` connects actual-arrival endpoint swaps, memory-preserving
combat resume and the 40-tick cooldown to the shared ground point planner. Save
17 marks native Patrol memory; older saves keep legacy endpoints. Simulation
revision is 30. Seven added source cases and four new actual-worker faction
cases cover cache refill, round trips, combat, idle/cooldown, saves and Stop.
These are supplied-transition/routine comparisons, not the full original
movement dispatcher or logical reservation/animation schedule. Trace JSON,
original content and generated binaries remain ignored.

The Patrol checker also compares the connected Odin paths against the same
original frames: **192** enhanced-mode card-supported admissions, **192** supplied
arrivals and **144** supplied resume/cooldown cases pass. The wider pure/native
fixture includes kinds that the current combat card does not expose for Patrol;
those are not counted as connected user commands. Evidence:
`analysis/patrol-oracle.log`.

W2 resource-depot selectors and owner-list creation (2026-11-09):

```powershell
python maintenance/trace_war2_depots.py --exe $war2Exe --output analysis/war2-depots.json
C:/odin/odin.exe run maintenance/war2_depots -- analysis/war2-depots.json
```

The pinned original runs `004eccf0` owner-list allocation, full `004dab60` and
`004da700` selection, `004b4730` footprint distance and `004b4d50` refinery-region
scanning unchanged. **2,048** cases pass with no captured dependencies. Worker
position, map regions, creation records and completion flags are supplied; this
is not a mine-entry, pathfinding or full dispatcher comparison.

The checker also compares **1,024** supplied cases through the Odin selection
adapter, including Peasant/Orc-tanker inputs. A* success is separate: selection
must remain the same even when routing fails. The runtime adapter orders stable
creation slots in reverse to match prepended creations; ownership-transfer list
reordering remains unimplemented. JSON, originals and generated binaries remain
ignored. Six added W2 source cases and four actual-worker faction cases cover
detours, cargo return, eligibility, footprint regions, ties and blocked delivery.
Simulation revision is 31; save format remains 17. Full harvesting movement and
containment/entry/exit timing remain separate work.

W2 ground resource-building routes (2026-11-09):

```powershell
python maintenance/trace_war2_harvest_routes.py --exe $war2Exe --output analysis/war2-harvest-routes.json
C:/odin/odin.exe run maintenance/war2_harvest_routes -- analysis/war2-harvest-routes.json
```

The pinned original executes command callbacks `004d85e0/004d8960` through
`004ef210`, native clipping, arrival `004d9420` and the full `004ec6b0` target
planner with unchanged callees. **1,024** admissions/clips, arrivals and caches/
cleaned SQM results pass, with no captured dependencies. Orders 23/24 both have
flags 4 and arrival range 1. The same inputs also check 1,024 connected Odin
admissions and initial clipped metadata; already-in-range requests have no cache.

Fixtures supply visible target buildings, initialized relation rows, SQM/REGM
and unitdata. This is not a full movement/animation dispatcher or mine-entry
comparison. Seven new source cases and four actual-worker faction cases cover
refill, arrival, failed routes, cargo/stock preservation, retargeting, saves and
blocked-worker retaliation. Save 18 and simulation revision 32 require matching
builds. Original content, generated traces and binaries remain ignored.

W2 contained gold-mine visits and exits (2026-11-09):

```powershell
python maintenance/trace_war2_mine_containment.py --exe $war2Exe --output analysis/war2-mine-containment.json
C:/odin/odin.exe run maintenance/war2_mine_containment -- analysis/war2-mine-containment.json
```

The pinned original runs 256 supplied second-entry visits at `004c9820` and 512
exits at `004c9bf0` through the real depot selector, admission/clip, exit search
`004ee9f0/004e2e40` and occupancy helpers. Worker kind, stock/count, terrain,
contained state and target records are supplied. Visibility/selection/temporary
vision/depletion/failed-exit retirement callbacks are captured, with retirement
marking the supplied worker dead. Entry results compare reservation, raw cargo,
count/frame, relocation, hidden state, wait and order. Exits compare queued
order, 3x3/12-step geometry, placement/failure, visibility, count/frame and wait.

Both worker kinds, depot/no-depot and successful/blocked exits are included.
This is not the first-entry animation or full dispatcher/death sequence. The
Odin adapter bridges native anchor pixels to Arena center coordinates. Runtime
containment, save 19 and revision 33 have source/live-worker checks described in
PROJECT_STATUS.md; original content, traces and binaries remain ignored.

W2 first mine-entry animation through the native updater (2026-11-09):

```powershell
python maintenance/trace_war2_mine_entry.py --exe $war2Exe --output analysis/war2-mine-entry.json
C:/odin/odin.exe run maintenance/war2_mine_entry -- analysis/war2-mine-entry.json "$war2Data/Rez/script.bin"
```

The pinned original commits supplied order 25 through 004ed950, then runs the
real 004eea80 updater/interpreter and 004c9820 twice. 192 sequences / 3,408 visits
cover both workers, eight approach octants, slow/normal/haste, missing targets
before/after the first step and targets dying during the walk. Move and Stop
attempts leave the native entering worker unchanged. Visibility, selection,
temporary sight, depletion, retirement and final rendering are captured; the
retirement capture sets the dead flag, without claiming the full native death
sequence. Supplied mines contain 20 stock and start empty of workers.

The checker verifies the script SHA-256, bridges native anchor pixels to Arena
centers and runs the connected Odin entry controller. It compares motion fields,
logical position, source-cell occupancy, stock/count/frame, order and presence/
cargo semantics. Raw hidden cargo flags map to Arena's existing typed cargo;
retired cargo is excluded after the captured retirement call. Routes before the
committed entry, full selection-list mutation and original whole sessions are
outside this fixture. Generated JSON, installed script bytes and binaries remain
ignored. Source fixtures use authored synthetic bytecode, not bundled game data.

W2 ground depot work through the native updater (2026-11-10):

```powershell
python maintenance/trace_war2_depot_work.py --exe $war2Exe --output analysis/war2-depot-work.json
C:/odin/odin.exe run maintenance/war2_depot_work -- analysis/war2-depot-work.json "$war2Data/Rez/script.bin"
```

168 sequences / 26,130 updater visits start from a supplied arrived order 24.
The pinned original executes 004c9d30/004ed950, 004eea80/00484990, entry/deposit
004c9820/004c96a0 and exit/reissue/clip/search 004c9bf0/004ee9f0/004e2e40 unchanged.
Fixtures cover both workers, slow/normal/haste, gold/lumber to town halls and
lumber to mills, automatic/manual return, two approach octants, invalid entry
and blocked exits. The mill fixture enables its existing lumber bonus counter.
Worker status is human; computer-specific exit job choice is not exercised.

Visibility, selection, temporary sight, retirement and final rendering are
captured. Retirement sets the dead flag; stale hidden/cargo/queued data after
that capture is excluded. The checker uses the installed script's SHA-256 and
compares the connected Odin controller per update, including bank arithmetic,
raw cargo, logical/pixel position, motion state/PC/wait/direction, source-cell
occupancy and queued source goal/order. It stops at exit, before the general
queued-order dispatcher resumes. Parent-building destruction and full sessions
are not emulated. Source tests separately cover exit holds, simultaneous
workers and complete saves. Original assets, script bytes, JSON and binaries
remain ignored; source bytecode fixtures are authored test programs.

W2 oil tanker work through the native updater (2026-11-10):

```powershell
python maintenance/trace_war2_oil_work.py --exe $war2Exe --output analysis/war2-oil-work.json
C:/odin/odin.exe run maintenance/war2_oil_work -- analysis/war2-oil-work.json "$war2Data/Rez/script.bin"
```

234 sequences / 33,102 updater visits start from supplied arrived orders 23/24.
The pinned original executes 004c9e60/004c9d30, commit 004ed950, updater/interpreter
004eea80/00484990, entry/reservation 004c9820, deposit 004c96a0, exit/selection/
reissue/clipping 004c9bf0 and class-2 exit search 004ee9f0/004e2e40. Both tanker
kinds, slow/normal/haste, platforms, shipyards/refineries, no depot, manual/auto
delivery, invalid entries, water/occupied/dry exits and even/odd parent anchors
are supplied. Stock is 20; worker status is human; regions are supplied as 4000.

Visibility, selection, temporary sight, depletion, retirement and final render
callbacks are captured. Retirement sets the dead flag; stale hidden/cargo/queued
fields after it, and cancelled-entry goals, are excluded. The checker verifies
the installed script SHA-256 and compares connected controller motion/PC/wait/
direction, logical/pixel position, raw cargo, bank, stock, busy count/frame,
occupancy and queued goals/orders. It stops at exit, before general queued-order
dispatch. Native approach paths, full depletion/parent death, AI policy and whole
sessions are outside this fixture. Source tests separately cover depletion,
exit holds, legacy visible-work adoption, complete saves and controls; live-worker
tests cover both factions and hidden surrender. Original assets, script bytes,
trace JSON and binaries remain ignored; source bytecode fixtures are authored.

W2 tanker resource target caches and logical waypoint consumption (2026-11-10):

```powershell
python maintenance/trace_war2_oil_routes.py --exe $war2Exe --output analysis/war2-oil-routes.json
C:/odin/odin.exe run maintenance/war2_oil_routes -- analysis/war2-oil-routes.json
```

768 cases execute original resource admission/clip, 004ed950 commit, 004d9420
arrival and complete 004ec6b0 caches, with exact SQM cleanup comparisons. Both
tanker kinds and platform/shipyard/refinery targets occur on 32/64/128 supplied
maps. Native class-2 flags/mask, legal even starts and initialized relations are
used. Shore footprints, odd/even building anchors, region differences, land and
occupancy blockers occur. No native dependencies are captured. The installed
script initializes commitment; script bytes remain ignored.

256 chains / 3,260 supplied-anchor visits / 355 cache chunks compare connected
commands and waypoint consumption. Original 004ec8d0 admits destinations; the
fixture then explicitly relocates the logical anchor using 004b5000/004b4a00.
Original pixel animation, destination-reservation cadence, blocked retries,
queued-order dispatch, contained work, AI and full sessions are excluded.

The installed-worker `TestRealWar2OilLongRoutesAndUnreachableLegs` uses 64x64
maps for its normal cache-refill/blocked-leg checks. Set
`WCA_OIL_ROUTE_LARGE_MAP=1` to run the same checks on 128x128 with a larger tick
allowance. The ordinary suite keeps this variable unset. Source tests separately
exercise 128-wide routes, mid-step arrival prevention and six full saves.

W2 tanker delivery-target loss and native reservation evidence (2026-11-11):

```powershell
python maintenance/trace_war2_oil_retarget.py --exe $war2Exe --output analysis/war2-oil-retarget.json
C:/odin/odin.exe run maintenance/war2_oil_retarget -- analysis/war2-oil-retarget.json
```

96 sequences / 2,336 updater visits execute original movement, interpreter,
target validation, depot selector, reissue/commit and idle. Both tanker kinds,
manual/automatic work, old shipyards/refineries and ready/absent/unfinished/
different-region replacements occur. Target removal is supplied before the
first step, during a reserved step or on an odd sprite tile. Readiness/death and
owner-list changes are supplied; the old footprint stays an obstacle. Vision,
sound, selection and final rendering callbacks are captured. Native building
death/rubble, AI, later delivery and whole sessions are excluded.

64 supplied loss inputs show the reserved even logical destination ahead of
the sprite, including 32 odd-sprite-tile inputs. The connected Odin checker
compares **96 decisions/admission goals only**, supplying the original decision's
logical anchor. It does not compare Arena's per-update sprite motion or
reservation timing. The one-byte authored script sentinel in this decision
checker enables the live route path; no script instructions execute there.
Installed script bytes are used by the native tracer and remain ignored.

`TestRealWar2OilDeliverySurvivesDepotDestruction` uses three demolition units
to destroy the current shipyard during a real worker match. Eight faction/
manual-policy/replacement cases cover delivery to a surviving refinery and
loaded idle without a replacement. No test-only kill command is exposed.

W2 full tanker approach/checkpoint updates (2026-11-13):

```powershell
python maintenance/trace_war2_tanker_steps.py --exe $war2Exe --output analysis/war2-tanker-steps.json
python maintenance/trace_war2_oil_retarget.py --exe $war2Exe --output analysis/war2-tanker-loss.json --unit-sound
C:/odin/odin.exe run maintenance/war2_tanker_steps -- analysis/war2-tanker-steps.json "$war2Data/Rez/script.bin" analysis/war2-tanker-loss.json
```

480 approach/interruption/blocked sequences / 88,380 updater visits and 96
target-loss sequences / 2,336 visits compare the connected updater per visit.
The checker pins executable/script hashes and compares raw animation, logical/
pixel positions, moving-cell occupancy, orders, cargo, targets and live goals.
Stale idle goals are excluded. Both tankers, source/depot orders, eight directions,
slow/normal/haste, odd/even parents and odd-sprite Stop/Move/resource commands occur.
Original admission/commit, interpreter, movement, planner and map unlink/link run.

Initial orders are explicitly committed. Vision, selection, sound and final render
callbacks are captured; the upstream sound byte is supplied. Blocking fixtures
supply an allied mover with a persistent walking state/next waypoint and do not
advance that actor's dispatcher. Target death/list removal is supplied, retaining
the old footprint. Full AI, death/rubble, selection lists and audiovisual sessions
are outside the trace. Original script bytes, trace JSON and binaries stay ignored.
Source script fixtures are authored bytecode.

The source suite separately covers 14 complete navigation save checkpoints,
snapshot privacy/projection, death cleanup and two moving tankers crossing.
`TestRealWar2TankerReservedStepsAndMidStepCommands` runs eight real-script worker
cases for both factions and Stop/Move/Harvest/Return during an odd sprite tile.

## W2 exit-hold commands (2026-11-13)

```powershell
python maintenance/trace_war2_oil_work.py --exe $war2Exe --output analysis/war2-oil-exit-commands.json --exit-commands
C:/odin/odin.exe run maintenance/war2_oil_exit -- analysis/war2-oil-exit-commands.json "$war2Data/Rez/script.bin"
```

432 cases compare 9,972 post-exit updates and 66,096 repeated contained-work
history visits. Commands occur at offsets 0/7/24 after platform, shipyard and
refinery exits for both factions and all three speed modifiers. No command,
Stop, Move and resource changes compare raw animation, logical/pixel position,
orders, live goals, cargo, bank and stock. Hashes pin executable and script.
Callbacks and the supplied sound byte are documented by the tracer; stale idle
goals, later trips/source memory, repeated replacement, parent death and full
AI/selection/audiovisual sessions are excluded. Captured data/assets stay ignored.
TestRealWar2TankerExitHoldCommands runs twelve actual-worker cases.
The configured maintenance Go suite uses a 900-second timeout.

## W2 initial/repeated command queues (2026-11-13)

```powershell
python maintenance/trace_war2_tanker_queue.py --exe $war2Exe --output analysis/war2-tanker-queue.json
C:/odin/odin.exe run maintenance/war2_tanker_queue -- analysis/war2-tanker-queue.json "$war2Data/Rez/script.bin"
python maintenance/trace_war2_oil_work.py --exe $war2Exe --output analysis/war2-oil-exit-replacements.json --exit-replacements
C:/odin/odin.exe run maintenance/war2_oil_exit -- analysis/war2-oil-exit-replacements.json "$war2Data/Rez/script.bin"
```

1,728 initial/repeated queue cases compare 19,176 updater visits; 432 exit-hold
replacement cases add 6,984 post-exit visits and repeat 66,096 contained-history
comparisons. Initial queues are admitted without forcing commit. Both tankers,
three modifiers, supplied idle waits and successive Stop/Move/resource commands
occur. Original callbacks, interpreter, updater, navigation and occupancy run.
Idle-fidget timer eight and the upstream sound byte are supplied; selection,
vision, sound and render callbacks are captured. Hashes pin executable/script.
Later-trip source memory, parent death, AI, random idle presentation and full
sessions remain excluded. Trace JSON, original script and binaries stay ignored.
TestRealWar2TankerInitialCommandBatches adds twelve actual-worker cases.

## W2 source memory and exit-hold target loss (2026-11-13)

```powershell
python maintenance/trace_war2_oil_work.py --exe $war2Exe --output analysis/war2-oil-memory.json --source-memory
C:/odin/odin.exe run maintenance/war2_oil_memory -- analysis/war2-oil-memory.json "$war2Data/Rez/script.bin"
python maintenance/trace_war2_oil_work.py --exe $war2Exe --output analysis/war2-oil-exit-loss.json --exit-loss
C:/odin/odin.exe run maintenance/war2_oil_exit_loss -- analysis/war2-oil-exit-loss.json "$war2Data/Rez/script.bin"
```

96 memory cases compare 18,704 updater visits through delivery, contained work,
exit hold and source-order commit/manual idle. 72 supplied target-loss cases add
2,016 post-exit visits and repeat 11,016 contained-history comparisons. Hashes
pin executable/script; sound, vision, selection and render callbacks are captured.
The sound byte and idle-fidget timer eight are supplied; sources remain alive
and nondepleting in the memory matrix. Target-loss mode supplies death/list removal
and retains the old pointer/footprint. Full AI/death/rubble/selection, depletion,
source death before Return, random idle presentation and sessions are excluded.
Original script bytes, trace JSON and binaries remain ignored.

TestRealWar2OilSourceSurvivesStopAndMove runs four actual-worker return cycles;
TestRealWar2OilExitHoldSurvivesDepotDestruction runs eight cases, checking death
during the hold. Reissued Return cases in the older lifecycle test now require
source resumption rather than interpreting Stop as a source-memory reset.
The full configured Go timeout is 1200 seconds.

## W2 dead-source and final-reservation lifecycles (2026-11-15)

```powershell
python maintenance/trace_war2_oil_work.py --exe $war2Exe --output analysis/war2-oil-source-lost.json --source-lost
C:/odin/odin.exe run maintenance/war2_oil_memory -- analysis/war2-oil-source-lost.json "$war2Data/Rez/script.bin"
python maintenance/trace_war2_oil_work.py --exe $war2Exe --output analysis/war2-oil-life.json --lifecycle
C:/odin/odin.exe run maintenance/war2_oil_lifecycle -- analysis/war2-oil-life.json "$war2Data/Rez/script.bin"
```

96 supplied dead-source returns compare 18,704 original updates. 84 lifecycle
cases compare 3,930 visits using stock one/two and original 004ee6a0 release after
zero/75 hidden updates. Final retirement, vision, selection, sound and render are
captured. Source-loss sound byte and idle-fidget timer eight are supplied. Hashes
pin executable/script. Full rubble, oil-patch/owner-list retirement, AI, prior-
source switching at final extraction and complete sessions remain excluded.
Dead-parent counters are excluded after retirement; live parent frames are checked.
TestRealWar2OilFinalLoadsAndContainedParentLoss adds eight actual-worker scenarios,
including both factions' complete 25-load depletion and one-update contained release.
Original script bytes, trace JSON and binaries stay ignored.

## W2 ordered forest search and arrived lumber work (2026-11-15)

```powershell
python maintenance/trace_war2_lumber.py --exe $war2Exe --output analysis/war2-lumber.json
C:/odin/odin.exe run maintenance/war2_lumber -out:analysis/war2-lumber-check.exe -- analysis/war2-lumber.json $war2Data
```

512 searches execute original 004eaf20/004e3010/004eaf60, including failed-search
coordinate mutation, claimed trees, occupied ground and multiple regions. The
ordered rings stop when they no longer touch the worker's region. 48 sequences
run original 004eea80 after committing order 23 already in range: both workers,
four installed terrain tables, slow/normal/haste, with/without a lumber mill.
Across 68,688 updates the checker compares raw animation, work counter, cargo,
committed order/goal, pending-order sentinel, selected sound/C-rand state and
claimed region; final native tiles, live SQM and REGM also agree. Executable,
script and tree/wall table hashes are pinned. Commit supplies the initial dirty
flag and three-update animation wait to the Odin fixture.

Vision, sound playback and render callbacks are captured; aggressor and AI are
absent. These fixtures establish arrived work/search behavior. They exclude the
approach, interruption admission, containment/return movement and full sessions.
Arena's ground pixel/reservation bridge still needs original scheduling work.
Only chopping's use of the original shared C-rand stream is modeled here; other
consumers and mixer/channel behavior remain separate work. Eight actual-worker
cases cover both factions/four terrain sets, claim/Stop/reissue, loaded travel,
hidden deposit and repeated 125-lumber mill credits. The demolition integration
now allows the original animation-checkpoint work duration before delivery.

## W2 arrived repair work and queued Stop (2026-11-15)

```powershell
python maintenance/trace_war2_repair.py --exe $war2Exe --output analysis/war2-repair.json
C:/odin/odin.exe run maintenance/war2_repair -out:analysis/war2-repair-check.exe -- analysis/war2-repair.json $war2Data
```

864 sequences execute original 004eea80 after committing repair order 27
already in range. They cover both workers, town hall/lumber mill/shipyard,
slow/normal/haste, initial shared target credit zero/one, empty/gold-loaded/
lumber-loaded workers, full repair, empty or exhausted resources, target death,
target restored to full health, bank loss and explicit queued Stop. Across
37,368 updater visits the checker compares raw animation/interpreter state,
facing, supplied sound byte, target HP/credit, both resource banks, retained
cargo, active order and queued-order sentinel. Original executable, installed
script and unitdata hashes are pinned. Normal-speed work checkpoints are 25
updates apart in the recorded worker script; modifiers change the interpreter's
waits rather than applying extra HP every update.

Vision, playback, rendering, localized warning lookup and resource-warning UI
are captured. Arrival is supplied, as is the previously recovered worker sound
byte 57 before each visit. Upstream sound assignment, actual warning presentation,
mixer behavior, aggressor/AI and ground approach/reservation scheduling are not
traced by this fixture. Shared credit is target state (+84), not per worker.

Six actual-worker cases cover both factions: two workers repair a damaged town
hall to full for the expected shared cost; one worker Stops at exactly the next
normal-speed work checkpoint without another heal and can restart; two workers
with one gold/one lumber deliver exactly eight HP, spend once and both idle.
Eight source tests add approach/arrival, terminal route failure, legacy-job
compatibility, death cleanup and three full save/load continuation checkpoints.
Other queued replacements, target ownership/construction-state changes,
remembered resource-source restoration across repair replacements, approach
and interacting original sessions remain separate acceptance work.

## W2 selection audio and client speed diagnostics (2026-11-15)

```powershell
python maintenance/trace_war2_selection_audio.py --exe $war2Exe --output analysis/war2-selection-audio.json --odin-out games/warcraft2/selection_voice_rules.odin
C:/odin/odin.exe run maintenance/war2_selection_audio -out:analysis/selection-audio-check.exe -- analysis/war2-selection-audio.json $war2Data
C:/odin/odin.exe build maintenance/war2_client_check -out:analysis/client-speed-check.exe -o:speed
& ./analysis/client-speed-check.exe $war2Runtime $war2Data $mapPath normal 7
& ./analysis/client-speed-check.exe $war2Runtime $war2Data $mapPath stall 7
```

The original normal selection table is **008c3828**; **008c36c8** is the
acknowledgement table used after commands. 14,848 direct normal callbacks cover
58 kinds, four scenario contexts and 64 RNG seeds. Another 468 original
004c7fe0 dispatcher cases cover ready/unfinished/burning building states and
owned/foreign/neutral owners, capturing only the sound backend. The checker
compares returned IDs and RNG, decodes 198 bank/sample combinations, opens audio
independently of the menu, survives clearing temporary path memory and starts
the selection track. Repeated annoyed-click history, special critter sequences,
all original mixer/spatial/channel policies and burning-building presentation
are outside these checks. Ready and unfinished building/mine selection is wired
to the client; the recovered burning override is available to callers but is not
a complete burning-building integration.

The client probe imports the real W2 session with Arena's tracking allocator,
renders for five seconds at the requested speed and prints ticks, frames and
timing totals. It leaves persisted speed unchanged. `stall` inserts 100 ms per
presentation; `move` or `move-stall` also issues a twelve-tile horizontal move to
the first owned mobile unit. Use an open flat map for movement comparisons.
The five-second flat-map checks recorded 250 ticks/384 moved pixels at 7/7,
84 ticks/166 pixels at 1/7 and 250 ticks/384 pixels at 7/7 with the slow renderer.
Before the fix, the campaign stall probe advanced only 133 ticks in 5.075 s;
afterward it advanced 246 in 5.018 s (the final simulated frame accounts for
the outstanding interval). These establish the recorded wall-clock paths, not
performance on all machines/maps or complete original movement scheduling.


## Warcraft II group Move and menu presentation (2026-11-16)

```
C:/odin/odin.exe run maintenance/war2_presentation_check -out:analysis/presentation-check.exe -o:speed -- RUNTIME_DIR DATA_DIR
```

Uses the installed menu music and Button sample with an actual audio device,
checks indefinite looping, playback and movie/briefing pause/resume, renders all
four `blackx.grp` frames in both Classic and HD, verifies effect expiry and click
replacement, then advances nine real footmen with one shared destination for
2,000 match updates. The recorded result has all nine idle in distinct cells
within one tile of the requested point. The checker writes the ignored
`RUNTIME_DIR/analysis/move-marker-preview.png`. The committed source regression
also checks shared goals, ownership filtering and occupied-destination admission.
These checks do not establish original ground reservation scheduling or exact
wall-clock marker timing. The marker uses a local 20 ms presentation clock.


## Warcraft II selection outlines (2026-11-16)

```
python maintenance/trace_war2_selection_outline.py --exe ORIGINAL_X86_EXE --output analysis/selection-outline-native.json
C:/odin/odin.exe run maintenance/war2_selection_outline -out:analysis/selection-outline-check.exe -o:speed -- ABSOLUTE_TRACE_JSON RUNTIME_DIR DATA_DIR
```

The tracer runs `004f0d10`, `004dcdd0` and `004efec0` using installed unit data,
capturing only final rectangle submission at `0050e5f0`. It records both world
endpoints and palette ID for 7,920 selected and 7,920 target-feedback cases.
The checker compares Arena's translated center anchors, all 110 kind extents,
relationship colors and four tileset palettes. It renders an ignored
`RUNTIME_DIR/analysis/selection-outline-preview.png` with both Classic and HD
sprites. Source tests additionally cover custom UDTA odd/even/zero extents and
online team/neutral/observer relationships. Native GPU rasterization and full
render ordering are not emulated. Use `timeout_us=0` for this bounded oracle's
small callbacks; the instruction cap remains in force.


## Warcraft II tutorial menu reference (2026-11-16)

```
python maintenance/analyze_war2_menu_reference.py --video PATH_TO_TWITCHTUTORIAL_MOV
C:/odin/odin.exe run maintenance/war2_menu_check -out:analysis/menu-check.exe -o:speed -- RUNTIME_DIR DATA_DIR
C:/odin/odin.exe run maintenance/war2_menu_check -out:analysis/menu-check.exe -o:speed -- RUNTIME_DIR DATA_DIR main
```

The extractor writes thirteen timestamped original frames and checksums under
ignored `analysis/menu-reference`. The render checker captures both faction
panels on nineteen pages plus five parchment frontend settings pages and a
populated frontend Load browser; `main` captures the
restored title layout. Screenshots are written under the runtime's `analysis`.
`--game-menu-check` on the real W2 session now injects a click on the top HUD
Menu button and requires the modal to open before capturing. The existing
presentation checker also verifies independent music/SFX gain, SFX mute,
Classic/Remastered menu music changes and Unit Speech mute. Menu/source tests
cover draft cancellation, modal shielding, dropdown scrolling, migration and
online restrictions. Full reference scope and remaining differences are in
[WAR2_MENU_REFERENCE.md](../WAR2_MENU_REFERENCE.md).

`C:/odin/odin.exe run maintenance/war2_end_check -out:analysis/war2-end-check.exe -o:speed -- RUNTIME_DIR DATA_DIR`
opens two hidden real campaign sessions. It injects the Menu/End/Surrender
confirmation sequence and checks Defeat, then verifies that confirmed Exit
Program propagates to the embedding host after engine cleanup. It does not
terminate the user's Arena process or certify the original end-result scoreboard.

### W2 native paused scene and mouse controls

```powershell
python maintenance/trace_war2_presentation.py --exe ORIGINAL_W2_EXE --output analysis/war2-presentation-native.json
C:/odin/odin.exe run maintenance/war2_presentation_parity_check -out:analysis/war2-presentation-parity-check.exe -o:speed -- analysis/war2-presentation-native.json RUNTIME_DIR DATA_DIR
```

The identity-pinned tracer executes the original cursor arithmetic and WC1-style
camera branch. It captures 1,806 cursor cases and 54 camera cases and identifies
the embedded pause-shader coefficients. Surface/cursor submission is captured;
native GPU rasterization is not emulated. The checker compares Odin geometry,
the installed hotspot metadata, grayscale/color layering and paused-cache reuse,
then selects all 22 installed cursor states at three sizes in both graphics modes.
The PNG geometry comparison excludes the indexed-only arrow. Fixtures and images
remain ignored; no game graphics or shader source are distributed.


## Warcraft II resource strip and food contributions (2026-11-16)

```powershell
python maintenance/trace_war2_hud_resources.py --exe ORIGINAL_W2_EXE --output analysis/war2-hud-food-native.json
C:/odin/odin.exe run maintenance/war2_hud_resources -out:analysis/hud-resources-check.exe -o:speed -- ABSOLUTE_TRACE_JSON RUNTIME_DIR DATA_DIR
C:/odin/odin.exe run maintenance/war2_hud_campaign -out:analysis/hud-resource-campaign-check.exe -o:speed -- RUNTIME_DIR DATA_DIR
```

The first tool pins the original executable and captures 880 food contributions
from 004b52d0: all 110 kinds, four owners and ready/unfinished states. Only the
unrelated UI notification is captured. The checker pins installed unitdata and
compares used/capacity contributions, then renders both installed HUD widget
atlases across all three resource alignments, the one-million TONS threshold and
over-capacity food. The original food gate, full lifecycle scheduling and native
GPU/text rasterization are not covered. The strip capture is written to the
runtime's ignored `analysis/hud-resource-strip.png`.

The campaign checker renders actual Human/Orc mission-one HUDs in both graphics
modes. Set `WRA_WAR2_CONFIG` to a disposable settings path when isolating the check.
Four ignored `analysis/hud-resource-*-*.png` captures result. Source tests cover
contained passengers/miners/depot workers, construction/death, the 200 display
cap, owner-private JSON snapshots, old snapshot fallback and invalid totals.

The installed-worker `TestRealWar2ContainedMinerRetainsArmyAndSurrenders` now also
requires an owner's food total to survive mine entry/work/exit and reach zero
when surrender kills its hidden worker. Use the existing WCA_LADDER_TEST_EXE and
WCA_LADDER_TEST_WAR2_DATA environment variables. Simulation rules/revision and
save format are unchanged by this presentation metadata.

## Warcraft II training food admission (2026-11-17)

```powershell
python maintenance/trace_war2_training_food.py --exe ORIGINAL_W2_EXE --output analysis/war2-training-food-native.json
C:/odin/odin.exe run maintenance/war2_training_food -out:analysis/training-food-oracle.exe -o:speed -- ABSOLUTE_TRACE_JSON RUNTIME_DIR DATA_DIR
```

The identity-pinned tracer executes admission at 004ac610, start/payment at
004ace10, and completion/refund through 004ad250/004acb00. It compares 9,680
admission cases: all 110 products, four owners, both enhanced states and eleven
used/capacity combinations. Food failure precedes affordability and captures
the original `stat_txt_438` warning. Enhanced admission caps capacity at 200.

Eight both-faction sequences cover simultaneous jobs, capacity loss, blocked
spawns and full capacity. Queued jobs reserve no food; accepted completion
ignores the food warning. The original harness supplies arrived completion
visits and spawn success/failure, capturing unrelated UI/script callbacks.
The Odin checker uses installed unitdata and real Arena production/spawning,
comparing payments, pending counts, food and full refunds. These checks do not
establish native spawn-search or full production scheduler parity.

Six source tests cover contained living units, unfinished farms, player/server/
AI admission, concurrent completion, cancellation and authoritative online
preflight. The configured Go test
`TestRealWar2TrainingFoodGateAndConcurrentProducts` adds four installed-worker
cases (both factions, full or one-free-slot), including a second rejection
after accepted products finish above capacity. It uses
`WCA_LADDER_TEST_EXE` and `WCA_LADDER_TEST_WAR2_DATA`.

The 2026-11-17 optimized build passes all eleven Odin packages (237 W2 tests),
Arena type checking, streaming tests, Go vet and the full configured Go suite
(123 top-level / 462 tests and subtests). The optional local map corpus and social
fixture integrations skip. W2 simulation revision is 46; save format remains 27.
Trace JSON, logs and installed content remain ignored.
