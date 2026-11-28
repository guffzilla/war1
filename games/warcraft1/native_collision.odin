package warcraft1

// DAT_00708830 is the original five-by-five relation table used by
// 004ee410. The row is the blocked unit's team; the column is the occupant.
NATIVE_COLLISION_RELATIONS := [25]u8{
	0,1,1,1,0,
	1,0,0,0,0,
	1,0,0,0,0,
	1,0,0,0,0,
	0,0,0,0,0,
}

// DAT_00708824 chooses the opposing wall ownership bits checked by
// 004ee410: humans collide specially with the other side's bit eight;
// computer players 1..3 use bit four.
NATIVE_ENEMY_WALL_MASKS := [5]u16{8,4,4,4,0}

native_collision_wall_mask :: proc(team: u8) -> u16 {
	if team>=len(NATIVE_ENEMY_WALL_MASKS) {return 0}
	return NATIVE_ENEMY_WALL_MASKS[team]
}

native_collision_enemy_wall :: proc(team: u8,cell: int) -> bool {
	if net_session_active && net_lobby.match_started {return net_enemy_wall(team,cell)}
	return cell>=0 && cell<MAP_W*MAP_H && terrain_flags[cell]&native_collision_wall_mask(team)!=0
}

NATIVE_WORKER_TARGET_PENDING :: u16(0x0800)
NATIVE_WORKER_TARGET_ACTIVE  :: u16(0x1000)
NATIVE_WORKER_TARGET_MASK    :: NATIVE_WORKER_TARGET_PENDING | NATIVE_WORKER_TARGET_ACTIVE

native_worker_target_mode_active :: proc() -> bool {
	// FUN_004ec370 is only entered by the native targeted-spell and
	// placement cursor paths. Ordinary move/attack/harvest/repair commands use
	// their per-unit order callbacks and must not suspend worker animation.
	return build_mode!="" || spell_mode!=""
}

// Native 004ee670 starts click-to-target commands and 00507180 starts the
// placement cursor; both call FUN_004ec370 for the selected worker list.
// 004ee5d0/004ee910 and 00507110 release those modes through 004ec3c0.
native_sync_worker_target_mode :: proc() {
	active:=native_worker_target_mode_active()
	if active==native_worker_target_mode_latched {
		if active {native_arm_newly_selected_workers()}
		return
	}
	for &unit in units {
		if !unit.selected || (unit.kind!=2 && unit.kind!=3) || unit.native_status_flags&0x207!=0 {continue}
		if active {native_collision_enter_worker_target_mode(&unit)
		} else {native_collision_leave_worker_target_mode(&unit)}
	}
	native_worker_target_mode_latched=active
}

native_collision_enter_worker_target_mode :: proc(unit: ^Unit) {
	if unit.native_status_flags&0x207!=0 {return}
	if unit.native_status_flags&NATIVE_WORKER_TARGET_ACTIVE==0 {unit.native_status_flags|=NATIVE_WORKER_TARGET_PENDING
	} else {unit.native_status_flags&=~NATIVE_WORKER_TARGET_PENDING}
}

native_collision_leave_worker_target_mode :: proc(unit: ^Unit) {
	if unit.native_status_flags&0x207!=0 {return}
	if unit.native_status_flags&NATIVE_WORKER_TARGET_ACTIVE!=0 {unit.native_status_flags|=NATIVE_WORKER_TARGET_PENDING
	} else {unit.native_status_flags&=~NATIVE_WORKER_TARGET_MASK}
}

native_arm_newly_selected_workers :: proc() {
	for &unit in units {
		if !unit.selected || (unit.kind!=2 && unit.kind!=3) || unit.native_status_flags&0x207!=0 {continue}
		if unit.native_status_flags&NATIVE_WORKER_TARGET_MASK==0 {native_collision_enter_worker_target_mode(&unit)}
	}
}

// 0050a2f0 promotes the pending bit only when the unit animation reaches its
// opcode-zero checkpoint. The caller skips the rest of that unit's update.
native_collision_status_checkpoint :: proc(unit: ^Unit,checkpoint: bool) {
	if checkpoint && unit.native_status_flags&NATIVE_WORKER_TARGET_PENDING!=0 && unit.native_status_flags&NATIVE_WORKER_TARGET_ACTIVE==0 {
		unit.native_status_flags&=~NATIVE_WORKER_TARGET_PENDING
		unit.native_status_flags|=NATIVE_WORKER_TARGET_ACTIVE
		unit.native_status_checkpoint_consumed=true
	}
}

