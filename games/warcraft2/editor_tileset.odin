package warcraft2

import "core:fmt"
import "core:os"
import "core:strings"
import editor "../../shared/editor"
import maps "../../shared/maps"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"

// 004d20b0/004d20e0/004d21d0 load MTXM, SQM and REGM unchanged; after
// 004d6800 selects an era, 004c5da0 resolves its graphics through that CV4.
custom_scenario_convert_tileset :: proc(world: ^Pud, era: int, cv4: []u8) -> string {
 if era<0 || era>3 || len(cv4)==0 || len(cv4)%42!=0 || world.width<=0 || world.height<=0 || len(world.tiles)!=world.width*world.height || len(world.terrain_flags)!=0 && len(world.terrain_flags)!=len(world.tiles) {return "This map or the selected tileset has incomplete terrain data."}
 if world.era==era {return ""}
 for tile in world.tiles {if int(tile>>4)*42+int(tile&15)*2+2>len(cv4) {return "This map contains terrain unavailable in the selected tileset."}}
 world.era=era
 return ""
}

// Internal save/snapshot cells use bit 15 for a native megatile result.
// Authored PUD/WCAMAP files continue using ordinary CV4 references.
NATIVE_TERRAIN_TILE_TAG :: u16(0x8000)

native_terrain_tile_index :: proc(era: int, cv4: []u8, tile: u16) -> int {
 if tile&NATIVE_TERRAIN_TILE_TAG!=0 {return int(tile&0x7ff)}
 offset:=int(tile>>4)*42+int(tile&15)*2
 if offset+2>len(cv4) {return 0}
 index:=int(u16le(cv4,offset))
 if era==3 && index==0 {return 0x153}
 return index
}

custom_scenario_apply_tileset :: proc(world: ^Pud, option: int) -> string {
 if option==0 {return ""}
 if option<0 || option>4 {return "The selected tileset is unavailable."}
 era:=option-1
 if era==world.era {return ""}
 cv4,err:=os.read_entire_file(fmt.tprintf("analysis/terrain/%d.cv4",era),context.allocator)
 if err!=nil {return "The selected tileset's terrain data is unavailable."}
 defer delete(cv4)
 return custom_scenario_convert_tileset(world,era,cv4)
}

editor_tiles_for_era :: proc(a: ^Editor_Assets,era: int,cv4: []u8) -> [dynamic]editor.Tile {
 tiles:=make([dynamic]editor.Tile)
 seen:=make(map[u32]bool);defer delete(seen)
 for entry in a.catalog {
  candidate,loaded:=load_pud(entry.path);if !loaded {continue}
  if candidate.era==era {for tile,i in candidate.tiles {
   flags:=u16(0);if i<len(candidate.terrain_flags) {flags=candidate.terrain_flags[i]}
   key:=u32(tile)|u32(flags)<<16
   if !seen[key] && int(tile>>4)*42+int(tile&15)*2+2<=len(cv4) {seen[key]=true;append(&tiles,editor.Tile{tile,flags})}
  }}
  destroy_pud(&candidate)
 }
 for group in 11..=12 {if group*42+42<=len(cv4) {
  tile_id:=u16(group<<4);found:=false
  for tile in tiles {if tile.id==tile_id {found=true;break}}
  if !found {append(&tiles,editor.Tile{tile_id,u16le(cv4,group*42+40)})}
 }}
 return tiles
}

// Prepare every asset and validate the incoming document before swapping the
// live renderer resources, so a failed open leaves the current editor usable.
editor_load_tileset :: proc(data: rawptr,r: ^sdl.Renderer,d: ^maps.Document,b: ^editor.Backend,convert: bool) -> string {
 a:=cast(^Editor_Assets)data
 cv4,err:=os.read_entire_file(fmt.tprintf("analysis/terrain/%d.cv4",d.era),context.allocator)
 if err!=nil || len(cv4)==0 || len(cv4)%42!=0 {delete(cv4);return "The selected Warcraft II terrain metadata is unavailable."}
 texture_path,_:=strings.clone_to_cstring(fmt.tprintf("analysis/terrain/%d.png",d.era),context.temp_allocator)
 texture:=img.LoadTexture(r,texture_path)
 if texture==nil {delete(cv4);return "Could not load the selected Warcraft II terrain graphics."}
 units,loaded:=load_unit_assets(r,d.era,a.data_dir)
 if !loaded {destroy_unit_assets(&units);sdl.DestroyTexture(texture);delete(cv4);return "Could not load the selected Warcraft II unit graphics."}
 tiles:=editor_tiles_for_era(a,d.era,cv4)
 success:=false;defer {if !success {delete(tiles);destroy_unit_assets(&units);sdl.DestroyTexture(texture);delete(cv4)}}
 if len(tiles)==0 {return "No terrain palette is available for that tileset."}
 if convert {for tile,i in d.tiles {
  offset:=int(tile>>4)*42
  if offset+42>len(cv4) {return "This map contains terrain unavailable in the selected tileset."}
  flags:=u16le(cv4,offset+40);d.flags[i]=(d.flags[i]&0xff20)|(flags&0xdf)
 }}
 candidate:=a^;candidate.cv4=cv4;candidate.terrain=texture;candidate.units=units;candidate.tiles=tiles
 if error:=editor_validate(&candidate,d);error!="" {return error}
 delete(a.tiles);destroy_unit_assets(&a.units);sdl.DestroyTexture(a.terrain);delete(a.cv4)
 a.cv4=cv4;a.terrain=texture;a.units=units;a.tiles=tiles
 b.tiles=a.tiles[:];b.kinds=a.kinds[:];success=true
 return ""
}
