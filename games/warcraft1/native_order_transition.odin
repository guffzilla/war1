package warcraft1

Native_Order_Transition :: struct {
	active: bool,
	goal: [2]f32,
	script: Native_Motion,
	clock: f32,
	direction: u8,
	attack, suppress_attack: bool,
	target, building, wall: int,
	aim: [2]f32,
	sound: u8,
	callback_order, callback_suborder: u8,
	spell: Native_AI_Spell,
	work: bool,
	worker_return_stop: bool,
	worker_mine_stop: bool,
}

Native_Spell_Checkpoint_Result :: enum {proceed, stop, reapproach}

// 004f2ee0 clears +0x3c and sets status 0x8000 after each accepted setter.
// 0050a2f0/005093a0 consume it when dispatching the pending order, replacing
// the new script's wait byte with one shared RNG draw in the range 1..8.
native_group_order_queued :: proc(unit: ^Unit) {
	unit.native_secondary_target_id=0;unit.native_group_delay=true
}

native_apply_group_delay :: proc(unit: ^Unit) {
	if !unit.native_group_delay {return}
	unit.native_group_delay=false
	wait:=1+(native_game_rand15()&7)
	if unit.native_ai_spell.script.active {unit.native_ai_spell.script.wait=wait
	} else if unit.attack_script.active {unit.attack_script.wait=wait
	} else if unit.repair_script.active {unit.repair_script.wait=wait
	} else if unit.harvest_script.active {unit.harvest_script.wait=wait
	} else if unit.native_worker_arrival.script.active {unit.native_worker_arrival.script.wait=wait
	} else if unit.native_idle_script.active {unit.native_idle_script.wait=wait
	} else {unit.motion.wait=wait}
}

// Pending orders retain repair/chopping/arrival animation until opcode zero. The
// traversal skips the old work callback once a pending order is present.
retain_work_transition :: proc(unit: ^Unit,replacement: bool) {
	if unit.order_transition.active {
		if unit.order_transition.work && replacement {unit.order_transition.suppress_attack=true;unit.order_transition.sound=0}
		return
	}
	if !native_unit_alive(unit) {return}
	script:=unit.repair_script;clock:=unit.repair_clock;sound:=u8(0)
	if !script.active {script=unit.harvest_script;clock=unit.harvest_clock;sound=unit.harvest_sound}
	if !script.active {script=unit.native_worker_arrival.script;clock=unit.native_worker_arrival.clock;sound=0}
	if !script.active {return}
	unit.order_transition=Native_Order_Transition{active=true,work=true,goal={unit.x,unit.y},script=script,clock=clock,direction=unit.direction,suppress_attack=replacement,sound=0 if replacement else sound,callback_order=unit.native_callback_order,callback_suborder=unit.native_callback_suborder,building=unit.repair_target}
}

// Spell opcode 9 goes through the same 004dab40 suppression gate as attacks.
// Stop preserves the pending effect; replacement suppresses it but retains
// the casting animation until its checkpoint.
retain_spell_transition :: proc(unit: ^Unit,replacement: bool) {
	if unit.order_transition.active {
		if unit.order_transition.spell.order!=0 && replacement {unit.order_transition.suppress_attack=true}
		return
	}
	spell:=unit.native_ai_spell
	if !native_unit_alive(unit) || spell.order==0 || !spell.script.active {return}
	unit.order_transition=Native_Order_Transition{
		active=true,goal={unit.x,unit.y},script=spell.script,clock=spell.clock,
		direction=unit.direction,suppress_attack=replacement,spell=spell,
		callback_order=unit.native_callback_order,callback_suborder=unit.native_callback_suborder,
	}
}

// Stop (0050a600) retains the current target until the checkpoint.
// Replacement orders (0050a630) set flag 0x4000 and clear the sound byte;
// 004dab40 therefore suppresses the old attack while its script finishes.
retain_attack_transition :: proc(unit: ^Unit, replacement: bool) {
	if unit.order_transition.active {
		if unit.order_transition.attack && replacement {unit.order_transition.suppress_attack=true;unit.order_transition.sound=0}
		return
	}
	if !native_unit_alive(unit) || !unit.attack_script.active {return}
	unit.order_transition=Native_Order_Transition{
		active=true,attack=true,suppress_attack=replacement,
		goal={unit.x,unit.y},script=unit.attack_script,clock=unit.attack_clock,direction=unit.direction,
		target=unit.order_target,building=unit.building_target,wall=unit.wall_target,aim={unit.target_x,unit.target_y},
		sound=0 if replacement else unit.attack_sound,
		callback_order=unit.native_callback_order,callback_suborder=unit.native_callback_suborder,
	}
}

