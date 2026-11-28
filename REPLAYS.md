# Warcraft Arena replays

Current assessment: **2026-11-05**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for implementation status, current failures and verification limits. Dated sections below retain their original scope.

| Game | Shareable extension |
|---|---|
| Warcraft I | `.wca1` |
| Warcraft II | `.wca2` |

## Record, play and share

Multiplayer gateways record full-map observer snapshots automatically, including
locally hosted LAN games. Finalized recordings appear under **Multiplayer →
Replays** in the corresponding game.

Ranked replay files include their ladder match ID. A completed hosted match
in a player profile offers a **Replay** action. A local matching file opens
immediately. Otherwise Arena obtains a one-use download ticket from the account
service, downloads the finalized recording from its game gateway, validates it,
and opens it in the correct game. Downloads are cached in the replay folder and
can then be played offline or shared. The gateway must remain reachable and
retain the recording. Disabled, missing or still-finalizing recordings produce
an error without publishing a partial download. Older files without match IDs
do not link to account match history.

Choose **Open Folder** to locate recordings. Copy a file to share it. Recipients
put it in their own replay folder, refresh the list and select it. Playback
works offline without an account. Operating-system file associations and a
double-click launcher are not implemented.

The default folder is `Warcraft Arena/Replays` inside the current user's
configuration directory (`%APPDATA%` on Windows). `WRA_REPLAY_DIR` overrides it
for clients and local hosting. Dedicated gateways can set `-replay-dir`; an
empty value disables recording.

Files contain match state, public player names/chat, tile identifiers and sound
events. They contain no account credentials, allied/private observer chat, art,
fonts or audio files. The recipient needs the Arena client and compatible local
game content. Game, protocol, content profile and simulation identity are checked
before opening. Warcraft II identifies simulation rules separately from its map library and
resolves the selected map by content ID. Playback after a rule/build update is
not guaranteed; the matching map must remain available locally.

## Playback controls

Both games use the same controls:

| Control | Action |
|---|---|
| Play/Pause or Space | Pause/resume |
| Speed button | Cycle 0.5×, 1×, 2×, 4×, 8× |
| `+` / `-` | Increase/decrease speed |
| `-10s` / `+10s`, Left/Right | Jump ten seconds backward/forward |
| `+60s` | Skip one minute |
| Restart or Home | Return to the beginning |
| Step or `.` | Pause and advance one recorded frame |
| End | Jump to the last frame |
| Timeline | Click or drag to seek |

The toolbar shows elapsed and total recording time. Camera and selection remain
local. Playback is read-only. Live observers remain synchronized with their
server and do not receive these controls.

Seeking loads the nearest recorded snapshot without simulating preceding ticks.
Sound tracking is reset on seeks to prevent buffered old effects from playing
at the destination. Audio uses the existing mixer; this is not a captured audio
track with rate-adjusted sound.

## Container version 1

Both extensions use this layout:

1. ASCII magic `WCAREPLAY1\n`.
2. Little-endian unsigned 32-bit header length, followed by UTF-8 JSON metadata:
   version, game/content/simulation identity, creation time and public lobby.
3. Repeated records: a little-endian unsigned 64-bit match timestamp in
   milliseconds, unsigned 32-bit compressed length, then one gzip member
   containing snapshot JSON. Gzip checksums detect damaged frame data.

Timestamps begin at zero and strictly increase. The viewer indexes timestamp/
file offsets without decompressing the whole recording, then decompresses and
caches the selected frame. Header, frame, file, duration and index sizes are
bounded. Recordings have no server signature or ranked-result attestation.

Samples follow the existing approximately 20 Hz snapshot visits, constrained by
simulation cadence. A bounded background writer avoids disk stalls blocking
the match. On queue saturation an intermediate visual sample may be omitted;
subsequent timestamps still represent the correct match time. Failures are
logged. The current recording cap is 1 GiB. Limited/interrupted matches can have
only a recorded prefix, without a final victory/defeat result.

Active recordings have a `.part` suffix. They are flushed, closed and renamed
to `.wca1`/`.wca2` when recording ends. The browser lists finalized files only.
Abrupt process termination can leave an incomplete `.part` file.

## Build evidence

Windows builds pass. Installed-worker integration checks record actual completed
Warcraft I and II matches, obtain scoped tickets, download the files, and parse
their final playback frames. Tests cover ticket reuse/wrong-scope rejection,
local cache reuse, invalid/truncated/oversized transfers, and history row hit
testing across pages. Full GUI playback/audiovisual comparisons and public-WAN
transfer testing remain release checks.

## Hosted download endpoints

- `GET /v1/replays/{match}` on the account service requires a signed-in Arena
  session and a completed, non-void hosted match. It returns the recorded gateway
  URL and a one-minute ticket scoped to that gateway and match.
- The same path on the game gateway redeems that one-use ticket and streams a
  finalized `.wca1`/`.wca2` file from its configured replay directory. User input
  never supplies filesystem paths. Binary responses bypass the JSON buffering
  middleware and refresh their write deadline as data is sent.
- The helper limits downloads to five minutes and 1 GiB, rejects redirects and
  mismatched/incomplete replays, and promotes validated files atomically into
  its replay cache. Interrupted downloads never appear in the replay browser.
