package warcraft2

// 004ef080 changes +2f without resetting the interpreter, including before
// the first resource/Move order has reached 004ed950.
tanker_queue_stop :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,orders:[]Move_Order,index:int) -> bool {
 motion:=&motions[index];unit:=world.units[index]
 if !oil_tanker_kind(unit.kind) {return false}
 if motion.tanker_active || motion.tanker_hold>0 {motion.tanker_stop=true;return true}
 if motion.state!=2 && motion.state!=4 || motion.wait==0 || int(motion.pc)>=len(assets.script) {return false}
 x,y:=motion_tile_anchor(motion^,unit,assets)
 if ((x|y)&1)!=0 || int(motion.x)!=x*32+16 || int(motion.y)!=y*32+16 {return false}
 motion.tanker_active=true;motion.tanker_stop=true;motion.tanker_x,motion.tanker_y=i16(x),i16(y);motion.tanker_order=2
 motion.tanker_target=orders[index].native_target;motion.tanker_goal_x,motion.tanker_goal_y=orders[index].native_goal_x,orders[index].native_goal_y
 return true
}

tanker_motion_clear :: proc(m:^Native_Motion) {
 m.tanker_hold=0;m.tanker_active=false;m.tanker_stop=false;m.tanker_x=0;m.tanker_y=0;m.tanker_order=0;m.tanker_target=0;m.tanker_goal_x=0;m.tanker_goal_y=0
}

match_tanker_commit_order :: proc(m:^Match_State,index:int,code:u8) {
 motion:=&m.motions[index]
 motion.tanker_order=code;motion.tanker_stop=false;m.orders[index].native_pending=false
 motion.tanker_target=m.orders[index].native_target
 motion.tanker_goal_x,motion.tanker_goal_y=m.orders[index].native_goal_x,m.orders[index].native_goal_y
 _=native_motion_start(m.assets.script,motion,m.world.units[index].kind,4 if code==23 else 2)
 motion.wait=3
 if code==2 {
  if m.harvest_orders[index].active {m.harvest_orders[index].route_blocked=true}
  move_order_clear(&m.orders[index]);tanker_motion_clear(motion)
 }
}

match_navigation_script_tick :: proc(m:^Match_State,index:int) -> Motion_Result {
 state:=m.motions[index].state
 result:=native_unit_motion_tick(m.assets.script,&m.motions[index],m.world.units[index].kind,native_spell_motion_modifier(m.speed_modifiers[index]),m.harvest_orders[index].cargo_flags&0x20!=0)
 if result.events&MOTION_EVENT_SOUND!=0 {append(&m.sounds,Match_Sound{id=int(result.sound_id),source=index})}
 if m.trace_script_events {trace_motion_events(index,m.world.units[index].kind,state,result)}
 return result
}

