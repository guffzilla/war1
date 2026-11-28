package warcraft2

Transport_Action :: enum u8 { NONE, BOARD, DOCK, UNLOAD }
// Cargo uses stable entity IDs (array index + 1); zero means an empty slot.
// alive is Arena's map-presence mask. A positive-HP manifested passenger is
// living while absent from that mask, and keeps its ordinary entity counters.
Transport_State :: struct {
 action:Transport_Action,
 target:u32,
 goal_x,goal_y:i16,
 native_order:u8,
 departing:bool, // Order 31 leg; goal retains the final destination for reissue.
 route_pending,route_stop:bool,
 route_wait,route_failures,route_step:u8,
 cargo:[NATIVE_TRANSPORT_CAPACITY]u32,
}

transport_kind :: proc(kind:u8) -> bool {return kind==28 || kind==29}
native_transport_board_allowed :: proc(passenger_class:int,passenger_owner,carrier_owner:u8,carrier_flags:u32) -> bool {
 return passenger_class==0 && passenger_owner==carrier_owner && carrier_flags&0x400!=0
}
native_transport_board_in_range :: proc(px,py,cx,cy:int) -> bool {return abs(px-cx)<3 && abs(py-cy)<3}

// 004d8120's order selection. Coordinate selectors are native ports; route
// construction still uses Arena's existing planner.
native_transport_destination_order :: proc(current:u8,shore,same_region,line_blocked,same_goal,goal_shore,guard:bool) -> u8 {
 if !shore || !same_region || line_blocked {
  if current==30 || current==32 || current==31 || shore {return 31}
  if !goal_shore {return 6 if guard else 3}
 } else if !same_goal {return 32}
 return 30
}

transport_cargo_count :: proc(state:Transport_State) -> int {n:=0;for id in state.cargo {if id!=0 {n+=1}};return n}
match_transport_loaded :: proc(m:^Match_State,index:int) -> bool {
 if index<0 || index>=len(m.passenger_carriers) || index>=len(m.hit_points) || m.hit_points[index]<=0 {return false}
 carrier:=m.passenger_carriers[index]
 if carrier<0 || carrier>=len(m.transport) || carrier>=len(m.alive) || !m.alive[carrier] {return false}
 for id in m.transport[carrier].cargo {if id==u32(index+1) {return true}}
 return false
}
transport_state_clear_intention :: proc(state:^Transport_State) {
 state.action=.NONE;state.target=0;state.departing=false;state.native_order=0
 state.route_pending=false;state.route_stop=false;state.route_wait=0;state.route_failures=0;state.route_step=0
}
match_transport_clear_intention :: proc(m:^Match_State,index:int) {
 if index>=0 && index<len(m.transport) {transport_state_clear_intention(&m.transport[index])}
}
transport_clear_orders :: proc(m:^Match_State,index:int) {
 move_order_clear(&m.orders[index]);m.attacks[index]={};m.build_orders[index]={}
 worker_harvest_cancel(&m.harvest_orders[index])
 if index<len(m.capture_targets) {m.capture_targets[index]=-1}
 if index<len(m.transport_tasks) {m.transport_tasks[index]=CAMPAIGN_TRANSPORT_TASK_IDLE}
}

match_start_transport_move :: proc(m:^Match_State,index,x,y:int,unload:bool=false,passenger:u32=0) -> bool {
 if index<0 || index>=len(m.world.units) || index>=len(m.transport) || index>=len(m.alive) || !m.alive[index] || !transport_kind(m.world.units[index].kind) || x<0 || y<0 || x>=m.world.width || y>=m.world.height {return false}
 if unload && transport_cargo_count(m.transport[index])==0 {return false}
 if passenger!=0 {
  present:=false;for id in m.transport[index].cargo {if id==passenger {present=true}}
  if !present {return false}
 }
 route,order,departing,gx,gy,ok:=transport_plan_destination(m,index,x,y)
 if !ok {return false}
 transport_clear_orders(m,index);m.orders[index]=route
 state:=&m.transport[index];transport_state_clear_intention(state);state.action=.UNLOAD if unload else .DOCK;state.target=passenger
 state.goal_x,state.goal_y=i16(gx),i16(gy);state.native_order=order;state.departing=departing;state.route_step=transport_route_step(m,index,order,gx,gy)
 cx,cy:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 state.route_pending=!route.active && (cx!=gx || cy!=gy) && order!=32
 return true
}

