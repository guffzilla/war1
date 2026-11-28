package warcraft2

import editor "../../shared/editor"
import maps "../../shared/maps"

// Native editor terrain resolution: 0040d320 (CV4 matching), 0040e340
// (edge repair), 0040d760 (W/N/E/S propagation), and _rand at 004162c0.
// Edges are pairs ordered W, N, E, S. The bridge table is at 0044ce40.
EDITOR_TERRAIN_BRIDGES :: [100]u8{
 1,2,2,2,2,2,2,2,2,2, 1,2,4,4,4,4,4,4,4,4,
 4,4,3,4,4,4,4,4,4,4, 2,2,3,4,6,6,6,8,6,6,
 6,6,6,6,5,6,6,6,6,6, 4,4,4,4,5,6,7,4,9,10,
 6,6,6,6,6,6,7,6,6,6, 4,4,4,4,4,4,4,8,4,4,
 6,6,6,6,6,6,6,6,9,6, 6,6,6,6,6,6,6,6,6,10,
}
editor_tile_category :: proc(data: rawptr,tile: editor.Tile) -> int {
 a:=cast(^Editor_Assets)data
 edges,flags,ok:=editor_tile_meta(a.cv4,tile.id);if !ok {return 7}
 if flags&12!=0 {return 6}
 if flags&0x40!=0 {return 4}
 if flags&2!=0 {return 5}
 if flags&0x80!=0 {
  rock,forest:=false,false
  for corner in ([]int{0,1,4,5}) {rock=rock || edges[corner]==8;forest=forest || edges[corner]==7}
  return 3 if rock else 2 if forest else 7
 }
 return 1 if flags&1!=0 else 7
}
editor_tile_meta :: proc(cv4: []u8,tile: u16) -> (edges: [8]u8,flags: u16,ok: bool) {
 offset:=int(tile>>4)*42
 if offset+42>len(cv4) {return}
 copy(edges[:],cv4[offset+32:offset+40]);flags=u16le(cv4,offset+40);ok=true;return
}
editor_match_tile :: proc(a: ^Editor_Assets,edges: [8]u8,flags: u16) -> (u16,bool) {
 groups:=len(a.cv4)/42
 hint:=0
 if edges[0]==edges[1] && edges[4]==edges[5] && edges[2]==edges[3] && edges[6]==edges[7] {hint|=2}
 if edges[0]==edges[2] && edges[6]==edges[1] && edges[7]==edges[5] {hint|=1}
 group:=0
 if hint==3 {
  for g in 0..<groups {off:=g*42;if a.cv4[off+32]==edges[0] && (u16le(a.cv4,off+40)~flags)&12==0 {group=g;break}}
 } else if hint==1 || hint==2 {
  start:=groups
  pair_a,pair_b:=u8(0),u8(0)
  if hint==1 {
   for side in ([]int{0,4,2,6}) {if edges[side]!=edges[side+1] {pair_a,pair_b=edges[side],edges[side+1];break}}
  }
  for g:=16;g<groups;g+=16 {
   x,y:=a.cv4[g*42+32],a.cv4[g*42+33]
   if hint==2 && x==y || hint==1 && (x==pair_a && y==pair_b || x==pair_b && y==pair_a) {start=g;break}
  }
  for g in start..<groups {
   match:=true
   for i in 0..<8 {if hint==2 && i%2==1 {continue};if a.cv4[g*42+32+i]!=edges[i] {match=false;break}}
   if match {group=g;break}
  }
 }
 if group==0 {return 0,false}
 variants:=0
 for variants<16 && u16le(a.cv4,group*42+variants*2)!=0 {variants+=1}
 if variants==0 {return 0,false}
 a.terrain_rng=a.terrain_rng*0x343fd+0x269ec3
 variant:=int((a.terrain_rng>>16)&0x7fff)%variants
 return u16(group<<4|variant),true
}
editor_bridge_edge :: proc(value,a,b: u8) -> u8 {
 if value<1 || value>10 || a<1 || a>10 || b<1 || b>10 {return value}
 bridges:=EDITOR_TERRAIN_BRIDGES
 first:=bridges[int(a-1)*10+int(value-1)]
 if a==b || first==a || first==b {return first}
 second:=bridges[int(b-1)*10+int(value-1)]
 if second==a || second==b {return second}
 return value
}
editor_repair_edges :: proc(a: ^Editor_Assets,d: ^maps.Document,marked: []bool,index: int) -> (u16,bool) {
 edges,flags,valid:=editor_tile_meta(a.cv4,d.tiles[index]);if !valid {return 0,false}
 x,y:=index%d.width,index/d.width
 offsets:=[4][2]int{{-1,0},{0,-1},{1,0},{0,1}}
 opposite:=[4]int{4,6,0,2}
 fixed: [4]bool;wall:=false
 for offset,side in offsets {
  nx,ny:=x+offset.x,y+offset.y
  if nx<0 || ny<0 || nx>=d.width || ny>=d.height {continue}
  neighbor:=ny*d.width+nx
  if !marked[neighbor] {continue}
  source,source_flags,ok:=editor_tile_meta(a.cv4,d.tiles[neighbor]);if !ok {return 0,false}
  if flags&12!=0 && source_flags&12!=0 && (flags&12!=source_flags&12 || d.wall_owners[index]!=d.wall_owners[neighbor]) {continue}
  pair:=opposite[side];edges[side*2]=source[pair];edges[side*2+1]=source[pair+1];fixed[side]=true
  wall=wall || source[pair]==9 || source[pair]==10
 }
 tile,ok:=editor_match_tile(a,edges,flags);if ok {return tile,true}
 // First fallback extends adjacent fixed corners into each unfixed edge.
 if !fixed[0] {if wall {edges[0],edges[1]=6,6} else if fixed[1] {edges[0]=edges[2]} else if fixed[3] {edges[1]=edges[6]}}
 if !fixed[1] {if wall {edges[2],edges[3]=6,6} else if fixed[0] {edges[2]=edges[0]} else if fixed[2] {edges[3]=edges[4]}}
 if !fixed[2] {if wall {edges[4],edges[5]=6,6} else if fixed[1] {edges[4]=edges[3]} else if fixed[3] {edges[5]=edges[7]}}
 if !fixed[3] {if wall {edges[6],edges[7]=6,6} else if fixed[0] {edges[6]=edges[1]} else if fixed[2] {edges[7]=edges[5]}}
 tile,ok=editor_match_tile(a,edges,flags);if ok {return tile,true}
 // Native bridge fallback, in W/N/E/S order.
 if !fixed[0] {if fixed[1] {edges[1]=editor_bridge_edge(edges[1],edges[2],edges[3])} else if fixed[3] {edges[0]=editor_bridge_edge(edges[0],edges[6],edges[7])}}
 if !fixed[1] {if fixed[0] {edges[3]=editor_bridge_edge(edges[3],edges[0],edges[1])} else if fixed[2] {edges[2]=editor_bridge_edge(edges[2],edges[4],edges[5])}}
 if !fixed[2] {if fixed[1] {edges[5]=editor_bridge_edge(edges[5],edges[2],edges[3])} else if fixed[3] {edges[4]=editor_bridge_edge(edges[4],edges[6],edges[7])}}
 if !fixed[3] {if fixed[0] {edges[7]=editor_bridge_edge(edges[7],edges[0],edges[1])} else if fixed[2] {edges[6]=editor_bridge_edge(edges[6],edges[4],edges[5])}}
 tile,ok=editor_match_tile(a,edges,flags);if ok {return tile,true}
 if fixed[2] {edges[0],edges[1]=edges[2],edges[6]}
 if fixed[3] {edges[2],edges[3]=edges[0],edges[4]}
 if fixed[0] {edges[4],edges[5]=edges[3],edges[7]}
 if fixed[1] {edges[6],edges[7]=edges[1],edges[5]}
 return editor_match_tile(a,edges,flags)
}
editor_paint_terrain :: proc(data: rawptr,d: ^maps.Document,points: [][2]int,tile: editor.Tile,owner: int) -> ([]editor.Cell_Change,string) {
 a:=cast(^Editor_Assets)data
 _,seed_flags,valid:=editor_tile_meta(a.cv4,tile.id)
 if !valid {return nil,"Selected terrain has no native metadata."}
 wall_seed:=seed_flags&12!=0
 if wall_seed {
  expected_group:=12
  if seed_flags&12==12 {expected_group=11} else if seed_flags&12!=8 {return nil,"Unsupported Warcraft II wall type."}
  if int(tile.id>>4)!=expected_group {return nil,"Choose Human Wall or Orc Wall in the Walls category for automatic wall painting."}
 }
 if !wall_seed && seed_flags&0xc3==0 {return nil,"That tile is not a paintable native terrain type."}
 if wall_seed && (owner<0 || owner>=8) {return nil,"Assign walls to one of the eight Warcraft II players."}
 old_tiles,old_flags:=make([]u16,len(d.tiles),context.temp_allocator),make([]u16,len(d.flags),context.temp_allocator)
 old_owners:=make([]u8,len(d.wall_owners),context.temp_allocator)
 copy(old_tiles,d.tiles);copy(old_flags,d.flags);copy(old_owners,d.wall_owners)
 old_rng:=a.terrain_rng;success:=false
 defer {if !success {copy(d.tiles,old_tiles);copy(d.flags,old_flags);copy(d.wall_owners,old_owners);a.terrain_rng=old_rng}}
 marked:=make([]bool,len(d.tiles),context.temp_allocator)
 queue:=make([dynamic]int,0,64,context.temp_allocator)
 offsets:=[4][2]int{{-1,0},{0,-1},{1,0},{0,1}}
 opposite:=[4]int{4,6,0,2}
 for point in points {
  // Only queued cells were marked by the preceding stamp. Clearing that set
  // keeps area fills from scanning the entire map once for every painted cell.
  for index in queue {marked[index]=false};clear(&queue)
  start:=point.y*d.width+point.x
  if wall_seed {
   edges,_,_:=editor_tile_meta(a.cv4,tile.id)
   wall_edge:=edges[0]
   offsets:=[4][2]int{{-1,0},{0,-1},{1,0},{0,1}}
   for offset,side in offsets {
    nx,ny:=point.x+offset.x,point.y+offset.y
    if nx<0 || ny<0 || nx>=d.width || ny>=d.height {continue}
    neighbor:=ny*d.width+nx;_,neighbor_flags,ok:=editor_tile_meta(a.cv4,d.tiles[neighbor])
    if ok && neighbor_flags&12==seed_flags&12 && d.wall_owners[neighbor]==u8(owner) {edges[side*2],edges[side*2+1]=wall_edge,wall_edge}
   }
   resolved,found:=editor_match_tile(a,edges,seed_flags)
   if !found {return nil,"The selected wall shape has no matching Warcraft II tile."}
   d.tiles[start]=resolved
   _,resolved_flags,_:=editor_tile_meta(a.cv4,resolved);d.flags[start]=(d.flags[start]&0xff20)|(resolved_flags&0xdf)
   d.wall_owners[start]=u8(owner)
  } else {
   d.tiles[start]=tile.id;d.flags[start]=(d.flags[start]&0xff20)|(seed_flags&0xdf);d.wall_owners[start]=0
  }
  marked[start]=true;append(&queue,start)
  head:=0
  for head<len(queue) {
   index:=queue[head];head+=1;x,y:=index%d.width,index/d.width
   edges,_,ok:=editor_tile_meta(a.cv4,d.tiles[index]);if !ok {return nil,"Native terrain transition could not be resolved."}
   for offset,side in offsets {
    nx,ny:=x+offset.x,y+offset.y
    if nx<0 || ny<0 || nx>=d.width || ny>=d.height {continue}
    next:=ny*d.width+nx;if marked[next] {continue}
    neighbor,_,known:=editor_tile_meta(a.cv4,d.tiles[next]);if !known {return nil,"Map contains unknown terrain metadata."}
    pair:=opposite[side]
    if edges[side*2]==neighbor[pair] && edges[side*2+1]==neighbor[pair+1] {continue}
    resolved,found:=editor_repair_edges(a,d,marked,next)
    if !found {return nil,"Native transition combination is unavailable. Choose another terrain or switch to raw tiles with A."}
    d.tiles[next]=resolved;_,flags,_:=editor_tile_meta(a.cv4,resolved)
    d.flags[next]=(d.flags[next]&0xff20)|(flags&0xdf)
    marked[next]=true;append(&queue,next)
   }
  }
 }
 changes:=make([dynamic]editor.Cell_Change,0,0,context.temp_allocator)
 for current,i in d.tiles {if current!=old_tiles[i] || d.flags[i]!=old_flags[i] || d.wall_owners[i]!=old_owners[i] {append(&changes,editor.Cell_Change{i,{old_tiles[i],old_flags[i]},{current,d.flags[i]},old_owners[i],d.wall_owners[i]})}}
 success=true;return changes[:],""
}
