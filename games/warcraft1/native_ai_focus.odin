package warcraft1

Native_AI_Focus :: struct {
	anchor: [2]int,
	sector_timer: u16,
	attack_timer: u32,
	quotas: [OWNER_CAPACITY]u16,
	// DAT_00744308 biases replacement selection after computer structure loss.
	replacement_priority: [OWNER_CAPACITY]bool,
	clock: f32,
}
native_ai_focus: Native_AI_Focus

// 005068f0 initializes these globals before map entities are loaded.
reset_native_ai_focus :: proc() {
	native_ai_focus=Native_AI_Focus{anchor={-1,-1},sector_timer=1,attack_timer=6000}
	for building in buildings {
		if building.team==0 && native_player_control(0)==1 && (building.kind==40 || building.kind==41 || building.kind==48 || building.kind==49) {
			native_ai_focus.anchor={int(building.x),int(building.y)};native_ai_focus.sector_timer=800;break
		}
	}
}

// 00506c70 runs before entity callbacks on each original simulation tick.
update_native_ai_focus :: proc(dt: f32) {
	native_ai_focus.clock+=dt
	for native_ai_focus.clock>=ANIMATION_TICK-0.00001 {
		native_ai_focus.clock=max(0,native_ai_focus.clock-ANIMATION_TICK)
		native_ai_focus.sector_timer-=1
		if native_ai_focus.sector_timer==0 {
			native_ai_focus.sector_timer=800
			columns:=MAP_W/16;rows:=MAP_H/16
            sectors: [64]int
			for unit in units {
				if unit.team!=0 || !native_unit_alive(unit) || !unit_occupies_ground(unit) {continue}
				point:=unit_ground_point(unit)
				if native_inside(point) {sectors[point.x/16+point.y/16*columns]+=1}
			}
			for building in buildings {
				if building.team!=0 || building.health<=0 {continue}
				point:=[2]int{int(building.x),int(building.y)}
				if native_inside(point) {sectors[point.x/16+point.y/16*columns]+=4}
			}
			best:=0
			for value,index in sectors[:columns*rows] {if value>sectors[best] {best=index}}
			native_ai_focus.anchor={(best%columns)*16+8,(best/columns)*16+8}
		}
		native_ai_focus.attack_timer-=1
		if native_ai_focus.attack_timer!=0 {continue}
		flags:=current_scenario.objective_flags
		native_ai_focus.attack_timer=350 if flags&0x84!=0 else 6000 if flags&0x40!=0 else 0xffffffff
		for unit_index in native_unit_slot_order() {
			unit:=&units[unit_index]
			if !native_unit_alive(unit) || !unit_occupies_ground(unit^) || unit.kind>=32 || unit.kind>=14 && unit.kind<=18 || int(unit.team)>=native_owner_count() || native_ai_focus.quotas[unit.team]==0 {continue}
			// The original only clears waiting routes; marching routes are retained.
			if unit.native_ai_route&0x4000!=0 {native_ai_release_route(unit)}
			native_ai_focus.quotas[unit.team]-=1;unit.native_ai_flags=4
		}
		native_ai_focus.quotas={}
	}
}

// 00509d10: computer structure loss forces surviving troops to attack.
native_ai_structure_loss :: proc(building: Building) {
	if native_player_control(building.team)!=1 {return}
	if building.kind==48 || building.kind==49 {
		for team in 1..<4 {native_ai_focus.quotas[team]=0xffff;native_ai_focus.replacement_priority[team]=true}
	} else {native_ai_focus.quotas[building.team]=0xffff;native_ai_focus.replacement_priority[building.team]=true}
	native_ai_focus.attack_timer=1
}

native_ai_no_target_move :: proc(unit: ^Unit) -> bool {
	// 00506630's attack-focus branch retains the remembered route anchor.
	if unit.native_ai_flags&4!=0 {
		point:=native_ai_focus.anchor
		if !native_inside(point) {return false}
		unit.target_x,unit.target_y=f32(point.x),f32(point.y)
		unit.move_order=true;unit.native_callback_order,unit.native_callback_suborder=3,6
		unit.path_wait=0;native_invalidate_path(unit)
		return true
	}
	point:=unit_ground_point(unit^)
	if unit.native_ai_flags&0x18!=0 || point==unit.native_ai_anchor {
		return native_computer_worker_base_fallback(unit)
	}
	if !native_inside(unit.native_ai_anchor) {return false}
	native_ai_route_move(unit)
	return true
}