// Portrait clicks are individual unload requests at the carrier's current
// position. They do not redirect a moving ship or probe arbitrary entity IDs.
match_start_unload_current :: proc(m:^Match_State,carrier:int,passenger:u32) -> bool {
 if carrier<0 || carrier>=len(m.transport) || carrier>=len(m.alive) || !m.alive[carrier] || !transport_kind(m.world.units[carrier].kind) || m.orders[carrier].active || passenger==0 || m.transport[carrier].native_order!=29 && m.transport[carrier].native_order!=32 {return false}
 found:=false;for id in m.transport[carrier].cargo {if id==passenger {found=true}}
 if !found {return false}
 x,y:=motion_tile_anchor(m.motions[carrier],m.world.units[carrier],&m.assets)
 m.transport[carrier].action=.UNLOAD;m.transport[carrier].target=passenger
 m.transport[carrier].goal_x,m.transport[carrier].goal_y=i16(x),i16(y)
 return true
}

match_start_board :: proc(m:^Match_State,passenger,carrier:int) -> bool {
 if passenger>=0 && passenger<len(m.motions) && m.motions[passenger].mine_entry_stage!=0 {return false}
 if passenger<0 || carrier<0 || passenger==carrier || passenger>=len(m.world.units) || carrier>=len(m.world.units) || passenger>=len(m.transport) || carrier>=len(m.transport) || passenger>=len(m.alive) || carrier>=len(m.alive) || !m.alive[passenger] || !m.alive[carrier] {return false}
 unit,ship:=m.world.units[passenger],m.world.units[carrier]
 if int(unit.kind)>=len(m.assets.rules) || int(ship.kind)>=len(m.assets.rules) || !transport_kind(ship.kind) || !native_transport_board_allowed(m.assets.rules[unit.kind].movement_class,unit.owner,ship.owner,m.assets.rules[ship.kind].flags) || m.assets.rules[unit.kind].flags&0x20!=0 || transport_cargo_count(m.transport[carrier])>=6 || m.construction[passenger].active && !m.construction[passenger].complete || passenger<len(m.passenger_carriers) && m.passenger_carriers[passenger]>=0 {return false}
 // Legacy campaign cargo has a separate rescue/counter representation.
 // Keep a carrier in one model until that cargo has been delivered.
 for owner,index in m.passenger_carriers {if owner==carrier && !match_transport_loaded(m,index) {return false}}
 px,py:=motion_tile_anchor(m.motions[passenger],unit,&m.assets)
 cx,cy:=motion_tile_anchor(m.motions[carrier],ship,&m.assets)
 next:Move_Order
 near:=native_transport_board_in_range(px,py,cx,cy)
 docked:=projectile_goal_sqm_flags(&m.world,cx,cy)&2!=0 && !m.orders[carrier].active
 if !near || !docked {
  // Choose the ship's reachable coast first, then a ground approach within
  // the native boarding anchor distance. The two units never walk on water.
  dock,order,departing,dx,dy,ok:=transport_plan_destination(m,carrier,px,py)
  if !ok {return false}
  // A departure leg ends in water; the passenger approaches the final coast,
  // not the intermediate water anchor.
  if order==32 {dx,dy=cx,cy}
  best:=int(0x7fffffff);found:=false
  for y in dy-2..=dy+2 {for x in dx-2..=dx+2 {
   path,reachable:=find_move_route(&m.world,&m.assets,m.motions,m.alive,passenger,x,y)
   if !reachable {delete(path);continue}
   if len(path)<best {move_order_clear(&next);next={path=path,active=len(path)>0};best=len(path);found=true} else {delete(path)}
  }}
  if !found {move_order_clear(&dock);return false}
  transport_clear_orders(m,carrier);m.orders[carrier]=dock
  transport_state_clear_intention(&m.transport[carrier]);m.transport[carrier].action=.DOCK;m.transport[carrier].target=0;m.transport[carrier].native_order=order
  m.transport[carrier].departing=departing;m.transport[carrier].goal_x,m.transport[carrier].goal_y=i16(dx),i16(dy)
  m.transport[carrier].route_step=transport_route_step(m,carrier,order,dx,dy)
  m.transport[carrier].route_pending=!dock.active && (cx!=dx || cy!=dy) && order!=32
 }
 transport_clear_orders(m,passenger);m.orders[passenger]=next
 m.transport[passenger].action=.BOARD;m.transport[passenger].target=u32(carrier+1);m.transport[passenger].native_order=34
 return true
}

