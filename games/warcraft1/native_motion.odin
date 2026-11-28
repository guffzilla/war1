package warcraft1

Native_Motion :: struct {pc,wait,frame: int,active: bool}
Native_Animation_Events :: struct {pixels,attacks,sounds: int,checkpoint: bool}

// Odin stores scripts by action; the native entity stores one current script.
// Immediate order changes preserve that script's displayed frame byte.
native_unit_animation_state :: proc(unit: Unit) -> Native_Motion {
	animation:=unit.motion
	if unit.native_idle_script.active {animation=unit.native_idle_script}
	if unit.harvest_script.active {animation=unit.harvest_script}
	if unit.repair_script.active {animation=unit.repair_script}
	if unit.attack_script.active {animation=unit.attack_script}
	if unit.native_ai_spell.script.active {animation=unit.native_ai_spell.script}
	if unit.native_worker_arrival.script.active {animation=unit.native_worker_arrival.script}
	if unit.entry.phase>0 {animation=unit.entry.script}
	if unit.resource_inside || unit.construction_inside {animation=unit.resource_script}
	if unit.order_transition.active {animation=unit.order_transition.script}
	if unit.native_collision_script.active {animation=unit.native_collision_script}
	if unit.death_phase>0 {animation=unit.death_script}
	return animation
}

// Preserve both the pixel instructions and the callback boundary. Reaching
// the cell before opcode zero does not permit starting another order yet.
advance_native_walk :: proc(unit: ^Unit,dt: f32) {
	upgrade:=mounted_level
	if network_active || !friendly(unit.team) {upgrade=int(current_scenario.upgrades[2][unit.team])}
	unit.motion_clock+=dt
	for unit.motion_clock>=ANIMATION_TICK-0.00001 {
		unit.motion_clock=max(0,unit.motion_clock-ANIMATION_TICK)
		events:=native_animation_tick(&unit.motion,upgrade,unit.carried_gold>0 || unit.carried_wood>0)
		unit.motion_checkpoint=events.checkpoint
		travel:=f32(events.pixels)/16
		unit.x+=clamp(unit.next_x-unit.x,-travel,travel)
		unit.y+=clamp(unit.next_y-unit.y,-travel,travel)
		if events.sounds>0 {play_native_sound_id(unit.native_sound_id,unit)}
		native_collision_status_checkpoint(unit,events.checkpoint)
		if events.checkpoint {unit.native_status_flags&=0x3fff}
		if unit.native_status_checkpoint_consumed {return}
	}
	if unit.motion_checkpoint && abs(unit.x-unit.next_x)+abs(unit.y-unit.next_y)<0.02 {unit.path_wait=0}
}

continue_native_walk :: proc(unit: ^Unit,dt: f32) -> bool {
	if !unit.motion.active {return false}
	if unit.motion_checkpoint && abs(unit.x-unit.next_x)+abs(unit.y-unit.next_y)<0.02 {return false}
	advance_native_walk(unit,dt)
	return unit.native_status_checkpoint_consumed || !unit.motion_checkpoint || abs(unit.x-unit.next_x)+abs(unit.y-unit.next_y)>=0.02
}

native_motion_begin :: proc(kind: int) -> Native_Motion {
	return native_animation_begin(kind,3)
}

native_animation_begin :: proc(kind,state: int,frame: int=0) -> Native_Motion {
	pc:=animation_start(kind,state)
	return {pc,1,frame,pc>=0}
}

native_motion_tick :: proc(state: ^Native_Motion,upgrade: int,carrying: bool) -> (int,bool) {
	events:=native_animation_tick(state,upgrade,carrying)
	return events.pixels,events.checkpoint
}

// Walking-state instructions from FUN_004f3500. Movement is measured
// in original pixels (16 per map cell), preserving diagonal step size.
native_animation_tick :: proc(state: ^Native_Motion,upgrade: int,carrying: bool) -> Native_Animation_Events {
	events: Native_Animation_Events
	if !state.active {return events}
	state.wait=(state.wait-1)&255
	if state.wait!=0 {return events}
	for budget in 0..<2048 {
		if state.pc<0 || state.pc>=len(animation_script) {state.active=false;return events}
		op:=animation_script[state.pc];state.pc+=1
		switch op {
		case 0:state.wait=1;events.checkpoint=true;return events
		case 1,7,10:
			if state.pc>=len(animation_script) {state.active=false;return events}
			wait:=int(animation_script[state.pc]);state.pc+=1
			if op==7 {wait-=upgrade}
			if op==10 && carrying {wait+=1}
			state.wait=wait&255;return events
		// 004f3500 stores a zero wait byte, then the next visit wraps it
		// to 255. This delays 256 ticks; it does not terminate the script.
		case 2:state.wait=0;return events
		case 3:
			if state.pc+2>len(animation_script) {state.active=false;return events}
			state.pc=int(read_u16_le(animation_script,state.pc))
		case 4,5:
			if state.pc>=len(animation_script) {state.active=false;return events}
			value:=int(animation_script[state.pc]);state.pc+=1
			if op==4 {state.frame=value} else {events.pixels+=value}
		case 6:
			if state.pc+2>len(animation_script) {state.active=false;return events}
			events.pixels+=int(animation_script[state.pc]);state.frame=int(animation_script[state.pc+1]);state.pc+=2
		case 8:events.sounds+=1
		case 9:events.attacks+=1
		case:state.active=false;return events
		}
	}
	state.active=false;return events
}
