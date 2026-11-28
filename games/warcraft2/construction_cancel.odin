package warcraft2

// 004ee6a0(entity,1,1): only a living, unfinished structure is cancellable.
// Native costs are bytes in tens; (byte*30)>>2 refunds floor(75% of cost).
// The original single-player branch refunds gold/lumber only; network games
// also refund oil. Cancellation does not use training's full-cost refund.
native_construction_cancel_refund :: proc(resources:^Player_Resources,rule:Unit_Rule,flags:u16,multiplayer:bool) -> bool {
 if rule.flags&0x20==0 || flags&0x87!=0 {return false}
 resources.gold+=(rule.gold_cost*3)/4
 resources.lumber+=(rule.lumber_cost*3)/4
 if multiplayer {resources.oil+=(rule.oil_cost*3)/4}
 return true
}

match_cancel_construction :: proc(m:^Match_State,index,owner:int,multiplayer:bool) -> bool {
 if !hud_commands_owned(&m.world,m.alive,index,owner) || index>=len(m.construction) || index>=len(m.hit_points) || index>=len(m.motions) {return false}
 state:=m.construction[index];unit:=m.world.units[index]
 if !state.active || state.complete || int(unit.kind)>=len(m.assets.rules) {return false}
 if !native_construction_cancel_refund(&m.world.player_resources[owner],m.assets.rules[unit.kind],state.flags,multiplayer) {return false}
 // The native routine clears a contained builder's target and wakes it, then
 // requests the ordinary builder exit placement. Use that same placement
 // helper; full worker containment is tracked separately by the parity audit.
 for &order,worker in m.build_orders {
  if !order.active || order.building!=index || worker>=len(m.alive) || !m.alive[worker] {continue}
  if worker<len(m.motions) && worker<len(m.orders) && worker<len(m.attacks) {
   if !native_builder_reposition(&m.world,&m.assets,m.world.units[worker],&m.motions[worker],unit,worker,m.motions,m.alive) {match_retire_trapped_builder(m,worker);continue}
   move_order_clear(&m.orders[worker]);m.attacks[worker]={}
   _=native_motion_start(m.assets.script,&m.motions[worker],m.world.units[worker].kind,2)
  }
  if worker<len(m.harvest_orders) {worker_harvest_cancel(&m.harvest_orders[worker])}
  order={}
 }
 remove_dead_unit(&m.world,&m.assets,index,m.alive,m.hit_points,m.motions,m.assets.script,m.death_effects,m.impact_effects,m.attacks,m.orders,m.projectiles,&m.selected)
 m.construction[index]={}
 if index<len(m.selected_flags) {m.selected_flags[index]=false}
 return true
}
