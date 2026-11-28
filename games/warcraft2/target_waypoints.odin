package warcraft2

Native_Waypoint_Target :: struct {
 present:bool,
 x,y,w,h:int,
 flags:u32,
}

// 004c3c80/004c3c10 select 004c3a70's footprint anchor or 004c3b00's
// region-matching corner for ground units approaching a flagged shore building.
// raw_x/raw_y are the existing +84 coordinates; mobile targets leave them alone.
native_waypoint_target_goal :: proc(world:^Pud,moving_flags:u32,sx,sy,raw_x,raw_y:int,target:Native_Waypoint_Target) -> (int,int) {
 if !target.present || target.flags&0x20==0 {return raw_x,raw_y}
 x,y:=target.x,target.y
 if moving_flags&10!=0 || target.flags&0x10000==0 {return native_build_goal_snap(sx,sy,x,y,target.w,target.h)}
 if len(world.region_ids)!=world.width*world.height || sx<0 || sy<0 || sx>=world.width || sy>=world.height {return x,y}
 region:=world.region_ids[sy*world.width+sx]
 if x>=0 && y>=0 && x<world.width && y<world.height && world.region_ids[y*world.width+x]==region {return x,y}
 // 0083a3a4 = {-1,0}: right/bottom corners are examined first.
 for xx in ([2]int{x+target.w-1,x}) {for yy in ([2]int{y+target.h-1,y}) {
  if xx>=0 && yy>=0 && xx<world.width && yy<world.height && world.region_ids[yy*world.width+xx]==region {return xx,yy}
 }}
 return x,y
}

// 004d9420 for ground attack orders 9/12, whose range entry is FE and
// therefore comes from 004ee660. No ship/coarse-grid range addition applies.
native_ground_target_attack_arrival :: proc(world:^Pud,moving_flags:u32,sx,sy,attack_range:int,target:Native_Waypoint_Target) -> (bool,int,int) {
 gx,gy:=native_waypoint_target_goal(world,moving_flags,sx,sy,target.x,target.y,target)
 return max(abs(gx-sx),abs(gy-sy))<=attack_range,gx,gy
}

// 004f03b0. Enhanced non-player owners use the aggregate visibility byte.
native_target_visible_to_owner :: proc(visible:u8,owner:u8,enhanced:bool) -> bool {
 if enhanced && owner>7 {return visible!=0}
 return visible&u8(u32(1)<<(owner&31))!=0
}

// Target portion of 004d9e40, after its moving-type eligibility check.
native_pursuit_target_valid :: proc(moving_flags:u32,present,dead,visible:bool) -> bool {
 return moving_flags&0x1f!=0 && (!present || !dead && visible)
}
