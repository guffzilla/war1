# Warcraft II map compatibility

Current assessment: **2026-11-05**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for implementation status, current failures and verification limits. Dated sections below retain their original scope.

Warcraft II continues to load original `.pud` files directly. The `.wcamap`
format is additive; converting existing PUD maps is optional. Both formats are
listed in Custom Scenario and can be opened through the Warcraft II editor.
Custom maps belong in `Maps/warcraft2` beneath the Arena user-data directory,
or beneath the root configured with `WCA_MAPS_DIR`. Subfolders are supported.

Arena maps retain native PUD sections alongside editable terrain, objects and
player settings. Unchanged native sections, including custom unit/research
rules and availability masks, survive saving. Native PUD export remains
available for maps representable in the original format. Arena-only features
are not guaranteed to be representable by an original Warcraft II client.

## Local verification, 2026-11-03

The war24ever project contains 2,897 PUD copies representing 692 distinct maps.
The corpus includes native versions 0x11 and 0x13, all four tilesets, and square
maps sized 32, 64, 96 and 128 tiles.

All 692 distinct maps passed direct-PUD versus imported-Arena runtime checks
for dimensions, tileset, terrain, movement/region data, unit records, resources
for all 16 native slots, player control/race/AI settings, custom unit/research
rules, and availability masks. This caught and fixed Arena runtime loading
that omitted neutral/rescue resources and normalized native player controls.

All 2,897 PUD copies passed the separate PUD -> Arena -> PUD round-trip audit,
including retained native sections (1,239 Forest, 845 Winter, 682 Wasteland,
131 Swamp). The audit uses temporary outputs and does not edit
or copy the source collection into deployment content.

Run the runtime check with a UTF-8 manifest containing one absolute PUD path
per line:

```powershell
odin run maintenance/pud_audit -o:none -- <manifest.txt>
```

These checks establish format/data compatibility for this collection. They do
not claim that every map has been visually or behaviorally playtested, nor
that larger Arena maps or every Arena-specific feature can be exported to PUD.

## Warcraft I custom map sizes

Warcraft I Arena maps support square 32x32, 64x64, 96x96 and 128x128 layouts.
In the editor, click the size button at the top right to grow by 32 tiles;
Shift-click to shrink. Shrinking refuses to remove authored objects, roads or
walls outside the proposed boundary. Resizing supports undo and redo.
Campaign maps and original custom-map templates remain 64x64.

Terrain, navigation, AI sectors, fog, minimap coordinates, walls and save/load
use the active dimensions. Save version 71 stores dimensions explicitly; older
saves default to their original 64x64 layout. Network snapshots transmit only
the active map cells. This does not add a Warcraft II-to-I map converter.
