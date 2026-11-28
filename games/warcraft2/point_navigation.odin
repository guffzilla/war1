package warcraft2

// Ground coordinate Move/Patrol/attack-move: callbacks queue order 3/5/10,
// then 004d9b60 clips the request with 004d9910 before the first cache is built.
native_point_move_goal :: proc(world:^Pud,mask:u16,kind_flags:u32,sx,sy,tx,ty:int) -> (int,int) {
 return native_transport_clip_goal(world,mask,kind_flags&2==0,sx,sy,tx,ty,false)
}

// Shared by the windowed command paths and the authoritative worker. No target
// pointer or AI intent is inferred from these explicit player Move commands.
player_point_move_route :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,index,gx,gy:int,native_order:u8=3) -> (Move_Order,bool) {
 if index>=0 && index<len(motions) && motions[index].mine_entry_stage!=0 {return {},false}
 if native_order!=3 && native_order!=5 && native_order!=10 {return {},false}
 if index<0 || index>=len(world.units) || index>=len(motions) || gx<0 || gy<0 || gx>=world.width || gy>=world.height {return {},false}
 unit:=world.units[index]
 if int(unit.kind)>=len(assets.rules) {return {},false}
 rule:=assets.rules[unit.kind]
 if rule.flags&0x20!=0 {return {},false}
 // Incomplete legacy maps/inspection fixtures have no native region/mask
 // grid. Preserve their prior routing until map initialization supplies it.
 tanker:=oil_tanker_kind(unit.kind) && rule.movement_class==2 && len(assets.movement_flags)>2 && assets.movement_flags[2]&2!=0
 if rule.movement_class!=0 && !tanker || len(world.region_ids)!=world.width*world.height || len(assets.movement_masks)==0 {
  path,found:=find_move_route(world,assets,motions,alive,index,gx,gy)
  return {path=path,active=len(path)>0},found
 }
 if len(world.terrain_flags)!=world.width*world.height {return {},false}
 sqm:=movement_live_sqm(world,assets,motions,alive);defer delete(sqm)
 view:=world^;view.terrain_flags=sqm
 x,y:=motion_tile_anchor(motions[index],unit,assets)
 if x<0 || y<0 || x>=world.width || y>=world.height {return {},false}
 if tanker && ((x|y)&1)!=0 {path,found:=find_move_route(world,assets,motions,alive,index,gx,gy);return {path=path,active=len(path)>0},found}
 tx,ty:=native_point_move_goal(&view,unit_movement_mask(assets,unit),rule.flags,x,y,gx,gy)
 order:=Move_Order{active=true,native_point=true,native_pending=true,native_order=native_order,native_goal_x=i16(tx),native_goal_y=i16(ty)}
 if rule.movement_class==0 && native_order==3 && motions[index].wait>10 {motions[index].wait=10}
 if tanker {
  motions[index].tanker_stop=false
  // 004d8690 caps a human player's current script wait at ten updates.
  if motions[index].wait>10 {motions[index].wait=10}
  if motions[index].tanker_hold>10 {motions[index].tanker_hold=10}
 }
 // Every first cache needs the match's live secondary relation row. The
 // fallback primary row at 00919668 is initialized to ones, not zeros.
 return order,true
}

player_point_refill :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,index:int,order:^Move_Order,policy:Native_Point_Waypoint_Request={order_flags=4},navigation:[]u16=nil,status:[]u16=nil) {
 x,y:=motion_tile_anchor(motions[index],world.units[index],assets)
 delete(order.path);order.path=nil;order.next=0
 if x==int(order.native_goal_x) && y==int(order.native_goal_y) {return}
 sqm:=movement_live_sqm(world,assets,motions,alive);defer delete(sqm)
 occupants:=live_waypoint_occupants(world,assets,motions,alive,navigation,status);defer delete(occupants)
 view:=world^;view.terrain_flags=sqm
 request:=policy
 request.sx,request.sy,request.tx,request.ty=x,y,int(order.native_goal_x),int(order.native_goal_y)
 request.mask=unit_movement_mask(assets,world.units[index]);request.kind_flags=assets.rules[world.units[index].kind].flags;request.cache_index=20
 request.coarse=native_oil_point_route(world.units[index],order^)
 for &d in request.cache {d=255}
 result:=native_point_waypoint_cache(&view,occupants,request)
 if !result.found {return}
 count:=0;for d in result.cache {if d>=8 {break};count+=1}
 order.path=make([]Move_Point,count)
 dx,dy:=NATIVE_WAYPOINT_DX,NATIVE_WAYPOINT_DY
 step:=2 if request.coarse else 1
 for i in 0..<count {direction:=int(result.cache[i]);x+=dx[direction]*step;y+=dy[direction]*step;order.path[i]={i16(x),i16(y)}}
}

