package warcraft2

Native_Acquisition_Branch :: enum {NONE, INVALID_AGGRESSOR, WORKER_AI, TANKER_AI, RETALIATE, CASTER, DEMOLITION, ORDINARY}
native_caster_acquisition_kind :: proc(kind:int) -> bool {return kind==10 || kind==11 || kind==21 || kind==24}

// 004a8a10. +44 is the invisibility duration (004e22f0 writes 2000),
// not an attack cooldown. Worker/tanker branches precede that check.
native_acquisition_branch :: proc(rule:Unit_Rule,invisible,computer,enhanced,remembered,has_aggressor,aggressor_attackable:bool) -> Native_Acquisition_Branch {
 if has_aggressor && !aggressor_attackable {return .INVALID_AGGRESSOR}
 if rule.flags&0x100!=0 {return .WORKER_AI if computer else .RETALIATE}
 if rule.flags&0x200!=0 {return .TANKER_AI if computer else .RETALIATE}
 if invisible {return .NONE}
 if native_caster_acquisition_kind(rule.kind) {return .CASTER}
 if enhanced && rule.flags&0x2000000!=0 && remembered {return .DEMOLITION}
 if rule.flags&0x6000300==0 {return .ORDINARY if rule.flags&0x80000!=0 else .NONE}
 return .RETALIATE
}
native_acquisition_accepts_candidate :: proc(branch:Native_Acquisition_Branch,target:Unit_Rule) -> bool {
 if branch==.CASTER {return target.flags&0x6000300!=0 || target.flags&0x80000==0}
 return branch==.ORDINARY || branch==.DEMOLITION
}
// The order-10 branch of 004a8bb0. Fleeing from other kinds only occurs in
// particular idle/worker orders, not while following attack-move order 10.
native_worker_attack_move_retaliates :: proc(worker,aggressor:Unit_Rule,present:bool) -> bool {
 return present && worker.flags&0x100!=0 && aggressor.flags&0x100!=0
}
// Victim-side assignment in 004a9260. A living first aggressor wins until it
// dies or a replacement command clears +54. Human units ignore building hits.
native_can_remember_aggressor :: proc(existing_alive,hostile,active,nonhuman:bool,attacker_flags:u32) -> bool {
 return !existing_alive && hostile && active && (nonhuman || attacker_flags&0x20==0)
}

// The non-worker-aggressor branch of 004a8bb0/004a9090. A computer worker
// only flees while idle; human order 10 keeps moving rather than fleeing.
native_retaliation_flee_allowed :: proc(status,order:int,target_present:bool) -> bool {
 if status==3 || status==1 && order!=2 {return false}
 return order==2 || order==7 || order==27 || order==23 && !target_present
}
native_retaliation_flee_destination :: proc(x,y,width:int,runtime_flags:u16,facing:u8,rng:^u32) -> (int,int) {
 dx:=[8]int{0,1,1,1,0,-1,-1,-1};dy:=[8]int{-1,-1,0,1,1,1,0,-1}
 scale:=2 if runtime_flags&2!=0 else 1
 gx:=clamp(x+dx[facing&7]*4*scale-2+int(native_random(rng)&7),0,width-1)
 gy:=clamp(y+dy[facing&7]*4*scale-2+int(native_random(rng)&7),0,width-1)
 if runtime_flags&0xc!=0 {gx&=~int(1);gy&=~int(1)}
 return gx,gy
}
match_idle_worker_flee :: proc(m:^Match_State,index,aggressor:int) {
 if m.harvest_orders[index].route_blocked {worker_harvest_cancel(&m.harvest_orders[index])}
 unit:=m.world.units[index];x,y:=motion_tile_anchor(m.motions[index],unit,&m.assets)
 class:=m.assets.rules[unit.kind].movement_class;flags:u16
 if class>=0 && class<len(m.assets.movement_flags) {flags=m.assets.movement_flags[class]}
 gx,gy:=native_retaliation_flee_destination(x,y,m.world.width,flags,m.motions[aggressor].direction,&m.combat_rng)
 path,reachable:=find_move_route(&m.world,&m.assets,m.motions,m.alive,index,gx,gy)
 move_order_clear(&m.orders[index]);m.attacks[index]={}
 if reachable {m.orders[index]={path=path,active=len(path)>0}} else {delete(path)}
 _=native_motion_start(m.assets.script,&m.motions[index],unit.kind,2)
}
record_combat_aggressor :: proc(world:^Pud,assets:^Unit_Assets,alive:[]bool,attacks:[]Attack_Order,statuses:[16]u8,relationships:[16][8]u8,victim,attacker:int) {
 if victim<0 || attacker<0 || victim>=len(world.units) || attacker>=len(world.units) || victim>=len(attacks) || victim>=len(alive) {return}
 v,a:=world.units[victim],world.units[attacker]
 kind:=unit_base_kind(a.kind)
 if v.owner>=8 || a.owner>=8 || int(kind)>=len(assets.rules) {return}
 previous:=int(attacks[victim].aggressor_id)-1
 existing_alive:=previous>=0 && previous<len(alive) && alive[previous]
 if !existing_alive {attacks[victim].aggressor_id=0}
 hostile:=v.owner!=a.owner && relationships[v.owner][a.owner]==0
 if native_can_remember_aggressor(existing_alive,hostile,alive[victim],statuses[v.owner]!=0,assets.rules[kind].flags) {attacks[victim].aggressor_id=u32(attacker+1)}
}
