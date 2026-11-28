# Frontend UI reconstruction

## Current assessment, 2026-11-05

The dated notes below record W1 presentation work unless explicitly marked W2.
They do not certify every screen or establish current whole-game visual parity.
[PROJECT_STATUS.md](PROJECT_STATUS.md) and [AUDIT.md](AUDIT.md) separate implemented
screens, fresh checks and remaining original-game comparisons.

| Surface | Current implementation | Remaining acceptance |
|---|---|---|
| W1 | Installed artwork/font, main/campaign/custom/options/pause screens, sidebar portraits/commands, objectives, fog/minimap and Classic/HD. | Exact native geometry, scaling/hover/disabled/localized states, animated portraits, notifications, briefing/movie/audio timing and full live comparison. |
| W2 | Original artwork-based main/custom/campaign/act/briefing screens, narration, HUD/commands, visibility masks and graphics toggle. | Full original options/controls, campaign transition/crawl timing, HD fog, portraits/tooltips and frame/audio comparison. |
| Shared Arena | New launcher, chat/profile/ranked/editor/tournament surfaces. Tournaments have Back/X, dropdowns, separate panels and stone/bronze/serif styling. | These are Arena extensions, not original screens to duplicate. Multiple resolutions, complete account/moderation flows and desktop gameplay acceptance remain. |

Tournament navigation/dropdowns and populated long-name/roster/bracket layouts
were visually inspected locally on this date during the UI implementation.
Current local UI logic tests pass. This does not verify game HUD/fog/briefing
parity or tournament backend completion.

## Warcraft II menus from the tutorial reference, 2026-11-16

The title frame and compact red buttons, faction pause artwork, original menu
order and four options categories now follow the local tutorial video. Frontend
settings use parchment; campaign settings use the Human/Orc panel. Draft/Cancel/
OK, scrolling, sliders and dropdowns are connected to the supported settings.
The top-left graphics/Menu/Pause strip replaces the old bottom Menu button.

Twenty faction pages and five frontend settings pages were rendered locally;
a campaign SDL click opens the actual game menu. Arena/W1/W2 suites pass 6/8/212.
See [WAR2_MENU_REFERENCE.md](WAR2_MENU_REFERENCE.md) for reference times, controls
and remaining gaps. The named-save follow-up adds a shared title/in-game browser,
scrolling, overwrite/delete confirmations and safe replacement writes; its 216
W2 source tests and populated render checks pass. Exact save-dialog scaling,
all original preference controls, subtitles,
paused-scene coloration, every exit variant and complete sidebar/viewport
geometry remain acceptance/implementation work. This is not full visual parity.

The later End Scenario pass connects four actions and confirmations, with online
player/observer/replay guards and an Arena-wide Exit Program path. Preferences
now include draft/Cancel/OK monitor selection. The current checks are 220 W2 and
six Arena source tests, actual campaign SDL surrender/exit checks, and 44 menu
renders. Full original scoreboards and multi-monitor live acceptance remain open;
see the reference audit for the exact scope.

The pause/mouse follow-up implements the original grayscale weights before the
colored dialog layer, plus native Mouse Interface/Size preferences. Original
execution comparisons pass 1,806 cursor geometry and 54 camera cases; current W2
source tests pass 226. Eight W1 and two shared-cursor tests also pass. The native
cursor table/metadata corrections and pause-cache checks are recorded in the
reference audit. Original GPU quantization, indexed-arrow rasterization, full
result screens and complete sidebar geometry remain unverified/unfinished.

## Warcraft II selected-unit outlines, 2026-11-16

Selection uses the installed pixel dimensions, integer centering and original
one-pixel origin adjustment, rather than each unit's movement footprint. Custom
UDTA dimensions are supported. Owned units are green, allies/neutral yellow,
and enemies red using original palette indices 250/251/249. Online teams feed
the same relationship colors. Mobile outlines draw behind their sprites; mine
flashes use the same bounds and color without the previous second border.

Original execution and Odin agree on 7,920 selected rectangles and 7,920 target
flash equivalents, covering all 110 kinds. All four palette RGB comparisons,
207 W2 source tests and inspected Classic/HD renders pass. Full original GPU
rasterization and complete screen/render-order parity remain unverified.

