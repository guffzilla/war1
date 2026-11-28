# Warcraft Arena project status

Current documentation review: **2026-11-25**, on Windows. Implementation and
validation evidence covers the dated transport, movement and resource lifecycle passes below.
Each dated section retains the check scope and results recorded for that pass. The original 2026-11-05 audit used commit
`9386232cb2b91e12865b8db779da89ca5396ac23`; subsequent work includes uncommitted
working-tree changes. These results do not describe a tagged release.
See [AUDIT.md](AUDIT.md) for the current finding dispositions and historical evidence.

## Ground movement and training contention - 2026-11-25

Explicit point Move for single-tile ground units now reserves the next tile
before the sprite animates. Stop completes that reserved step. Training and
research callbacks run during the producing entity's update. When training
and movement compete for an exit, the order of the two updates determines
whether the producer sees the tile as occupied. W2 uses simulation revision 51
and save format 29. Older saves without a reservation continue from their
stored sprite position.

The W2 check covered 160 captured movement frames for both factions, both
entity orders and Stop during a step. It compared pixel coordinates, animation,
occupied tile, placement request and refund. Allocation was modeled in the
original-code fixture. W1's existing shared-slot dispatcher passed four
blocked-exit scenarios over 4,480 updates. That pass required a verifier change
to load the alternate slot order and supplied animation phase.

Arena/W1/W2 source tests passed 6/8/245. The W2 native/combat/campaign audit
and 200 shortened production schedules passed. The configured backend run
passed 465 tests and subtests, with two optional skips. All six local gateways
responded after the refresh.

## Warcraft II trained-unit placement - 2026-11-25

New units exit around the producing building's footprint using the original
perimeter traversal and the trained unit's movement class. The comparison
ran the installed game's training completion through its requested allocation
coordinates on 420 supplied maps. Arena matched 280 placements and 140 blocked
exits across 12 producer/product pairs, including land, air and naval units.
The inputs cover open and crowded exits, parity of tile coordinates, map
corners and the search limit. Allocation itself was stubbed. Simultaneous
original callback order and subsequent unit initialization remain open.

The rebuilt authoritative worker placed both factions' workers at the expected
exits from two Town Halls. All six focused worker scenarios, 243 W2 tests,
the native/combat/campaign audit, eight W1 tests and six Arena tests passed.
The W1 food and purchase comparisons matched 204 registration views and 108
requests. W2 uses simulation revision 50 and save format 28. All six local
gateways responded after the idle service restart.

A follow-up ran the original dispatcher with two Barracks completing on the
same update and one shared legal tile. The lower occupied entity slot won all
eight cases across both factions, both building positions and both command
sequences. The other owner received 600 gold back. The test supplied a short
duration and modeled the allocator's occupancy write. Four Odin completion
cases reproduce the winner, tile and refund. All 244 W2 source tests passed.
The ordering of production relative to movement and combat still needs tracing.

## Warcraft II production dispatcher checkpoints - 2026-11-20

The original dispatcher calls the production routine at building animation
checkpoints, not on every simulation update. On a queued production order, the
next idle-script checkpoint commits order 37, starts animation state 5 and waits
three updates. The subsequent production-script checkpoints run the visit
routine; traced producers typically visit every five updates. Reaching full
progress still requires one more checkpoint before completion.

Arena now uses that checkpoint path for both training and research. Pending
orders carry a scheduled flag; save version 28 persists it. Older saves load the
missing flag as false and re-enter the production animation on the next
checkpoint. Protocol is unchanged; W2 simulation revision advances to 49.

The original executable, installed unitdata and script are identity-pinned.
Extended traces cover 400 starts and 25,600 dispatcher updates across normal
and shortened jobs, including training and research buildings, shipyards,
foundries, workshops and spell buildings, two owners and five supplied idle
phases. Both isolated Odin logic and actual Match_State updates agree. Research
admission and cost/duration are supplied, and sound, visibility and unrelated
callbacks are stubbed. Shortened cases supply duration 2 and stub original
completion callbacks, so they establish scheduling/animation rather than spawn
or research-effect equivalence. The 243 W2 source tests, native/combat/campaign
audit including save round-trip, Arena type checking, four real-worker training
scenarios and two real-worker research-cadence scenarios pass. The full
configured Go suite passes 124 top-level tests / 465 tests and subtests in
444.139 seconds, with the optional local map-corpus and social-fixture checks
skipped. Arena/W1/W2 source tests pass 6/8/243.

On November 20, the idle local service was restarted with the rebuilt helper
and executable. Six gateways respond and W2 reports simulation ID
`78787dbf595a74b71a4ea9832fae38be7cdfdd3d4f9fd487f7c199e10f2300d1`.
Account, ladder and social JSON hashes were unchanged. This readiness check does
not establish a live two-client match or WAN behavior.

Remaining: original whole-game production dispatch under other producer types,
concurrent producers, cancellation, destruction/capture, research completion and
spawn placement. Arena batches production callbacks after its unit animation
loop; native dispatch executes per entity. The original trace here isolates one
producer and does not establish that ordering or complete campaign/multiplayer
parity. Earlier sections' once-per-update behavior and revision numbers describe
historical passes and are superseded by this section.

## Warcraft II training and research completion boundary - 2026-11-19

Original routine 004ad250 advances a production counter to its limit and
returns without completing. On the next production visit it invokes completion.
Arena now follows this boundary for training and research: the card can show
100% while the job is still active. Cancellation/refund and spawning remain
handled by their existing paths. The pure visit helper also models the original
fast-production arithmetic for comparison; no fast-production cheat is wired.

The pinned original trace compares 136 individual visits, including boundary
and fast-mode cases. Completion callbacks are stubbed and producer state is
supplied. W2's 242 source tests, Arena type check, native/combat/campaign audit
and four real-worker training cases pass. The full Go suite was not rerun. This
does not prove
full production timing: Arena currently visits each job once per match update,
while the original dispatcher's job-visit schedule remains untraced. Spawn search,
completion callbacks, cancellation/death scheduling and research interactions
still require original comparisons. Simulation revision advances to 48; protocol
and save format are unchanged. The earlier sections' revisions and historical
production-timing notes retain their original scope.

## Warcraft II AI farm food threshold - 2026-11-19

The AI now selects a Farm or Pig Farm when the recovered original food-margin
branch requests one. The original calculation includes four future food per
pending Farm, requests more when capacity plus pending food is at most used food
plus three, and stops at capacity 200. It uses 16-bit arithmetic. Arena counts
unfinished Farms and assigned farm build orders without double counting attached
workers. The existing idle-worker construction path places the building.

The pinned original x86 branch comparison passes 11,088 input cases; the Odin
checker compares all original outcomes. Input counters are supplied, so this is
not a comparison of original pending-counter lifecycles, placement, worker
selection or scheduling. Three new source tests cover both factions, threshold
boundaries and duplicate pending orders; all 241 W2 source tests and Arena type
checking pass. Four focused real-worker training food scenarios also pass on the
rebuilt executable. The full backend suite was not rerun. W2 simulation
revision changes to 47; save format and network protocol are unchanged.

Remaining: Arena's AI economy and builder choice are provisional, including the
requirement for an idle worker and one build at a time. It may still fail to
build when all workers are busy. Exact original AI planning, pending-counter
lifecycle, production checkpoint timing and full campaign/multiplayer acceptance
remain open. The earlier statement below that the AI never adds Farms is
superseded by this scoped change.

## Warcraft II original training food gate - 2026-11-17

New offline, authoritative server and AI training commands now check living
food usage before payment. Original 004ac610 gates products below 58; enhanced
capacity is capped at 200. Food accounting is shared with the resource strip,
including contained living miners, depot workers, tankers and passengers.
Unfinished Farms add no capacity. Food-blocked cards dim and player input
reports the original food warning; online input uses the owner-private summary.

The native start path does not reserve food for pending products. Two buildings
can accept training with one slot free. Once accepted, products can finish after
a Farm is destroyed or other products take the last slot, exceeding capacity.
Blocked spawning refunds the full cost. Existing accepted saved jobs continue.

Validation on the rebuilt optimized executable:

- The pinned original matches 9,680 admission cases (110 products, four owners,
  both enhanced states and eleven count scenarios), including error precedence.
- Eight both-faction native start/payment/completion/refund sequences agree.
  Completion visits and spawn outcomes are supplied to the original harness;
  its full production scheduler and spawn-search algorithm are not established.
- Four real-worker scenarios verify both factions' full-capacity rejection,
  concurrent acceptance, exact payment, over-capacity completion and rejection
  of the next product. Six new source tests include hidden army, AI and online
  admission. All eleven Odin test packages pass, including Arena/W1/W2 6/8/237.
- Arena type checking, three streaming tests, Go vet and the retained native/
  combat/campaign audit pass. The full configured backend suite passes 123
  top-level tests / 462 tests and subtests in 485.293 seconds; optional local
  map-corpus and social-fixture checks skip.
- The local backend is running the rebuilt helper and six game gateways.
  Account, ladder and social JSON hashes are unchanged by startup.

W2 simulation revision is now **46**; protocol and save format **27** are
unchanged. Clients/workers need matching rebuilt simulation IDs. The local W2 ID
is `0a993678b7a515938d35a42421dde88af3ea33c298b88a61b8cb9f64789816b0`.
W1's simulation ID is unchanged. Original content, native traces and logs remain
ignored. Evidence includes `analysis/war2-training-food-native.json`,
`analysis/training-food-worker.jsonl` and `analysis/training-food-full-go.jsonl`.

Remaining production work includes exact progress/checkpoint scheduling and
original AI farm planning. The existing AI planner does not add extra Farms;
correctly enforcing food exposes that limitation and can stall further AI
training. The advance-then-finish timing in Arena was not replaced in this pass.
Full sidebar/viewport geometry, wider visual/audio acceptance and other dated
parity gaps below remain open. The earlier resource-strip section's missing
food admission is resolved by this pass; its other boundaries still apply.

## Warcraft II resource HUD and private food totals - 2026-11-16

The top resource strip now draws installed HD/Classic gold, lumber, oil and food
icons with numeric amounts, rather than GOLD/LUMBER/OIL text labels. All four
cells follow the existing left/center/right preference. Amounts from one million
use the installed `hud_resource_tons` string. The food numerator is highlighted
when it exceeds capacity. The strip is adapted to the existing 1280x800 canvas;
this does not establish complete sidebar or original viewport geometry.

Original entity accounting at `004b52d0` and the Farm/town-hall callbacks establish
the food contributions: non-buildings consume one, ready kinds 55/56/57 are
excluded, completed Farms add four capacity and Town Hall/Keep/Castle add one.
The displayed capacity is capped at 200 by `0052f5f0`. Contained living workers,
tankers and transport passengers remain counted. Start-location metadata and
dead entities are excluded from Arena's live total.

Worker views now include an owner-only food summary and a presence flag. Online
HUDs use that authoritative summary rather than deriving an army count from
visible entities. Observers use the same player-zero resource perspective as
before. Invalid totals are rejected before projection; older replay snapshots
without the summary retain a local fallback. No simulation rules, save format,
protocol number or simulation revision changed. Existing in-progress workers
need the new executable to emit the summary; newly created workers use it.

Validation: **231 W2 source tests**, **8 W1 tests**, **6 Arena tests** and Arena
type checking pass. The pinned-original comparison matches **880 cases** across
all 110 unit kinds, four owners and ready/unfinished states. Installed artwork
renders cover both graphics modes, three alignments, large amounts and food
over capacity; four actual Human/Orc HD/Classic campaign HUD captures were
inspected. Four real worker scenarios verify stable food through mine
entry/containment/exit and zero food after surrender kills the hidden worker.
The optimized combined `Warcraft Arena.exe` was rebuilt. The full backend suite
was not rerun. Original assets and captures remain ignored/outside Git.

This pass restores display/accounting, **not original food-limit enforcement in
training**. The current training admission still lacks that recovered gate and
its completion/simultaneous-producer scheduling. Counter death/completion timing
over full original sessions, complete sidebar layout and broader audiovisual
acceptance remain open. Evidence: `analysis/war2-hud-food-native.json`,
`analysis/hud-food-worker.jsonl`, and the runtime's
`analysis/hud-resource-strip.png` / `analysis/hud-resource-*-*.png` captures.

## Warcraft II paused scene and mouse controls - 2026-11-16

Offline pause now uses the original embedded shader's grayscale weights on the
world/HUD before colored dialogs; the blanket dimming overlay is removed. Static
paused frames and modal hover reuse a cached scene. Preferences add Mouse
Interface and 15-100% Mouse Size with preview, Cancel/OK and persistence. The
installed cursor tables/hotspots correct watch/arrow indexing, the cross alias
and centering defaults. Native hardware cursor sizes are independent of window
height and remain available with Classic graphics. Warcraft I mouse style uses
its traced right-click camera branch in offline and connected games without
sending a gameplay order or triggering mine-order feedback. Warcraft II style
remains the default. The native X-origin-for-Y camera quirk is preserved.

Current checks: 226 W2 source tests, eight W1 tests, two shared-cursor tests and
Arena type checking pass. Differential checks cover 1,806 original cursor cases
and 54 original camera cases, plus actual loaded hotspot metadata. Hidden SDL
checks verify grayscale/color layering, caching and all 22 cursor states at
15/30/100% in both graphics modes. Installed W1/W2 cursor selection/cleanup passes.
Forty-four menu renders were regenerated; representative screens were inspected.
The real campaign surrender/exit renderer passed with the grayscale path.
Original GPU rounding/color-space behavior, indexed-arrow rasterization, extended
zoom/rectangular-map camera equivalence, full result screens and sidebar geometry
remain open. Full backend tests were not rerun; protocol/revision are unchanged.
See WAR2_MENU_REFERENCE.md for original addresses and test scope.
The optimized combined `Warcraft Arena.exe` was rebuilt successfully.

## Warcraft II End Scenario and display selection - 2026-11-16

End Scenario now has Restart/Return to Lobby, Surrender, Quit to Menu and Exit
Program, with confirmations recovered from installed dialog definitions. Offline
surrender reaches the existing Defeat overlay without unlocking campaign progress.
Online leaving uses the existing authoritative forfeit path; observers, replays
and completed matches cannot surrender. Lobby return unwinds the current engine
before opening the multiplayer browser. Exit Program propagates to Arena for
normal application cleanup. A configured/editor --map no longer restarts itself
when returning to a menu. Original full end-result scoreboards remain unfinished.

Preferences now offer Display Screen with actual SDL monitor names, draft/Cancel/
OK behavior, persistence and fallback to current placement for missing monitors.
Existing configurations preserve their current placement until an explicit choice.
The final settings rows are fully reachable and Enter/Escape handle open dropdowns.
Cross-monitor fullscreen transitions/hotplug still need live acceptance.

Current checks: 220 W2 source tests, six Arena tests and Arena type checking pass.
Actual hidden campaign SDL checks verify Surrender/Defeat and Exit Program host
propagation after cleanup. The menu checker captures 38 faction and six frontend
pages and checks missing-monitor fallback. One focused Go departure/surrender test
passed. This does not repeat the full backend suite or certify a live two-client
lobby return, exact end-screen parity, or all original preference controls.
Simulation revision and protocol are unchanged. The optimized combined
`Warcraft Arena.exe` was rebuilt successfully.

## Warcraft II named saves - 2026-11-16

The title-screen Load option and in-game Save/Load pages now use one named-save
catalog. Saves are stored in `Saves/Warcraft II` under the W2 runtime; the existing
F11 quicksave remains accessible. Name entry, selection/double-click Load,
keyboard/wheel/thumb scrolling, overwrite/delete confirmations and load validation
are connected. Successful named saves resume play. Invalid saves stay in the
browser. Writes replace the destination only after the new file is complete;
failed replacement preserves the previous save. Online saves remain disabled.

Current checks: 216 W2 source tests passed without reported leaks; Arena type
checking, the native save round-trip, combat and campaign checks passed. Populated
render checks cover 28 faction pages, five frontend settings pages and frontend
Load, with isolated disposable fixtures. Original dialog definitions establish the
name/list/footer arrangement. Exact Remastered save geometry and native Blizzard
save interoperability remain unverified. This uses Arena `.w2save` files. The
simulation protocol is unchanged; the full backend suite was not rerun.

## Warcraft II campaign and frontend menus - 2026-11-16

The menu pass uses the user's `twitchtutorial.mov` and installed skins/fonts.
The title panel/button sizing, Human/Orc campaign pause panels, original menu
order, four options categories and parchment frontend settings have been
restored. Sliders, scrolling, dropdowns, Cancel/OK drafts, tips and objectives are
connected. Settings schema 4 preserves old speed/grid choices and adds working
audio, graphics, scroll, display, minimap, healthbar, portrait and hotkey options.
The top-left graphics/Menu/Pause strip replaces the bottom Menu button. F5/F9
switch graphics; F11 saves; F12 opens Load. Live server pause remains disabled.

All eleven source suites passed (Arena/W1/W2: 6/8/212), as did the W2 native,
combat/campaign harness, three streaming tests, 25 menu render checks and actual
installed-audio checks. SFX mute leaves music active; Classic/Remastered menu
music changes, Cancel/OK and old settings migration are covered. The real Human
campaign menu is opened through an injected HUD click in the render check.
The optimized `Warcraft Arena.exe` was rebuilt successfully with both engines.

[WAR2_MENU_REFERENCE.md](WAR2_MENU_REFERENCE.md) records exact reference times,
implementation scope and remaining differences. Named saves are covered above;
remaining original preferences, subtitles/music scheduling, all end-scenario variants,
paused-scene coloration and complete sidebar/layout parity remain unfinished.
This pass does not establish complete menu parity or repeat the full Go suite.

## Warcraft II selection outlines � 2026-11-16

Selected-unit outlines now use the original pixel extents at `00917c88`
(`unitdata.dat` offset 2886), integer half sizes and minus-one origin from
`004efec0`, translated from native top-left motion to Arena centers. They no
longer use movement footprints as visual bounds. PUD UDTA overrides supply the
same fields. Mobile outlines draw before their sprites, as in `004efd40`.
Owned units use palette 250 (green), allies and neutral units 251 (yellow),
and enemies 249 (red), following `004f0d10`. Online colors use configured teams.
Mine target flashes share the relationship color and original bounds, without
the previous extra inset border; existing flash timing is unchanged.

The new original-execution tracer and Odin checker compare **7,920 selected
rectangles plus 7,920 target-flash equivalents**, across all 110 kinds, owner
and observer slots, relationship values and negative/map-edge coordinates.
Both endpoints and palette IDs match. RGB values match all four installed
terrain palettes. Source regressions cover odd/even and custom/zero extents,
team colors and neutral/observer handling; all **207 W2 source tests** pass.
Classic/HD renders with infantry, siege, mounted/caster/flying units, Town Hall
and gold mine were inspected. Arena type checking and the W2 native/combat/
campaign harness passed. The optimized `Warcraft Arena.exe` was rebuilt.
Rectangle submission is captured by the tracer;
original GPU rasterization, complete rendering order and full screen comparison
are outside this check. This pass does not change the simulation revision or
rerun the full Go suite.

## Warcraft II group Move feedback and menu audio � 2026-11-16

The client no longer assigns a spaced three-column destination grid when a group
receives a ground Move. Right-click and the Move command use the clicked point
for every eligible unit; existing live occupancy and waypoint admission settle
them around it. Destination rectangles are restricted to the F8 diagnostic
overlay. One local animated green X uses the installed `blackx.grp` and native
effect script, for single/group moves and online Move input. It is replaced by
the next click and is absent from saves, authoritative state and replay commands.
Its presentation clock is 20 ms; exact original speed-dependent marker timing
and the previously documented ground reservation/scheduler gaps remain open.

The main menu now loops installed `Music/OWARROOM_r.wav`. Original code at
`00532bf4` requests ordinal 22, mapped by `008c8e78` to OWARROOM. Menu buttons,
scenario dropdowns, multiplayer lobby buttons and pause-menu actions play the
original `Sfx/Button.wav` (sound ID 38). Music starts after intro playback,
pauses for campaign movies/act cards/narrated briefings and mission loading,
and resumes on return to a menu. Tracks and audio are destroyed on frontend exit.

