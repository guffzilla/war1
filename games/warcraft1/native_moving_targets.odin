package warcraft1

// 004ee130 first calls 004db550 at a walking callback boundary. Ordinary
// computer attack movement scans targets even without an aggressor; other
// nonworker movement suborders discard the secondary pointer and keep moving.
native_movement_target_callback :: proc(index: int) -> (handled,changed: bool) {
	unit:=&units[index]
	if unit.native_callback_order!=3 || unit.attack_script.active {return}
	if !unit.move_order && unit.order_target<0 && unit.building_target<0 && !unit.motion.active {return}
	control:=native_player_control(unit.team)
	if is_worker(unit^) {handled=control==1;return}
	handled=true
	if unit.native_callback_suborder!=6 {unit.native_secondary_target_id=0;return}
	target,building:=-1,-1
	if control==1 && (unit.kind<10 || unit.kind>13) {
		target,building=native_order_target_scan(unit^,false)
	} else {
		secondary:=native_secondary_target_index(unit.native_secondary_target_id)
		if secondary<0 || control==2 {unit.native_secondary_target_id=0;return}
		if unit.kind==16 {return}
		if unit.kind==17 || unit.kind==18 {
			point:=native_aggressor_retreat_point(unit^,units[secondary])
			stop_unit(unit,true)
			unit.target_x,unit.target_y=f32(point.x),f32(point.y);unit.move_order=true
			unit.native_secondary_target_id=0
			unit.native_callback_order,unit.native_callback_suborder=3,31
			changed=true;return
		}
		target=secondary
	}
	if target<0 && building<0 || target==unit.order_target && building==unit.building_target {return}
	stop_unit(unit,true)
	unit.order_target,unit.building_target=target,building
	point:=unit_ground_point(units[target]) if target>=0 else [2]int{int(buildings[building].x),int(buildings[building].y)}
	unit.target_x,unit.target_y=f32(point.x),f32(point.y)
	if control==1 {unit.native_callback_order,unit.native_callback_suborder=3,6
	} else {unit.native_callback_order,unit.native_callback_suborder=native_human_secondary_callback(unit.kind)}
	if unit.native_ai_flags&8!=0 {unit.native_ai_flags=4}
	if control==0 && target>=0 {
		native_human_secondary_alert_allies(index,target)
		native_secondary_scenario_alert(index)
	}
	changed=true
	return
}
