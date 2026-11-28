package warcraft2

// Original Attack selects persistent order 11 for wall SQM bits 0xc, and
// order 10 for an empty coordinate. There is no extra network command.
start_attack_coordinate :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,orders:[]Move_Order,attacks:[]Attack_Order,build:[]Build_Order,harvest:[]Harvest_Order,index,x,y:int) -> bool {
 if index>=0 && index<len(motions) && motions[index].mine_entry_stage!=0 {return false}
 if native_attack_coordinate_order(false,projectile_goal_sqm_flags(world,x,y))==11 {return start_wall_attack(world,assets,motions,alive,orders,attacks,build,harvest,index,x,y)}
 return start_attack_move(world,assets,motions,alive,orders,attacks,build,harvest,index,x,y)
}
start_wall_attack :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,orders:[]Move_Order,attacks:[]Attack_Order,build:[]Build_Order,harvest:[]Harvest_Order,index,x,y:int) -> bool {
 if index<0 || index>=len(world.units) || index>=len(alive) || !alive[index] || x<0 || y<0 || x>=world.width || y>=world.height {return false}
 unit:=world.units[index]
 if int(unit.kind)>=len(assets.rules) || assets.rules[unit.kind].flags&0x80000==0 || assets.rules[unit.kind].flags&0x20!=0 || projectile_goal_sqm_flags(world,x,y)&0xc==0 {return false}
 next:Move_Order
 if !ground_attack_in_range(world,assets,motions,index,x,y) {
  reachable:bool
  next,reachable=plan_attack_region_approach(world,assets,motions,alive,index,x,y,1,1,unit_player_attack_range(world,assets,unit))
  if !reachable {move_order_clear(&next);return false}
 }
 move_order_clear(&orders[index]);orders[index]=next
 attacks[index]={target=-1,active=true,wall=true,target_x=i16(x),target_y=i16(y)}
 build[index]={};worker_harvest_cancel(&harvest[index])
 return true
}
prepare_wall_attack :: proc(m:^Match_State,index:int) {
 attack:=&m.attacks[index]
 if projectile_goal_sqm_flags(&m.world,int(attack.target_x),int(attack.target_y))&0xc==0 {
  attacks:=&m.attacks[index];attacks^={};move_order_clear(&m.orders[index]);_=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2);return
 }
 if ground_attack_in_range(&m.world,&m.assets,m.motions,index,int(attack.target_x),int(attack.target_y)) {
  move_order_clear(&m.orders[index]);motion:=&m.motions[index]
  facing:=motion_facing_toward(int(attack.target_x)*32+16-int(motion.x),int(attack.target_y)*32+16-int(motion.y))
  if motion.state!=4 || motion.direction!=facing {motion.direction=facing;_=native_motion_start(m.assets.script,motion,m.world.units[index].kind,4)}
 }
}
wall_attack_action :: proc(m:^Match_State,index:int) {
 attack:=m.attacks[index]
 if !ground_attack_in_range(&m.world,&m.assets,m.motions,index,int(attack.target_x),int(attack.target_y)) {return}
 unit:=m.world.units[index]
 if m.assets.rules[unit.kind].weapon_type!=29 {launch_ground_attack(m,index);return}
 native_spell_break_invisibility(m.invisibility_ticks,index)
 damage:=native_coordinate_attack_damage(&m.assets,unit.kind,native_player_upgrade_levels(&m.world,unit.owner),native_spell_damage_doubled(m.bloodlust_ticks,index),&m.combat_rng)
 _=native_map_wall_damage(&m.world,m.tree_table,m.demolition_tables,int(attack.target_x),int(attack.target_y),damage)
}