Checks on Windows: all eleven source packages passed (Arena/W1/W2: 6/8/205),
plus three fixture streaming tests. The installed-content presentation checker
confirmed music looping, button playback, pause/resume, all four green X frames
rendered from both Classic and HD atlases, and script expiry after 15 visits.
Nine actual footmen were advanced for 2,000 shared match updates after receiving
one common goal: all stopped in distinct cells within one tile of the click.
A source regression also covers common goals and exclusion of foreign units.
The W2 native/combat/campaign harness and actual frontend render/shutdown smoke
passed. The optimized `Warcraft Arena.exe` was rebuilt successfully.
This is a client presentation/input pass; the last full Go backend run remains
the dated 2026-11-15 repair pass below.

## Current snapshot — 2026-11-15

| Track | Where we are now | What remains |
|---|---|---|
| Shared application | W1/W2 and both editor entry points run in one application/window. Installed content discovery, preparation and a Windows package have local checks. | Independent fresh-machine installation, repeated game/editor switching and native Linux/macOS acceptance. |
| Original W1 behavior | Campaign, economy, navigation, combat, AI, saves and presentation paths exist, with substantial native comparison coverage. | Full mission/session acceptance, interacting lifecycles and repeatable original visual/audio comparisons. |
| Original W2 behavior | Major orders are connected, including Attack Ground, attack-move, Patrol/Stand Ground, demolition, connected terrain walls and general six-passenger transports. Ground Move/attack-move/Patrol, targeted combat/resource-building approaches and transport point routes use recovered native waypoint caches with initialized relation rows. Resource-depot selection, ground mine/depot entry and oil tanker platform/delivery containment and exit are connected. Legal even-anchor tanker Move/resource legs use native target caches, early logical tile reservations and walking-script command checkpoints within the dated trace scope. Exit-hold timing, initial/repeated queues, remembered-source delivery after Stop/Move and post-hold target-loss decisions, dead-source delivery and final-load/contained-release behavior are connected for the traced cases. Lumber adds ordered searches, region claims and arrived work/sound/terrain comparisons. Repair adds target caches, arrived work/credit/resource checks and queued Stop. | Timber/repair approach and replacement timing, noncombat follow, other non-ground Patrol/pursuit/resource approaches, reservations/order scheduling outside traced tanker navigation, broader multi-source depletion/retirement interactions and full death/list lifecycles, broader approach handoffs, complete resource/death lifecycles, special campaign rescue behavior and full original mission/presentation comparisons. |
| Arena multiplayer extensions | Local authoritative workers for both games, LAN/direct/server entry points, lobbies/teams/observers, accounts/social, ladders/parties, replays and tournaments are implemented. | Multi-client/multi-machine and adverse-network acceptance, automatic match allocation, tournament game/result/replay binding and production operations. |
| Public release | A local development environment and a locally checked Windows package exist. | Public deployment is deferred by user choice. Live OAuth/HTTPS, operational hardening and independent distribution acceptance are unfinished. |

**Latest full backend validation (2026-11-15, repair pass):** 123 top-level Go tests passed,
comprising 458 passing tests/subtests, with no failures. One optional local-map
corpus test skipped; it is not counted as a pass. Arena/W1/W2 source suites passed
6/8/200 tests respectively for that pass. Subsequent selection/speed client work
passes 6/8/204 and focused worker checks; see its dated section below.
Go vet, the W2 native-derived/combat/campaign harness,
all six transport differential checkers, the initialized-point/attack-route/target-pursuit/Patrol/depot/resource-route
comparisons, the contained-mine, first-entry, ground-depot, oil-work and tanker-resource-route checkers,
plus oil target-loss, tanker updater, exit-hold, initial/repeated queue, source-memory,
post-hold target-loss, dead-source, final-load/contained-release, arrived lumber/search and arrived repair/Stop
comparisons, and the final Arena/helper build passed.
These checks cover named routines and integration scenarios, not every original
command, mission or audiovisual state.

The 2026-11-15 local refresh returned HTTP 200 from all eight endpoints on ports
4289–4296. Account, social and ladder files have unchanged checksums; no records
were reset. W2 gateways report simulation ID prefix `d20b7bbbc9d4`. Simulation
revision is **45**, save format **27**; clients, helpers and workers must use
matching builds.

**Next parity work:** extend W2 reservation/checkpoint tracing beyond connected
tanker navigation, including broader multi-source depletion/retirement interactions, full death/list callbacks,
blocked-wait replacements and idle ship presentation. Continue timber/repair movement and replacement scheduling, noncombat follow and
other non-ground planners, broader approach handoffs, complete death lifecycles and campaign
rescue/delivery. Expand [PARITY_ACCEPTANCE.md](PARITY_ACCEPTANCE.md), the source-indexed command and
system inventory, into original-state/session evidence alongside this work.
Shared networking, parser isolation and independent-package acceptance remain
separate release work; they are not settled by native routine comparisons.

## Overall assessment

Warcraft Arena contains two Odin game engines in one application, two integrated
map-editor entry points, and substantial shared multiplayer/account infrastructure.
Both games can be loaded and run by their authoritative workers. This is beyond a
menu mock-up or a multiplayer design proposal.

**Neither game has established full original-game parity, and the merged product
is not ready for an ordinary public installation/release.** Warcraft I has many
successful recorded native comparisons. Warcraft II has substantial recovered
rules, scripts and verification, alongside explicitly approximate integration and
incomplete special-order and lifecycle behavior. A build, decompiler export or passing subsystem fixture
cannot establish complete behavioral or audiovisual equivalence.

There is no defensible completion percentage or remaining-time estimate. There is
no complete acceptance inventory for every original command, mission, transition,
sound and rendered state against which to calculate one.

## Status language

- **Implemented**: a connected source path exists; it may still contain defects.
- **Checked**: the named automated or manual check succeeded, within its scope.
- **Partial**: an implementation has known omissions or approximations.
- **Unverified**: the required original-game or deployment comparison has not been established.
- **Extension**: an intentional Arena feature, evaluated separately from replication.

## Shared Arena features

| Feature | Current implementation and evidence | Remaining work |
|---|---|---|
| One application | Both engines and editors are linked into `Warcraft Arena.exe`; Arena owns one window. The old standalone W1 entry remains. | Repeated game/editor switching, resource-leak and fresh-machine acceptance coverage. |
| Accounts | Google/Discord browser OAuth, shared names, remembered device sessions and OS credential-store integration exist. Demo identities also exist. | Live provider setup, real credential-store validation and public deployment. Provider linking has an API but no account-management UI. |
| Local development service | Arena starts/reuses a loopback auth service, JSON-backed store, directory and per-game casual/ranked gateways when `WRA_AUTH_URL` is absent. | Both opt-in restart harnesses now pass. Clean-machine and multiple-client acceptance remain. Local name-based profiles are not public authentication. |
| Server / Direct Connect / LAN | Both games use the authoritative HTTP/TCP gateway and an Odin simulation worker. LAN adds UDP discovery. Real workers were exercised during this audit. | Multi-machine/WAN, loss/jitter/load and long-session validation; shared LAN responder/port management. |
| Eight players, teams, colors | Eight playing seats, team/faction/color presentation, host settings and readiness exist. | W1 authored maps still expose four army owners; generated W1 templates support eight. The original W1 shared 200-entity limit remains. |
| Directory and observers | Casual hosted/in-progress games can be listed; sixteen separate observer seats receive a full-map view and cannot issue orders. Ranked games are queue-only. | Automatic creation/allocation of new hosted gateway processes, production capacity and spectator acceptance testing. One gateway handles one match at a time. |
| Recovery and order delivery | Retries/deduplication, execution receipts, player-specific surrender, 45-second seat recovery, detached LAN gateway lifetime and ranked leases exist; integration checks pass. | Extended outages, real desktop recovery under WAN conditions and service supervision. A gateway crash does not resume a saved simulation. |
| Ranked ladders | Separate W1/W2 1v1, 2v2, 3v3, 4v4 and FFA ladders, premade parties, placements, divisions, per-map MMR, server results/outboxes and rating animations exist. Both workers passed mode/rejoin/forfeit integrations. | Combat-driven full matches, public matchmaking/load and balance validation. This is Arena's Elo-style system, not Blizzard's rating implementation. |
| Shared social room | Channels, whispers, presence, friends/requests, ignore, profiles, bios, records, history, badges and moderation endpoints exist. | Production operations and full moderator-flow coverage. Room access is from Arena, not an in-match overlay. W2 Everyone/Allies keyboard control and gateway audience checks now pass. |
| Replays | Snapshot recordings `.wca1`/`.wca2`, playback controls, seeking, history links and ticketed remote downloads exist; real-worker recording/download checks pass. | Full playback/audio visual acceptance, retention operations, OS file associations and compatibility across rule revisions. These are snapshot recordings, not original replay files. |
| Tournaments | 1v1 through 4v4, single elimination/round robin, rosters/check-in, seeds, reports, staff corrections/disqualification, history and medals exist. The page now has Back/X, dropdowns and Warcraft-style controls. | No automatic tournament game provisioning, match-to-bracket result binding or tournament replay integration. Backend regressions now cover disputed/moderated results, persistence, brackets/byes and failed-start rollback; complete team enrollment acceptance remains. |
| Editors | Per-game palettes, terrain tools, objects, players/resources, selection/copy/paste, undo/redo, rule edits and Play/return entry points exist. | Complete original W2 editor behavior, objective/campaign scripting, W1 terrain transition authoring and full editor/game/editor acceptance. |
| Map compatibility | W1 `.wcamap`; W2 `.pud` and `.wcamap`; shared My Maps folders. W1 supports square 32/64/96/128 maps. W2 documents can be larger, but current play/export requires square maps no larger than 128. | No W2-to-W1 converter. Authored map gameplay/AI/victory still uses the incomplete engines. |
| Custom-map sharing | Casual hosts publish a local map; joining players/observers download missing maps and receive changes by SHA-256 identity. Real W1/W2 upload/cache/start and native PUD checks pass. | Public transfer operations, storage quotas/retention and wide deployment verification. Ranked pools remain operator-controlled. |
| Map auditing | Exact JSON schema, PUD section allowlist, structural bounds, hashes, transfer caps and native-loader validation exist on network paths and cache lookup; operator `audit-map` command exists. | Native parser OS sandboxing, sustained parser fuzzing and direct-editor input hardening. A separate worker is not a security sandbox. |

## Warcraft I replication

| Area | Present | What prevents a full-parity claim |
|---|---|---|
| Campaigns | Both factions, 24 scenario load paths, objectives/events, progression/locking, mission selection, briefings/movie playback and Arena saves. The repaired self-check validates all 24 initial mission states and subsequent production/save/integration checks. | Complete original/Odin mission playthroughs, trigger/timer edge cases, loss/ending transitions and saved-progress acceptance. |
| Navigation and orders | Native static planner, walking scripts, occupancy, group destinations and many worker/combat interruptions. Recorded checks pass 250 routes, seven movement cases/2,130 ticks and 36 grouped-order views/39,000 ticks. | Large sustained crowds, arbitrary repeated orders and integrated complete-session behavior. |
| Economy/production | Mining, lumber, return, repair, construction, walls/roads, training/research/cancellation and food/entity capacity. Native capacity and shared-resource comparisons pass. | The stale initial-food/training assumptions and native entity setup in self-check fixtures are repaired; the full self-check passes. Sustained mixed economy/crowd acceptance remains. |
| Combat/spells/effects | Native attacks, damage/RNG, projectiles, statuses, summons, decay and effect pools. Recorded combat/projectile, 24 battle views and 22 concurrent-spell views pass. | Broader mixed lifecycles, crowd/pool contention and full audiovisual comparisons. |
| AI | Native worker, production, construction, recruitment, focus/target and spell callbacks exist. | Complete strategy behavior and mission-long timing remain unproven; describing all AI as absent is outdated. |
| Presentation/audio | Installed Classic/HD content, original-font/menu/HUD reconstruction, portraits, command cards, fog/minimap and per-kind sound IDs. Thirty-two sound table entries and variant/alias checks pass. | Exact menus/HUD/portraits, fog transitions, mixer channels/spatial/resource-bank behavior, cinematics/endings and integrated timing. Sound ID matching is not mixer parity. |
| Saves | Arena JSON saves, migration/validation and campaign progress. | Original Blizzard save-file compatibility is not implemented. Current self-check save/resumption and malformed-state checks pass; whole-mission resume acceptance remains. |

The complete dispatcher matrix now runs with bounded case memory through
`maintenance/run_parity.py`: **216 cases, 321 player views, 391,330 matching ticks**.
The 706,602,544-byte trace is streamed without modifying original expectations.
This recorded local comparison is scoped to its original fixture cases; it was
not rerun for the 2026-11-08 documentation review.

## Warcraft II replication

| Area | Present | Known missing or incomplete work |
|---|---|---|
| Campaigns | Four campaigns/52 mission entries, native permission tables, many mission-specific objective/rescue/escort/transport checks, saved progression, briefings and narration. The campaign-logic harness passes. | Full playthroughs of all missions, native trigger/scheduler equivalence, complete movie/ending and briefing timing comparisons. Campaign rescue/delivery retains a separate compatibility helper; general transport play is now connected separately. |
| Simulation | Shared local/worker `Match_State`, native scripts/RNG, combat/projectiles, construction, production, research, harvesting and AI profile/dispatch paths. Native-derived, combat and campaign harnesses pass. | Steady animation now advances once per native visit, including loaded-worker wait timing; 26 original dispatcher cases / 3,328 ticks pass. Ranger/Berserker research now uses native Keep/Castle counts (96 original prerequisite cases). Order-transition scheduling, contained workers/depot lifecycles and other player-state predicates remain incomplete. |
| Player orders | Move, visible-target attack, Stop, harvest, repair, cargo return, basic/advanced building cards, training/research and seventeen spell types are represented. Editable Original/QWERTY bindings exist. | Attack Ground now has a connected coordinate/projectile/UI/worker path with original kind-predicate checks and a real-worker splash test. Patrol/Stand Ground now have UI/hotkey/worker paths on the supported combat cards, including combat resumption and no-chase checks. Attack-move is connected for ordinary combat units. Ground-worker/caster order-10 behavior and idle-worker fleeing are now connected. Demolition commands, blasts and original rock/tree/wall mutation are connected and checked. Ordinary wall attacks and projectile wall damage are now connected and checked. Wall construction now produces connected native terrain. General boarding/unloading, persisted six-slot cargo and owner/observer cargo views are now connected and checked. Other special orders, exact naval path planning and full lifecycle/scheduling remain incomplete. Do not equate a mapped hotkey with a working original command. |
| Authoritative input | Click/box/Shift selection, ten control groups, owned-unit commands, spell targeting, both worker build pages and building-card actions are connected. Server validates issuer, visibility, resources and prerequisites. | Construction cancellation now has a native-refund-checked UI/hotkey/worker path, including builder release and duplicate-refund rejection. Failed builder exits now retire the worker on completion/cancellation instead of keeping a stuck attachment; legacy completed attachments are processed once. Transport boarding/unloading now have shared simulation, desktop, worker and cargo-projection paths; exact naval routing/scheduling remains unverified. Wall kinds 103/104 use the ordinary Build intention; completion now retires the temporary entity and stamps connected terrain. Cost/cancel/damage/rebuild checks pass for both factions and all tilesets. Complete containment/death/allocator timing remains unverified. Online Map Default/Random/Low/Medium/High resources and One Worker minimums pass actual-worker tests; Everyone/Allies keyboard and recipient privacy checks pass. |
| Presentation | Original installed artwork, main/custom/campaign menus, act cards, narrated crawls, HUD/portraits, Classic/HD, sight masks/fog and sound registries. | Frame/audio comparison with the original, complete options behavior, portrait animation, tooltips/notifications, HD fog and campaign transitions. Footage-based layout and isolated traces are not exact live comparison. |
| Content/bootstrap | PUD loading, installed rules, generated CV4/rule/sprite metadata, per-game runtime configuration. | Integrated Scan/Browse/confirm, staged preparation, cancellation/retry, saved user cache and packaged intro/title entry have been checked locally. Independent fresh-machine and non-Windows packages remain unverified. |
| Saves | Arena `.w2save` JSON state and campaign progress; save round-trip checks pass in the harness. | Original save-file compatibility and whole-mission resume equivalence. |

## Release and engineering gaps

1. **Maintain green validation.** W1 self-check and the full dispatcher matrix,
   both restart harnesses and the configured Go suite now pass. Source checks run
   through `maintenance/check.ps1`; Go/stream-parser CI is checked in. Original
   traces and installed data remain local prerequisites, never CI uploads.
2. **Finish W2 commands and lifecycle traces.** General transport play and traced shoreline selectors are connected;
   full native waypoint planning, other special orders and full entity lifecycles remain; Patrol/Stand Ground scheduling and
   chase equivalence remain open. Wall stamping/connections are now checked.
   Steady-animation cadence is corrected; order-transition scheduling and
   contained worker/depot lifecycle equivalence still need original traces.
3. **Validate the merged package independently.** The Windows package now ships
   Arena and its offline preparation runtime. Local fresh-profile preparation,
   cancellation/retry and W2 intro/title entry pass. Fresh-machine installation,
   game/editor switching and non-Windows packaging remain acceptance work.
4. **Finish tournament and parser isolation work.** Tournament backend regressions
   now exist and fix failed-start roster mutation. Automatic game provisioning,
   bracket result/replay binding, native map parser OS sandboxing and sustained
   fuzzing remain open. Source Odin tests are no longer ignored; the obsolete
   tracked executable backup is removed. CI has not been run on GitHub yet.
5. **Finish original-game acceptance.** Per-game command/state inventories, all
   campaign playthroughs, crowds/AI/economy/spell interactions, save/resume, and
   repeatable visual/audio comparison with the supported original builds.
6. **Public operation is deferred at the user's request (2026-11-06).** Local auth,
   social, directory and both games' casual/ranked gateways are running on loopback.
   Future work includes deploying/configuring OAuth, HTTPS, storage/backup,
   capacity allocation, logs/metrics, least-privilege workers and retention; run
   multi-machine/WAN/long-session tests and native-platform checks. See the existing
   [source-provenance review](SOURCE-PROVENANCE.md) before distribution decisions.

## Scope boundaries

Eight-player W1, extended colors/map sizes, shared accounts, server authority,
ranked parties/MMR, social features, tournaments and Arena map/replay formats are
intentional extensions. They need their own acceptance criteria. Battle.net
interoperability, original network packet compatibility, original save imports,
and automatic W2-to-W1 conversion are not implemented. New extensions neither
prove nor repair original-game parity.

## Documentation map

- [AUDIT.md](AUDIT.md): evidence, failures, reproduction and source anchors.
- [arena/README.md](arena/README.md): merged app lifecycle and runtime configuration.
- [server/README.md](server/README.md): service operation and OAuth configuration.
- [MULTIPLAYER_ARCHITECTURE.md](MULTIPLAYER_ARCHITECTURE.md), [MULTIPLAYER_LOBBIES.md](MULTIPLAYER_LOBBIES.md): transport, command and lobby details.
- [MULTIPLAYER_PARITY.md](MULTIPLAYER_PARITY.md), [UI_PARITY.md](UI_PARITY.md): scoped original comparisons and presentation notes.
- [MAP_EDITOR.md](MAP_EDITOR.md), [MAP_COMPATIBILITY.md](MAP_COMPATIBILITY.md), [MAP_SECURITY.md](MAP_SECURITY.md): authored content.
- [RANKED_LADDER.md](RANKED_LADDER.md), [SOCIAL_HUB.md](SOCIAL_HUB.md), [TOURNAMENTS.md](TOURNAMENTS.md), [REPLAYS.md](REPLAYS.md), [LOCAL_SERVER.md](LOCAL_SERVER.md): Arena extensions.
- [Archived README](docs/history/README_BEFORE_2026-11-05_AUDIT.md): earlier prose and comparison totals, preserved as history.

Update this record when implementation or evidence changes. Name the exact check,
its date and scope; retain open failures and intentional differences explicitly.

## Cursor and Attack Ground pass, 2026-11-06

