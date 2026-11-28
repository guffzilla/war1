package warcraft2

native_demolition_allowed :: proc(rule:Unit_Rule) -> bool {return rule.flags&0x2000000!=0}
// 004dc970: context-click uses diplomacy, independent of target kind.
native_demolition_context_command :: proc(has_target:bool,relationship:u8) -> int {return 19 if has_target && relationship==0 else 3}

native_demolition_order :: proc(targeted:bool,region:i16,terrain:u16) -> int {
 return 20 if targeted || region==-2 || region==-3 || region==-4 || region==-5 || terrain&0xc!=0 else 21
}
native_demolition_unique_victims :: proc(cells:[8]int) -> ([8]int,int) {
 victims:[8]int;count:=0
 for id in cells {
  if id==0 {continue}
  duplicate:=false;for prior in victims[:count] {if prior==id {duplicate=true;break}}
  if !duplicate {victims[count]=id;count+=1}
 }
 return victims,count
}
native_demolition_after_hit :: proc(hp,invulnerability:int) -> int {return hp if invulnerability!=0 else max(0,hp-200)}
native_demolition_target_point :: proc(sx,sy,x,y,w,h:int) -> (int,int) {
 gx,gy:=x,y
 if gx<sx {if sx<gx+w-1 {gx+=w>>1} else {gx+=w-1}}
 if gy<sy {if gy+h-1<=sy {gy+=h-1} else {gy+=h>>1}}
 return gx,gy
}
demolition_region :: proc(world:^Pud,x,y:int) -> i16 {
 if x<0 || y<0 || x>=world.width || y>=world.height || len(world.region_ids)!=world.width*world.height {return 0}
 return i16(world.region_ids[y*world.width+x])
}
demolition_goal :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,index,target,input_x,input_y:int) -> (int,int,int) {
 x,y:=input_x,input_y
 if target>=0 {
  victim:=world.units[target];x,y=motion_tile_anchor(motions[target],victim,assets)
  if base:=unit_base_kind(victim.kind);int(base)<len(assets.rules) && assets.rules[base].flags&0x20!=0 {
   sx,sy:=motion_tile_anchor(motions[index],world.units[index],assets);w,h:=unit_footprint(assets,victim.kind)
   x,y=native_demolition_target_point(sx,sy,x,y,w,h)
  }
 }
 order:=native_demolition_order(target>=0,demolition_region(world,x,y),projectile_goal_sqm_flags(world,x,y))
 return x,y,1 if order==20 else 0
}
start_demolition :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,orders:[]Move_Order,attacks:[]Attack_Order,build:[]Build_Order,harvest:[]Harvest_Order,index,target,x,y:int) -> bool {
 if index<0 || index>=len(world.units) || index>=len(alive) || !alive[index] || int(world.units[index].kind)>=len(assets.rules) || !native_demolition_allowed(assets.rules[world.units[index].kind]) {return false}
 if target < -1 || target>=len(world.units) || target==index || target>=0 && !alive[target] {return false}
 if target<0 && (x<0 || y<0 || x>=world.width || y>=world.height) {return false}
 gx,gy,radius:=demolition_goal(world,assets,motions,index,target,x,y)
 sx,sy:=motion_tile_anchor(motions[index],world.units[index],assets)
 next:Move_Order
 if max(abs(gx-sx),abs(gy-sy))>radius {
  reachable:bool
  if radius==0 {path,ok:=find_move_route(world,assets,motions,alive,index,gx,gy);next={path=path,active=len(path)>0};reachable=ok}
  else {next,reachable=plan_attack_region_approach(world,assets,motions,alive,index,gx,gy,1,1,radius)}
  if !reachable {move_order_clear(&next);return false}
 }
 move_order_clear(&orders[index]);orders[index]=next
 attacks[index]={target=target,active=true,demolish=true,target_x=i16(x),target_y=i16(y)}
 build[index]={};worker_harvest_cancel(&harvest[index])
 return true
}
prepare_demolition :: proc(m:^Match_State,index:int) {
 attack:=&m.attacks[index]
 if !attack.active || !attack.demolish {return}
 target:=attack.target
 if target < -1 || target>=len(m.world.units) || target>=0 && !m.alive[target] {attack.active=false;move_order_clear(&m.orders[index]);_=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2);return}
 gx,gy,radius:=demolition_goal(&m.world,&m.assets,m.motions,index,target,int(attack.target_x),int(attack.target_y))
 sx,sy:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 if max(abs(gx-sx),abs(gy-sy))<=radius {
  move_order_clear(&m.orders[index]);motion:=&m.motions[index]
  facing:=motion.direction
  if gx!=sx || gy!=sy {facing=motion_facing_toward(gx-sx,gy-sy)}
  if motion.state!=4 || motion.direction!=facing {motion.direction=facing;_=native_motion_start(m.assets.script,motion,m.world.units[index].kind,4)}
 } else {
  if m.motions[index].state==4 {_=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2)}
  if !m.orders[index].active || attack.target_x!=i16(gx) || attack.target_y!=i16(gy) {
  next:Move_Order;reachable:bool
  if radius==0 {path,ok:=find_move_route(&m.world,&m.assets,m.motions,m.alive,index,gx,gy);next={path=path,active=len(path)>0};reachable=ok}
  else {next,reachable=plan_attack_region_approach(&m.world,&m.assets,m.motions,m.alive,index,gx,gy,1,1,radius)}
  if reachable {move_order_clear(&m.orders[index]);m.orders[index]=next} else {move_order_clear(&next)}
 }
 }
 attack.target_x,attack.target_y=i16(gx),i16(gy)
}
match_detonate_demolition :: proc(m:^Match_State,index:int) {
 if index<0 || index>=len(m.world.units) || !m.alive[index] || int(m.world.units[index].kind)>=len(m.assets.rules) || !native_demolition_allowed(m.assets.rules[m.world.units[index].kind]) {return}
 attack:=m.attacks[index]
 if !attack.active || !attack.demolish || attack.target < -1 || attack.target>=len(m.world.units) || attack.target>=0 && !m.alive[attack.target] {return}
 gx,gy,radius:=demolition_goal(&m.world,&m.assets,m.motions,index,attack.target,int(attack.target_x),int(attack.target_y))
 sx,sy:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 if max(abs(gx-sx),abs(gy-sy))>radius {return}
 _=native_demolish_map_terrain(&m.world,m.tree_table,m.demolition_tables,sx,sy)
 dx:=[8]int{1,-1,1,-1,0,0,1,-1};dy:=[8]int{1,1,-1,-1,1,-1,0,0}
 cells:[8]int
 for unit,victim in m.world.units {
  if !m.alive[victim] {continue}
  base:=unit_base_kind(unit.kind);if int(base)>=len(m.assets.rules) {continue};rule:=m.assets.rules[base]
  if rule.movement_class>=0 && rule.movement_class<len(m.assets.movement_flags) && m.assets.movement_flags[rule.movement_class]&4!=0 {continue}
  x,y:=motion_tile_anchor(m.motions[victim],unit,&m.assets);w,h:=unit_footprint(&m.assets,unit.kind)
  for cell in 0..<8 {if sx+dx[cell]>=x && sx+dx[cell]<x+w && sy+dy[cell]>=y && sy+dy[cell]<y+h {cells[cell]=victim+1}}
 }
 victims,count:=native_demolition_unique_victims(cells)
 for id in victims[:count] {
  victim:=id-1
  slot:=native_pool_first_free_slot(m.projectiles,m.death_effects,m.impact_effects)
  if slot>=0 {m.impact_effects[slot]=start_death_effect(m.assets.script,m.motions[victim])}
  for _ in 0..<2 {
   if !m.alive[victim] {break}
   record_combat_aggressor(&m.world,&m.assets,m.alive,m.attacks,m.offline_setup.statuses,m.offline_relationships,victim,index)
   if native_unit_damage_eligible(int(m.world.units[index].owner),int(m.world.units[victim].owner),0,native_spell_invulnerability_gate(m.unholy_armor_ticks,victim),200,false,false,0) {
    m.hit_points[victim]=native_demolition_after_hit(m.hit_points[victim],0)
    if m.hit_points[victim]==0 {remove_dead_unit(&m.world,&m.assets,victim,m.alive,m.hit_points,m.motions,m.assets.script,m.death_effects,m.impact_effects,m.attacks,m.orders,m.projectiles,&m.selected)}
   }
  }
 }
 remove_dead_unit(&m.world,&m.assets,index,m.alive,m.hit_points,m.motions,m.assets.script,m.death_effects,m.impact_effects,m.attacks,m.orders,m.projectiles,&m.selected)
 m.selected_flags[index]=false
 append(&m.sounds,Match_Sound{id=17,source=index,at_position=true})
}
