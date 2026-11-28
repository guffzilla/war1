# Warcraft II menu reference audit

Reviewed 2026-11-17 using the user's `Videos/twitchtutorial.mov`, the installed
Remastered skins/fonts, and the original legacy dialog definitions. This is a
record of specific changes and remaining differences, not a full UI-parity claim.
The tutorial's narrator portrait and slide graphics are not game UI and are not
included in Arena.

## Training food follow-up, 2026-11-17

The resource-strip pass's missing training admission check is now connected.
Offline, authoritative server and AI commands check current living food usage
before payment, with the enhanced capacity capped at 200. Living contained
workers and passengers count. Queued products do not reserve food; accepted
products finish after capacity loss or concurrent completions exceed capacity.
The card dims food-blocked training, and a player click reports the installed
food warning. Online input uses the owner's authoritative food summary.

The pinned-original comparison covers 9,680 admission cases and eight
both-faction payment/completion/refund sequences. Completion visits and spawn
outcomes are supplied in the original harness; full scheduler and spawn-search
parity are not established. Four real-worker cases and 237 W2 source tests pass.
The optimized merged executable is rebuilt. Full sidebar/viewport geometry,
production checkpoint timing and original AI farm planning remain open.

## Reference coverage

`maintenance/analyze_war2_menu_reference.py` extracts thirteen full-resolution
frames and an ignored index containing timestamps and frame checksums. Video
and game assets remain local and ignored.

| Video time | Screen | Observations used |
|---|---|---|
| 06:00 | Frontend Game Options | Parchment banner, gold frame, four choices: Sound, Speeds, Preferences, Gameplay; separate Previous button. |
| 06:10 | Frontend Sound | Black labels, volume sliders, Remastered/Classic music, Test SFX, speech/acknowledgement/building toggles and Cancel/OK. Subtitles is visible in the reference but not implemented. |
| 06:40 | Frontend Speeds | Three compact sliders: Game Speed, Mouse Scroll, Key Scroll. |
| 08:50 | Title menu | Visible logo placement, gold panel, compact red buttons and smaller white labels. |
| 10:00 | Custom setup | Dropdown/folder/list presentation recorded for comparison; custom setup was not rewritten in this pass. |
| 15:10 | Warcraft Tips | Actual installed tips, Next Tip, startup checkbox and OK. |
| 15:30 | Campaign/game menu style | Faction panel; Save/Load share the first row, then Options, Warcraft Tips, Objectives, End Scenario, with Return to Game at the bottom. |
| 15:40 | In-game Speeds | Faction sliders and Cancel/OK within the pause panel. |
| 16:50 / 18:20 | Preferences | Scrollable settings and a separate footer. |
| 18:40 | In-game Game Options | Four category buttons, including Gameplay. |
| 19:00 / 20:00 | Gameplay | Healthbar dropdown; above/below, resource alignment, portrait style, hotkey display and grid controls; vertical scrolling. |

The Orc pause artwork was matched to the video at an 824-pixel square destination
with its top-left at approximately (740,150) in the 1920x1080 source frame.
The local masked template correlation was approximately 0.935. This identifies
the artwork/scale; it does not establish every pixel of the composed screen.
Arena retains its current 1280x800 game canvas, so popup placement accounts for
its sidebar. The original tutorial uses a 1920x1080 canvas and a narrower sidebar.

## Implemented in this pass

- Restored the original title frame, compact button arrangement, visible-logo
  placement and red frontend widgets. Main-menu labels are white and rasterized
  at higher resolution before scaling.
- Replaced the campaign's plain rectangle with installed Human stone / Orc wood
  pause artwork and faction buttons. The main menu follows the reference order.
- Restored Sound, Speeds, Preferences and Gameplay categories. Frontend options
  use parchment; campaign options use faction panels. The same settings model
  serves both presentations.
- Added draft settings and Cancel/OK behavior. Scrolling, dropdown selection,
  slider dragging, page navigation and confirmation dialogs stay modal.
