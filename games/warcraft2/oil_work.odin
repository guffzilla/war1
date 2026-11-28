package warcraft2

oil_work_supported :: proc(m:^Match_State) -> bool {
 return len(m.world.terrain_flags)==m.world.width*m.world.height && len(m.world.region_ids)==len(m.world.terrain_flags) && len(m.assets.movement_masks)>2 && len(m.assets.movement_flags)>2 && len(m.assets.script)>0
}
harvest_oil_contained :: proc(world:^Pud,tasks:[]Harvest_Order,index:int) -> bool {
 if index<0 || index>=len(world.units) || index>=len(tasks) {return false}
 task:=tasks[index]
 return task.active && task.source==.Oil && !task.repair && oil_tanker_kind(world.units[index].kind) && (task.phase==.Mining && task.inside_mine && task.mine>=0 && task.mine<len(world.units) && oil_platform_kind(world.units[task.mine].kind) || task.phase==.Depositing && task.depot>=0 && task.depot<len(world.units))
}
match_oil_contained :: proc(m:^Match_State,index:int) -> bool {return index>=0 && index<len(m.hit_points) && m.hit_points[index]>0 && harvest_oil_contained(&m.world,m.harvest_orders,index)}

native_oil_exit_tile :: proc(world:^Pud,assets:^Unit_Assets,x,y,gx,gy,moving:int,motions:[]Native_Motion=nil,alive:[]bool=nil) -> (int,int,bool) {
 return native_builder_reposition_tile(world,assets,2,x,y,gx,gy,3,3,moving,motions,alive,12)
}

oil_select_depot :: proc(m:^Match_State,index:int) -> int {
 unit:=m.world.units[index];x,y:=motion_tile_anchor(m.motions[index],unit,&m.assets)
 candidates:=make([]Native_Harvest_Depot,len(m.world.units),context.temp_allocator);count:=0
 for i:=len(m.world.units)-1;i>=0;i-=1 {
  if !m.alive[i] {continue};depot:=m.world.units[i];rule:=m.assets.rules[depot.kind]
  candidates[count]={id=i+1,owner=depot.owner,x=int(depot.x),y=int(depot.y),width=rule.footprint_w,height=rule.footprint_h,flags=rule.flags,ready=native_harvest_depot_ready(m.construction,i)};count+=1
 }
 return native_harvest_depot_select(&m.world,x,y,unit.owner,m.assets.rules[unit.kind].flags,0x20,candidates[:count])-1
}

// 004c9d30 reselects after +88 becomes null/dead for both manual and
// automatic delivery. Cargo and remembered source policy survive the change.
match_oil_retarget_delivery :: proc(m:^Match_State,index:int) {
 task:=&m.harvest_orders[index]
 move_order_clear(&m.orders[index]);task.depot=oil_select_depot(m,index)
 task.route_blocked=false;task.work_ticks=0
 task.oil_route_pending=task.depot>=0;task.active=task.oil_route_pending
 task.phase=.To_Depot if task.active else .Wait_Depot
}

match_oil_contain :: proc(m:^Match_State,index,parent:int) {
 task:=&m.harvest_orders[index];motion:=&m.motions[index]
 m.alive[index]=false;motion.mine_entry_stage=0
 m.world.units[index].x,m.world.units[index].y=m.world.units[parent].x,m.world.units[parent].y
 motion.x,motion.y=i16(int(m.world.units[parent].x)*32+16),i16(int(m.world.units[parent].y)*32+16)
 _=native_motion_start(m.assets.script,motion,m.world.units[index].kind,2);motion.wait=u8(clamp(task.work_ticks,1,150))
 m.selected_flags[index]=false;if m.selected==index {m.selected=-1}
}

