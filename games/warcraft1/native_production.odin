package warcraft1

Native_Production :: struct {wait,progress,limit,elapsed_ticks: int,active,cancel_requested: bool,script: Native_Motion}

// 004dc810 / 004dc960 initialize 0x41=2, 0x42=1. 004dfd10
// advances progress at countdown expiry and completes on the callback after
// progress reaches the limit. The displayed byte reaches 255 one step earlier.
native_production_begin :: proc(kind,limit: int,state: int=5) -> Native_Production {
	return Native_Production{wait=2,progress=1,limit=limit,active=true,script=native_animation_begin(kind,state)}
}

native_production_tick :: proc(counter: ^Native_Production,cancel_requested: bool=false) -> bool {
	if !counter.active {return false}
	counter.elapsed_ticks+=1
	events:=native_animation_tick(&counter.script,0,false)
	if !events.checkpoint {return false}
	if cancel_requested || counter.cancel_requested {counter.active=false;counter.wait=0;return true}
	counter.wait-=1
	if counter.wait!=0 {return false}
	if counter.progress<=counter.limit {
		counter.progress+=1;counter.wait=2
		return false
	}
	counter.active=false;counter.wait=0
	return true
}

native_production_elapsed :: proc(counter: Native_Production) -> f32 {
	return f32(counter.elapsed_ticks)*ANIMATION_TICK
}

native_production_percent :: proc(counter: Native_Production) -> f32 {
	if !counter.active && counter.progress==0 {return 0}
	return f32(clamp(counter.progress-1,0,counter.limit))*100/f32(max(1,counter.limit))
}

native_production_valid :: proc(counter: Native_Production) -> bool {
	if counter.wait<0 || counter.wait>2 || counter.progress<0 || counter.limit<0 || counter.limit>255 || counter.progress>counter.limit+1 || counter.elapsed_ticks<0 || counter.elapsed_ticks>100000 {return false}
	if counter.script.wait<0 || counter.script.wait>255 || counter.script.frame<0 || counter.script.frame>255 {return false}
	if counter.active && (counter.wait<1 || counter.progress<1 || !counter.script.active || counter.script.pc<0 || counter.script.pc>=len(animation_script)) {return false}
	return true
}

native_production_duration :: proc(kind,limit: int,state: int=5) -> f32 {
	counter:=native_production_begin(kind,limit,state)
	for tick in 0..<100000 {
		if native_production_tick(&counter) {return native_production_elapsed(counter)}
	}
	return 100000*ANIMATION_TICK
}

native_production_migrate :: proc(kind,limit: int,elapsed: f32,old_duration: f32,state: int=5) -> Native_Production {
	// Older saves stored progress against an approximation. Retain that
	// fraction in the callback counter; new scripts resume from their start.
	counter:=native_production_begin(kind,limit,state)
	fraction:=clamp(elapsed/max(ANIMATION_TICK,old_duration),0,1)
	counter.progress=1+int(fraction*f32(limit))
	counter.elapsed_ticks=int(fraction*native_production_duration(kind,limit,state)/ANIMATION_TICK)
	return counter
}

// 0050acc0 starts at wait=10, progress=0, completes when progress exceeds
// the type's construction counter. Without a builder the countdown freezes.
native_construction_tick :: proc(wait,progress: ^int,limit: int) -> bool {
	if wait^<=0 {wait^=10}
	wait^-=1
	if wait^!=0 {return false}
	wait^=10;progress^+=1
	return progress^>limit
}

// Human 004dc810/004dc960 requests keep the old building script until
// 0050a2f0 reaches a checkpoint. The production callback begins next tick.
native_building_pending_production :: proc(building: ^Building,dt: f32) -> bool {
	if !building.native_ai_idle.active {building.native_ai_idle=native_animation_begin(building.kind,2)}
	building.native_ai_clock+=dt
	for building.native_ai_clock>=ANIMATION_TICK-0.00001 {
		building.native_ai_clock=max(0,building.native_ai_clock-ANIMATION_TICK)
		events:=native_animation_tick(&building.native_ai_idle,0,false)
		if events.checkpoint {building.native_ai_idle={};building.native_ai_clock=0;return true}
	}
	return false
}

// 004dc7f0 only arms flag 0x20; the production callback performs the refund.
native_cancel_training :: proc(building: ^Building) {
	if building.health>0 && !building.constructing && len(building.queue)>0 {building.training_counter.cancel_requested=true}
}

native_cancel_research :: proc(building: ^Building) {
	if building.health>0 && !building.constructing && building.research!="" {building.research_counter.cancel_requested=true}
}

native_production_refund :: proc(team: u8,gold,wood: int) {
	if !network_active && friendly(team) {player_gold+=gold;player_wood+=wood
	} else {team_gold[team]+=gold;team_wood[team]+=wood}
}