native_oil_point_route :: proc(unit:Placed_Unit,order:Move_Order) -> bool {
 return oil_tanker_kind(unit.kind) && order.native_point && (order.native_order==3 || order.native_order==23 || order.native_order==24)
}

// Arena's sprite bridge crosses intermediate odd tiles during a two-tile
// step. Only a completed waypoint is eligible for the next arrival check.
match_oil_point_between_waypoints :: proc(m:^Match_State,index:int) -> bool {
 order:=m.orders[index]
 if !native_oil_point_route(m.world.units[index],order) || order.next>=len(order.path) {return false}
 point:=order.path[order.next];x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 if order.next>0 {
  prior:=order.path[order.next-1]
  if x==int(prior.x) && y==int(prior.y) && abs(int(m.motions[index].x)-(int(prior.x)*32+16))<=8 && abs(int(m.motions[index].y)-(int(prior.y)*32+16))<=8 {return false}
 }
 px,py:=move_order_target(order,m.world.units[index],&m.assets)
 return x!=int(point.x) || y!=int(point.y) || abs(int(m.motions[index].x)-int(px))>8 || abs(int(m.motions[index].y)-int(py))>8
}

live_waypoint_occupants :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,navigation,status:[]u16) -> []Native_Waypoint_Occupant {
 occupants:=make([]Native_Waypoint_Occupant,world.width*world.height)
 for unit,i in world.units {
  if i>=len(alive) || !alive[i] || i>=len(motions) || motions[i].mine_entry_stage==2 || int(unit.kind)>=len(assets.rules) {continue}
  bit:=movement_unit_sqm_bit(assets,unit)
  if bit!=0x100 && bit!=0x800 {continue}
  x,y:=motion_tile_anchor(motions[i],unit,assets);w,h:=unit_footprint(assets,unit.kind)
  nav:=u16(0);if i<len(navigation) {nav=navigation[i]}
  flags:=u16(0);if i<len(status) {flags=status[i]}
  for yy in max(0,y)..<min(world.height,y+h) {for xx in max(0,x)..<min(world.width,x+w) {occupants[yy*world.width+xx]={present=true,owner=unit.owner,animation_state=motions[i].state,navigation_flags=nav,status_flags=flags}}}
 }
 return occupants
}

match_waypoint_policy :: proc(m:^Match_State,index:int,order_flags:u16) -> Native_Point_Waypoint_Request {
 policy:=Native_Point_Waypoint_Request{order_flags=order_flags,computer_mode=NATIVE_ENHANCED_ORDERS}
 owner:=m.world.units[index].owner
 policy.player_status=m.offline_setup.statuses[owner]
 // 004d6a60 memset(00919578, 1, 100h) leaves reserved row 15 intact.
 for &value in policy.neutral_relationships {value=1}
 policy.relationships[15]=1
 for relation,i in m.offline_relationships[owner] {policy.relationships[i]=relation}
 if index<len(m.invisibility_ticks) {policy.invisibility_ticks=u16(clamp(m.invisibility_ticks[index],0,65535))}
 policy.aggressor=m.attacks[index].aggressor_id!=0
 return policy
}

match_waypoint_flags :: proc(m:^Match_State) -> ([]u16,[]u16) {
 navigation:=make([]u16,len(m.orders));status:=make([]u16,len(m.orders))
 for other,i in m.orders {
  navigation[i]=u16(other.native_failures)<<12
  if other.native_pending {status[i]=0x4000}
  if i<len(m.transport) {navigation[i]|=u16(m.transport[i].route_failures)<<12}
 }
 return navigation,status
}

