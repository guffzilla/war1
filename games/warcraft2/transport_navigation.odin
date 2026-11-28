package warcraft2

Transport_Retry :: struct { failures,wait:u8, invalidate,stop:bool }

// 004da080 for passive transports, without an aggressor or an AI forest target.
// The high nibble is incremented modulo 16. Attempt 15 clears it and queues
// idle; attempts 8..14 invalidate the cached path with a 15-visit delay.
native_transport_blocked_retry :: proc(prior:u8,wait_for_mover:bool) -> Transport_Retry {
 count:=(prior+1)&15
 if count==15 {return {failures=0,wait=15,stop=true}}
 if count>=8 {return {failures=count,wait=15,invalidate=true}}
 if wait_for_mover {return {failures=count,wait=15}}
 return {failures=count,wait=1,invalidate=true}
}

Transport_No_Route :: struct { order,movement:u8, queued,reissue:bool }

// Branch decisions in 004d9670/004d97d0, starting in shore class 3, with
// no available path. This helper
// reports queued versus immediate transitions; Arena's dispatcher cadence is
// separate from these routine-level decisions.
native_transport_no_route :: proc(order:u8,sqm:u16,x,y:int,unload,found_exit:bool) -> Transport_No_Route {
 even:=((x|y)&1)==0
 if order==31 {
  if even && sqm&0x40!=0 {return {order=2,movement=2,reissue=true}}
  return {order=32,movement=3,queued=!found_exit}
 }
 if sqm&2!=0 {return {order=29 if unload else 32,movement=3}}
 if even {return {order=2,movement=2}}
 return {order=32,movement=3}
}

transport_wait_for_moving_ally :: proc(m:^Match_State,index,x,y:int) -> bool {
 unit:=m.world.units[index]
 for other,i in m.world.units {
  if i==index || !m.alive[i] {continue}
  if transport_unit_sqm_bit(m,i)&transport_admission_mask(m,index)==0 {continue}
  ox,oy:=motion_tile_anchor(m.motions[i],other,&m.assets)
  w,h:=unit_footprint(&m.assets,other.kind)
  if x<ox || y<oy || x>=ox+w || y>=oy+h {continue}
  allied:=other.owner==unit.owner || other.owner<8 && m.offline_relationships[unit.owner][other.owner]!=0
  if !allied || m.motions[i].state!=3 || !m.orders[i].active || m.orders[i].next>=len(m.orders[i].path) || m.transport[i].route_failures!=0 || m.transport[i].route_wait!=0 {return false}
  if m.orders[i].native_point && (m.orders[i].native_failures!=0 || m.orders[i].native_wait!=0 || m.orders[i].native_stop) {return false}
  next:=m.orders[i].path[m.orders[i].next]
  cx,cy:=motion_tile_anchor(m.motions[index],unit,&m.assets)
  return int(next.x)!=cx || int(next.y)!=cy
 }
 return false
}

match_transport_route_unavailable :: proc(m:^Match_State,index:int) {
 state:=&m.transport[index]
 x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 decision:=native_transport_no_route(state.native_order,projectile_goal_sqm_flags(&m.world,x,y),x,y,state.action==.UNLOAD,false)
 if state.native_order!=30 && state.native_order!=31 {decision=native_transport_no_route(30,projectile_goal_sqm_flags(&m.world,x,y),x,y,false,false)}
 if decision.reissue {
  action,target,gx,gy:=state.action,state.target,int(state.goal_x),int(state.goal_y)
  state.native_order=2;state.departing=false
  if match_start_transport_move(m,index,gx,gy,action==.UNLOAD,target) && !state.route_pending {return}
  decision=native_transport_no_route(30,projectile_goal_sqm_flags(&m.world,x,y),x,y,false,false)
 }
 move_order_clear(&m.orders[index])
 target,failures:=state.target,state.route_failures
 transport_state_clear_intention(state);state.native_order=decision.order;state.route_failures=failures
 if decision.order==29 {state.action=.UNLOAD;state.target=target}
 _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2)
}

// The passive native waypoint planner supplies the retry decisions. Freeze
// the movement interpreter while blocked: keeping an old route is not licence
// to advance through the occupied tile. Full native checkpoint cadence remains
// a separate comparison from these counters/delays and no-route decisions.
match_transport_prepare_motion :: proc(m:^Match_State,index:int) -> bool {
 state:=&m.transport[index];order:=&m.orders[index]
 if state.action!=.DOCK && state.action!=.UNLOAD {
  // Legacy campaign transport tasks retain their separate representation.
  if order.active && order.next<len(order.path) {
   p:=order.path[order.next]
   if !move_point_clear(&m.world,&m.assets,m.motions,m.alive,index,int(p.x),int(p.y),int(order.movement_class) if order.custom_movement else -1) {
    reroute_move_order(&m.world,&m.assets,m.motions,m.alive,index,order)
    if !order.active || order.next>=len(order.path) {return true}
    p=order.path[order.next]
    return move_point_clear(&m.world,&m.assets,m.motions,m.alive,index,int(p.x),int(p.y),int(order.movement_class) if order.custom_movement else -1)
   }
  }
  return true
 }
 if state.route_wait>0 {state.route_wait-=1;if state.route_wait>0 {return false}}
 if state.route_stop {
  move_order_clear(order);transport_state_clear_intention(state)
  _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2)
  return false
 }
 if state.route_pending {
  next,phase,departing,gx,gy,valid:=transport_plan_destination(m,index,int(state.goal_x),int(state.goal_y))
  if !valid {match_transport_clear_intention(m,index);move_order_clear(order);_=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2);return false}
  move_order_clear(order);order^=next
  state.native_order=phase;state.departing=departing;state.goal_x,state.goal_y=i16(gx),i16(gy);state.route_step=transport_route_step(m,index,phase,gx,gy)
  x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
  state.route_pending=!next.active && (x!=gx || y!=gy) && phase!=32
  if state.route_pending {match_transport_route_unavailable(m,index);return false}
 }
 if !order.active || order.next>=len(order.path) {return true}
 blocked_x,blocked_y,clear:=transport_next_clear(m,index)
 if clear {return true}
 // Order 31's exit selector clears its retry word on each successful visit.
 if state.departing {state.route_failures=0}
 retry:=native_transport_blocked_retry(state.route_failures,transport_wait_for_moving_ally(m,index,blocked_x,blocked_y))
 state.route_failures=retry.failures;state.route_wait=retry.wait;state.route_stop=retry.stop
 _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,3)
 if retry.stop {move_order_clear(order)}
 else if retry.invalidate {move_order_clear(order);state.route_pending=true}
 return false
}