match_board_passenger :: proc(m:^Match_State,index,carrier:int) -> bool {
 slots:[6]int;for id,i in m.transport[carrier].cargo {slots[i]=int(id)-1}
 if !native_transport_reserve_slot(&slots,index,m.transport[carrier].native_order) {return false}
 for value,i in slots {m.transport[carrier].cargo[i]=u32(value+1)}
 transport_clear_orders(m,index);match_transport_clear_intention(m,index)
 m.transport[index].native_order=36;m.passenger_carriers[index]=carrier
 m.alive[index]=false;m.selected_flags[index]=false
 if m.selected==index {m.selected=-1}
 m.motions[index].x,m.motions[index].y=m.motions[carrier].x,m.motions[carrier].y
 cx,cy:=motion_tile_anchor(m.motions[carrier],m.world.units[carrier],&m.assets)
 m.world.units[index].x,m.world.units[index].y=u16(cx),u16(cy)
 // Hidden passengers cannot remain combat targets. Ballistic effects retain
 // their existing coordinate flight, as in ordinary target invalidation.
 for &attack,i in m.attacks {if attack.active && attack.target==index {attack={};move_order_clear(&m.orders[i])}}
 for &shot in m.projectiles {if shot.target==index && shot.weapon_type!=1 && shot.weapon_type!=2 {shot.active=false}}
 return true
}

match_unload_passenger :: proc(m:^Match_State,carrier,slot:int) -> bool {
 id:=m.transport[carrier].cargo[slot];if id==0 || id>u32(len(m.world.units)) {return false}
 passenger:=int(id)-1
 x,y,ok:=native_transport_unload_tile(&m.world,&m.assets,m.motions,m.alive,passenger,carrier)
 if !ok {return false}
 unit:=&m.world.units[passenger];unit.x,unit.y=u16(x),u16(y)
 w,h:=unit_footprint(&m.assets,unit.kind)
 m.motions[passenger].x,m.motions[passenger].y=i16(x*32+w*16),i16(y*32+h*16)
 _=native_motion_start(m.assets.script,&m.motions[passenger],unit.kind,2)
 m.alive[passenger]=true;m.passenger_carriers[passenger]=-1
 m.transport[passenger].native_order=2;m.transport[carrier].cargo[slot]=0
 for len(m.render_order)<len(m.world.units) {m.render_order=append_value(int,m.render_order,0)}
 m.render_order_count=initialize_native_draw_order(m.render_order,m.motions)
 return true
}

match_transport_loss_cleanup :: proc(m:^Match_State) {
 for &ship,carrier in m.transport {
  if carrier>=len(m.alive) || carrier>=len(m.world.units) || m.alive[carrier] || !transport_kind(m.world.units[carrier].kind) {continue}
  for &id in ship.cargo {if id!=0 && id<=u32(len(m.alive)) {
   passenger:=int(id)-1
   if m.passenger_carriers[passenger]==carrier {
    // It was alive aboard. Enter the shared retirement path exactly once,
    // without displaying an on-map explosion for the hidden passenger.
    m.alive[passenger]=true
    remove_dead_unit(&m.world,&m.assets,passenger,m.alive,m.hit_points,m.motions,m.assets.script,m.death_effects,m.impact_effects,m.attacks,m.orders,m.projectiles,&m.selected,false)
    m.passenger_carriers[passenger]=-1;m.transport[passenger]={};m.selected_flags[passenger]=false
    if passenger<len(m.raised_corpse_used) {m.raised_corpse_used[passenger]=true}
   }
   id=0
  }}
  transport_state_clear_intention(&ship)
 }
}

