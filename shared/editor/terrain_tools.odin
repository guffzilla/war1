package editor

import maps "../maps"

// Rasterize between mouse samples so a fast drag cannot leave unpainted gaps.
terrain_stroke :: proc(d: ^maps.Document,a,z: [2]int,brush: int,mirror: bool) -> [dynamic][2]int {
 points:=make([dynamic][2]int,0,0,context.temp_allocator)
 seen:=make([]bool,len(d.tiles),context.temp_allocator)
 x,y:=a.x,a.y;dx,dy:=abs(z.x-a.x),-abs(z.y-a.y)
 sx,sy:=1 if a.x<z.x else -1,1 if a.y<z.y else -1
 error:=dx+dy
 for {
  for yy in y-brush/2..=y+brush/2 {for xx in x-brush/2..=x+brush/2 {
   if xx<0 || yy<0 || xx>=d.width || yy>=d.height {continue}
   for side in 0..<(2 if mirror else 1) {
    px:=d.width-1-xx if side==1 else xx;index:=yy*d.width+px
    if !seen[index] {seen[index]=true;append(&points,[2]int{px,yy})}
   }
  }}
  if x==z.x && y==z.y {break}
  twice:=error*2
  if twice>=dy {error+=dy;x+=sx}
  if twice<=dx {error+=dx;y+=sy}
 }
 return points
}

terrain_rectangle :: proc(d: ^maps.Document,a,z: [2]int,mirror: bool) -> [dynamic][2]int {
 points:=make([dynamic][2]int,0,0,context.temp_allocator)
 for y in max(0,min(a.y,z.y))..=min(d.height-1,max(a.y,z.y)) {for x in max(0,min(a.x,z.x))..=min(d.width-1,max(a.x,z.x)) {
  append(&points,[2]int{x,y});if mirror {append(&points,[2]int{d.width-1-x,y})}
 }}
 return points
}

// Four-neighbor fill treats Warcraft II's randomized variants as one CV4
// group; Warcraft I uses its terrain flags. Roads and walls separate regions.
terrain_flood :: proc(d: ^maps.Document,x,y: int,mirror: bool) -> [dynamic][2]int {
 points:=make([dynamic][2]int,0,0,context.temp_allocator)
 if x<0 || y<0 || x>=d.width || y>=d.height {return points}
 seen:=make([]bool,len(d.tiles),context.temp_allocator)
 tile,flags:=d.tiles[y*d.width+x],d.flags[y*d.width+x]
 seen[y*d.width+x]=true;append(&points,[2]int{x,y})
 for cursor:=0;cursor<len(points);cursor+=1 {
  p:=points[cursor]
  for offset in ([][2]int{{-1,0},{0,-1},{1,0},{0,1}}) {
   xx,yy:=p.x+offset.x,p.y+offset.y
   if xx<0 || yy<0 || xx>=d.width || yy>=d.height {continue}
   index:=yy*d.width+xx
   if seen[index] {continue};seen[index]=true
   if d.flags[index]!=flags || d.game_id=="warcraft2" && d.tiles[index]>>4!=tile>>4 {continue}
   append(&points,[2]int{xx,yy})
  }
 }
 if mirror {n:=len(points);for i in 0..<n {p:=points[i];append(&points,[2]int{d.width-1-p.x,p.y})}}
 return points
}

paint_terrain_points :: proc(b: Backend,d: ^maps.Document,points: [][2]int,tile: Tile,owner: int,automatic: bool,stroke: ^Edit) -> string {
 if b.paint_terrain!=nil && automatic {
  changes,error:=b.paint_terrain(b.data,d,points,tile,owner)
  if error!="" {return error}
  append(&stroke.cells,..changes);return ""
 }
 if b.game_id=="warcraft1" {
  for p in points {if d.flags[p.y*d.width+p.x]&15!=tile.flags&15 {return "Erase existing roads or walls before painting across them. Use R/W to add connected roads or walls."}}
 }
 if tile.flags&12!=0 && owner>=8 {return "Choose a player before painting walls."}
 for point in points {
  index:=point.y*d.width+point.x
  next_owner:=u8(owner) if tile.flags&12!=0 else u8(0)
  if d.tiles[index]!=tile.id || d.flags[index]!=tile.flags || d.wall_owners[index]!=next_owner {
   append(&stroke.cells,Cell_Change{index,{d.tiles[index],d.flags[index]},tile,d.wall_owners[index],next_owner})
   d.tiles[index]=tile.id;d.flags[index]=tile.flags;d.wall_owners[index]=next_owner
  }
 }
 return ""
}
