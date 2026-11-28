# Warcraft Arena map editor

Current assessment: **2026-11-05**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for implementation status, current failures and verification limits. Dated sections below retain their original scope.

## Entry and game identity

The Arena screen has a Map Editor button beneath each game. Selecting a game
and pressing M also opens its editor. The editor runs in the existing window,
inside the combined Odin executable. This is a new Arena editor, not the
original Blizzard map-editor executable embedded in the launcher.

The required authored formats are `.wcamap` for Warcraft I, and `.wcamap`
plus native `.pud` import/export for Warcraft II. Warcraft I does not require
PUD compatibility or native scenario export; its tile and object IDs belong
to its own Arena documents. Existing Warcraft I `.bin` import is an optional
way to start from installed scenarios.

Each `.wcamap` document has a mandatory `game_id` (`warcraft1` or `warcraft2`),
version 1, tileset, dimensions, native tile/terrain-flag pairs, native object
types, owners, player settings and starting resources. The wrong game's loader rejects it.
Warcraft I supports square 32/64/96/128 maps. Warcraft II Arena documents accept
16–256 cells per dimension, but the current playable/native-export path requires
square maps no larger than 128. Larger imported documents can remain editable.
No artwork, fonts, audio or executable code is embedded in these files.
Imported Warcraft II maps retain their native sections (including custom unit
rules, upgrades, availability masks, regions and oil data). Warcraft I maps
retain road/wall segments, upgrade levels, availability and native AI settings.

## Map libraries

Open and Save dialogs start in the user's Warcraft Arena map library, separate
from the game installations. On Windows the default folders are
`%APPDATA%/wcarena/Warcraft Arena/Maps/warcraft1` and
`%APPDATA%/wcarena/Warcraft Arena/Maps/warcraft2`. The folders are created on
first use. Set `WCA_MAPS_DIR` to use a different root; the game appends
`Maps/warcraft1` or `Maps/warcraft2`. On other platforms SDL chooses the user
preference directory.

Warcraft I's custom scenario screen groups its built-in maps by biome and
provides My Maps for `.wcamap` files. Warcraft II's custom scenario browser
provides My Maps alongside the installed maps and accepts `.wcamap` and `.pud`.
Both browsers support subfolders. Opening a map from a different folder in the
editor does not copy it into the library; save it there to make it discoverable.

Both authoritative catalogs discover supported authored maps. A casual lobby host
uses **My Maps** to publish a selected local file to the gateway; players and
observers automatically download missing selections and subsequent map changes.
Downloads are stored in the per-game `Downloaded` subfolder. Saving a map does not
publish it automatically, and ranked pools remain operator-controlled. See
[MULTIPLAYER_LOBBIES.md](MULTIPLAYER_LOBBIES.md) and [MAP_SECURITY.md](MAP_SECURITY.md).

The installed games supply their respective graphics. Warcraft I offers Forest,
Swamp and Dungeon. Warcraft II offers Forest, Winter, Wasteland and Swamp.
Opening a map loads its tileset automatically. Click the tileset name or press
F10 to convert the current map; the change is undoable. Warcraft II retains the
native tile IDs and derives terrain flags from the destination tileset.
Warcraft I requires every terrain/flag pair to exist in the installed target
palette; a conversion that cannot be mapped safely is rejected. A map cannot
be converted from one game to the other.

## Current controls

