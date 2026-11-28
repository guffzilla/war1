package warcraft1

// 007084d8/007084da, the per-kind footprint consumed by 004de5f0.
// Mobile kinds use one cell; these structure footprints come from the
// installed executable's initialized data table.
NATIVE_SPAWN_FOOTPRINT_WIDTH :: [51]u8{
	1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,
	2,2,3,3,3,3,2,2,3,3,3,3,3,3,2,2,4,4,3,
}
NATIVE_SPAWN_FOOTPRINT_HEIGHT :: [51]u8{
	1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,
	2,2,3,3,3,3,2,2,3,3,3,3,3,2,2,2,4,4,3,
}

// FUN_005095a0 initializes a random facing for ordinary unit kinds, then
// consumes one more gameplay RNG value for the entity's initial +3 timer.
// Summoned kinds in 00708288 skip the facing draw in normal gameplay.
// Store the additional wait ticks; the first script begins with wait one.
native_spawn_rng :: proc(unit: ^Unit) {
	if unit.kind>=0 && unit.kind<32 && ORIGINAL_DECAY_TICKS[unit.kind]==0 {
		unit.direction=u8(native_game_rand15()&7)
	}
	native_ai_spawn_strategy(unit)
	unit.native_startup_delay=u8(native_game_rand15()&7)
}

native_startup_wait :: proc(delay: ^u8,clock: ^f32,dt: f32) -> bool {
	if delay^==0 {return false}
	clock^+=dt
	for clock^>=ANIMATION_TICK-0.00001 && delay^>0 {
		clock^=max(0,clock^-ANIMATION_TICK);delay^-=1
	}
	if delay^==0 {clock^=0}
	return true
}

// FUN_00509970, tables 0070f718/0070f720/0070fca8/0070fcb0
// and 0070fe08. Reference coordinates select the starting corner and edge.
native_spawn_location :: proc(x,y,width,height: int,reference: [2]int={-1,-1}) -> (point: [2]f32, ok: bool) {
	goal:=reference;if goal.x<0 || goal.y<0 {goal={x,y}}
	right,bottom:=x<goal.x,y<goal.y
	px,py:=x-1,y-1
	if right {px=x+width};if bottom {py=y+height}
	directions:=[4]int{0,1,3,2}
	corner:=0;if right {corner+=1};if bottom {corner+=2}
	first:=directions[corner]
	w,h:=width,height
	dx:=[4]int{1,0,-1,0};dy:=[4]int{0,1,0,-1}
	expand_x:=[4]int{1,-1,-1,1};expand_y:=[4]int{1,-1,1,1}
	for w<12 {
		w+=2;h+=2
		for edge in 0..<4 {
			direction:=(first+edge)&3
			length:=w;if direction&1!=0 {length=h}
			for step in 0..<length {
				if spawn_cell_open(px,py) {return {f32(px),f32(py)},true}
				px+=dx[direction];py+=dy[direction]
			}
			px-=dx[direction];py-=dy[direction]
		}
		px-=expand_x[first];py-=expand_y[first]
	}
	return {},false
}

spawn_cell_open :: proc(x,y: int) -> bool {
	// 00509970 delegates candidate acceptance to 004de7e0(cell, 0x3cc).
	// The mask includes native unit/structure occupancy bits in terrain_flags.
	return x>=0 && y>=0 && x<MAP_W && y<MAP_H && terrain_flags[y*MAP_W+x]&0x3cc==0
}

// FUN_004de5f0 validates a spawn's native footprint against terrain bits.
// Occupancy is tested through the native terrain bits. Pointer ownership
// and pending movement targets are not separate rejection conditions.
native_spawn_terrain_valid :: proc(x,y,kind: int) -> bool {
	footprint_width,footprint_height:=NATIVE_SPAWN_FOOTPRINT_WIDTH,NATIVE_SPAWN_FOOTPRINT_HEIGHT
	if kind<0 || kind>=len(footprint_width) {return false}
	width,height:=int(footprint_width[kind]),int(footprint_height[kind])
	if x<0 || y<0 || x+width>MAP_W || y+height>MAP_H {return false}
	blocked:u16=0x3cc
	if kind<=31 {blocked|=0x10}
	for y_offset in 0..<height {
		for x_offset in 0..<width {
			if terrain_flags[(y+y_offset)*MAP_W+x+x_offset]&blocked!=0 {return false}
		}
	}
	return true
}

// 005095a0 searches a shared 200-entry entity pool. Mines and corpses
// consume entries alongside troops and buildings. Indices in the rebuild
// remain stable after release; released entries do not count toward capacity.
entity_slot_available :: proc() -> bool {
	return native_allocate_entity_slot()!=0
}

