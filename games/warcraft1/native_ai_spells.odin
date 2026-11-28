package warcraft1

Native_AI_Spell :: struct {
	order: u8,
	point: [2]int,
	target_id: u32,
	script: Native_Motion,
	clock: f32,
	finishing: bool,
}

Native_AI_Spell_Grid_Entity :: struct {
	team: u8,
	kind: int,
	point: [2]int,
	health,maximum: f32,
	unit_index: int,
	valid: bool,
}

// 00505980, 00505b20 and 00505c70 walk the original shared occupancy grid.
native_ai_spell_grid_entity_at :: proc(cell: int) -> Native_AI_Spell_Grid_Entity {
	if cell<0 || cell>=MAP_W*MAP_H {return {unit_index=-1}}
	if !native_unit_grid_initialized {native_unit_grid_rebuild()}
	slot,owner_kind:=native_unit_grid_owner[cell],native_occupancy_owner_kind[cell]
	switch owner_kind {
	case NATIVE_OCCUPANT_UNIT:
		index:=native_unit_grid_owner_index(slot)
		if index<0 {return {unit_index=-1}}
		target:=units[index]
		if !native_unit_alive(target) || !unit_occupies_ground(target) || target.native_ai_reserved || target.death_hidden || target.death_phase>0 {return {unit_index=-1}}
		return {team=target.team,kind=target.kind,point=unit_ground_point(target),health=target.health,maximum=original_max_health(target.kind),unit_index=index,valid=true}
	case NATIVE_OCCUPANT_BUILDING:
		for target in buildings {
			if target.native_slot!=slot {continue}
			if target.health<=0 || target.native_ai_reserved || target.death.phase>0 {return {unit_index=-1}}
			return {team=target.team,kind=target.kind,point={int(target.x),int(target.y)},health=target.health,maximum=target.max_health,unit_index=-1,valid=true}
		}
	case NATIVE_OCCUPANT_MINE:
		for target in mines {
			if target.native_slot!=slot {continue}
			if !native_mine_alive(target) || target.death.phase>0 {return {unit_index=-1}}
			return {team=target.team,kind=50,point={int(target.x),int(target.y)},health=target.health,maximum=target.max_health,unit_index=-1,valid=true}
		}
	case:
	}
	return {unit_index=-1}
}

// 00505b20 and 00505c70 choose targets by scanning occupied cells row-major.
native_ai_cleric_decision :: proc(unit: ^Unit) -> bool {
	if unit.kind!=12 {return false}
	origin:=unit_ground_point(unit^)
	heal,protect:=-1,-1;missing:=-1
	if !native_unit_grid_initialized {native_unit_grid_rebuild()}
	left,top:=max(0,origin.x-10),max(0,origin.y-10)
	right,bottom:=min(MAP_W,origin.x+11),min(MAP_H,origin.y+11)
	for y in top..<bottom {
		for x in left..<right {
			target:=native_ai_spell_grid_entity_at(y*MAP_W+x)
			if !target.valid || target.unit_index<0 || int(target.team)>=native_owner_count() || native_team_relation(unit.team,target.team)!=0 {continue}
			// The original kind predicate accepts mobile kinds (<32) and
			// special kinds (>50), while skipping structures 32..50.
			if target.kind>=32 && target.kind<=50 {continue}
			index:=target.unit_index;health,maximum:=int(target.health),int(target.maximum)
			if health!=maximum && maximum-health>missing {heal,missing=index,maximum-health}
			ally:=units[index]
			if protect<0 && native_ai_focus.anchor.x!=-1 && native_ai_focus.anchor.y!=-1 && ally.invisible_seconds<=0 && ally.native_callback_order==3 && health>maximum/2 && (ally.kind==6 || ally.kind==8) {protect=index}
		}
	}
	if current_scenario.upgrades[8][1]!=0 && int(unit.mana)>=125 && protect>=0 {
		target:=&units[protect]
		// 00505c70 first redirects the protected mounted/ranged troop.
		stop_unit(target,true)
		native_set_coordinate_move(target,native_ai_focus.anchor)
		unit.native_ai_spell={order=19,target_id=target.entity_id,point=unit_ground_point(target^)}
		return true
	}
	if current_scenario.upgrades[6][1]==0 {return false}
	if int(unit.mana)>=3 && heal>=0 {unit.native_ai_spell={order=17,target_id=units[heal].entity_id,point=unit_ground_point(units[heal])};return true}
	return false
}