- **Terrain / T:** select a native tile thumbnail, then drag to paint. Its native
  terrain flags travel with the tile. Brush sizes are 1, 3, 5 or 9 cells;
  horizontal mirror painting is available. Category filtering separates ground,
  forest, rock, water, shore and wall tiles where the game supplies them.
  Warcraft II defaults to automatic edge repair using native CV4 metadata;
  A toggles raw tile mode. The Walls category has dedicated Human Wall and Orc
  Wall brushes; connected wall edges respect the selected player. Arena map
  files retain wall ownership between edits. Native PUD terrain does not store
  that editor-only ownership table.
  Warcraft I's default forest-clearing mode applies the game's native 3x3
  depletion transitions to neighboring trees; A toggles raw painting. Adding
  forest and other Warcraft I terrain uses the selected tile directly.
  **B** or the bottom toolbar cycles Paint, Rectangle and Flood Fill. Drag a
  rectangle, or click a connected terrain region to fill it; each operation is
  undoable. Warcraft II fill groups native tile variants; Warcraft I fill
  follows matching terrain flags. **I** picks an existing palette tile from
  the map. Fast paint drags interpolate between mouse samples to avoid gaps.
  Warcraft I terrain tools reject painting across road/wall records until those
  connections are erased with the structure tool.
- **Objects / U:** select a unit, structure or resource thumbnail and click to
  place it. Bounds, object count and overlapping object footprints are checked.
  Warcraft I checks native terrain masks for mobile units and building/mine
  footprints.
  Warcraft II also checks the original editor's terrain masks, anchor alignment,
  coastline coverage and resource/depot spacing. Finishing a terrain stroke
  removes touched objects whose placement is no longer valid; undo restores them.
- **Owner:** cycle player ownership or neutral ownership for new placements.
- **Player settings:** choose Human/Computer/Closed for Warcraft I, or
  Human/Computer/Closed/Neutral for Warcraft II, plus faction, team and (for
  Warcraft II) native AI profile number. Faction changes convert the owner's
  paired object types, preserving heroes/neutral types. Arena preview treats
  extra human slots as computer opponents. Player 1 must remain human for Play.
- **Select / V:** drag empty ground to select objects in a box. Shift-click
  adds/removes objects; Ctrl+A selects all. Drag a selected object to move the
  group. The inspector assigns ownership or changes stored values across the
  selection. Delete removes the selection. Ctrl+C copies, Ctrl+X cuts, and
  Ctrl+V enters group paste mode; click repeatedly to place copies, and Escape
  finishes. The sidebar also has Copy/Cut/Paste buttons. Positions, kinds,
  owners and stored values are retained. Moves and pastes are atomic: every
  footprint must satisfy bounds, overlap, native placement and object limits.
- **Area / H:** drag a rectangle, then Ctrl+C copies its terrain, objects,
  wall owners and Warcraft I road/wall records. Ctrl+X cuts the area and
  fills it with ground; Delete clears it. Ctrl+V enters area paste mode. The
  entire footprint of every intersected object must fit in the selection, and
  the destination must fit and pass placement checks. Area paste retains the
  exact copied terrain tiles; use terrain painting to adjust the boundary.
- **Warcraft I Road / R and Wall / W:** paint connected segments using the
  native game's connection tables. Erase removes a segment from an empty cell.
- **Erase / E:** click an object's footprint to remove it.
- **Arrow keys:** pan. **Mouse wheel:** zoom.
- **G / Grid:** toggle cell outlines. Terrain brushes and copied objects have
  placement previews, and selected objects have green outlines.
- **Undo / Ctrl+Z**, **Redo / Ctrl+Y:** revert terrain strokes and object edits;
  history is limited to 100 edits. Player settings, resources and Warcraft I
  road/wall edits are included. Warcraft II map resizing, map names and unit
  property changes are undoable. Undo/redo tracks the last saved state, and
  selecting an object without changing it creates no history entry.
- **Gold/Wood/Oil:** add 1,000 to the selected player's starting resource.
  Hold Shift when clicking to subtract. Warcraft I has no oil setting.
- **Dimensions:** the top-right control shows the grow/shrink shortcuts. Click
  it to grow a Warcraft II map by 16 square tiles; hold Shift while clicking to shrink it. Native Warcraft II
  maps range from 16 to 128 cells per side and cannot shrink past an existing
  object footprint. New cells use the first available ground tile. Warcraft I
  instead grows/shrinks by 32 cells through 32/64/96/128; its original campaigns
  and built-in custom templates remain 64 by 64. Shrinking refuses to remove
  authored objects or road/wall records outside the new boundary.
