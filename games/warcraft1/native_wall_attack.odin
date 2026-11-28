package warcraft1

native_set_wall_approach :: proc(unit: ^Unit,goal: [2]int) {
// FUN_0050a630 is a replacement-order callback. It rejects stopped/order-12
// units, clears the pending per-unit sound, and holds the old callback's
// effects until the next animation checkpoint.
	if unit.native_callback_order<=1 || unit.native_callback_order==12 {return}
	attack_wait:=unit.attack_wait
	stop_unit(unit,true)
	unit.attack_wait=attack_wait
	point:=native_coordinate_destination(unit^,goal,7)
	unit.native_sound_id=0
	unit.native_status_flags=(unit.native_status_flags&0x3fff)|0x4000
	unit.target_x,unit.target_y=f32(point.x),f32(point.y)
	unit.move_order=true
	if unit.native_status_flags&0x207==0 {
		unit.native_callback_order,unit.native_callback_suborder=3,7
		// FUN_004ee200 immediately dispatches the wall callback when the
		// clipped destination is already inside FUN_004edf70's attack range.
		if native_wall_approach_reached(unit^) {
			unit.wall_target=navigation_cell(unit.target_x,unit.target_y)
			unit.move_order=false
			unit.native_callback_order,unit.native_callback_suborder=7,31
		}
	}
	unit.native_collision_failures=0;native_invalidate_path(unit)
}

native_wall_attack_stop :: proc(unit: ^Unit) {
	native_attack_stop_checkpoint(unit)
}

// 004dbc30 invokes 004daf60 before checking range, wall bits or mana.
// Invisibility is checked by command initialization after retaliation,
// rather than discarding the aggressor before this callback runs.
native_checkpoint_retaliation :: proc(index: int) -> bool {
	unit:=&units[index]
	if unit.native_secondary_target_id==0 {return false}
	secondary:=-1
	for target,target_index in units {
		if target.entity_id==unit.native_secondary_target_id && native_unit_alive(target) && !unit_is_contained(target) {secondary=target_index;break}
	}
	control:=native_player_control(unit.team)
	if secondary<0 || control==2 {unit.native_secondary_target_id=0;return false}
	if unit.kind==16 {return false}
	if unit.kind==2 || unit.kind==3 || unit.kind==17 || unit.kind==18 {
		unit.attack_script.active=false;unit.attack_clock=0;unit.attack_sound=0
		if (unit.kind==2 || unit.kind==3) && control==1 && native_computer_worker_allocate(index) {
			units[index].native_secondary_target_id=0
			return true
		}
		point:=native_aggressor_retreat_point(unit^,units[secondary])
		stop_unit(unit,true)
		native_set_coordinate_move(unit,point)
		unit.native_secondary_target_id=0
		if (unit.kind==2 || unit.kind==3) && control==0 {native_secondary_scenario_alert(index)}
		return true
	}
	if unit.kind>=32 && unit.kind<=50 {unit.native_secondary_target_id=0;return false}
	if unit.order_target==secondary {return false}
	unit.attack_script.active=false;unit.attack_clock=0;unit.attack_sound=0
	stop_unit(unit,true)
	point:=unit_ground_point(units[secondary])
	unit.target_x,unit.target_y=f32(point.x),f32(point.y)
	if units[secondary].invisible_seconds>0 {
		// 004ee360 rejects the new primary and clears its matching aggressor.
		unit.native_secondary_target_id=0
		native_enter_movement_idle(unit)
	} else {
		unit.order_target=secondary
		unit.native_collision_failures=0;native_invalidate_path(unit)
		if control==1 {unit.native_callback_order,unit.native_callback_suborder=3,6
		} else {
			unit.native_callback_order,unit.native_callback_suborder=native_human_secondary_callback(unit.kind)
		}
		// 004ee200 consumes a movement suborder immediately if in range,
		// for both human and computer control.
		if unit.native_callback_order==3 && native_target_distance(unit_ground_point(unit^),point,units[secondary].kind)<=int(unit.attack_range) {
			unit.native_callback_order,unit.native_callback_suborder=unit.native_callback_suborder,31
		}
	}
	if control==0 {
		if units[secondary].invisible_seconds<=0 {native_human_secondary_alert_allies(index,secondary)}
		native_secondary_scenario_alert(index)
	}
	return true
}

// 004df7a0 -> 004db460 gives retaliation priority at the idle checkpoint.
// The completed idle script must not be retained as a pending transition.
native_idle_checkpoint_retaliation :: proc(unit: ^Unit) -> bool {
	index:=-1
	for &candidate,candidate_index in units {if &candidate==unit {index=candidate_index;break}}
	if index<0 {return false}
	script:=unit.native_idle_script;clock:=unit.native_idle_clock
	unit.native_idle_script.active=false
	if native_checkpoint_retaliation(index) {
		// 0050a2f0 consumes the callback's pending retaliation in this
		// same visit, replacing the completed idle animation immediately.
		unit.order_transition={}
		if unit.native_callback_order==6 || unit.native_callback_order==8 {
			unit.attack_script=native_animation_begin(unit.kind,4,script.frame);unit.attack_clock=0
		} else if unit.native_callback_order==3 {
			unit.motion=native_animation_begin(unit.kind,3,script.frame);unit.motion_clock=0;unit.motion_checkpoint=false
		}
		return true
	}
	unit.native_idle_script=script;unit.native_idle_clock=clock
	return false
}

native_wall_attack_checkpoint :: proc(unit: ^Unit) -> bool {
	index:=-1
	for &candidate,candidate_index in units {if &candidate==unit {index=candidate_index;break}}
	if index<0 {return false}
	if native_checkpoint_retaliation(index) {return false}
	cell:=unit.wall_target
	if cell<0 || cell>=MAP_W*MAP_H {native_wall_attack_stop(unit);return false}
	anchor:=[2]int{cell%MAP_W,cell/MAP_W}
	distance:=max(abs(unit_ground_point(unit^).x-anchor.x),abs(unit_ground_point(unit^).y-anchor.y))
	wall_exists:=terrain_flags[cell]&0xc!=0
	// 004edf70 uses radius zero when there is no primary and no wall bits.
	radius:=int(unit.attack_range) if wall_exists else 0
	if distance>radius {
		unit.attack_script.active=false;unit.attack_clock=0;unit.attack_sound=0
		stop_unit(unit,true)
		if wall_exists {
			native_set_wall_approach(unit,anchor)
		} else {native_enter_movement_idle(unit)}
		return false
	}
	if !wall_exists {native_wall_attack_stop(unit);return false}
	if unit.kind>=10 && unit.kind<=14 && int(unit.mana)<(5 if native_player_control(unit.team)==0 else 1) {
		secondary:=-1
		for target,target_index in units {if target.entity_id==unit.native_secondary_target_id && native_unit_alive(target) && !unit_is_contained(target) {secondary=target_index;break}}
		if secondary>=0 {
			point:=native_aggressor_retreat_point(unit^,units[secondary])
			unit.attack_script.active=false;unit.attack_clock=0;unit.attack_sound=0
			stop_unit(unit,true);native_set_coordinate_move(unit,point)
			unit.native_secondary_target_id=0
		} else {native_wall_attack_stop(unit)}
		return false
	}
	unit.direction=native_entry_direction(unit_ground_point(unit^),anchor)
	unit.attack_sound=native_unit_sound_id_next(unit.kind)
	return true
}