// An active target cursor suspends normal unit callbacks. A release marker
// clears both bits and lets this slot continue into its ordinary callback.
native_collision_status_update :: proc(unit: ^Unit) -> bool {
	if unit.native_status_flags&NATIVE_WORKER_TARGET_ACTIVE==0 {return false}
	if unit.native_status_flags&NATIVE_WORKER_TARGET_PENDING!=0 {
		unit.native_status_flags&=~NATIVE_WORKER_TARGET_MASK
		return false
	}
	return true
}

native_collision_consume_checkpoint :: proc(unit: ^Unit) -> bool {
	if !unit.native_status_checkpoint_consumed {return false}
	unit.native_status_checkpoint_consumed=false
	return true
}

native_collision_worker_targeting :: proc(unit: Unit) -> bool {
	return (unit.kind==2 || unit.kind==3) && unit.native_status_flags&NATIVE_WORKER_TARGET_ACTIVE!=0
}

// FUN_004ee3c0's occupant predicate. Its 0x207 status mask, callback order,
// retry nibble, and 0x1000 status bit are checked directly against the native
// fields; dead and detached records do not enter the ground occupancy grid.
native_path_occupant_passable :: proc(unit: Unit) -> bool {
	if unit.native_status_flags&0x207!=0 {return unit.kind>=0 && unit.kind<32}
	if unit.native_callback_order!=3 && unit.native_callback_order!=12 {return false}
	if unit.native_collision_failures!=0 {return false}
	return unit.native_status_flags&0x1000==0
}

// 004edf70 uses DAT_00708688[kind] as an axis-aligned arrival radius for
// movement suborder seven when the destination contains either wall bit.
native_wall_approach_reached :: proc(unit: Unit) -> bool {
	if !unit.move_order || unit.native_callback_suborder!=7 || unit.kind<0 || unit.kind>=len(ORIGINAL_RANGE) {return false}
	cell:=navigation_cell(unit.target_x,unit.target_y)
	if terrain_flags[cell]&0xc==0 {return false}
	point:=unit_ground_point(unit)
	x,y:=cell%MAP_W,cell/MAP_W
	range:=int(ORIGINAL_RANGE[unit.kind])
	return abs(point.x-x)<=range && abs(point.y-y)<=range
}

// FUN_00508be0 invalidates the native path by moving its cursor to 0x14.
native_invalidate_path :: proc(unit: ^Unit) {
	unit.native_path_valid=false
	unit.native_path_cursor=20
}

// +0x3c is the secondary hostile target set by 004db860 when a unit is hit.
// Entity IDs are used here because Odin's unit slice can move when units spawn.
native_secondary_target_index :: proc(id: u32) -> int {
	if id==0 {return -1}
	for unit,index in units {
		if unit.entity_id==id && native_unit_alive(unit) && unit.invisible_seconds<=0 && !unit_is_contained(unit) {return index}
	}
	return -1
}

native_secondary_target_exists :: proc(id: u32) -> bool {
	if id==0 {return false}
	for unit in units {if unit.entity_id==id && native_unit_alive(unit) && !unit.native_ai_reserved {return true}}
	return false
}

native_register_aggressor :: proc(target_index,attacker_index: int) {
	if target_index<0 || target_index>=len(units) || attacker_index<0 || attacker_index>=len(units) || target_index==attacker_index {return}
	target:=&units[target_index];attacker:=units[attacker_index]
	if !native_unit_alive(target) || target.native_ai_reserved || int(target.team)>=native_owner_count() || int(attacker.team)>=native_owner_count() {return}
	// 004db860 reads the victim's relation row and checks only the victim
	// and existing aggressor against 0x207. A lingering effect can therefore
	// record its dead caster as aggressor until the next target callback.
	if native_team_relation(target.team,attacker.team)==0 {return}
	if !native_secondary_target_exists(target.native_secondary_target_id) {target.native_secondary_target_id=attacker.entity_id}
}

// 004daf60/004db550 take the direct 004ec490 -> order 3/suborder 6
// branch for computer-controlled ordinary unit classes. Workers, classes
// 16..18, structures and neutral teams have distinct native paths.
native_secondary_computer_attack_target :: proc(unit: Unit) -> int {
	if native_player_control(unit.team)!=1 || unit.kind<0 || unit.kind>31 || unit.kind==2 || unit.kind==3 || unit.kind>=16 && unit.kind<=18 {return -1}
	return native_secondary_target_index(unit.native_secondary_target_id)
}

native_secondary_human_attack_class :: proc(kind: int) -> bool {
	return kind>=0 && kind<32 && kind!=2 && kind!=3 && (kind<16 || kind>18)
}

