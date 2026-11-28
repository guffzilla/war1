package warcraft2

NATIVE_WAYPOINT_CAPACITY :: 20
NATIVE_WAYPOINT_DX :: [8]int{0,1,1,1,0,-1,-1,-1}
NATIVE_WAYPOINT_DY :: [8]int{-1,-1,0,1,1,1,0,-1}
// 008415c8: combine, swap, diagonal insertion, no-op and loop rejection.
NATIVE_WAYPOINT_SIMPLIFY :: [64]u8{
 8,9,1,2,64,6,7,9,8,8,8,130,2,64,0,128,
 1,9,8,9,3,4,64,0,2,130,8,8,8,132,4,64,
 64,2,3,9,8,9,5,6,6,64,4,132,8,8,8,134,
 7,0,64,4,5,9,8,9,8,128,0,64,6,134,8,8,
}

Native_Waypoint_Grid :: struct {
 width,height,sx,sy,gx,gy,request_x,request_y,step:int,
 mask:u16,
 sqm:[]u16,
 links:[]u8,
 ignore_ground_occupancy:[]bool,
 target:Native_Waypoint_Target,
 line_x,line_y,line_direction,line_steps:int,
}

native_waypoint_inside :: proc(g:^Native_Waypoint_Grid,x,y:int) -> bool {return x>=0 && y>=0 && x<g.width && y<g.height}
native_waypoint_advance :: proc(g:^Native_Waypoint_Grid,x,y,direction:int) -> (int,int) {
 dx,dy:=NATIVE_WAYPOINT_DX,NATIVE_WAYPOINT_DY
 return x+dx[direction]*g.step,y+dy[direction]*g.step
}
native_waypoint_flags :: proc(g:^Native_Waypoint_Grid,x,y:int,ignore_occupant:bool) -> u16 {
 if !native_waypoint_inside(g,x,y) {return 0xffff}
 i:=y*g.width+x;flags:=g.sqm[i]
 // The entry wrapper resolves 004ec530's pointer/relationship predicate.
 // Ray/edge searches may ignore occupancy; simplification never does.
 if ignore_occupant && i<len(g.ignore_ground_occupancy) && g.ignore_ground_occupancy[i] {flags&=0xfeff}
 return flags
}

// 004ebf50: direct ray, including scratch markers and the 20-entry limit.
native_waypoint_line :: proc(g:^Native_Waypoint_Grid,preserve:u16,mark:u8) -> bool {
 g.line_steps=0;g.line_x,g.line_y=g.sx,g.sy
 line:=projectile_line_init(g.sx,g.sy,g.gx,g.gy)
 dx,dy:=0,0;xs,ys:=NATIVE_WAYPOINT_DX,NATIVE_WAYPOINT_DY
 for _ in 0..<4096 {
  dx,dy=projectile_vector_step(&line)
  direction:=0;for i in 0..<8 {if xs[i]==dx && ys[i]==dy {direction=i;break}}
  g.line_direction=direction
  if !native_waypoint_inside(g,g.line_x,g.line_y) {return false}
  g.links[g.line_y*g.width+g.line_x]=u8(direction)|mark
  nx,ny:=g.line_x+dx*g.step,g.line_y+dy*g.step
  if native_waypoint_flags(g,nx,ny,true)&g.mask!=0 {
   i:=g.line_y*g.width+g.line_x;g.sqm[i]=(g.sqm[i]|0x2000)&preserve
   for nx!=g.gx || ny!=g.gy {
    if !native_waypoint_inside(g,nx,ny) {return false}
    i=ny*g.width+nx;g.sqm[i]=(g.sqm[i]|0x8000)&preserve
    dx,dy=projectile_vector_step(&line);nx+=dx*g.step;ny+=dy*g.step
   }
   return false
  }
  g.line_x,g.line_y=nx,ny;g.line_steps+=1
  if g.line_steps>=NATIVE_WAYPOINT_CAPACITY || nx==g.gx && ny==g.gy {return true}
 }
 return false
}