// 00506260's Necrolyte branch does not call the Priest heal or Raise Dead
// selectors. At mana > 124 it first casts Unholy Armor on the first wounded,
// currently-threatened friendly unit in the native map-grid scan order; with
// the attack-spell research it then uses the shared focus-target scan for
// Death and Decay.
native_ai_necrolyte_decision :: proc(unit: ^Unit) -> bool {
	origin:=unit_ground_point(unit^)
	if current_scenario.upgrades[8][1]!=0 && int(unit.mana)>124 {
		if !native_unit_grid_initialized {native_unit_grid_rebuild()}
		left,top:=max(0,origin.x-10),max(0,origin.y-10)
		right,bottom:=min(MAP_W,origin.x+11),min(MAP_H,origin.y+11)
		for y in top..<bottom {
			for x in left..<right {
				target:=native_ai_spell_grid_entity_at(y*MAP_W+x)
				if !target.valid || target.unit_index<0 || int(target.team)>=native_owner_count() || native_team_relation(unit.team,target.team)!=0 {continue}
				ally:=&units[target.unit_index]
				if target.kind>=32 && target.kind<=50 || ally.invulnerable_seconds>0 || target.kind==28 || target.kind==5 || ally.native_secondary_target_id==0 {continue}
				if int(target.health)>int(target.maximum)/2 {continue}
				unit.native_ai_spell={order=21,target_id=ally.entity_id,point=unit_ground_point(ally^)}
				return true
			}
		}
	}
	return native_ai_attack_spell_decision(unit,50,27)
}

// 00506260 reads these fixed team-1 research bytes, even for other owners.
native_ai_conjurer_decision :: proc(unit: ^Unit) -> bool {
	order:u8=0
	if int(unit.mana)==255 {
		if current_scenario.upgrades[5][1]!=0 {order=22 if unit.kind==10 else 23
		} else if current_scenario.upgrades[3][1]!=0 {order=25 if unit.kind==10 else 24}
	}
	if order!=0 {unit.native_ai_spell={order=order,point=unit_ground_point(unit^)};return true}
	minimum:=150 if unit.kind==10 else 50
	return native_ai_attack_spell_decision(unit,minimum,26 if unit.kind==10 else 27)
}

native_ai_attack_spell_decision :: proc(unit: ^Unit,minimum: int,order: u8) -> bool {
	if current_scenario.upgrades[4][1]==0 || int(unit.mana)<minimum {return false}
	focus:=native_ai_focus.anchor
	if !native_inside(focus) || native_target_distance(focus,unit_ground_point(unit^),unit.kind)>=26 {return false}
	// 00505980 scans an 11-square occupancy rectangle in row-major order.
	if !native_unit_grid_initialized {native_unit_grid_rebuild()}
	target:=[2]int{};found:=false
	left,top:=max(0,focus.x-5),max(0,focus.y-5)
	right,bottom:=min(MAP_W,focus.x+6),min(MAP_H,focus.y+6)
	for y in top..<bottom {
		for x in left..<right {
			candidate:=native_ai_spell_grid_entity_at(y*MAP_W+x)
			if !candidate.valid || int(candidate.team)>=native_owner_count() || native_team_relation(unit.team,candidate.team)==0 {continue}
			target=candidate.point;found=true;break
		}
		if found {break}
	}
	if !found {return false}
	target.x+=native_game_rand15()%5-2;target.y+=native_game_rand15()%5-2
	unit.native_ai_spell={order=order,point=target}
	return true
}

