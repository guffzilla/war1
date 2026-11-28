# Original-game parity acceptance index

Reviewed 2026-11-15. This is a source-indexed working inventory, not a completed
inventory of every original state or a completion percentage. A command appearing
in a worker proves an entry point exists. A native comparison proves only its
recorded inputs, captured dependencies and transitions. An authoritative-worker
test proves the recorded Arena integration. None alone proves an entire command,
mission or presentation flow matches the original.

Use [PROJECT_STATUS.md](PROJECT_STATUS.md) for current results and dated limits,
[MULTIPLAYER_PARITY.md](MULTIPLAYER_PARITY.md) for historical native evidence, and
[AUDIT.md](AUDIT.md) for release findings. Add original executable/script hashes,
input/state fixtures, trace/checker commands and expected results for new evidence.

## Warcraft I command entry points

The numeric values below are Arena commands, not original executable order bytes.
Source of truth: [multiplayer.odin](games/warcraft1/multiplayer.odin),
`Net_Command_Kind`, validation and `net_apply_command`. The authoritative worker
uses that same command application path in
[server_worker.odin](games/warcraft1/server_worker.odin).

| Arena ID | Command | Acceptance states still requiring explicit original-session coverage |
|---|---|---|
| 1 | Move | Single/group orders, obstruction, moving occupants, interruption, arrival and save/reload |
| 2 | Attack | Target visibility/loss, pursuit, acquisition, damage/death, retaliation and simultaneous combat |
| 3 | Stop | Admission versus execution checkpoints, all moving/working/casting states and replacement |
| 4 | Harvest | Gold/tree approach, entry/work/return, exhaustion, target loss, multiple workers and interruptions |
| 5 | Repair | Arrival, resource charges, damage during repair, target loss, completion and Stop |
| 6 | Build | Footprints, terrain/vision, resources, approach, construction, cancellation and blocked exits |
| 7 | Train | Eligibility, cost/supply, progress, completion, blocked spawn and cancellation |
| 8 | Research | Dependencies, payment, timing, completion, cancellation and building destruction |
| 9 | Cast Spell | Every spell's target rules, payment, timing, effects, expiry, death and order replacement |
| 10 | Return Goods | Both cargo types, automatic/manual policy, depot selection/loss, containment and resumption |
| 11 | Cancel Construction | Refund, worker state, occupation, death, repeated requests and saves |
| 12 | Cancel Training | Refund, production state, supply and repeated requests |
| 13 | Cancel Research | Refund, prerequisites, pending upgrade state and repeated requests |
| 14 | Cancel Wall | Segment/counter state, occupation, refund, worker handoff and repeated requests |
| 15 | Wall Approach | Approach, segment choice, blocked placement, completion, cancellation and owner changes |

W1 has a recorded broad native dispatcher comparison (216 cases, 321 views,
391,330 matching ticks), a self-check and configured worker checks. Those totals
must not be copied into each row as independent proof. The streaming harness is
[run_parity.py](maintenance/run_parity.py); the original-case matrix must be
expanded into explicit row/state links before any row can be closed completely.

## Warcraft II command entry points and current evidence

Source of truth: [worker_orders.odin](games/warcraft2/worker_orders.odin). These
are also Arena IDs. Dispatch is game-specific: W1 ID 14 is Cancel Wall, while W2
ID 14 is Attack Ground. Keep the game identity with commands, matches and replays.