// 004ec1c0 marks the requested point or the actual target's whole footprint.
native_waypoint_mark_goal :: proc(g:^Native_Waypoint_Grid,preserve:u16) {
 left,right,top,bottom:=g.gx-1,g.gx+1,g.gy-1,g.gy+1
 if g.target.present {left,right,top,bottom=g.target.x-1,g.target.x+g.target.w,g.target.y-1,g.target.y+g.target.h}
 if g.step==2 {left&=~int(1);right=(right+1)&~int(1);top&=~int(1);bottom=(bottom+1)&~int(1)}
 // Out-of-map probes have no side effects in 004ec1c0. Clip iteration as
 // well as writes so malformed footprint metadata cannot make an unbounded loop.
 left,top=max(0,left),max(0,top);right,bottom=min(g.width-1,right),min(g.height-1,bottom)
 for y:=top;y<=bottom;y+=g.step {for x:=left;x<=right;x+=g.step {
  if native_waypoint_inside(g,x,y) {i:=y*g.width+x;g.sqm[i]=(g.sqm[i]|0x8000)&preserve}
 }}
}

// 004ebef0 clears a linked path without changing the retained unit cache.
native_waypoint_wipe :: proc(g:^Native_Waypoint_Grid,start_x,start_y:int) {
 x,y:=start_x,start_y
 for _ in 0..<g.width*g.height*8 {
  if !native_waypoint_inside(g,x,y) {return}
  i:=y*g.width+x;direction:=g.links[i];if direction==255 {return}
  g.links[i]=255;if direction>=8 {return}
  x,y=native_waypoint_advance(g,x,y,int(direction))
 }
}

// 004ecb30: one of the two edge-follow searches, bounded to 50 visits.
native_waypoint_follow :: proc(g:^Native_Waypoint_Grid,turn:int) -> (int,int,bool) {
 x,y,direction:=g.line_x,g.line_y,g.line_direction
 for _ in 0..<50 {
  direction=(direction+turn)&7;first:=direction
  nx,ny:=0,0;flags:=u16(0)
  for {
   nx,ny=native_waypoint_advance(g,x,y,direction)
   if !native_waypoint_inside(g,nx,ny) {return 0,0,false}
   flags=native_waypoint_flags(g,nx,ny,true)
   if flags&g.mask==0 {break}
   direction=(direction+turn)&7
   if direction==first {return 0,0,false}
  }
  if flags&0x2000!=0 {return 0,0,false}
  i:=y*g.width+x
  if g.links[i]!=255 {native_waypoint_wipe(g,x,y)}
  g.links[i]=u8(direction)
  if flags&0x8000!=0 {return nx,ny,true}
  adjacent:=(direction+turn)&7
  ax,ay:=native_waypoint_advance(g,x,y,adjacent)
  if native_waypoint_inside(g,ax,ay) && g.sqm[ay*g.width+ax]&0x8000!=0 {return x,y,true}
  x,y=nx,ny;direction=(direction-turn*3)&7
 }
 return 0,0,false
}

// 004ebe20 repeats the goal getter, before navigation-grid snapping.
native_waypoint_progress :: proc(g:^Native_Waypoint_Grid,x,y:int) -> int {
 if x==g.sx && y==g.sy {return 0}
 dx,dy:=abs(g.request_x-x),abs(g.request_y-y)
 oldx,oldy:=abs(g.gx-g.sx),abs(g.gy-g.sy)
 if max(dx,dy)<max(oldx,oldy) {return max(dx,dy)}
 if max(dx,dy)==max(oldx,oldy) && min(dx,dy)<min(oldx,oldy) {return min(dx,dy)}
 return 0
}

// 004ec2a0 repeatedly simplifies links until a pass makes no changes.
native_waypoint_simplify :: proc(g:^Native_Waypoint_Grid,end_x,end_y:int) -> int {
 table:=NATIVE_WAYPOINT_SIMPLIFY
 for _ in 0..<g.width*g.height*4 {
  changed:=false;count,x,y:=0,g.sx,g.sy
  for _ in 0..<g.width*g.height*8 {
   if x==end_x && y==end_y {break}
   if !native_waypoint_inside(g,x,y) {return -1}
   i:=y*g.width+x;a:=g.links[i];if a>=8 {return -1}
   count+=1;nx,ny:=native_waypoint_advance(g,x,y,int(a))
   if nx==end_x && ny==end_y {break}
   if !native_waypoint_inside(g,nx,ny) {return -1}
   j:=ny*g.width+nx;b:=g.links[j];if b>=8 {return -1}
   op:=table[int(a)*8+int(b)]
   if op&0x40!=0 {return -1}
   if op&0x80!=0 || op==9 {
    d:=int(op&0x7f);if op==9 {d=int(b)}
    cx,cy:=native_waypoint_advance(g,x,y,d)
    if native_waypoint_inside(g,cx,cy) && g.sqm[cy*g.width+cx]&g.mask==0 && g.links[cy*g.width+cx]==255 {
     g.links[i]=u8(d);g.links[cy*g.width+cx]=a if op==9 else u8(d);g.links[j]=255
     changed=true;x,y=cx,cy
    } else {x,y=nx,ny}
   } else if op<8 {
    g.links[i]=op;g.links[j]=255;changed=true
    x,y=native_waypoint_advance(g,nx,ny,int(b))
   } else {x,y=nx,ny}
  }
  if !changed {return count}
 }
 return -1
}

