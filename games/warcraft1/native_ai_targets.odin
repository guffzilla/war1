package warcraft1

// DAT_00708254, used by 005058a0. It is a target priority, not damage.
NATIVE_AI_TARGET_PRIORITY := [56]u8{
	40,40,60,60,105,105,45,45,40,40,55,55,50,50,1,1,
	1,1,1,41,41,35,41,41,35,41,30,41,70,41,41,70,
	20,20,18,18,18,18,18,18,22,22,8,8,12,12,10,10,25,25,0,0,0,0,0,0,
}

Native_AI_Target :: struct {
	id: u32,
	slot: u16,
	index,kind,distance: int,
	building: bool,
}

native_ai_initial_flags :: proc(kind: int,team: u8) -> u16 {
	if native_player_control(team)!=1 {return 0}
	// 00506040 returns early for workers and catapults before the shared
	// header-bit guard branch. Catapult flags come from route selection.
	if kind==2 || kind==3 || kind==4 || kind==5 {return 0}
	// 00506040, loading branch: monsters and header bit 0 enter guard state.
	if kind>=19 && kind<32 || current_scenario.objective_flags&1!=0 {return 8}
	return 0
}

// Loading-time 00506040 reaches the common 0x400 status write only for
// ordinary combat kinds after the worker, catapult, monster, and guard exits.
native_ai_loaded_rebuild_eligible :: proc(kind: int,team: u8) -> bool {
	if native_player_control(team)!=1 || kind<0 || kind>=19 {return false}
	if kind==2 || kind==3 || kind==4 || kind==5 {return false}
	return current_scenario.objective_flags&1==0
}
// 005058a0 scans native entity order and ranks candidates by the installed
// table. A unit supersedes a building; entering attack range resets a prior
// out-of-range priority. Equal priorities retain the earlier candidate.
native_ai_find_target :: proc(unit: Unit) -> (unit_index,building_index: int) {
	unit_index,building_index=-1,-1
	if unit.kind<0 || unit.kind>=32 || int(unit.team)>=native_owner_count() {return}
	range:=int(ORIGINAL_RANGE[unit.kind])
	radius:=4 if unit.native_ai_flags&8!=0 else 8
	if unit.kind==4 || unit.kind==5 {radius=range+2}
	return native_ai_scan_target(unit,unit_ground_point(unit),radius,range)
}

native_ai_scan_target :: proc(unit: Unit,origin: [2]int,radius,range: int) -> (unit_index,building_index: int) {
	unit_index,building_index=-1,-1
	candidates:=make([dynamic]Native_AI_Target,context.temp_allocator)
	for target,index in units {
		if !native_unit_alive(target) || !unit_occupies_ground(target) || target.invisible_seconds>0 || int(target.team)>=native_owner_count() || native_team_relation(unit.team,target.team)==0 {continue}
		distance:=native_target_distance(origin,unit_ground_point(target),target.kind)
		if distance<=radius {append(&candidates,Native_AI_Target{target.entity_id,target.native_slot,index,target.kind,distance,false})}
	}
	for target,index in buildings {
		if target.health<=0 || target.constructing || int(target.team)>=native_owner_count() || native_team_relation(unit.team,target.team)==0 {continue}
		distance:=native_target_distance(origin,{int(target.x),int(target.y)},target.kind)
		if distance<=radius {append(&candidates,Native_AI_Target{target.entity_id,target.native_slot,index,target.kind,distance,true})}
	}
	// Original target scans follow shared entity slots, including slot reuse.
	for i in 1..<len(candidates) {
		value:=candidates[i];j:=i
		for j>0 && candidates[j-1].slot>value.slot {candidates[j]=candidates[j-1];j-=1}
		candidates[j]=value
	}
	best:=-1;priority:=0;distance:=0xffff
	for candidate,index in candidates {
		previous_priority:=priority
		if best>=0 && candidates[best].building && !candidate.building {previous_priority=0
		} else if distance>range && candidate.distance<=range {previous_priority=0}
		value:=int(NATIVE_AI_TARGET_PRIORITY[candidate.kind])
		if value>previous_priority {best=index;priority=value;distance=candidate.distance}
	}
	if best>=0 {
		if candidates[best].building {building_index=candidates[best].index} else {unit_index=candidates[best].index}
	}
	return
}

