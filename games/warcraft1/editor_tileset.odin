package warcraft1

import "core:fmt"
import "core:os"
import editor "../../shared/editor"
import maps "../../shared/maps"
import sdl "vendor:sdl3"

Editor_Tables :: struct {
 tree,wall,road,rubble: []u8,
 tree_base,tree_columns,tree_variants,wall_columns,wall_variants,road_base,road_columns,road_variants,rubble_base,rubble_columns,rubble_variants: int,
}
editor_detach_tables :: proc() -> Editor_Tables {
 old:=Editor_Tables{native_tree_table,native_wall_table,native_road_table,native_rubble_table,native_tree_base,native_tree_columns,native_tree_variants,native_wall_columns,native_wall_variants,native_road_base,native_road_columns,native_road_variants,native_rubble_base,native_rubble_columns,native_rubble_variants}
 native_tree_table=nil;native_wall_table=nil;native_road_table=nil;native_rubble_table=nil
 return old
}
editor_free_tables :: proc(t: Editor_Tables) {delete(t.tree);delete(t.wall);delete(t.road);delete(t.rubble)}
editor_restore_tables :: proc(t: Editor_Tables) {
 delete(native_tree_table);delete(native_wall_table);delete(native_road_table);delete(native_rubble_table)
 native_tree_table=t.tree;native_wall_table=t.wall;native_road_table=t.road;native_rubble_table=t.rubble
 native_tree_base=t.tree_base;native_tree_columns=t.tree_columns;native_tree_variants=t.tree_variants
 native_wall_columns=t.wall_columns;native_wall_variants=t.wall_variants;native_road_base=t.road_base;native_road_columns=t.road_columns;native_road_variants=t.road_variants
 native_rubble_base=t.rubble_base;native_rubble_columns=t.rubble_columns;native_rubble_variants=t.rubble_variants
}
editor_tiles_for_era :: proc(era: string,frames: []sdl.FRect) -> [dynamic]editor.Tile {
 tiles:=make([dynamic]editor.Tile);seen:=make(map[u32]bool);defer delete(seen)
 for index in 1..=12 {
  terrain,te:=os.read_entire_file(fmt.tprintf("%sart/bgs/%s%02d.vmp",DATA_DIR,era,index),context.allocator);if te!=nil {continue}
  flags,fe:=os.read_entire_file(fmt.tprintf("%sart/bgs/%s%02d.vcm",DATA_DIR,era,index),context.allocator)
  if fe==nil && len(terrain)==64*64*2 && len(flags)==len(terrain) {for i in 0..<64*64 {
   tile,flag:=read_u16_le(terrain,i*2),read_u16_le(flags,i*2);key:=u32(tile)|u32(flag)<<16
   if !seen[key] && int(tile&0x7ff)<len(frames) {seen[key]=true;append(&tiles,editor.Tile{tile,flag})}
  }}
  delete(terrain);delete(flags)
 }
 return tiles
}
editor_load_tileset :: proc(data: rawptr,r: ^sdl.Renderer,d: ^maps.Document,b: ^editor.Backend,convert: bool) -> string {
 a:=cast(^Editor_Assets)data
 if d.era<0 || d.era>=3 {return "Invalid Warcraft I tileset."}
 eras:=[3]string{"forest","swamp","dung"};asset_eras:=[3]string{"Forest","Swamp","Dung"}
 era:=eras[d.era]
 terrain:=load_sprite_atlas(r,fmt.tprintf("%shd/bgs/bgs_%s.png",DATA_DIR,asset_eras[d.era]),fmt.tprintf("%shd/bgs/bgs_%s.json",DATA_DIR,asset_eras[d.era]),fmt.tprintf("%s_0",era))
 if terrain.texture==nil || len(terrain.frames)==0 {destroy_sprite_atlas(&terrain);return "Could not load the selected Warcraft I terrain graphics."}
 defer destroy_sprite_atlas(&terrain)
 frames:=make([dynamic]sdl.FRect,len(terrain.frames));success:=false
 defer {if !success {delete(frames)}}
 for &frame,i in frames {if found,ok:=terrain.frames[fmt.tprintf("%s_%d",era,i)];ok {frame=found}}
 tiles:=editor_tiles_for_era(era,frames[:]);defer {if !success {delete(tiles)}}
 if len(tiles)==0 {return "No terrain palette is available for that tileset."}
 building_era:="swamp" if d.era==1 else "forest"
 buildings:=load_sprite_atlas(r,fmt.tprintf("%shd/units/units_%s_sprites.png",DATA_DIR,building_era),fmt.tprintf("%shd/units/units_%s_sprites.json",DATA_DIR,building_era),"other/mine.grp/mine_0")
 defer {if !success {destroy_sprite_atlas(&buildings)}}
 if buildings.texture==nil {return "Could not load the selected Warcraft I building graphics."}
 if convert {for tile,i in d.tiles {
  found:=false;for candidate in tiles {if candidate.id&0x7ff==tile&0x7ff && candidate.flags&0xfff0==d.flags[i]&0xfff0 {found=true;break}}
  if !found {return "This map uses terrain that cannot be mapped safely to the selected tileset."}
 }}
 old_era,old_frames:=current_scenario.era,terrain_frames
 current_scenario.era=era;terrain_frames=frames
 if error:=editor_validate(data,d);error!="" {current_scenario.era=old_era;terrain_frames=old_frames;return error}
 old_tables:=editor_detach_tables()
 if !load_native_terrain_tables() {editor_restore_tables(old_tables);current_scenario.era=old_era;terrain_frames=old_frames;return "Could not load the selected Warcraft I connection tables."}
 editor_free_tables(old_tables)
 delete(a.tiles);a.tiles=tiles
 if terrain_atlas!=nil {sdl.DestroyTexture(terrain_atlas)}
 terrain_atlas=terrain.texture;terrain.texture=nil
 _=sdl.SetTextureScaleMode(terrain_atlas,.LINEAR);_=sdl.SetTextureBlendMode(terrain_atlas,sdl.BLENDMODE_BLEND)
 delete(old_frames);destroy_sprite_atlas(&building_sprites);building_sprites=buildings
 b.tiles=a.tiles[:];b.kinds=a.kinds[:];success=true;return ""
}
