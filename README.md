# Warcraft Arena

Warcraft Arena is a work in progress shared to help the Warcraft I and Warcraft II
communities. This private source snapshot is available to collaborators for
review, testing, and contributions.

An Odin/SDL3 recreation of Warcraft I and Warcraft II, with one shared launcher,
two game engines, integrated map editors, and Go multiplayer/account services.
Select either game or its editor in `Warcraft Arena.exe`; the engines run in the
same application window. Players supply compatible installed game content.

**Current status: substantial implementation, incomplete original-game parity,
and unfinished merged-product deployment.** Read [PROJECT_STATUS.md](PROJECT_STATUS.md)
for the **2026-11-25 progress snapshot**, feature/parity matrix and next priorities,
and [AUDIT.md](AUDIT.md) for current finding dispositions and historical checks.
No completion percentage is assigned.

Latest full backend validation (**2026-11-25**): 124 top-level Go tests passed,
comprising 465 passing tests/subtests; two optional integrations skipped
(local map corpus and social fixtures). The latest Arena/W1/W2 source tests pass
6/8/245, alongside the Arena build. The other Odin test packages and Go vet
passed in the preceding 2026-11-17 run.
These are scoped checks, not proof of complete original-game parity.

W2 now displays installed resource icons and authoritative food totals. New
training commands use the original food gate in offline, server and AI play:
queued units do not reserve food, and accepted units can finish above capacity.
The original comparison covers 9,680 admission cases and eight supplied
completion/refund sequences; four real-worker cases cover both factions.
W2's AI now uses the original food-margin calculation to select Farms and Pig
Farms. Worker selection, building placement and broader AI strategy remain
provisional. Training and research now advance on recovered building animation
checkpoints and complete on the visit after reaching full progress. Comparisons
against 400 original starts cover 25,600 dispatcher updates, including shortened
completion cases, with supplied idle phases and stubbed callbacks. The training exit search also
matched the original allocation coordinates or blocked result on 420 supplied
maps. W2 uses simulation revision 51 and save format 29. Explicit ground Move
reserves its destination tile before sprite movement. Production resolves
in entity update order.
Further lifecycle and scheduler interactions remain open. See the latest section
in [PROJECT_STATUS.md](PROJECT_STATUS.md).

W2 selection now uses the original What voice table rather than command
acknowledgements, including repeated clicks, groups and online selection. A slow
renderer no longer limits campaign simulation to three updates per displayed
frame: the client catches up in bounded chunks before rendering. The 7/7 setting
retains its native 50 Hz schedule. Default Windows builds are now optimized.

New W2 repair jobs now use native target routes and animation work checkpoints,
with queued Stop and shared building repair credit. 864 arrived sequences /
37,368 original updates agree; six worker cases cover both factions' full repair,
exact normal-speed Stop and two-worker resource exhaustion. Ground scheduling,
other replacements and aggressor/AI interactions remain open. See the latest
repair section in [PROJECT_STATUS.md](PROJECT_STATUS.md).

New W2 lumber jobs now use original ordered tree searches, region claims,
animation-checkpoint work and chopping sound selection. 512 native searches and
48 arrived chopping sequences (68,688 updates) agree; eight worker scenarios cover
Stop/reissue and repeated delivery. Ground movement/interruption timing remains
open. See the latest lumber section in [PROJECT_STATUS.md](PROJECT_STATUS.md).

