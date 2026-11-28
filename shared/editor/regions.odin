package editor

import maps "../maps"

Region_Clipboard :: struct {
 era,width,height: int,
 tiles,flags: []u16,
 wall_owners: []u8,
 units: [dynamic]maps.Entity,
 roads,walls: [dynamic]maps.Line,
}
free_region :: proc(c: ^Region_Clipboard) {delete(c.tiles);delete(c.flags);delete(c.wall_owners);delete(c.units);delete(c.roads);delete(c.walls);c^={}}

region_lines :: proc(lines: []maps.Line,left,top,width,height: int,inside: bool) -> [dynamic]maps.Line {
 out:=make([dynamic]maps.Line)
 // Normalize to one owner per cell, retaining the last authored segment.
 owners: [128*128]int;for &owner in owners {owner=-1}
 for line in lines {
  x,y:=line.x1,line.y1;dx:=1 if line.y2<=line.y1 else 0;dy:=1 if line.y2>line.y1 else 0
  for {
   if x>=0 && y>=0 && x<128 && y<128 {owners[y*128+x]=line.owner}
   x+=dx;y+=dy;if x>line.x2 || y>line.y2 {break}
  }
 }
 for owner,i in owners {if owner<0 {continue};x,y:=i%128,i/128
  contained:=x>=left && y>=top && x<left+width && y<top+height
  if contained==inside {xx,yy:=x-left if inside else x,y-top if inside else y;append(&out,maps.Line{xx,yy,xx,yy,owner})}
 }
 return out
}

copy_region :: proc(b: Backend,d: ^maps.Document,a,z: [2]int) -> (Region_Clipboard,string) {
 left,top:=min(a.x,z.x),min(a.y,z.y);width,height:=abs(z.x-a.x)+1,abs(z.y-a.y)+1
 if left<0 || top<0 || left+width>d.width || top+height>d.height {return {},"The area must stay inside the map."}
 out:=Region_Clipboard{era=d.era,width=width,height=height,tiles=make([]u16,width*height),flags=make([]u16,width*height),wall_owners=make([]u8,width*height)}
 success:=false;defer {if !success {free_region(&out)}}
 for e in d.units {
  k:=kind_for(b,e.kind);touches:=e.x<left+width && e.x+k.w>left && e.y<top+height && e.y+k.h>top
  if !touches {continue}
  if e.x<left || e.y<top || e.x+k.w>left+width || e.y+k.h>top+height {return {},"Expand the area to include each intersected object's entire footprint."}
  relative:=e;relative.x-=left;relative.y-=top;append(&out.units,relative)
 }
 for y in 0..<height {for x in 0..<width {
  src:=(top+y)*d.width+left+x;dst:=y*width+x
  out.tiles[dst]=d.tiles[src];out.flags[dst]=d.flags[src]
  if len(d.wall_owners)==len(d.tiles) {out.wall_owners[dst]=d.wall_owners[src]}
 }}
 if b.game_id=="warcraft1" {out.roads=region_lines(d.roads[:],left,top,width,height,true);out.walls=region_lines(d.walls[:],left,top,width,height,true)}
 success=true;return out,""
}

paste_region :: proc(b: Backend,d: ^maps.Document,c: ^Region_Clipboard,x,y: int,stroke: ^Edit,remove_objects: bool=false) -> string {
 if c.era!=d.era {return "Copy an area from the current tileset before pasting."}
 if c.width<1 || c.height<1 || x<0 || y<0 || x+c.width>d.width || y+c.height>d.height {return "The whole copied area must fit inside the map."}
 candidate:=d^
 candidate.tiles=make([]u16,len(d.tiles));copy(candidate.tiles,d.tiles)
 candidate.flags=make([]u16,len(d.flags));copy(candidate.flags,d.flags)
 candidate.wall_owners=make([]u8,len(d.tiles));copy(candidate.wall_owners,d.wall_owners)
 candidate.units=copy_units(d.units[:]);candidate.roads=copy_lines(d.roads[:]);candidate.walls=copy_lines(d.walls[:])
 defer {delete(candidate.tiles);delete(candidate.flags);delete(candidate.wall_owners);delete(candidate.units);delete(candidate.roads);delete(candidate.walls)}
 if remove_objects {for i:=len(candidate.units)-1;i>=0;i-=1 {e:=candidate.units[i];k:=kind_for(b,e.kind);if e.x>=x && e.y>=y && e.x+k.w<=x+c.width && e.y+k.h<=y+c.height {ordered_remove(&candidate.units,i)}}}
 for yy in 0..<c.height {for xx in 0..<c.width {
  src:=yy*c.width+xx;dst:=(y+yy)*d.width+x+xx
  candidate.tiles[dst]=c.tiles[src];candidate.flags[dst]=c.flags[src];candidate.wall_owners[dst]=c.wall_owners[src]
 }}
 if b.game_id=="warcraft1" {
  delete(candidate.roads);delete(candidate.walls)
  candidate.roads=region_lines(d.roads[:],x,y,c.width,c.height,false);candidate.walls=region_lines(d.walls[:],x,y,c.width,c.height,false)
  for lines,index in ([]([]maps.Line){c.roads[:],c.walls[:]}) {for line in lines {placed:=line;placed.x1+=x;placed.x2+=x;placed.y1+=y;placed.y2+=y;if index==0 {append(&candidate.roads,placed)} else {append(&candidate.walls,placed)}}}
 }
 if b.region_repair!=nil {if error:=b.region_repair(b.data,&candidate,x,y,c.width,c.height);error!="" {return error}}
 if error:=selection_paste(b,&candidate,c.units[:],x,y);error!="" && len(c.units)>0 {return error}
 for e,i in candidate.units {
  k:=kind_for(b,e.kind);touches:=e.x<x+c.width && e.x+k.w>x && e.y<y+c.height && e.y+k.h>y
  if touches && b.can_place!=nil {if error:=b.can_place(b.data,&candidate,e,i);error!="" {return error}}
 }
 if len(candidate.roads)>4096 || len(candidate.walls)>4096 {return "The pasted area exceeds the Warcraft I connection limit."}
 for _,i in d.tiles {
  if d.tiles[i]!=candidate.tiles[i] || d.flags[i]!=candidate.flags[i] || d.wall_owners[i]!=candidate.wall_owners[i] {
   append(&stroke.cells,Cell_Change{i,{d.tiles[i],d.flags[i]},{candidate.tiles[i],candidate.flags[i]},d.wall_owners[i],candidate.wall_owners[i]})
  }
 }
 stroke.objects=true;stroke.before=copy_units(d.units[:]);stroke.after=copy_units(candidate.units[:])
 if b.game_id=="warcraft1" {
  stroke.structures=true;stroke.before_roads=copy_lines(d.roads[:]);stroke.before_walls=copy_lines(d.walls[:]);stroke.after_roads=copy_lines(candidate.roads[:]);stroke.after_walls=copy_lines(candidate.walls[:])
  clear(&d.roads);append(&d.roads,..candidate.roads[:]);clear(&d.walls);append(&d.walls,..candidate.walls[:])
 }
 copy(d.tiles,candidate.tiles);copy(d.flags,candidate.flags);copy(d.wall_owners,candidate.wall_owners)
 clear(&d.units);append(&d.units,..candidate.units[:]);return ""
}
