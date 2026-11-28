package warcraft2

native_repair_route :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,worker,target:int) -> (Move_Order,bool) {
 unit:=world.units[worker];x,y:=motion_tile_anchor(motions[worker],unit,assets)
 view:=world^;sqm:=movement_live_sqm(world,assets,motions,alive);defer delete(sqm);view.terrain_flags=sqm
 target_view:=live_waypoint_target(world,assets,motions,target)
 gx,gy:=native_point_move_goal(&view,unit_movement_mask(assets,unit),assets.rules[unit.kind].flags,x,y,target_view.x,target_view.y)
 return {active=true,native_point=true,native_pending=true,native_order=27,native_target=u32(target+1),native_goal_x=i16(gx),native_goal_y=i16(gy)},true
}

native_repair_queue_stop :: proc(task:^Harvest_Order) -> bool {
 if !task.active || !task.repair || !task.native_repair || task.phase!=.Mining {return false}
 task.repair_stop=true;return true
}

match_repair_cleanup :: proc(m:^Match_State) {
 for &task,i in m.harvest_orders {
  if task.native_repair && (!m.alive[i] || m.hit_points[i]<=0) {worker_harvest_cancel(&task)}
 }
}

match_repair_idle :: proc(m:^Match_State,index:int) {
 worker_harvest_cancel(&m.harvest_orders[index]);move_order_clear(&m.orders[index])
 _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2);m.motions[index].wait=3
}

match_repair_target_valid :: proc(m:^Match_State,index,target:int) -> bool {
 return target>=0 && target<len(m.world.units) && target!=index && m.alive[target] && m.hit_points[target]>0 && m.world.units[target].owner==m.world.units[index].owner && m.assets.rules[m.world.units[target].kind].flags&0x20!=0 && (!m.construction[target].active || m.construction[target].complete)
}

// 004be220: original dispatcher work callback, reached through script opcode 0.
match_repair_work_checkpoint :: proc(m:^Match_State,index:int) {
 task:=&m.harvest_orders[index]
 if !task.active || !task.repair || !task.native_repair || task.phase!=.Mining {return}
 target:=task.repair_target
 if task.repair_stop || !match_repair_target_valid(m,index,target) {match_repair_idle(m,index);return}
 rule:=m.assets.rules[m.world.units[target].kind]
 if !worker_repair_pulse(&m.hit_points[target],rule.max_hp,&m.construction[target].repair_credit,&m.world.player_resources[m.world.units[index].owner]) {match_repair_idle(m,index);return}
 m.construction[target].hp=i16(m.hit_points[target])
 // 004ce700 faces the target sprite's centre, including its footprint.
 m.motions[index].direction=native_facing_to_tile(int(m.motions[index].x),int(m.motions[index].y),int(m.motions[target].x),int(m.motions[target].y))
 m.motions[index].flags|=0x20
}

match_repair_update_goal :: proc(m:^Match_State,index:int) -> bool {
 order:=&m.orders[index];task:=&m.harvest_orders[index];target:=int(order.native_target)-1
 if !task.active || !task.repair || !task.native_repair || task.repair_target!=target || !match_repair_target_valid(m,index,target) {match_repair_idle(m,index);return false}
 x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 reached,gx,gy:=native_ground_harvest_arrival(&m.world,m.assets.rules[m.world.units[index].kind].flags,x,y,live_waypoint_target(&m.world,&m.assets,m.motions,target))
 order.native_goal_x,order.native_goal_y=i16(gx),i16(gy)
 if reached {
  move_order_clear(order);task.phase=.Mining
  _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,4);m.motions[index].wait=3
 }
 return true
}

game_save_repair_valid :: proc(save:^Game_Save) -> bool {
 for task,i in save.harvest_orders {
  if task.repair_stop && (!task.native_repair || !task.active || !task.repair || task.phase!=.Mining) {return false}
  if !task.native_repair {continue}
  if save.version<27 || !task.active || !task.repair || task.native_lumber || task.return_only || !worker_kind(save.world.units[i].kind) || !save.alive[i] || task.phase!=.To_Mine && task.phase!=.Mining {return false}
  target:=task.repair_target
  if target<0 || target>=len(save.world.units) || target==i || task.phase==.Mining && save.orders[i].active {return false}
  if save.construction[target].repair_credit<0 || save.construction[target].repair_credit>1 {return false}
 }
 return true
}