match_tick_oil_entry :: proc(m:^Match_State,index:int) {
 task:=&m.harvest_orders[index];motion:=&m.motions[index]
 result:=native_mine_entry_tick(m.assets.script,motion,m.world.units[index].kind,native_spell_motion_modifier(m.speed_modifiers[index]),task.cargo_flags&0x20!=0)
 if !result.valid || !result.checkpoint {return}
 extracting:=task.phase==.Entering_Mine
 parent:=task.mine if extracting else task.depot
 if parent<0 || parent>=len(m.alive) || !m.alive[parent] || !native_harvest_depot_ready(m.construction,parent) {
  motion.mine_entry_stage=0;worker_harvest_cancel(task);_=native_motion_start(m.assets.script,motion,m.world.units[index].kind,2);return
 }
 x,y:=motion_tile_anchor(motion^,m.world.units[index],&m.assets)
 motion.direction=native_facing_to_tile(x,y,int(m.world.units[parent].x)+1,int(m.world.units[parent].y)+1);motion.flags|=0x20
 task.cargo_flags|=0x10;task.work_ticks=150
 if extracting {
  // The native entry marks the platform busy before the last reservation
  // destroys it; retirement may leave that frame on the dead entity.
  if m.motions[parent].frame==0 {m.motions[parent].frame=2;m.motions[parent].flags|=0x20}
  if !native_oil_reserve(&m.gold_mine_stock,m.alive,parent) {worker_harvest_cancel(task);motion.mine_entry_stage=0;return}
  task.phase=.Mining;task.inside_mine=true;task.cargo_flags|=0x20
  if m.gold_mine_stock[parent]>0 {task.cargo_flags|=8}else{
   task.cargo_flags&=0xf7;native_oil_release_depleted_tankers(m.harvest_orders,parent)
   // The primitive reservation marks exhaustion; retire through the normal
   // structure path once so selection, effects and AI counts are released too.
   m.alive[parent]=true
   remove_dead_unit(&m.world,&m.assets,parent,m.alive,m.hit_points,m.motions,m.assets.script,m.death_effects,m.impact_effects,m.attacks,m.orders,m.projectiles,&m.selected)
   m.selected_flags[parent]=false
  }
 } else {
  unit:=m.world.units[index]
  cargo,accepted:=native_harvest_deposit(&m.world.player_resources[unit.owner],task.cargo_flags,m.assets.rules[unit.kind].flags,m.assets.rules[m.world.units[parent].kind].flags,native_harvest_structure_bonuses(&m.world,m.alive,m.construction,unit.owner))
  if !accepted {worker_harvest_cancel(task);motion.mine_entry_stage=0;return}
  task.cargo_flags=cargo;task.phase=.Depositing
 }
 match_oil_contain(m,index,parent)
}

match_commit_oil_entry :: proc(m:^Match_State,index:int,parent:int,extracting:bool) {
 task:=&m.harvest_orders[index];unit:=m.world.units[index]
 x,y:=motion_tile_anchor(m.motions[index],unit,&m.assets)
 reached,gx,gy:=native_ground_target_attack_arrival(&m.world,m.assets.rules[unit.kind].flags,x,y,2,live_waypoint_target(&m.world,&m.assets,m.motions,parent))
 if !reached {task.route_blocked=true;return}
 if !extracting {gx,gy=int(m.world.units[parent].x),int(m.world.units[parent].y)}
 if !native_mine_entry_commit(m.assets.script,&m.motions[index],unit.kind) {return}
 if !extracting {task.return_only=task.cargo_flags&8==0}
 task.phase=.Entering_Mine if extracting else .Entering_Depot;task.work_ticks=0
 task.cargo_flags&=0xef // Arrival clears only the entry flag; it does not invent a return-source bit.
 task.oil_goal_x,task.oil_goal_y=i16(gx),i16(gy)
 m.selected_flags[index]=false;if m.selected==index {m.selected=-1}
}

match_exit_oil_work :: proc(m:^Match_State,index:int) {
 task:=&m.harvest_orders[index];extracting:=task.phase==.Mining
 parent:=task.mine if extracting else task.depot
 px,py:=int(m.world.units[parent].x),int(m.world.units[parent].y);gx,gy:=px,py;face_x,face_y:=px,py
 if extracting && task.cargo_flags&8!=0 {
  occupied:=false
  for other,j in m.harvest_orders {if j!=index && other.phase==.Mining && other.mine==parent && match_oil_contained(m,j) {occupied=true;break}}
  frame:=u8(2 if occupied else 0)
  if m.motions[parent].frame!=frame {m.motions[parent].frame=frame;m.motions[parent].flags|=0x20}
 }
 target:=-1
 if extracting {
  task.depot=oil_select_depot(m,index);target=task.depot
  task.return_only=task.cargo_flags&8==0
  task.phase=.To_Depot if target>=0 else .Wait_Depot
  if target<0 {task.active=false}
 } else {
  task.phase=.Exiting_Depot
  if task.cargo_flags&8!=0 && !task.return_only && task.mine>=0 && task.mine<len(m.alive) {target=task.mine}else{task.return_only=true}
  task.cargo_flags&=0xf7
 }
 task.inside_mine=false;task.oil_route_pending=target>=0;move_order_clear(&m.orders[index])
 rejected:=target>=0 && !m.alive[target]
 if rejected {task.oil_route_pending=false;task.return_only=true}
 if target>=0 {
  tx,ty:=int(m.world.units[target].x),int(m.world.units[target].y)
  sqm:=movement_live_sqm(&m.world,&m.assets,m.motions,m.alive);defer delete(sqm)
  view:=m.world;view.terrain_flags=sqm
  gx,gy=native_point_move_goal(&view,m.assets.movement_masks[2],m.assets.rules[m.world.units[index].kind].flags,px,py,tx,ty)
  face_x,face_y=tx+1,ty+1
 }
 task.oil_goal_x,task.oil_goal_y=i16(gx),i16(gy)
 _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2);m.motions[index].wait=25
 x,y,found:=native_oil_exit_tile(&m.world,&m.assets,px,py,gx,gy,index,m.motions,m.alive)
 if !found {match_retire_trapped_miner(m,index);return}
 task.exit_wait=25;m.alive[index]=true
 tanker_motion_clear(&m.motions[index]);m.motions[index].tanker_hold=25
 m.motions[index].tanker_stop=extracting && target<0 || rejected
 m.world.units[index].x,m.world.units[index].y=u16(x),u16(y)
 motion:=&m.motions[index];motion.x,motion.y=i16(x*32+16),i16(y*32+16);motion.direction=native_facing_to_tile(x,y,face_x,face_y);motion.flags|=0x20
 if target>=0 {motion.sound=0} // 004ef210 clears the supplied sound byte on internal reissue.
 for len(m.render_order)<len(m.world.units) {m.render_order=append_value(int,m.render_order,0)}
 m.render_order_count=initialize_native_draw_order(m.render_order,m.motions)
}