Recent W2 work connects major combat orders, demolition, connected terrain walls
and six-passenger transports with cargo controls, saves and authoritative play.
Native destination selection, shoreline departure and blocked-step rules are now
connected for transports, with the native 20-entry point-route planner replacing A*.
Player ground Move, attack-move and Patrol use recovered clipping, 20-direction caches,
refills and initialized relationship-table rules on maps with complete native
region data. Attack-move retains its original clicked goal across combat and
clips it again when reissued. Ground targeted attacks now use native target goals,
footprint-aware caches and visibility validation. Patrol records actual arrival
positions as return endpoints and retains its remembered leg across combat.
Resource delivery uses traced depot eligibility, footprint distance and refinery
region scans. Ground gold source and gold/lumber depot approaches use native
target caches and arrival rules. Gold miners take a traced visible entry step,
release occupancy before hiding
and reserve gold at the second checkpoint. They retain army membership during
contained work and return through traced exit rules. Ground gold/lumber depot
entry now credits at its second checkpoint, hides the worker for 150 updates
and uses the recovered exit geometry and 25-update hold. Oil tankers now hide
at their first entry callback, work for 150 updates inside platforms/delivery
buildings and exit onto even water tiles with the same hold. Manual Return Cargo,
remappable tanker H/G controls and online platform right-click orders are connected.
Tanker resource approaches from legal even anchors now use native target goals,
20-direction caches, two-tile steps and the original two-tile arrival range.
Manual and automatic oil delivery now reselect a depot when their target is
removed, retaining cargo and source-return policy; no eligible depot leaves a
loaded idle tanker. Exit-hold Stop/resource commands retain the script delay;
Move caps the remainder at ten updates. Initial Stop and repeated command
batches now queue through the interpreter rather than resetting it. Stop/Move
retain a surviving oil source for later Return, and exit-hold target loss is
handled after the original queued-order commit. Dead-source returns, final oil
loads and release from destroyed platforms/depots have new native comparisons. Tankers reserve their even logical destination before
the sprite moves and commit walking Stop/Move/resource changes at native script
checkpoints. Saves and multiplayer snapshots retain logical and visible positions
separately; enemy snapshots omit queued-order details.
Other approaches and full harvesting lifecycles remain partial.
Timber/repair/noncombat follow, other non-ground orders, approach handoffs,
reservation/order timing outside traced tanker navigation, exit-hold interruptions,
complete death lifecycles, campaign rescue behavior and full
visual/audio acceptance remain incomplete. Local multiplayer
is implemented for both games; multi-machine/WAN acceptance, automatic match
allocation, tournament game/result/replay binding and public operations remain.
Public deployment is deferred; current development and testing remain local.

## Build on Windows

The development build needs Odin, Go and the SDL3/image/mixer/ttf runtime libraries.
Scripts use `C:/odin/odin.exe` by default; set `ODIN` to another compiler path.

```powershell
# Shared Arena application; -BuildGames also builds the old W1 entry.
.\build-arena.ps1 -BuildGames

# Console services and desktop helper; also rebuilds standalone W1.
.\build-servers.ps1

& '.\Warcraft Arena.exe'
```

`build-arena.ps1` builds an optimized client by default; `-Release` remains
supported. Use `-Debug` for an unoptimized development build.
`build-arena.sh` describes a native Unix build; full
Linux/macOS client/runtime/packaging acceptance is not established.

`build.ps1` builds only `war1arena.exe`. `package.ps1` builds and packages the
merged `Warcraft Arena.exe`, both engines/editors, SDL DLLs, the network helper,
FFmpeg, rank/medal assets and an offline W2 preparation runtime. Build-time staging
uses Python and verified pinned downloads; deployed players do not install Python.
The package excludes original content and generated game graphics.

## Game content and first run

Warcraft I supports the embedded `remastered-content-v3` compatibility profile.
Classic-only installations are unsupported. Graphical startup scans compatible
registered/common installations and offers Scan/Browse/Exit when needed. Its saved
selection is under the SDL `wcarena/War1Arena` user-data directory. Change it with
**Options > Default Game Installation > Change Installation Folder** or:

```powershell
.\war1arena.exe --select-install
.\war1arena.exe --check-install --data-dir 'D:/Games/Warcraft I Remastered'
```

`--data-dir` overrides `WAR1ARENA_DATA` and the saved selection. Headless W1 workers
use explicit/environment content paths without opening the picker. Fingerprints
establish content compatibility, not purchase ownership. See
[content/README.md](content/README.md) and [SOURCE-PROVENANCE.md](SOURCE-PROVENANCE.md).

Warcraft II first use offers Scan/Choose Folder, displays the located installation
and prepares metadata/atlases in a user-local cache. Escape cancels preparation;
a retry acquires a fresh lock. Its saved location is under
`wcarena/Warcraft Arena/war2-installation.json`. Existing `arena.json` runtimes and
the adjacent development checkout remain supported. See [arena/README.md](arena/README.md).
Packaged discovery, preparation/cancellation/retry and entry to the W2 intro/title
menu have been checked on this Windows machine; independent fresh-machine and
Linux/macOS packaging acceptance remain open.

Campaign media uses the bundled FFmpeg decoder and user-local caches/streaming.
Source builds can stage it with `media/install_decoder.py`; deployed users do
not need Python. Original game artwork/audio/data and local secrets stay outside
Git and engine-only packages. The source contains recovered tables and behavior;
its provenance review remains open.

