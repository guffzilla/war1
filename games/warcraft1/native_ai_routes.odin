package warcraft1

// 004eb6b0 sets DAT_00746840 immediately after the group-control terminator.
// Indices in 00505f00/00505fc0 are words relative to that address.
native_ai_read_routes :: proc(s: ^Scenario, bytes: []u8) {
	if len(bytes)<0xdd {return}
	position:=0xdd;control:=bytes[0xdc]
	for control!=0 {
		if position+3>len(bytes) {return}
		control=bytes[position+2];position+=3
	}
	for position+2<=len(bytes) {
		append(&s.ai_route_words,read_u16_le(bytes,position));position+=2
	}
	s.ai_recruit_threshold=read_u16_le(bytes,0xa2)
	s.ai_recruit_interval=read_u16_le(bytes,0xac)
	s.ai_recruit_departures=read_u16_le(bytes,0xb6)
	s.ai_recruit_limit=read_u16_le(bytes,0xc0)
}

native_ai_route_move :: proc(unit: ^Unit) {
	unit.target_x,unit.target_y=f32(unit.native_ai_anchor.x),f32(unit.native_ai_anchor.y)
	unit.move_order=true;unit.native_callback_order,unit.native_callback_suborder=3,6
	unit.path_wait=0;native_invalidate_path(unit)
}

// 00506040 skips the catapult route draw for campaign scenario IDs 0x7e/0x7f,
// which are the final human/orc mission IDs. Custom maps use their own ID path.
native_ai_catapult_route_enabled :: proc() -> bool {
	return custom_game_active || campaign_number<12
}

// 00505f00 uses an inclusive weight boundary (weight < remaining draw).
native_ai_choose_route :: proc(unit: ^Unit, draw: int) {
	words:=current_scenario.ai_route_words[:]
	remaining:=draw%100;choice:=0
	for choice<len(words) && words[choice]!=0xffff && int(words[choice])<remaining {
		remaining-=int(words[choice]);choice+=2
	}
	if choice>=len(words) {return}
	if words[choice]==0xffff {unit.native_ai_flags=4;return}
	if choice+1>=len(words) {return}
	index:=int(words[choice+1])
	if index>=0x4000 || index+2>=len(words) || words[index+1]>=u16(MAP_W) || words[index+2]>=u16(MAP_H) {return}
	unit.native_ai_flags=0x10;unit.native_ai_route=u16(index)|0x8000
	unit.native_ai_anchor={int(words[index+1]),int(words[index+2])}
	native_ai_route_move(unit)
}

// 00505fc0: casters leave a route before its final waypoint.
native_ai_next_route :: proc(unit: ^Unit) {
	words:=current_scenario.ai_route_words[:];index:=int(unit.native_ai_route)
	if index+3>=len(words) || words[index+3]==0xffff {
		unit.native_ai_flags=4;unit.native_ai_route=0;return
	}
	if index+6<len(words) && words[index+6]==0xffff && unit.kind>=10 && unit.kind<=14 {
		unit.native_ai_flags=0;unit.native_ai_route=0;return
	}
	index+=3
	if index+2>=len(words) || words[index+1]>=u16(MAP_W) || words[index+2]>=u16(MAP_H) {unit.native_ai_route=0;return}
	unit.native_ai_route=u16(index)
	unit.native_ai_anchor={int(words[index+1]),int(words[index+2])}
	native_ai_route_move(unit)
}

// 00506760, called at idle checkpoints after target acquisition. The shared
// counter belongs to the route, not to a particular computer player.
native_ai_route_checkpoint :: proc(unit: ^Unit) {
	if unit.move_order || unit.order_transition.active || unit.order_target>=0 || unit.building_target>=0 {return}
	if native_target_distance(unit.native_ai_anchor,unit_ground_point(unit^),unit.kind)>4 {
		native_ai_route_move(unit);return
	}
	route:=unit.native_ai_route
	if route&0x8000!=0 {
		index:=int(route&0x3fff)
		if index>=len(current_scenario.ai_route_words) {unit.native_ai_route=0;return}
		unit.native_ai_route=route~0xc000
		current_scenario.ai_route_words[index]+=1
		if current_scenario.ai_route_words[index]<current_scenario.ai_recruit_threshold {return}
		// Release recruits in native slot order while retaining array references.
		for recruit_index in native_unit_slot_order() {
			recruit:=&units[recruit_index]
			if recruit.native_ai_route&~u16(0x4000)!=u16(index) {continue}
			recruit.native_ai_route=u16(index)
			current_scenario.ai_route_words[index]-=1
			native_ai_next_route(recruit)
		}
		current_scenario.ai_recruit_departures+=1
		if current_scenario.ai_recruit_departures==current_scenario.ai_recruit_interval {
			current_scenario.ai_recruit_departures=0
			if current_scenario.ai_recruit_threshold<current_scenario.ai_recruit_limit {current_scenario.ai_recruit_threshold+=1}
		}
	} else if route&0x4000==0 {native_ai_next_route(unit)}
}

// 00506880 removes a dead waiting recruit from its route counter.
native_ai_release_route :: proc(unit: ^Unit) {
	if native_player_control(unit.team)==1 && unit.native_ai_route&0x4000!=0 {
		index:=int(unit.native_ai_route&0x3fff)
		if index<len(current_scenario.ai_route_words) {current_scenario.ai_route_words[index]-=1}
	}
	unit.native_ai_route=0
}