// The native updater advances the interpreter first. Only its checkpoint may
// commit another order or reserve the next logical destination (004d9bb0).
match_tick_tanker_navigation :: proc(m:^Match_State,index:int) -> bool {
 motion:=&m.motions[index];order:=&m.orders[index];unit:=m.world.units[index]
 if motion.tanker_hold>0 {return true}
 if !motion.tanker_active {
  if !native_oil_point_route(unit,order^) && !(oil_tanker_kind(unit.kind) && motion.tanker_stop) || len(m.assets.script)<=int(unit.kind)*2+2 {return false}
  x,y:=motion_tile_anchor(motion^,unit,&m.assets)
  if ((x|y)&1)!=0 || int(motion.x)!=x*32+16 || int(motion.y)!=y*32+16 {return false}
  motion.tanker_active=true;motion.tanker_x,motion.tanker_y=i16(x),i16(y)
  motion.tanker_order=2 if order.native_pending || motion.tanker_stop else order.native_order
  motion.tanker_target=order.native_target;motion.tanker_goal_x,motion.tanker_goal_y=order.native_goal_x,order.native_goal_y
 }
 if order.native_pending {
  motion.tanker_target=order.native_target;motion.tanker_goal_x,motion.tanker_goal_y=order.native_goal_x,order.native_goal_y
 }
 result:=match_navigation_script_tick(m,index)
 if !result.valid {tanker_motion_clear(motion);match_harvest_route_finish(m,index,false);return true}
 if !result.checkpoint {return true}
 if motion.tanker_stop {match_tanker_commit_order(m,index,2);return true}
 if order.native_pending {match_tanker_commit_order(m,index,order.native_order);return true}
 code:=motion.tanker_order
 x,y:=int(motion.tanker_x),int(motion.tanker_y)
 target:=int(order.native_target)-1
 reached:=false
 if code==23 || code==24 {
  if !native_harvest_route_matches(m.harvest_orders[index],code,target) || target<0 || target>=len(m.alive) || !m.alive[target] {
   if code==24 && m.harvest_orders[index].source==.Oil {
    if motion.state==3 {_=native_motion_start(m.assets.script,motion,unit.kind,2);_=match_navigation_script_tick(m,index)}
    match_oil_retarget_delivery(m,index)
    if m.harvest_orders[index].active {
     // The selector does not depend on an approach path being available.
     task:=&m.harvest_orders[index];route,found:=plan_gold_harvest_leg(&m.world,&m.assets,m.motions,m.alive,index,task.depot,24)
     task.oil_route_pending=false
     if found {m.orders[index]=route;motion.sound=0;match_tanker_commit_order(m,index,24);return true}
    }
   } else {worker_harvest_cancel(&m.harvest_orders[index])}
   move_order_clear(order);match_tanker_commit_order(m,index,2);return true
  }
  gx,gy:int
  reached,gx,gy=native_resource_harvest_arrival(&m.world,m.assets.rules[unit.kind].flags,x,y,live_waypoint_target(&m.world,&m.assets,m.motions,target))
  order.native_goal_x,order.native_goal_y=i16(gx),i16(gy)
  motion.tanker_goal_x,motion.tanker_goal_y=i16(gx),i16(gy)
 } else {reached=max(abs(x-int(order.native_goal_x)),abs(y-int(order.native_goal_y)))<=1}
 if reached {
  gx,gy:=motion.tanker_goal_x,motion.tanker_goal_y
  if motion.state==3 {_=native_motion_start(m.assets.script,motion,unit.kind,4 if code==23 else 2);_=match_navigation_script_tick(m,index)}
  move_order_clear(order);tanker_motion_clear(motion)
  if code==23 || code==24 {match_commit_oil_entry(m,index,target,code==23);m.harvest_orders[index].oil_goal_x,m.harvest_orders[index].oil_goal_y=gx,gy}
  else {_=native_motion_start(m.assets.script,motion,unit.kind,2);motion.wait=3}
  return true
 }
 if len(order.path)==0 || order.next>=len(order.path) {
  policy:=match_waypoint_policy(m,index,4)
  if target>=0 {policy.target=live_waypoint_target(&m.world,&m.assets,m.motions,target)}
  navigation,status:=match_waypoint_flags(m);defer {delete(navigation);delete(status)}
  player_point_refill(&m.world,&m.assets,m.motions,m.alive,index,order,policy,navigation,status)
  if len(order.path)==0 {tanker_motion_clear(motion);match_point_finish(m,index,false);return true}
 }
 point:=order.path[order.next]
 if !transport_cell_clear(m,index,int(point.x),int(point.y)) {
  retry:=native_transport_blocked_retry(order.native_failures,transport_wait_for_moving_ally(m,index,int(point.x),int(point.y)))
  order.native_failures=retry.failures;order.native_wait=0;order.native_stop=retry.stop
  _=native_motion_start(m.assets.script,motion,unit.kind,3);motion.wait=retry.wait
  if retry.invalidate || retry.stop {delete(order.path);order.path=nil;order.next=0}
  if retry.stop {motion.tanker_stop=true}
  return true
 }
 dx,dy:=NATIVE_WAYPOINT_DX,NATIVE_WAYPOINT_DY
 for d in 0..<8 {if int(point.x)-x==dx[d]*2 && int(point.y)-y==dy[d]*2 {motion.direction=u8(d);break}}
 motion.tanker_x,motion.tanker_y=point.x,point.y
 m.world.units[index].x,m.world.units[index].y=u16(point.x),u16(point.y)
 order.next+=1
 if order.next>=len(order.path) {delete(order.path);order.path=nil;order.next=0}
 if motion.state!=3 {_=native_motion_start(m.assets.script,motion,unit.kind,3);_=match_navigation_script_tick(m,index)}
 return true
}

