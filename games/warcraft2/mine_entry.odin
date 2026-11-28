package warcraft2

// 004ed950 commits order 25 with walking script 3 and a three-visit delay.
// Stage 1 has not dispatched 004c9820; stage 2 has released its map tile.
native_mine_entry_commit :: proc(script:[]u8,motion:^Native_Motion,kind:u8) -> bool {
 if !native_motion_start(script,motion,kind,3) {return false}
 motion.wait=3;motion.mine_entry_stage=1
 return true
}

// 004eea80 visits the interpreter once. At a walking checkpoint it restarts
// the current order's script and immediately visits again before dispatch.
native_mine_entry_tick :: proc(script:[]u8,motion:^Native_Motion,kind:u8,modifier:i8,carrying:bool=false) -> Motion_Result {
 result:=native_motion_tick(script,motion,modifier,carrying)
 if !result.valid || !result.checkpoint {return result}
 if motion.state==3 {
  if !native_motion_start(script,motion,kind,3) {return {valid=false}}
  extra:=native_motion_tick(script,motion,modifier,carrying)
  result.valid=extra.valid;result.events|=extra.events
 }
 return result
}

// 004ce700 aims at a building anchor plus (1,1); 004c9820 releases the
// old occupancy and advances the logical tile without moving the pixels.
native_mine_entry_first_visit :: proc(motion:^Native_Motion,x,y,mine_x,mine_y:int) -> (int,int) {
 motion.direction=native_facing_to_tile(x,y,mine_x+1,mine_y+1)
 motion.flags|=0x20;motion.mine_entry_stage=2
 return x+int(MOTION_DX[motion.direction]),y+int(MOTION_DY[motion.direction])
}

match_commit_mine_entries :: proc(m:^Match_State) {
 if len(m.world.terrain_flags)!=m.world.width*m.world.height || len(m.world.region_ids)!=len(m.world.terrain_flags) {return}
 for &task,i in m.harvest_orders {
  if !task.active || task.repair || task.return_only || task.route_blocked || task.source!=.Gold || task.phase!=.To_Mine && task.phase!=.Returning || !m.alive[i] || m.orders[i].active || !worker_kind(m.world.units[i].kind) {continue}
  if task.mine<0 || task.mine>=len(m.alive) || !m.alive[task.mine] || m.world.units[task.mine].kind!=92 || m.gold_mine_stock[task.mine]<=0 {continue}
  if native_mine_entry_commit(m.assets.script,&m.motions[i],m.world.units[i].kind) {
   task.phase=.Entering_Mine;task.cargo_flags=0x80;task.work_ticks=0
  }
 }
}

match_tick_mine_entry :: proc(m:^Match_State,index:int) {
 if m.harvest_orders[index].source==.Oil {match_tick_oil_entry(m,index);return}
 if m.harvest_orders[index].phase==.Entering_Depot {match_tick_depot_entry(m,index);return}
 task:=&m.harvest_orders[index];motion:=&m.motions[index]
 result:=native_mine_entry_tick(m.assets.script,motion,m.world.units[index].kind,native_spell_motion_modifier(m.speed_modifiers[index]))
 if !result.valid {return} // Installed script compatibility is checked at load.
 if !result.checkpoint {return}
 mine:=task.mine
 valid:=mine>=0 && mine<len(m.alive) && m.alive[mine] && m.world.units[mine].kind==92
 if !valid {
  if motion.mine_entry_stage==2 {match_retire_trapped_miner(m,index)}
  else {motion.mine_entry_stage=0;worker_harvest_cancel(task);_=native_motion_start(m.assets.script,motion,m.world.units[index].kind,2)}
  return
 }
 if motion.mine_entry_stage==1 {
  x,y:=motion_tile_anchor(motion^,m.world.units[index],&m.assets)
  x,y=native_mine_entry_first_visit(motion,x,y,int(m.world.units[mine].x),int(m.world.units[mine].y))
  m.world.units[index].x,m.world.units[index].y=u16(x),u16(y)
  task.cargo_flags|=0x10
  return
 }
 if !native_gold_mine_extract(&m.gold_mine_stock[mine]) {match_retire_trapped_miner(m,index);return}
 task.phase=.Mining;task.work_ticks=GOLD_MINE_WORK_TICKS;task.cargo_flags=0xa0
 if m.gold_mine_stock[mine]==0 {m.alive[mine]=false;native_gold_release_depleted_workers(m.harvest_orders,mine)}
 match_contain_gold_miner(m,index)
 motion.wait=150
}

game_save_mine_entry_valid :: proc(save:^Game_Save) -> bool {
 for motion,i in save.motions {
  task:=save.harvest_orders[i]
  if task.source==.Oil || depot_work_phase(task.phase) {continue}
  if motion.mine_entry_stage==0 {if task.phase==.Entering_Mine {return false};continue}
  if save.version<20 || motion.mine_entry_stage>2 || motion.state!=3 || motion.wait==0 || task.phase!=.Entering_Mine || !task.active || task.source!=.Gold || task.repair || task.return_only || task.route_blocked || task.inside_mine || task.exit_wait!=0 || task.work_ticks!=0 || task.cargo_flags!=(0x80 if motion.mine_entry_stage==1 else 0x90) {return false}
  if !worker_kind(save.world.units[i].kind) || !save.alive[i] || save.hit_points[i]<=0 || save.orders[i].active || save.attacks[i].active || save.build_orders[i].active || save.passenger_carriers[i]>=0 {return false}
  if task.mine<0 || task.mine>=len(save.world.units) || save.world.units[task.mine].kind!=92 {return false}
  if len(save.world.terrain_flags)!=save.world.width*save.world.height || len(save.world.region_ids)!=len(save.world.terrain_flags) {return false}
 }
 return true
}
