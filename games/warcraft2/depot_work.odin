package warcraft2

depot_work_phase :: proc(phase:Harvest_Phase) -> bool {return phase==.Entering_Depot || phase==.Depositing || phase==.Exiting_Depot}

harvest_depot_contained :: proc(world:^Pud,tasks:[]Harvest_Order,index:int) -> bool {
 if index<0 || index>=len(world.units) || index>=len(tasks) {return false}
 task:=tasks[index]
 return task.active && !task.repair && task.phase==.Depositing && (task.source==.Gold || task.source==.Lumber) && worker_kind(world.units[index].kind) && task.depot>=0 && task.depot<len(world.units)
}
match_depot_contained :: proc(m:^Match_State,index:int) -> bool {return index>=0 && index<len(m.hit_points) && m.hit_points[index]>0 && harvest_depot_contained(&m.world,m.harvest_orders,index)}

// 004c9bf0 chooses the fixed town-hall rectangle after 004c96a0 sets bit 4.
// Lumber mills use the 3x3 rectangle, without a region restriction (004ee9f0).
native_depot_exit_tile :: proc(world:^Pud,assets:^Unit_Assets,x,y,gx,gy,moving:int,town:bool,motions:[]Native_Motion=nil,alive:[]bool=nil) -> (int,int,bool) {
 size:=4 if town else 3
 return native_builder_reposition_tile(world,assets,0,x,y,gx,gy,size,size,moving,motions,alive,12)
}

match_commit_depot_entries :: proc(m:^Match_State) {
 if len(m.world.terrain_flags)!=m.world.width*m.world.height || len(m.world.region_ids)!=len(m.world.terrain_flags) {return}
 for &task,i in m.harvest_orders {
  if !task.active || task.repair || task.phase!=.To_Depot || task.source!=.Gold && task.source!=.Lumber || task.route_blocked || task.exit_wait!=0 || !m.alive[i] || m.orders[i].active || !worker_kind(m.world.units[i].kind) || task.cargo_flags&0x20==0 {continue}
  depot:=task.depot
  if depot<0 || depot>=len(m.alive) || !m.alive[depot] || !native_harvest_depot_ready(m.construction,depot) || m.world.units[depot].owner!=m.world.units[i].owner {continue}
  flags:=m.assets.rules[m.world.units[depot].kind].flags
  if flags&0x1000==0 && (task.source!=.Lumber || flags&0x40000==0) {continue}
  x,y:=motion_tile_anchor(m.motions[i],m.world.units[i],&m.assets)
  reached,_,_:=native_ground_harvest_arrival(&m.world,m.assets.rules[m.world.units[i].kind].flags,x,y,live_waypoint_target(&m.world,&m.assets,m.motions,depot))
  if !reached {task.route_blocked=true;continue}
  if native_mine_entry_commit(m.assets.script,&m.motions[i],m.world.units[i].kind) {
   m.motions[i].flags|=0x20
   task.phase=.Entering_Depot;task.work_ticks=0
   task.cargo_flags&=0xe7;if !task.return_only {task.cargo_flags|=8}
   // 004c9d30 drops selection before queuing order 25.
   m.selected_flags[i]=false;if m.selected==i {m.selected=-1}
  }
 }
}

