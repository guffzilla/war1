package warcraft2

Tactical_Order :: enum {NONE, PATROL, STAND_GROUND, ATTACK_MOVE}

// The native card enters order 5 for Patrol and 13 for Stand Ground.
// Keep the two patrol endpoints independently of the temporary combat target.
start_tactical_order :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,orders:[]Move_Order,attacks:[]Attack_Order,build:[]Build_Order,harvest:[]Harvest_Order,index,x,y:int,mode:Tactical_Order) -> bool {
 if index>=0 && index<len(motions) && motions[index].mine_entry_stage!=0 {return false}
 if index<0 || index>=len(world.units) || index>=len(alive) || !alive[index] || mode!=.PATROL && mode!=.STAND_GROUND {return false}
 unit:=world.units[index]
 if int(unit.kind)>=len(assets.rules) || !hud_combat_card_kind(unit.kind) || assets.rules[unit.kind].flags&0x20!=0 {return false}
 if mode==.STAND_GROUND && hud_demolition_card_kind(unit.kind) {return false}
 ox,oy:=motion_tile_anchor(motions[index],unit,assets)
 next:Move_Order
 if mode==.PATROL {
  if x<0 || y<0 || x>=world.width || y>=world.height {return false}
  route,reachable:=player_point_move_route(world,assets,motions,alive,index,x,y,5)
  if !reachable {move_order_clear(&route);return false}
  next=route
 }
 move_order_clear(&orders[index]);orders[index]=next
 attacks[index]={target=-1,tactical=mode,origin_x=i16(ox),origin_y=i16(oy),goal_x=i16(x),goal_y=i16(y)}
 attacks[index].native_patrol=mode==.PATROL && next.native_point
 build[index]={};worker_harvest_cancel(&harvest[index])
 _=native_motion_start(assets.script,&motions[index],unit.kind,2)
 return true
}

// Entity creation (004edb10) copies 008c1ac0[class] into +1c. Acquisition
// needs those air/sea bits, not a guess based on the unit's weapon kind.
match_target_entities :: proc(m:^Match_State) -> ([]Native_Target,[]int) {
 targets:=make([]Native_Target,len(m.world.units),context.temp_allocator)
 ids:=make([]int,len(targets),context.temp_allocator)
 for unit,i in m.world.units {
  ids[i]=i;target:=&targets[i];target.kind=unit_base_kind(unit.kind);target.owner=unit.owner
  if i>=len(m.alive) || !m.alive[i] || i>=len(m.motions) || int(target.kind)>=len(m.assets.rules) {target.status=1;continue}
  target.x,target.y=motion_tile_anchor(m.motions[i],unit,&m.assets)
  class:=m.assets.rules[target.kind].movement_class
  if class>=0 && class<len(m.assets.movement_flags) {target.runtime_flags=u8(m.assets.movement_flags[class]&255)}
 }
 for owner in 0..<8 {
  if m.offline_setup.statuses[owner]>1 {continue}
  fog:Fog_Of_War;owned:=false
  if owner<len(m.targeting_fog) {fog=m.targeting_fog[owner]}
  else if owner==m.campaign_local_player && m.fog.width==m.world.width {fog=m.fog}
  else {fog=fog_of_war_create(m.world.width,m.world.height);owned=true;fog_of_war_update(&fog,&m.world,&m.assets,m.motions,m.alive,owner,m.construction,m.harvest_orders if m.offline_setup.statuses[owner]==0 else nil)}
  for &target,i in targets {
   if target.status!=0 {continue}
   if fog_entity_visible(&fog,m.world.units[i],m.motions[i],&m.assets,owner) {target.visible|=u8(1)<<u8(owner)}
   if native_spell_invisible_to_player(m.invisibility_ticks,i,m.world.units[i],owner) {target.excluded|=u8(1)<<u8(owner)}
  }
  if owned {fog_of_war_destroy(&fog)}
 }
 // The original scanner visits an anchor-Y-sorted entity list. Stable IDs
 // break equal-Y ties here; original list insertion/reordering is unverified.
 for i in 1..<len(targets) {
  target,id:=targets[i],ids[i];j:=i
  for j>0 && targets[j-1].y>target.y {targets[j]=targets[j-1];ids[j]=ids[j-1];j-=1}
  targets[j],ids[j]=target,id
 }
 return targets,ids
}