- Connected game/mouse/key scroll speeds; music and SFX volumes; Remastered/
  Classic menu music; Test SFX; unit speech/acknowledgements/building selection
  sounds; graphics mode; window/fullscreen; minimap terrain; mouse trapping;
  introduction/tips preferences; objective HUD visibility; healthbar mode and
  placement; resource alignment; portrait cropping; button hotkey display; grid
  presets and the existing hotkey editor.
- Music and SFX have separate mixers. Muting SFX does not silence menu music.
  Sound previews revert on Cancel; committed settings persist in schema 4.
  Schema 2/3 migration retains the selected speed and grid preset and initializes
  the new audio settings with sound enabled.
- Objectives use installed mission text. Warcraft Tips use installed text and
  render the current tip lazily; they do not allocate all tip textures at startup.
- Save/Load now share a named-save browser, detailed below. Campaign Restart and
  Load unwind the current engine session before opening the requested map/save.
  Quit returns to the Warcraft II main menu.
- Restored the top-left graphics, Menu and Pause/Resume strip using installed
  HUD sprites, including click handling. The former bottom Menu hitbox and
  footer debug instructions were removed. F5 switches graphics, F9 remains an
  alias, F11 saves and F12 opens Load. Live online pause is disabled because an
  authoritative match-pause protocol is not implemented; Menu/Resume still works.

## Remaining differences

1. Named saves, deletion/overwrite confirmations and a scrolling file list are
   implemented. Exact Remastered save-dialog geometry and native Blizzard save
   interoperability remain unverified; the browser reads Arena `.w2save` files.
2. Preferences now include Mouse Interface and Mouse Size. Complete UI-scale
   modes and verified fog preference behavior remain unfinished. The implemented
   Graphics switch is an Arena addition.
3. Sound still lacks subtitles and full original mixer/spatial/channel parity.
   Music-version/volume checks cover frontend music; original mission-music
   scheduling and playback are not completed by this menu pass.
4. End Scenario now connects restart, surrender, menu/lobby return and program
   exit, with observer/replay/finished-match restrictions. Native end-result
   scoreboards, draw/victory variants and exact online transitions still need
   comparison; restart preservation for randomized custom setups needs acceptance.
5. Offline pause now converts the game/HUD to the original shader's grayscale
   before drawing colored dialogs. Original GPU rounding/color-space and live
   multiplayer pause behavior remain outside this comparison.
6. The sidebar remains wider than the tutorial's relative layout. Its complete
   map/portrait/command/status geometry still needs work. The resource icon strip
   is restored in the follow-up below.
7. Exact layout at other aspect ratios, hover/disabled/pressed states,
   localization, complete keyboard traversal and full original screenshots remain
   acceptance work. Campaign selection/act/briefing flow was not established by
   the custom-game tutorial segments inspected here.

## Resource strip follow-up, 2026-11-16

The resource row visible at 15:30 now uses the installed HUD widget sprites:
`icons_0`, `icons_1`, `icons_2` and `icons_4` for gold, lumber, oil and food.
Classic and HD use their respective atlas. Four numeric cells replace the old
text-only labels and retain left/center/right alignment. Native `0052ce20` uses
`hud_resource_tons` at one million; `0052d220` separates the over-capacity food
numerator from the normal-color `/capacity` suffix. The presentation is adapted
to Arena's existing viewport, not a certified pixel match at every UI scale.

The original food contribution callbacks match 880 scoped original-execution
cases. Living contained workers/passengers count toward usage; completed Farms
provide four capacity, town-hall variants one, and the display caps capacity at
200. Owner-only authoritative summaries preserve that number when online entity
snapshots omit hidden workers. Older replay snapshots have no summary and retain
a local fallback. Four real worker cases verify mine entry/work/exit and hidden
worker surrender; four Human/Orc HD/Classic campaign captures and six strip
renders were inspected. The 231-test W2 suite, W1/Arena tests and type checking
pass, and the optimized app was rebuilt.

