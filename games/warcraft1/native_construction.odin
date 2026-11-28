package warcraft1

// 005093a0 consumes a build/repair command at its current checkpoint.
// A worker already in range enters order 14 without a walking-script visit.
native_dispatch_repair_at_checkpoint :: proc(unit: ^Unit,frame: int) -> bool {
	if !is_worker(unit^) || unit.native_callback_order!=3 || unit.native_callback_suborder!=14 {return false}
	target:=unit.repair_target;if target<0 {target=unit.construction_target}
	if target<0 || target>=len(buildings) {return false}
	b:=buildings[target]
	if b.health<=0 || b.team!=unit.team || !native_worker_at_site(unit^,b.x,b.y,b.footprint,building_height(b)) {return false}
	unit.repair_target=target;unit.construction_target=-1
	native_invalidate_path(unit);unit.motion.active=false;unit.motion_clock=0
	unit.repair_script=native_animation_begin(unit.kind,4,frame);unit.repair_clock=0
	unit.native_callback_order,unit.native_callback_suborder=14,31
	return true
}

// 004e8ef0 transfers the worker to the building anchor and sets flag 8.
// 0050acc0 advances construction only while the building contains a builder.
update_unit_construction :: proc(unit: ^Unit,index: int,dt: f32) -> bool {
	if unit.construction_target<0 || unit.construction_target>=len(buildings) {
		return false
	}
	b:=&buildings[unit.construction_target]
	if b.health<=0 || b.team!=unit.team {
		if b.health<=0 && unit.construction_inside {unit.health=0;unit.death_hidden=true;begin_native_unit_death(unit)}
		stop_unit(unit);return true
	}
	if unit.construction_inside {
		if !unit.construction_waiting {
			unit.resource_clock+=dt
			for unit.resource_clock>=ANIMATION_TICK-0.00001 {
				unit.resource_clock=max(0,unit.resource_clock-ANIMATION_TICK)
				events:=native_animation_tick(&unit.resource_script,0,unit.carried_gold>0 || unit.carried_wood>0)
				native_collision_status_checkpoint(unit,events.checkpoint)
				if unit.native_status_checkpoint_consumed {return true}
				if !events.checkpoint {continue}
				if unit.native_callback_order==13 {
					// 004e8ef0 first installs order 13/wait 80, then queues 9.
					unit.native_callback_order=9
					unit.resource_script=native_animation_begin(unit.kind,2,unit.resource_script.frame)
				} else {
					// 004df950 keeps the builder contained and clears its aggressor.
					unit.native_secondary_target_id=0;unit.resource_script.wait=255
				}
			}
		}
		if unit.construction_waiting {
			unit.resource_clock+=dt
			for unit.resource_clock>=ANIMATION_TICK-0.00001 {
				unit.resource_clock=max(0,unit.resource_clock-ANIMATION_TICK)
				events:=native_animation_tick(&unit.resource_script,0,unit.carried_gold>0 || unit.carried_wood>0)
				native_collision_status_checkpoint(unit,events.checkpoint)
				if unit.native_status_checkpoint_consumed {return true}
				if events.checkpoint {
					release_construction_worker(unit,true);unit.construction_target=-1
					native_worker_exit_orders(unit)
					break
				}
			}
		}
		return true
	}
	// Both new sites and repairs approach through order 14/state 4.
	unit.repair_target=unit.construction_target;unit.construction_target=-1
	return false
}

// 0050a230 searches the building perimeter before exposing the worker again.
// A failed search kills the trapped worker in the original routine.
release_construction_worker :: proc(unit: ^Unit,waiting_exit: bool=false) {
	if !unit.construction_inside {return}
	unit.construction_inside=false;unit.construction_waiting=false;unit.resource_script.active=false;unit.resource_clock=0
	if !native_unit_alive(unit) {return}
	if unit.construction_target<0 || unit.construction_target>=len(buildings) {return}
	b:=buildings[unit.construction_target]
	width,height:=b.footprint,building_height(b)
	// Order 13 uses the fixed Town Hall/castle exit footprint in 004e9280;
	// active-builder completion uses the actual building in 0050acc0.
	if waiting_exit && b.kind!=48 && b.kind!=49 {width,height=3,3}
	point,ok:=native_spawn_location(int(b.x),int(b.y),width,height,worker_exit_reference(unit^))
	if !ok {
		// 0050a230 calls 00509d10 without clearing containment bit 8 or
		// the primary site pointer. Keep the death hidden and retain the
		// site through Odin's separate death/target representation.
		unit.health=0;unit.death_hidden=true;unit.building_target=unit.construction_target
		begin_native_unit_death(unit);return
	}
	unit.x,unit.y=point.x,point.y
	unit.target_x,unit.target_y=point.x,point.y;unit.next_x,unit.next_y=point.x,point.y
	set_unit_ground_from_position(unit)
	unit.native_ground_detached=false
	navigation_occupancy[unit_ground_cell(unit^)]+=1
	native_unit_grid_register(unit)
}