match_advance_oil_work :: proc(m:^Match_State) {
 if !oil_work_supported(m) {advance_oil_harvest_orders(&m.world,&m.assets,&m.motions,&m.alive,&m.orders,m.build_orders,&m.harvest_orders,m.construction,&m.gold_mine_stock);return}
 for &task,i in m.harvest_orders {
  if task.source!=.Oil || !task.active {continue}
  if m.hit_points[i]<=0 {task={};continue}
  if m.motions[i].tanker_active {continue}
  if match_oil_contained(m,i) {
   parent:=task.mine if task.phase==.Mining else task.depot
   if !m.alive[parent] {task.work_ticks=0}
   if task.work_ticks>0 {task.work_ticks-=1}
   if task.work_ticks>0 {m.motions[i].wait=u8(task.work_ticks);continue}
   match_exit_oil_work(m,i);continue
  }
  if !m.alive[i] || task.exit_wait>0 || task.phase==.Entering_Mine || task.phase==.Entering_Depot {continue}
  if task.phase==.Exiting_Depot {
   if task.return_only {cargo,mine:=task.cargo_flags,task.mine;task={source=.Oil,cargo_flags=cargo,mine=mine,depot=-1,return_only=true};continue}
   task.phase=.Returning
  }
  if task.oil_route_pending {
   target:=task.depot if task.phase==.To_Depot else task.mine
   task.oil_route_pending=false
   if target<0 || target>=len(m.alive) || !m.alive[target] {
    if task.phase==.To_Depot {match_oil_retarget_delivery(m,i)}else{worker_harvest_cancel(&task)}
    continue
   }
   route,found:=plan_gold_harvest_leg(&m.world,&m.assets,m.motions,m.alive,i,target,24 if task.phase==.To_Depot else 23)
   move_order_clear(&m.orders[i])
   if found {m.orders[i]=route}else{task.route_blocked=true}
  }
  if task.route_blocked || m.orders[i].active {continue}
  extracting:=task.phase==.To_Mine || task.phase==.Returning
  if extracting {
   if task.mine<0 || task.mine>=len(m.alive) || !m.alive[task.mine] || !oil_platform_kind(m.world.units[task.mine].kind) || m.world.units[task.mine].owner!=m.world.units[i].owner {worker_harvest_cancel(&task);continue}
   match_commit_oil_entry(m,i,task.mine,true)
  } else if task.phase==.To_Depot {
   if task.cargo_flags&0x20==0 {worker_harvest_cancel(&task);continue}
   target:=task.depot
   if target<0 || target>=len(m.alive) || !m.alive[target] || !native_harvest_depot_ready(m.construction,target) {
    match_oil_retarget_delivery(m,i)
    continue
   }
   match_commit_oil_entry(m,i,target,false)
  } else if task.phase==.Mining && task.cargo_flags&0x20!=0 {
   // Old visible-work checkpoints already reserved this load.
   if task.mine<0 || task.mine>=len(m.world.units) || !oil_platform_kind(m.world.units[task.mine].kind) {
    task.depot=oil_select_depot(m,i);task.phase=.To_Depot if task.depot>=0 else .Wait_Depot;task.active=task.depot>=0;task.oil_route_pending=task.active;continue
   }
   task.inside_mine=true;task.cargo_flags|=0x10
   if task.mine>=0 && task.mine<len(m.alive) && m.alive[task.mine] {task.cargo_flags|=8}
   match_oil_contain(m,i,task.mine)
  } else if task.phase==.Wait_Depot {
   task.depot=oil_select_depot(m,i);task.phase=.To_Depot if task.depot>=0 else .Wait_Depot;task.active=task.depot>=0;task.oil_route_pending=task.active
  }
 }
}