// 004ec540 chooses (3,8) for noncasters with a secondary target and range below two;
// other human-controlled unit classes take (8,31). The recreation currently
// represents both as the same target-follow/attack behavior.
native_human_secondary_callback :: proc(kind: int) -> (order,suborder: u8) {
	if (kind<10 || kind>14) && kind>=0 && kind<len(ORIGINAL_RANGE) && ORIGINAL_RANGE[kind]<2 {return 3,8}
	return 8,31
}

// 004daf60/004db550's human-control branch uses 004ec540 for the unit
// attacked and fans the same hostile target out to idle nonworker units in
// the surrounding 3x3 cells when the relation table marks it hostile.
native_human_secondary_target :: proc(unit_index: int) -> int {
	if unit_index<0 || unit_index>=len(units) {return -1}
	unit:=units[unit_index]
	if native_player_control(unit.team)!=0 || !native_secondary_human_attack_class(unit.kind) {return -1}
	target:=native_secondary_target_index(unit.native_secondary_target_id)
	if target<0 || target==unit.order_target {return -1}
	return target
}

// Idle-script gating only; 00506970 can replace these jobs when called
// after a resource-site exit or in response to a secondary aggressor.
native_computer_worker_has_task :: proc(unit: Unit) -> bool {
	return unit.move_order || unit.gathering || unit.mining || unit.repair_target>=0 || unit.repair_script.active || unit.construction_target>=0 || unit.resource_inside || unit.entry.phase!=0
}

// 005055e0 searches the expanding per-team rectangle seeded by 00506040.
// 00507d70's table-backed eligibility is shared with human forest harvesting.
native_computer_worker_find_forest :: proc(team: u8) -> int {
	if int(team)>=native_owner_count() {return -1}
	start:=native_ai_tree_search_start[team];end:=native_ai_tree_search_end[team]
	if start[0]<0 || start[1]<0 || end[0]<start[0] || end[1]<start[1] {return -1}
	dx:=[4]int{1,0,-1,0};dy:=[4]int{0,1,0,-1}
	for {
		x,y:=start[0],start[1]
		for edge in 0..<4 {
			steps:=end[0]-start[0] if edge%2==0 else end[1]-start[1]
			for _ in 0..=steps {
				if native_inside({x,y}) && native_tree_harvestable(y*MAP_W+x) {return y*MAP_W+x}
				x+=dx[edge];y+=dy[edge]
			}
			x-=dx[edge];y-=dy[edge]
		}
		start[0]=max(0,start[0]-1);start[1]=max(0,start[1]-1)
		end[0]=min(MAP_W-1,end[0]+1);end[1]=min(MAP_H-1,end[1]+1)
		native_ai_tree_search_start[team]=start
		native_ai_tree_search_end[team]=end
		if start[0]==0 && start[1]==0 && end[0]==MAP_W-1 && end[1]==MAP_H-1 {break}
	}
	native_ai_tree_search_start[team]={-1,-1}
	return -1
}

native_computer_worker_assign_forest :: proc(unit: ^Unit) -> bool {
	if unit==nil || unit.kind!=2 && unit.kind!=3 {return false}
	cell:=native_computer_worker_find_forest(unit.team)
	if cell<0 {return false}
	native_set_worker_harvest(unit,cell,-1)
	return true
}

// 00505de0 fallback: if an idle worker occupies the team's 3x3 base anchor,
// choose one of 25 RNG directions and issue order 3/suborder 6 four cells out.
native_computer_worker_base_fallback :: proc(unit: ^Unit) -> bool {
	if unit==nil || int(unit.team)>=native_owner_count() || native_depot_ids[unit.team]!=0 {return false}
	anchor:=native_ai_base_anchor[unit.team]
	point:=unit_ground_point(unit^)
	if anchor[0]==0 && anchor[1]==0 || anchor[0]>point.x || anchor[1]>point.y || point.x>=anchor[0]+3 || point.y>=anchor[1]+3 {return false}
	// DAT_0070914c / DAT_00709154 are the eight signed compass offsets.
	dx:=[8]int{0,1,1,1,0,-1,-1,-1};dy:=[8]int{-1,-1,0,1,1,1,0,-1}
	draw:=native_game_rand15()
	direction:=draw&7
	x:=clamp(dx[direction]*4+anchor[0]+1,0,MAP_W-1)
	y:=clamp(dy[direction]*4+anchor[1]+1,0,MAP_H-1)
	stop_unit(unit,true)
	unit.target_x,unit.target_y=f32(x),f32(y);unit.move_order=true
	unit.native_callback_order,unit.native_callback_suborder=3,6
	return true
}