- Custom cursors now run in both games' menus, gameplay and editor entry points.
  W1 changes its existing cursor bank for visible selection/targeting and all
  eight edge directions. W2 loads Human/Orc arrows, target variants, selection
  and scrolling icons; its Classic mode decodes the installed indexed `.cur`
  files. Hotspots, window/DPI scaling and default-cursor cleanup are checked.
- W2 adds client-only edge camera panning. W1 no longer pans a background window
  from a stale mouse-edge position. W2 now tracks mouse coordinates before the
  online-input branch, fixing cursor/placement feedback in connected games.
- W2 Attack Ground uses the native `0x4000` eligibility flag, original card slot
  5/icon 182/183 and original wrapper order 17, carried as Arena command 14.
  Its editable G/grid binding, card icon/badge, targeting cursor, approach,
  coordinate-only projectile, friendly/enemy splash and Stop path are connected.
- Original checks: 110 kind predicates plus six command wrappers. These isolate
  UI dispatch/predicates; they do not establish full original order timing.
  Real-worker checks verify foreign/non-siege/invalid/entity-target rejection,
  an untargeted projectile and friendly/enemy splash damage. Ground terrain
  destruction, original target scatter/approach timing and all other new command
  comparisons remain acceptance work.
- Current source checks: Arena 6, W1 8, W2 23, cursor utilities 2, network buffers 2
  pass. Installed cursor checks cover 16 W1 and 22 W2 states in both W2 modes.
  W2 native/combat/campaign-logic harnesses pass. The configured Go run has
  86 passing top-level tests / 197 test-subtest passes; only the optional local
  corpus check skips. Logs: `analysis/cursor-ground-full-go.jsonl` and
  `analysis/cursor-ground-native.log` (ignored local artifacts).
- The final Arena executable and helper were rebuilt. The six empty local game
  gateways and auth/directory were refreshed with the existing database intact.
  W2 simulation revision is 13 and Arena W2 saves are version 3. The previously
  pending lobby layout refinements are now included in the executable.

This pass does not close patrol/stand-ground/attack-move, general transport,
contained-worker lifecycle, tournament automation, parser OS sandboxing, complete
campaign playthroughs or audiovisual parity. The new edge pan rate and cursor
context transitions still need timing/visual comparison with the original UI.


## Combat targeting and tactical orders, 2026-11-06

The nearest-within-a-circle AI approximation is removed. The shared simulation
now uses the recovered attack-type predicate, Chebyshev/building distance,
priority scoring, separate human/computer acquisition ranges, minimum projectile
range and scan rectangle. Ordinary idle human combat units also acquire targets.
Visibility comes from each owner's fog; the authoritative worker supplies its
existing shared-vision views. Invisible, allied and unattackable air/sea targets
are excluded. Ranger/Berserker range research now affects firing and approach
planning, as well as acquisition. Installed and PUD-overridden unit tables carry
the recovered fields; older prepared caches do not need regeneration.

`maintenance/trace_war2_targeting.py` runs original routines 004a9810, 004b4730,
004a9510 and 004a8e00 with synthetic entity/diplomacy/visibility/SQM state.
`maintenance/war2_targeting` matches **48,400 attack masks, 900 distances,
2,500 priorities and 1,000 full original scans**, with no native callees stubbed.
The descriptor table confirms the unitdata offsets rather than inferring them
from field names. These are decision comparisons, not a whole dispatcher trace.

Patrol and Stand Ground are connected to the supported combat cards (kinds
0/1, 4/5, 6/7, 8/9, 18/19 and 32/33), Original/editable and grid hotkeys,
offline input, and authoritative commands 15/16. Patrol preserves both endpoints
through combat and repeats the return trip; Stand Ground fires without planning
a chase. New orders replace the old intent. Arena saves are **version 4** and
retain that intent; versions 1–3 remain accepted. W2 simulation revision is **14**.

The actual-worker regression checks ownership/coordinate/kind rejection,
stationary firing while an enemy retreats, patrol combat and resumption, the
return leg, and a replacement Move that stays replaced. It exposed and fixed
waypoint oscillation when one logical axis had already reached the waypoint.
Source regressions also cover fog/invisibility, allied/air exclusions, both
hotkey layouts, online intention dispatch, custom rules and range research.
The native-derived/combat/campaign harness, including the save round trip, passes.

Remaining: attack-move, general transport, the omitted naval/hero command cards,
native acquisition cooldown/dispatcher timing, retaliation and chase/return
scheduling. Equal-Y candidate ties currently use stable entity IDs; original
list insertion/reordering is not established. The isolated targeting matrix and
functional order tests do not establish full original combat-order parity.


Final validation for this pass: Arena **6**, W1 **8**, W2 **27** source tests
pass. Configured Go validation passes **88 top-level tests / 199 tests and
subtests**, with only the optional local map corpus skipped; `go vet` passes.
The root Arena and network helper were rebuilt. All six local rooms were empty
before refreshing the cached service; the existing database was preserved and
all eight loopback endpoints responded. Public hosting remains deferred.


## Attack-move and enhanced-engine startup, 2026-11-06

Attack on empty, reachable terrain now starts attack-move for ordinary combat
units, offline and through the authoritative worker. It uses existing command 2
with argument zero; explicit visible-entity attacks keep their entity argument.
The original command-8 callback table resolves to 004d8250: entity -> order 9,
wall terrain (SQM 0xc) -> order 11, other coordinates -> order 10. The initial
implementation rejected that separate wall order; the later wall-attack pass
connects it. Forest/rock flags 0x80 do not select order 11; their destruction uses
the separately traced harvest/demolition paths.

Original startup 004d1380 calls 004c4960(1) before game selection. The 0091c178
flag therefore selects enhanced engine behavior for this executable in both
campaign/offline and connected play. The earlier targeting integration called
it `networked`; that incorrect interpretation is removed. Order-10 acquisition
uses the recovered enhanced-mode rules in all matches. The same startup sets
the projectile/effect pool to **400**; both simulation entry points and pool
allocation/exhaustion checks now use that capacity.

The native trace checks startup mode/capacity, **32 Attack callback decisions**
and **486 remembered-coordinate resume decisions**. The original callback,
terrain lookup and order setter run unchanged for initial dispatch. Resume cases
capture animation/path setup, checking the one-tile threshold, remembered order,
destination callback and 20-visit cooldown. They do not trace native paths or
whole-order timing. The existing 52,800 targeting comparisons also pass with
order 10 included in the scan matrix.

An interrupted attack-move retains its destination, resumes after combat and
finishes without turning into Patrol. Within one tile of the remembered goal,
the native resume decision ends the intent. Stop/Move replace it. A stale approach
route is discarded if another unit kills the target before the next visit; the
same correction applies to Patrol. The real-worker test advances a normal Move
past enemies without attacking, then attack-moves through two encounters to its
goal, checks stationary completion and Stop, and rejects foreign issuers,
buildings, invalid coordinates and explicit hidden/stale target IDs. Source checks
also cover hidden targets, offline input, connected intention dispatch and order
replacement.

Arena W2 saves are **version 5** and preserve attack-move intent and cooldown.
Versions 1–4 remain loadable; their 200-slot effect pools are expanded while
preserving active entries and clearing the additional slots. Disk round trips,
legacy migration and invalid remembered-coordinate checks pass. The worker's
W2 simulation revision is **15**.

Remaining: worker/caster/special attack-move callbacks, order-11 terrain damage,
general transport, original acquisition/chase/return scheduling and equal-Y
candidate-list maintenance. This pass does not establish complete original
combat-order or whole-match parity.


Final checks for this pass: Arena **6**, W1 **8**, W2 **32** source tests pass.
The configured Go suite passes **89 top-level tests / 200 tests and subtests**;
only the optional local map corpus is skipped, and `go vet` passes. Logs are
local (`analysis/attack-move-full-go.jsonl`, `analysis/attack-move-native-audit.log`).
Arena and the network helper were rebuilt. All six rooms were checked empty
before refreshing the cached local service; all eight endpoints responded and
the existing account/social/ladder database was preserved. Public deployment
remains deferred.


## Worker/caster acquisition and retaliation, 2026-11-06

Attack-move now accepts ground workers and the original caster kinds 10, 11,
21 and 24, using their separate recovered branches. Workers follow their
coordinate without seeking enemies like infantry. A worker aggressor causes
retaliation; afterward the remembered coordinate can resume. Mages/Death Knights
and their two corresponding hero kinds filter the scanner's selected candidate:
workers/special or noncombat targets may engage, while a selected ordinary
military target is rejected without rescanning for a lower-priority worker.
Explicit entity attacks remain available. The original +44 timer is invisibility,
not an attack cooldown; invisible ordinary fighters/casters no longer acquire
an automatic target and reveal themselves through this path.

Physical melee, targeted projectile and splash attempts now record the victim's
first living hostile aggressor. Later hits preserve it until death or a new
command clears it. Human units ignore building aggressors; the original nonhuman
status gate is retained. Stop clears the remembered threat. An idle ground worker
attacked by a non-worker can flee using the original facing tables, two RNG
samples, clamping and coordinate alignment. Receiving a real hit can trigger
fleeing even when the attacker is outside current vision; no hidden entity ID is
added to the client view. Attack-move order 10 keeps its different response.

`maintenance/trace_war2_acquisition_policy.py` and
`maintenance/war2_acquisition_policy` match **17,380 acquisition policies, 440
worker retaliation decisions, 5,280 first-aggressor assignments and 2,048 flee
decisions/final RNG states**. Scanning, AI economy, neighbor assistance and
route/animation setup are captured or suppressed as described by the harness;
this is a branch/decision comparison, not a complete native dispatcher trace.
The flee body uses the original RNG and direction tables. The oracle flushes
translated code after changing capture stubs so later cases cannot reuse a
previous immediate return value.

The actual-worker regression checks idle fleeing, unprovoked worker movement,
worker-versus-worker retaliation, Stop, all four caster kinds fighting workers
and resuming, and rejection of automatic military targeting while preserving
manual caster attacks. Existing infantry attack-move and Patrol checks also
pass with fleeing enabled. Reserve buildings in these fixtures are outside the
observed chase area so an unrelated building battle does not mask resumption.

W2 simulation revision is **16**. Arena W2 saves are **version 6**, preserving
the first-aggressor ID with bounds validation; versions 1–5 remain loadable.
The native/combat/campaign harness, including save and legacy-pool migration,
passes. These changes cover physical combat responses, not complete spell AI.

Still open: demolition callbacks, full worker build/harvest interruptions,
idle-caster response integration, native nearby-ally assistance, spell-specific
threat paths, general transport, terrain destruction and whole-order scheduling.
Flee destinations/RNG are checked; original route planning, visit timing and
whole-match parity remain unverified.


Final checks for this pass: Arena **6**, W1 **8**, W2 **37** source tests pass.
The configured Go suite passes **90 top-level tests / 209 tests and subtests**
with only the optional local map corpus skipped; `go vet` passes. Native-derived,
combat and campaign checks pass. Logs remain local in
`analysis/acquisition-full-go.jsonl` and `analysis/acquisition-native-audit.log`.
The root Arena and network helper were rebuilt. All six rooms were checked empty
before refreshing the local service; the existing database was preserved and
all eight loopback endpoints responded. Public hosting remains deferred.


## W2 demolition commands and unit blasts, 2026-11-06

**Implemented and checked, within the scope below:** Dwarven Demolition Squad /
Goblin Sappers now expose Demolish in native card slot 8, using installed icons
142/143, editable D and grid bindings, and command 17 on the Arena protocol.
The original input is 19 and persistent orders are 20/21; these numbering systems
are deliberately distinct. The original card has Patrol and no Stand Ground.
Context clicks use the separate demolition callback, while ordinary Attack
retains melee behavior. Attack-move/Patrol acquisition enters the demolition
branch. Offline and authoritative matches share the implementation.

The blast visits the eight neighboring ground cells in original order, deduplicates
multi-cell victims, and applies up to two 200-damage hits without an armor or team
filter. Airborne occupancy is excluded and Unholy Armor protects its recipient.
The sapper is removed once, and sound 17 is delivered to viewers who could see
its location before post-death fog refresh. Save version **7** preserves demolition
intent and imports earlier Arena saves. W2 simulation revision is **17**.

`trace_war2_demolition.py` and `maintenance/war2_demolition` compare the original
executable's wrapper/card metadata, 84 command decisions, 512 unit blasts,
eight context-click decisions and 1,024 ordinary building target points. The
terrain mutation, effect creation, entity removal and audio calls in the blast
trace are captured. Original damage/deduplication and the ordinary target-point
helper execute unchanged. These comparisons do not establish complete death,
mixer, occupancy, path or dispatcher equivalence.

**Still open:** 004eab10's rock/tree/wall mutation; regional-corner target-point
selection for flagged buildings; full containment/ground occupancy; original
entity death/corpse lifecycle; and complete scheduling/audiovisual comparison.
A terrain-targeted Demolish can currently explode without changing that terrain.
This is partial demolition parity, not a completed terrain-destruction feature.

Focused source checks cover damage/deduplication, friendly buildings, armor,
invulnerability, air, repeated detonation, command admission, original/grid
hotkeys, mouse context behavior and online intentions. Actual-worker checks cover
both demolition kinds with entity/coordinate orders, attack-move, Patrol, Stop,
ordinary melee Attack and hidden/foreign/invalid-target rejection. The rendered
Dwarven card was inspected. The native-derived/combat/campaign audit passes,
including the new save round-trip. Arena **6**, W1 **8**, W2 **40** source tests pass.


The final configured Go run passes **93 top-level tests / 224 tests and subtests**
with only the optional map-corpus check skipped; Go vet passes. Log:
`analysis/demolition-full-go.jsonl`. The Arena executable/helper were rebuilt,
and the local cached service was refreshed after checking that all six rooms
were empty. Account/social/ladder database checksums remained unchanged.


## W2 demolition terrain and runtime tile representation, 2026-11-06

**Implemented and checked:** demolition now runs the original rock/tree/wall
mutation before its unit blast, in both the offline session and authoritative
worker. The installed tables determine damaged walls, rubble and stump graphics.
The port preserves clipped 3x3 stencils, the original sequence of twelve rock and
tree probes, two wall transitions on each neighboring cell, ordered wall
propagation and connected-region merging. Cleared terrain becomes traversable.
This supersedes the terrain omission recorded in the preceding demolition pass.

The investigation also confirmed a representation mismatch: the original
004c5da0 converts authored CV4 references to native megatile indices before
runtime mutation. Arena retains authored references and now marks changed runtime
cells with an internal native-index tag, because intermediate graphics do not
all have authored CV4 entries. Terrain/minimap rendering and authoritative
snapshots resolve both representations. Authored `.pud`/`.wcamap` files keep
their existing format and reject the internal runtime tag at load time. Arena W2 saves are **version 8**, preserve changed terrain
and regions, and still import older saves. The worker simulation revision is
**18**, and its content identity now includes installed rock tables and the
original CV4 conversion data consumed by the simulation.

Tree harvesting now resolves authored and runtime indices consistently. The
original worker wrapper uses stencil values **1..9**, with center **5**, rather
than the previous 0..8 indexing. Chopping also joins the cleared region to the
worker's ground region. The native audit fixture now keeps a neighboring tree
for its return trip because the correct center transition clears the first tree.

Evidence:

- **320** complete executions of original 004eab10 and its terrain/region/wall
  callees agree across all four tilesets, repeated blasts and map boundaries.
- **128** original 004eb040 worker patches agree, including region changes.
- **16,384** original 004c5da0 CV4 conversions agree. Only its file read/free
  dependencies are supplied/captured; terrain and worker mutation callees are
  not stubbed. The diagnostic logger is trapped and any call fails the trace.
- **16 actual-worker cases** cover tree, rock, human-wall and orc-wall barriers
  in every tileset: Move is rejected before demolition, changed graphics/flags
  reach the player's snapshot, and the worker crosses the opened route afterward.
  The four forest cases also harvest remaining trees and deliver 100 lumber.
- Save round-trip checks preserve native terrain cells, passability and region
  labels, reject malformed runtime payloads and retain older-save migrations.
  Native-derived/combat/campaign audit passes. Arena **6**, W1 **8**, W2 **43**
  source tests pass. Actual-worker before/after terrain images were inspected
  using installed atlases; these are synthetic barriers, not original scene captures.

Still open: ordinary Attack/Attack Ground projectile-driven terrain damage,
native wall placement/connectivity and wall-entity lifecycle integration,
regional building-corner approach selection, general transport, contained workers,
death/corpse lifecycle and complete dispatcher/audiovisual acceptance. This closes
the traced demolition terrain mutator; it does not establish full game parity.


Final validation for this pass: configured Go suite **94 top-level / 241 tests
and subtests**, with only the optional local map corpus skipped; Go vet passes.
Logs: `analysis/demolition-terrain-full-go.jsonl` and, after the authored-map
parser guard, `analysis/demolition-terrain-final-map-go.jsonl` (**21 top-level /
100 tests and subtests**). The final content-identity build also passes all
sixteen installed-worker terrain cases. The local service was refreshed only
after all six rooms were confirmed empty. All eight endpoints respond; database
checksums are unchanged. W2 simulation ID prefix: `bce218caca15`.


## W2 ordinary wall attacks and projectile impacts, 2026-11-06

**Implemented and checked:** ordinary Attack now selects original order **11**
for wall terrain, through the existing command-2 coordinate intention. Eligible
fighter context clicks use the original classifier; workers retain their distinct
context behavior and can explicitly Attack. Melee and non-area ranged weapons
roll damage without unit armor, retaining upgrades, Bloodlust and original RNG.
Siege Attack Ground and projectile splash also damage walls. The wall order ends
when its target's wall bits disappear. Offline and hosted matches share the path.

The original wall routine adds `max(1, payload >> 2)` to a per-cell accumulator.
A total above 19 advances one native wall stage, resets the accumulator and
discards excess. Area wall contacts are center/east/west/south/north; neighbors
receive quarter payload before that accumulator rule. Region merging and neighbor
wall propagation reuse the checked native transitions. Partial wall damage and
active wall intentions survive **save version 9**; older saves still load. The
simulation revision is **19**. No new wire command or map format was introduced.

**Correction to earlier terrain wording:** the original ordinary wall-damage gate
is SQM `0xc`. It does not make trees or rocks ordinary weapon-damage targets;
those use their separate harvesting/demolition paths. Earlier notes describing
order 11 as the tree/rock order were inaccurate.

Real combat checks exposed a separate updater-2 omission: Catapult stones and
Battleship/Juggernaught cannon projectiles could reach their destination without
setting handler 6. The port now performs that transition. The previous flight
fixtures never crossed the remaining-distance boundary. New original-code cases
exercise it and compare movement, animation counters, handler state and RNG.

Evidence:

- **30,720** original wall-accumulator decisions; transition calls are captured
  in this small arithmetic matrix.
- **128** complete original point/splash terrain cases, with wall transitions,
  propagation and region merging executing unchanged.
- **4,620** original null-target damage/RNG rolls with stock rules, upgrades and
  Bloodlust; **192** original impact routes and **24** context-click decisions.
- **256** original updater-2 flight/impact boundaries. Animation setup is captured;
  original movement, transition-state write and RNG execute unchanged.
- **24 actual-worker cases** cover Footman, Archer, Ballista and Catapult wall
  attacks in all four tilesets, plus siege Attack Ground. They check invalid
  issuers/targets, Stop during approach, visible terrain projection, actual
  projectile presence and worker passage through the resulting opening.
- Arena **6**, W1 **8**, W2 **47** source tests pass. The native-derived/combat/
  campaign audit passes, including partial-wall/save-intent round trips.

Remaining: native wall construction/connectivity and wall-entity/terrain lifecycle
integration, broader naval/transport commands, regional building-corner approach,
contained-worker/death/corpse lifecycles and complete scheduling/audiovisual
comparison. Periodic spell wall contacts run on the existing pulse branches;
full original spell scheduling and unit-splash RNG equivalence remain unverified.


Final checks for this pass: configured Go suite **95 top-level / 266 tests and
subtests** passes; only the optional local map corpus is skipped. Go vet passes.
Log: `analysis/wall-damage-full-go.jsonl`; focused wall combat log:
`analysis/wall-attacks-focused-go.jsonl`. The executable/helper were rebuilt and
the cached local service refreshed after all six rooms were confirmed empty.
All eight endpoints respond. Account, ladder and social database checksums are
unchanged. W2 simulation ID prefix: `fb8e9a00c76e`.