- **New:** clear authored objects and fill with the selected terrain. Save
  current edits first. The initial canvas is copied from an installed map of
  the selected tileset; that installed map is never modified.
- **Minimap:** Select, Erase and road/wall modes show a cached terrain overview
  with ownership markers and the camera rectangle. Click it to recenter.
- **Save / F5 / Ctrl+S**, **Save As**, **Open:** native file dialogs for `.wcamap` files.
  Saves write and flush a temporary sibling file, then replace the destination.
  Open also imports Warcraft II `.pud` maps and Warcraft I native campaign
  scenario `.bin` files, including the game's randomized `one_*.bin` custom-map
  templates. Custom maps are resolved with a fixed seed and the current custom
  army settings, so reopening the same source produces the same layout. Imported
  files are saved as new Arena maps; pressing Save does not overwrite their
  native source files.
- **Export PUD / F7 (Warcraft II):** writes native sections with edited object
  records, starting resources, player settings and edited terrain. Region data
  is rebuilt using the recovered original editor routine. Original PUD output
  requires square maps up to 16,384 terrain cells because the original loader
  consumes OILM using width squared and native SQM and REGM sections are limited
  to 32,768 bytes each. Resource amounts must fit the native unsigned 16-bit
  fields. Native teams remain lobby settings; Arena's stored teams apply to its
  preview.
- **Unit Properties / F8 (Warcraft II):** edit hit points, armor, basic/piercing
  damage, gold/lumber/oil costs, sight, initial mana and construction rate.
  Choose a unit type with Previous/Next, type a value or use the -/+ buttons;
  Shift changes ten steps. Prices use native increments of 10. These are map
  rules for every object of that type, not individual object health settings.
  Apply creates one undoable edit; Cancel restores the original section. Reset
  restores installed defaults for all unit types. Changes use native UDTA data
  and survive both Arena saves and PUD exports; unedited fields are retained.
  Each Warcraft II player may have one starting marker; neutral markers are
  rejected.
- **Tech / F9:** choose a player using the Owner control, then edit scenario
  permissions and starting research. Warcraft I has global unit/building/spell
  availability plus per-player weapon, armor and spell research. Warcraft II
  supports research costs and time, per-player available research, starting
  spells/special training and trainable units. Some native permissions are
  shared by faction-paired unit types or upgrades. Apply, Cancel, reset and
  undo/redo preserve the other native settings. Warcraft II writes these values
  to PUD's UGRD and ALOW sections and applies ALOW through both game loaders.
- **Play / F6:** save the map and enter its game using the normal loader.
  Player 1 and an opponent must have an army. Warcraft II starting locations
  produce one worker in single-player preview if that owner has no authored
  army. The Warcraft II loader requires a square map no larger than 128 by 128;
  imported Arena maps outside that limit remain editable but cannot be played.
  Quit the game to return to the same saved map in the editor. Back returns
  from the editor to Arena.
- **Back / Escape:** return to Arena. Unsaved changes require a second Back
  action to discard. A pending native file dialog must finish first.

## Current scope and remaining work

The editor's palettes and play entry points are compiled into the Windows
Arena executable. Automated checks cover group movement, atomic paste,
selection footprints, terrain shapes/fill/strokes, undo/redo and saved-state
tracking, area editing, tileset rollback, native rule edits, and both authored map formats. All 153 installed
Warcraft II PUDs passed PUD -> Arena -> PUD round trips: 55 Forest, 45 Winter,
44 Wasteland and 9 Swamp. The check compares terrain, unit records, player
settings and retained native sections. A separate test verifies custom unit
properties and research settings through the game's actual readers. A headless
editor event check exercised area copy, paste, undo and redo. Installed graphics
were loaded in a headless renderer for Warcraft II forest/winter conversion and
for a compatible Warcraft I forest/swamp conversion, including asset restoration.
Headless resume checks reopened saved maps in both games and confirmed F6 reused
the existing path. Separate headless game checks loaded and ran an authored
`.wcamap` in each game client. Another headless event check exercised settings
and tileset dialogs with undo/redo; the Warcraft II worker also loaded and
fingerprinted all 153 installed maps. The complete editor-to-game-to-editor
transition and original-editor visual comparison have not been run.

