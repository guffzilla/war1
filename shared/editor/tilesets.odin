package editor

import maps "../maps"
import sdl "vendor:sdl3"

// Prepare the converted terrain separately. The game-specific loader commits
// its renderer assets only after checking the whole candidate document.
convert_tileset :: proc(b: ^Backend,d: ^maps.Document,r: ^sdl.Renderer,era: int) -> (Edit,string) {
 if b.load_tileset==nil || era<0 || era>=len(b.tilesets) {return {},"That tileset is unavailable."}
 candidate:=d^;candidate.era=era
 candidate.tiles=make([]u16,len(d.tiles));copy(candidate.tiles,d.tiles)
 candidate.flags=make([]u16,len(d.flags));copy(candidate.flags,d.flags)
 candidate.wall_owners=make([]u8,len(d.tiles));copy(candidate.wall_owners,d.wall_owners)
 success:=false;defer {if !success {delete(candidate.tiles);delete(candidate.flags);delete(candidate.wall_owners)}}
 if error:=b.load_tileset(b.data,r,&candidate,b,true);error!="" {return {},error}
 change:=Edit{dimensions=true,tileset=true,before_era=d.era,after_era=era,before_width=d.width,before_height=d.height,after_width=d.width,after_height=d.height}
 change.before_tiles=copy_u16(d.tiles);change.before_flags=copy_u16(d.flags);change.before_wall_owners=copy_u8(d.wall_owners)
 change.after_tiles=copy_u16(candidate.tiles);change.after_flags=copy_u16(candidate.flags);change.after_wall_owners=copy_u8(candidate.wall_owners)
 delete(d.tiles);delete(d.flags);delete(d.wall_owners)
 d.tiles=candidate.tiles;d.flags=candidate.flags;d.wall_owners=candidate.wall_owners;d.era=era
 success=true;return change,""
}
