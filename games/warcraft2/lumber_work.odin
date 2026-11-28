package warcraft2

// 004eaf20/004e3010/004eaf60: ordered perimeter search, sizes 3..13.
// Each ring must touch the worker's ground region to permit another ring.
native_lumber_search :: proc(world:^Pud,x,y:int) -> (int,int,bool) {
 if x<0 || y<0 || x>=world.width || y>=world.height || len(world.region_ids)!=world.width*world.height || len(world.terrain_flags)!=len(world.region_ids) {return x,y,false}
 region:=world.region_ids[y*world.width+x]
 dx,dy:=[4]int{1,0,-1,0},[4]int{0,1,0,-1}
 px,py:=x,y
 for size:=3;size<15;size+=2 {
  px-=1;py-=1;touches:=false
  for side in 0..<4 {
   for step in 0..<size {
    if (step!=0 || side==0) && px>=0 && py>=0 && px<world.width && py<world.height {
     cell:=world.region_ids[py*world.width+px]
     if cell==region {touches=true}
     else if cell==0xfffe {
      for yy in max(0,py-1)..=min(world.height-1,py+1) {for xx in max(0,px-1)..=min(world.width-1,px+1) {
       at:=yy*world.width+xx
       if world.region_ids[at]==region && world.terrain_flags[at]&0x9ce==0 {return px,py,true}
      }}
     }
    }
    px+=dx[side];py+=dy[side]
   }
   px-=dx[side];py-=dy[side]
  }
  if !touches {break}
 }
 return px,py,false
}

native_lumber_supported :: proc(world:^Pud,assets:^Unit_Assets) -> bool {
 return world.width>0 && len(world.region_ids)==world.width*world.height && len(world.terrain_flags)==len(world.region_ids) && len(assets.movement_masks)>0 && len(assets.script)>0
}

native_lumber_route :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,worker,x,y:int) -> (Move_Order,bool) {
 if worker<0 || worker>=len(world.units) || x<0 || y<0 || x>=world.width || y>=world.height {return {},false}
 sx,sy:=motion_tile_anchor(motions[worker],world.units[worker],assets)
 sqm:=movement_live_sqm(world,assets,motions,alive);defer delete(sqm)
 view:=world^;view.terrain_flags=sqm
 gx,gy:=native_point_move_goal(&view,unit_movement_mask(assets,world.units[worker]),assets.rules[world.units[worker].kind].flags,sx,sy,x,y)
 return {active=true,native_point=true,native_pending=true,native_order=23,native_goal_x=i16(gx),native_goal_y=i16(gy)},true
}

native_lumber_release_claim :: proc(world:^Pud,motion:^Native_Motion) {
 if motion.lumber_claim>0 {
  at:=int(motion.lumber_claim)-1
  if at<len(world.region_ids) && world.region_ids[at]==0xfffc {world.region_ids[at]=0xfffe}
  motion.lumber_claim=0
 }
}

native_lumber_depot_route :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,worker:int,construction:[]Construction_State,cargo:u8) -> (int,Move_Order,bool) {
 depot,route,found:=find_lumber_depot_route(world,assets,motions,alive,worker,construction,cargo)
 if found && native_ground_pursuit_supported(world,assets,motions,worker,depot) {
  move_order_clear(&route)
  // Even an adjacent worker commits order 24 before the entry callback.
  route,found=native_resource_harvest_route(world,assets,motions,alive,worker,depot,24,true)
 }
 return depot,route,found
}

match_lumber_reconcile :: proc(m:^Match_State) {
 for &motion,i in m.motions {if motion.lumber_claim>0 || m.harvest_orders[i].native_lumber && m.harvest_orders[i].cargo_flags&2!=0 {
  task:=&m.harvest_orders[i]
  if !m.alive[i] || m.hit_points[i]<=0 || !task.native_lumber || !task.active || task.phase!=.Mining || motion.lumber_claim!=u32(task.mine+1) {
   native_lumber_release_claim(&m.world,&motion)
   if task.cargo_flags&2!=0 {task.cargo_flags&=0xf5}
  }
 }}
}

