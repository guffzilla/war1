package warcraft1

team_gold,team_wood: [OWNER_CAPACITY]int
team_gold_harvested,team_wood_harvested: [OWNER_CAPACITY]int
team_score: [OWNER_CAPACITY]int = {300,300,300,300,300,0,0,0,0}
native_score_pool: int = 2500
native_score_cap: int = 1800
native_score_victory_bonus: int = 50

// FUN_004f1f90 indexes these tables by mission number minus one. Values
// were read from the original executable at 0070bc30 and 0070bc48.
NATIVE_SCORE_CAPS :: [12]int{1800,2600,3400,4200,5000,5400,6200,7000,9800,11800,11900,30000}
NATIVE_SCORE_BONUSES :: [12]int{50,50,50,300,50,50,55,500,50,50,50,50}

reset_native_score_mission :: proc(mission: int) {
	index:=clamp(mission-1,0,11)
	caps:=NATIVE_SCORE_CAPS
	bonuses:=NATIVE_SCORE_BONUSES
	native_score_pool=2500
	native_score_cap=caps[index]
	native_score_victory_bonus=bonuses[index]
}

reset_native_game_score :: proc() {
	team_score={300,300,300,300,300,0,0,0,0}
}

reset_ai :: proc() {
	team_gold,team_wood=current_scenario.gold,current_scenario.wood
	team_gold_harvested={}
	team_wood_harvested={}
	ai_clock=0
	reset_native_ai_focus()
}

// 004df7a0 -> 004db460 invokes computer worker allocation at idle-script
// checkpoints. Moving/contained/resource workers use their existing callbacks.
native_computer_worker_idle_tick :: proc(index: int,dt: f32) {
	unit:=&units[index]
	if native_computer_worker_has_task(unit^) {unit.native_idle_script={};unit.native_idle_clock=0;return}
	if !unit.native_idle_script.active {unit.native_idle_script=native_animation_begin(unit.kind,2,unit.motion.frame)}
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
		if native_computer_worker_allocate(index) {
			unit.native_idle_script={};unit.native_idle_clock=0
			// 0050a2f0 installs the worker's new movement script at this
			// allocation checkpoint, before its first approach callback.
			if unit.native_callback_order==3 && !native_dispatch_repair_at_checkpoint(unit,unit.motion.frame) {unit.motion=native_animation_begin(unit.kind,3,unit.motion.frame);unit.motion_clock=0;unit.motion_checkpoint=false}
			return
		}
		unit.native_idle_script=completed_idle
		draw:=native_game_rand15()&255
		if draw==0 {unit.direction=(unit.direction+7)&7} else if draw<4 {unit.direction=(unit.direction+1)&7}
	}
}

native_computer_worker_allocate :: proc(index: int) -> bool {
	unit:=&units[index];team:=unit.team
	unit.native_ai_flags&=~u16(3)
	workers,miners,repairers:=0,0,0
	for other,j in units {
		if other.team!=team || !native_unit_alive(other) || !is_worker(other) {continue}
		workers+=1
		if j==index {continue}
		if other.native_ai_flags&2!=0 {repairers+=1} else if other.native_ai_flags&1!=0 {miners+=1}
	}
	carrying:=unit.carried_gold>0 || unit.carried_wood>0
	if carrying {
		if depot:=native_receiving_building(team);depot>=0 {
			native_set_worker_return(unit)
			return true
		}
	}
	// 00506970: repairs receive at most floor(2*(workers-1)/3).
	if carrying || repairers<max(0,workers-1)*2/3 {
		for {
			candidate:=native_ai_worker_building(team)
			if candidate<0 {break}
			if buildings[candidate].native_ai_reserved {
				if native_ai_worker_rebuild(index,candidate) {return true}
				continue
			}
			stop_unit(unit,true);unit.native_ai_flags|=2
			// 00506970 selects 004ec760 for both repair and unfinished sites.
			unit.repair_target=candidate
			unit.native_callback_order,unit.native_callback_suborder=3,14;return true
		}
	}
	if carrying {return false}
	// Mining quota is worker_count-1; an aggressor reference overrides it.
	if miners<max(0,workers-1) || unit.native_secondary_target_id!=0 {
		candidate:=-1;score:=0xffff
		for mine,j in mines {
			if !native_mine_alive(mine) {continue}
			value:=native_computer_mine_score(index,j)
			if value<score {candidate,score=j,value}
		}
		if candidate>=0 {
			native_set_worker_harvest(unit,-1,candidate);unit.native_ai_flags|=1
			return true
		}
		if unit.native_secondary_target_id!=0 {return false}
	}
	if native_computer_worker_assign_forest(unit) {return true}
	return native_computer_worker_base_fallback(unit)
}
