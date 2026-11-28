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

## Cross-command and presentation acceptance

| Area | Required original comparison before closure |
|---|---|
| Shared scheduler | Same-tick admission ordering, animation checkpoints, movement reservations, target changes, cooldowns and script modifiers across command replacements |
| Economy and death | Multiple actors at one source/depot, depletion, source changes, death during entry/work/exit, owner-list cleanup and surviving cargo/army state |
| AI | Job selection, strategic orders, acquisition/retaliation, interruptions, queues and mission scripts over complete sessions |
| Fog and vision | Original visibility/sight changes, edge masks, minimap colors, hidden units, temporary/shared vision and death of the last vision source |
| Selection and HUD | Click/box/Shift/groups, building/mine outlines, portraits, abilities, production progress, tooltips, hotkeys, fonts and menu layering |
| Menus and campaigns | Startup/intro, main/custom/campaign menus, unlock/save progression, briefing animation/scrolling/objectives/audio, loading, quitting and end screens |
| Persistence and replay | Save/reload at each transition, legacy migrations, deterministic replays, seek/speed controls and corrupt/incompatible input rejection |
| Platform/distribution | Independent fresh installation/content discovery, repeated engine/editor switching, window/input/loading behavior and native Linux/macOS acceptance |

Arena's eight-player server, LAN/direct connection modes, accounts/social,
ranked ladders/parties, observers, editor extensions and tournaments are deliberate
extensions. They require their own integration/release acceptance; they do not
count as original-game parity and do not close any original-behavior row above.
