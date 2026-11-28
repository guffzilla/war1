package warcraft1

// 004ee130 clears the old occupancy, writes the next logical coordinates,
// and registers the destination through 004de150 before pixel movement.
unit_ground_cell :: proc(unit: Unit) -> int {return unit.ground_cell}

unit_ground_point :: proc(unit: Unit) -> [2]int {
	return {unit.ground_cell%MAP_W,unit.ground_cell/MAP_W}
}

set_unit_ground_from_position :: proc(unit: ^Unit) {
	unit.ground_cell=navigation_cell(unit.x,unit.y)
}

commit_unit_ground_step :: proc(unit: ^Unit) {
	cell:=navigation_cell(unit.next_x,unit.next_y)
	if cell==unit.ground_cell && !unit.native_ground_detached {return}
	if native_unit_alive(unit) && !unit_is_contained(unit^) {
		if unit_occupies_ground(unit^) {
			navigation_occupancy[unit.ground_cell]-=1
			native_unit_grid_clear(unit)
		}
		unit.native_ground_detached=false
		navigation_occupancy[cell]+=1
	}
	unit.ground_cell=cell
	native_unit_grid_register(unit)
}
