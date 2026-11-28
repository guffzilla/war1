package warcraft1

Native_Structure_Death :: struct {
	script: Native_Motion,
	clock: f32,
	phase: int, // 0 alive/pending, 1 dying, 2 occupancy cleared
	release_pending: bool, // occupancy cleared; waiting for order-0 callback
}

// 00509d10 starts state 1; 004df6f0 clears occupancy, applies rubble,
// then order 0 releases the slot at a separate script checkpoint (004df6d0).
begin_native_structure_death :: proc(state: ^Native_Structure_Death,kind,x,y,width,height: int) {
	if state.phase!=0 {return}
		state.script=native_animation_begin(kind,1);state.phase=1;state.clock=0
		if kind==48 || kind==49 {spawn_castle_destruction(x,y)
		} else {
			// 004e82b0 makes one CRT draw; the event ID selects both the
			// building-destroyed fallback text and the race-bank audio cue.
			event_id:=24+native_sound_rand15()%3
			native_scenario_message(event_id)
			cx,cy:=f32(x)+f32(width)/2,f32(y)+f32(height)/2-0.5
			launch_projectile(Projectile{x=cx,y=cy,target_x=cx,target_y=cy,team=native_neutral_owner(),source=-1,target=-1,building=-1,wall=-1,kind=9,active=true,effect=true,effect_animation=native_projectile_animation(9,0)})
		}
}

advance_structure_death :: proc(state: ^Native_Structure_Death,kind,x,y,width,height: int,team: u8,dt: f32) {
	if state.phase==2 && !state.release_pending {return}
	if state.phase==0 {begin_native_structure_death(state,kind,x,y,width,height)}
	state.clock+=dt
	for state.clock>=ANIMATION_TICK-0.00001 {
		state.clock=max(0,state.clock-ANIMATION_TICK)
		events:=native_animation_tick(&state.script,0,false)
		if !events.checkpoint {continue}
		if state.release_pending {
			state.release_pending=false;state.clock=0;state.script.active=false;break
		}
		// 004df6f0 calls FUN_004de6e0 at the first death-script checkpoint.
		native_structure_grid_clear(x,y,width,height,team)
		apply_native_rubble(x,y,width,height)
		state.phase=2;state.release_pending=true
		state.script=native_animation_begin(kind,0,state.script.frame)
		world_revision+=1
		break
	}
}

begin_native_building_death :: proc(index: int) {
    b:=&buildings[index]
	if b.health>0 || b.death.phase!=0 {return}
	native_score_remove_building(b)
	b.native_startup_delay=0;b.native_startup_clock=0
		native_ai_structure_loss(b^)
		if !b.constructing && is_resource_depot(b.kind) {native_depot_ids[b.team]=0}
		b.selected=false;b.native_selection_order=0;b.constructing=false;b.builder=-1
		abandon_native_building_wall(b)
		clear(&b.queue);b.queue_time=0;b.training_counter={}
		b.research="";b.research_counter={};b.research_time=0
		for &unit in units {
			if !native_unit_alive(unit) {continue}
			contained:=unit.construction_inside && unit.construction_target==index || unit.resource_inside && unit.resource_deposit && unit.resource_target==index
			if contained {
				// 00509d10 recursively kills occupants with their +0x58 site
				// pointer intact. stop_unit clears the separate construction
				// fields, so retain that primary in the ordinary target field.
				unit.building_target=index;unit.health=0;unit.death_hidden=true;begin_native_unit_death(&unit)
			}
		}
	begin_native_structure_death(&b.death,b.kind,int(b.x),int(b.y),b.footprint,building_height(b^))
}

update_native_building_death :: proc(index: int,dt: f32) {
	b:=&buildings[index]
	if b.health>0 || b.death.phase==2 && !b.death.release_pending {return}
	if b.death.phase==0 {begin_native_building_death(index)}
	advance_structure_death(&b.death,b.kind,int(b.x),int(b.y),b.footprint,building_height(b^),b.team,dt)
	if b.death.phase==2 && !b.death.release_pending && b.native_ai_rebuild && native_player_control(b.team)==1 {
		b.native_ai_reserved=true;b.native_ai_reserve_timer=255;b.native_ai_reserve_clock=0
	} else if b.death.phase==2 && !b.death.release_pending {b.team=native_neutral_owner()
	}
}

update_native_mine_death :: proc(index: int,dt: f32) {
    mine:=&mines[index]
	if native_mine_alive(mine^) || mine.death.phase==2 && !mine.death.release_pending {return}
	if mine.death.phase==0 {
		// 00509d10 calls 004deb10 before the death animation starts. Kind 50
		// loses its active structure count here even though its later state-0
		// script may never reach a slot-release checkpoint.
		native_score_remove_mine(mine)
		if mine.gold<=0 {
			// 00509fc0 sets each contained worker's wait to one and clears
			// its +0x58 primary before starting the mine's death callback.
			for &unit in units {
				if native_unit_alive(unit) && unit.resource_inside && !unit.resource_deposit && unit.resource_target==index {
					unit.resource_script.wait=1;unit.mine_index=-1
				}
			}
		} else {
			// 00509d10 recursively destroys live entities whose +0x58 points
			// at a combat-destroyed structure, including contained miners.
			for &unit in units {
				if !native_unit_alive(unit) || !unit.resource_inside || unit.resource_deposit || unit.resource_target!=index {continue}
				unit.health=0;unit.death_hidden=true
				begin_native_unit_death(&unit)
			}
		}
	}
	advance_structure_death(&mine.death,50,int(mine.x),int(mine.y),3,3,mine.team,dt)
}

native_structure_death_valid :: proc(state: Native_Structure_Death,alive: bool) -> bool {
	if state.phase<0 || state.phase>2 || !(state.clock>=0 && state.clock<=ANIMATION_TICK) || state.script.wait<0 || state.script.wait>255 || state.script.frame<0 || state.script.frame>255 {return false}
	if alive {return state.phase==0 && !state.release_pending && !state.script.active && state.clock==0}
	if state.release_pending && state.phase!=2 {return false}
	if state.phase==1 || state.release_pending {return state.script.active && state.script.pc>=0 && state.script.pc<len(animation_script)}
	return !state.script.active && state.clock==0
}

// 004dd170: thirty type-7 effects, native RNG draws for x/y even when
// the pool is full, plus an 8-bit initial wait draw after successful allocation.
spawn_castle_destruction :: proc(x,y: int) {
	for attempt in 0..<30 {
		px:=x*16+1+(native_game_rand15()&63)
		py:=y*16+1+(native_game_rand15()&63)
		if !projectile_slot_available() {continue}
		animation:=native_projectile_animation(7,0)
		animation.wait=(native_game_rand15()+1)&255
		effect:=Projectile{x=f32(px)/16,y=f32(py)/16,target_x=f32(px)/16,target_y=f32(py)/16,kind=7,team=native_neutral_owner(),source=-1,target=-1,building=-1,wall=-1,speed=1,active=true}
		effect.native=Native_Projectile{initialized=true,active=true,kind=7,flags=2,x=px,y=py,animation=animation}
		launch_projectile(effect)
	}
}
