package warcraft2

NATIVE_MINE_EXIT_WAIT :: 25

Native_Mine_Entry :: struct {stock:int,count,cargo,frame,timer,order:u8,hidden:bool}
// 004c9820's contained visit for a nonempty gold mine. Visibility/selection
// removal and the first animation visit are handled separately by the caller.
native_mine_entry :: proc(stock:int,count,cargo,frame:u8) -> Native_Mine_Entry {
 result:=Native_Mine_Entry{stock=stock,count=count+1,cargo=cargo|0x10,frame=frame,timer=150,order=26,hidden=true}
 if frame==0 {result.frame=1}
 if stock>0 {result.stock-=1;result.cargo|=0x20;if result.stock>0 {result.cargo|=8}else{result.cargo&=0xf7}}
 return result
}

// 004c9bf0 selects the 3x3 mine rectangle; 004ee9f0 searches with limit 12
// and no region restriction. It uses the queued goal to orient the search.
native_mine_exit_tile :: proc(world:^Pud,assets:^Unit_Assets,x,y,gx,gy,moving:int,motions:[]Native_Motion=nil,alive:[]bool=nil) -> (int,int,bool) {
 return native_builder_reposition_tile(world,assets,0,x,y,gx,gy,3,3,moving,motions,alive,12)
}

harvest_mine_contained :: proc(world:^Pud,harvest:[]Harvest_Order,index:int) -> bool {
 if index<0 || index>=len(world.units) || index>=len(harvest) {return false}
 task:=harvest[index]
 return task.inside_mine && task.active && !task.repair && !task.return_only && task.source==.Gold && task.phase==.Mining && task.mine>=0 && task.mine<len(world.units) && world.units[task.mine].kind==92 && worker_kind(world.units[index].kind)
}

match_mine_contained :: proc(m:^Match_State,index:int) -> bool {
 return index>=0 && index<len(m.hit_points) && m.hit_points[index]>0 && harvest_mine_contained(&m.world,m.harvest_orders,index)
}

// Map presence (alive) excludes contained units; living-unit checks must not.
match_unit_living :: proc(m:^Match_State,index:int) -> bool {
 return index>=0 && index<len(m.alive) && (m.alive[index] || match_mine_contained(m,index) || match_depot_contained(m,index) || match_oil_contained(m,index) || match_transport_loaded(m,index))
}

match_retire_trapped_miner :: proc(m:^Match_State,index:int) {
 m.motions[index].mine_entry_stage=0
 m.harvest_orders[index].inside_mine=false
 m.alive[index]=true
 remove_dead_unit(&m.world,&m.assets,index,m.alive,m.hit_points,m.motions,m.assets.script,m.death_effects,m.impact_effects,m.attacks,m.orders,m.projectiles,&m.selected,false)
 m.harvest_orders[index]={};m.selected_flags[index]=false
 if index<len(m.raised_corpse_used) {m.raised_corpse_used[index]=true}
}

match_advance_gold_harvest :: proc(m:^Match_State) {
 match_commit_mine_entries(m)
 n:=len(m.world.units)
 contained:=make([]bool,n,context.temp_allocator)
 mines:=make([]int,n,context.temp_allocator)
 for i in 0..<n {
  if match_mine_contained(m,i) {contained[i]=true;mines[i]=m.harvest_orders[i].mine;m.alive[i]=true}
 }
 // The shared economy routine advances timers/reservations. Restore map
 // presence only inside this call; re-hide before combat, motion and fog.
 advance_gold_harvest_orders(&m.world,&m.assets,&m.motions,&m.alive,&m.orders,m.build_orders,&m.harvest_orders,&m.gold_mine_stock,m.construction)
 for was_inside,i in contained {if was_inside {m.alive[i]=false}}
 supported:=len(m.world.terrain_flags)==m.world.width*m.world.height && len(m.world.region_ids)==len(m.world.terrain_flags) && len(m.assets.movement_masks)>0 && len(m.assets.movement_flags)>0
 for &task,i in m.harvest_orders {
  if i>=n || i>=len(m.hit_points) || m.hit_points[i]<=0 {continue}
  if contained[i] && task.active && task.phase==.Mining {
   if m.motions[i].state!=2 {_=native_motion_start(m.assets.script,&m.motions[i],m.world.units[i].kind,2)}
   continue
  }
  if contained[i] && (!task.active || task.phase!=.Mining) {
   mine:=mines[i];mx,my:=int(m.world.units[mine].x),int(m.world.units[mine].y)
   gx,gy:=mx,my
   if task.phase==.To_Depot && task.depot>=0 && task.depot<n && m.alive[task.depot] {
    // Admission already clipped +84 before 004ee9f0 runs its search.
    if m.orders[i].native_point {gx,gy=int(m.orders[i].native_goal_x),int(m.orders[i].native_goal_y)}
    else {gx,gy=int(m.world.units[task.depot].x),int(m.world.units[task.depot].y)}
   }
   x,y,found:=native_mine_exit_tile(&m.world,&m.assets,mx,my,gx,gy,i,m.motions,m.alive)
   if !found {match_retire_trapped_miner(m,i);continue}
   task.inside_mine=false;task.exit_wait=NATIVE_MINE_EXIT_WAIT if task.active else 0;m.alive[i]=true
   m.motions[i].x,m.motions[i].y=i16(x*32+16),i16(y*32+16)
   m.world.units[i].x,m.world.units[i].y=u16(x),u16(y)
   _=native_motion_start(m.assets.script,&m.motions[i],m.world.units[i].kind,2)
   for len(m.render_order)<n {m.render_order=append_value(int,m.render_order,0)}
   m.render_order_count=initialize_native_draw_order(m.render_order,m.motions)
   continue
  }
  if !supported || !m.alive[i] || !task.active || task.source!=.Gold || task.phase!=.Mining || task.repair || task.return_only || task.cargo_flags&0xa0!=0xa0 || !worker_kind(m.world.units[i].kind) || task.mine<0 || task.mine>=n || m.world.units[task.mine].kind!=92 {continue}
  match_contain_gold_miner(m,i)
 }
}