## W2 completed-wall terrain and connections, 2026-11-07

**Implemented and checked:** a completed wall now releases its builder, retires
the temporary kind-103/104 entity without an ordinary building death effect,
and stamps a native terrain wall. It no longer remains a selectable structure.
Placement keeps using the existing Build command, cost/prerequisite/visibility
checks and construction timer. Cancellation does not stamp terrain. Completed
wall entities retained by older Arena saves convert once on their next simulation
step without another charge. Destroying that terrain cannot revive the retired
entity. W2 simulation revision is **20**; save format remains **version 9**.

The original 004eb9d0 chooses wall artwork from the owner's faction and flag 4/8
from human/nonhuman control status. It redraws north/west/center/east/south through
004eb6e0, joining all SQM-0xc neighbors across factions/ownership. Redrawn neighbors
retain their own faction artwork, but return to their connected intact stage and
lose their packed damage accumulator, even when their visual shape is unchanged.
REGM is not rebuilt by this stamp. These behaviors are retained rather than
replaced with the map editor's separate ownership-aware painting rules.

Evidence:

- **24,768** original connection cases check masks, faction/damage stages and
  wall/non-wall flags. **128** complete stamping maps check edge clipping,
  sequences of placements, control/faction combinations and unchanged regions.
  These terrain/connection callees execute unchanged in the original emulator.
- **144** original 004ed4e0 cases check incomplete/dead/completing structures,
  normal-building controls, contained-builder exit outcomes and ordering:
  worker completion/exit precedes wall retirement, then the native stamp.
  Exit, retirement, counters, UI/audio and script setup are captured dependencies;
  the stamp itself remains original. This is not a full worker/death dispatcher trace.
- **Eight actual-worker cases**, both factions in every tileset, construct a
  connected square using installed stock rules, verify exact terrain shapes,
  costs and retirement, cancel a separate unfinished segment with the native
  refund, reject duplicate placement/refunds, destroy a completed wall with
  siege fire, walk through its opening and rebuild the rubble site. The fixture
  moves its enemy siege unit away during construction/rebuilding to isolate
  those checks from normal idle target acquisition.
- Source tests cover mixed-faction joins, redraw damage resets, owner-side and
  control-status independence, cancellation/incomplete guards, builder release,
  selection/counter cleanup, idempotence and older completed-entity conversion.
  Arena **6**, W1 **8**, W2 **49** source tests pass; the W2 native-derived/combat/
  campaign audit passes.

Still unverified/incomplete: full worker containment and blocked-exit scheduling,
entity death/slot recycling, complete construction audio/UI timing, general naval
transport commands and broader original session equivalence. The retired wall
uses Arena's existing dead-entity model; native allocator/death timing is not
established by the completion dependency captures above.

Final configured regression run: **96 top-level / 275 tests and subtests pass**,
with only `TestMapAuditLocalCorpus` skipped because its optional external corpus
was not configured. `go vet ./...`, the Arena build, and `git diff --check` pass.
The Go evidence is `analysis/wall-construction-full-go.jsonl` (ignored local output).
All six local rooms were empty before refreshing the cached service; all eight
endpoints responded afterward. The three W2 gateways report simulation ID prefix
`12c15572de21`. Account and social files retain their checksums. The ladder file
was rewritten during catalog registration; it contains 174 map entries and no
ranked standings or matches. Byte-for-byte ladder preservation is not claimed.

## W2 transport exit search and trapped builders, 2026-11-07

**Connected changes:** the campaign transport unloading helper now searches from
the carrier's anchor through original 004e2e40/004e2dc0/004ee080 rules: a 1x1
starting rectangle, limit 6, and the carrier's REGM value. The movement class
controls alignment, required shoreline/terrain markers, masks and dynamic SQM
occupancy. It no longer searches an arbitrary radius-eight square around the
Circle of Power. Unload All requires the carrier anchor's SQM flag 2. A failed
search leaves the passenger aboard without crediting delivery. The existing
Human-10 rescue/owner-transfer and Circle-destination behavior remain a separate
campaign implementation, not a trace of the whole original mission.

Construction retains its original limit 12 and no region restriction. On a
failed exit, completion/cancellation now retires the worker, clears its build,
harvest and selection state, and adjusts entity counters once. It does not spawn
an explosion for that contained worker. Older Arena saves that already marked
completion callbacks done but retained an active build link receive this cleanup
when advanced. A later free tile cannot resurrect the retired worker. There are
no new save fields: saves remain version **9**; W2 simulation revision is **21**.

Evidence:

- The pinned original runs **480** search cases, **160** construction exits and
  **480** individual passenger-unload cases. The actual search, movement-table
  predicate, region test and wrapper field mutations execute unchanged. Native
  retirement, occupancy writes, script setup, worker cleanup and UI dependencies
  are captured; this does not execute the complete original unit lifecycle.
- **384** original cargo reservations check all six-slot occupancy masks and
  carrier order gates. **384** Unload All dispatch cases check the shoreline gate,
  reverse slot visitation and final order 32. Odin ports of these slot primitives
  are differential-checked library groundwork, **not connected general transport
  command support**.
- **Eight actual-worker cases** cover both factions, Farm/wall construction and
  completion/cancellation on a deliberately enclosed site. They check worker
  retirement, ordinary costs/native refunds, rejection of commands to the retired
  worker and no reappearance or extra resource changes on later ticks.
- Source checks cover live-unit occupancy, disconnected regions, differing
  transport/construction search limits, blocked cargo, the campaign path, repeated
  retirement and legacy completed attachments. Arena **6**, W1 **8**, W2 **52**
  source tests and the W2 native-derived/combat/campaign audit pass.

Remaining: general transport boarding/shore routing, six-slot persisted cargo,
Unload/individual-passenger controls and owner-only cargo projections in offline
and multiplayer play; full contained-worker entry/depot behavior, transport loss,
death scripts/allocator scheduling and original UI/audio/session comparisons.
This pass does not claim those paths are implemented or establish full parity.

Final checks: configured Go suite **97 top-level / 284 tests and subtests pass**;
only the optional local map corpus is skipped. Go vet, the rebuilt Arena/helper
and whitespace checks pass. Evidence: `analysis/transport-exit-full-go.jsonl`,
`analysis/transport-exit-native-audit.log` and the native trace/checker above.
All six local rooms were empty before the cached-service refresh, and all eight
endpoints returned HTTP 200. The W2 gateways report simulation ID prefix
`c7cd57898d3f`. Account/social file checksums and ladder standings/matches section
checksums are unchanged. Only the ladder map-catalog section changed on startup;
the local database files were retained, not reset. Before/after section checksums
and endpoint results are in `analysis/transport-exit-local-refresh.json` and its
adjacent checksum reports (ignored local evidence).

## W2 general transport play, 2026-11-07

**Connected:** owned ground units can board Human/Orc transports through right-click, explicit Move onto the ship,
or authoritative command 18. A carrier holds six stable passenger IDs. Passengers
retain HP, mana, timed effects and entity counters while absent from the map,
vision and selection. Ordinary unit commands reject them while aboard. Stop and
replacement intentions cancel boarding/docking/unloading. Class-3 shore routes
keep ships off land and ground approaches keep passengers off water.

Move docks the carrier at a reachable coast. Unload All (command 19, argument zero)
visits slots in the original descending order and uses the checked native region/
limit-6 exit search; blocked passengers stay aboard. Clicking a cargo portrait
requests only that manifested passenger at the current ready carrier. The command
card uses installed Move/Stop/Unload icons, with Unload in original slot 2 and
absent for empty/group selections. The Unload binding is editable (default U,
with QWERTY-grid support). Cargo/HP metadata goes only to the owner and full-map
observers; enemies receive neither manifests nor carrier order metadata. Snapshot
projection checks duplicate IDs, recipients and visible/contained conflicts.

Transport loss retires its manifested passengers and counters once, without
showing hidden passengers as map explosions or leaving commandable units/corpses.
Raise Dead no longer mistakes an absent, positive-HP unit for a corpse. Unloaded
units re-enter the compacted draw list. Save format **10** persists cargo and
pending transport actions; cross-reference validation rejects duplicate/mismatched
manifests, map-visible cargo and invalid movement overrides. Older saves receive
empty generic transport state while preserving the separate Human-10 rescue
representation. A carrier cannot mix that legacy representation with new generic
cargo. Loaded save-path string ownership is now released correctly. W2 simulation
revision is **22**.

Evidence:

- The pinned original supplies **72** Move/boarding gates, **486** near/far/full/
  carrier-order boarding mutations, **384** destination-order decisions, **36**
  live/hidden/dead mana and buff-timer cases, **256** cargo-card predicates and
  **two** installed Unload descriptors. Dependency captures replace route planning,
  occupancy/render writes, scripts, sound and retirement. These are routine-level
  comparisons, not original full-match execution. The preceding **1,888** exit/
  cargo-slot cases remain passing.
- **Eight actual-worker voyages**, both factions/all four tilesets, check remote
  boarding, six-slot capacity and rejection of a seventh passenger, no hidden-unit
  map commands, individual unload/reload, sailing between separate shores and
  Unload All. They check visible-enemy cargo privacy, observer manifests, no
  duplicate entities and caster mana regeneration while aboard. **Two** additional
  actual-worker cases sink a loaded carrier with siege fire and reject later
  commands to it and its lost cargo.
- Source checks cover counts/selection, routes, Stop, ship loss, save round trips
  and invalid manifests, cargo projection/recipient validation, compacted rendering,
  editable U/portrait intentions and a passive carrier's aggressor handling.
  **59 W2 source tests pass.** Human HD/Classic and Orc HD cargo panels were rendered
  and inspected with installed art using `--hud-transport-check`.

**Remaining original equivalence:** the engine still uses Arena's existing route
planner for coordinated ground/coast approaches. The full native shoreline path
solver, intermediate order-30/31 dispatcher visits, effect/sound ordering and death/
slot recycling are not established by these checks. The existing Human-10 rescue/
delivery helper is retained separately; full campaign transport rescue/delivery
parity still needs an original mission trace. Full game/session parity is not
established by completing this transport play loop.

Final configured validation: **100 top-level / 297 Go tests and subtests pass**,
with only the optional local map corpus skipped; Go vet passes. Arena **6**, W1
**8**, W2 **59** source tests pass, including desktop/online explicit Move boarding.
The W2 native-derived/combat/campaign audit and both transport differential
checkers pass. The final client/helper build and whitespace checks pass. The first
broad run exposed two old admission tests that classified newly assigned command
18 as unsupported; their invalid upper-bound probes now use command 20. The final
full rerun is `analysis/transport-full-go.jsonl`; the initial run is retained in
ignored `analysis/transport-initial-go.jsonl`.

All six local rooms were empty before refreshing the cached service. All eight
endpoints returned HTTP 200; W2 gateways report simulation ID prefix
`ea65b62acba8`. Account/social file checksums and ladder standings/matches section
checksums are unchanged. Only the ladder map-catalog section changed during
startup registration. Database files were retained without resetting records.
Evidence: `analysis/transport-local-refresh.json` and adjacent before/after section
checksum reports (ignored local artifacts).

## W2 shoreline departure and sailing, 2026-11-08

The runtime now consumes the original destination-order predicate instead of
marking every voyage as order 30. The ported `004d9f80` line test uses the original
vector stepping, destination REGM and land-before-water stop order. The departure
anchor selector uses the original `004e2e40` 1x1/limit-10 spiral and `004d93e0`
even-anchor/class-2 mask callback. Unlike the worker/unload callback, this callback
does not impose an extra SQM-water-bit requirement.

Carriers leave shore on a separate class-3/order-31 leg, retain the final goal,
and reissue it after that leg. Ordinary open-water sailing uses the normal ship
movement mask; coast approaches use the shore mask. A clear shore in the same
land region can remain the boarding platform according to the native predicate.
Boarding approaches share this destination logic. Stop, replacement and ship loss
clear the deferred destination; cargo remains aboard across movement legs.

Save format **11** persists the departure flag/final goal and rejects inconsistent
phase/order combinations. Existing saves without a departure flag remain readable.
Simulation revision **23** requires matched client/helper/worker builds.

Fresh evidence: **640** original line-gate cases and **384** original departure
searches pass, without replacing dependencies inside those two selectors. The
preceding **1,236** boarding/card/timer and **1,888** exit/cargo checks still pass.
**61 W2 source tests** pass, including a departure save round trip, normal-water
mask checks and Stop/replacement/blocked-exit cases. Eight real-worker voyages
now additionally check order-31 departure, Stop, order-3 sailing with all six
passengers and opposite-shore unloading. Both loaded-carrier loss cases pass.
The broad W2 native-derived/combat/campaign harness passes.

**Still incomplete:** waypoint generation remains Arena A*, destination
normalization remains Arena's route search, and exact intermediate/native
animation-checkpoint scheduling is not established. These selector comparisons
are not a full original dispatcher/voyage comparison. The separate Human-10
campaign rescue helper and complete worker/depot/death lifecycles remain open.
Local evidence: `analysis/war2-transport-shore.json`, `analysis/shore-source.log`,
`analysis/shore-focused-go.jsonl` and `analysis/shore-native-audit.log` (ignored).

Final configured checks for this pass: **100 top-level / 297 Go tests and subtests
pass**, no failures, 338.861 seconds. Only the optional local map corpus skips.
Go vet, the merged type check and all eleven Odin source packages pass; Arena/W1/
W2 report **6/8/61** tests. Build and whitespace checks pass. The local service was
refreshed after all six rooms were confirmed empty: all eight endpoints return
HTTP 200, W2 simulation prefix `c00e03f90442`, and all account/social/ladder file
checksums are unchanged. Evidence: `analysis/shore-full-go.jsonl`,
`analysis/shore-other-source.log`, `analysis/shore-build.log`,
`analysis/shore-local-refresh.json` and adjacent checksum reports (ignored).


## W2 native transport destinations, 2026-11-08

Transport Move/boarding destination selection now uses original coordinate rules
before planning a route. The runtime no longer chooses a coast by searching a
radius-6 candidate box and minimizing route length. `004d9910` clips the requested
line with the native vector tie-breaking, optional origin-region restriction and
0x100 occupancy exclusion. `004d9a70` then either accepts that shoreline in the
requested region or runs the original 1x1/limit-8 shoreline spiral around the
requested point. `004ef210` decides when this normalization is needed.

The native selector receives live occupancy bits through a temporary SQM overlay;
static terrain is unchanged. Source cases check an inland click beyond the former
candidate radius, the requested landmass's coast, boarding ground approaches and
a blocked native destination preserving the existing intention. The route planner
cannot substitute a cheaper nearby beach when that selected destination is blocked.

Fresh comparisons: **2,560** original line clips, **320** complete coastal
normalizations and **640** Move/follow coordinate gates pass. The clip/normalizer
execute without captured dependencies. Command-entry traces capture only the final
order callback and order/UI cleanup, with the carrier initially in order 2;
queued/reentrant command admission is not covered. Existing three transport differential checkers
remain passing. **63 W2 source tests** pass; the broad W2 native-derived/combat/
campaign harness passes. Worker voyages now request a destination well inland on
the opposite shore, in addition to the preceding departure/Stop/sailing/cargo checks.
Simulation revision is **24**; save format remains **11**.

**Still incomplete:** native waypoint generation, blocked-route admission/retry,
exact animation-checkpoint/order scheduling, moving-target follow/boarding timing
and the separate Human-10 rescue
helper. Matching destination coordinates does not establish complete navigation or
campaign transport parity. Local ignored evidence: `analysis/war2-transport-goal.json`,
`analysis/goal-source.log`, `analysis/goal-native-audit.log` and the final configured
Go log `analysis/goal-full-go.jsonl`.

Final configured checks: **100 top-level / 297 Go tests and subtests pass**, no
failures, 352.179 seconds; only the optional local-map corpus skips. The merged
check/all eleven Odin source packages and Go vet pass. The final rebuilt app/helper
also passes a fresh transport worker run after the invalid-anchor guard: eight
inland-click voyages and two loaded-carrier loss cases, 17.159 seconds. Source
checks include that guard; Arena/W1/W2 have **6/8/63** passing tests. The broad W2
native-derived/combat/campaign harness and all four transport checkers pass.

Six rooms were empty before the cached-service refresh. All eight endpoints
return HTTP 200; W2 simulation prefix is `ce567330b0a6`. Account/social/ladder file
checksums are unchanged; no records were reset. Evidence:
`analysis/goal-full-go.jsonl`, `analysis/goal-final-focused-go.jsonl`,
`analysis/goal-final-build.log`, `analysis/goal-other-source.log`,
`analysis/goal-local-refresh.json` and adjacent checksum reports (ignored).


## W2 transport blocked-route handling, 2026-11-08

A concrete movement bug is fixed: a failed reroute previously kept the old walk
route active and still advanced the movement interpreter through the obstruction.
Generic transports now freeze at a blocked waypoint. The native retry decision
updates the failure nibble, retains a moving ally's cached path when applicable,
invalidates other blocked paths, waits 1/15 visits and queues idle at failure 15.
Retry state is preserved across route rebuilding; an idle failure count lasts
until the next intention. Stop/replacement/loss cancel pending navigation.

A valid transport coordinate command is admitted even when path construction
currently fails. The connected handler decides idle/boarding-platform/unload/reissue
from its order, anchor parity and terrain; it no longer silently keeps the old
intention on a failed route. This supersedes the preceding destination pass's
blocked-route rejection behavior. Legacy campaign transport tasks receive a
collision guard while retaining their separate representation.

Save format **12** persists path-rebuild/queued-idle flags, retry count and wait,
validates their combinations and reads older saves with zeroed new fields.
Carrier-loss cleanup no longer resets a living hidden passenger's order 36.
Simulation revision is **25**.

Evidence: **576** original `004da080` mutations and **96** supplied-no-route
handler decisions match. Scripts/other-unit waypoint lookup and route/exit/order/
render dependencies are captured as documented; AI forest-target/aggressor branches
are outside these cases. All preceding transport checkers pass. **65 W2 source
tests** pass, including moving-ally waits/release, failure limit, frozen positions,
route failure admission, loaded cargo, save waits/counters and invalid combinations.
The actual-worker channel test passes both factions: after the first ship caches a
route, a second ship enters a narrow bottleneck; the loaded ship stops before it,
holds position with its passenger, then completes a fresh Move after clearance.
The eight existing faction/tileset voyages and two carrier-loss cases also pass.

**Remaining:** full native waypoint generation, exact interpreter-checkpoint and
queued-order scheduling, AI/aggressor-dependent blocked behavior, moving-target
boarding timing and the Human-10 rescue helper. The A* bridge consumes the traced
rules once per Arena simulation visit; this is not a complete native navigation/
dispatcher comparison. Ignored local evidence: `analysis/war2-transport-blocked.json`,
`analysis/blocked-source.log`, `analysis/blocked-focused-final-go.jsonl` and
`analysis/blocked-native-audit.log`. The initial channel fixture blocked the ship
before it cached a sailing route; the corrected fixture waits for that route first.

Final configured validation for this pass: **101 top-level / 300 Go tests and
subtests pass**, no failures, 371.902 seconds; only the optional corpus skips.
Go vet, the merged check/all eleven source packages and the final app/helper build
pass. Arena/W1/W2 have **6/8/65** passing source tests. All five transport checkers
and the broad W2 native-derived/combat/campaign harness pass.

Six rooms were empty before the local refresh. An immediate post-start probe
raced gateway startup; the completed follow-up checks all eight endpoints at
HTTP 200. W2 simulation prefix is `e6659fa1d225`. Account/social/ladder file checksums
are unchanged; no records were reset. Evidence: `analysis/blocked-full-go.jsonl`,
`analysis/blocked-final-build.log`, `analysis/blocked-other-source.log`,
`analysis/blocked-local-refresh.json` and adjacent checksum reports (ignored).
This guard is scoped to transports; other movement paths still require their own
original collision/dispatcher comparisons.


## W2 passive transport waypoint planner, 2026-11-08