## Arena and multiplayer

Without an explicit `WRA_AUTH_URL`, the development launcher starts/reuses local
loopback services. **Play Demo** creates/restores a local name-based test profile.
Those persistent local profiles and ratings are not public accounts or a public
ladder. [LOCAL_SERVER.md](LOCAL_SERVER.md) documents ports, storage and stopping it.

Both game menus offer **Server**, **Direct Connect**, and **Local LAN**. They use
the same authoritative HTTP/TCP gateway and game-specific Odin worker. LAN uses
UDP discovery. The legacy W1 TCP lockstep code is a separate comparison path.
Shared features include eight player seats, teams/readiness, casual observers,
ranked queues/parties, reconnect grace, authored-map downloads and shareable replays.
The W2 input adapter and original gameplay still have the gaps listed in the status
matrix; supporting a gateway operation does not imply every client control exists.

For public services, explicitly configure `WRA_AUTH_URL` and `WRA_SERVER_URL`.
Proposed origins are `https://auth.wcarena.com` and `https://us-east.wcarena.com`.
Their live deployment/OAuth status was not verified by this audit. Google/Discord
sign-in happens in the browser; remembered-device sessions and platform credential
stores are implemented. See [server/README.md](server/README.md).

Each gateway hosts one match at a time. Leaving surrenders that player's forces;
other players continue. Disconnected seats have a 45-second recovery window.
Dedicated-service capacity allocation, WAN/load acceptance and operational release
work remain. Clients, helper, gateway and worker must use matching versions and
content/simulation identities.

## Features and controls

- Shared launcher: chat channels, profiles/friends/ignore/moderation, game-separated
  top-ten leaderboards, ranked records/map ratings, replay history and tournaments.
- Tournament page: Back to Arena/X, creation/roster dropdowns, check-in, bracket and
  staff controls. Tournament game provisioning/results are not automated.
- Per-game editors: **Open Map Editor** below each game, or select a game and press
  **M**. W1 uses `.wcamap`; W2 supports `.wcamap` and native `.pud`.
- User maps live in per-game **My Maps** libraries; casual hosts can publish them
  and peers download audited copies automatically. Maps use installed graphics.
- Both games have editable Original/QWERTY command bindings under **Options > Edit
  Hotkeys**. W1: F5 graphics, F8 music. W2: F5 graphics (F9 alias), F8 markers, F11 save, F12 load.
  Escape/F10 opens the game menu after cancelling targeting where applicable.
- Warcraft II's **Save Game** menu creates named `.w2save` files in
  `Saves/Warcraft II` under its configured runtime. **Load** on the title screen
  and **Load Game** in a mission use the same library; F11 keeps its quicksave.
- Replays use `.wca1`/`.wca2`, with pause, speed, step and seek controls. Current
  replays contain snapshots and require compatible local map/game content.

## Documentation

| Topic | Document |
|---|---|
| Current implementation, parity and priorities | [PROJECT_STATUS.md](PROJECT_STATUS.md) |
| Audit results, failures, reproduction and coverage | [AUDIT.md](AUDIT.md) |
| Launcher/runtime configuration | [arena/README.md](arena/README.md) |
| Services and browser sign-in | [server/README.md](server/README.md) |
| Multiplayer architecture / lobbies / original comparison notes | [Architecture](MULTIPLAYER_ARCHITECTURE.md), [lobbies](MULTIPLAYER_LOBBIES.md), [parity](MULTIPLAYER_PARITY.md) |
| Ranked / social / tournaments / replays | [Ranked](RANKED_LADDER.md), [social](SOCIAL_HUB.md), [tournaments](TOURNAMENTS.md), [replays](REPLAYS.md) |
| Maps/editor / PUD compatibility / security | [Editor](MAP_EDITOR.md), [formats](MAP_COMPATIBILITY.md), [auditing](MAP_SECURITY.md) |
| Local development service / hotkeys / UI reconstruction | [Local server](LOCAL_SERVER.md), [hotkeys](HOTKEYS.md), [UI](UI_PARITY.md) |
| Content compatibility and source provenance | [Content](content/README.md), [provenance](SOURCE-PROVENANCE.md) |

Earlier long-form implementation notes are preserved in the
[archived README](docs/history/README_BEFORE_2026-11-05_AUDIT.md). They are historical
records, not a substitute for the current audit or full original-game verification.