game_save_oil_work_valid :: proc(save:^Game_Save) -> bool {
 for task,i in save.harvest_orders {
  motion:=save.motions[i]
  if task.source!=.Oil {if task.oil_route_pending || task.oil_goal_x!=0 || task.oil_goal_y!=0 {return false};continue}
  if !oil_tanker_kind(save.world.units[i].kind) {return false}
  if save.version<22 {if task.inside_mine || task.oil_route_pending || motion.mine_entry_stage!=0 || depot_work_phase(task.phase) || task.oil_goal_x!=0 || task.oil_goal_y!=0 {return false};continue}
  if !oil_tanker_kind(save.world.units[i].kind) || task.repair || task.oil_goal_x<0 || task.oil_goal_y<0 || int(task.oil_goal_x)>=save.world.width || int(task.oil_goal_y)>=save.world.height || task.exit_wait>25 {return false}
  if !task.active {if task.inside_mine || motion.mine_entry_stage!=0 || task.oil_route_pending {return false};continue}
  if task.cargo_flags&0xc0!=0 || task.oil_route_pending && save.orders[i].active {return false}
  if save.hit_points[i]<=0 || save.passenger_carriers[i]>=0 || save.attacks[i].active || save.build_orders[i].active || len(save.world.terrain_flags)!=save.world.width*save.world.height || len(save.world.region_ids)!=len(save.world.terrain_flags) {return false}
  source:=task.phase==.To_Mine || task.phase==.Returning || task.phase==.Entering_Mine || task.phase==.Mining
  parent:=task.mine if source else task.depot
  if parent<0 || parent>=len(save.world.units) {return false}
  kind:=save.world.units[parent].kind
  if source && !oil_platform_kind(kind) || !source && kind!=72 && kind!=73 && kind!=84 && kind!=85 {return false}
  if task.oil_route_pending && task.phase!=.To_Depot && task.phase!=.Returning && task.phase!=.Exiting_Depot {return false}
  if task.route_blocked && (save.orders[i].active || task.oil_route_pending || task.phase!=.To_Mine && task.phase!=.Returning && task.phase!=.To_Depot) {return false}
  if task.phase==.Entering_Mine || task.phase==.Entering_Depot {
   expected:=u8(0 if source else 0x20|u8(8 if !task.return_only else 0))
   if !save.alive[i] || motion.mine_entry_stage!=1 || motion.state!=3 || motion.wait==0 || task.cargo_flags!=expected || task.work_ticks!=0 || task.inside_mine || task.exit_wait!=0 || save.orders[i].active || task.oil_route_pending {return false}
  } else if task.phase==.Mining && task.inside_mine || task.phase==.Depositing {
   if save.alive[i] || motion.mine_entry_stage!=0 || task.work_ticks<0 || task.work_ticks>150 || task.exit_wait!=0 || save.orders[i].active || task.oil_route_pending || save.selected==i || save.selected_flags[i] {return false}
   if source {if task.return_only || task.cargo_flags!=0x30 && task.cargo_flags!=0x38 {return false}}
   else if task.inside_mine || task.cargo_flags!=u8(0x10|u8(8 if !task.return_only else 0)) {return false}
  } else {
   if !save.alive[i] || motion.mine_entry_stage!=0 || task.inside_mine {return false}
   if task.phase==.To_Depot && task.cargo_flags&0x20==0 || (task.phase==.To_Mine || task.phase==.Returning) && task.cargo_flags&0x20!=0 {return false}
   if task.phase==.Mining && (task.work_ticks<0 || task.work_ticks>150 || task.cargo_flags&0x20==0 || task.return_only) {return false}
   if task.phase==.Exiting_Depot && (task.work_ticks!=0 || task.exit_wait==0 || task.cargo_flags!=0x10 || task.return_only && task.oil_route_pending) {return false}
  }
 }
 return true
}

match_sync_oil_platform_frames :: proc(m:^Match_State) {
 for &task,i in m.harvest_orders {if task.source==.Oil && m.hit_points[i]<=0 {task={};m.motions[i].mine_entry_stage=0}}
 // 004ee6a0 releases all contained units, including empty depositors.
 // Keep the release checkpoint in saves/snapshots taken in the death update.
 for &task,i in m.harvest_orders {if match_oil_contained(m,i) {
  parent:=task.mine if task.phase==.Mining else task.depot
  if !m.alive[parent] {task.work_ticks=1;m.motions[i].wait=1}
 }}
 for unit,parent in m.world.units {if oil_platform_kind(unit.kind) && m.alive[parent] {
  occupied:=false;for task,i in m.harvest_orders {if task.phase==.Mining && task.mine==parent && match_oil_contained(m,i) {occupied=true;break}}
  frame:=u8(2 if occupied else 0);if m.motions[parent].frame!=frame {m.motions[parent].frame=frame;m.motions[parent].flags|=0x20}
 }}
}
