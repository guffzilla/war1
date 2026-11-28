package warcraft2

// 004d1380 unconditionally calls 004c4960(1). 0091c178 selects enhanced
// engine behavior, not whether this particular match has a network connection.
NATIVE_ENHANCED_ORDERS :: true

// Command 8's callback (004d8250) distinguishes a targeted attack, terrain
// wall damage, and attack-move. Walls are a separate native order.
native_attack_coordinate_order :: proc(targeted:bool,terrain:u16) -> int {
 if targeted {return 9}
 return 11 if terrain&0xc!=0 else 10
}
Native_Attack_Move_Resume :: struct {resume,clear:bool,cooldown:u8}
// 004ef080: after a temporary attack ends, resume the remembered coordinate
// only outside its 3x3 neighborhood. 004eea80 decrements the byte each visit.
native_attack_move_resume :: proc(dx,dy:int,cooldown:u8,enhanced:bool) -> Native_Attack_Move_Resume {
 if !enhanced || cooldown!=0 {return {cooldown=cooldown}}
 if max(abs(dx),abs(dy))<=1 {return {clear=true}}
 return {resume=true,cooldown=20}
}

// Coordinate movement is available to ordinary fighters, ground workers and
// the four native caster kinds. Their acquisition policies stay distinct.
// Demolition acquisition enters its distinct explosion order.
attack_move_allowed :: proc(rule:Unit_Rule) -> bool {
 return rule.flags&0x80000!=0 && rule.flags&0x1f!=0 && (rule.flags&0x6000300==0 || rule.flags&0x100!=0 || native_caster_acquisition_kind(rule.kind) || native_demolition_allowed(rule))
}
start_attack_move :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,orders:[]Move_Order,attacks:[]Attack_Order,build:[]Build_Order,harvest:[]Harvest_Order,index,x,y:int) -> bool {
 if index<0 || index>=len(world.units) || index>=len(alive) || !alive[index] || x<0 || y<0 || x>=world.width || y>=world.height {return false}
 unit:=world.units[index]
 if int(unit.kind)>=len(assets.rules) || !attack_move_allowed(assets.rules[unit.kind]) {return false}
 if native_attack_coordinate_order(false,projectile_goal_sqm_flags(world,x,y))!=10 {return false}
 route,reachable:=player_point_move_route(world,assets,motions,alive,index,x,y,10)
 if !reachable {move_order_clear(&route);return false}
 ox,oy:=motion_tile_anchor(motions[index],unit,assets)
 move_order_clear(&orders[index]);orders[index]=route
 attacks[index]={target=-1,tactical=.ATTACK_MOVE,origin_x=i16(ox),origin_y=i16(oy),goal_x=i16(x),goal_y=i16(y)}
 build[index]={};worker_harvest_cancel(&harvest[index])
 _=native_motion_start(assets.script,&motions[index],unit.kind,2)
 return true
}
