package warcraft2

// 004e3550 enables Attack Ground when a selected unit has flag 0x4000.
// 004d8a40 enters original order 17. Arena transmits it as command 14.
native_attack_ground_allowed :: proc(assets:^Unit_Assets,kind:u8) -> bool {
 return int(kind)<len(assets.rules) && assets.rules[kind].flags&0x4000!=0
}
ground_attack_in_range :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,index,x,y:int) -> bool {
 unit:=world.units[index];sx,sy:=motion_tile_anchor(motions[index],unit,assets);w,h:=unit_footprint(assets,unit.kind)
 dx,dy:=max(0,max(x-(sx+w),sx-(x+1))),max(0,max(y-(sy+h),sy-(y+1)))
 return max(dx,dy)<unit_player_attack_range(world,assets,unit)
}
start_ground_attack :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,orders:[]Move_Order,attacks:[]Attack_Order,build:[]Build_Order,harvest:[]Harvest_Order,index,x,y:int) -> bool {
 if index<0 || index>=len(world.units) || index>=len(alive) || !alive[index] || x<0 || y<0 || x>=world.width || y>=world.height || !native_attack_ground_allowed(assets,world.units[index].kind) {return false}
 next:Move_Order
 if !ground_attack_in_range(world,assets,motions,index,x,y) {
  reachable:bool
  next,reachable=plan_attack_region_approach(world,assets,motions,alive,index,x,y,1,1,unit_attack_range_tiles(assets,world.units[index].kind))
  if !reachable {move_order_clear(&next);return false}
 }
 move_order_clear(&orders[index]);orders[index]=next
 attacks[index]={target=-1,active=true,ground=true,target_x=i16(x),target_y=i16(y)}
 build[index]={};worker_harvest_cancel(&harvest[index])
 return true
}
prepare_ground_attack :: proc(m:^Match_State,index:int) {
 attack:=&m.attacks[index]
 if !attack.active || !attack.ground {return}
 if !native_attack_ground_allowed(&m.assets,m.world.units[index].kind) {attack.active=false;return}
 if ground_attack_in_range(&m.world,&m.assets,m.motions,index,int(attack.target_x),int(attack.target_y)) {
  move_order_clear(&m.orders[index])
  facing:=motion_facing_toward(int(attack.target_x)*32+16-int(m.motions[index].x),int(attack.target_y)*32+16-int(m.motions[index].y))
  motion:=&m.motions[index]
  if motion.state!=4 || motion.direction!=facing {motion.direction=facing;_=native_motion_start(m.assets.script,motion,m.world.units[index].kind,4)}
 }
}
launch_ground_attack :: proc(m:^Match_State,index:int) {
 attack:=m.attacks[index]
 if !ground_attack_in_range(&m.world,&m.assets,m.motions,index,int(attack.target_x),int(attack.target_y)) {return}
 unit:=m.world.units[index];motion:=m.motions[index];weapon:=m.assets.rules[unit.kind].weapon_type
 if weapon<0 || weapon>=len(PROJECTILE_CLASS_DAMAGE_MODE) || !attack.wall && PROJECTILE_CLASS_DAMAGE_MODE[weapon]==0 {return}
 native_spell_break_invisibility(m.invisibility_ticks,index)
 damage:=native_projectile_payload_upgraded(&m.assets,unit.kind,native_player_upgrade_levels(&m.world,unit.owner),native_spell_damage_doubled(m.bloodlust_ticks,index))
 if PROJECTILE_CLASS_DAMAGE_MODE[weapon]==0 {damage=int(native_coordinate_attack_damage(&m.assets,unit.kind,native_player_upgrade_levels(&m.world,unit.owner),native_spell_damage_doubled(m.bloodlust_ticks,index),&m.combat_rng))}
 x:=int(attack.target_x)*32+16+int(native_random(&m.combat_rng)&7)-3
 y:=int(attack.target_y)*32+16+int(native_random(&m.combat_rng)&7)-3
 line:=projectile_line_init(int(motion.x),int(motion.y),x,y)
 distance:=max(line.major,projectile_minimum_travel_pixels(weapon,projectile_goal_sqm_flags(&m.world,int(attack.target_x),int(attack.target_y)),true))
 slot:=native_pool_first_free_slot(m.projectiles,m.death_effects,m.impact_effects)
 if slot>=0 {m.projectiles[slot]=Projectile{x=motion.x,y=motion.y,line=line,remaining_distance=distance,animation_interval=(distance+4)/5,handler_state=2,native_flags=0x20,target=-1,attacker=index,weapon_type=weapon,aim_x=i16(x),aim_y=i16(y),damage=u8(min(255,damage)),active=true,ground=true}}
}