// 004ec5e0 copies at most 20 directions and discards the remaining links.
native_waypoint_store :: proc(g:^Native_Waypoint_Grid,count:int,cache:^[NATIVE_WAYPOINT_CAPACITY]u8) {
 x,y:=g.sx,g.sy
 for i in 0..<NATIVE_WAYPOINT_CAPACITY {
  if i>=count || !native_waypoint_inside(g,x,y) {cache[i]=255;continue}
  cell:=y*g.width+x;direction:=g.links[cell]
  cache[i]=direction;g.links[cell]=255
  if direction>=8 {return}
  x,y=native_waypoint_advance(g,x,y,int(direction))
 }
 native_waypoint_wipe(g,x,y)
}

// 004ec9c0, called inside 004ec6b0. No A* fallback is used here.
native_waypoint_build :: proc(g:^Native_Waypoint_Grid,cache:^[NATIVE_WAYPOINT_CAPACITY]u8) {
 if native_waypoint_line(g,0xffff,0) {native_waypoint_store(g,g.line_steps,cache);return}
 cost:=-1
 x,y,found:=native_waypoint_follow(g,-1)
 if found {
  progress:=native_waypoint_progress(g,x,y)
  if progress!=0 {
   length:=native_waypoint_simplify(g,x,y)
   if length>0 {native_waypoint_store(g,length,cache);cost=length+progress;if cost<8 {return}}
  }
 }
 native_waypoint_wipe(g,g.sx,g.sy)
 _=native_waypoint_line(g,0xffff,0)
 x,y,found=native_waypoint_follow(g,1)
 if found {
  progress:=native_waypoint_progress(g,x,y)
  if progress!=0 {
   length:=native_waypoint_simplify(g,x,y)
   if length>0 && (cost==-1 || length+progress<cost) {native_waypoint_store(g,length,cache);return}
  }
 }
 native_waypoint_wipe(g,g.sx,g.sy)
 if cost!=-1 {return}
 _=native_waypoint_line(g,0xffff,0)
 native_waypoint_store(g,g.line_steps,cache)
}

// Waypoint construction after entry-policy resolution. occupied identifies
// cells whose 0x100 bit may be ignored by the ray/edge searches. Runtime
// callers resolve 004ec530 with initialized relationship rows first. Historical
// zero-row fixtures pass all ground pointers; that is not a live-match default.
// Scratch flags/links are private. after optionally exposes the original SQM
// cleanup result to differential checks without mutating runtime terrain.
native_transport_waypoint_cache :: proc(world:^Pud,occupied:[]bool,sx,sy,tx,ty:int,mask:u16,coarse:bool,after:[]u16=nil,target:Native_Waypoint_Target={}) -> ([NATIVE_WAYPOINT_CAPACITY]u8,bool) {
 cache:[NATIVE_WAYPOINT_CAPACITY]u8;for &d in cache {d=255}
 if world.width<=0 || world.height<=0 || len(world.terrain_flags)!=world.width*world.height || sx<0 || sy<0 || tx<0 || ty<0 || sx>=world.width || tx>=world.width || sy>=world.height || ty>=world.height || coarse && ((sx|sy)&1)!=0 {return cache,false}
 sqm:=make([]u16,len(world.terrain_flags));defer delete(sqm);copy(sqm,world.terrain_flags)
 links:=make([]u8,len(sqm));defer delete(links);for &d in links {d=255}
 g:=Native_Waypoint_Grid{width=world.width,height=world.height,sx=sx,sy=sy,gx=tx,gy=ty,request_x=tx,request_y=ty,step=2 if coarse else 1,mask=mask,sqm=sqm,links=links,ignore_ground_occupancy=occupied,target=target}
 if coarse {g.gx&=~int(1);g.gy&=~int(1)}
 native_waypoint_mark_goal(&g,0xffff)
 native_waypoint_build(&g,&cache)
 _=native_waypoint_line(&g,0x5fff,255)
 native_waypoint_mark_goal(&g,0x5fff)
 copy(after,g.sqm)
 return cache,cache[0]!=255
}
