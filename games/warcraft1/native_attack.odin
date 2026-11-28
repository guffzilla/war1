package warcraft1

// Explicit entity Attack uses 004ec490: movement with suborder 6, consumed
// immediately as pending order 6 when 004ee200 finds the primary in range.
native_queue_entity_attack :: proc(unit: ^Unit,target,building: int) {
	stop_unit(unit,true)
	unit.order_target,unit.building_target=target,building
	point:=[2]int{};kind:=0
	if target>=0 {point=unit_ground_point(units[target]);kind=units[target].kind
	} else if building>=0 {point={int(buildings[building].x),int(buildings[building].y)};kind=buildings[building].kind}
	unit.target_x,unit.target_y=f32(point.x),f32(point.y)
	unit.native_callback_order,unit.native_callback_suborder=3,6
	unit.native_collision_failures=0;native_invalidate_path(unit)
	if native_target_distance(unit_ground_point(unit^),point,kind)<=int(unit.attack_range) {unit.native_callback_order,unit.native_callback_suborder=6,31}
}

// 004e8100 arms byte +9 at the attack callback; opcode eight consumes it.
native_attack_sound_valid :: proc(kind: int,sound: u8) -> bool {
	if sound==0 {return true}
	expected:=native_unit_sound_id(kind,0)
	if expected==35 {return sound>=35 && sound<=37}
	return sound==expected
}

native_attack_target_alive :: proc(unit: Unit) -> bool {
	if unit.order_target>=0 && unit.order_target<len(units) {return native_unit_alive(units[unit.order_target]) && !unit_is_contained(units[unit.order_target])}
	if unit.building_target>=0 && unit.building_target<len(buildings) {return buildings[unit.building_target].health>0}
	return unit.wall_target>=0 && unit.wall_target<MAP_W*MAP_H && wall_health[unit.wall_target]>0
}

// 004dbd50 counts occupied cells in the clipped 5x5 target rectangle.
// Human catapults reject the first friendly cell; computer catapults reject
// the third. A multi-cell building contributes once for each occupied cell.
native_catapult_safe :: proc(unit: Unit,anchor: [2]int,distance: int) -> bool {
	if distance<3 {return false}
	allowed:=0 if native_player_control(unit.team)==0 else 2
	for y in max(0,anchor.y-2)..<min(MAP_H,anchor.y+3) {for x in max(0,anchor.x-2)..<min(MAP_W,anchor.x+3) {
		owner:=-1
		for other in units {if native_unit_alive(other) && unit_occupies_ground(other) && unit_ground_point(other)==([2]int{x,y}) {owner=int(other.team);break}}
		if owner<0 {for other in buildings {if !other.native_ai_reserved && other.native_slot>0 && (other.health>0 || other.death.phase<2) && x>=int(other.x) && x<int(other.x)+other.footprint && y>=int(other.y) && y<int(other.y)+building_height(other) {owner=int(other.team);break}}}
		if owner<0 {for mine in mines {if native_mine_occupies(mine) && x>=int(mine.x) && x<int(mine.x)+3 && y>=int(mine.y) && y<int(mine.y)+3 {owner=int(native_neutral_owner());break}}}
		if owner>=0 && owner<native_owner_count() && native_team_relation(unit.team,u8(owner))==0 {
			if allowed==0 {return false}
			allowed-=1
		}
	}}
	return true
}

native_attack_stop_checkpoint :: proc(unit: ^Unit,enter_idle: bool=true) {
	cursor:=unit.native_path_cursor
	unit.attack_script.active=false;unit.attack_clock=0;unit.attack_sound=0
	stop_unit(unit)
	// Internal pending Stop dispatch does not write the route cursor byte.
	unit.native_path_cursor=cursor
	if enter_idle && !unit.order_transition.active {native_enter_movement_idle(unit)}
}

// 004dbcd0 -> 004db970: the attacker-facing offset uses two shared RNG
// draws. This is also the destination used by the worker damage response.
native_aggressor_retreat_point :: proc(unit: Unit,attacker: Unit) -> [2]int {
	origin:=unit_ground_point(unit);direction:=int(attacker.direction&7)
	x:=clamp(origin.x+NATIVE_DX[direction]*4-2+(native_game_rand15()&7),0,MAP_W-1)
	y:=clamp(origin.y+NATIVE_DY[direction]*4-2+(native_game_rand15()&7),0,MAP_H-1)
	return {x,y}
}