## Warcraft II Move feedback and menu sound, 2026-11-16

Group right-click and the Move command now send every unit toward the same
clicked point. The original green X sprite (`blackx.grp`) replaces persistent
per-unit destination boxes in normal play, including online Move input. F8 can
still display diagnostic destinations. The installed Classic/HD frames were
rendered locally and the script animates and expires; nine moving footmen
settled in distinct neighboring cells in a shared-match check.

Main menu music now uses the original menu's OWARROOM track. Buttons and
scenario dropdowns, lobby buttons and pause-menu actions use `Sfx/Button.wav`.
Menu music pauses during movies, act cards, narrated briefings and mission
loading. Installed music looping, button playback and pause/resume checks pass.
Full visual/audio timing and original mixer/spatial parity remain unverified.

## Historical reconstruction notes

## Reference

This pass targets the Remastered frontend shown in the reported screenshots.
The classic gameplay interface remains a separate presentation mode.

Local references used:

- `analysis/functions/004d5080.c`: original Options controls and grouping.
- `analysis/decompiled/Warcraft.exe_pseudocode.c`: title banner, frontend
  navigation, pause panel, checkbox and radio behavior.
- Installed `skins/skins.json` and `skins/Modern_Widgets.json`: font, colors,
  shadows, frame slices, slider, checkbox, radio and scrollbar artwork.

## Implemented in the recorded W1 pass

- Shared frontend labels use BLQ55 at the original 80px size scaled from the
  3840x2160 canvas, with the original shadow and highlight colors.
- Labels fit and clip inside their controls, preserving parent clipping.
- Frontend scaling no longer changes with the gameplay Fixed UI Scale setting.
- Options uses the original control types and order: square slider handles,
  paired checkboxes, radio choices, display/healthbar dropdowns and native
  scrollbar artwork. The invented header and button-style toggles are removed.
- Options drawing and clicks use the same generated layout. Scroll arrows,
  dragging, wheel and keyboard navigation share the same content limits.
- In-game Options uses the faction pause panel over the battlefield, with its
  own content and Back geometry. Frontend Options uses the paper frame.
- Shared buttons, custom-game labels, campaign mission button clipping and
  pause/faction headings use the common rendering rules.
- Fullscreen and mouse-grab preferences change only after SDL accepts the
  operation. Music selection preserves the existing mute setting.

## Limits of the recorded W1 pass

This is not a claim of complete visual parity. No live screenshot comparison
was performed for this pass.

- Confirm native layout engine padding, spacing and scroll extents against
  the original at multiple resolutions. Some row spacing is reconstructed.
- Audit remaining screens and gameplay HUD geometry individually; shared
  typography changes do not establish parity for every screen.
- Compare gameplay HUD Automatic/Fixed/Classic scaling against the original
  across physical resolutions, fullscreen and display-density changes.
- Trace and align window-aspect and non-square pixel presentation behavior,
  including input coordinates, before claiming those settings match.
- Compare hover, pressed, disabled and localized layouts in the running game.

Build and packaging results are reported separately from runtime validation.

## Classic / HD graphics switch

`graphics_mode.odin` implements a local presentation selection, exposed in
Options, by F5 during a match, and by an in-game HUD button. Preferences version
9 persists it; older preferences retain HD by default. Music remains separate.
The switch does not reload missions or modify simulation/network state.

References and implementation:

- Original `004e6640` handles legacy scan code `0x3f` (F5), calling
  `004a1ac0`; the HUD also calls that function. Original states 2/3 represent
  a transition between stable render modes 0/1.
- `00513a20` resolves `art/unit` groups to `/indexed_` and `/indexed_r_`
  frames. The installed classic forest/swamp/dungeon atlases supply units,
  buildings, projectiles, fire, corpses, terrain and shroud artwork.
- GRP headers supply the canvas size and per-frame offsets absent from the
  classic atlas JSON. Classic rendering scales native 16px cells and restores
  these offsets rather than normalizing frames to HD dimensions.