// 007074c8: nonzero entries become type-51 corpses in FUN_004df6f0.
// The value selects the human/orc corpse animation, rather than faction.
ORIGINAL_CORPSE_STATES := [32]u8{1,2,1,2,0,0,1,2,1,2,1,2,1,2,2,1,1,2,2,0,0,0,0,0,0,1,0,0,0,0,0,0}

// Native liveness is a status test, not an HP test. Decay and daemon healing
// can leave a zero-HP summon active until a later decay visit or incoming hit.
native_unit_alive :: proc(unit: $T) -> bool {
	#assert(T == Unit || T == ^Unit)
	return unit.health>0 || unit.native_zero_health_active && unit.death_phase==0
}

unit_has_raisable_corpse :: proc(unit: Unit) -> bool {
	return unit.kind>=0 && unit.kind<len(ORIGINAL_CORPSE_STATES) && ORIGINAL_CORPSE_STATES[unit.kind]!=0
}

// FUN_004f50f0 -> 0050ac80 -> 004ebb80 reveals through the native 5x5 stencil.
reveal_vision :: proc(x,y: int,team: u8) {
	// 0050ac80 always accepts owner 0; owner 1 requires the network gate.
	if team!=0 && (!network_active || (!net_session_active && team!=1) || int(team)>=native_playable_owners()) {return}
	native_reveal_source(team,0,{x,y},true,team==local_player_team)
}

// FUN_004dd110: non-damaging stage-5 effect, removed at its checkpoint.
spawn_spell_sparkle :: proc(x,y: int, team: u8) {
	spawn_spell_sparkle_pixels(x*16+8,y*16+8,team)
}

// 004dd0c0 anchors entity-bound effects to the sprite's current pixels and
// the inclusive kind extents at 007085b8, with a four-pixel vertical offset.
spawn_unit_spell_sparkle :: proc(unit: Unit) {
	if unit.kind<0 || unit.kind>=len(NATIVE_CLICK_EXTENT_X) {return}
	widths,heights:=NATIVE_CLICK_EXTENT_X,NATIVE_CLICK_EXTENT_Y
	x:=int(unit.x*16)+int(widths[unit.kind])/2
	y:=int(unit.y*16)+int(heights[unit.kind])/2-4
	spawn_spell_sparkle_pixels(x,y,unit.team)
}

spawn_spell_sparkle_pixels :: proc(x,y: int,team: u8) {
	// FUN_004dd110 calls FUN_004e85e0 only after allocating the kind-8
	// sparkle. That callback checks this tile against the viewport, then
	// routes event 43 (slime.wav) through FUN_004f3ed0.
	if !projectile_slot_available() {return}
	launch_projectile(Projectile{x=f32(x)/16,y=f32(y)/16,target_x=f32(x)/16,target_y=f32(y)/16,team=team,source=-1,target=-1,building=-1,wall=-1,kind=8,active=true,effect=true,effect_animation=native_projectile_animation(8,0)})
	if audio_position_visible(f32(x/16),f32(y/16)) {native_scenario_message(43)}
}

// FUN_004df6f0 runs once at the dying script's checkpoint, then again
// when the type-51 corpse script reaches its final checkpoint.
begin_native_unit_death :: proc(unit: ^Unit) {
	if unit.health>0 || unit.death_phase!=0 {return}
	frame:=native_unit_animation_state(unit^).frame
	// 00509d10 retains status bit 8 and +0x58 through death. Capture
	// containment before stop_unit releases the live worker job.
	if unit_is_contained(unit^) {
		unit.death_hidden=true
		if unit.construction_inside {unit.building_target=unit.construction_target
		} else if unit.resource_deposit {unit.building_target=unit.resource_target}
	}
	unit.native_zero_health_active=false
	unit.death_phase=1;unit.native_startup_delay=0;unit.native_startup_clock=0
	// 00509d10 invokes 004deb10 at death start, before corpse animation.
	// Later cleanup calls are idempotent through native_score_registered.
	native_score_remove_unit(unit)
	if unit_occupies_ground(unit^) {
		native_unit_grid_clear(unit)
		cell:=unit_ground_cell(unit^);remaining:=0
		for other in units {if native_unit_alive(other) && unit_occupies_ground(other) && unit_ground_cell(other)==cell {remaining+=1}}
		navigation_occupancy[cell]=remaining
	}
	for owner,cell in navigation_reservations {if owner>=0 && owner<len(units) && &units[owner]==unit {navigation_reservations[cell]=-1}}
	native_ai_release_route(unit)
	if unit.kind==17 && int(unit.team)<native_owner_count() {native_ai_focus.attack_timer=1;native_ai_focus.quotas[unit.team]=0xffff}
	// 00509d10 retains the dying entity's primary pointer; its animation
	// and death status prevent further action without erasing that record.
	primary,structure,mine:=unit.order_target,unit.building_target,unit.mine_index
	stop_unit(unit);unit.selected=false;unit.native_selection_order=0
	unit.order_target,unit.building_target,unit.mine_index=primary,structure,mine
	unit.native_callback_order,unit.native_callback_suborder=1,31
	death_event:=native_unit_death_sound_event(unit.kind)
	if death_event!=0 {
		native_scenario_message(death_event,unit)
	}
	unit.death_script=native_animation_begin(unit.kind,1,frame)
	unit.death_script_clock=0
	if unit.kind==16 || unit.kind==15 && unit.team==native_neutral_owner() {
		unit.death_phase=3;unit.native_release_pending=true
		unit.native_callback_order=0
		unit.death_script=native_animation_begin(unit.kind,0)
	}
}