native_ai_caster_idle_tick :: proc(unit: ^Unit,dt: f32) {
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
		selected:=false
		if unit.kind==12 {selected=native_ai_cleric_decision(unit)
		} else if unit.kind==13 {selected=native_ai_necrolyte_decision(unit)
		} else {selected=native_ai_conjurer_decision(unit)}
		if selected {
			unit.native_idle_script={};unit.native_idle_clock=0
			native_dispatch_spell_at_checkpoint(unit,completed_idle.frame)
			return
		}
		target,building:=native_ai_depot_defense(unit^)
		if target>=0 || building>=0 {
			unit.order_target,unit.building_target=target,building
			unit.native_callback_order,unit.native_callback_suborder=3,6
		} else if unit.native_ai_flags&0x14!=0 {_=native_computer_worker_base_fallback(unit)
		} else if unit_ground_point(unit^)!=unit.native_ai_anchor {native_ai_route_move(unit)}
		if unit.order_target>=0 || unit.building_target>=0 || unit.move_order {unit.native_idle_script={};unit.native_idle_clock=0;return}
		if unit.native_ai_route!=0 {
			native_ai_route_checkpoint(unit)
			if unit.move_order {unit.native_idle_script={};unit.native_idle_clock=0;return}
			unit.native_idle_script=completed_idle
			continue
		}
		unit.native_idle_script=completed_idle
		draw:=native_game_rand15()&255
		if draw==0 {unit.direction=(unit.direction+7)&7} else if draw<4 {unit.direction=(unit.direction+1)&7}
	}
}

// 0050a630 installs the primary target when the command is queued, while
// the preceding animation remains active until its checkpoint.
native_queue_spell :: proc(unit: ^Unit,order: u8,goal: [2]int,target_id: u32) {
	stop_unit(unit,true)
	point:=native_coordinate_destination(unit^,goal,order,target_id!=0)
	unit.native_collision_failures=0;native_invalidate_path(unit)
	unit.native_ai_spell=Native_AI_Spell{order=order,point=point,target_id=target_id}
	if target_id!=0 {
		for target,index in units {if target.entity_id==target_id {unit.order_target=index;break}}
		for target,index in buildings {if target.entity_id==target_id {unit.building_target=index;break}}
		for target,index in mines {if target.entity_id==target_id {unit.mine_index=index;break}}
	}
}

// 004df8a0 approaches coordinate spells; all spells use animation state 4.
// Opcode 9 executes 004f5480. Rain (26) repeats; other spells return to idle
// at the script checkpoint after their effect.
native_dispatch_spell_at_checkpoint :: proc(unit: ^Unit,frame: int) {
	spell:=&unit.native_ai_spell
	if spell.order==0 {return}
	if spell.target_id!=0 {
		for target,index in units {
			if target.entity_id==spell.target_id {unit.order_target=index;spell.point=unit_ground_point(target);break}
		}
	}
	unit.target_x,unit.target_y=f32(spell.point.x),f32(spell.point.y)
	range:=8 if spell.order==17 || spell.order==19 || spell.order==21 else 5 if spell.order==20 else 9 if spell.order>=26 else 0
	unit.motion.active=false;unit.motion_clock=0
	native_invalidate_path(unit)
	if range>0 && native_target_distance(unit_ground_point(unit^),spell.point,0)>range {
		unit.native_callback_order,unit.native_callback_suborder=3,spell.order
		unit.move_order=true;unit.motion=native_animation_begin(unit.kind,3,frame);unit.motion_checkpoint=false
	} else {
		unit.move_order=false;unit.native_callback_order,unit.native_callback_suborder=spell.order,2
		spell.script=native_animation_begin(unit.kind,4,frame);spell.clock=0
	}
}