// 0050a580/0050a600 set pending orders. 0050a2f0 applies them only
// after 004f3500 returns a checkpoint, preserving the current walking step.
retain_walking_transition :: proc(unit: ^Unit) {
	if !native_unit_alive(unit) {unit.order_transition={};return}
	if unit.order_transition.active {return}
	if !unit.motion.active || unit.entry.phase!=0 || unit_is_contained(unit^) {return}
	if unit.motion_checkpoint && abs(unit.x-unit.next_x)+abs(unit.y-unit.next_y)<0.02 {return}
	unit.order_transition=Native_Order_Transition{active=true,goal={unit.next_x,unit.next_y},script=unit.motion,clock=unit.motion_clock,direction=unit.direction,callback_order=3,callback_suborder=unit.native_callback_suborder}
}

update_order_transition :: proc(index: int,dt: f32) -> bool {
	unit:=&units[index]
	transition:=&unit.order_transition
	if !transition.active {return false}
	unit.direction=transition.direction
	upgrade:=mounted_level
	if network_active || !friendly(unit.team) {upgrade=int(current_scenario.upgrades[2][unit.team])}
	transition.clock+=dt
	for transition.clock>=ANIMATION_TICK-0.00001 {
		transition.clock=max(0,transition.clock-ANIMATION_TICK)
		events:=native_animation_tick(&transition.script,upgrade,unit.carried_gold>0 || unit.carried_wood>0)
		if transition.work && !transition.suppress_attack {
			if events.attacks>0 {unit.invisible_seconds=0}
			if events.sounds>0 {play_native_sound_id(transition.sound,unit);transition.sound=0}
		}
		if transition.spell.order!=0 && !transition.suppress_attack {
			for event in 0..<events.attacks {
				pending:=units[index].native_ai_spell
				units[index].native_ai_spell=units[index].order_transition.spell
				native_ai_spell_effect(index)
				units[index].order_transition.spell=units[index].native_ai_spell
				units[index].native_ai_spell=pending
			}
			// A retained summon can grow the array and invalidate both pointers.
			unit=&units[index];transition=&unit.order_transition
		}
		if transition.attack && !transition.suppress_attack {
			if events.attacks>0 {unit.invisible_seconds=0}
			if events.sounds>0 {play_native_sound_id(transition.sound,unit);transition.sound=0}
			attacker:=unit^
			attacker.order_target,attacker.building_target,attacker.wall_target=transition.target,transition.building,transition.wall
			attacker.target_x,attacker.target_y=transition.aim.x,transition.aim.y
			// A pending Stop preserves opcode-9 effects even if another actor
			// killed the retained primary; target validation follows at opcode 0.
			if attacker.order_target>=0 && attacker.order_target<len(units) {point:=unit_ground_point(units[attacker.order_target]);attacker.target_x,attacker.target_y=f32(point.x),f32(point.y)}
			source:=-1;for &candidate,index in units {if &candidate==unit {source=index;break}}
			for event in 0..<events.attacks {execute_unit_attack(&attacker,source)}
			unit.mana=attacker.mana
		}
		travel:=f32(events.pixels)/16
		unit.x+=clamp(transition.goal.x-unit.x,-travel,travel)
		unit.y+=clamp(transition.goal.y-unit.y,-travel,travel)
		native_collision_status_checkpoint(unit,events.checkpoint)
		if unit.native_status_checkpoint_consumed {return true}
		if !events.checkpoint || abs(unit.x-transition.goal.x)+abs(unit.y-transition.goal.y)>=0.02 {continue}
		cell:=navigation_cell(transition.goal.x,transition.goal.y)
		if navigation_reservations[cell]>=0 && &units[navigation_reservations[cell]]==unit {navigation_reservations[cell]=-1}
		unit.next_x,unit.next_y=unit.x,unit.y
		spell_checkpoint:=Native_Spell_Checkpoint_Result.proceed
		if transition.spell.order!=0 {spell_checkpoint=native_spell_transition_checkpoint(unit,transition.spell,transition.suppress_attack)}
		if spell_checkpoint==.reapproach {
			spell:=transition.spell
			if point,_,building,valid:=native_spell_checkpoint_target_point(spell.target_id);valid && (!building || spell.order==17) {
				spell.point=point;spell.script={};spell.clock=0;spell.finishing=false
				unit.native_ai_spell=spell
				unit.target_x,unit.target_y=f32(point.x),f32(point.y)
				unit.move_order=true;unit.motion.active=false;unit.motion_clock=0
				unit.native_callback_order,unit.native_callback_suborder=3,spell.order
				unit.order_transition={};unit.path_wait=0;native_invalidate_path(unit)
				break
			}
		}
		if spell_checkpoint==.stop {
			// 004f5440 calls 0050a5b0 when the spell callback reports
			// insufficient mana. That immediate Stop overrides a queued Move.
			stop_unit(unit)
			unit.order_transition={}
			native_enter_movement_idle(unit)
			break
		}
		// 0050a2f0 at 0050a3e5 skips the old order callback when +0x20
		// already holds a pending order. Animation effects above still run,
		// but the old attack must not turn, retarget or re-arm its sound here.
		if transition.attack {
			unit.attack_script.active=false;unit.attack_clock=0
			unit.attack_sound=transition.sound
		}
		// A Stop order has no remaining target; its final position is the
		// completed cell. Replacement orders retain their chosen destination.
		if transition.worker_return_stop {unit.building_target=-1}
		if transition.worker_mine_stop {unit.mining=false;unit.mine_index=-1}
		idle_after_transition:=!unit.move_order && !unit.mining && !unit.gathering && unit.order_target<0 && unit.building_target<0 && unit.wall_target<0 && unit.repair_target<0 && unit.construction_target<0 && unit.native_ai_spell.order==0 && !unit.wall_construction.counter.active
		if idle_after_transition {
			unit.target_x,unit.target_y=unit.x,unit.y
		}
		frame:=transition.script.frame
		unit.order_transition={};unit.path_wait=0
		unit.motion.frame=frame
		if unit.native_ai_spell.order!=0 {native_dispatch_spell_at_checkpoint(unit,frame)
		} else if idle_after_transition {native_enter_movement_idle(unit)
		} else if native_dispatch_worker_at_checkpoint(unit,frame) {
			// In-range group Harvest/Return has already consumed its suborder.
		} else if unit.native_callback_order==14 {
			unit.repair_script=native_animation_begin(unit.kind,4,frame);unit.repair_clock=0
		} else if unit.native_callback_order==6 || unit.native_callback_order==8 {
			unit.attack_script=native_animation_begin(unit.kind,4,frame);unit.attack_clock=0
		} else if unit.native_callback_order==3 {
			// The pending order initializes state 3 in this checkpoint visit.
			if !native_dispatch_repair_at_checkpoint(unit,frame) {
				unit.motion=native_animation_begin(unit.kind,3,frame);unit.motion_clock=0;unit.motion_checkpoint=false
			}
		}
		native_apply_group_delay(unit)
		break
	}
	return true
}