match_advance_transports :: proc(m:^Match_State) {
 match_transport_loss_cleanup(m)
 // A stationary ship on shore is the native order-32 boarding platform.
 for unit,index in m.world.units {if m.alive[index] && transport_kind(unit.kind) && !m.orders[index].active {
  x,y:=motion_tile_anchor(m.motions[index],unit,&m.assets)
  state:=&m.transport[index]
  if state.route_pending || state.route_wait>0 || state.route_stop {continue}
  if state.departing && (state.action==.DOCK || state.action==.UNLOAD) {
   // 004d97d0 leaves shoreline movement on an even deep-water anchor and
   // reissues the destination. Preserve cargo and the original intention.
   action,target,gx,gy:=state.action,state.target,int(state.goal_x),int(state.goal_y)
   state.departing=false;state.native_order=2
   if match_start_transport_move(m,index,gx,gy,action==.UNLOAD,target) {continue}
   match_transport_clear_intention(m,index)
  }
  if state.route_step>0 && (state.action==.DOCK || state.action==.UNLOAD) && !transport_goal_reached(m,index) {state.route_pending=true;continue}
  if state.action!=.NONE || state.native_order==0 {state.native_order=native_transport_no_route(30,projectile_goal_sqm_flags(&m.world,x,y),x,y,false,false).order}
  if state.action==.UNLOAD {
   if state.target!=0 || native_transport_unload_all_allowed(projectile_goal_sqm_flags(&m.world,x,y)) {
    for slot:=5;slot>=0;slot-=1 {if state.target==0 || state.cargo[slot]==state.target {_=match_unload_passenger(m,index,slot)}}
   }
   state.action=.NONE;state.target=0;state.route_step=0
  } else if state.action==.DOCK {state.action=.NONE;state.route_step=0}
 }}
 for unit,index in m.world.units {
  state:=&m.transport[index]
  if !m.alive[index] || state.action!=.BOARD {continue}
  if int(unit.kind)>=len(m.assets.rules) || m.assets.rules[unit.kind].movement_class!=0 || m.assets.rules[unit.kind].flags&0x20!=0 {match_transport_clear_intention(m,index);continue}
  carrier:=int(state.target)-1
  if carrier<0 || carrier>=len(m.alive) || !m.alive[carrier] || m.world.units[carrier].owner!=unit.owner || !transport_kind(m.world.units[carrier].kind) || transport_cargo_count(m.transport[carrier])>=6 {match_transport_clear_intention(m,index);move_order_clear(&m.orders[index]);continue}
  px,py:=motion_tile_anchor(m.motions[index],unit,&m.assets)
  cx,cy:=motion_tile_anchor(m.motions[carrier],m.world.units[carrier],&m.assets)
  if native_transport_board_in_range(px,py,cx,cy) && m.transport[carrier].native_order==32 {_=match_board_passenger(m,index,carrier)}
  else if !m.orders[index].active && !m.orders[carrier].active {
   // Replan against the live carrier after displacement or a blocked route.
   if !match_start_board(m,index,carrier) {match_transport_clear_intention(m,index)}
  }
 }
 for unit,index in m.world.units {if match_transport_loaded(m,index) {
  carrier:=m.passenger_carriers[index]
  m.motions[index].x,m.motions[index].y=m.motions[carrier].x,m.motions[carrier].y
 cx,cy:=motion_tile_anchor(m.motions[carrier],m.world.units[carrier],&m.assets)
 m.world.units[index].x,m.world.units[index].y=u16(cx),u16(cy)
 }}
}
