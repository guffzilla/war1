package warcraft2

// 004d9420's entries for orders 23/24 are both one tile. The target goal
// getter and footprint marker are shared with other native target orders.
native_ground_harvest_arrival :: proc(world:^Pud,flags:u32,x,y:int,target:Native_Waypoint_Target) -> (bool,int,int) {
 return native_ground_target_attack_arrival(world,flags,x,y,1,target)
}

// 004d9420 adds one to orders 23/24's range for ships (kind flag 8).
native_resource_harvest_arrival :: proc(world:^Pud,flags:u32,x,y:int,target:Native_Waypoint_Target) -> (bool,int,int) {
 return native_ground_target_attack_arrival(world,flags,x,y,1+int(flags&8!=0),target)
}

native_oil_harvest_route_supported :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,moving,target:int) -> bool {
 if moving<0 || target<0 || moving>=len(world.units) || target>=len(world.units) || moving>=len(motions) || target>=len(motions) {return false}
 unit:=world.units[moving]
 if !oil_tanker_kind(unit.kind) || int(unit.kind)>=len(assets.rules) || int(world.units[target].kind)>=len(assets.rules) || assets.rules[unit.kind].movement_class!=2 || len(assets.movement_masks)<=2 || len(assets.movement_flags)<=2 || assets.movement_flags[2]&2==0 {return false}
 x,y:=motion_tile_anchor(motions[moving],unit,assets)
 // Native class-2 creation/exit uses even anchors. Older Arena saves/custom
 // placements on odd anchors retain their old approach until a native exit.
 return world.width>0 && world.height>0 && x>=0 && y>=0 && x<world.width && y<world.height && ((x|y)&1)==0 && len(world.terrain_flags)==world.width*world.height && len(world.region_ids)==world.width*world.height
}

native_resource_harvest_route :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,worker,target:int,native_order:u8,defer_arrival:bool=false) -> (Move_Order,bool) {
 if native_order!=23 && native_order!=24 || worker==target || worker<0 || target<0 || worker>=len(alive) || target>=len(alive) || !alive[worker] || !alive[target] {return {},false}
 unit:=world.units[worker];x,y:=motion_tile_anchor(motions[worker],unit,assets)
 target_view:=live_waypoint_target(world,assets,motions,target)
 reached,_,_:=native_resource_harvest_arrival(world,assets.rules[unit.kind].flags,x,y,target_view)
 if reached && !defer_arrival {return {},true}
 // Admission clips raw +84; the first arrival visit refreshes it through
 // the target goal getter before constructing a cache.
 sqm:=movement_live_sqm(world,assets,motions,alive);defer delete(sqm)
 view:=world^;view.terrain_flags=sqm
 gx,gy:=native_point_move_goal(&view,unit_movement_mask(assets,unit),assets.rules[unit.kind].flags,x,y,target_view.x,target_view.y)
 if gx<0 || gy<0 || gx>=world.width || gy>=world.height {return {},false}
 return {active=true,native_point=true,native_pending=true,native_order=native_order,native_target=u32(target+1),native_goal_x=i16(gx),native_goal_y=i16(gy)},true
}

native_harvest_route_matches :: proc(task:Harvest_Order,order:u8,target:int) -> bool {
 if !task.active || task.repair || task.route_blocked {return false}
 if order==23 {return (task.source==.Gold || task.source==.Oil) && !task.return_only && task.mine==target && (task.phase==.To_Mine || task.phase==.Returning || task.source==.Gold && task.phase==.Exiting_Depot)}
 return order==24 && task.depot==target && task.phase==.To_Depot && (task.source==.Gold || task.source==.Lumber || task.source==.Oil)
}

match_harvest_route_finish :: proc(m:^Match_State,index:int,arrived:bool) {
 move_order_clear(&m.orders[index])
 if m.harvest_orders[index].active {m.harvest_orders[index].route_blocked=!arrived}
 _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2)
}

match_harvest_update_goal :: proc(m:^Match_State,index:int) -> bool {
 order:=&m.orders[index];task:=&m.harvest_orders[index];target:=int(order.native_target)-1
 if !native_harvest_route_matches(task^,order.native_order,target) {match_harvest_route_finish(m,index,false);return false}
 if target<0 || target>=len(m.alive) || !m.alive[target] {
  delivery:=order.native_order==24
  match_harvest_route_finish(m,index,false)
  if delivery && task.source==.Oil {match_oil_retarget_delivery(m,index)}
  else if delivery && !task.return_only {task.phase=.Wait_Depot;task.depot=-1;task.wait_ticks=0;task.route_blocked=false}
  return false
 }
 unit:=m.world.units[index];x,y:=motion_tile_anchor(m.motions[index],unit,&m.assets)
 reached,gx,gy:=native_resource_harvest_arrival(&m.world,m.assets.rules[unit.kind].flags,x,y,live_waypoint_target(&m.world,&m.assets,m.motions,target))
 order.native_goal_x,order.native_goal_y=i16(gx),i16(gy)
 if reached {match_harvest_route_finish(m,index,true);return false}
 return true
}

game_save_harvest_navigation_valid :: proc(save:^Game_Save) -> bool {
 for task,i in save.harvest_orders {
  if !task.route_blocked || task.source==.Oil {continue}
  if save.version<18 || !task.active || task.repair || task.source!=.Gold && task.source!=.Lumber || task.phase!=.To_Mine && task.phase!=.Returning && task.phase!=.To_Depot || i>=len(save.orders) || save.orders[i].active || i>=len(save.world.units) || !worker_kind(save.world.units[i].kind) {return false}
  if task.phase!=.To_Depot && (task.source!=.Gold || task.return_only) {return false}
 }
 return true
}