- Sprites use palette index zero as transparency; terrain/shroud keep that
  palette entry opaque through a separate texture. Classic textures use
  nearest-neighbor sampling.
- Classic portrait, faction HUD and HUD widget atlases replace their HD
  equivalents. Frontend menus retain their Remastered presentation.
- The original pause dialog files give S/L/O/R/Q/C for Save/Load/Options/
  Restart/Quit/Continue. The invented F5-save/F9-load bindings are removed.
- Content profile v3 includes the eight installed `classic/` files. Its
  simulation fingerprint is unchanged; client/helper/service must be rebuilt
  together because the advertised profile identifier changed.

Remaining: the original animated graphics transition, live comparison of the
reconstructed HUD, and extended eight-player palette mapping. The current
switch is immediate. The original two palette
variants are available for same-race opponents; eight-player identification
still uses the existing colored markers. Runtime visual comparison has not
been performed. This does not establish complete classic presentation parity.

## Default installation and presentation

- Fresh preferences and older preferences without the relevant fields default
  to HD graphics and Remastered music. Saved Classic selections are respected.
- Options includes a Default Game Installation section with the saved folder
  and a native folder chooser. Its callback is polled asynchronously, with the
  selected content validated against the embedded profile before saving.
- Cancel, chooser failure, invalid content and save failure preserve the prior
  default. A valid change applies on restart; active loaded content is retained
  for the current process. CLI/environment path overrides still take priority.

## Campaign movie installation regression

The media player previously resolved only `data/campaign_scenes` WebP/Opus
conversions. These files existed in the development copy but are absent from
the registered Blizzard installation. Selecting that installation exposed the
dependency and replaced animated briefings with the static frontend fallback.

The network helper now has an offline `prepare-media` operation. It converts
the selected installation's original `x86/movies/*.webm` using the packaged
FFmpeg decoder. A per-user cache is keyed by installation path, with per-movie
source SHA-256 stamps and conversion version. Preparation happens on first use
with a responsive loading screen; unchanged cached movies are reused. Converted
files stay outside the installation, repository and deployment archive. The
runtime does not require Python. Startup movies and briefing loop restarts use
the same resolver; mission speech still comes from the installed speech files.

Mission Quit from the pause menu and Q from the outcome screen return directly
to the main menu. Cancelling a briefing still returns to mission selection.

Build/package validation is separate from playback validation; no live campaign
playthrough was performed for this change. FFmpeg build provenance and notices
are in `media/ffmpeg-notices` and the deployment's third-party notices.

### First-run setup and long opening movie

Automatic scanning now presents the detected path with Use This Installation,
Choose Folder and Exit before saving a first-run selection. A usable previously
saved selection still loads directly. An explicit scan also confirms its result.

The 71-second 4K opening story no longer requires a full animated-WebP encode
before playback. A hidden decoder streams 1280x720 RGBA frames through a bounded
single-frame buffer, paced at 30000/1001 fps; its installed audio is cached
separately. Skipping/closing stops the reader and decoder process tree. This
does not establish frame-perfect audiovisual synchronization under load.

Short animation preparation uses the fastest WebP compression level, displays
elapsed time, accepts Escape/click to skip, and stops after two minutes. This
replaces the previous uncancellable first-use loading screen. The installation
path is shown before any media work on a fresh run.

## Objectives and gameplay HUD reconstruction

The earlier pause menu followed the old `h_menu.com` dialog. Remastered uses
`004d70e0`, with Save/Load side by side, followed by Options, Objectives and
Quit. The implementation now follows that layout. `004d6db0` supplies the Quit
submenu (Restart, Quit to Menu, Quit to Desktop); its confirmations use the
specific action label. `004d6c50`/`004d6870` supply a single full-width navigation
button: Continue on the root, Previous on subpages, Cancel on confirmation.
The Objectives page uses the native title/content coordinates and supports
wheel and keyboard scrolling. Quit to Menu returns to the main menu.

`hud_layout.odin` centralizes rendering and hit geometry:

- `004cfd20`: 110-unit left region; minimap `(21,13,64,64)`; resource bar from
  x=110; objectives `(115,17,120,wrapped_rows*12)`.