// FUN_0050acc0 calls FUN_004e8130 after every ten-tick construction increment.
// The callback always consumes one CRT draw, then uses the entity's current
// VCM-derived +0x100 flag, viewport, and 769/32768 chance. FUN_0050a080
// clears +0x100 when any footprint cell is explored; the native-created
// building trace confirms the work cue plays in that state and is culled when
// the flag is reasserted.
native_construction_work_sound :: proc(building: ^Building) {
	if native_sound_rand15()>=0x301 || audio_mixer==nil {return}
	if !audio_position_visible(building.x,building.y) || native_audio_building_suppressed(building) {return}
	play_sound(sfx_build)
}

// 0050acc0 uses 004e8e60 then 0050a230 for its first contained worker. This is not the
// normal order-13 callback: eligible site types bank the worker's 100-unit
// cargo directly, and the worker becomes idle without depot/memory routing.
native_construction_completion_exit :: proc(unit: ^Unit,b: Building) {
	if b.kind==40 || b.kind==41 || b.kind==48 || b.kind==49 {
		if unit.carried_gold>0 {
			native_record_worker_delivery(unit^,unit.carried_gold,unit.carried_wood)
			if !network_active && friendly(unit.team) {player_gold+=100} else {team_gold[unit.team]+=100}
			unit.carried_gold=0
			unit.native_worker_return={}
		} else if unit.carried_wood>0 {
			native_record_worker_delivery(unit^,unit.carried_gold,unit.carried_wood)
			if !network_active && friendly(unit.team) {player_wood+=100} else {team_wood[unit.team]+=100}
			unit.carried_wood=0
			unit.native_worker_return={}
		}
	}
	release_construction_worker(unit)
	unit.construction_target=-1
	if native_unit_alive(unit) {native_enter_movement_idle(unit)}
}

update_construction_sites :: proc() {
	for &b,index in buildings {
		if !b.constructing {continue}
		b.builder=-1
		for unit,worker_index in units {
			if native_unit_alive(unit) && unit.construction_inside && !unit.construction_waiting && unit.construction_target==index {b.builder=worker_index;break}
		}
		if b.health<=0 {
			// 00509d10 recursively kills contained workers on destruction.
			// 00509fc0 cancellation releases them before destroying the site.
			for &unit in units {if unit.construction_target==index {
				if unit.construction_inside {unit.health=0;unit.death_hidden=true;begin_native_unit_death(&unit)}
				stop_unit(&unit)
			}}
			continue
		}
		if b.builder<0 {continue}
		completion_worker:=b.builder
		limit:=int(ORIGINAL_BUILD_TICKS[b.kind])
		previous_progress:=b.build_progress
		completed:=native_construction_tick(&b.build_wait,&b.build_progress,limit)
		if b.build_progress!=previous_progress {native_construction_work_sound(&b)}
		b.build_remaining=f32(max(0,(limit+1-b.build_progress)*10-(10-b.build_wait)))*ANIMATION_TICK
		if completed {
			b.constructing=false
			native_score_register_building(&b)
			b.native_ai_idle=native_animation_begin(b.kind,2);b.native_ai_clock=0
			register_native_depot(b)
			// 0050acc0 releases the first contained worker in native slot order
			// through 004e8e60 (including Hall cargo) and 0050a230, then stops.
			for worker_index in native_unit_slot_order() {
				unit:=&units[worker_index]
				if native_unit_alive(unit) && unit.construction_target==index && unit.construction_inside {
					native_construction_completion_exit(unit,b)
					break
				}
			}
			b.builder=-1
			if server_worker_mode {server_record_player_sound(16,b.team,b.x,b.y)} else if b.team==0 {
				if completion_worker>=0 && completion_worker<len(units) {
					native_scenario_message(16,&units[completion_worker])
				} else {native_scenario_message(16)}
			}
		} else {
			progress:=min(255,b.build_progress*255/max(1,limit))
			b.native_ai_idle.frame=0 if progress<85 else 1 if progress<170 else 2
		}
	}
}
