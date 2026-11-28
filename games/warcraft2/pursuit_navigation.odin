package warcraft2

native_ground_pursuit_supported :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,moving,target:int) -> bool {
 if moving<0 || target<0 || moving>=len(world.units) || target>=len(world.units) || moving>=len(motions) || target>=len(motions) {return false}
 unit:=world.units[moving]
 if int(unit.kind)>=len(assets.rules) || int(world.units[target].kind)>=len(assets.rules) {return false}
 return world.width>0 && world.height>0 && assets.rules[unit.kind].movement_class==0 && assets.rules[unit.kind].flags&0x20==0 && len(assets.movement_masks)>0 && len(world.terrain_flags)==world.width*world.height && len(world.region_ids)==world.width*world.height
}

live_waypoint_target :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,target:int) -> Native_Waypoint_Target {
 unit:=world.units[target];x,y:=motion_tile_anchor(motions[target],unit,assets);w,h:=unit_footprint(assets,unit.kind)
 return {present=true,x=x,y=y,w=w,h=h,flags=assets.rules[unit.kind].flags}
}

unit_in_ground_target_attack_range :: proc(world:^Pud,assets:^Unit_Assets,a:Placed_Unit,am:Native_Motion,b:Placed_Unit,bm:Native_Motion) -> bool {
 if int(a.kind)<len(assets.rules) && int(b.kind)<len(assets.rules) && assets.rules[a.kind].movement_class==0 && assets.rules[a.kind].flags&0x20==0 && len(world.region_ids)==world.width*world.height {
  x,y:=motion_tile_anchor(am,a,assets);tx,ty:=motion_tile_anchor(bm,b,assets);w,h:=unit_footprint(assets,b.kind)
  reached,_,_:=native_ground_target_attack_arrival(world,assets.rules[a.kind].flags,x,y,unit_player_attack_range(world,assets,a),{present=true,x=tx,y=ty,w=w,h=h,flags=assets.rules[b.kind].flags})
  return reached
 }
 if int(a.kind)<len(assets.rules) && assets.rules[a.kind].weapon_type==0x1d {return unit_tiles_adjacent(assets,a,am,b,bm)}
 return unit_in_player_weapon_range(world,assets,a,am,b,bm)
}

native_ground_pursuit_route :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,moving,target:int,native_order:u8) -> (Move_Order,bool) {
 if native_order!=9 && native_order!=12 || moving==target || moving>=len(alive) || target>=len(alive) || !alive[moving] || !alive[target] {return {},false}
 unit:=world.units[moving];x,y:=motion_tile_anchor(motions[moving],unit,assets)
 reached,gx,gy:=native_ground_target_attack_arrival(world,assets.rules[unit.kind].flags,x,y,unit_player_attack_range(world,assets,unit),live_waypoint_target(world,assets,motions,target))
 if reached {return {},true}
 if gx<0 || gy<0 || gx>=world.width || gy>=world.height {return {},false}
 return {active=true,native_point=true,native_pending=true,native_order=native_order,native_target=u32(target+1),native_goal_x=i16(gx),native_goal_y=i16(gy)},true
}

// Update +84's target-derived coordinates without discarding an existing
// 20-entry cache. Original 004d9420 invalidates only on arrival; 004ec6b0
// returns a warm cache before asking for a new target-derived route.
match_pursuit_update_goal :: proc(m:^Match_State,index:int) -> bool {
 order:=&m.orders[index];target:=int(order.native_target)-1
 if target<0 || target>=len(m.alive) || !m.alive[target] || !m.attacks[index].active || m.attacks[index].target!=target {
  match_pursuit_finish(m,index,false);return false
 }
 unit:=m.world.units[index];x,y:=motion_tile_anchor(m.motions[index],unit,&m.assets)
 reached,gx,gy:=native_ground_target_attack_arrival(&m.world,m.assets.rules[unit.kind].flags,x,y,unit_player_attack_range(&m.world,&m.assets,unit),live_waypoint_target(&m.world,&m.assets,m.motions,target))
 order.native_goal_x,order.native_goal_y=i16(gx),i16(gy)
 if reached {move_order_clear(order);return false}
 return true
}

match_pursuit_finish :: proc(m:^Match_State,index:int,queued:bool) {
 move_order_clear(&m.orders[index])
 attack:=&m.attacks[index]
 attack.active=false;attack.approach_planned=false;attack.target=-1;attack.automatic=false
 attack.resume_pending=queued && (attack.tactical==.ATTACK_MOVE || attack.tactical==.PATROL)
 if attack.tactical==.ATTACK_MOVE || attack.native_patrol {attack.point_idle=!queued}
 _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2)
}