A* is replaced for generic transport point routes (Move, docking, departure and
unloading). The port follows native `004ec6b0`/`004ec9c0`: direct vector line,
left/right edge following, progress/cost selection, direction-link simplification,
a maximum 20-entry cache and scratch cleanup. It retains native tie-breaking and
partial progress rather than substituting a shortest-distance search. When a cache
ends short of the goal, the simulation refills it while preserving the destination
and cargo. Ordinary ship-type arrival tolerance is used on fine and coarse grids;
docking still requires its exact selected coordinate.

The temporary SQM overlay now distinguishes hard structure footprints from mobile
occupancy. The passive planner can plan through a mobile unit, leaving admission
to the traced step/retry handler, while routing around static structures. All
planning marks remain private; static terrain is unchanged. Save format **13**
preserves the native stride, validates cache size/points/stride and reads older
saves with zero legacy metadata. Simulation revision is **26**.

Fresh proof: **768 full original planner constructions** on square 32/64/128 maps,
fine/coarse and classes 2/3, including barriers/islands/scattered terrain, unit
occupancy and 20-entry prefixes. The original planner and all its callees run
unchanged; results, all cache bytes and all scratch-cleanup cells match. **47**
original hard-footprint grids and **294** original arrival predicates and **384** original step gates also match.
**69 W2 source tests** pass, including three-cache travel, structure detours,
legacy/new save metadata and ship-type tolerance independent of the coarse bit.

Two actual-worker 128-map voyages carry a passenger across multiple caches and
around an island, one per faction. The existing eight faction/tileset voyages,
two blocked-channel and two carrier-loss cases pass. Local ignored evidence:
`analysis/war2-waypoints.json`, `analysis/waypoint-source.log`,
`analysis/waypoint-focused-final-go.jsonl`, `analysis/waypoint-native-audit.log`.

**Remaining navigation scope:** boarding units' ground approaches, other units'
planners, original logical-tile reservation before visual movement, exact animation/
checkpoint/queue scheduling, moving-target/follow/building-target variants and
Human-10 rescue. The runtime still uses Arena's physical-motion bridge and checks
intermediate cells between coarse waypoints. These fixture/worker passes establish
the passive point planner, not a full native gameplay or audiovisual session.

The final step gate uses the original movement-class mask rather than treating
all entity footprints as hard blockers. Boats may pass below air-layer units and
over oil patches/special nonblocking marks; hard structures and surface units
still block admission. Planner occupancy pointers likewise exclude air/non-unit
marks. The mask bridge is covered by the 384 original `004ec8d0` cases and source
actor-layer checks; it still uses Arena's physical positions, not the original's
early logical destination reservations.

Configured Go validation: **102 top-level / 303 tests and subtests pass**, no
failures, 282.827 seconds; only the optional local corpus skips. Final arrival/
mask integration additionally passes a fresh rebuilt-app transport run: **14**
actual-worker scenarios (two long detours, eight standard voyages, two channel
blocks and two losses), 26.253 seconds. The merged build and all eleven source
packages pass; Arena/W1/W2 have **6/8/69** passing source tests. All six transport
checkers and the broad W2 native-derived/combat/campaign harness pass.

Six rooms were empty before refreshing the cached local worker. All eight
endpoints return HTTP 200, with W2 simulation prefix `0a427b5b8ca2`. Account/social/
ladder file checksums are unchanged; no records were reset. Ignored evidence:
`analysis/waypoint-full-go.jsonl`, `analysis/waypoint-mask-focused-go.jsonl`,
`analysis/waypoint-mask-build.log`, `analysis/waypoint-other-source.log`,
`analysis/waypoint-local-refresh.json` and adjacent checksum reports.

## W2 explicit player ground Move — 2026-11-08

The windowed HUD/right-click and authoritative worker now share native coordinate
Move routing for ground units on maps with complete region/mask data. The original
command clips the requested destination before planning; the port retains that
clipped goal across 20-direction caches. A cache endpoint refills toward the goal
rather than completing the command. Stop/replacement clears the saved intention.
The destination marker uses the final goal. Save version **14** persists cache,
goal and retry metadata; simulation revision is **27**.

The entry policy of `004ec6b0` now handles original cached-route reuse,
relationship-row choice, stale aggressor cleanup, AI forest-mask exceptions and
the computer-mode same-goal branch. **1,536** original entries compare cache,
index/result, mask, relationship choice, aggressor mutation and full SQM cleanup.
**10,240** original occupant predicates and **384** complete coordinate Move
admissions/clips also match. No dependencies are captured in those groups.
Another **768** ground blocked-step cases capture script initialization only;
other-unit cached-waypoint lookup executes unchanged. These supplied policy
inputs do not imply AI/follow/harvest runtime integration.

Blocked ground steps freeze and preserve/invalidate their cache according to the
recovered retry decisions. Admission runs again when the movement interpreter
selects a new waypoint, before animation can displace the unit. Five source cases
cover long routes, blockers, surface/air and structure flags, save validation and
that waypoint transition. **74 W2 source tests** pass. Four actual-worker cases
(two factions, fighter/worker) traverse a 128 map around water, replace the Move
and Stop without continuing an old cache.

Barrier regressions now distinguish command admission from physical traversal:
the original accepts and clips Move clicks behind walls; tests verify that units
stay outside intact barriers and can cross after destruction. Staging workers are
moved out of siege splash before destruction. The attack-move fixture uses a
three-tile corridor so a random worker flee cannot draw the first chase away from
the second target's later acquisition range. Both targets must still die, the
attacker must resume to its goal, and completion/Stop must leave it stationary.

Full-suite evidence: `analysis/point-final-full-go.jsonl`; source checks:
`analysis/point-source.log`, `analysis/point-other-source.log`; native comparisons:
`analysis/point-oracle-check.log`, `analysis/point-transport-oracles.log` and
`analysis/point-native-audit.log`. The initial diagnostic run is retained separately
as `analysis/point-full-go.jsonl`; its failures are not counted as passes.

Remaining: attack/harvest/follow and other-unit planners, AI runtime policy wiring,
original logical reservations before animation, exact scheduler/checkpoint timing,
contained-unit/depot/death lifecycles, special campaign rescue and full mission/
visual/audio acceptance. Incomplete legacy maps keep their previous route path.

Local refresh for this pass: all eight endpoints return HTTP 200; W2 simulation
prefix is `3610a6ae6c0a`. Account/social/ladder file hashes are unchanged.
The final configured Go run passes **103 top-level / 308 tests and subtests** in
**359.553 seconds**, with only the optional corpus check skipped.

## W2 ground attack-move routing and initialized relationships — 2026-11-08

Ground attack-move now uses native point-route caches for its initial and resumed
coordinate legs. The original clicked destination remains distinct from the
clipped travel coordinate; combat completion reissues and clips from the current
position. Targeted pursuit still uses its separate existing route implementation.
A failed route enters idle with remembered coordinates instead of rebuilding an
impossible route every tick. A queued finish follows the recovered near-goal and
cooldown decisions. Cooldown expiry alone does not reissue an idle remembered
order. Stop/replacement clears the intent.

**Correction to earlier movement evidence:** `00919668` is row 15 of the
`00919578` relationship matrix, not an independent zero constant. Original
`004d6a60` initializes that entire matrix to ones and leaves row 15 intact. The
historical zero-row fixtures passed for their supplied inputs, but did not prove
live-match initialization; the previous runtime used the wrong fallback policy.
The runtime now supplies the initialized row and each moving player's secondary
relationship row for ordinary Move, transports and workers as well as fighters.
Stationary surface occupants block passive planning; qualifying moving allies or
newly queued allied orders can be ignored by planning, with admission checked
separately. Non-coordinate status lifecycles and original reservations remain
incomplete.

The initialized-row trace executes original matrix setup, capturing only unrelated
player setup, network query and final vision refresh. Its subsequent original
planner calls have no captured dependencies. **1,536** initialized-policy planner
entries/caches/SQM grids, **10,240** occupant predicates, **384** Move admissions
and **768** blocked-step cases compare successfully. The blocked group captures
script initialization only. Historical zero-row inputs still pass separately and
are now explicitly identified as artificial inputs, not production defaults.

Another **576** complete original attack-move admissions execute without captured
dependencies. **2,916** finish/reissue paths retain original clipping and order
callbacks, capturing only script initialization. **Three** supplied immediate-idle
transitions retain remembered coordinates; these do not execute the full no-route
acquisition/dispatcher branch. The broader native/combat/campaign harness passes.

**81 W2 source tests** cover cache refill, alliance/motion/retry/new-order flags,
worker and transport stationary-occupant detours, raw versus clipped goals,
combat re-clipping, idle/cooldown decisions, pending caches and save validation.
Two real-worker faction scenarios attack through a one-tile corridor occupied by
two enemies, kill them, refill caches, resume and remain idle at the destination.
The former A* setup rejected this click. Existing open-field worker movement now
passes with the initialized fallback row and unchanged expectations. Caster
combat/resume fixtures use a bounded corridor to isolate that behavior from a
worker fleeing outside vision during the native resume cooldown; open-field
worker-flee coverage remains separate.

Save **15** records the coordinate order byte, queued-order marker and idle
remembered-attack state. Versions through 14 remain readable; untyped version-14
native caches retain their original Move interpretation. Simulation revision is
**28**. Clients/helpers/workers require matching builds.

Evidence: `analysis/attack-route-source.log`, `analysis/attack-route-other-source.log`,
`analysis/attack-route-final-oracles.log`, `analysis/attack-route-native-audit.log`,
`analysis/attack-route-final-go.jsonl` and `analysis/attack-route-final-build.log`.
The initial diagnostic failures are retained in separate logs and are not passes.

Remaining work includes native targeted/follow/Patrol/harvest planners, logical
reservation before animation, exact order/checkpoint timing, AI/aggressor-specific
blocked branches, status flags from other order families, contained-unit/depot/
death lifecycles and complete mission/presentation acceptance. Non-ground and
region/mask-incomplete legacy maps retain their current routing.

Final configured validation for this pass: **104 top-level / 311 tests and
subtests pass**, no failures, **400.015 seconds**. Only the optional local-map
corpus check skipped. All 11 source packages pass; Arena/W1/W2 counts are
**6/8/81**. Go vet, the final app/helper build, all six transport comparison tools,
initialized-row/attack-route comparisons and native/combat/campaign checks pass.
The local refresh returns HTTP 200 from all eight endpoints, W2 simulation prefix
`9d7225bc05ed`, with unchanged account/social/ladder checksums. Evidence:
`analysis/attack-route-final-go-summary.json` and
`analysis/attack-route-local-refresh.json`.

## W2 ground targeted pursuit — 2026-11-08

Ground targeted attack movement now uses the recovered target-pointer planner
instead of enumerating candidate attack tiles with A*. Manual attacks use native
order 9 policy; automatically acquired combat uses order 12. These paths serve
the windowed input and authoritative worker on maps with complete region/mask
metadata. Non-ground and incomplete-map pursuits retain their existing routes.

The port includes `004c3c80/004c3c10` goal selection, `004c3a70` footprint snapping,
`004c3b00` region-corner selection for flagged shore buildings, and target-rectangle
scratch marking in `004ec1c0`. Planning and attack arrival share the recovered
geometry and the native weapon-range value. The marker covers the target's actual
footprint even when its chosen route goal is a corner/edge coordinate. Iteration
is bounded to map cells even for malformed footprint metadata.

Original `004ebe20` repeats the goal getter before grid snapping. It does not
always compare progress to the raw +84 coordinate. The target-pointer differential
caught this distinction and it is now represented in the shared constructor.
The existing point/transport inputs still pass their earlier comparisons.

A moving target updates the live goal while retaining an unconsumed waypoint
cache; arrival invalidates it. Collision and cache exhaustion rebuild with current
target geometry. Previously the session discarded a route on every target tile
change. Manual ground attacks also now validate target visibility: the previous
manual-attack shortcut could continue following hidden coordinates. The original
`004d9e40/004f03b0` target-validity and visibility decisions are ported and checked.
Losing a manual target clears pursuit rather than tracking it through fog.

**New native comparisons:** 2,048 target goal/range pairs, 1,536 complete target-
pointer planner/cache/SQM cases, 192 target-move cache-retention cases and 2,048
reference-validity cases pass. No callees are captured in these groups. Classes
and unit kinds vary in the pure planner fixtures, including structures/special
kinds and fine/coarse inputs; runtime connection in this pass is ground combat.
This does not establish complete native order/animation dispatcher timing.

**88 W2 source tests** pass. Seven new cases cover warm-cache movement updates,
cache refill/attack-range arrival, building/shore geometry, target-reference save
validation, no-route memory, loss of visibility and bounded footprint marking.
Four real-worker faction/unit cases follow and damage targets that move within
vision; two foot-soldier cases stop pursuing mounted targets that leave vision.
The positive movement fixture keeps the target in vision; the separate escape
fixture checks reference invalidation rather than requiring an invisible chase.

Save **16** retains stable target IDs and validates them against live entities and
active attack state. Version-15 and earlier saves remain readable. Simulation
revision is **29**, requiring matching clients/helpers/workers. Existing Stop,
replacement, attack-move memory and target death paths clear route metadata.

Evidence: `analysis/pursuit-source.log`, `analysis/pursuit-other-source.log`,
`analysis/pursuit-oracles.log`, `analysis/pursuit-transport-oracles.log`,
`analysis/pursuit-native-audit.log`, `analysis/pursuit-real-final-go.jsonl`,
`analysis/pursuit-full-go.jsonl` and `analysis/pursuit-final-build.log`.

Remaining includes Patrol, harvesting/noncombat follow, non-ground pursuit,
AI/aggressor-specific blocked branches, all status/containment/death lifecycles,
logical tile reservations before animation and original list/checkpoint/order
cadence. Complete mission and visual/audio acceptance also remain open.

Final configured validation for this pass: **106 top-level / 319 tests and
subtests pass**, no failures, **416.774 seconds**. Only the optional local-map
corpus check skipped. All 11 source packages pass; Arena/W1/W2 counts are
**6/8/88**. Go vet, the final app/helper build, target-pointer and earlier native
comparison tools, and the native/combat/campaign harness pass. Local refresh:
HTTP 200 on all eight endpoints, W2 prefix `f19aa4282332`, unchanged account/social/
ladder checksums. Evidence: `analysis/pursuit-full-go-summary.json` and
`analysis/pursuit-local-refresh.json`.

## W2 ground Patrol routing — 2026-11-08

Ground Patrol now uses native order 5 clipping, initialized relationship policy,
20-direction caches, refill and blocked-step admission on complete maps. The
windowed command and authoritative worker share this path. Non-ground and
incomplete-map routes keep their previous behavior.

The original admission callback `004d8860` remembers the un-clipped destination
in +94 and the current position in +6c/+90. Arrival handler `004a9f30` reissues
+6c; the callback then records the actual arrival position as the new return
endpoint. This differs from alternating a fixed pair of requested coordinates
when clipping changes an endpoint. The callback also clears the cooldown with
its 16-bit remembered-order write.

After combat, `004ef080/004d8bd0` retains the remembered pair, clips the active
goal again from the current position, and sets a 40-tick resume cooldown. A
nonzero cooldown queues idle; its expiry alone does not reissue a route. A
missing cache enters immediate idle with memory retained. Actual arrival,
terminal blocked retry and immediate idle are represented separately. Acquiring
a target from remembered idle also clears the idle marker before pursuit.

Native comparisons pass **576** full admissions/clips and **576** supplied
arrival swaps without captured callees, plus **288** remembered resume paths
with only script initialization captured. Arrival positions and the call into
the arrival handler are supplied, so this is not a full movement-dispatcher run.
The initialized-point comparison already includes Patrol order 5 and still
passes; all six transport, attack-route and target-pointer comparisons pass.

**95 W2 source tests** pass. Seven added cases cover four long cache-based legs,
clipped endpoint memory, combat/cooldown reissue, immediate idle, save metadata,
acquisition from idle and terminal blocked-step freezing/reissue. Four new
actual-worker faction cases pass repeated round trips/Stop and combat/resume/
return. The existing Patrol/Stand Ground integration also passes. Worker checks
observe logical tile arrival; Arena's existing animation bridge can finish
within eight pixels of the tile center. Exact native reservation/animation
checkpoint timing remains open.

Save **17** distinguishes native Patrol memory from earlier fixed-endpoint
Patrol saves. Earlier saves remain readable and retain their legacy Patrol
routing. Simulation revision is **30**, requiring matching app/helper/workers.
The source-check script now permits 600 seconds for the configured Go suite,
matching the installed regression workload.

Evidence: `analysis/war2-patrol.json`, `analysis/patrol-source.log`,
`analysis/patrol-real-final-go.jsonl`, `analysis/patrol-native-audit.log` and
`analysis/patrol-final-build.log`. The initial worker diagnostic incorrectly
required an exact sprite-center pixel; the corrected arrival assertions use the
same logical-tile calculation as the simulation. No runtime change was made to
force those diagnostic coordinates.

Remaining: harvest/noncombat follow, non-ground Patrol/pursuit, original logical
reservations, list/dispatcher/checkpoint timing, full status/AI/aggressor blocked
branches, worker/depot/contained/death lifecycles and full campaign/audiovisual
acceptance. Public multiplayer operations and independent distribution acceptance
remain separate work.

The remaining route call sites were also reviewed during this pass. In addition
to harvest/noncombat follow, the legacy approach helpers still serve build/repair
(`motion_order.odin`), demolition positioning (`demolition.odin`), idle-worker flee
(`acquisition_policy.odin`) and passenger movement to a carrier (`transport.odin`).
Non-ground combat and incomplete-map fallbacks still use A*. Connecting the
common native constructor does not by itself establish those orders' target
geometry, arrival, retargeting or lifecycle behavior; each needs its own trace.

The Patrol checker also compares the connected Odin paths against the same
original frames: **192** enhanced-mode card-supported admissions, **192** supplied
arrivals and **144** supplied resume/cooldown cases pass. The wider pure/native
fixture includes kinds that the current combat card does not expose for Patrol;
those are not counted as connected user commands. Evidence:
`analysis/patrol-oracle.log`.

Final configured validation for this Patrol pass: **108 top-level / 325 tests
and subtests pass**, no failures, **436.052 seconds**. Only the optional local-map
corpus test skipped. All 11 source packages pass; Arena/W1/W2 counts are
**6/8/95**. Go vet, three fixture-streaming tests, the app/helper build, native
comparison tools and the native/combat/campaign harness pass at their stated
scopes. Local refresh returns HTTP 200 on all eight endpoints; W2 prefix is
`69a36d23b90f`. Account/social/ladder file checksums are unchanged, with no records
reset. Restart any already-open Arena clients to match simulation revision 30.
Evidence: `analysis/patrol-full-go-summary.json`, `analysis/patrol-full-go.jsonl`
and `analysis/patrol-local-refresh.json`.

## W2 resource-depot selection — 2026-11-09

Automatic gold/lumber/oil delivery and explicit worker Return Cargo now select
depots using recovered `004dab60/004da700` rules on maps with complete REGM data.
The selector filters readiness, ownership, cargo-compatible building flags and
region eligibility, then uses `004b4730` footprint distance. It does not compare
A* route lengths. Planning occurs only after selection; failure leaves cargo
waiting rather than choosing another depot or depositing from an empty route.
The approach route itself still uses Arena's existing A* helper.

Ground workers compare the depot's anchor region. Naval workers use `004b4d50`:
any cell inside the refinery footprint may match their region. Revalidation on
delivery uses the same rule. The previous oil fixture changed just the anchor
region and incorrectly expected rejection; it now checks both partial-footprint
eligibility and complete region separation against the traced rule.

On a distance tie the native selector replaces its current choice with the
later scanned entry. Original `004eccf0` prepends new creations, so normal
creation lists favor the older eligible depot. The runtime adapter visits stable
creation slots in reverse order. **Ownership-transfer list reordering remains
unimplemented**; equal-distance selection following such a transfer is not
claimed to match the original. The pure selector accepts an explicit list order.

New native comparisons pass **2,048** original selector/owner-list creation
cases with no captured dependencies. They include both worker kinds, both tanker
kinds, varied cargo, completion, ownership, footprints and region layouts. The
connected Odin selection adapter matches **1,024** supplied cases (Peasant and
Orc tanker inputs); those compare selection independently of route success.
Map state, completion flags and the querying worker are supplied, not produced
by a full game initialization or movement dispatcher.

