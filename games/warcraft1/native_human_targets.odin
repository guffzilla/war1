package warcraft1

Native_Human_Target :: struct {
	index, kind, cell, distance: int,
	slot: u16,
	building: bool,
}

// 004db8a0 retains equal scores and permits out-of-range candidates only
// in retarget mode, and only when no farther than the current best distance.
native_order_target_consider :: proc(unit: Unit,candidate: Native_Human_Target,idle: bool,best: ^Native_Human_Target,score,distance: ^int) {
	minimum:=3 if unit.kind==4 || unit.kind==5 else 0
	if candidate.distance<minimum || candidate.distance>int(ORIGINAL_RANGE[unit.kind]) && (idle || candidate.distance>distance^) {return}
	value:=int(NATIVE_AI_TARGET_PRIORITY[candidate.kind])-candidate.distance*candidate.distance
	if value<0 {value=1}
	if native_player_control(unit.team)!=0 && !candidate.building && units[candidate.index].invulnerable_seconds>0 {value=0}
	if value<=score^ {return}
	best^=candidate;score^=value;distance^=candidate.distance
}

native_human_idle_target :: proc(unit: Unit) -> (target,building: int) {
	return native_order_target_scan(unit,true)
}

// 004db220 seeds current target then secondary aggressor before scanning
// occupancy row-major. The rectangle grows by one human/two computer cells
// when no candidate is in attack range. A selected building is replaced by
// the valid secondary aggressor, including one outside that rectangle.
native_order_target_scan :: proc(unit: Unit,idle: bool) -> (target,building: int) {
	target,building=-1,-1
	if unit.kind<0 || unit.kind>=32 || int(unit.team)>=native_owner_count() {return}
	origin:=unit_ground_point(unit);range:=int(ORIGINAL_RANGE[unit.kind])
	candidates:=make([dynamic]Native_Human_Target,context.temp_allocator)
	for other,index in units {
		if !native_unit_alive(other) || !unit_occupies_ground(other) || other.invisible_seconds>0 || int(other.team)>=native_owner_count() || native_team_relation(unit.team,other.team)==0 {continue}
		point:=unit_ground_point(other)
		if !network_active && native_player_control(unit.team)==0 && !cell_visible(f32(point.x),f32(point.y)) {continue}
		append(&candidates,Native_Human_Target{index,other.kind,native_cell(point),native_target_distance(origin,point,other.kind),other.native_slot,false})
	}
	for other,index in buildings {
		if other.health<=0 || other.native_ai_reserved || int(other.team)>=native_owner_count() || native_team_relation(unit.team,other.team)==0 {continue}
		if !network_active && native_player_control(unit.team)==0 {
			seen:=false
			for y in int(other.y)..<int(other.y)+building_height(other) {for x in int(other.x)..<int(other.x)+other.footprint {if cell_visible(f32(x),f32(y)) {seen=true}}}
			if !seen {continue}
		}
		append(&candidates,Native_Human_Target{index,other.kind,int(other.y)*MAP_W+int(other.x),native_target_distance(origin,{int(other.x),int(other.y)},other.kind),other.native_slot,true})
	}
	best:=Native_Human_Target{index=-1};score:=-1;distance:=65535
	secondary:=native_secondary_target_index(unit.native_secondary_target_id)
	for candidate in candidates {
		if candidate.building && candidate.index==unit.building_target || !candidate.building && candidate.index==unit.order_target {native_order_target_consider(unit,candidate,idle,&best,&score,&distance);break}
	}
	for candidate in candidates {if !candidate.building && candidate.index==secondary {native_order_target_consider(unit,candidate,idle,&best,&score,&distance);break}}
	radius:=range
	if best.index<0 || distance>range {radius+=1 if native_player_control(unit.team)==0 else 2}
	left,top:=max(0,origin.x-radius),max(0,origin.y-radius)
	right,bottom:=min(MAP_W,origin.x+radius+1),min(MAP_H,origin.y+radius+1)
	scanned:=make([dynamic]Native_Human_Target,context.temp_allocator)
	for candidate in candidates {
		value:=candidate
		if candidate.building {
			other:=buildings[candidate.index]
			x,y:=max(left,int(other.x)),max(top,int(other.y))
			if x>=min(right,int(other.x)+other.footprint) || y>=min(bottom,int(other.y)+building_height(other)) {continue}
			value.cell=y*MAP_W+x
		} else {
			x,y:=candidate.cell%MAP_W,candidate.cell/MAP_W
			if x<left || x>=right || y<top || y>=bottom {continue}
		}
		append(&scanned,value)
	}
	for i in 1..<len(scanned) {
		value:=scanned[i];j:=i
		for j>0 && (scanned[j-1].cell>value.cell || scanned[j-1].cell==value.cell && scanned[j-1].slot>value.slot) {scanned[j]=scanned[j-1];j-=1}
		scanned[j]=value
	}
	for candidate in scanned {native_order_target_consider(unit,candidate,idle,&best,&score,&distance)}
	if best.index>=0 {
		if best.building && secondary>=0 {target=secondary
		} else if best.building {building=best.index} else {target=best.index}
	}
	return
}

// 004df7a0 invokes acquisition and the cosmetic turn only at opcode zero.
// Acquired order 8 starts its attack script on the following entity visit.
native_human_idle_tick :: proc(unit: ^Unit,dt: f32) {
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
		if !is_worker(unit^) && (unit.kind<16 || unit.kind>18) && unit.invisible_seconds<=0 {
			target,building:=native_human_idle_target(unit^)
			if target>=0 || building>=0 {
				unit.order_target,unit.building_target=target,building
				unit.native_callback_order,unit.native_callback_suborder=8,31
				unit.native_idle_script={};unit.native_idle_clock=0
				unit.attack_script=native_animation_begin(unit.kind,4,unit.motion.frame);unit.attack_clock=0
				return
			}
		}
		if unit.kind!=4 && unit.kind!=5 {
			draw:=native_game_rand15()&255
			if draw==0 {unit.direction=(unit.direction+7)&7} else if draw<4 {unit.direction=(unit.direction+1)&7}
		}
	}
}