match_lumber_retarget :: proc(m:^Match_State,index:int) -> bool {
 task:=&m.harvest_orders[index];motion:=&m.motions[index]
 native_lumber_release_claim(&m.world,motion);task.cargo_flags&=0xf5
 sx,sy:=motion_tile_anchor(motion^,m.world.units[index],&m.assets)
 sqm:=movement_live_sqm(&m.world,&m.assets,m.motions,m.alive);defer delete(sqm)
 view:=m.world;view.terrain_flags=sqm
 x,y,found:=native_lumber_search(&view,sx,sy)
 move_order_clear(&m.orders[index])
 if !found {worker_harvest_cancel(task);_=native_motion_start(m.assets.script,motion,m.world.units[index].kind,2);motion.wait=3;return false}
 task.mine=y*m.world.width+x;task.phase=.To_Mine;task.work_ticks=0;task.route_blocked=false
 route,ok:=native_lumber_route(&m.world,&m.assets,m.motions,m.alive,index,x,y)
 if ok {m.orders[index]=route}
 _=native_motion_start(m.assets.script,motion,m.world.units[index].kind,4);motion.wait=3
 return ok
}

match_lumber_choose_sound :: proc(m:^Match_State,index:int) {
 m.presentation_rng=m.presentation_rng*0x41c64e6d+0x3039
 value:=(m.presentation_rng>>16)&0x7fff
 m.motions[index].sound=u8(34+((value>>8)&3))
}

// 004c9a10 is visited at script checkpoints, never once per simulation tick.
match_lumber_work_checkpoint :: proc(m:^Match_State,index:int) {
 task:=&m.harvest_orders[index];motion:=&m.motions[index]
 if !task.native_lumber || !task.active || task.phase!=.Mining {return}
 at:=task.mine
 if at<0 || at>=len(m.world.region_ids) {worker_harvest_cancel(task);return}
 x,y:=at%m.world.width,at/m.world.width
 if task.cargo_flags&2==0 {
  if m.world.region_ids[at]!=0xfffe {_=match_lumber_retarget(m,index);return}
  task.work_ticks=0;motion.direction=native_facing_to_tile(int(motion.x)/32,int(motion.y)/32,x,y);motion.flags|=0x20
  m.world.region_ids[at]=0xfffc;motion.lumber_claim=u32(at+1);task.cargo_flags|=10
  match_lumber_choose_sound(m,index);return
 }
 if m.world.region_ids[at]!=0xfffc {_=match_lumber_retarget(m,index);return}
 if task.work_ticks<50 {task.work_ticks+=1;match_lumber_choose_sound(m,index);return}
 task.cargo_flags&=0xfd;motion.lumber_claim=0
 sx,sy:=motion_tile_anchor(motion^,m.world.units[index],&m.assets)
 _=native_chop_tree_patch(&m.world,m.tree_table,x,y,sx,sy)
 task.cargo_flags|=0x20;motion.frame=0;motion.flags|=0x20
 depot,route,found:=native_lumber_depot_route(&m.world,&m.assets,m.motions,m.alive,index,m.construction,task.cargo_flags)
 move_order_clear(&m.orders[index])
 if found {task.depot=depot;task.phase=.To_Depot;m.orders[index]=route;m.orders[index].native_pending=false}
 else {task.active=false;task.depot=-1;task.phase=.Wait_Depot}
 _=native_motion_start(m.assets.script,motion,m.world.units[index].kind,2);motion.wait=3
}

game_save_lumber_valid :: proc(save:^Game_Save) -> bool {
 claimed:=make([]bool,save.world.width*save.world.height,context.temp_allocator)
 for task,i in save.harvest_orders {
  claim:=save.motions[i].lumber_claim
  if task.native_lumber {
   if save.version<26 || task.source!=.Lumber || !worker_kind(save.world.units[i].kind) || task.repair {return false}
   if task.cargo_flags&2!=0 && claim==0 {return false}
   if task.active && (len(save.world.region_ids)!=len(claimed) || len(save.world.terrain_flags)!=len(claimed)) {return false}
   if task.active && !task.return_only && (task.mine<0 || task.mine>=len(claimed)) {return false}
   if task.phase==.Mining && task.active && (task.work_ticks<0 || task.work_ticks>50 || !save.alive[i]) {return false}
  }
  if claim>0 {
   if save.version<26 || int(claim)>len(claimed) || claimed[claim-1] || !task.native_lumber || !task.active || task.phase!=.Mining || claim!=u32(task.mine+1) || task.cargo_flags&2==0 {return false}
   claimed[claim-1]=true
  }
 }
 return true
}