match_acquire_combat_targets :: proc(m:^Match_State) -> int {
 acquired:=0
 targets,ids:=match_target_entities(m)
 for unit,index in m.world.units {
  if index>=len(m.alive) || !m.alive[index] || unit.owner>=8 || m.offline_setup.statuses[unit.owner]>1 || int(unit.kind)>=len(m.assets.rules) {continue}
  attack:=&m.attacks[index];rule:=m.assets.rules[unit.kind]
  if index<len(m.transport) && m.transport[index].action!=.NONE && attack.aggressor_id==0 {continue}
  if attack.active && !attack.automatic && attack.tactical==.NONE {
   target:=attack.target
   if !attack.ground && !attack.demolish && !attack.wall && native_ground_pursuit_supported(&m.world,&m.assets,m.motions,index,target) {
    visible:=false
    for t,i in targets {if ids[i]==target {visible=t.visible&(u8(1)<<unit.owner)!=0 && t.excluded&(u8(1)<<unit.owner)==0;break}}
    if !native_pursuit_target_valid(rule.flags,true,target>=len(m.alive) || !m.alive[target],visible) {match_pursuit_finish(m,index,true)}
   }
   continue
  }
  // Worker retaliation and caster filtering are separate original branches.
  // Idle caster/economy behavior remains separate from remembered orders.
  worker:=rule.flags&0x100!=0
  caster:=native_caster_acquisition_kind(int(unit.kind))
  demo:=native_demolition_allowed(rule) && (attack.tactical==.ATTACK_MOVE || attack.tactical==.PATROL)
  if rule.flags&0x80000==0 || rule.flags&0x6000300!=0 && !worker && !(caster && attack.tactical==.ATTACK_MOVE) && !demo {continue}
  if m.build_orders[index].active || m.harvest_orders[index].active && !m.harvest_orders[index].route_blocked || index<len(m.construction) && m.construction[index].active && !m.construction[index].complete {continue}
  if !attack.active && attack.resume_pending {
   // Death removal can clear active before this visit, leaving a stale
   // approach route. Resume the remembered order instead of following it.
   move_order_clear(&m.orders[index]);_=native_motion_start(m.assets.script,&m.motions[index],unit.kind,2)
  }
  if attack.active {
   target:=attack.target
   valid:=target>=0 && target<len(m.alive) && m.alive[target]
   if valid {
    for t,i in targets {if ids[i]==target {valid=t.visible&(u8(1)<<unit.owner)!=0 && t.excluded&(u8(1)<<unit.owner)==0;break}}
    if attack.tactical==.STAND_GROUND {valid=valid && unit_in_ground_target_attack_range(&m.world,&m.assets,unit,m.motions[index],m.world.units[target],m.motions[target])}
   }
   if valid {continue}
   attack.active=false;attack.approach_planned=false;attack.target=-1
   move_order_clear(&m.orders[index]);_=native_motion_start(m.assets.script,&m.motions[index],unit.kind,2)
  }
  if attack.tactical==.NONE && m.orders[index].active {continue}
  order:=2
  if attack.tactical==.PATROL && !attack.point_idle {order=5}
  if attack.tactical==.ATTACK_MOVE && !attack.point_idle {order=10}
  if attack.tactical==.STAND_GROUND {order=13;move_order_clear(&m.orders[index])}
  x,y:=motion_tile_anchor(m.motions[index],unit,&m.assets)
  hostile:[16]bool
  for owner in 0..<8 {hostile[owner]=owner!=int(unit.owner) && m.offline_relationships[unit.owner][owner]==0}
  attacker:=Native_Target{kind=unit.kind,owner=unit.owner,x=x,y=y}
  aggressor,prior:=-1,-1
  if attack.aggressor_id!=0 {
   aggressor=int(attack.aggressor_id)-1
   if aggressor<0 || aggressor>=len(m.alive) || !m.alive[aggressor] {attack.aggressor_id=0;aggressor=-1}
   else {for id,i in ids {if id==aggressor {prior=i;break}}}
  }
  aggressor_attackable:=true
  if prior>=0 {
   t:=targets[prior]
   aggressor_attackable=native_target_mask(rule,m.assets.rules[t.kind],t.runtime_flags,projectile_goal_sqm_flags(&m.world,t.x,t.y))!=0
  }
  invisible:=index<len(m.invisibility_ticks) && m.invisibility_ticks[index]!=0
  branch:=native_acquisition_branch(rule,invisible,m.offline_setup.statuses[unit.owner]==1,NATIVE_ENHANCED_ORDERS,(attack.tactical==.ATTACK_MOVE || attack.tactical==.PATROL) && !attack.point_idle,prior>=0,aggressor_attackable)
  chosen:=-1
  if branch==.ORDINARY || branch==.CASTER || branch==.DEMOLITION {
   chosen=native_acquire_target(&m.assets,attacker,targets,hostile,m.world.terrain_flags,m.world.width,m.world.height,order,prior,m.offline_setup.statuses[unit.owner]==1,m.world.player_upgrade_levels[unit.owner][8]!=0,attack.tactical==.STAND_GROUND,NATIVE_ENHANCED_ORDERS)
   // Filter the selected candidate; do not rescan for a lower-priority worker.
   if chosen>=0 && !native_acquisition_accepts_candidate(branch,m.assets.rules[targets[chosen].kind]) {chosen=-1}
  } else if worker && prior>=0 && (branch==.RETALIATE || branch==.WORKER_AI || branch==.INVALID_AGGRESSOR) {
   t:=targets[prior]
   if t.owner<16 && hostile[t.owner] {
    worker_threat:=native_worker_attack_move_retaliates(rule,m.assets.rules[t.kind],true)
    if worker_threat && t.visible&(u8(1)<<unit.owner)!=0 && t.excluded&(u8(1)<<unit.owner)==0 {chosen=prior}
    // Receiving a real hit can make an idle worker flee even when its
    // aggressor is outside vision. The movement does not expose an entity ID.
    if !worker_threat && attack.tactical==.NONE && native_retaliation_flee_allowed(int(m.offline_setup.statuses[unit.owner]),order,false) {match_idle_worker_flee(m,index,aggressor);if m.orders[index].active {match_transport_clear_intention(m,index)};continue}
   }
  }
  if chosen>=0 {
   target:=ids[chosen]
   if attack.tactical!=.STAND_GROUND || unit_in_ground_target_attack_range(&m.world,&m.assets,unit,m.motions[index],m.world.units[target],m.motions[target]) {
    match_transport_clear_intention(m,index)
    if m.harvest_orders[index].route_blocked {worker_harvest_cancel(&m.harvest_orders[index])}
    move_order_clear(&m.orders[index]);attack.active=true;attack.ground=false;attack.demolish=branch==.DEMOLITION;attack.automatic=true;attack.target=target;attack.target_x=i16(targets[chosen].x);attack.target_y=i16(targets[chosen].y);attack.approach_planned=false;acquired+=1
    if attack.tactical==.ATTACK_MOVE || attack.tactical==.PATROL {attack.resume_pending=true}
    attack.point_idle=false
    if index<len(m.ai_resume_states) {m.ai_resume_states[index].suspended=m.ai_resume_states[index].has_goal}
    continue
   }
  }
  if attack.tactical==.ATTACK_MOVE && !m.orders[index].active {
   if attack.point_idle && !attack.resume_pending {continue}
   gx,gy:=int(attack.goal_x),int(attack.goal_y)
   resume:Native_Attack_Move_Resume
   if attack.resume_pending {resume=native_attack_move_resume(x-gx,y-gy,attack.resume_cooldown,NATIVE_ENHANCED_ORDERS)}
   if x==gx && y==gy || attack.resume_pending && resume.clear {attack.tactical=.NONE;attack.point_idle=false;attack.resume_pending=false;attack.automatic=false;continue}
   if attack.resume_pending && !resume.resume {attack.point_idle=true;attack.resume_pending=false;continue}
   route,reachable:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,index,gx,gy,10)
   if reachable {
    move_order_clear(&m.orders[index]);m.orders[index]=route;attack.point_idle=false
    if attack.resume_pending {attack.resume_cooldown=resume.cooldown;attack.resume_pending=false}
   } else {move_order_clear(&route)}
   continue
  }
  if attack.tactical!=.PATROL || m.orders[index].active {continue}
  if attack.native_patrol {match_patrol_resume(m,index);continue}
  gx,gy:=int(attack.goal_x),int(attack.goal_y)
  if attack.returning {gx,gy=int(attack.origin_x),int(attack.origin_y)}
  if x==gx && y==gy {attack.returning=!attack.returning;gx,gy=int(attack.goal_x),int(attack.goal_y);if attack.returning {gx,gy=int(attack.origin_x),int(attack.origin_y)}}
  path,reachable:=find_move_route(&m.world,&m.assets,m.motions,m.alive,index,gx,gy)
  if reachable {move_order_clear(&m.orders[index]);m.orders[index]={path=path,active=len(path)>0};attack.resume_pending=false}
  else {delete(path)}
 }
 return acquired
}