- The objectives overlay contains the localized objective rows without an
  added heading, with the shipped skin's black alpha-63 backing. All objective
  keys are enumerated until the next is absent, following `00517350`/`00517940`.
- `004ce630`: bottom Menu `(32,height-15,65,11)` and F5
  `(11,height-15,20,11)` controls. Their drawing/click bounds are shared.
- `004cfc40` divides HD art dimensions by nine, using integer dimensions.
  `004cf4c0` tiles/crops border sections. Each section now follows that rule
  instead of stretching all sections to a fixed 256px width and fixed heights.
- `004bc390` provides integer Automatic fit, capped Fixed fit and fractional
  Classic fit. Video initialization passes a 240-unit GUI height. The current
  SDL layout accounts for physical output density and keeps world/hit bounds
  aligned when HUD width changes. Frontend geometry stays independent.
- All 52 original entity portrait IDs and meter flags were read from
  `0070e058`. Buildings, mines, heroes and creatures now use their portrait
  artwork. Summoned creatures show the Summon meter; caster flags choose Magic.
- `004ceaa0` supplies the single/group portrait positions, HP/meter frames,
  food/gold rows, and production completion bar. The displayed food values
  use the existing owner-specific registration/food helpers.
- `004ce030` supplies the command card and 27x19 icon dimensions. HUD typography
  uses the shipped 9-unit and 6-unit fonts with native shadow offsets.

The briefing trace (`004d37b0`/`004d3d10`) draws title and narrated story text;
it does not append the separate objectives list. That distinction is retained.
Mission selection retains its existing separate objective area.

Client/helper/service builds and packaging are checked separately from visual
validation. No live screenshot comparison or gameplay tests were run for this
pass. Remaining visual comparison includes native layout padding, glyph
baselines, tooltips/status effects, aspect/pixel-ratio transforms and localized
overflow. Full presentation parity is not established by a successful build.


## Minimap palette and viewport trace (2026-10-26)

- `004e76f0` loads the era palette (`forest.ppl`, `swamp.ppl`, or
  `dung.ppl`) into the first 128 RGB entries and the local faction's
  `h_game.ppl`/`o_game.ppl` into the upper 128 entries.
- `0050c180` copies those six-bit channels; `0050bbd0` shifts each channel
  left two, applies the original global brightness multiplier, and clamps
  to 255. This implementation loads the installed files at normal brightness
  (multiplier 1). The prior executable-image copy of `00747c88` was invalid:
  that address is a runtime output buffer, not static palette data.
- Installed faction palette entries resolve to green `(0,196,0)` at `df`,
  red `(252,0,0)` at `de`, yellow `(252,252,0)` at `dd`, and light gray
  `(196,196,196)` at `db`. The source dispatch `004ebff0` uses the owner
  indices, overrides the primary depot with `dd`, and uses `db` for the view.
- Terrain still uses the installed `*_mapColors.bin` tile lookup. The minimap
  part of `00514a90` confirms that nonzero low-five-bit fog states are black
  in normal play. Actor rectangles are applied after terrain/fog.
- The viewport now uses integer map cells and is rasterized into the same
  64x64 buffer before nearest-neighbor enlargement. Its lines are one map
  pixel thick, as in `00514a90`, rather than one output pixel thick.
- Eight-player network marker colors remain an extension of the original
  owner scheme. Global brightness changes, reveal cheats, actor visibility
  equivalence, and a live original-versus-client comparison remain outside
  this correction. The client compiled; no gameplay tests or live visual
  comparison were run.


## Campaign enemy visibility (2026-10-27)

`0050a080` starts each entity hidden, then clears the owner's hide bit when
any cell in its logical footprint has a persistent fog value other than 10.
`004ebcc0` combines reveal stencils into that persistent field; ending a
reveal callback does not hide an already revealed cell.

The campaign previously rebuilt `visible` solely from the current reveal
sources every tick. An AI unit could reveal itself during a qualifying combat
order, then disappear when movement/target changes stopped that callback,
even though its terrain remained revealed. Campaign `visible` and `explored`
now derive from the persistent fog field after all reveal callbacks. Unit
world/minimap visibility uses the logical ground cell, matching `0050a080`,
instead of the interpolated sprite position. The eight-player current-sight
path retains its own visibility update and returns before this campaign path.