update_native_ai_spell :: proc(index: int,dt: f32) -> bool {
	unit:=&units[index];spell:=&unit.native_ai_spell
	if spell.order==0 {return false}
	if spell.target_id!=0 && !spell.script.active {
		point,_,building,valid:=native_spell_checkpoint_target_point(spell.target_id)
		if !valid || (building && spell.order!=17) {unit.native_ai_spell={};unit.move_order=false;return true}
		spell.point=point
	}
	if !spell.script.active {
		range:=8 if spell.order==17 || spell.order==19 || spell.order==21 else 5 if spell.order==20 else 9 if spell.order>=26 else 0
		if range>0 && native_target_distance(spell.point,unit_ground_point(unit^),unit.kind)>range {
			unit.target_x,unit.target_y=f32(clamp(spell.point.x,0,MAP_W-1)),f32(clamp(spell.point.y,0,MAP_H-1))
			unit.move_order=true;unit.native_callback_order,unit.native_callback_suborder=3,spell.order
			return false
		}
		// 004edf70 invalidates the route before 005093a0 dispatches the
		// arrived spell; that new animation begins on the next entity visit.
		native_dispatch_spell_at_checkpoint(unit,unit.motion.frame)
		return true
	}
	spell.clock+=dt
	for units[index].native_ai_spell.clock>=ANIMATION_TICK-0.00001 {
		units[index].native_ai_spell.clock=max(0,units[index].native_ai_spell.clock-ANIMATION_TICK)
		events:=native_animation_tick(&units[index].native_ai_spell.script,0,false)
		native_collision_status_checkpoint(&units[index],events.checkpoint)
		if units[index].native_status_checkpoint_consumed {return true}
		for attack in 0..<events.attacks {native_ai_spell_effect(index)}
		// Summoning can reallocate the units array; reacquire both references.
		unit=&units[index];spell=&unit.native_ai_spell
		if events.checkpoint {
			invalid_target:=false
			if spell.target_id!=0 {
				_,_,building,valid:=native_spell_checkpoint_target_point(spell.target_id)
				invalid_target=!valid || building && spell.order!=17
			}
			decision:=native_spell_transition_checkpoint(unit,spell^,false)
			if spell.finishing || invalid_target || decision==.stop {
				frame:=spell.script.frame
				unit.native_ai_spell={};unit.motion.frame=frame
				native_enter_movement_idle(unit)
				break
			}
			if decision==.reapproach {
				frame:=spell.script.frame;spell.script={}
				native_dispatch_spell_at_checkpoint(unit,frame)
				break
			}
		}
	}
	return true
}

native_ai_spell_effect :: proc(index: int) {
	units[index].invisible_seconds=0
	order:=units[index].native_ai_spell.order
	if order==17 || order==19 || order==21 {
		target:=native_spell_effect_target(units[index].native_ai_spell.target_id)
		if target>=0 {
			if order==17 {
				health:=int(units[target].health)
				missing:=health if units[target].kind==28 else int(original_max_health(units[target].kind))-health
				amount:=min(40,min(max(0,missing),int(units[index].mana)/3))
				units[target].health+=f32(-amount if units[target].kind==28 else amount);units[index].mana-=f32(amount*3)
				// 004f5020 writes HP without calling the death routine, including
				// when its inverted daemon healing reduces HP to exactly zero.
				units[target].native_zero_health_active=units[target].health==0
				spawn_unit_spell_sparkle(units[target])
			} else if int(units[index].mana)>=125 {
				units[index].mana-=125
				if order==19 {units[target].invisible_seconds=3000*ANIMATION_TICK
				} else {units[target].invulnerable_seconds=1000*ANIMATION_TICK;units[target].health=f32(1 if int(units[target].health)<=30 else int(units[target].health)/2)}
				if units[target].health>0 {units[target].native_zero_health_active=false}
				spawn_unit_spell_sparkle(units[target])
			}
		}
	} else if order==18 {
		if int(units[index].mana)>=50 {
			point:=units[index].native_ai_spell.point
			units[index].mana-=50
			reveal_vision(point.x,point.y,units[index].team)
			spawn_spell_sparkle(point.x,point.y,units[index].team)
		}
	} else if order==20 {
		for corpse in native_unit_slot_order() {
			if int(units[index].mana)<70 {break}
			if native_unit_alive(units[corpse]) || units[corpse].death_hidden || units[corpse].death_phase!=2 || !unit_has_raisable_corpse(units[corpse]) {continue}
			dx,dy:=int(units[corpse].x)-int(units[index].x),int(units[corpse].y)-int(units[index].y)
			if dx*dx+dy*dy>=37 || !native_spawn_terrain_valid(int(units[corpse].x),int(units[corpse].y),26) {continue}
			point:=[2]f32{f32(int(units[corpse].x)),f32(int(units[corpse].y))};team:=units[index].team;direction:=units[corpse].direction
			if !spawn_spell_unit(26,team,point) {continue}
			// 004f5290 sets the corpse's status bit 8 after successful
			// allocation. Its record and decay script remain until normal
			// cleanup, so another Raise cannot consume it or reuse its slot.
			units[index].mana-=70;units[corpse].death_hidden=true
			units[len(units)-1].direction=direction
			// This callback invokes 004e85e0 directly without allocating a
			// sparkle. It passes logical coordinates to that pixel-based cue.
			if audio_position_visible(f32(int(point.x)/16),f32(int(point.y)/16)) {native_scenario_message(43)}
		}
	} else if order>=22 && order<=25 {
		kind:=31 if order==22 else 28 if order==23 else 21 if order==24 else 24
		cost:=255 if order==22 || order==23 else 60
		for attempt in 0..<4 {
			if int(units[index].mana)<cost {break}
			point,ok:=summon_location(units[index].x,units[index].y)
			if !ok {continue}
			team:=units[index].team
			if spawn_spell_unit(kind,team,point) {units[index].mana-=f32(cost);spawn_spell_sparkle(int(point.x),int(point.y),team)}
		}
	} else if int(units[index].mana)>=50 {
		unit:=units[index]
		if order==27 {
			point:=unit.native_ai_spell.point
			launch_projectile(Projectile{x=f32(point.x)+0.5,y=f32(point.y)+0.5,target_x=f32(point.x)+0.5,target_y=f32(point.y)+0.5,team=unit.team,source=index,target=-1,building=-1,wall=-1,kind=3,active=true,effect=true,effect_hits=25,effect_animation=native_projectile_animation(3,0)})
		} else if order==26 {
			centers: [4][2]int
			for i in 0..<4 {for {
				// FUN_004dd400 allocates from the 100-slot effect pool before
				// consuming either random draw. A full pool leaves RNG untouched.
				if !projectile_slot_available() {break}
				rx:=(native_game_rand15()%7-2)*16+unit.native_ai_spell.point.x*16+8
				ry:=(native_game_rand15()%7-2)*16+unit.native_ai_spell.point.y*16+8
				unique:=true;for j in 0..<i {if centers[j]==([2]int{rx,ry}) {unique=false;break}}
				if !unique {continue}
				centers[i]={rx,ry}
				launch_projectile(Projectile{x=f32(rx)/16,y=f32(ry-120)/16,target_x=f32(rx)/16,target_y=f32(ry)/16,team=unit.team,source=index,target=-1,building=-1,wall=-1,kind=4,active=true,effect=true,effect_animation=native_projectile_animation(4,0)})
				break
			}}
		}
		units[index].mana-=50
	}
	units[index].native_ai_spell.finishing=order!=26 || int(units[index].mana)<50
}