advance_unit_death :: proc(unit: ^Unit, dt: f32) {
	unit.death_clock+=dt
	if unit.native_ai_reserved {
		unit.native_ai_reserve_clock+=dt
		for unit.native_ai_reserve_clock>=ANIMATION_TICK-0.00001 {
			unit.native_ai_reserve_clock=max(0,unit.native_ai_reserve_clock-ANIMATION_TICK)
			if unit.native_ai_reserve_timer>0 {unit.native_ai_reserve_timer-=1}
		}
		return
	}
	if unit.death_phase==3 && !unit.native_release_pending {return}
	if unit.death_phase==0 {begin_native_unit_death(unit)}
	unit.death_script_clock+=dt
	for unit.death_script_clock>=ANIMATION_TICK-0.00001 && (unit.death_phase<3 || unit.native_release_pending) {
		unit.death_script_clock=max(0,unit.death_script_clock-ANIMATION_TICK)
		events:=native_animation_tick(&unit.death_script,0,false)
		if !events.checkpoint {continue}
		if unit.death_phase==1 {native_score_remove_unit(unit)}
		if unit.native_release_pending {
			// The PE record is kind 51 here; Odin retains the original kind
			// for corpse art and has already advanced to release phase 3.
			// Deregister that neutral corpse without counting a second loss.
			if unit.death_phase==2 || unit.team==native_neutral_owner() && unit_has_raisable_corpse(unit^) {native_score_remove_corpse(unit)
			} else {native_score_remove_unit(unit)}
			unit.native_release_pending=false;unit.death_script.active=false;unit.death_script_clock=0
			if native_player_control(unit.team)==1 && unit.native_ai_rebuild {
				unit.native_ai_reserved=true;unit.native_ai_reserve_timer=u16(unit.mana);unit.native_ai_reserve_clock=0
			} else {unit.team=native_neutral_owner()}
			break
		}
		if unit.death_phase==1 && unit_has_raisable_corpse(unit^) {
			unit.death_phase=2
			// 004df6f0 changes the native corpse owner to neutral before release.
			unit.team=native_neutral_owner()
			native_score_register_corpse(unit)
			unit.death_script=native_animation_begin(51,int(ORIGINAL_CORPSE_STATES[unit.kind]))
		} else {
			kind:=51 if unit.death_phase==2 else unit.kind
			unit.death_phase=3;unit.native_release_pending=true
			unit.native_callback_order=0
			unit.death_script=native_animation_begin(kind,0,unit.death_script.frame)
		}
		// Native traversal dispatches only one entity callback per visit.
		break
	}
}

// 00506040's runtime initialization, before the initial script-delay RNG draw.
native_ai_spawn_strategy :: proc(unit: ^Unit) {
 if native_player_control(unit.team)!=1 || unit.kind>=32 || is_worker(unit^) {return}
 if unit.kind==4 || unit.kind==5 {
  if native_ai_catapult_route_enabled() {native_ai_choose_route(unit,int(native_game_rand15()))}
  return
 }
 if unit.kind>=19 {unit.native_ai_flags=4;return}
 if current_scenario.objective_flags&1!=0 {unit.native_ai_flags=8;return}
 // 00506040 biases matching requests after a structure loss. The branch
 // uses the priority value on entry, then refreshes it for the next spawn.
 priority:=native_ai_focus.replacement_priority[unit.team]
 if priority {
  native_ai_focus.replacement_priority[unit.team]=false
  for request in units {if request.native_ai_reserved && request.team==unit.team {native_ai_focus.replacement_priority[unit.team]=true;break}}
 }
 draw:=native_game_rand15()
 if (priority && draw&3==0) || (!priority && draw&3!=0) {
  native_ai_choose_route(unit,int(native_game_rand15()));return
 }
 for index in native_unit_slot_order() {
  request:=&units[index]
  if !request.native_ai_reserved || request.team!=unit.team || request.kind!=unit.kind {continue}
  unit.native_ai_anchor=request.native_ai_anchor
  request.native_ai_reserved=false
  unit.native_ai_rebuild=true
  return
 }
 native_ai_choose_route(unit,int(native_game_rand15()))
}