// These guards run after committed attack events, at the callback boundary.
// 00509430 checks shared retarget selection before safety/range/mana.
native_attack_checkpoint_guard :: proc(unit: ^Unit) -> bool {
	if unit.native_callback_order==7 || unit.wall_target>=0 {return native_wall_attack_checkpoint(unit)}
	if !native_attack_target_alive(unit^) {native_attack_stop_checkpoint(unit);return false}
	anchor:=[2]int{int(unit.target_x),int(unit.target_y)};kind:=0
	if unit.order_target>=0 {
		target:=units[unit.order_target]
		if target.invisible_seconds>0 {native_attack_stop_checkpoint(unit);return false}
		anchor=unit_ground_point(target);kind=target.kind
	} else if unit.building_target>=0 {target:=buildings[unit.building_target];anchor={int(target.x),int(target.y)};kind=target.kind
	} else if unit.wall_target>=0 {anchor={unit.wall_target%MAP_W,unit.wall_target/MAP_W}}
	if unit.native_secondary_target_id!=0 && native_secondary_target_index(unit.native_secondary_target_id)<0 {unit.native_secondary_target_id=0}
	if unit.wall_target<0 && (unit.native_callback_order==6 || unit.native_callback_order==8 || unit.native_callback_suborder==6 || unit.native_callback_suborder==8) {
		target,building:=native_order_target_scan(unit^,false)
		if (target>=0 || building>=0) && (target!=unit.order_target || building!=unit.building_target) {
			frame:=unit.attack_script.frame
			unit.attack_script.active=false;unit.attack_clock=0;unit.attack_sound=0
			unit.order_target,unit.building_target=target,building
			point:=unit_ground_point(units[target]) if target>=0 else [2]int{int(buildings[building].x),int(buildings[building].y)}
			unit.target_x,unit.target_y=f32(point.x),f32(point.y)
			if unit.native_callback_order==6 || native_player_control(unit.team)==1 {unit.native_callback_order,unit.native_callback_suborder=3,6
			} else if unit.native_secondary_target_id!=0 {unit.native_callback_order,unit.native_callback_suborder=native_human_secondary_callback(unit.kind)
			} else {unit.native_callback_order,unit.native_callback_suborder=8,31}
			if unit.native_ai_flags&8!=0 {unit.native_ai_flags=4}
			native_invalidate_path(unit)
			if unit.native_callback_order==8 {
				// The retarget command is consumed at this same checkpoint.
				unit.attack_script=native_animation_begin(unit.kind,4,frame);unit.attack_clock=0
			}
			return false
		}
	}
	distance:=native_target_distance(unit_ground_point(unit^),anchor,kind)
	if (unit.kind==4 || unit.kind==5) && unit.wall_target<0 && !native_catapult_safe(unit^,anchor,distance) {native_attack_stop_checkpoint(unit);return false}
	if distance>int(unit.attack_range) {
		if unit.native_callback_order==6 || (unit.kind<10 || unit.kind>14) && unit.attack_range<2 {
			unit.attack_script.active=false;unit.attack_clock=0;unit.attack_sound=0
			if unit.native_callback_order==6 || native_player_control(unit.team)==1 {unit.native_callback_order,unit.native_callback_suborder=3,6
			} else if unit.native_secondary_target_id!=0 {unit.native_callback_order,unit.native_callback_suborder=native_human_secondary_callback(unit.kind)
			} else {unit.native_callback_order,unit.native_callback_suborder=8,31}
		} else if unit.native_secondary_target_id!=0 {
			// 004dbd50 queues one terrain-checked cell toward the current
			// target, keeping the aggressor until the movement callback.
			direction:=native_entry_direction(unit_ground_point(unit^),anchor)
			point:=native_step_point(unit_ground_point(unit^),int(direction))
			if native_inside(point) && is_walkable_tile(point.x,point.y) {
				native_attack_stop_checkpoint(unit,false)
				unit.direction=direction
				native_set_coordinate_move(unit,point)
			} else {native_attack_stop_checkpoint(unit)}
		} else {native_attack_stop_checkpoint(unit)}
		if unit.native_callback_order==3 {
			native_invalidate_path(unit)
			unit.motion=native_animation_begin(unit.kind,3,unit.attack_script.frame);unit.motion_clock=0;unit.motion_checkpoint=false
		} else if unit.native_callback_order==8 {
			// 00509430 -> 004ec540 can requeue order 8 for a human melee
			// unit without an aggressor. 0050a2f0 initializes that script in
			// this visit even when the current target is outside its range.
			unit.attack_script=native_animation_begin(unit.kind,4,unit.attack_script.frame);unit.attack_clock=0
		}
		return false
	}

	if unit.kind>=10 && unit.kind<=14 && int(unit.mana)<(5 if native_player_control(unit.team)==0 else 1) {
		attacker:=native_secondary_target_index(unit.native_secondary_target_id)
		if attacker>=0 {
			point:=native_aggressor_retreat_point(unit^,units[attacker])
			native_attack_stop_checkpoint(unit,false)
			native_set_coordinate_move(unit,point)
			unit.native_secondary_target_id=0
			unit.motion=native_animation_begin(unit.kind,3,unit.attack_script.frame);unit.motion_clock=0;unit.motion_checkpoint=false
		} else {native_attack_stop_checkpoint(unit)}
		return false
	}
	unit.direction=native_entry_direction(unit_ground_point(unit^),anchor)
	unit.attack_sound=native_unit_sound_id_next(unit.kind)
	return true
}