match_tick_depot_entry :: proc(m:^Match_State,index:int) {
 task:=&m.harvest_orders[index];motion:=&m.motions[index]
 result:=native_mine_entry_tick(m.assets.script,motion,m.world.units[index].kind,native_spell_motion_modifier(m.speed_modifiers[index]),true)
 if !result.valid || !result.checkpoint {return}
 depot:=task.depot
 if depot<0 || depot>=len(m.alive) || !m.alive[depot] || !native_harvest_depot_ready(m.construction,depot) {
  if motion.mine_entry_stage==2 {match_retire_trapped_miner(m,index)}
  else {motion.mine_entry_stage=0;worker_harvest_cancel(task);_=native_motion_start(m.assets.script,motion,m.world.units[index].kind,2)}
  return
 }
 if motion.mine_entry_stage==1 {
  x,y:=motion_tile_anchor(motion^,m.world.units[index],&m.assets)
  x,y=native_mine_entry_first_visit(motion,x,y,int(m.world.units[depot].x),int(m.world.units[depot].y))
  m.world.units[index].x,m.world.units[index].y=u16(x),u16(y);task.cargo_flags|=0x10
  return
 }
 unit:=m.world.units[index]
 cargo,accepted:=native_harvest_deposit(&m.world.player_resources[unit.owner],task.cargo_flags,m.assets.rules[unit.kind].flags,m.assets.rules[m.world.units[depot].kind].flags,native_harvest_structure_bonuses(&m.world,m.alive,m.construction,unit.owner))
 if !accepted {match_retire_trapped_miner(m,index);return}
 task.cargo_flags=cargo;task.phase=.Depositing;task.work_ticks=150
 m.alive[index]=false;motion.mine_entry_stage=0
 m.world.units[index].x,m.world.units[index].y=m.world.units[depot].x,m.world.units[depot].y
 motion.x,motion.y=i16(int(m.world.units[depot].x)*32+16),i16(int(m.world.units[depot].y)*32+16)
 _=native_motion_start(m.assets.script,motion,unit.kind,2);motion.wait=150
 m.selected_flags[index]=false;if m.selected==index {m.selected=-1}
}

match_exit_depot :: proc(m:^Match_State,index:int) {
 task:=&m.harvest_orders[index];depot:=m.world.units[task.depot]
 dx,dy:=int(depot.x),int(depot.y);gx,gy:=dx,dy;face_x,face_y:=dx,dy
 move_order_clear(&m.orders[index])
 if !task.return_only {
  if task.source==.Gold && task.mine>=0 && task.mine<len(m.alive) && m.alive[task.mine] && m.gold_mine_stock[task.mine]>0 {
   // Admission is queued before the exit search; caches wait until the hold.
   m.alive[index]=true
   route,found:=native_resource_harvest_route(&m.world,&m.assets,m.motions,m.alive,index,task.mine,23,true)
   m.alive[index]=false
   if found {m.orders[index]=route;gx,gy=int(m.world.units[task.mine].x),int(m.world.units[task.mine].y);face_x,face_y=gx+1,gy+1}
   else {task.return_only=true}
  } else if task.source==.Lumber && task.mine>=0 && task.mine<m.world.width*m.world.height {
   sqm:=movement_live_sqm(&m.world,&m.assets,m.motions,m.alive);defer delete(sqm)
   view:=m.world;view.terrain_flags=sqm
   gx,gy=native_point_move_goal(&view,unit_movement_mask(&m.assets,m.world.units[index]),m.assets.rules[m.world.units[index].kind].flags,dx,dy,task.mine%m.world.width,task.mine/m.world.width)
   m.orders[index]={active=true,native_point=true,native_pending=true,native_order=23,native_goal_x=i16(gx),native_goal_y=i16(gy)}
   face_x,face_y=gx,gy
  } else {task.return_only=true}
 }
 if m.orders[index].native_point {gx,gy=int(m.orders[index].native_goal_x),int(m.orders[index].native_goal_y)}
 _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2);m.motions[index].wait=25
 x,y,found:=native_depot_exit_tile(&m.world,&m.assets,dx,dy,gx,gy,index,task.cargo_flags&4!=0,m.motions,m.alive)
 if !found {match_retire_trapped_miner(m,index);return}
 task.cargo_flags&=0xf3;task.phase=.Exiting_Depot;task.exit_wait=25
 m.alive[index]=true;m.world.units[index].x,m.world.units[index].y=u16(x),u16(y)
 motion:=&m.motions[index];motion.x,motion.y=i16(x*32+16),i16(y*32+16)
 motion.direction=native_facing_to_tile(x,y,face_x,face_y)
 _=native_motion_start(m.assets.script,motion,m.world.units[index].kind,2);motion.wait=25;motion.flags|=0x20
 for len(m.render_order)<len(m.world.units) {m.render_order=append_value(int,m.render_order,0)}
 m.render_order_count=initialize_native_draw_order(m.render_order,m.motions)
}

