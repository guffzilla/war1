# Warcraft Arena

Current assessment: **2026-11-05**. See [project status](../PROJECT_STATUS.md) and [audit results](../AUDIT.md) for implementation status, current failures and verification limits. Dated sections below retain their original scope.

One Odin application containing the Arena selection screen and both game
engines. Build `./build-arena.ps1`, then open `Warcraft Arena.exe` or the
Warcraft Arena desktop shortcut. `-Release` enables the slower optimized build;
the default builds without optimization. `-BuildGames` also rebuilds the
standalone Warcraft I compatibility entry used by existing development tools.

## Source layout

| Directory | Responsibility |
|---|---|
| `arena/` | Selection screen, shared account UI, game lifecycle |
| `games/warcraft1/` | Warcraft I engine, moved from the repository root |
| `games/warcraft2/` | Warcraft II engine, imported from the adjacent project |
| `server/` | Shared account helper, authentication and Warcraft I gateway |
| `maintenance/arena_state/` | Odin AST tool generating module state resets |

The separate `../war2arena` checkout was left intact. Future merged-engine
changes belong in `games/warcraft2/`. `IMPORT.json` records the revision and
actual source-file hashes imported, including working changes. No original
game assets, generated atlases, analysis database or executable was imported.

## Game switching

Click a game, or use Left/Right and Enter. Both engines are linked and called
directly; Arena does not start a game-client subprocess. Arena owns one native
window and passes it to either game. The selector releases its renderer/fonts
before entry; the game releases its own renderer/assets before returning.
The window remains alive throughout, with its title, fullscreen state, size
and mouse capture restored for the Arena screen. Separate game render loops
remain, but they now render into the same application window.

Each module restores its captured initial globals on entry. Build scripts
regenerate this capture using the Odin parser, including mutable table values.
Game allocations use a tracking allocator; allocations remaining after the
engine's normal resource/thread cleanup are reclaimed when it returns. Current
source defaults contain no heap-backed global initializer requiring deep copy.
Any future such initializer needs explicit lifecycle ownership.

Warcraft II's mission-to-title transition now unwinds its session and reopens
the frontend inside the same process. Normal startup errors return to Arena
instead of calling `os.exit`. Warcraft I's LAN helper can launch this same
application with `--server-worker`, without entering the selection screen.

Networking/account services and FFmpeg are still helper processes. One game
application does not mean a self-contained single-file distribution: SDL DLLs,
the helper and decoder remain runtime dependencies.

## Runtime folders and content

Warcraft I uses its installation selector and saved content location. Warcraft II
now scans registered/common installations or accepts its installation/x86/Data
folder, confirms the path and prepares local graphics/rules with the bundled
offline runtime. Preparation runs in a helper with an OS-held writer lock, staged
output, a visible elapsed-time screen and Escape cancellation. The saved location
is `wcarena/Warcraft Arena/war2-installation.json`; its `Runtime/warcraft2` cache
also holds settings/progress/saves. `WRA_WAR2_CONFIG` selects a separate settings
file/cache for isolated profiles. In development the existing adjacent
`../war2arena` runtime remains a fallback. Explicit arena.json settings override
the saved default. No original game content is copied by building Arena.

Optional `arena.json` beside the application:

```json
{
  "warcraft2": {
    "working_directory": "D:/Games/WarcraftArenaRuntime/warcraft2",
    "arguments": ["--data-dir", "D:/Games/Warcraft II Remastered/x86/Data"]
  }
}
```

Runtime folders are relative to Arena unless absolute. Old `executable` config
fields are accepted only to derive a runtime directory; that executable is not
launched. `package.ps1` includes the required preparation code and isolated
Python/Pillow/pefile runtime; players need no system Python. Both engines use
`ffmpeg.exe` beside Arena for movie decoding.

## Accounts and platforms

The footer offers Google/Discord browser sign-in, player-name setup and sign-out.
The account helper stays alive across game entries, including session-only login
when secure storage is unavailable. Warcraft I can reuse a remembered account;
Warcraft II has an authoritative lobby, observer and snapshot client. Both games
have server-committed ranked results, rating animations, map-specific ladders and
replay history downloads. Those extensions do not establish original-game parity. See
[multiplayer lobby details](../MULTIPLAYER_LOBBIES.md) for the remaining limits.
Sign-in remains optional for opening either game.

The shared transport now routes and validates explicit game identities. See
[multiplayer architecture](../MULTIPLAYER_ARCHITECTURE.md) for the common
Server/Direct Connect/LAN plan and original Warcraft II routine observations.

Without an explicit `WRA_AUTH_URL`, the launcher starts/reuses the loopback
[local development services](../LOCAL_SERVER.md). To target hosted services, set
`WRA_AUTH_URL` and `WRA_SERVER_URL`; the proposed public Auth origin is
`https://auth.wcarena.com`. Live DNS, HTTPS and provider configuration were not
verified by the audit. See [server/README.md](../server/README.md)
for secure storage and session lifetimes. Ship its third-party notices with
the helper.

The account helper cross-compiles for Linux/macOS. `build-arena.sh` describes
the native build with Go, Odin and SDL development libraries. Full merged-game
portability, native packaging/signing and installation dialogs remain unfinished.

## Current evidence

The Arena screen also provides integrated Odin map-editor entry points for
both games. See [MAP_EDITOR.md](../MAP_EDITOR.md) for controls, the game-specific
Arena map format, play entry points and outstanding original-editor features.

The merged source type-checks and both actual headless engines pass the configured
ranked/network/map/replay integration checks. The local Arena and engine unit
suites also pass. This does not establish full desktop gameplay or original parity.
The formerly failing W1 self-check, full dispatcher matrix and two opt-in local
restart checks now pass. Merged packaging and a clean per-user W2 preparation,
cancellation/retry and intro/title entry have been checked locally. Independent
fresh-machine acceptance, repeated engine/editor switching and resource-leak
checks remain required. See AUDIT.md for exact limits.

Existing Windows crash dumps identified a temporary-buffer deallocation through
the tracked game heap during Warcraft I music startup. The buffer is now freed
through its allocating temporary allocator. Startup stdout/stderr is appended to
`arena-startup.log` beside the application, and normal Warcraft I startup errors
are returned to the Arena screen. Loading text is presented before game startup.

Warcraft II movie playback now buffers one decoded frame on a reader thread,
paces video from its first presentation, and starts audio only after that first
frame is shown. Left-click anywhere or Escape skips the movie, including while
waiting for the decoder. The soundtrack streams rather than predecoding the
entire WAV before playback. These changes compile; live audiovisual timing and
skip behavior have not been verified in a new gameplay session.

## Tournament screen

The shared tournament page has a fixed Back to Arena footer, a top-right close
button, and Escape navigation. Game, team size, bracket format and organizer
roster selection use dropdowns. Use Tab to move through creation settings, arrows
to browse an open dropdown, Enter to choose, and Escape to dismiss it. Clicking
outside an open dropdown dismisses it without activating the underlying control.
The page uses Arena-owned stone and bronze ornament with serif typography.
Event, roster and match lists paginate independently, with long names fitted to
their columns. Tournament creation and selected-match moderation have separate
panels; navigation stays available while account requests are pending.