native_order_transition_valid :: proc(unit: Unit,unit_count,building_count: int) -> bool {
	t:=unit.order_transition
	if !(t.clock>=0 && t.clock<=ANIMATION_TICK) {return false}
	if !t.active {return !t.script.active}
	if t.worker_return_stop && (!is_worker(unit) || unit.building_target<0 || unit.building_target>=building_count || unit.move_order || unit.mining || unit.gathering) {return false}
	if t.worker_mine_stop && (!is_worker(unit) || t.worker_return_stop || !unit.mining || unit.mine_index<0 || unit.move_order || unit.gathering || unit.native_worker_return.active) {return false}
	if !native_unit_alive(unit) || unit_is_contained(unit) || unit.entry.phase!=0 || !t.script.active || t.direction>7 {return false}
	if t.attack {
		if t.target < -1 || t.target>=unit_count || t.building < -1 || t.building>=building_count || t.wall < -1 || t.wall>=MAP_W*MAP_H {return false}
		if t.callback_order!=0 && t.callback_order!=6 && t.callback_order!=7 && t.callback_order!=8 {return false}
		if t.callback_suborder>31 {return false}
		if t.goal.x!=unit.x || t.goal.y!=unit.y || !(t.aim.x>=0 && t.aim.x<f32(MAP_W) && t.aim.y>=0 && t.aim.y<f32(MAP_H)) {return false}
	}
	if t.spell.order!=0 {
		if t.attack || !native_ai_spell_order_valid(unit.kind,t.spell.order) || t.goal.x!=unit.x || t.goal.y!=unit.y || t.spell.point.x< -2 || t.spell.point.x>65 || t.spell.point.y< -2 || t.spell.point.y>65 {return false}
	}
	if t.work && (t.attack || t.spell.order!=0 || !is_worker(unit) || t.goal.x!=unit.x || t.goal.y!=unit.y) {return false}
	if t.work && t.callback_order==14 && (t.building< -1 || t.building>=building_count) {return false}
	if t.script.pc<0 || t.script.pc>=len(animation_script) || t.script.wait<0 || t.script.wait>255 || t.script.frame<0 || t.script.frame>255 {return false}
	return t.goal.x>=0 && t.goal.x<f32(MAP_W) && t.goal.y>=0 && t.goal.y<f32(MAP_H) && abs(t.goal.x-unit.x)<=1 && abs(t.goal.y-unit.y)<=1
}