match_advance_depot_work :: proc(m:^Match_State) {
 for &task,i in m.harvest_orders {
  if task.source==.Oil {continue}
  if task.phase==.Depositing && match_depot_contained(m,i) {
   if task.work_ticks>0 {task.work_ticks-=1}
   if task.work_ticks>0 {m.motions[i].wait=u8(task.work_ticks);continue}
   match_exit_depot(m,i)
  } else if task.phase==.Exiting_Depot && task.exit_wait==0 {
   if task.return_only {cargo:=task.cargo_flags;task={cargo_flags=cargo};continue}
   if task.source==.Gold || task.native_lumber {task.phase=.Returning}
   else {
    move_order_clear(&m.orders[i])
    next,route,found:=find_lumber_patch_route(&m.world,m.tree_table,&m.assets,m.motions,m.alive,i,task.mine%m.world.width,task.mine/m.world.width,task.native_lumber)
    if found {task.mine=next;task.phase=.Returning;m.orders[i]=route}
    else {cargo:=task.cargo_flags;task={cargo_flags=cargo}}
   }
  }
 }
 match_commit_depot_entries(m)
}

game_save_depot_work_valid :: proc(save:^Game_Save) -> bool {
 for task,i in save.harvest_orders {
  if task.source==.Oil || !depot_work_phase(task.phase) {continue}
  if save.version<21 || !task.active || task.repair || task.inside_mine || task.route_blocked || task.source!=.Gold && task.source!=.Lumber || !worker_kind(save.world.units[i].kind) || save.hit_points[i]<=0 || save.passenger_carriers[i]>=0 || save.attacks[i].active || save.build_orders[i].active {return false}
  if task.depot<0 || task.depot>=len(save.world.units) || len(save.world.terrain_flags)!=save.world.width*save.world.height || len(save.world.region_ids)!=len(save.world.terrain_flags) {return false}
  kind:=save.world.units[task.depot].kind
  if kind!=74 && kind!=75 && kind!=76 && kind!=77 && kind!=88 && kind!=89 && kind!=90 && kind!=91 || task.source==.Gold && (kind==76 || kind==77) {return false}
  resource:=u8(0x80 if task.source==.Gold else 0x40)
  motion:=save.motions[i]
  #partial switch task.phase {
  case .Entering_Depot:
   expected:=resource|0x20|u8(8 if !task.return_only else 0)|u8(0x10 if motion.mine_entry_stage==2 else 0)
   if !save.alive[i] || motion.mine_entry_stage<1 || motion.mine_entry_stage>2 || motion.state!=3 || motion.wait==0 || task.work_ticks!=0 || task.exit_wait!=0 || task.cargo_flags!=expected || save.orders[i].active {return false}
  case .Depositing:
   expected:=resource|0x10|u8(8 if !task.return_only else 0)|u8(4 if kind!=76 && kind!=77 else 0)
   if save.alive[i] || motion.mine_entry_stage!=0 || task.work_ticks<0 || task.work_ticks>150 || task.exit_wait!=0 || task.cargo_flags!=expected || save.orders[i].active || save.selected==i || save.selected_flags[i] {return false}
  case .Exiting_Depot:
   if !save.alive[i] || motion.mine_entry_stage!=0 || task.exit_wait==0 || task.exit_wait>25 || task.work_ticks!=0 || task.cargo_flags!=resource|0x10 || task.return_only && save.orders[i].active {return false}
  case: return false
  }
 }
 return true
}