native_ai_spell_order_valid :: proc(kind: int,order: u8) -> bool {
 switch kind {
 case 10:return order==22 || order==25 || order==26
 case 11:return order==23 || order==24 || order==27
 case 12:return order==17 || order==18 || order==19
 case 13:return order==18 || order==20 || order==21
 }
 return false
}

// DAT_0070c398 command thresholds. Healing's cast callback accepts any
// nonzero mana, although the human command requires three mana to queue it.
native_spell_command_cost :: proc(order: u8) -> int {
	return 3 if order==17 else 125 if order==19 || order==21 else 70 if order==20 else 255 if order==22 || order==23 else 60 if order==24 || order==25 else 50
}

// A committed animation calls the effect directly, without the approach
// callback's invisibility check (004ee360).
native_spell_effect_target :: proc(id: u32) -> int {
	if id==0 {return -1}
	for unit,index in units {if unit.entity_id==id && native_unit_alive(unit) && !unit_is_contained(unit) {return index}}
	return -1
}

// 004ec7b0 permits Heal to queue against native structure kinds 32..50.
// 004ee360 validates its object state, while 004f5020's heal callback later
// returns without changing structure HP or caster mana. Preserve that target
// through approach and reapproach; effect lookup remains unit-only.
native_spell_checkpoint_target_point :: proc(id: u32) -> (point: [2]int, kind: int, building: bool, valid: bool) {
	if id==0 {return {},0,false,false}
	for target in units {
		if target.entity_id==id && native_unit_alive(target) && !unit_is_contained(target) && !target.native_ai_reserved && target.invisible_seconds<=0 {
			return unit_ground_point(target),target.kind,false,true
		}
	}
	for target in buildings {
		if target.entity_id==id && target.health>0 && !target.native_ai_reserved && target.kind>=32 && target.kind<=50 {
			return {int(target.x),int(target.y)},target.kind,true,true
		}
	}
	for target in mines {
		if target.entity_id==id && native_mine_alive(target) {
			return {int(target.x),int(target.y)},50,true,true
		}
	}
	return {},0,false,false
}
