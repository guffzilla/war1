package warcraft1

// 004db460 schedules these callbacks at idle-animation checkpoints. Timer
// words come from DAT_0070e7ce[kind], i.e. map header offset kind*2-10.
update_native_ai_building :: proc(index: int,dt: f32) {
    building:=&buildings[index]
	if building.health<=0 || building.kind<32 || building.kind>50 {return}
	if len(building.queue)>0 || building.research!="" {building.native_ai_idle={};building.native_ai_clock=0;return}
	if !building.native_ai_idle.active {building.native_ai_idle=native_animation_begin(building.kind,2)}
	building.native_ai_clock+=dt
	for building.native_ai_clock>=ANIMATION_TICK-0.00001 {
		building.native_ai_clock=max(0,building.native_ai_clock-ANIMATION_TICK)
		events:=native_animation_tick(&building.native_ai_idle,0,false)
		if !events.checkpoint {continue}
		if building.constructing || network_active || native_player_control(building.team)!=1 {continue}
		if building.native_ai_timer==0 {building.native_ai_timer=int(current_scenario.ai_production_periods[building.kind-32]);continue}
		if building.native_ai_timer>1 {building.native_ai_timer-=1;continue}
		building.native_ai_timer=0
		native_ai_production_callback(building)
		if len(building.queue)>0 || building.research!="" {building.native_ai_idle={};building.native_ai_clock=0;break}
	}
}

native_ai_production_callback :: proc(building: ^Building) {
	team:=building.team
	workers,casters,farms:=0,0,0
	hall,smith:=false,false
	for unit in units {
		if !native_unit_alive(unit) || unit.team!=team {continue}
		if unit.kind==2 || unit.kind==3 {workers+=1}
		if unit.kind>=10 && unit.kind<=13 {casters+=1}
	}
	for other in buildings {
		if other.health<=0 || other.constructing {continue}
		if other.team==team && (other.kind==32 || other.kind==33) {farms+=1}
		if other.team>=1 && other.team<=3 {
			if other.kind==40 || other.kind==41 {hall=true}
			if other.kind==46 || other.kind==47 {smith=true}
		}
	}
	kind:=-1
	switch building.kind {
	case 34,35:
		// 004dc560: availability bits map to weights 4,6,2,8.
		mask:=current_scenario.allowed
		if !smith {mask&=~u32(12)}
		if !hall {mask&=~u32(16)}
		weights:=[4]int{4 if mask&1!=0 else 0,6 if mask&16!=0 else 0,2 if mask&4!=0 else 0,8 if mask&8!=0 else 0}
		total:=0;for weight in weights {total+=weight}
		if total==0 {return}
		draw:=native_game_rand15()%total
		choice:=0
		for choice<4 {draw-=weights[choice];if draw<0 {break};choice+=1}
		kinds:=[4]int{0,8,4,6}
		kind=kinds[choice]+building.kind%2
	case 36,37: if casters<=min(farms,4) {kind=12+building.kind%2}
	case 38,39: if casters<=min(farms,4) {kind=10+building.kind%2}
	case 40,41,48,49: if workers<int(current_scenario.worker_training_targets[team]) {kind=2+building.kind%2}
	case 42,43: native_ai_equipment_research(building,"ranged",0)
	case 44,45: native_ai_equipment_research(building,"mounted",2)
	case 46,47:
		weapon,armor:=int(current_scenario.upgrades[1][team]),int(current_scenario.upgrades[9][team])
		for other in buildings {
			if other.team!=team || other.health<=0 {continue}
			if other.research=="weapon" {weapon|=128}
			if other.research=="armor" {armor|=128}
		}
		if armor<weapon {native_ai_equipment_research(building,"armor",9)} else {native_ai_equipment_research(building,"weapon",1)}
	}
	if kind>=0 {
		// 004dc7c0 sets DAT_00706434=0: 004dc810 bypasses resource/food purchase.
		append(&building.queue,kind);building.native_ai_free_training=true
		building.training_counter=native_production_begin(building.kind,int(ORIGINAL_BUILD_TICKS[kind]));building.queue_time=0
	}
}

native_ai_equipment_research :: proc(building: ^Building,action: string,slot: int) {
	level:=int(current_scenario.upgrades[slot][building.team])
	// 004dc960: completed upgrades disable this producer's callback timer.
	if level>=2 {building.native_ai_timer=65535;return}
	for other in buildings {if other.team==building.team && other.health>0 && other.research==action {return}}
	building.research=action;building.research_cost=0;building.research_time=0;building.research_counter=native_production_begin(building.kind,research_counter_limit(action),2)
	building.research_duration=native_production_duration(building.kind,research_counter_limit(action),2)
}