**101 W2 source tests** pass. Six added cases cover footprint-distance versus
route length, tie scan order, refinery footprint regions, cargo/owner/completion
gates, blocked delivery with retained cargo and shared manual/automatic depot
choice. All 11 source packages and three fixture-streaming tests pass. The
native/combat/campaign harness and earlier scoped waypoint/transport/pursuit/
Patrol comparisons pass. Four actual-worker scenarios pass automatic and
explicit Return Cargo delivery across both factions, choosing the nearer native
footprint despite a longer route around water.

The initial worker fixture accidentally gave two depots equal native distance
from one mine-approach tile. The original tie rule correctly selected the older
depot. The fixture now makes the footprint-distance preference strict from all
relevant approach positions; the regression still requires the longer detour
and the correct bank increase. Evidence: `analysis/war2-depots.json`,
`analysis/depots-oracle.log`, `analysis/depots-source.log`,
`analysis/depots-all-source.log`, `analysis/depots-real-final-go.jsonl`,
`analysis/depots-native-audit.log` and `analysis/depots-prior-oracles.log`.

Simulation revision is **31**. Save format remains **17**; no persisted fields
changed. Matching app/helper/workers are required. Incomplete-region fixtures
keep the prior depot path chooser. This pass does **not** establish native mine
containment, entry/exit, work animation timing, depot approach routing, logical
reservations, ownership-transfer list chronology or full harvesting lifecycles.
Those and noncombat follow/non-ground routing remain open parity work.

The next mine lifecycle trace should cover `004c9820`'s two entry visits
(+75 bit 0x10), hidden status (+1e bit 8), relocation to the mine anchor,
remembered source and 150-tick sequence; then `004c9bf0/004ee9f0`'s exit search,
mine worker count, remembered return/depot decision and failed-exit death path.
The current visible Mining phase does not reproduce those transitions. This
requires occupancy, targeting, visibility and save-state integration together;
hiding the worker sprite alone would leave the simulation incorrect. These
entry/exit routines were inspected here but have not yet received a complete
differential trace or runtime connection.

Final configured validation for this depot pass: **109 top-level / 330 tests
and subtests pass**, no failures, **414.248 seconds**. Only the optional local-map
corpus test skipped. All 11 source packages pass; Arena/W1/W2 counts are
**6/8/101**. Go vet, three fixture-streaming tests, the final app/helper build,
new and earlier scoped native comparators, and the native/combat/campaign harness
pass. Local refresh returns HTTP 200 on all eight endpoints; W2 prefix is
`85548c042150`. Account/social/ladder checksums are unchanged, with no records
reset. Restart already-open clients to match simulation revision 31. Evidence:
`analysis/depots-full-go-summary.json`, `analysis/depots-full-go.jsonl`,
`analysis/depots-final-build.log` and `analysis/depots-local-refresh.json`.

## W2 ground resource-building routes — 2026-11-09

Ground workers now use recovered target-pointer orders **23** (gold source) and
**24** (gold/lumber depot and explicit Return Cargo) on complete region/mask
maps. Source return legs use the same path. Raw command goals are clipped at
admission; arrival refreshes the target-derived footprint goal and uses the
original one-tile range. The first cache is deferred until live match policy is
available. Cache refill, target geometry, guarded steps and retry exhaustion
share the existing native point-route implementation.

The previous A* building approach could choose a different perimeter tile.
Tracing mine entry exposed that dependency; the approach has been connected
before changing containment. **Mine entry/exit and hidden-worker scheduling
are not implemented by this pass.** Timber source selection/approach, repair
and non-ground resource approaches retain their existing routing.

A stopped or empty failed cache is now distinguished from arrival. The harvest
task retains a blocked-route marker, preventing remote stock reservation or
deposit. Explicit replacement/Return Cargo clears the marker. Existing depot
destruction retargeting remains connected. Blocked workers use idle acquisition
rules and can retaliate/flee; those actions cancel the blocked task while keeping
cargo. Otherwise an active harvest marker would suppress their idle behavior.
The general idle wait/retry, AI-specific decisions and full lifecycle scheduling
remain separate from this route work.

Original comparisons pass **1,024** full command admissions/clips, target arrival
checks, complete caches and cleaned SQM grids, with no captured dependencies.
The callbacks are `004ef210/004d85e0/004d8960`, clipping `004d9b60/004d9910`,
arrival `004d9420` and planner `004ec6b0`. Both worker kinds and mine/town-hall/
keep/castle/lumber-mill targets occur. The checker also compares **1,024**
connected Odin admissions and initial clipped metadata. Already-in-range Odin
requests return without a cache; exact order-commit/entry delay is not claimed.
Inputs supply visible targets, initialized relation rows, terrain and regions.
This is not a full native animation/order dispatcher comparison.

**108 W2 source tests** pass. Seven added cases cover long source/return caches,
range before stock/deposit, stopped-source and cargo handling, depot destruction
retargeting, save validation and blocked-worker retaliation. Earlier depot tests
now assert deferred native route admission instead of assuming an eager A*
search. Their supplied no-route case still checks retained cargo/no remote bank
credit. Four new actual-worker faction cases pass long delivery routes and
visible but unreachable island mines. The existing four depot detour/manual-
return scenarios also pass.

Save **18** preserves validated resource target IDs and blocked-route state;
previous saves remain readable without this metadata. Simulation revision is
**32**, requiring matching app/helper/workers. Repair and incomplete-map
fixtures keep their prior behavior. The first configured Go run was deliberately
interrupted during review to fix the new blocked-task/retaliation interaction;
it is not counted as a completed run.

Evidence: `analysis/war2-harvest-routes.json`,
`analysis/harvest-routes-oracle.log`, `analysis/harvest-routes-source.log`,
`analysis/harvest-routes-all-source.log`,
`analysis/harvest-routes-focused-go.jsonl`,
`analysis/harvest-routes-native-audit.log` and
`analysis/harvest-routes-prior-oracles.log`. Remaining includes mine/depot
containment and exit placement, native logical reservations and order/animation
checkpoints, timber/noncombat follow/non-ground approaches, ownership-transfer
list chronology and complete campaign/visual/audio acceptance.

Final configured validation for this resource-route pass: **110 top-level /
335 tests and subtests pass**, no failures, **428.575 seconds**. Only the optional
local-map corpus test skipped. All 11 source packages pass; Arena/W1/W2 counts
are **6/8/108**. Go vet, three fixture-streaming tests, the final app/helper build,
new and earlier scoped native tools and the native/combat/campaign harness pass.
All eight refreshed local endpoints return HTTP 200; W2 prefix is `486864be8e9a`.
Account/social/ladder file hashes are unchanged; no records were reset. Restart
already-open clients to match simulation revision 32. Evidence:
`analysis/harvest-routes-full-go-summary.json`,
`analysis/harvest-routes-full-go.jsonl`, `analysis/harvest-routes-final-build.log`
and `analysis/harvest-routes-local-refresh.json`.

## W2 gold-mine containment — 2026-11-09

A working Peasant/Peon now becomes absent from map occupancy, drawing, selection,
command admission and attack acquisition while inside a gold mine. HP, army and
population counters remain live; a last contained worker does not lose the team.
The mine shows its occupied frame. Human vision uses the mine footprint/radius,
from inspection of `004eea80/004ef410`, with source tests; that visibility callback
is captured rather than executed by the differential fixtures below.

The contained work timer advances without reserving stock twice. On release,
the pending depot order's clipped goal or mine anchor orients the original
3x3-footprint, 12-step exit search. Success restores the worker's draw order and
map presence, then holds movement for 25 visits. Exhausted exits retire the
worker once without a map explosion. Multiple occupants, depletion, retained
cargo and campaign living counts are covered by source checks.

The pinned original executable yields **256 supplied contained-entry visits**
(`004c9820`, second visit) and **512 exits** (`004c9bf0` through
`004ee9f0/004e2e40`). Both worker kinds, stocked/depleting mines, depot/no-depot
and blocked exits occur. Stock, raw cargo flags, counts, mine frame, logical/pixel
relocation, hidden state, timer, queued order and exit results agree within the
checker's recorded scope. Visibility, selection, temporary vision, depletion and
failed-exit retirement calls are captured. This does not execute the full native
first-entry animation, death or order dispatcher.

**Ten added source cases** bring W2 to **118**. A complete v19 save roundtrip
resumes a hidden worker without double reservation; malformed presence, dual
transport containment and legacy forged state are rejected. Older saves remain
readable and their visible Mining phase joins containment without resetting its
remaining timer. Four new real-worker faction cases cover hide/exit, last-army
survival and surrender. Eight earlier route/depot cases now require the hidden
interval before successful delivery and still reject unreachable mining.

Save format is **19**, simulation revision **33**; app/helper/workers require
matching builds. The first-entry walking/script checkpoints and logical tile
reservations remain approximate. Depot/oil containment, complete animation/list
chronology, ownership-transfer ordering and full campaign/visual/audio acceptance
remain open. The implementation derives mine occupancy from contained tasks;
original byte-overflow and full control-group lifecycle behavior are not proven.

Evidence: `analysis/war2-mine-containment.json`, `analysis/mine-oracle.log`,
`analysis/mine-real-final-go.jsonl`, `analysis/mine-all-source.log`,
`analysis/mine-prior-oracles.log` and `analysis/mine-native-audit.log`.

Final configured validation for this containment pass: **111 top-level / 340
Go tests and subtests pass**, no failures, **434.424 seconds**. Only the optional
local-map corpus test skipped. All 11 source packages pass; Arena/W1/W2 counts
are **6/8/118**. Go vet, three fixture-streaming tests, the final app/helper build,
13 scoped native comparison tools and the native/combat/campaign harness pass.
All six rooms were empty immediately before refresh. All eight endpoints return
HTTP 200; W2 prefix is `0f1edf3d438c`, and W1 remains `82e1f23f8282`.
Account/social/ladder checksums are unchanged; no records were reset. Restart
already-open clients to match revision 33. Evidence:
`analysis/mine-full-go-summary.json`, `analysis/mine-full-go.jsonl`,
`analysis/mine-final-build.log` and `analysis/mine-local-refresh.json`.

## W2 first gold-mine entry sequence — 2026-11-09

A committed gold-mine entry now runs walking script 3 after the original
three-visit commit delay. On its first checkpoint, the worker faces the mine's
anchor plus (1,1), releases its old occupancy and advances its logical tile
without teleporting its rendered pixels. It remains visible, selectable and
alive during the scripted step. The second checkpoint hides it and reserves
stock, then starts the existing 150-visit contained work phase. Orders are locked
throughout entry, including Stop/Move, replacement harvest/build and boarding.

The native updater's checkpoint restart and immediate extra script visit are
ported for this order. Slow/haste use the original script timing; an arbitrary
fixed entry delay is not substituted. Source and route/depot integration checks
cover reservation only after the animation and delivery after containment.
Invalidation before the first step cancels entry; invalidation after occupancy
release retires the worker once, matching the recorded native callback branch.
Common death cleanup clears the entry marker without reserving gold.

**192 native sequences / 3,408 updater visits** pass against the connected Odin
entry controller. The pinned original commits supplied order 25 using
`004ed950`, then executes `004eea80`, `00484990`, `004c9820`, target validation,
facing and occupancy calls unchanged. Both worker kinds, eight approach octants,
slow/normal/haste and missing/dead targets are included. Move/Stop attempts during
the visible entry are rejected by the original as well. The comparator checks
motion script PC/wait/state/frame/direction, pixel/logical position, source-cell
occupancy, stock, mine count/frame, order and presence/cargo semantics. Runtime
cargo uses its existing typed representation once contained. Visibility,
selection, temporary sight, depletion, retirement and final render callbacks are
captured; retired cargo is not compared after the captured retirement call.

**Seven added source cases** bring W2 to **125**. They cover the split occupancy/
visibility state, reservation checkpoint, invalidation, command locks, death and
a complete save roundtrip partway through the visible walk. The resumed worker
finishes its current script before reserving, with no duplicate extraction.
Online/observer/replay snapshots preserve the logical entry tile separately
from sprite pixels; source checks roundtrip and project this metadata and reject
out-of-map entry coordinates. The four existing live-worker containment cases
now also require visible entry,
no premature cargo/mine frame, and rejection of Stop during that entry. Eight
route/depot faction cases continue to pass.

Save format **20** validates the entry stage and its task, motion, cargo and
presence relationships. Previous saves remain readable. Simulation revision
**34** requires matching app/helper/workers. This proves the recorded sequence
from a supplied committed entry; approach-to-entry dispatcher handoff, general
logical reservations, complete death/selection-list chronology, depot/oil
containment and full mission/presentation acceptance remain open.

Evidence: `analysis/war2-mine-entry.json`, `analysis/mine-entry-trace.log`,
`analysis/mine-entry-oracle.log`, `analysis/mine-entry-source.log`,
`analysis/mine-entry-all-source.log`, `analysis/mine-entry-delivery-go.jsonl`,
`analysis/mine-entry-prior-oracles.log` and `analysis/mine-entry-native-audit.log`.

Final configured validation for this entry pass: **111 top-level / 340 Go tests
and subtests pass**, no failures, **435.132 seconds**. Only the optional local-map
corpus test skipped. All 11 source packages pass; Arena/W1/W2 counts are
**6/8/125**. Go vet, three streaming tests, the final app/helper build, 14 scoped
native comparison tools and the native/combat/campaign harness pass. An earlier
full run also passed before review added the explicit online entry tile; the
final results above use the rebuilt app including that projection change.

All six rooms were empty immediately before refresh. All eight local endpoints
return HTTP 200; W2 prefix is `b1e12e993746` and W1 remains `82e1f23f8282`.
Account/social/ladder files have unchanged checksums; no records were reset.
Restart already-open clients to match revision 34. Evidence:
`analysis/mine-entry-full-go-summary.json`, `analysis/mine-entry-full-go.jsonl`,
`analysis/mine-entry-final-build.log`, `analysis/mine-entry-final-oracles.log`
and `analysis/mine-entry-local-refresh.json`.

## W2 ground depot entry, deposit and exit — 2026-11-10

Gold and lumber delivery, including explicit Return Cargo, now uses the shared
order-25 entry walk before crediting resources. Arrival drops selection; the
first checkpoint releases occupancy and steps the logical tile while the sprite
remains visible. Loaded-worker script timing includes its carrying delay and
slow/haste. The second checkpoint hides the worker, credits cargo once and starts
the original **150-update** contained wait. Worker HP/counters and army/campaign
membership survive; selection/targeting/commands cannot act on the hidden unit.
A contained depot worker does not grant the mine-specific hidden-worker vision.

Before reappearance, automatic return is queued and its clipped goal orients
the exit search. Town halls use the **4x4** rectangle; lumber mills use **3x3**.
Both search with limit 12 and no region restriction. Workers restore draw order
at distinct free exits and hold for **25 updates** before following their job.
Manual Return Cargo finishes idle. Blocked exits retire once, after preserving
the earned bank credit. Invalidated entry cancels before the occupancy release
or retires after it, without credit. A stalled route cannot become depot arrival.

**168 native sequences / 26,130 updater visits** pass against the connected
controller. Inputs supply an arrived order 24; the original executes arrival
`004c9d30`, commit `004ed950`, updater/interpreter `004eea80/00484990`, entry and
deposit `004c9820/004c96a0`, exit `004c9bf0`, source reissue/clipping and the
`004ee9f0/004e2e40` search. Both workers, normal/slow/haste, gold/lumber to a town
hall, lumber to a mill, automatic/manual return, two approach octants, invalid
entries and blocked exits occur. Comparisons cover motion/PC/wait/direction,
pixel/logical position, cargo, bank, source occupancy and queued goal/order.
Visibility, selection, temporary sight, retirement and final render callbacks
are captured. Hidden/cargo/queued metadata remaining after captured retirement
is excluded; this does not establish the complete original death sequence.

**Ten added W2 source cases** bring the suite to **135**. Coverage includes
150-update work, the exit hold, bonus credit, multiple simultaneous depositors,
blocked/invalid arrivals, army/fog/campaign state, and full save roundtrips during
entry, walking, hidden work and queued exit for gold and lumber. **Eight new
real-worker faction cases** cover automatic/manual return, visible entry,
precise hidden duration, retained HP, exit hold, source resumption and surrender.
The online projection drops selection once at depot entry while permitting
a deliberate re-selection during the walk. Twelve earlier mine/resource-route/
depot scenarios also pass. Their delivery
checks now observe the valid bank credit while the depositor is hidden.

Save **21** validates the new phases and cargo/presence/order relationships and
accepts older saves. Simulation revision is **35**, requiring matching app,
helper and workers. The queued lumber goal is preserved for exit geometry, then
timber approach retains its existing route helper. Timber source routing,
oil/platform/refinery containment, approach/queued-order dispatcher handoffs,
explicit reorders during exit holds, computer-specific return decisions and
complete parent-death/selection-list chronology remain open. Whole missions and
original visual/audio equivalence remain unproven.

Evidence: `analysis/war2-depot-work.json`, `analysis/depot-work-trace.log`,
`analysis/depot-work-oracle.log`, `analysis/depot-work-source.log`,
`analysis/depot-work-all-source.log`, `analysis/depot-work-focused-go.jsonl`,
`analysis/depot-work-final-oracles.log` and `analysis/depot-work-native-audit.log`.

Final configured validation for this depot pass: **112 top-level / 349 Go tests
and subtests pass**, no failures, **434.782 seconds**. Only the optional local-map
corpus test skipped. All 11 source packages pass; Arena/W1/W2 counts are
**6/8/135**. Go vet, three streaming tests, the final app/helper build, 15 scoped
native comparison tools and the native/combat/campaign harness pass. The client
selection change passes its source projection test. The final rebuilt app also
passes all eight new depot worker cases in **11.083 seconds**.

All six rooms were empty immediately before refresh. All eight endpoints return
HTTP 200; W2 prefix is `cbfd78814b21`, W1 remains `82e1f23f8282`, and account,
social and ladder file checksums are unchanged. No records were reset. Restart
already-open clients to match simulation revision 35. Evidence:
`analysis/depot-work-full-go-summary.json`, `analysis/depot-work-full-go.jsonl`,
`analysis/depot-work-final-worker-go.jsonl`, `analysis/depot-work-final-build.log`
and `analysis/depot-work-local-refresh.json`.

## W2 oil tanker platform and delivery lifecycle — 2026-11-10

Tankers now use the original naval entry behavior: the first script callback
after the three-update commit hides the ship immediately, rather than taking the
ground worker's visible intermediate step. Platforms reserve one oil load and
show busy frame 2. Platform and delivery work lasts **150 updates**. Shipyards
credit **100 oil**; owning a refinery gives **125**. Entry/credit happens once,
hidden tankers keep HP and army/campaign membership, and surrender includes them.

The recovered 3x3 exit search uses limit 12 and accepts free **even water tiles**.
Reappearance restores draw order and holds for **25 updates**. Automatic delivery
queues its remembered platform job; manual Return Cargo finishes idle. With no
eligible depot, the tanker exits idle carrying its oil. A later Return preserves
the remembered platform when its resume bit and valid source remain. Failed
exits retire once without undoing earned credit. The queued clipped goal orients
the exit search; actual approach planning is deferred until after the hold and
starts from the exit, rather than the hidden parent anchor.

**234 native sequences / 33,102 updater visits** compare with the connected
controller. The pinned original executes arrived-order 23/24 admission, commit,
animation, entry/reservation, bank credit, exit/reissue/clipping and class-2 exit
search. Both factions, slow/normal/haste, shipyards/refineries, automatic/manual
delivery, missing depots, invalidated entries, blocked/dry exits and even/odd
building anchors occur. Stock is supplied as 20, worker status is human and
regions are supplied consistently as 4000. Captured callbacks cover visibility,
selection, temporary sight, depletion, retirement and final rendering. Stale
hidden/cargo/queued fields after captured retirement, and cancelled-entry goal
metadata, are excluded. Full original depletion/death dispatch is not emulated.
The comparison stops at exit, before the general queued-order dispatcher runs.