This addresses a source-confirmed visibility mismatch. The reported footman
sequence has not been reproduced in a live game; no gameplay tests were run.
# Warcraft II tutorial reference (2026-10-29)

The user-provided `Videos/twitchtutorial.mov` is a 3:59:09 recording of
Warcraft II Remastered. Around 06:00–08:00 it shows the options menus;
09:00–15:00 shows custom-game setup and map browsing; the rest is primarily
gameplay, with examples of units, buildings, selection panels and fog. Sparse
sampling did not identify campaign briefing footage.

The custom scenario screen now uses the recording's parchment background,
banner, red controls, left map list, right settings panel and bottom action
buttons. It retains Arena's folder navigation, paging, and extra starting
location setting. Tileset selection now overrides the selected map at match
start, as shown at 12:10 in the recording. A subsequent trace of `004d2c50`,
`004d20e0`, `004d21d0` and `004c5da0` showed that the original preserves SQM
and REGM while resolving graphics from the chosen CV4; Arena now does the same,
including the original swamp fallback for missing tile graphics. Full UI
parity and live gameplay comparison remain unverified.

Custom setup race and resources (2026-10-30): The original's option tables
(`0043ad70`, `0043ae10`) list Random/Human/Orc and Map Default/Random/Low/
Medium/High. `005290b0` resolves random race through `004a0230`; `004d6800`
resolves random resources and assigns the three native starting presets.
Arena exposes and applies these options using the native range calculation.
The deterministic resolver tests pass. The exact seeding and complete custom
game startup have not been compared against a running original.


## Custom cursor pass, 2026-11-06

Both engines now use their installed custom cursor artwork for menus, visible
selection, explicit order targeting and camera-edge feedback. W2's two factions
have separate pointers/targets; Classic cursors decode the installed native
indexed bitmap with its own hotspot. Hardware cursor selection/cleanup checks
pass for all loaded states, and gameplay hover tests prevent fog/invisibility
leaks. The W1 background-window edge-pan issue is fixed. These checks establish
asset loading and selected context decisions, not exact original cursor timing
or visual equivalence for every command/rejection state.

The Server browser layout refinements are now built. W2's resource and observer
controls no longer overlap, long button labels fit their rectangles, and empty
browser/loading messages render after the background clear.


## W2 combat-card commands, 2026-11-06

The supported combat cards now show the installed native Patrol and Stand Ground
icons in slots 3/4 (boat Patrol artwork for Battleship/Juggernaught), with editable
P/T defaults and grid bindings. Both mouse and keyboard paths send commands 15/16
online, and use the shared simulation offline. Patrol has a coordinate cursor
and targeting hint. Targeting instructions no longer overlap at the bottom of
the card. A rendered Ballista card was inspected with all six icons and badges.

This is functional command/UI coverage for the existing supported card kinds;
full native command-card and order timing parity, including additional naval
and hero cards, remains unverified. The synthetic screenshot's zero terrain tiles
are a fixture, not a loading-screen check.


## W2 Attack on empty terrain, 2026-11-06

The existing Attack icon/hotkey now accepts an empty map coordinate for ordinary
combat units in offline and server play. The cursor treats a coordinate as a
valid destination; a fog-hidden entity produces the same coordinate cursor as
empty terrain. The hint mentions both an enemy and a destination. Visible entity
clicks retain explicit entity targeting. Worker/caster/special-unit acquisition
and destructible-terrain Attack remain outside this connected ordinary-combat
path; complete original command-card acceptance is still open.


## W2 demolition cards, 2026-11-06

Dwarven Demolition Squad / Goblin Sappers now use installed Demolish icons 142/143
in native slot 8, Patrol artwork 184/185, and no Stand Ground icon. Their three-row
card uses the existing compact 56-pixel row spacing, keeping targeting hints and
speed controls clear. D and grid-slot-8 bindings are editable under Options.
Mouse, keyboard, context-click and connected command routing are checked; a
rendered Dwarven card was inspected using installed artwork. The synthetic
fixture has zero terrain tiles, so its black map is not a loading acceptance test.