// 004df8a0 still runs at the script checkpoint after Stop/replace is queued.
// Reproduce its aim-facing and affordability decisions from the held spell or
// the live downstream order; opcode effects run earlier in the retained script.
native_spell_transition_checkpoint :: proc(unit: ^Unit,spell: Native_AI_Spell,replacement: bool) -> Native_Spell_Checkpoint_Result {
	order:=int(spell.order)
	if order<17 || order>27 {return .proceed}
	point:=spell.point
	target_spell:=order==17 || order==19 || order==21
	faces:=order==18 || order==20 || order==26 || order==27
	if replacement {
		if unit.order_target>=0 && unit.order_target<len(units) {point=unit_ground_point(units[unit.order_target]);faces=true
		} else if unit.building_target>=0 && unit.building_target<len(buildings) {point={int(buildings[unit.building_target].x),int(buildings[unit.building_target].y)}
			faces=true
		} else if unit.wall_target>=0 {point={unit.wall_target%MAP_W,unit.wall_target/MAP_W};faces=true
		} else {
			// For targeted spells 00509430 returns through pending-order dispatch
			// when the replacement cleared +0x58, before the facing callback.
			if target_spell {return .proceed}
			point={int(unit.target_x),int(unit.target_y)}
		}
	} else if target_spell {
		target_point,target_kind,building,valid:=native_spell_checkpoint_target_point(spell.target_id)
		if !valid || (building && order!=17) {return .proceed}
		point=target_point
		if native_target_distance(unit_ground_point(unit^),point,target_kind)>8 {return .reapproach}
		faces=true
	}
	if faces {unit.direction=native_entry_direction(unit_ground_point(unit^),point)}
	// A successful unit-target selector returns before 004f5440. Keep its
	// separate target callback behavior out of this affordability branch.
	if target_spell || int(unit.mana)>=native_spell_checkpoint_mana_cost(spell.order) {return .proceed}
	return .stop
}

// Costs for untargeted paths that reach 004f5440 with effect mode clear.
native_spell_checkpoint_mana_cost :: proc(order: u8) -> int {
	switch order {
	case 18,26,27: return 50
	case 20: return 70
	case 22,23: return 255
	case 24,25: return 60
	}
	return 0
}

// A command arriving during idle retains that script until its checkpoint,
// exactly like a pending walking/attack order in 0050a2f0.
retain_idle_transition :: proc(unit: ^Unit) {
	if !native_unit_alive(unit) || unit.order_transition.active || !unit.native_idle_script.active {return}
	unit.order_transition=Native_Order_Transition{active=true,goal={unit.x,unit.y},script=unit.native_idle_script,clock=unit.native_idle_clock,direction=unit.direction,callback_order=2,callback_suborder=31}
}