| Arena ID | Command | Current evidence / material limits |
|---|---|---|
| 1 | Move | Ground point caches and tanker/transport routes have scoped native/worker checks. Other movers, group interactions and full scheduling remain open. |
| 2 | Attack / attack-move | Targeted ground routes, acquisition and combat checks exist; all movement classes and interacting pursuit/death states are not closed. |
| 3 | Stop | Tanker initial/walking/hold checkpoints have native comparisons. Other actors and full repeated-order state combinations remain open. |
| 4 | Harvest | Ground gold/depot and oil entry/work/exit have scoped comparisons. Timber now compares 512 ordered searches and 48 arrived chopping sequences (68,688 updates): claims, work checkpoints, selected sound/RNG, terrain mutation and depot commitment. Ground movement/interruption scheduling, contested-worker sessions and broader multi-source/death/AI interactions remain open. |
| 5 | Repair | 864 arrived updater sequences / 37,368 visits compare animation, work/credit/resources, cargo, facing, completion, target loss and queued Stop. New jobs use native target caches; worker cases cover both factions, two-worker credit/exhaustion and the normal-speed Stop checkpoint. Ground reservation/approach scheduling, broader order replacements, aggressor/owner/AI interactions and full sessions remain open. |
| 6 | Build | Construction exits, cancellation and connected walls have native/worker checks; every structure/terrain/owner/death transition is not closed. |
| 7 | Train | Card eligibility and worker production exist. Every original product, spawn blockage, cancellation and building-loss sequence needs acceptance. |
| 8 | Research | Dependencies, resource gates and production exist with scoped native-derived checks; all upgrade lifecycles remain open. |
| 9 | Cast Spell | [worker_spells.odin](games/warcraft2/worker_spells.odin) connects spell intentions. Every spell/target/expiry/stacking/death combination needs an indexed trace/session record. |
| 10 | Return Cargo | Ground depot selection/containment and oil source-memory/dead-source/depletion cases have comparisons. Broader source switches and full death/list interactions remain open. |
| 11 | Cancel Construction | Refund/reuse/exit checks exist; all simultaneous damage, owner and cancellation combinations remain open. |
| 12 | Cancel Training | Production cancellation is implemented; original-session acceptance per producer/product remains open. |
| 13 | Cancel Research | Research cancellation is implemented; complete prerequisites/refund/owner-loss acceptance remains open. |
| 14 | Attack Ground | Native-derived/worker firing and area-damage checks exist; every weapon/terrain/visibility interaction is not closed. |
| 15 | Patrol | Ground point routes, repeat legs and combat resumption have checks. Other movement classes and full scheduling remain open. |
| 16 | Stand Ground | Card/worker behavior and acquisition checks exist; all unit/weapon/spell interactions remain open. |
| 17 | Demolish | Unit/terrain demolition and wall-route opening have checks; full original death/rubble/list/chain-effect behavior remains open. |
| 18 | Board Transport | Original boarding gates, hidden cargo and worker integrations exist. Complete multi-actor/shore/death scheduling remains open. |
| 19 | Unload Transport | Six-slot exits, coastline routes, blocked exits and cargo privacy have checks. Every terrain/cargo/death/owner case is not closed. |

Native evidence entry points include the `maintenance/war2_point_waypoints`,
`war2_attack_routes`, `war2_target_waypoints`, `war2_patrol`, `war2_depots`,
`war2_harvest_routes`, `war2_mine_entry`, `war2_depot_work`, `war2_oil_work`,
`war2_oil_memory`, `war2_oil_lifecycle`, `war2_tanker_steps`, `war2_tanker_queue`, `war2_lumber`, `war2_repair`
and `war2_transport*` checkers. Their fixtures and capture limits are documented in
[maintenance/README.md](maintenance/README.md). `server/*_integration_test.go`
contains the corresponding actual-worker scenarios; test counts are not a parity
percentage.

## Cross-command and presentation acceptance

| Area | Required original comparison before closure |
|---|---|
| Shared scheduler | Same-tick admission ordering, animation checkpoints, movement reservations, target changes, cooldowns and script modifiers across command replacements |
| Economy and death | Multiple actors at one source/depot, depletion, source changes, death during entry/work/exit, owner-list cleanup and surviving cargo/army state |
| AI | Job selection, strategic orders, acquisition/retaliation, interruptions, queues and mission scripts over complete sessions |
| Maps | Each terrain/tileset, owner/start rules, occupancy, legal sizes, authored-map round trips and legacy PUD behavior where supported |
| Fog and vision | Original visibility/sight changes, edge masks, minimap colors, hidden units, temporary/shared vision and death of the last vision source |
| Selection and HUD | Click/box/Shift/groups, building/mine outlines, portraits, abilities, production progress, tooltips, hotkeys, fonts and menu layering |
| Audio | W2 normal selection has 14,848 original callback/RNG cases, 468 building/ownership states and 198 decoded bank/sample combinations. Original annoyed-click sequences, full channel allocation/mixing/spatial behavior and integrated-session interruption still require acceptance. |
| Menus and campaigns | Startup/intro, main/custom/campaign menus, unlock/save progression, briefing animation/scrolling/objectives/audio, loading, quitting and end screens |
| Persistence and replay | Save/reload at each transition, legacy migrations, deterministic replays, seek/speed controls and corrupt/incompatible input rejection |
| Platform/distribution | Independent fresh installation/content discovery, repeated engine/editor switching, window/input/loading behavior and native Linux/macOS acceptance |

Arena's eight-player server, LAN/direct connection modes, accounts/social,
ranked ladders/parties, observers, editor extensions and tournaments are deliberate
extensions. They require their own integration/release acceptance; they do not
count as original-game parity and do not close any original-behavior row above.