Manual Demolish has a target/coordinate cursor and permits friendly targets;
context-click uses diplomacy and ordinary Attack remains a distinct melee order.
The native blast's terrain mutation and complete original card/animation/timing
acceptance remain open.


## W2 runtime terrain graphics, 2026-11-06

Demolition now displays installed stump, rock-rubble and damaged/destroyed-wall
stages in every tileset. The original converts CV4 references into native
megatile indices before mutation; Arena's terrain/minimap resolver now also
accepts internally marked native-index cells from offline mutation, saves,
server views and replay snapshots. This supports graphics stages absent from
authored CV4 references. The existing authored map format remains unchanged.

Actual-worker before/after views for all sixteen terrain/tileset combinations
were rendered with the installed atlas and inspected. This verifies tile graphics
selection for synthetic barriers; a live original/Odin full-scene or animation
comparison is still separate acceptance work.


## W2 wall targeting, 2026-11-06

The existing Attack command now accepts native wall coordinates and the supported
fighter context classifier chooses wall attack on right-click. Worker context
commands remain distinct. Attack targeting shows its hostile-target cursor on a
visible wall; hidden terrain retains the coordinate cursor. Connected intentions
still use command 2/argument zero and wait for server simulation.

Installed damaged/rubble graphics continue through the checked runtime tile
resolver. Partial damage is authoritative/save state; no new wall-selection HP
panel or complete native wall-construction UI equivalence is claimed here.


## W2 completed-wall graphics and selection, 2026-11-07

Completion now replaces the temporary wall construction entity with the installed
native connected terrain artwork. The construction entity leaves selection and
no ordinary building death effect appears. Adjacent wall artwork uses the native
shape slots and keeps each neighbor's faction; graphics come from installed
atlases through the existing native-index terrain resolver.

Both factions/all four tilesets pass actual-worker shape checks after constructing
a square, and damage/rebuild uses the same terrain state. Complete original
selection, completion sound and containment/death timing still require broader
UI/audio acceptance. This work does not add a separate wall-selection HP panel.

## W2 transport exits and trapped-builder presentation, 2026-11-07

The campaign transport path now places unloaded passengers around the ship's
anchor, using the original region restriction and limit-6 search. It no longer
places them around the Circle of Power using an unrelated radius-eight scan.
Unload All observes the ship anchor's shoreline flag; blocked passengers remain
aboard. Original whole-mission delivery/ownership equivalence remains unverified.

Completion/cancellation removes a builder that has no native exit instead of
leaving its order permanently attached. The retired contained worker produces no
explosion effect and leaves selection. Ordinary construction's visible/contained
entry, death animation/audio timing and original full-scene behavior remain open.
No general transport command card, cargo portraits or multiplayer cargo UI is
added by the exit-search and slot-library work.

## W2 general transport card and cargo, 2026-11-07

The connected general transport path now draws installed faction-specific Move,
Stop and Unload icons. Original Unload descriptors `008c80d0`/`008c8148` select
slot 2 and icons 162/163. Its native predicate requires one selected carrier with
cargo; empty and grouped selections do not expose Unload. Default U and the grid
preset are editable under Options.

Owned/observer single-carrier panels show six cargo portraits with HP bars.
Clicking one requests individual unloading; connected clients enqueue command 19
and wait for the authoritative snapshot. The actual minimap rectangle now bounds
its camera-click handling, so cargo portraits do not pan the online camera.
Unloaded units rejoin the draw list. Enemy panels receive no manifest metadata.

Human HD/Classic and Orc HD panels were rendered and inspected with installed
art: ignored `analysis/transport-card.png`, `transport-classic-card.png` and
`transport-orc-card.png`. The diagnostic `--hud-transport-check` seeds six cargo
portraits in a supplied map for rendering; it is not a complete voyage test.
Actual-worker voyages provide the separate gameplay evidence in PROJECT_STATUS.
This checks the new panel's layout and art selection, not full original HUD,
portrait animation, audio or timing equivalence.