This is an initial integrated editor. It does not yet reproduce the complete
Warcraft II editor. Outstanding work includes:

- Warcraft I forest placement and other terrain transitions remain raw tile
  painting; native forest removal does repair neighboring trees. Its required
  save format is `.wcamap`.
- Objective and campaign scripting support. Imported native settings are
  retained; complete campaign scripting is not reproduced.
- Full authored-map multiplayer acceptance across all supported sizes, player
  layouts and rule overrides. Discovery, hashing, host publishing and transfer
  are implemented and real-worker checks pass; W1 authored maps currently expose
  four army owners, while its generated multiplayer templates support eight.
- Rechecking single-player AI, victory, persistence and all gameplay behavior
  for authored maps. The Play button uses the current engines and does not
  establish gameplay parity.

The following checks use local verification helpers that are excluded from the
deployment and Git. They are available in this development workspace and do not
write original assets:

```powershell
odin test shared/maps
odin test shared/editor
odin test games/warcraft1
odin test games/warcraft2
odin run maintenance/map_formats -- "<installed Warcraft II Maps directory>"
```

## Native format evidence

The local original Warcraft II loader was inspected read-only. Its section
registries at `008c44e0` and `008c45a0` are consumed by `004d2ca0`. The latter
requires MTXM, SQM, OILM, REGM and UNIT. The SQM and REGM loaders (`004d20e0`,
`004d21d0`) reject section sizes greater than 32,768 bytes. OILM reader
`004d2110` consumes `width * width` bytes and scans the same square terrain
area. `004d18f0` accepts PUD versions `0x11` and `0x13`; `004d19d0` reads the
six 64-byte ALOW masks.
The original map editor was then separately analyzed read-only (SHA-256
`20f9de2bced7b020315be6b6c3a14c9083c296a2bec9a0facec8db0af1bb6e46`).
Its region writer `00410380` classifies SQM cells using CV4 bytes 32, 33, 36
and 37, assigns row-major water/land region IDs, performs a scanline stack
fill, and assigns shore cells a neighboring land region or sentinel `-6`.
That algorithm is ported in `shared/maps/regions.odin`; it also rebuilds region
data for Arena previews after terrain edits. The game loader `004d2110` consumes
OILM using width squared; native maps must therefore remain square. Placement
routine `0040f8a0` provides the recovered anchor, mask, coastal and
resource-spacing checks.
Terrain functions `0040d320`, `0040e340` and `0040d760` provide CV4 matching,
edge repair and W/N/E/S propagation. Their bridge table at `0044ce40` and
variant RNG at `004162c0` are used by the automatic Warcraft II terrain tool.
The wall commands are `0x8096` (human wall, CV4 flag `0x8d`) and `0x8097` (orc
wall, CV4 flag `0x89`). The original editor stores a per-cell transient owner
byte as `owner | 0xf8` while it resolves adjacent walls; that ownership is not
part of PUD terrain data. The `0040d760` wall branch uses it when rebuilding
wall edges. Arena now stores the owner index in `.wcamap` documents and uses it
for the wall brushes; native PUD export carries the resulting terrain but not
the editor-only owner table. Unresolved terrain transitions still roll back
the paint operation. These source-based ports have not been compared in
execution.

Player-created maps and temporary save files are ignored by Git. They are user
content, not required deployment files. Deployment needs the editor source in
the combined executable and each user's compatible local game assets.