**13 new source cases** bring W2 to **148**. They cover source/depot work, even
exits, no-depot cargo and remembered return, blocked exits, source-level depletion,
manual return, campaign/army/fog state, full saves at six entry/work/exit points,
legacy visible-work adoption, remappable tanker Harvest/Return and online
projection. **18 real-worker cases** cover both factions, shipyard/refinery,
automatic/manual delivery, missing depots and surrender while hidden. Online
right-clicking a platform now sends Harvest rather than Move. Tankers use the
existing editable Harvest/Return bindings (default H/G); command-card visual
parity remains open.

Save format is **22** and simulation revision **36**. Save validation covers oil
entry, hidden work, queued goals, cargo and map presence. Older visible-work
saves retain their timer and reserved load when adopted, without reserving twice.
App, helper and workers must match. **Naval approach routes still use Arena's
existing A***; this pass does not establish original approach/reservation timing,
queued-order/reorder behavior during holds, AI next-job policy, full parent death,
selection/control-group chronology, complete missions or audiovisual parity.

Evidence: `analysis/war2-oil-work.json`, `analysis/oil-work-trace.log`,
`analysis/oil-work-oracle.log`, `analysis/oil-work-focused-go.jsonl`,
`analysis/oil-work-all-source.log`, `analysis/oil-work-final-oracles.log`
and `analysis/oil-work-native-audit.log`. Original assets, script bytes, generated
trace JSON, binaries and logs remain ignored.

Final configured validation for this oil pass: **113 top-level / 368 Go tests
and subtests pass**, no failures, **472.2 seconds**. Only the optional local-map
corpus test skipped. All 11 source packages pass; Arena/W1/W2 counts are
**6/8/148**. Go vet, three streaming tests, the final app/helper build, all 16
scoped native comparison tools and the native/combat/campaign harness pass.

All six rooms were empty immediately before refresh. All eight local endpoints
return HTTP 200; W2 prefix is `df4ab290bd23`, W1 remains `82e1f23f8282`, and account,
social and ladder file checksums are unchanged. No records were reset. Restart
already-open clients to match simulation revision 36. Evidence:
`analysis/oil-work-full-go-summary.json`, `analysis/oil-work-full-go.jsonl`,
`analysis/oil-work-final-build.log` and `analysis/oil-work-local-refresh.json`.

## W2 tanker resource approach caches — 2026-11-10

Tanker Harvest, Return Cargo and automatic source/delivery legs now use the
recovered native resource target planner on complete maps with legal even
class-2 anchors. Admission clips the request with the ship movement mask; the
arrival visit refreshes the target-footprint goal. The planner builds/refills
**20 directions**, with **two-tile steps** and a **two-tile arrival range**.
Even destination admission follows the original anchor predicate; intervening
odd cells are not additional collision tests. Arena's pixel bridge waits for a
completed waypoint before testing entry, preventing early hiding at an odd
intermediate tile. No-cache/terminal blocked routes retain the job and cargo and
cannot become remote extraction or delivery. Destroyed automatic delivery
targets return to depot selection before another cache is constructed.

**768 native admission/arrival/cache cases** pass, including exact SQM scratch
cleanup. The pinned original executes admission callbacks, clipping, commit
`004ed950`, arrival `004d9420`, complete planner `004ec6b0` and destination
admission `004ec8d0`, with no captured dependencies. Both tanker kinds, platforms,
shipyards/refineries, 32/64/128 maps, shore footprints, odd/even target anchors,
land/occupancy barriers and region differences are supplied. **256 chains /
3,260 supplied-anchor visits / 355 cache chunks** also agree with connected
commands and waypoint consumption. The fixture explicitly relocates logical
anchors with original `004b5000/004b4a00` after an admitted step. It does not run
pixel animation, movement destination-reservation cadence, blocked retries,
queued-order dispatch, containment or full original sessions.

**Eight added source cases** bring W2 to **156**: long source/delivery/return,
no odd-tile early arrival, even destination admission, unreachable source,
destroyed-depot reselection, six full pending/warm/mid-step save checkpoints and
legacy odd-anchor compatibility. Save **23** validates native tanker targets and
even two-tile cache paths; simulation revision is **37**. Earlier saves retain
their existing routes and oil lifecycle states. Native cache metadata on a
tanker is rejected under pre-23 save versions.

Odd-anchor legacy placements, incomplete inspection fixtures and explicit
interruptions while Arena's sprite is between legal naval anchors retain the
existing approach helper. The original uses an earlier logical destination
reservation; reproducing that timing is still required to remove this fallback.
This pass closes the coordinate/cache gap for legal tanker legs, not full naval
dispatcher/interruption parity. AI next-job policy, parent-death/selection/
control-group chronology, tanker command-card visuals, missions and audiovisual
equivalence remain open.

Evidence: `analysis/war2-oil-routes.json`, `analysis/oil-routes-trace.log`,
`analysis/oil-routes-oracle.log`, `analysis/oil-routes-source.log`,
`analysis/oil-routes-all-source.log`, `analysis/oil-routes-final-oracles.log`
and `analysis/oil-routes-native-audit.log`. Generated JSON, installed script
bytes, original assets, binaries and logs remain ignored.

Six new live-worker cases cover both factions on 64x64 maps, including complete
source/depot/source voyages across cache boundaries and unreachable source or
delivery legs. The focused six cases pass in **14.21 seconds**. A separate 128x128
Human round trip passes with the larger tick allowance in **43.250 seconds**;
the initial 128x128 fixture stopped at 5,500 ticks before returning to its source.
The final ordinary suite uses 64x64 for these six cases; 128-wide source tests and
the native 32/64/128 fixtures remain separate evidence. The previous 18 tanker
containment/return/surrender cases also pass on the final build.

Final configured validation for this route pass: **114 top-level / 375 Go tests
and subtests pass**, no failures, **476.247 seconds**. Only the optional local-map
corpus test skipped. All 11 source packages pass (Arena/W1/W2 **6/8/156**), along
with Go vet, three streaming tests, the final app/helper build, 17 scoped native
comparison tools and the native/combat/campaign harness.

All six rooms were empty immediately before refresh. Eight local endpoints
return HTTP 200; W2 prefix is `ac7b4fb6dcf4`, W1 remains `82e1f23f8282`, and account,
social and ladder file checksums are unchanged. No records were reset. Restart
already-open clients to match simulation revision 37. Evidence:
`analysis/oil-routes-focused-go.jsonl`, `analysis/oil-routes-large-go.jsonl`,
`analysis/oil-routes-full-go-summary.json`, `analysis/oil-routes-full-go.jsonl`,
`analysis/oil-routes-final-build.log` and `analysis/oil-routes-local-refresh.json`.

## W2 oil delivery target loss and reservation trace — 2026-11-11

Manual Return Cargo previously became permanently blocked when its selected
depot disappeared. Tanker delivery now reselects an eligible depot for **both
manual and automatic** jobs, preserving cargo, the remembered platform and the
manual/automatic return policy. Replacement route construction is deferred from
selection; it cannot credit oil remotely. If no ready same-region depot exists,
the tanker idles with its load rather than polling or discarding it. A later
Return can deliver that load and retains the appropriate source-resume policy.
The same helper handles lost targets during an exit's queued delivery leg and
at an already-arrived delivery boundary, instead of erasing the oil job.

**96 original target-loss sequences / 2,336 updater visits** execute the native
interpreter, movement, target validation, selector and replacement/idle handling.
Both tankers, manual/automatic delivery, shipyard/refinery targets and four
replacement conditions (ready, absent, unfinished, different region) occur.
Loss is supplied before the first step, during a reserved step, or on an odd
sprite tile. The current depot's readiness/dead flags and owner-list removal are
supplied; its old footprint remains an obstacle. Native building death/rubble,
AI and later delivery are not emulated. Vision, sound, selection and final
render callbacks are captured.

The trace confirms **64 in-flight loss inputs** with the even logical
destination already reserved while the sprite is behind it, including **32
odd-sprite-tile inputs**. The Odin checker compares the **96 replacement/idle
decisions and admission goals**, using the original decision's supplied logical
anchor. **It does not compare Arena's per-update movement or reservation timing.**
The native movement trace is evidence for that remaining controller work, not
an implementation of the earlier logical reservations. Arena continues using
its sprite-position occupancy bridge and interrupted odd-anchor fallback.
The next controller change must carry a separate reserved logical coordinate
through occupancy, targeting, saves and online/observer/replay projection, and
defer command commitment until the walking script checkpoint. It needs an
update-by-update comparison before replacing the current bridge.

**Four new W2 source cases** bring the suite to **160**. Coverage includes both
manual policies, both tanker kinds, loaded idle and later reissue, pending/arrived
target loss, save metadata after replacement/no replacement, and a full existing
route-save checkpoint now exercised after a depot replacement. **Eight new
real-worker cases** use three demolition units to destroy a complete shipyard
during delivery; both factions and both policies either deliver to a surviving
refinery or remain loaded and idle. No debug kill operation is used.

Simulation revision is **38**, requiring matching app/helper/workers. Save
format remains **23**; no serialized fields were added. Original logical
reservations, step/command checkpoint chronology, explicit mid-step command
interruption, broader AI/parent-death/list behavior and tanker card visuals remain
open. This pass establishes a scoped delivery-target-loss decision and functional
integration, not full naval, mission or audiovisual parity.

Evidence: `analysis/war2-oil-retarget.json`, `analysis/oil-retarget-trace.log`,
`analysis/oil-retarget-oracle.log`, `analysis/oil-retarget-source.log`,
`analysis/oil-retarget-all-source.log` and `analysis/oil-retarget-focused-go.jsonl`.
Generated native traces, installed script bytes, original assets, binaries and
logs remain ignored.

Final configured validation for this target-loss pass: **115 top-level / 384
Go tests and subtests pass**, no failures, **526.722 seconds**. Only the optional
local-map corpus test skipped. All 11 source packages pass (Arena/W1/W2
**6/8/160**), along with Go vet, three streaming tests, final app/helper build,
18 scoped native comparison tools and the native/combat/campaign harness.
The eight focused real-worker destruction cases pass in **53.19 seconds**;
the complete configured suite also exercises them and all prior oil scenarios.

All six rooms were empty immediately before refresh. Eight local endpoints
return HTTP 200; W2 prefix is `755336116947`, W1 remains `82e1f23f8282`, and account,
social and ladder file checksums are unchanged. No records were reset. Restart
open clients to match simulation revision 38. Evidence:
`analysis/oil-retarget-full-go-summary.json`, `analysis/oil-retarget-full-go.jsonl`,
`analysis/oil-retarget-final-build.log`, `analysis/oil-retarget-final-oracles.log`,
`analysis/oil-retarget-native-audit.log` and `analysis/oil-retarget-local-refresh.json`.

## W2 tanker logical reservations and walking command checkpoints — 2026-11-13

Tanker Move and resource navigation now has a dedicated native updater controller.
The interpreter advances first; only a script checkpoint commits a queued order
or admits the next waypoint. Admission immediately releases the old map cell and
reserves the next **even logical tile**, while the sprite continues its walk from
the old position. Occupancy, target goals and fog-position queries use that
reserved coordinate. Rendering and animation retain the independent pixel
position. Native cache consumption, facing, commit delays, blocked retries and
resource-arrival script transitions are connected.

Walking Stop, Move, Harvest and Return changes retain the current step until its
checkpoint. A newer command replaces a queued Stop. Stopping finishes on the
reserved even tile and retains cargo. Tanker coordinate Move also uses native
coarse caches instead of A*. Depot loss now follows the original checkpoint and
replacement/idle timing, including the internal admission's sound-byte reset.
The existing 25-update oil exit hold keeps its motion wait synchronized before
the next controller admission. Death releases reservation state.

**576 connected sequences / 90,716 updater visits** pass against the pinned
original: **480 approaches/interruptions/blocked sequences / 88,380 visits** and
**96 depot-loss sequences / 2,336 visits**. Checks include raw animation PC, wait,
state, flags, frame, facing and sound byte; logical/pixel positions, moving-cell
occupancy, current/queued orders, cargo, targets and live goals. Stale idle goals
are excluded. Cases cover both tankers, source/depot jobs, eight directions,
slow/normal/haste, odd/even parent anchors, Stop/Move/resource changes on odd
sprite tiles, retry exhaustion and depot replacement/no replacement.

The original executes admission/commit, interpreter, target planner, destination
admission and map unlink/link unchanged. Initial orders are explicitly committed.
Vision, selection, sound and final-render callbacks are captured; the upstream
per-unit sound byte is supplied. Blocked cases supply a persistent allied mover
and its next cached direction; that other unit's dispatcher is not advanced.
Depot death/list removal is supplied with the old footprint retained. This
establishes the controller's update timing for these inputs; it does not establish
whole-game vision, audio mixing, selection lists, building death/rubble or AI.

Save **24** carries the reserved coordinate, current order and pending Stop state.
Validation covers bounds, even anchors, facing/offset consistency, compatible
jobs, temporary dead-target references and queued retries. Fourteen full save
checkpoints resume committed/reserved, odd-sprite, queued Stop, dead-target,
queued Move and terminal-wait states for source and delivery jobs. Pre-24 saves
cannot inject this new metadata; earlier ordinary routes remain readable.
Worker snapshots preserve the coordinate split for online/observer/replay
projection. Opponents receive public occupancy coordinates with order, target,
goal and queued-Stop details redacted; owners/observers retain their full view.
Simulation revision is **39**; app/helper/workers must match.

**Eleven new source cases** bring W2 to **171**. They cover reservation/occupancy,
deferred commands, latest-command policy, retries, Move completion, full saves,
privacy, online projection, death cleanup and two tankers crossing without a
shared reservation. **Eight new live-worker cases** exercise Stop/Move/Harvest/
Return on odd sprite tiles for both factions. All 32 previous oil-worker cases
also pass with the new controller.

Legacy odd placements and pre-24 odd mid-step saves still use their old approach
until a legal even anchor. Commands during contained-work exit holds, initial
queued command combinations before the first committed order, reservations for
other movers, broader AI/parent-death/list interactions, command-card visuals,
whole missions and audiovisual acceptance remain open. Full parity is not claimed.

Evidence: `analysis/war2-tanker-steps.json`, `analysis/war2-tanker-loss.json`,
`analysis/tanker-steps-trace.log`, `analysis/tanker-steps-loss-trace.log`,
`analysis/tanker-steps-oracle.log`, `analysis/tanker-steps-source.log`,
`analysis/tanker-steps-existing-workers.jsonl` and `analysis/tanker-steps-focused-go.jsonl`.
Installed script bytes, native traces, assets, logs and binaries remain ignored.

Final configured validation for this controller pass: **116 top-level / 393
Go tests and subtests pass**, no failures, **635.391 seconds**. Only the optional
local-map corpus test skipped. All 11 source packages pass (Arena/W1/W2
**6/8/171**), along with Go vet, three streaming tests, final app/helper build,
19 scoped native tools and the native/combat/campaign harness. The focused eight
new worker command cases pass in **66.72 seconds**; the 32 prior oil-worker cases
pass in **101.650 seconds**. The full configured suite includes all 40 cases.

All six rooms were empty immediately before refresh. Eight local endpoints
return HTTP 200; W2 prefix is `e4357e17e596`, W1 remains `82e1f23f8282`, and account,
social and ladder file checksums are unchanged. No records were reset. Restart
open clients to match simulation revision 39. Evidence:
`analysis/tanker-steps-full-go-summary.json`, `analysis/tanker-steps-full-go.jsonl`,
`analysis/tanker-steps-final-build.log`, `analysis/tanker-steps-final-oracles.log`,
`analysis/tanker-steps-native-audit.log` and `analysis/tanker-steps-local-refresh.json`.

## W2 tanker exit-hold command timing - 2026-11-13

The original updater holds an exited tanker in its idle interpreter for 25
updates. Stop and resource commands replace the queued order while retaining
that delay. A human Move caps the remaining delay at ten updates (004d8690).
The callback admits the goal immediately and commits at the interpreter
checkpoint, with the new script wait set to three.

Arena stores the hold in Native_Motion independently of Harvest_Order, so task
replacement cannot discard it. Completion preserves the exit-admitted goal
until the first arrival visit. Source commands preserve the cargo/status byte;
a loaded Return without an eligible depot queues idle. Save format 25 and W2
simulation revision 40 cover the new state. Snapshots/replays carry the hold;
enemy snapshots continue to redact queued intentions. Earlier economic task
holds are adopted by the simulation rather than frozen indefinitely.

The connected comparison covers 432 cases: both tanker kinds, slow/normal/haste,
platform/shipyard/refinery, automatic/manual source policy, no command/Stop/Move/
resource admission, and admission offsets 0/7/24. It compares **9,972 post-exit
updater visits**, plus 66,096 repeated contained-work history visits (76,068
comparisons total). Shared histories repeat per command case. Raw animation,
logical/pixel positions, current/queued orders, live goals, cargo and oil bank/
stock agree. Idle stale goals are excluded. Executable/script hashes are pinned.
Audiovisual, selection, visibility and render callbacks are captured; the unit
sound byte is supplied. Each trace ends at command commit or 25 post-exit visits.
Parent loss during holds, repeated replacement, remembered source policy across
later interrupted trips, AI and full sessions remain outside the trace.

Two added source tests bring W2 to 173. Cases exercise 18 full-match hold
interruptions, malformed metadata and 20 complete navigation/hold save
checkpoints (six added held-save states). Twelve new actual-worker scenarios
cover both factions, platform/depot exits, Stop/Move, loaded Return and empty
Harvest. All 20 scoped native tools and the native/combat/campaign harness pass.

Configured server suite: **117 top-level / 406 tests and subtests**, all pass,
**663.699 seconds**; only the optional local-map corpus skips. All 11 source
packages pass (Arena/W1/W2 6/8/173), plus Go vet, three Python tests and the
Arena/helper build. The maintenance suite timeout is 900 seconds to accommodate
the expanded real-worker checks.

All six rooms were empty before local refresh; all eight endpoints returned
HTTP 200. Account/social/ladder checksums are unchanged. W2 simulation ID:
`3b1ef612578bd5c146055b1353240fd6d678fe4b3757e205e5153e5ab3b2d19a`. W1 remains
`82e1f23f8282df399834e702c15d20b2220eb94d78429ff8c3445ffd7ef7984a`.
Restart already-open clients for the new revision. Public deployment stays deferred.
Evidence: `analysis/oil-exit-full-go-summary.json`, `analysis/oil-exit-focused-go.jsonl`,
`analysis/oil-exit-all-oracles.log` and `analysis/oil-exit-local-refresh.json`.

## W2 initial queues and repeated tanker commands - 2026-11-13

004ef080 queues Stop without resetting the interpreter, including when another
order has been admitted but not yet committed. Arena previously reset the idle
script in that case. A shared tanker_queue_stop helper now retains its wait,
script position and pre-commit target until the checkpoint. Both the HUD and
authoritative worker use it. A later Move/resource command replaces queued Stop.
004d8690's human Move wait cap now applies to all supported tanker script waits,
including a blocked walking wait, rather than only the economic exit hold.
No new save fields are needed: save format remains 25; simulation revision is 41.

New native evidence:

- 1,728 initial/repeated queue cases / 19,176 updater visits. Both tankers,
  order 23/24, three modifiers, supplied idle waits 1/9/15, two none/Stop/Move/
  resource commands and second-command offsets 0/1/4 are compared. The original
  starts with admission, without forcing commit, and ends after the second
  command is processed and the queue commits. Script state, coordinates, logical
  occupancy, orders, targets, live goals and cargo agree. An idle-fidget timer of
  eight keeps random idle presentation out of this command fixture.
- 432 exit-hold replacement cases / 6,984 post-exit visits, plus 66,096 repeated
  contained-work history comparisons. Six ordered Stop/Move/resource pairs are
  issued at exit update zero then zero/seven, for both kinds, three modifiers,
  three parent roles and both return policies. Animation, position, orders,
  live goals, cargo, bank and stock agree through commit. Shared histories repeat
  per case and are not independent original contexts.

Executable and script hashes are pinned. Original queue/admission, interpreter,
updater, movement and planner routines run. Selection, vision, sound and render
callbacks are captured, and the per-unit sound byte is supplied. AI, full
selection lists, parent death, later-trip remembered-source policy, random idle
presentation and complete audiovisual sessions remain outside these comparisons.
Source memory after Stop/Move is still a distinct parity task; these comparisons
end at command commit rather than proving the next complete resource cycle.