native_human_secondary_alert_allies :: proc(unit_index,target_index: int) {
	if unit_index<0 || unit_index>=len(units) || target_index<0 || target_index>=len(units) {return}
	victim:=units[unit_index];target:=units[target_index]
	if int(victim.team)>=native_owner_count() || int(target.team)>=native_owner_count() || native_team_relation(victim.team,target.team)==0 {return}
	origin:=unit_ground_point(victim)
	for &ally,ally_index in units {
		if ally_index==unit_index || !native_unit_alive(ally) || !unit_occupies_ground(ally) || ally.kind==2 || ally.kind==3 || ally.kind>=32 && ally.kind<=50 {continue}
		if native_team_relation(victim.team,ally.team)!=0 {continue}
		point:=unit_ground_point(ally)
		if abs(point.x-origin.x)>1 || abs(point.y-origin.y)>1 {continue}
		if ally.order_target>=0 || ally.building_target>=0 || ally.wall_target>=0 || ally.move_order || ally.mining || ally.gathering || ally.repair_target>=0 || ally.construction_target>=0 || ally.order_transition.active {continue}
		if ally.native_secondary_target_id!=0 || ally.native_callback_order!=2 || ally.native_callback_suborder!=31 {continue}
		// 004db1c9 queues 0050a630 for each eligible idle ally. Its target
		// changes now, but the idle script/order lasts until its checkpoint.
		stop_unit(&ally,true)
		ally.order_target=target_index
		ally.native_secondary_target_id=target.entity_id
		ally.target_x,ally.target_y=f32(unit_ground_point(target).x),f32(unit_ground_point(target).y)
		ally.native_callback_order,ally.native_callback_suborder=native_human_secondary_callback(ally.kind)
	}
}

// 004e8690 sets +0x18 to 4000 on every active unit in the clipped 11x11
// neighborhood. 0050a2f0 decrements that word once per native update.
native_secondary_scenario_alert :: proc(unit_index: int) {
	if unit_index<0 || unit_index>=len(units) {return}
	victim:=units[unit_index]
	if victim.team!=0 || victim.kind>=19 || victim.native_alert_seconds>0 {return}
	origin:=unit_ground_point(victim)
	for &nearby in units {
		if !native_unit_alive(nearby) || !native_inside(unit_ground_point(nearby)) {continue}
		point:=unit_ground_point(nearby)
		if abs(point.x-origin.x)<=5 && abs(point.y-origin.y)<=5 {nearby.native_alert_seconds=4000*ANIMATION_TICK}
	}
	// 004e8690 dispatches event 0x12 after arming the nearby-unit timers.
	// FUN_004e8690 passes a null source to FUN_004e83d0, so this alert is
	// global and is not culled by the victim's viewport or entity flags.
	native_scenario_message(18)
}

// FUN_004ee410 preserves a blocked mover's path for the native status-0x207
// case, or for a neutral-relation occupant on order 3 that has a valid step
// away and no retry/status-0x1000 marker of its own.
native_collision_should_yield :: proc(unit_index,cell: int) -> bool {
	if unit_index<0 || unit_index>=len(units) || cell<0 || cell>=MAP_W*MAP_H {return false}
	if !native_unit_grid_initialized {native_unit_grid_rebuild()}
	if !native_unit_grid_flags[cell] || native_occupancy_owner_kind[cell]!=NATIVE_OCCUPANT_UNIT {return false}
	other_index:=native_unit_grid_owner_index(native_unit_grid_owner[cell])
	if other_index<0 || other_index==unit_index {return false}
	unit:=units[unit_index]
	other:=units[other_index]
	// 004ee410 accepts this status case before checking team relation, order,
	// or the occupant's path. The native occupancy grid normally excludes
	// detached/dead records; retain the status-bit rule for callback boundaries.
	if other.native_status_flags&0x207!=0 {return true}
	if int(unit.team)>=native_owner_count() || int(other.team)>=native_owner_count() || native_team_relation(unit.team,other.team)!=0 {return false}
	// Attack pursuit also uses order 3, even with move_order false. The native
	// grid stores one pointer; later registrations replace earlier occupants.
	if other.native_callback_order!=3 || other.native_collision_failures!=0 {return false}
	if other.native_status_flags&0x1000!=0 {return false}
	if other.native_path_cursor<0 || other.native_path_cursor>=len(other.native_path) {return false}
	direction:=other.native_path[other.native_path_cursor]
	if direction>=8 {return false}
	next:=native_step_point({unit_ground_point(other).x,unit_ground_point(other).y},int(direction))
	return native_cell(next)!=unit_ground_cell(unit)
}