native_ai_idle_target_tick :: proc(unit: ^Unit,dt: f32) {
	if !unit.native_idle_script.active {unit.native_idle_script=native_animation_begin(unit.kind,2,unit.motion.frame);unit.native_idle_clock=0}
	unit.native_idle_clock+=dt
	for unit.native_idle_clock>=ANIMATION_TICK-0.00001 {
		unit.native_idle_clock=max(0,unit.native_idle_clock-ANIMATION_TICK)
		events:=native_animation_tick(&unit.native_idle_script,0,false)
		unit.motion.frame=unit.native_idle_script.frame
		native_collision_status_checkpoint(unit,events.checkpoint)
		if unit.native_status_checkpoint_consumed {return}
		if !events.checkpoint {continue}
		if native_idle_checkpoint_retaliation(unit) {return}
		completed_idle:=unit.native_idle_script
		unit.native_idle_script.active=false
		target,building:=-1,-1
		if unit.invisible_seconds<=0 {
			target,building=native_ai_find_target(unit^)
			if target<0 && building<0 {target,building=native_ai_depot_defense(unit^)}
		}
		if target>=0 || building>=0 {
			unit.order_target,unit.building_target=target,building
			if unit.native_ai_flags&8!=0 {unit.native_ai_flags=4}
			unit.native_callback_order,unit.native_callback_suborder=3,6
			unit.native_idle_script={};unit.native_idle_clock=0
			anchor:=unit_ground_point(units[target]) if target>=0 else [2]int{int(buildings[building].x),int(buildings[building].y)}
			kind:=units[target].kind if target>=0 else buildings[building].kind
			unit.target_x,unit.target_y=f32(anchor.x),f32(anchor.y)
			native_invalidate_path(unit)
			if native_target_distance(unit_ground_point(unit^),anchor,kind)<=int(unit.attack_range) {
				unit.native_callback_order,unit.native_callback_suborder=6,31
				unit.attack_script=native_animation_begin(unit.kind,4,unit.motion.frame);unit.attack_clock=0
			} else {unit.motion=native_animation_begin(unit.kind,3,unit.motion.frame);unit.motion_clock=0;unit.motion_checkpoint=false}
			return
		}
		if unit.invisible_seconds<=0 && native_ai_no_target_move(unit) {
			unit.native_idle_script={};unit.native_idle_clock=0
			unit.motion=native_animation_begin(unit.kind,3,completed_idle.frame);unit.motion_clock=0;unit.motion_checkpoint=false
			return
		}
		if unit.native_ai_route!=0 {
			native_ai_route_checkpoint(unit)
			if unit.move_order {unit.native_idle_script={};unit.native_idle_clock=0;return}
			unit.native_idle_script=completed_idle
			continue
		}
		unit.native_idle_script=completed_idle
		// 004df7a0 -> 004dfdd0 consumes the low byte, excluding catapults.
		if unit.kind!=4 && unit.kind!=5 {
			draw:=native_game_rand15()&255
			if draw==0 {unit.direction=(unit.direction+7)&7} else if draw<4 {unit.direction=(unit.direction+1)&7}
		}
	}
}


// 00505560 compares the receiving building's health with the scanning unit's
// maximum health (00708390[kind]), not with the building's own maximum.
native_ai_depot_defense :: proc(unit: Unit) -> (unit_index,building_index: int) {
 unit_index,building_index=-1,-1
 depot:=native_receiving_building(unit.team)
 if depot<0 || int(buildings[depot].health)==int(original_max_health(unit.kind)) {return}
 anchor:=native_depot_anchors[unit.team]
 origin:=[2]int{anchor.x+1,anchor.y+1}
 if native_target_distance(origin,unit_ground_point(unit),unit.kind)>=31 {return}
 return native_ai_scan_target(unit,origin,10,1)
}
