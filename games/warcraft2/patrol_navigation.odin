package warcraft2

// 004d8860 writes +90/+94 before clipping +84, and clears +8e with
// its 16-bit write of remembered order 5. Ground kinds pass this predicate;
// the two-axis restriction belongs to the original coarse movers.
native_patrol_remembers :: proc(flags:u32,dx,dy:int,enhanced:bool) -> bool {
 return enhanced && (flags&10==0 || abs(dx)>1 && abs(dy)>1)
}
Native_Patrol_Resume :: struct {resume:bool,cooldown:u8}
native_patrol_resume :: proc(cooldown:u8,enhanced:bool) -> Native_Patrol_Resume {
 if enhanced && cooldown==0 {return {resume=true,cooldown=40}}
 return {cooldown=cooldown}
}

// Unlike restoring a fixed pair of requested endpoints, 004a9f30 reissues
// +6c and 004d8860 records the *current* position as the next return point.
match_patrol_arrive :: proc(m:^Match_State,index:int) {
 attack:=&m.attacks[index]
 x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 gx,gy:=int(attack.origin_x),int(attack.origin_y)
 attack.origin_x,attack.origin_y=i16(x),i16(y)
 attack.goal_x,attack.goal_y=i16(gx),i16(gy)
 attack.returning=!attack.returning;attack.resume_cooldown=0
 route,valid:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,index,gx,gy,5)
 move_order_clear(&m.orders[index]);m.orders[index]=route
 attack.point_idle=!valid;attack.resume_pending=false
}

match_patrol_finish :: proc(m:^Match_State,index:int,queued,reached:bool) {
 move_order_clear(&m.orders[index])
 _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2)
 attack:=&m.attacks[index]
 attack.point_idle=true;attack.resume_pending=queued
 if reached {match_patrol_arrive(m,index)}
}

match_patrol_resume :: proc(m:^Match_State,index:int) {
 attack:=&m.attacks[index]
 if attack.point_idle && !attack.resume_pending {return}
 if attack.resume_pending {
  resume:=native_patrol_resume(attack.resume_cooldown,NATIVE_ENHANCED_ORDERS)
  attack.resume_pending=false
  if !resume.resume {attack.point_idle=true;return}
  attack.resume_cooldown=resume.cooldown
 }
 // 004d8bd0 restores +6c from +90, retaining both remembered coordinates;
 // 004d9b60 clips the active goal again from the post-combat position.
 route,valid:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,index,int(attack.goal_x),int(attack.goal_y),5)
 move_order_clear(&m.orders[index]);m.orders[index]=route
 attack.point_idle=!valid
}
