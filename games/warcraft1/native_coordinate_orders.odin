package warcraft1

// 004ee200 walks backwards from the destination using a line initialized
// from the logical origin to the destination. On finding an open cell it
// adds back the last step, retaining the adjacent boundary cell. Reaching
// the origin first leaves the original destination unchanged.
native_coordinate_destination :: proc(unit: Unit,goal: [2]int,suborder: u8=31,primary: bool=false) -> [2]int {
	if primary || suborder==18 {return goal}
	origin:=unit_ground_point(unit)
	line:=native_line_begin(origin,goal);point:=goal;last:=[2]int{}
	for _ in 0..<MAP_W+MAP_H {
		if point==origin {return goal}
		if !native_inside(point) {return goal}
		cell:=native_cell(point)
		// 004ee200 uses the same native 0x3cc terrain predicate as
		// 00508b10; occupancy is represented by bits in this terrain word.
		blocked:=terrain_flags[cell]&0x3cc!=0
		if !blocked {return {point.x+last.x,point.y+last.y}}
		direction:=native_line_step(&line)
		last={NATIVE_DX[direction],NATIVE_DY[direction]}
		point.x-=last.x;point.y-=last.y
	}
	return goal
}

native_set_coordinate_move :: proc(unit: ^Unit,goal: [2]int) {
	point:=native_coordinate_destination(unit^,goal)
	native_invalidate_path(unit);unit.native_collision_failures=0
	unit.target_x,unit.target_y=f32(point.x),f32(point.y)
	unit.move_order=true
	unit.native_callback_order,unit.native_callback_suborder=3,31
}

// Immediate order-2 entry in 0050a5b0, after a walking callback fails to
// dispatch a pending order/suborder. Its animation starts on the next visit.
native_enter_movement_idle :: proc(unit: ^Unit) {
	unit.move_order=false;unit.motion.active=false;unit.motion_clock=0
	unit.next_x,unit.next_y=unit.x,unit.y
	// 0050a5b0 clears the mobile entity's primary pointer on order 2.
	// The route cursor and worker's remembered resource target survive.
	unit.order_target,unit.building_target=-1,-1
	unit.mine_index,unit.gather_index,unit.repair_target=-1,-1,-1
	unit.mining,unit.gathering=false,false
	unit.native_callback_order,unit.native_callback_suborder=2,31
	unit.native_idle_script=native_animation_begin(unit.kind,2,unit.motion.frame)
	unit.native_idle_clock=0
}