match_contain_gold_miner :: proc(m:^Match_State,index:int) {
 mine:=m.harvest_orders[index].mine
 m.harvest_orders[index].inside_mine=true;m.alive[index]=false
 m.motions[index].mine_entry_stage=0
 m.motions[index].x,m.motions[index].y=i16(int(m.world.units[mine].x)*32+16),i16(int(m.world.units[mine].y)*32+16)
 m.world.units[index].x,m.world.units[index].y=m.world.units[mine].x,m.world.units[mine].y
 _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2)
 m.selected_flags[index]=false;if m.selected==index {m.selected=-1}
}

match_sync_mine_frames :: proc(m:^Match_State) {
 for &task,i in m.harvest_orders {if i<len(m.hit_points) && m.hit_points[i]<=0 && depot_work_phase(task.phase) {task={};m.motions[i].mine_entry_stage=0}}
 for &task,i in m.harvest_orders {if !m.alive[i] && task.phase==.Entering_Mine {task={};m.motions[i].mine_entry_stage=0}}
 counts:=make([]int,len(m.world.units),context.temp_allocator)
 for task,i in m.harvest_orders {if match_mine_contained(m,i) {counts[task.mine]+=1}}
 for unit,i in m.world.units {if unit.kind==92 && m.alive[i] {
  frame:=u8(1 if counts[i]>0 else 0)
  if m.motions[i].frame!=frame {m.motions[i].frame=frame;m.motions[i].flags|=0x20}
 }}
}

game_save_mine_containment_valid :: proc(save:^Game_Save) -> bool {
 for task,i in save.harvest_orders {
  if task.source==.Oil {continue}
  if task.inside_mine {
   if save.version<19 || !harvest_mine_contained(&save.world,save.harvest_orders,i) || i>=len(save.alive) || save.alive[i] || i>=len(save.hit_points) || save.hit_points[i]<=0 || i>=len(save.orders) || save.orders[i].active || task.route_blocked || task.exit_wait!=0 || task.cargo_flags&0xa0!=0xa0 || task.work_ticks<0 || task.work_ticks>GOLD_MINE_WORK_TICKS || i>=len(save.passenger_carriers) || save.passenger_carriers[i]>=0 || len(save.world.terrain_flags)!=save.world.width*save.world.height || len(save.world.region_ids)!=len(save.world.terrain_flags) {return false}
   if save.selected==i || i<len(save.selected_flags) && save.selected_flags[i] {return false}
   if i>=len(save.attacks) || save.attacks[i].active || i>=len(save.build_orders) || save.build_orders[i].active {return false}
  }
  if task.exit_wait!=0 && task.phase!=.Exiting_Depot && (save.version<19 || task.exit_wait>NATIVE_MINE_EXIT_WAIT || task.inside_mine || i>=len(save.alive) || !save.alive[i] || !task.active || task.repair || task.return_only || task.route_blocked || task.source!=.Gold || task.cargo_flags&0xa0!=0xa0 || task.phase!=.To_Depot && task.phase!=.Wait_Depot || i>=len(save.world.units) || !worker_kind(save.world.units[i].kind)) {return false}
 }
 return true
}