// 004ee410 restarts state 3 and overwrites its wait byte. The initial
// opcode-zero boundary occurs after this wait, before any walking pixels.
native_collision_begin_wait :: proc(unit: ^Unit,ticks: int) {
	unit.native_collision_script=native_animation_begin(unit.kind,3,unit.motion.frame)
	unit.native_collision_script.wait=ticks
	unit.native_collision_clock=0
	unit.motion.active=false;unit.motion_clock=0
	unit.path_wait=0
}

native_collision_wait :: proc(unit: ^Unit,dt: f32) -> (waiting,finished: bool) {
	if !unit.native_collision_script.active {return false,false}
	unit.native_collision_clock+=dt
	for unit.native_collision_clock>=ANIMATION_TICK-0.00001 {
		unit.native_collision_clock=max(0,unit.native_collision_clock-ANIMATION_TICK)
		events:=native_animation_tick(&unit.native_collision_script,0,unit.carried_gold>0 || unit.carried_wood>0)
		unit.motion.frame=unit.native_collision_script.frame
		native_collision_status_checkpoint(unit,events.checkpoint)
		if events.checkpoint {unit.native_status_flags&=0x3fff}
		if unit.native_status_checkpoint_consumed {unit.native_collision_script={};unit.native_collision_clock=0;return true,false}
		if events.checkpoint {
			// 004ee410 restarted the unit's state-3 animation with a wait byte.
			// Its opcode-zero callback returns to the ordinary movement handler;
			// continue that same script after dispatch instead of starting state 3
			// from its entry point a second time.
			unit.motion=unit.native_collision_script
			unit.motion_clock=unit.native_collision_clock
			unit.motion_checkpoint=true
			unit.native_collision_script={};unit.native_collision_clock=0
			return false,true
		}
	}
	return true,false
}

retain_collision_transition :: proc(unit: ^Unit) {
	if !native_unit_alive(unit) || unit.order_transition.active || !unit.native_collision_script.active {return}
	unit.order_transition=Native_Order_Transition{active=true,goal={unit.x,unit.y},script=unit.native_collision_script,clock=unit.native_collision_clock,direction=unit.direction}
}

native_collision_retry :: proc(index,cell: int) {
	unit:=&units[index]
	unit.native_collision_failures=(unit.native_collision_failures+1)&0x0f
	if (unit.kind<2 || unit.kind>3) && native_collision_enemy_wall(unit.team,cell) {
		// Wall redirection precedes the retry-limit check in 004ee410.
		// FUN_004ee410 checks +0x36 (attack cooldown) and +0x3c (secondary
		// target) before routing through 0050a630/004ec4f0. Invisibility is not
		// part of this branch, and the replacement callback does not Stop the
		// unit or clear its attack timer.
		if unit.attack_wait<=0 && unit.native_secondary_target_id==0 {
			native_set_wall_approach(unit,{cell%MAP_W,cell/MAP_W})
		}
		else {native_invalidate_path(unit)}
		native_collision_begin_wait(unit,1)
	} else {
		native_collision_begin_wait(unit,40)
		if unit.native_collision_failures==15 {
			// FUN_0050a600(unit, 2) runs after the retry nibble is cleared.
			// It changes only the callback fields/status bit under these guards;
			// stop_unit would also cancel work, targets, and animation state.
			unit.native_collision_failures=0
			if unit.native_status_flags&0x207==0 && unit.native_callback_order!=12 {
				unit.native_callback_suborder=31
				unit.native_callback_order=2
				unit.native_status_flags&=~u16(0x8000)
			}
			return
		}
		should_yield:=native_collision_should_yield(index,cell)
		if unit.native_collision_failures==0 && should_yield {
			// The wrapped retry nibble reaches FUN_004edf10. That routine is a
			// no-op for non-harvest movers, but the native callback still returns
			// without invalidating their path.
			native_forest_retarget(unit)
		} else if unit.native_collision_failures>=8 || !should_yield {
			native_invalidate_path(unit)
		}
	}
	if navigation_reservations[cell]==index {navigation_reservations[cell]=-1}
	// Retry 00508b10 at the next callback; the blocked direction has not
	// been consumed. Keep the current logical/visual position while waiting.
	unit.next_x,unit.next_y=unit.x,unit.y
}

// Lobby alliances replace the campaign relation matrix only during lobby matches.
native_team_relation :: proc(a,b: u8) -> u8 {
 if net_session_active && net_lobby.match_started {return 1 if a<NET_MAX_PLAYERS && b<NET_MAX_PLAYERS && !net_teams_allied(a,b) else 0}
 if a>=5 || b>=5 {return 0}
 return NATIVE_COLLISION_RELATIONS[int(a)*5+int(b)]
}