// Coordinate-cache consumption uses Arena's pixel-motion bridge. The original
// reserves logical destinations before animation; that timing is not claimed
// here. In particular a failed step must freeze, never keep walking an old path.
match_point_prepare_motion :: proc(m:^Match_State,index:int) -> bool {
 order:=&m.orders[index]
 if !order.native_point {return true}
 // 004ef210 marks a new order with +1e bit 4000; 004ed950 clears it
 // when that order is committed. Other native flag lifecycles remain separate.
 order.native_pending=false
 if order.native_order==27 {
  if !match_repair_update_goal(m,index) {return false}
  if !order.native_point {return true}
 }
 if order.native_order==23 && order.native_target==0 && m.harvest_orders[index].native_lumber {
  x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
  if max(abs(x-int(order.native_goal_x)),abs(y-int(order.native_goal_y)))<=1 {
   task:=&m.harvest_orders[index];task.mine=int(order.native_goal_y)*m.world.width+int(order.native_goal_x);task.phase=.Mining;task.work_ticks=0
   move_order_clear(order);_=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,4)
   return true
  }
 }
 if order.native_target!=0 {
  if order.native_order==23 || order.native_order==24 {if !match_oil_point_between_waypoints(m,index) && !match_harvest_update_goal(m,index) {return false}}
  else if order.native_order!=27 && !match_pursuit_update_goal(m,index) {return false}
 }
 if order.native_wait>0 {order.native_wait-=1;if order.native_wait>0 {return false}}
 if order.native_stop {
  match_point_finish(m,index,true)
  return false
 }
 if len(order.path)==0 || order.next>=len(order.path) {
  flags:u16=4
  switch order.native_order {case 5:flags=0x20e;case 9:flags=0x10c;case 10:flags=0x2005;case 12:flags=0xb4e}
  policy:=match_waypoint_policy(m,index,flags)
  if order.native_target!=0 {policy.target=live_waypoint_target(&m.world,&m.assets,m.motions,int(order.native_target)-1)}
  navigation,status:=match_waypoint_flags(m);defer {delete(navigation);delete(status)}
  player_point_refill(&m.world,&m.assets,m.motions,m.alive,index,order,policy,navigation,status)
  if len(order.path)==0 {
   x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
   reached:=x==int(order.native_goal_x) && y==int(order.native_goal_y)
   match_point_finish(m,index,reached,reached)
   return false
  }
 }
 return match_point_admit_waypoint(m,index)
}

// 004a9f10 queues idle on arrival/terminal retry and can resume the remembered
// coordinate through 004ef080. A missing path instead enters immediate idle
// (004d9bb0 -> 004eefc0), retaining memory without retrying a cache every tick.
match_point_finish :: proc(m:^Match_State,index:int,queued:bool,arrived:bool=false) {
 if m.orders[index].native_order==27 {match_repair_idle(m,index);return}
 if m.orders[index].native_order==23 && m.orders[index].native_target==0 && m.harvest_orders[index].native_lumber {
  move_order_clear(&m.orders[index]);worker_harvest_cancel(&m.harvest_orders[index]);_=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2);return
 }
 if m.orders[index].native_target!=0 {
  if m.orders[index].native_order==23 || m.orders[index].native_order==24 {match_harvest_route_finish(m,index,arrived)}
  else {match_pursuit_finish(m,index,queued)}
  return
 }
 if m.orders[index].native_order==5 {match_patrol_finish(m,index,queued,arrived);return}
 attack_move:=m.orders[index].native_order==10
 move_order_clear(&m.orders[index])
 _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2)
 if !attack_move {return}
 attack:=&m.attacks[index];attack.point_idle=true;attack.resume_pending=false
 if !queued {return}
 if arrived {attack.aggressor_id=0}
 x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 resume:=native_attack_move_resume(x-int(attack.goal_x),y-int(attack.goal_y),attack.resume_cooldown,NATIVE_ENHANCED_ORDERS)
 if resume.clear {attack.tactical=.NONE;attack.point_idle=false;attack.resume_pending=false;attack.automatic=false}
 else if resume.resume {attack.resume_pending=true}
}

// tick_move_order can consume one point and select another. Check that new
// point too before the animation interpreter can displace the unit this visit.
match_point_admit_waypoint :: proc(m:^Match_State,index:int) -> bool {
 order:=&m.orders[index]
 if !order.native_point || !order.active || order.next>=len(order.path) {return true}
 x,y,clear:=0,0,false
 if native_oil_point_route(m.world.units[index],order^) {
  // 004ec8d0 admits the coarse destination, not intervening odd cells.
  point:=order.path[order.next];x,y=int(point.x),int(point.y);clear=transport_cell_clear(m,index,x,y)
 } else {x,y,clear=transport_next_clear(m,index)}
 if clear {return true}
 retry:=native_transport_blocked_retry(order.native_failures,transport_wait_for_moving_ally(m,index,x,y))
 order.native_failures=retry.failures;order.native_wait=retry.wait;order.native_stop=retry.stop
 _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,3)
 if retry.invalidate || retry.stop {delete(order.path);order.path=nil;order.next=0}
 return false
}