Three new source tests bring W2 to 176. They exercise Stop before the first
commit, 18 two-command replacement sequences, and Move during a blocked walking
wait. Four added held/pending checkpoints bring the complete save matrix to 24.
Twelve new actual-worker cases submit six command batches for both factions and
verify the last command, wait three, no early motion and no accidental extraction.
All 21 scoped native tools, the additional replacement trace run, and the
native/combat/campaign harness pass.

Configured Go suite: **118 top-level / 419 tests and subtests**, all pass,
**715.141 seconds**, with only the optional local-map corpus skipped.
All 11 source packages pass (Arena/W1/W2 6/8/176), as do Go vet, three Python tests
and the Arena/helper build. All six rooms were empty before local refresh; all
eight endpoints return HTTP 200. Account/social/ladder hashes are unchanged.
W2 simulation ID: `6a78945c72434a8760d9a36f35c4882a5398602ff0de95845a997438046ae937`; W1 remains
`82e1f23f8282df399834e702c15d20b2220eb94d78429ff8c3445ffd7ef7984a`.
Restart already-open clients for the new revision. Public deployment stays deferred.
Evidence: `analysis/tanker-queue-full-go-summary.json`,
`analysis/tanker-queue-focused-go.jsonl`, `analysis/tanker-queue-all-oracles.log`
and `analysis/tanker-queue-local-refresh.json`.

## W2 oil source memory and target loss during exit holds - 2026-11-13

Original Stop/Move retain the remembered platform at +70 and the cargo flags.
Arena previously discarded the source while cancelling the active harvest job.
worker_harvest_cancel now retains the Oil source reference independently of job
activity. A later Return with a surviving remembered source and bit 8 resumes
collection after delivery. True manual loads without that source remain idle
after the depot cycle. Earlier Go cases called Stop-then-Return "manual" and
expected idle; those cases now explicitly test reissued automatic Return and
require the next source visit, as established by the original trace.

Oil commands already in arrival range now still queue and commit before entry.
The original exit callback's queued target survives a later death until commit;
validation/replacement then occurs at the following checkpoint. The hold code
previously discarded/reselected it early. The corrected path preserves that
chronology for lost depots (replacement or loaded idle) and lost platforms after
depot exit. Saves admit a valid pending held order whose target died. Internal
exit reissue also clears the sound byte, matching 004ef210. No new fields are
needed: save format remains 25; simulation revision is 42.

New native comparisons:

- 96 source-memory cases / 18,704 updater visits. Both tankers, three speed
  modifiers, shipyard/refinery, supplied automatic/manual loaded cargo, Stop/Move
  and Return gaps zero/four run through approach, entry, credit, 150-update work,
  exit, hold and resumed-source commit or manual idle. Raw script state, logical/
  pixel positions, hidden state, orders, current target, live goals, cargo, source
  pointer and oil bank agree. Source coordinates are supplied for stationary
  platforms. The next original extraction is outside this trace.
- 72 target-loss cases / 2,016 post-exit updates, plus 11,016 repeated contained
  histories (13,032 comparisons). Automatic platform/shipyard/refinery exits,
  both kinds, three modifiers and hold offsets 0/7/24 occur. The target's dead
  flag and owner-list removal are supplied while retaining its pointer/footprint.
  Depot replacement and no replacement, plus loss of the platform after depot
  exit, compare animation, logical/pixel positions, orders, goals, cargo, bank
  and stock through the replacement/idle decision. Death/rubble itself is excluded.

Executable/script hashes are pinned. Selection, vision, sound and render callbacks
are captured; the per-unit sound byte and idle-fidget timer eight are supplied.
Sources in the memory trace survive and remain nondepleting. AI, full death/list
callbacks, source death before reissued Return, contained-parent death, depletion,
random idle presentation and complete sessions remain outside the evidence.
Already-cancelled older saves that lost their source reference cannot reconstruct
it from cargo alone; no reference is inferred for those saves.

Three added source tests bring W2 to 179. Six added checkpoints bring the complete
navigation/hold/source-memory save matrix to 30. Four new actual-worker cases
complete interrupted delivery and another extraction at the remembered source.
Eight additional cases demolish the target depot during the hold, with and without
replacement and explicit Return reissue; focused checks assert death while the
hold is still active. Both factions occur. The prior 18 work/return/surrender
cases also pass with the corrected Return expectations.

The earlier tanker admission checker now requires queued admission even when its
separate arrival predicate succeeds. Its supplied-anchor route comparison remains
separate from the full-updater proof above. All 23 scoped native tools, the extra
replacement run and native/combat/campaign harness pass.

Full configured Go suite: **120 top-level / 433 tests and subtests**, all pass,
**923.917 seconds**; only the optional local-map corpus skips. All 11 source
packages pass (Arena/W1/W2 6/8/179), plus Go vet, three Python tests and app/helper
build. Focused death-during-hold assertions also pass. Maintenance timeout is now
1200 seconds for the expanded real-worker suite.

All six local rooms were empty before refresh. All eight endpoints return HTTP
200; account/social/ladder checksums are unchanged. W2 simulation ID:
`311091f9306dcb983da9afdb2db910a1f187188a23dbe09e6ee780c7ee109d9c`. W1 remains
`82e1f23f8282df399834e702c15d20b2220eb94d78429ff8c3445ffd7ef7984a`.
Restart already-open clients. Public deployment remains deferred.
Evidence: `analysis/oil-memory-full-go-summary.json`,
`analysis/oil-memory-focused-go.jsonl`, `analysis/oil-memory-death-focused-go.jsonl`,
`analysis/oil-memory-existing-focused-go.jsonl`, `analysis/oil-memory-all-oracles.log`
and `analysis/oil-memory-local-refresh.json`.

## W2 dead-source returns, depletion and contained-parent loss - 2026-11-15

Return Cargo now retains a remembered source even when that platform is already
dead. The original checks it on exit re-admission, keeping the exit-facing/goal
calculation but queuing Stop after target validation rejects it. Arena previously
discarded the reference before delivery. The automatic-return policy now follows
the actual cargo bit 8; resource entry clears bit 0x10 without fabricating bit 8.

The final oil reservation keeps its loaded cargo, destroys the exhausted platform,
and releases contained tankers for their next update. Empty depositors inside a
destroyed shipyard/refinery also release on the next update. Previously only the
platform case shortened its timer. The one-update release is retained in saves and
snapshots taken during the death update. Final loads deliver once and stay idle;
earlier loads retain their return policy. Exhausted platforms use the existing
structure retirement path, clearing selection and bookkeeping. Busy-frame handling
also follows exit ordering when two tankers are released together.

New native evidence: 96 dead-source Stop/Move/Return cases / 18,704 updater visits,
plus 84 final-reservation/contained-parent-loss cases / 3,930 visits. Both tanker
kinds and slow/normal/haste occur. Lifecycle cases use supplied arrival with stock
one/two, or original 004ee6a0 parent destruction after zero/75 hidden updates, for
platform, shipyard and refinery. The original release loop executes; final entity
retirement is captured as a dead flag. Source-loss cases supply a dead remembered
platform while retaining its pointer/footprint, and run delivery through final idle.
Executable/script hashes are pinned. Raw animation, logical/pixel positions,
cargo, hidden/retired state, orders, live goals, bank, stock and observable parent
frame agree within each checker's scope. Dead-parent occupancy counters are not
serialized or compared after retirement; they no longer drive an alive parent.

Vision, sound, selection, retirement and render callbacks are captured; source-loss
cases supply the upstream sound byte and idle-fidget timer eight. Full retirement/
rubble/oil-patch/owner-list callbacks and audiovisual sessions are outside the
native emulation. Multi-source switching with a prior remembered pointer at the
last reservation, larger simultaneous queues, AI job choice and full death/list
interactions remain open. This pass does not establish complete game parity. The new
[PARITY_ACCEPTANCE.md](PARITY_ACCEPTANCE.md) indexes both games' command entry
points and remaining cross-command/session acceptance.

Five new source tests bring W2 to 184. Eight added full-save checkpoints bring the
navigation/hold/resource matrix to 38, covering dead-source Return, last-load
containment, a released empty depositor and final-load delivery. A two-tanker
source test checks that exhaustion releases both ships without overlapping exits.
Authored depot fixtures now supply bit 8 for resumable cargo rather than relying
on production entry to invent it; the old native traces independently distinguish
manual and automatic cargo.

Eight actual-worker cases for both factions cover all 25 loads from a minimum-size
platform (25 credits exactly once, final return flag clear and idle after delivery),
source loss before Return, and platform/depot demolition during contained work.
Contained release is checked at exactly one update after death, with tanker HP and
bank preserved. Existing prior native tools and source tests also pass.

Full configured Go suite: **121 top-level / 442 tests and subtests**, all pass,
**948.650 seconds**; only the optional local-map corpus skips. All 11 source
packages pass (Arena/W1/W2 6/8/184), plus Go vet, three Python streaming tests,
24 scoped native tools with additional trace runs, the native/combat/campaign
harness and the app/helper build. The configured Go run precedes the final
legacy-cargo policy normalization; the final build is checked separately with
the source/native suites and all eight new worker scenarios. Simulation revision is 43; save remains 25.

All six local rooms were empty before refresh; all eight endpoints return HTTP
200. Account/social/ladder checksums are unchanged. W2 simulation ID:
`2239ed15af86798a80d9d69b81355570210eaec4fc5dd2daa2a30b436176b937`; W1 remains
`82e1f23f8282df399834e702c15d20b2220eb94d78429ff8c3445ffd7ef7984a`.
Restart open clients. Public deployment remains deferred.
Evidence: `analysis/oil-life-full-go-summary.json`, `analysis/oil-life-focused-go.jsonl`,
`analysis/oil-life-all-oracles.log` and `analysis/oil-life-local-refresh.json`.

## W2 lumber claims, checkpoint work and ordered retargeting — 2026-11-15

New lumber jobs now use the recovered order-23 coordinate path, tree-region
claim and script checkpoints. The first work checkpoint claims REGM `fffe` as
`fffc`, remembers the tree and chooses a chopping sound. Fifty subsequent work
checkpoints advance the counter; the following checkpoint mutates the original
terrain patch, retains loaded lumber and commits the selected depot or stays
idle without a depot. This replaces the old fifty-simulation-tick timer for new
jobs. An interrupted/dead worker releases its claim. Failed/contested tree work
uses the original ordered perimeter search (sizes 3 through 13), restricted by
ground-region contact and a free adjacent ground cell. Depot exits preserve the
queued remembered-tree coordinate instead of selecting a fresh tree at the depot.
Adjacent manual/automatic returns still commit their resource order before entry.

Native evidence: 512 original searches and 48 arrived chopping sequences /
68,688 updater visits, across both workers, all four terrain sets, three speed
modifiers and depot/no-depot cases. Raw motion/script state, work counter, cargo,
committed order/goal, pending-order sentinel, selected sound/C-rand state, claim
region and final native terrain/SQM/REGM agree. Executable, script and table
hashes are pinned. Vision, playback and render callbacks are captured; approach
arrival is supplied and aggressor/AI are absent. This does not establish original
ground movement/interruption scheduling, contested multi-worker sessions, the
full shared presentation-random stream or audio mixer equivalence.

Eight new source tests bring W2 to 192. Three full-save checkpoints at initial,
intermediate and late work preserve claim/counter/sound/RNG and continue without
restarting the job (41 resource/navigation/hold save checkpoints in total).
Source checks also cover Stop/death release, competing claims, absent depots,
manual Return, remembered-tree exits, owner/observer privacy and rejecting
malformed claim snapshots before changing the match. Eight actual-worker cases
cover claim/Stop/reissue and repeated delivery for both factions on all four
terrain sets. The existing demolition/harvest integration now permits the
original checkpoint-based work duration.

Simulation revision is 44; save format is 26. Saves from before this version
retain their legacy lumber representation until a new harvest order is issued.
Pre-26 saves initialize the added presentation RNG to one. Claim state is
validated and is hidden from opposing player views. Original installed content,
trace captures and generated binaries remain outside Git.

Evidence: `analysis/lumber-final-oracle.log`, `analysis/lumber-final-source.log`,
`analysis/lumber-worker.log`, `analysis/lumber-audit.log`. Full configured Go suite: **122 top-level / 451 tests and subtests** in
**950.189s**, all pass; only the optional local-map corpus skips. This run
uses the built lumber engine before the final save-validator allowance for a
return-only job without a remembered tree. That validator-only change passes
the 192-test source suite; the final rebuild also passes the eight lumber worker
scenarios. All 11 source packages, type check, vet, three Python tests, 25 scoped
native tools with extra trace runs and the native/combat/campaign harness pass.
The first aggregate native run hit a compiler output-file collision on its
last checker; that checker passes separately with a unique output filename.

All six rooms were empty before refreshing local services. All eight endpoints
return HTTP 200; account/social/ladder hashes are unchanged. W2 ID:
`9b7c491b3969093743aa5d09d46202d00bd346525407bbc603d701b4d18320f5`; W1 remains
`82e1f23f8282df399834e702c15d20b2220eb94d78429ff8c3445ffd7ef7984a`.
Restart open clients. Public deployment remains deferred.
Additional evidence: `analysis/lumber-full-go-summary.json`,
`analysis/lumber-final-worker.jsonl`, `analysis/lumber-all-oracles.log`,
`analysis/lumber-final-oracle.log`, `analysis/lumber-local-refresh.json`.
Repair/noncombat follow, ground reservation/order timing, broader resource/death/AI interactions and
full mission/audiovisual acceptance remain open.

## W2 repair work checkpoints and queued Stop — 2026-11-15

New repair jobs now use order 27 target caches and script work checkpoints.
The old integration applied four HP every simulation update. The recovered
handler 004be220 applies four HP only when visited by the animation interpreter;
the captured normal-speed worker script visits it every 25 updates. Slow/haste
modify script waits. One gold and one lumber are charged every second successful
callback, with credit retained on the building and shared between workers.
Completion, resource failure and target death/full-health resolve at a work
checkpoint. Stop queues until the next checkpoint and prevents another heal.
The target is faced using its sprite centre. Loaded cargo survives repair/Stop.

The original comparison covers 864 arrived repair sequences / 37,368 updates:
both factions; town hall, lumber mill and shipyard; slow/normal/haste; initial
target credit zero/one; empty/gold-loaded/lumber-loaded workers; completion,
missing/exhausted resources, target death/full-health, bank loss and explicit
Stop. Raw motion/script state, facing, supplied sound, HP/credit, banks, cargo,
current order and queued-order sentinel agree. Executable, script and unitdata
hashes are pinned. Arrival and worker sound byte 57 are supplied. Vision,
playback, rendering and warning UI/localization are captured; aggressor/AI,
upstream sound selection, mixer behavior and ground approach/reservation/order
scheduling are excluded. This is arrived work/Stop evidence, not complete repair
or original-session parity.

Eight source tests bring W2 to 200. Three full-save checkpoints bring the
resource/navigation/hold matrix to 44: repair approach, active work with shared
credit and a queued Stop. Restored jobs continue without extra healing or cost.
Source checks also cover terminal route failure, target/resource loss, shared
credit, death cleanup before a paused save and legacy saved-job compatibility.
Six actual-worker cases cover both factions' two-worker full repair/cost,
25-update Stop without another heal followed by restart, and one-gold/one-lumber
exhaustion producing exactly eight HP with both workers returning idle.

Simulation revision is 45; save format is 27. Pre-27 saved repair jobs keep the
previous integration until the player issues a new repair command. New repair
phase/queued Stop and the building's existing repair credit are saved and
validated. Original content and captured traces remain outside Git.

Evidence: `analysis/repair-oracle.log`, `analysis/repair-source.log`,
`analysis/repair-worker.log`. Full configured Go suite: **123 top-level / 458 tests and subtests**,
all pass in **886.717s**; only the optional local-map corpus skips. All 11
source packages (Arena/W1/W2 6/8/200), type check, vet, three Python streaming
tests, 26 scoped native tools with extra trace runs and the native/combat/campaign
harness pass. The app/helper build and all six new worker scenarios pass on
the same production source used by the full suite.

All six rooms were empty before local-service refresh. All eight endpoints
return HTTP 200 and account/social/ladder checksums are unchanged. W2 ID:
`d20b7bbbc9d443787b31057f01e346d971ee2150617b55358a76ed25a7438151`; W1 remains
`82e1f23f8282df399834e702c15d20b2220eb94d78429ff8c3445ffd7ef7984a`.
Restart open clients. Public deployment remains deferred.
Additional evidence: `analysis/repair-full-go-summary.json`,
`analysis/repair-all-oracles.log`, `analysis/repair-audit.log`,
`analysis/repair-local-refresh.json`. Noncombat follow, ground reservations/queued order
replacement timing, remembered resource sources across repair replacements,
interacting resource/death/AI behavior and complete
mission/audiovisual acceptance remain open.

A separate eight-case ground-movement research pilot covers Footman/Grunt and
Peasant/Peon moving from (8,8) to (20,14), with/without Stop at the first reserved
step. Original logical occupancy moves to (9,9) on visit three while the sprite
still occupies the old pixel position. Stop finishes at that reserved tile on
visit 19; an uninterrupted route ends on visit 195. This is unported research,
excluded from the acceptance totals. Ground reservations and walking-checkpoint
command handling remain an implementation gap. The ignored prototype/trace are
`analysis/ground-reservation-pilot.py` and `analysis/ground-reservation-pilot.json`.

## W2 selection sounds and campaign speed under slow rendering — 2026-11-15

Offline selection used the command-acknowledgement callbacks (008c36c8) and
suppressed repeated selections of the same unit; online selection and group
recall did not request voices. Normal selection now uses original What callbacks
at 008c3828 for clicks, re-clicks, boxes and control-group recall. Owned buildings,
unfinished construction and neutral mines use their original selection IDs.
Foreign-player voices and observer selection are filtered. A dedicated voice
track replaces the prior voice when a new selection/order response is played;
combat/resource effects keep their own playback path. Audio owns a balanced
SDL audio reference and its persistent content path.

The speed problem was reproduced: a 100 ms rendering stall limited 7/7 to
133 simulation updates in 5.075 seconds because the client always rendered
after at most three updates. It now processes overdue three-update chunks
before rendering, with bounded skipped presentations and input pumping between
chunks. Minimap texture refresh runs once per presentation, and frame pacing
no longer adds ten milliseconds after an already-paced present. The native
speed table and one interpreter visit per simulation update remain unchanged.
The same stall probe advances 246 updates in 5.018 seconds. A flat-map Footman
test records 250 updates and 384 moved pixels at 7/7, 84 updates and 166 pixels
at 1/7, and 250 updates/384 pixels at 7/7 with the slow renderer. This verifies
that the selected speed drives movement in the recorded client runs.

Default Windows builds now use `-o:speed`; `build-arena.ps1 -Debug` retains the
unoptimized option and `-Release` remains supported. The optimized merged app
and helper build pass. All 11 source packages pass (Arena/W1/W2 6/8/204), plus
the native/combat/campaign harness and three Python streaming tests. Selection
checks match 14,848 original callback/RNG cases and 468 building/ownership
states, decode 198 bank/sample combinations and start the selection track.
The final optimized binary passes focused ranked-worker checks in both games,
and all W2 lumber and repair integration scenarios. The full 458-case backend
suite is the preceding repair pass, not a rerun after this client-only change.

These changes do not establish complete audio/movement parity. Annoyed-click
history and special critter sequences, all original channel/spatial behavior,
burning-building integration, ground reservations and broader queued replacement
timing remain open. Simulation revision stays 45 and save format 27; no server
protocol/rule change or local-service reset was needed. Restart the client.
Evidence: `analysis/selection-audio-check.log`,
`analysis/selection-speed-source-all.log`, `analysis/selection-speed-worker.jsonl`,
`analysis/war2-stall-before.log`, `analysis/war2-stall-after.log`,
`analysis/client-move-fast.log`, `analysis/client-move-slow.log`,
`analysis/client-move-stalled.log`, `analysis/selection-speed-build.log`.
