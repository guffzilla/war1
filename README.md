# Warcraft Arena

Warcraft Arena contains the Warcraft I Odin client, map editor, and multiplayer services.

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
`Warcraft Arena.exe`, the Warcraft I engine and editor, SDL DLLs, the network helper,
FFmpeg, and rank and medal assets.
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

The game menu offers **Server**, **Direct Connect**, and **Local LAN**. They use
the authoritative HTTP/TCP gateway and Warcraft I Odin worker. LAN uses
UDP discovery. The legacy W1 TCP lockstep code is a separate comparison path.
Shared features include eight player seats, teams/readiness, casual observers,
ranked queues/parties, reconnect grace, authored-map downloads and shareable replays.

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

- Arena launcher: chat channels, profiles/friends/ignore/moderation,
  top-ten leaderboards, ranked records/map ratings, replay history and tournaments.
- Tournament page: Back to Arena/X, creation/roster dropdowns, check-in, bracket and
  staff controls. Tournament game provisioning/results are not automated.
- Select **Open Warcraft I Map Editor** or press **M**. Custom maps use `.wcamap`.
- User maps live in the **My Maps** library; casual hosts can publish them
  and peers download audited copies automatically. Maps use installed graphics.
- Warcraft I has editable Original/QWERTY command bindings under **Options > Edit
  Hotkeys**. F5 switches graphics and F8 toggles music.
  Escape/F10 opens the game menu after cancelling targeting where applicable.
- Replays use `.wca1`, with pause, speed, step and seek controls. Current
  replays contain snapshots and require compatible local map/game content.

## Sharing the source

Keep commits to source, documentation, configuration examples and reviewed
project artwork. Each developer provides their compatible game installation.
Keep installed data, extracted assets, local traces, service credentials,
account databases and generated packages outside Git. Use
`server/oauth.example.json` as the configuration template.

Run `.\maintenance\check.ps1` before sharing changes. For an inventory of
tracked and pending source, run `python maintenance/inventory_source.py`.
The report goes to the ignored `dist/` folder.

The repository contains reverse-engineered material and has no project-wide
license. Review the provenance and distribution status before making the
repository or a build public. See [SOURCE-PROVENANCE.md](SOURCE-PROVENANCE.md).

## Documentation

| Topic | Document |
|---|---|
| Current implementation, parity and priorities | [PROJECT_STATUS.md](PROJECT_STATUS.md) |
| Audit results, failures, reproduction and coverage | [AUDIT.md](AUDIT.md) |
| Launcher/runtime configuration | [arena/README.md](arena/README.md) |
| Services and browser sign-in | [server/README.md](server/README.md) |
| Multiplayer architecture / lobbies / original comparison notes | [Architecture](MULTIPLAYER_ARCHITECTURE.md), [lobbies](MULTIPLAYER_LOBBIES.md), [parity](MULTIPLAYER_PARITY.md) |
| Ranked / social / tournaments / replays | [Ranked](RANKED_LADDER.md), [social](SOCIAL_HUB.md), [tournaments](TOURNAMENTS.md), [replays](REPLAYS.md) |
| Maps/editor / security | [Editor](MAP_EDITOR.md), [auditing](MAP_SECURITY.md) |
| Local development service / hotkeys / UI reconstruction | [Local server](LOCAL_SERVER.md), [hotkeys](HOTKEYS.md), [UI](UI_PARITY.md) |
| Content compatibility and source provenance | [Content](content/README.md), [provenance](SOURCE-PROVENANCE.md) |