game_save_point_navigation_valid :: proc(save:^Game_Save) -> bool {
 for order,i in save.orders {
  if !order.native_point {
   if order.native_target!=0 || order.native_pending || order.native_order!=0 || order.native_goal_x!=0 || order.native_goal_y!=0 || order.native_wait!=0 || order.native_failures!=0 || order.native_stop {return false}
   continue
  }
  if save.version<14 || !order.active || order.custom_movement || order.native_goal_x<0 || order.native_goal_y<0 || int(order.native_goal_x)>=save.world.width || int(order.native_goal_y)>=save.world.height || order.native_wait>15 || order.native_failures>14 || len(order.path)>20 {return false}
  if i>=len(save.world.units) || unit_base_kind(save.world.units[i].kind)>=58 {return false}
  if order.native_target!=0 {
   target:=int(order.native_target)-1
   if save.version<16 || target<0 || target==i || target>=len(save.world.units) || target>=len(save.alive) {return false}
   if !save.alive[target] && !(oil_tanker_kind(save.world.units[i].kind) && (order.native_order==23 || order.native_order==24) && (save.version>=24 && save.motions[i].tanker_active && save.motions[i].tanker_target==order.native_target || save.version>=25 && save.motions[i].tanker_hold>0 && order.native_pending)) {return false}
   if order.native_order==23 || order.native_order==24 {
    tanker:=oil_tanker_kind(save.world.units[i].kind)
    if save.version<18 || i>=len(save.harvest_orders) || !worker_kind(save.world.units[i].kind) && !tanker || !native_harvest_route_matches(save.harvest_orders[i],order.native_order,target) {return false}
    if tanker && (save.version<23 || save.harvest_orders[i].source!=.Oil) {return false}
    if !tanker && save.harvest_orders[i].source==.Oil {return false}
    if order.native_order==23 && (tanker && !oil_platform_kind(save.world.units[target].kind) || !tanker && save.world.units[target].kind!=92) {return false}
   } else if order.native_order==27 {
    if save.version<27 || !save.harvest_orders[i].native_repair || !save.harvest_orders[i].active || !save.harvest_orders[i].repair || save.harvest_orders[i].repair_target!=target || save.harvest_orders[i].phase!=.To_Mine {return false}
   } else if i>=len(save.attacks) || !save.attacks[i].active || save.attacks[i].target!=target || save.attacks[i].ground || save.attacks[i].demolish || save.attacks[i].wall || order.native_order!=9 && order.native_order!=12 {return false}
  } else if order.native_order==9 || order.native_order==12 || order.native_order==24 || order.native_order==27 || order.native_order==23 && !(save.version>=21 && save.harvest_orders[i].source==.Lumber && !save.harvest_orders[i].return_only && (save.harvest_orders[i].phase==.Exiting_Depot || save.version>=26 && save.harvest_orders[i].native_lumber && (save.harvest_orders[i].phase==.To_Mine || save.harvest_orders[i].phase==.Returning))) {return false}
  if order.native_order!=0 && (save.version<15 || order.native_order!=3 && order.native_order!=5 && order.native_order!=9 && order.native_order!=10 && order.native_order!=12 && order.native_order!=23 && order.native_order!=24 && order.native_order!=27) {return false}
  if order.native_order==5 && (save.version<17 || i>=len(save.attacks) || !save.attacks[i].native_patrol || save.attacks[i].tactical!=.PATROL || save.attacks[i].active || save.attacks[i].point_idle) {return false}
  if order.native_pending && (save.version<15 || order.next!=0 || order.native_wait!=0 || order.native_failures!=0 || order.native_stop) {return false}
  if order.native_order==10 && (i>=len(save.attacks) || save.attacks[i].tactical!=.ATTACK_MOVE || save.attacks[i].active || save.attacks[i].point_idle) {return false}
  if order.native_stop && (order.native_wait==0 && !(save.version>=24 && save.motions[i].tanker_active && save.motions[i].tanker_stop && save.motions[i].wait>0) || order.native_failures!=0 || len(order.path)!=0) {return false}
  coarse:=native_oil_point_route(save.world.units[i],order)
  if coarse && order.native_order==3 && save.version<24 {return false}
  for point,j in order.path {
   if point.x<0 || point.y<0 || int(point.x)>=save.world.width || int(point.y)>=save.world.height {return false}
   if coarse && ((point.x|point.y)&1)!=0 {return false}
   if j>0 {prior:=order.path[j-1];if max(abs(int(point.x)-int(prior.x)),abs(int(point.y)-int(prior.y)))!=(2 if coarse else 1) {return false}}
  }
 }
 for attack,i in save.attacks {
  if attack.native_patrol && (save.version<17 || attack.tactical!=.PATROL) {return false}
  if attack.point_idle && (save.version<15 || attack.tactical!=.ATTACK_MOVE && !(attack.tactical==.PATROL && attack.native_patrol) || i>=len(save.orders) || save.orders[i].native_point) {return false}
 }
 return game_save_harvest_navigation_valid(save)
}
