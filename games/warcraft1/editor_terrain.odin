package warcraft1

import editor "../../shared/editor"
import maps "../../shared/maps"

// The original forest depletion table specifies the neighboring tile changes
// when a tree is removed. It has no corresponding forest-placement operation.
editor_paint_terrain :: proc(data: rawptr,d: ^maps.Document,points: [][2]int,tile: editor.Tile,owner: int) -> ([]editor.Cell_Change,string) {
 if len(d.tiles)!=d.width*d.height || len(d.flags)!=d.width*d.height || len(d.wall_owners)!=d.width*d.height {return nil,"Warcraft I terrain is incomplete."}
 painted:=make([]bool,len(d.tiles),context.temp_allocator)
 for p in points {
  if p.x<0 || p.y<0 || p.x>=d.width || p.y>=d.height {return nil,"Terrain stroke extends outside the map."}
  if d.flags[p.y*d.width+p.x]&15!=tile.flags&15 {return nil,"Erase existing roads or walls before painting across them. Use R/W to add connected roads or walls."}
  painted[p.y*d.width+p.x]=true
 }
 old_width,old_height:=MAP_W,MAP_H;MAP_W,MAP_H=d.width,d.height;defer {MAP_W,MAP_H=old_width,old_height}
 old_tiles,old_flags,old_revision:=terrain_tiles,terrain_flags,world_revision
 defer {terrain_tiles=old_tiles;terrain_flags=old_flags;world_revision=old_revision}
 copy(terrain_tiles[:],d.tiles);copy(terrain_flags[:],d.flags)
 for p in points {
  index:=p.y*d.width+p.x
  if tile.flags&0x80==0 && terrain_flags[index]&0x80!=0 && native_tree_harvestable(index) {deplete_native_forest(p.x,p.y)}
  terrain_tiles[index]=tile.id;terrain_flags[index]=tile.flags
 }
 changes:=make([dynamic]editor.Cell_Change,0,0,context.temp_allocator)
 for current,i in terrain_tiles[:len(d.tiles)] {
  after_owner:=d.wall_owners[i]
  // Connection ownership is only changed on directly painted cells.
  if painted[i] {after_owner=u8(owner) if tile.flags&12!=0 else 0}
  if current!=d.tiles[i] || terrain_flags[i]!=d.flags[i] || after_owner!=d.wall_owners[i] {
   append(&changes,editor.Cell_Change{i,{d.tiles[i],d.flags[i]},{current,terrain_flags[i]},d.wall_owners[i],after_owner})
  }
 }
 for change in changes {d.tiles[change.index]=change.after.id;d.flags[change.index]=change.after.flags;d.wall_owners[change.index]=change.after_wall_owner}
 return changes[:],""
}