This display pass does not implement the original food gate in training or
certify all native counter lifecycle timings. Full sidebar/portrait/command
geometry and other remaining differences above stay open. No full backend suite
was rerun; simulation revision, protocol and save format remain unchanged.

## Paused scene and mouse controls follow-up, 2026-11-16

The original `004d8c90`/`004d8c20` pause/resume path selects post-process mode
1/0 through `005a1ba0`. `005a1420` applies it to the game/HUD before drawing
dialogs. The embedded shader at `0086b810` uses RGB weights
`0.2126 / 0.7152 / 0.0722` and opaque output. Arena now converts the paused
offline game/HUD with those weights; the menu and hardware cursor retain color.
The former blanket dark overlay is removed. The logical scene is cached, so
unchanged paused frames and modal hover do not repeat GPU readback/conversion.
Camera, selection, placement and settings input invalidate the cache. Resume
returns to the live colored scene. Active online games are not made to look
paused by opening a local menu. This uses an 8-bit CPU conversion of the scene;
original GPU precision/rounding/color-space parity is not certified.

Preferences now include the tutorial's Mouse Interface and 15–100% Mouse Size
controls with previews, draft/Cancel/OK, persistence and old-settings defaults.
`005400e0` sets the range, `004b8000` passes percentage/100, and `004b7510`
truncates scaled dimensions/hotspots. Cursor size uses physical bitmap dimensions
rather than changing with the window height. The native hardware PNG cursor is
used in both graphics modes where available; the indexed-only arrow remains a
fallback whose original software-rasterization path is not certified here.
The cursor tables at `008c1118`/`008c1170` also fix the reversed watch/arrow slots
and supply the HD cross alias. Hotspots come from the installed JSON, including
native centering when an entry is absent; native scaling uses nearest sampling.

Mouse Interface follows the `0x800` dispatch in `004c8f40`: Warcraft II style
keeps contextual right-click orders; Warcraft I style recenters the camera.
Both offline and connected input honor it without replacing targeting Cancel.
Mine-order sound/flash is not emitted for a camera-only right click. The unusual
native use of X camera origin for the Y coordinate at `004c6692` is preserved
and covered by the original-execution comparison. Camera adaptation at Arena's
extra zoom levels and rectangular maps is not an original-game equivalence claim.

Current checks: 226 W2 source tests, eight W1 tests and two shared-cursor tests
pass; Arena type-checks. The pinned-original tracer/checker compares 1,806 PNG
cursor size/hotspot cases (all percentages for 21 entries) and 54 camera cases.
It checks the actual loaded hotspot metadata as well. Hidden SDL checks verify
grayscale/color layering, cache reuse and all 22 installed hardware cursor states
at 15/30/100% in both graphics modes. The installed W1/W2 cursor selection and
cleanup check also passes. The 44 menu renders were regenerated and representative
screens inspected. The actual campaign surrender/exit renderer also passed with
the grayscale path. No full backend suite was rerun; protocol/simulation revision
are unchanged. The original full result screens and sidebar layout remain open.
The cursor comparisons cover geometry and metadata; bitmap resampling pixels
were not compared against the original rasterizer.
The optimized combined `Warcraft Arena.exe` was rebuilt successfully.

## End Scenario and display selection follow-up, 2026-11-16

`abrtmenu.bin` places restart/chatroom, surrender, quit-to-menu and exit-program
on four rows. `restart.bin`, `surrendr.bin`, `quit2mnu.bin` and `quit.bin` supply
the respective confirmation layouts/prompts. These controls and confirmations are
connected. Offline Surrender stops the match and enters Arena's existing Defeat
overlay without recording a campaign win. This overlay is not the original full
scoreboard. Exit Program propagates through the embedded game to Arena, allowing
both engine and application cleanup rather than returning to the launcher.

Online Return to Lobby and Surrender unwind the match and open the multiplayer
browser. The former is an Arena adaptation of the old Return to Chatroom entry.
Players leave through the existing authoritative Leave request, which forfeits
their forces; quit/lobby/exit confirmations make that consequence explicit.
Observers, replays and finished matches cannot surrender, including through a
stale confirmation. Offline Restart remains unavailable online. Return to Menu
also clears a configured/editor `--map` on re-entry so it does not relaunch it.