tanker_motion_valid :: proc(m:Native_Motion,kind:u8,width,height:int,projected:bool=false) -> bool {
 if m.tanker_hold>0 {
  return oil_tanker_kind(kind) && m.tanker_hold<=25 && m.wait==m.tanker_hold && m.state==2 && m.mine_entry_stage==0 && !m.tanker_active && m.tanker_x==0 && m.tanker_y==0 && m.tanker_order==0 && m.tanker_target==0 && m.tanker_goal_x==0 && m.tanker_goal_y==0 && m.direction<8
 }
 if !m.tanker_active {return !m.tanker_stop && m.tanker_x==0 && m.tanker_y==0 && m.tanker_order==0 && m.tanker_target==0 && m.tanker_goal_x==0 && m.tanker_goal_y==0}
 if !oil_tanker_kind(kind) || m.mine_entry_stage!=0 || m.tanker_x<0 || m.tanker_y<0 || int(m.tanker_x)>=width || int(m.tanker_y)>=height || ((m.tanker_x|m.tanker_y)&1)!=0 {return false}
 if m.state!=2 && m.state!=3 && m.state!=4 {return false}
 if m.tanker_order!=2 && m.tanker_order!=3 && m.tanker_order!=23 && m.tanker_order!=24 && !(projected && m.tanker_order==0) {return false}
 if m.tanker_target>10000 || m.tanker_order==0 && (m.tanker_stop || m.tanker_target!=0 || m.tanker_goal_x!=0 || m.tanker_goal_y!=0) {return false}
 if m.tanker_goal_x<0 || m.tanker_goal_y<0 || int(m.tanker_goal_x)>=width || int(m.tanker_goal_y)>=height || m.wait==0 || m.direction>=8 {return false}
 dx,dy:=int(m.tanker_x)*32+16-int(m.x),int(m.tanker_y)*32+16-int(m.y)
 if abs(dx)>64 || abs(dy)>64 || m.direction>=8 {return false}
 xs,ys:=NATIVE_WAYPOINT_DX,NATIVE_WAYPOINT_DY;vx,vy:=xs[m.direction],ys[m.direction]
 if vx==0 && dx!=0 || vy==0 && dy!=0 || dx*vx<0 || dy*vy<0 {return false}
 return vx==0 || vy==0 || abs(dx)==abs(dy)
}

game_save_tanker_navigation_valid :: proc(save:^Game_Save) -> bool {
 for motion,i in save.motions {
  if !tanker_motion_valid(motion,save.world.units[i].kind,save.world.width,save.world.height) {return false}
  if motion.tanker_hold>0 {
   if save.version<25 || !save.alive[i] || save.hit_points[i]<=0 || save.passenger_carriers[i]>=0 || save.attacks[i].active || save.build_orders[i].active || ((save.world.units[i].x|save.world.units[i].y)&1)!=0 || int(motion.x)!=int(save.world.units[i].x)*32+16 || int(motion.y)!=int(save.world.units[i].y)*32+16 {return false}
   continue
  }
  if !motion.tanker_active {continue}
  if save.version<24 || !save.alive[i] || save.hit_points[i]<=0 || save.passenger_carriers[i]>=0 || save.attacks[i].active || save.build_orders[i].active || motion.tanker_target>u32(len(save.world.units)) {return false}
  if save.world.units[i].x!=u16(motion.tanker_x) || save.world.units[i].y!=u16(motion.tanker_y) {return false}
  if !motion.tanker_stop && !native_oil_point_route(save.world.units[i],save.orders[i]) {return false}
  if motion.tanker_order==2 && !save.orders[i].native_pending && !motion.tanker_stop {return false}
 }
 return true
}

// Exit holds belong to the interpreter, so replacing a harvest task cannot cancel them.
match_advance_tanker_holds :: proc(match_state:^Match_State) {
    // Pre-25 saves stored this interpreter hold only in the economic task.
    for task,i in match_state.harvest_orders {if task.source==.Oil && task.exit_wait>0 && match_state.motions[i].tanker_hold==0 {
     match_state.motions[i].tanker_hold=task.exit_wait;match_state.motions[i].wait=task.exit_wait
    }}
    for &motion,i in match_state.motions {if motion.tanker_hold>0 {
     task:=&match_state.harvest_orders[i]
     if motion.tanker_hold==1 && task.source==.Oil && task.oil_route_pending && !motion.tanker_stop {
      // The exit callback already admitted this order from the parent's anchor.
      // Retain its clipped goal until the first committed arrival visit.
      target:=task.depot if task.phase==.To_Depot else task.mine
      // Admission occurred at exit, before a later target death. Preserve that
      // queued pointer through commit; the following checkpoint validates it.
      if target>=0 && target<len(match_state.world.units) {
       route:=Move_Order{active=true,native_point=true,native_pending=true,native_order=24 if task.phase==.To_Depot else 23,native_target=u32(target+1),native_goal_x=task.oil_goal_x,native_goal_y=task.oil_goal_y}
       move_order_clear(&match_state.orders[i]);match_state.orders[i]=route;task.oil_route_pending=false
       if task.phase==.Exiting_Depot {task.phase=.Returning}
      }
     }
     motion.tanker_hold-=1
     if match_state.harvest_orders[i].source==.Oil {match_state.harvest_orders[i].exit_wait=motion.tanker_hold}
     if motion.tanker_hold>0 {_=match_navigation_script_tick(match_state,i)}
    }}
}