Preferences now include the Display Screen dropdown seen at 16:50. Labels come
from SDL's actual monitor list. Selection stays in the draft until OK; Cancel
discards it. Existing settings default to current window placement, while an
explicit choice persists. Windowed/fullscreen changes share one application
path. Missing monitors fall back to current placement. Cross-monitor fullscreen
transfers and monitor hotplug/reordering still need live acceptance.

Current checks: 220 W2 source tests and six Arena tests pass, and Arena type-checks.
The source checks cover modal confirmations, player/observer/replay/completed
states, draft display selection and fully visible final settings rows. An actual
Human campaign receives SDL Menu/End/Surrender/Enter events and reaches Defeat;
a second session verifies Exit Program propagates to its host after shutdown.
The render checker captures 38 faction pages and six frontend pages, including
display selection, and checks that an unavailable monitor does not move the
hidden test window. One focused Go test confirms a leaving player's surrender
does not stop the other player. The full Go suite and live two-client lobby
return were not rerun. Simulation revision and protocol are unchanged.
The optimized combined `Warcraft Arena.exe` was rebuilt successfully.

## Named-save browser follow-up, 2026-11-16

The installed `Rez/savegame.bin` contains eight 86-byte controls: name entry
above the file list, an adjacent scrollbar, and Save/Delete/Cancel in one footer
row. The six controls in `Rez/loadgame.bin` instead give Load a taller list,
no name field or Delete button, and a wide Load button beside Cancel. The browser
follows those distinct structures using faction artwork in a mission and
parchment at the title screen. This establishes the control arrangement, not
pixel equality with a Remastered Save screenshot in the tutorial.

Named saves live under `Saves/Warcraft II` in the W2 runtime. The existing F11
quicksave remains in place and appears as Quick Save. Both Load entry points list
the same files. The browser supports mouse/keyboard selection, double-click Load,
wheel/arrow/thumb scrolling, Unicode names, Ctrl+A and Backspace. Overwrite and
Delete require confirmation. Cancel preserves the file. Invalid/unsupported
saves leave the browser open with an error rather than unloading the mission.
Successful named saves resume play. Online saves/loads remain unavailable.

Save serialization writes a temporary file beside the destination and replaces
the destination only after a complete write. Failed writes/replacements preserve
the prior file and clean up the temporary file. Save files/directories and
temporary write files are ignored by git.

Current checks: 216 W2 source tests pass without reported leaks, Arena type-checks,
and the native save round-trip, combat and campaign checks pass. Four new source
regressions cover confirmations/file preservation, catalog/legacy selection and
scrolling, filename/Unicode editing, and replacement failure cleanup. The menu
checker now renders 28 faction pages, five frontend settings pages and a populated
frontend Load browser using isolated disposable fixtures. Those files are never
written into the player's save directory. Full backend checks were not rerun.
The optimized combined `Warcraft Arena.exe` was rebuilt after this follow-up.

## Earlier menu-pass checks

All eleven source packages passed; final Arena/W1/W2 counts are 6/8/212. The W2
native/combat/campaign harness and three fixture-streaming tests passed. Four new
menu/settings regressions and a top-strip hitbox regression cover navigation,
draft/Cancel/OK, migration/clamping, dropdown scrolling and online restrictions.
Twenty faction-menu renders and five frontend settings renders were generated
and inspected locally. Installed-content audio checks passed independent gain,
SFX mute, music looping/version changes and speech mute. A real Human campaign
render opens the menu through an injected SDL click on the top HUD button.
A separate campaign render confirms the terrain and units remain visible with
the menu closed. The optimized `Warcraft Arena.exe` was rebuilt successfully.

These are client changes. The simulation revision/protocol is unchanged and the
full Go backend suite was not rerun. Historical full-backend results remain in
PROJECT_STATUS.md. Reference images, generated screenshots and logs stay ignored.
