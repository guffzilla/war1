package warcraft1

// FUN_004e8100 reads DAT_007090f0, indexed by the native unit kind.
// 0x23 is a marker: the original RNG chooses one ID from 35..37.
NATIVE_UNIT_SOUND_IDS := [32]u8{
	35,35,0,0,27,27,35,35,41,41,40,40,40,40,40,35,
	35,35,35,38,0,0,0,40,0,35,35,35,35,0,0,0,
}

native_sound_random_state: u32 = 1

native_game_rand15 :: proc() -> int {
	// FUN_004e5a30: shared by decisions, damage, projectiles and maintenance.
	native_game_random_state=native_game_random_state*0x015a4e35+1
	return int((native_game_random_state>>16)&0x7fff)
}

native_unit_sound_id :: proc(kind,variant: int) -> u8 {
	k:=kind
	if k>=52 && k<=55 {k=2+k%2}
	if k<0 || k>=len(NATIVE_UNIT_SOUND_IDS) {return 0}
	id:=NATIVE_UNIT_SOUND_IDS[k]
	if id==35 {id+=u8(variant%3)}
	return id
}

native_sound_rand15 :: proc() -> int {
	// FUN_0064a16b: Microsoft CRT rand state update and 15-bit result.
	native_sound_random_state=native_sound_random_state*0x343fd+0x269ec3
	return int((native_sound_random_state>>16)&0x7fff)
}

native_unit_sound_id_next :: proc(kind: int) -> u8 {
	k:=kind
	if k>=52 && k<=55 {k=2+k%2}
	if k<0 || k>=len(NATIVE_UNIT_SOUND_IDS) {return 0}
	id:=NATIVE_UNIT_SOUND_IDS[k]
	if id==35 {id+=u8(native_sound_rand15()%3)}
	return id
}

play_native_sound_id :: proc(id: u8,source: ^Unit = nil) {
	native_record_parity_audio(int(id))
	if server_worker_mode {if source!=nil && !unit_is_contained(source^) {server_record_sound(int(id),source.x,source.y)};return}
	// The native per-kind IDs route to the matching registered game samples.
	if id==0 {return}
	// FUN_004e83d0 exempts ID 0x1b from all source culling. Other cues require
	// an on-screen source and pass the native containment/VCM suppression.
	if id!=0x1b && source!=nil {
		point:=unit_ground_point(source^)
		if !audio_position_visible(f32(point.x),f32(point.y)) || native_audio_source_suppressed(source) {return}
	}
	switch id {
	case 24,25,26: play_sound(sfx_building_explosions[int(id)-24])
	case 28,29,30,31: play_sound(sfx_axes[int(id)-28])
	case 27: play_sound(sfx_catapult)
	case 35: play_sound(sfx_sword1)
	case 36: play_sound(sfx_sword2)
	case 37: play_sound(sfx_sword3)
	case 38: play_sound(sfx_club)
	case 40: play_sound(sfx_fireball)
	case 41: play_sound(sfx_bowfire)
	case: // Native ID zero is silent.
	}
}

import "core:fmt"
import "core:math"
import "core:strings"
import sdl "vendor:sdl3"
import mix "vendor:sdl3/mixer"

allocate_entity_id :: proc() -> u32 {
	id := next_entity_id
	if id == 0 { id = 1 }
	next_entity_id = id + 1
	if next_entity_id == 0 { next_entity_id = 1 }
	return id
}

visible, explored: [MAX_MAP_CELLS]bool
// Native 0x73531c stores two 5-bit fog-atlas states per map cell, one at
// shifts 0 and 8. State 10 is unexplored; 0..9 are composited stencil edges.
native_fog_overlay: [MAX_MAP_CELLS]u16
road_cells: [MAX_MAP_CELLS]bool
world_revision: int
simulation_accumulator: f32
ai_clock: f32
status_message: string
status_seconds: f32
spell_mode: string
native_worker_target_mode_latched: bool
native_local_command_pending: bool
native_wind_x, native_wind_y: int
move_command: bool
attack_command: bool
master_volume: f32 = 0.5
music_volume: f32 = 0.25
sfx_volume: f32 = 0.5
music_muted: bool
music_classic: bool
weapon_level, armor_level: int
ranged_level: int
mounted_level: int
Projectile :: struct {
	x,y,target_x,target_y,damage,speed,splash: f32,
	team: u8,
	target,building,wall,kind: int,
	active: bool,
	source,direction: int,
	effect_ticks,effect_hits: int,
	effect: bool,
	effect_animation: Native_Motion,
	native: Native_Projectile,
	native_clock: f32,
}
projectiles: [dynamic]Projectile

message_for_duration :: proc(text: string,duration: f32) {status_message=text;status_seconds=max(0,duration)}
message :: proc(text: string) {message_for_duration(text,5)}

configure_unit :: proc(u: ^Unit) {
	if u.kind>=0 && u.kind<=60 && (u.native_command_profile==0 && u.kind!=0) {u.native_command_profile=u8(u.kind)}
	u.native_ground_detached=false
	set_unit_ground_from_position(u)
	u.native_ai_anchor=unit_ground_point(u^);u.native_ai_route=0;u.native_ai_spell={}
	u.native_ai_flags=native_ai_initial_flags(u.kind,u.team);u.native_idle_script={};u.native_idle_clock=0
	u.native_collision_script={};u.native_collision_clock=0
	u.native_group_delay=false
	u.order_transition={};u.wall_construction={};u.entry={};u.motion={};u.motion_clock=0;u.motion_checkpoint=false;u.construction_inside=false;u.construction_waiting=false;u.resource_inside=false;u.resource_script={};u.resource_clock=0
	u.attack_script={};u.attack_clock=0;u.attack_sound=0
	u.native_worker_arrival={}
	u.native_worker_memory={}
	u.native_worker_return={}
	native_invalidate_path(u)
	u.wall_target = -1
	u.repair_target = -1
	u.construction_target = -1
	u.max_health, u.damage, u.attack_range, u.move_speed, u.mana = 60, 9, 1.3, 2.2, 0
	if u.kind >= 0 && u.kind < 14 {
		switch u.kind/2 {
		case 0: u.max_health,u.damage = 60,9
		case 1: u.max_health,u.damage = 40,3
		case 2: u.max_health,u.damage,u.attack_range,u.move_speed = 120,40,7,1.1
		case 3: u.max_health,u.damage,u.move_speed = 90,13,3.2
		case 4: u.max_health,u.damage,u.attack_range = 60,7,4
		case 5: u.max_health,u.damage,u.attack_range,u.mana = 40,10,4,100
		case 6: u.max_health,u.damage,u.attack_range,u.mana = 40,5,3,100
		}
	}
	if u.kind == 14 { u.max_health,u.damage,u.attack_range,u.mana = 120,25,5,100 }
	if u.kind == 15 { u.max_health,u.damage = 120,15 }
	if u.kind == 16 { u.max_health,u.damage,u.move_speed = 40,0,1.2 }
	if u.kind == 17 || u.kind == 18 { u.max_health,u.damage,u.move_speed = 60,10,2.6 }
	if u.kind == 19 { u.max_health,u.damage = 120,12 }
	if u.kind == 21 || u.kind == 24 { u.max_health,u.damage = 30,6 }
	if u.kind == 22 { u.max_health,u.damage,u.move_speed = 80,6,1.3 }
	if u.kind == 23 { u.max_health,u.damage,u.attack_range = 100,12,4 }
	if u.kind == 28 { u.max_health,u.damage,u.attack_range = 200,20,4 }
	u.max_health = original_max_health(u.kind)
	if u.kind>=0 && u.kind<32 && ORIGINAL_DECAY_TICKS[u.kind]>0 {u.mana=255;u.decay_clock=0}
	if u.kind>=10 && u.kind<=14 {u.mana=85;u.mana_ticks=40;u.mana_clock=0}
	if u.kind>=0 && u.kind<32 {
		u.damage=f32(ORIGINAL_BASIC_DAMAGE[u.kind])+f32(ORIGINAL_PIERCING_DAMAGE[u.kind])
		u.attack_range=f32(ORIGINAL_RANGE[u.kind])
	}
	u.health = u.max_health
	u.native_zero_health_active=false
	u.path_wait, u.next_x, u.next_y = 0, u.x, u.y
}

is_worker :: proc(u: Unit) -> bool { return u.kind == 2 || u.kind == 3 || u.kind >= 52 && u.kind <= 55 }
// Keep local campaign production on the same registered-food count shown by
// the HUD and used by the authoritative multiplayer worker. The native
// registration callbacks add four for a completed Farm and one for a
// completed Town Hall/Keep/Castle.
population_limit :: proc() -> int { return network_population_limit(local_player_team) }
building_height :: proc(b: Building) -> int {return b.height if b.height>0 else b.footprint}

// FUN_004f6d80(1) blocks another local command until FUN_004ecf70 dispatches
// the pending packet. Local UI actions apply before the next simulation tick,
// so the simulation boundary clears this one-command gate.
native_local_command_begin :: proc() -> bool {
	if network_active {return true}
	if native_local_command_pending {return false}
	native_local_command_pending=true
	return true
}

building_kind_for_mode :: proc(mode: string) -> int {
	race:=team_race(local_player_team)
	switch mode {
	case "farm": return 32+race
	case "barracks": return 34+race
	case "church": return 36+race
	case "tower": return 38+race
	case "townhall": return 40+race
	case "lumber": return 42+race
	case "stable": return 44+race
	case "blacksmith": return 46+race
	}
	return -1
}

building_cost :: proc(kind: int) -> (gold,wood,footprint: int, seconds: f32) {
	g,w := original_cost(kind)
	time:=original_construction_seconds(kind)
	switch (kind-32)/2 {
	case 0: return g,w,2,time
	case 1: return g,w,3,time
	case 2: return g,w,3,time
	case 3: return g,w,2,time
	case 4: return g,w,3,time
	case 5: return g,w,3,time
	case 6: return g,w,3,time
	case 7: return g,w,2,time
	}
	return 0,0,2,20
}

unit_cost :: proc(kind: int) -> (gold,wood: int,seconds: f32) {
	g,w := original_cost(kind)
	return g,w,original_training_seconds(kind)
}

completed_kind :: proc(kind: int) -> bool {
	for b in buildings { if friendly(b.team) && b.kind == kind && b.health > 0 && !b.constructing { return true } }
	return false
}

queue_training :: proc(kind: int) {
	if kind < 0 || kind >= 14 || !feature_allowed(kind/2) { message("This unit is unavailable in this mission"); return }
	if !native_command_training_prerequisites(local_player_team,kind) {message("The required structures are unavailable");return}
	team:=local_player_team
	race:=team_race(team)
	producer := 34+race
	if kind/2 == 1 { producer = 40+race }; if kind/2 == 5 { producer = 38+race }; if kind/2 == 6 { producer = 36+race }
	index := -1
	queued := 0
	for b,i in buildings {
		if friendly(b.team) && b.health > 0 {
			queued += len(b.queue)
			producer_matches:=b.kind==producer || kind/2==1 && is_townhall_command_building(b.kind,team)
			if !b.constructing && !b.wall_construction.active && producer_matches && len(b.queue)==0 && b.research=="" && (index < 0 || b.selected) { index = i }
		}
	}
	if index < 0 { message("No completed production building is available"); return }
	if count_player_units()+queued >= population_limit() { message("Not enough food: build more farms"); return }
	g,w,_ := unit_cost(kind)
	if player_gold < g || player_wood < w { message("Not enough gold or lumber"); return }
	if !native_local_command_begin() {return}
	player_gold -= g; player_wood -= w
	append(&buildings[index].queue,kind)
	buildings[index].training_counter={}
	native_scenario_message(33)
	message("Training queued")
}

place_structure :: proc(wx,wy: f32) {
	if build_mode=="road" || build_mode=="wall" {
		_,_,_,building_index:=native_command_actor()
		if building_index<0 {message("Select your Town Hall to construct roads and walls");return}
		building:=&buildings[building_index]
		if !is_townhall_command_building(building.kind,building.team) || !friendly(building.team) || building.health<=0 || building.constructing || building.wall_construction.active || len(building.queue)>0 || building.research!="" {
			message("The selected Town Hall cannot start another construction");return
		}
		feature:=21;cost:=50;wall:=false
		if build_mode=="wall" {feature,cost,wall=22,100,true}
		if !feature_allowed(feature) {message("This construction is unavailable");return}
		x,y:=int(wx),int(wy)
		if !native_connection_placement_open_for_team(x,y,wall,building.team) || player_gold<cost {message("Cannot build here");return}
		if !native_local_command_begin() {return}
		player_gold-=cost
		if wall {begin_native_wall_building(building,x,y)
		} else {place_native_connection(x,y,false,building.team)}
		native_clear_build_mode();native_restore_selected_command_profile();return
	}
	worker := -1
	for i in native_selected_unit_order() {u:=units[i];if friendly(u.team) && unit_accepts_orders(u) && is_worker(u) {worker=i;break}}
	if worker < 0 { message("Select a worker to construct"); return }
	kind := native_build_kind
	if kind<32 || kind>49 {kind=building_kind_for_mode(build_mode)}
	if kind < 0 { return }
	team:=units[worker].team
	if (kind==40 || kind==41) && native_command_has_depot(team) {message("A Town Hall is already present");return}
	if !native_command_building_prerequisites(team,kind) {message("The required structures are unavailable");return}
	if !feature_allowed(7+(kind-32)/2) { message("This building is unavailable in this mission"); return }
	g,w,size,seconds := building_cost(kind)
	_,height := original_building_size(kind)
	if player_gold < g || player_wood < w { message("Not enough gold or lumber"); return }
	x,y := int(wx),int(wy)
	if x < 0 || y < 0 || x+size > MAP_W || y+height > MAP_H { message("Building extends beyond the map"); return }
	adjacent_road, nearby := false,false
	for yy in max(0,y-1)..<min(MAP_H,y+height+1) {
		for xx in max(0,x-1)..<min(MAP_W,x+size+1) { if road_cells[yy*MAP_W+xx] { adjacent_road = true } }
	}
	for b in buildings { if b.team==team && b.health > 0 && abs(b.x-f32(x)) < 10 && abs(b.y-f32(y)) < 10 { nearby = true } }
	if !adjacent_road || !nearby { message("Build next to a road and near your settlement"); return }
	for yy in y..<y+height {
		for xx in x..<x+size {
			if !is_walkable_tile(xx,yy) || !explored[yy*MAP_W+xx] { message("Building needs clear, explored ground"); return }
			for u in units { if native_unit_alive(u) && unit_occupies_ground(u) && unit_ground_cell(u) == yy*MAP_W+xx { message("A unit blocks this building site"); return } }
		}
	}
	if !entity_slot_available() {message("Cannot create more buildings");return}
	if !native_local_command_begin() {return}
	player_gold -= g; player_wood -= w
	append(&buildings,Building{entity_id=allocate_entity_id(),native_slot=native_allocate_entity_slot(),native_startup_delay=u8(native_game_rand15()&7),x=f32(x),y=f32(y),team=team,sprite_name=sprite_for_kind(kind),health=original_max_health(kind),footprint=size,height=height,kind=kind,max_health=original_max_health(kind),constructing=true,build_wait=10,native_ai_idle=native_animation_begin(kind,2),build_remaining=seconds,build_duration=seconds,builder=worker})
	native_structure_grid_register(NATIVE_OCCUPANT_BUILDING,buildings[len(buildings)-1].native_slot,team,x,y,size,height)
	native_score_register_building(&buildings[len(buildings)-1])
	stop_unit(&units[worker],true)
	point := perimeter_point(f32(x),f32(y),size,units[worker].x,units[worker].y)
	units[worker].target_x,units[worker].target_y = point.x,point.y
	units[worker].construction_target=len(buildings)-1
	native_clear_build_mode();native_restore_selected_command_profile();world_revision += 1
	play_sound(sfx_build)
	native_order_acknowledgment()
}

team_completed_building :: proc(team: u8,kind: int) -> bool {
	for building in buildings {if building.team==team && building.kind==kind && building.health>0 && !building.constructing {return true}}
	return false
}

network_population_limit :: proc(team: u8) -> int {
	if online_enabled && online_loaded && team==local_player_team {return online_food_limit}
	// The original registration callbacks add four for a farm and one for
	// a Town Hall/castle to 00735bdc[owner].
	food:=0
	for building in buildings {
		if building.team!=team || building.health<=0 || building.constructing {continue}
		switch building.kind {
		case 32,33:food+=4
		case 40,41,48,49:food+=1
		}
	}
	return food
}

network_population_used :: proc(team: u8) -> int {
	if online_enabled && online_loaded && team==local_player_team {return online_food_used}
	used:=0
	// 004ec890 compares registered units minus 00735bf4's food-exempt
	// kinds 19..31. Pending training (00744380) is not part of this test.
	for unit in units {
		if unit.team==team && native_score_is_unit_kind(unit.kind) && !(unit.kind>=19 && unit.kind<=31) && native_unit_alive(unit) {used+=1}
	}
	return used
}

network_training_valid :: proc(team: u8,building_index,kind: int) -> bool {
	if int(team)>=native_playable_owners() || building_index<0 || building_index>=len(buildings) || kind<0 || kind>=14 || !feature_allowed(kind/2) {return false}
	race:=team_race(team)
	if kind%2!=race {return false}
	if !native_command_training_prerequisites(team,kind) {return false}
	producer:=34+race
	if kind/2==1 {producer=40+race}
	if kind/2==5 {producer=38+race}
	if kind/2==6 {producer=36+race}
	building:=buildings[building_index]
	producer_matches:=building.kind==producer || kind/2==1 && is_townhall_command_building(building.kind,team)
	if building.team!=team || !producer_matches || building.health<=0 || building.constructing || building.wall_construction.active || building.research!="" || len(building.queue)>0 {return false}
	if network_population_used(team)>=network_population_limit(team) {return false}
	gold,wood,_:=unit_cost(kind)
	return team_gold[team]>=gold && team_wood[team]>=wood
}

network_queue_training :: proc(team: u8,building_index,kind: int) -> bool {
	if !network_training_valid(team,building_index,kind) {return false}
	gold,wood,_:=unit_cost(kind)
	team_gold[team]-=gold
	team_wood[team]-=wood
	append(&buildings[building_index].queue,kind)
	buildings[building_index].training_counter={}
	return true
}

network_townhall_connection_valid :: proc(team: u8,building_index,x,y,kind: int) -> bool {
	if !network_active || int(team)>=native_playable_owners() || building_index<0 || building_index>=len(buildings) || x<0 || y<0 || x>=MAP_W || y>=MAP_H {return false}
	if kind!=int(NET_BUILD_ROAD) && kind!=int(NET_BUILD_WALL) {return false}
	b:=buildings[building_index]
	if b.team!=team || !is_townhall_command_building(b.kind,team) || b.health<=0 || b.constructing || b.wall_construction.active || b.research!="" || len(b.queue)>0 {return false}
	feature,cost,wall:=21,50,false
	if kind==int(NET_BUILD_WALL) {feature,cost,wall=22,100,true}
	return feature_allowed(feature) && team_gold[team]>=cost && native_connection_placement_open_for_team(x,y,wall,team)
}

network_place_townhall_connection :: proc(team: u8,building_index,x,y,kind: int) -> bool {
	if !network_townhall_connection_valid(team,building_index,x,y,kind) {return false}
	cost:=50
	if kind==int(NET_BUILD_WALL) {cost=100}
	team_gold[team]-=cost
	b:=&buildings[building_index]
	if kind==int(NET_BUILD_WALL) {begin_native_wall_building(b,x,y)
	} else {place_native_connection(x,y,false,team)}
	return true
}

network_place_structure :: proc(team: u8,worker_index,x,y,kind: int) -> bool {
	if int(team)>=native_playable_owners() || worker_index<0 || worker_index>=len(units) || units[worker_index].team!=team || !is_worker(units[worker_index]) || !native_unit_alive(units[worker_index]) || x<0 || y<0 || x>=MAP_W || y>=MAP_H {return false}
	if kind<32 || kind>49 || kind%2!=team_race(team) {return false}
	if (kind==40 || kind==41) && native_command_has_depot(team) {message("A Town Hall is already present");return false}
	if !native_command_building_prerequisites(team,kind) {message("The required structures are unavailable");return false}
	if !feature_allowed(7+(kind-32)/2) {message("This construction is unavailable");return false}
	gold,wood,size,seconds:=building_cost(kind)
	_,height:=original_building_size(kind)
	if team_gold[team]<gold || team_wood[team]<wood {message("Not enough gold or lumber");return false}
	if x+size>MAP_W || y+height>MAP_H {message("Building extends beyond the map");return false}
	adjacent_road,nearby:=false,false
	for yy in max(0,y-1)..<min(MAP_H,y+height+1) {for xx in max(0,x-1)..<min(MAP_W,x+size+1) {if road_cells[yy*MAP_W+xx] {adjacent_road=true}}}
	for building in buildings {if building.team==team && building.health>0 && abs(building.x-f32(x))<10 && abs(building.y-f32(y))<10 {nearby=true}}
	if !adjacent_road || !nearby {message("Build next to a road and near your settlement");return false}
	for yy in y..<y+height {for xx in x..<x+size {
		if !is_walkable_tile(xx,yy) || !network_active && !explored[yy*MAP_W+xx] {message("Building needs clear ground");return false}
		for unit in units {if native_unit_alive(unit) && unit_occupies_ground(unit) && unit_ground_cell(unit)==yy*MAP_W+xx {message("A unit blocks this building site");return false}}
	}}
	if !entity_slot_available() {message("Cannot create more buildings");return false}
	team_gold[team]-=gold;team_wood[team]-=wood
	append(&buildings,Building{entity_id=allocate_entity_id(),native_slot=native_allocate_entity_slot(),native_startup_delay=u8(native_game_rand15()&7),x=f32(x),y=f32(y),team=team,sprite_name=sprite_for_kind(kind),health=original_max_health(kind),footprint=size,height=height,kind=kind,max_health=original_max_health(kind),constructing=true,build_wait=10,native_ai_idle=native_animation_begin(kind,2),build_remaining=seconds,build_duration=seconds,builder=worker_index})
	native_structure_grid_register(NATIVE_OCCUPANT_BUILDING,buildings[len(buildings)-1].native_slot,team,x,y,size,height)
	native_score_register_building(&buildings[len(buildings)-1])
	stop_unit(&units[worker_index],true)
	point:=perimeter_point(f32(x),f32(y),size,units[worker_index].x,units[worker_index].y,height)
	units[worker_index].target_x,units[worker_index].target_y=point.x,point.y
	units[worker_index].construction_target=len(buildings)-1
	world_revision+=1
	play_sound(sfx_build)
	return true
}

stop_unit :: proc(u: ^Unit, replacement: bool=false) {
	// Both 0050a600 and replacement 0050a630 clear the old group marker.
	u.native_group_delay=false
	retain_spell_transition(u,replacement)
	u.native_ai_spell={}
	retain_attack_transition(u,replacement)
	retain_work_transition(u,replacement)
	retain_collision_transition(u)
	u.native_collision_script={};u.native_collision_clock=0
	retain_walking_transition(u)
	retain_idle_transition(u)
	// 0050a600 leaves +0x58 intact until the pending Stop is consumed.
	// Keep an approaching miner's mine or a return trip's depot through
	// that checkpoint; 0050a630 replacement clears the retained identity.
	return_depot,harvest_mine:=-1,-1
	if !replacement && u.order_transition.active && u.native_worker_return.active {
		for b,index in buildings {if b.entity_id==u.native_worker_return.depot_id {return_depot=index;break}}
	} else if !replacement && u.order_transition.active && u.mining && u.mine_index>=0 {
		harvest_mine=u.mine_index
	}
	if !replacement && u.order_transition.worker_return_stop {return_depot=u.building_target}
	if replacement {u.order_transition.worker_return_stop=false;u.order_transition.worker_mine_stop=false}
	u.native_idle_script={};u.native_idle_clock=0
	abandon_native_wall(u)
	cancel_worker_entry(u)
	release_construction_worker(u)
	release_resource_worker(u)
	u.motion.active=false;u.motion_clock=0
	// 0050a600 queues Stop without touching the current route. A replacing
	// command resets it through its own destination initialization.
	if native_unit_alive(u) && (replacement || !u.order_transition.active) {native_invalidate_path(u)}
	u.move_order=false
	u.attack_pending=false;u.attack_windup=0;u.attack_wait=0
	u.attack_script.active=false;u.attack_clock=0;u.attack_sound=0
	u.repair_script.active=false;u.repair_clock=0
	u.native_worker_arrival={}
	u.native_worker_return={}
	u.harvest_script.active=false;u.harvest_clock=0;u.harvest_sound=0
	if u.construction_target>=0 && u.construction_target<len(buildings) {
		b:=&buildings[u.construction_target]
		if b.constructing && b.builder>=0 && b.builder<len(units) && &units[b.builder]==u {b.builder=-1}
	}
	u.construction_target=-1
	u.order_target,u.building_target = -1,-1
	if return_depot>=0 {
		u.building_target=return_depot;u.order_transition.worker_return_stop=true
	}
	u.wall_target = -1
	u.native_callback_order,u.native_callback_suborder=3,31
	u.repair_target = -1
	u.gathering,u.mining = false,false
	if harvest_mine>=0 {
		u.mine_index=harvest_mine;u.mining=true;u.order_transition.worker_mine_stop=true
	}
	u.target_x,u.target_y = u.x,u.y
	u.next_x,u.next_y=u.x,u.y
	u.path_wait = 0
}

perimeter_point :: proc(x,y: f32,size: int,ux,uy: f32,height: int=0) -> [2]f32 {
	best := [2]f32{ux,uy}; distance: f32 = 1e9
	actual_height:=height;if actual_height<=0 {actual_height=size}
	for yy in max(0,int(y)-1)..=min(MAP_H-1,int(y)+actual_height) {
		for xx in max(0,int(x)-1)..=min(MAP_W-1,int(x)+size) {
			if !is_walkable_tile(xx,yy) { continue }
			d := abs(f32(xx)-ux)+abs(f32(yy)-uy)
			if d < distance { distance = d; best = {f32(xx),f32(yy)} }
		}
	}
	return best
}

reset_visibility :: proc() {
	visible,explored,road_cells = {},{},{}
	native_fog_reset()
	clear(&projectiles)
	ensure_native_building_fires()
	for line in roads {
		for y in min(line.y1,line.y2)..=max(line.y1,line.y2) {
			for x in min(line.x1,line.x2)..=max(line.x1,line.x2) { road_cells[y*MAP_W+x] = true }
		}
	}
	weapon_level,armor_level = int(current_scenario.upgrades[1][0]),int(current_scenario.upgrades[9][0])
	ranged_level=int(current_scenario.upgrades[0][0])
	mounted_level=int(current_scenario.upgrades[2][0])
	for i in 0..<6 {spell_researched[i]=current_scenario.upgrades[i+3][0]>0}
	combat_random_state=1
	native_game_random_state=1
	native_wind_x,native_wind_y=0,0
	world_revision += 1
	update_visibility()
}

// Visibility callbacks selected by the original kind table at 007082c0.
// Their stencil values and 11x11 composition table are generated from PE traces.
NATIVE_VISION_KIND_SIZE := [51]u8{
	5,5,5,5,11,11,7,7,9,9,9,7,5,7,7,7,7,7,7,7,7,5,7,7,5,5,5,7,7,7,7,9,
	8,8,8,8,8,8,8,8,8,8,8,8,8,8,8,8,8,8,5,
}

native_vision_shape_index :: proc(size: int) -> int {
	switch size {
	case 5: return 0
	case 7: return 1
	case 8: return 2
	case 9: return 3
	case 11: return 4
	}
	return -1
}

native_vision_kind :: proc(kind: int) -> int {
	if kind>=52 && kind<=55 {return 2+(kind-52)%2}
	return kind
}

native_vision_contains :: proc(kind: int,center,point: [2]int) -> bool {
	source_kind:=native_vision_kind(kind)
	if source_kind<0 || source_kind>=len(NATIVE_VISION_KIND_SIZE) {return false}
	size:=int(NATIVE_VISION_KIND_SIZE[source_kind])
	shape:=native_vision_shape_index(size)
	if shape<0 {return false}
	x,y:=point.x-center.x+size/2,point.y-center.y+size/2
	if x<0 || y<0 || x>=size || y>=size {return false}
	return NATIVE_FOG_STENCILS[shape][y][x]!=10
}

native_team_cell_revealed :: proc(team: u8,x,y: int) -> bool {
	// FUN_0050a850 does not run the owner fog callback for computer or neutral
	// scenario seats. In non-human control mode, qualifying combat callbacks
	// can still reveal a 5x5 area into the first player's field.
	if team>=2 {return false}
	point:=[2]int{x,y}
	for unit in units {
		// FUN_0050a850 rejects raw status mask 0x207. Dead entities are
		// represented by health/death state; retained AI replacement requests
		// carry the native 0x200 reservation bit.
		if !native_unit_alive(unit) || unit.native_ai_reserved || int(unit.team)>=native_owner_count() {continue}
		center:=unit_ground_point(unit)
		if native_player_control(unit.team)==0 {
			owner_field:=u8(0) if unit.team==0 else 1
			vision_kind:=0 if unit.native_callback_order==3 else unit.kind
			if team==owner_field && native_vision_contains(vision_kind,center,point) {return true}
			if team!=owner_field && native_vision_shares_to_other_owner(unit) && native_vision_contains(0,center,point) {return true}
		} else if team==0 && unit.native_callback_order!=3 && native_vision_target_relation(unit) && native_vision_contains(0,center,point) {return true}
	}
	for building in buildings {
		if int(building.team)>=native_owner_count() || native_player_control(building.team)!=0 || building.health<=0 || building.native_ai_reserved {continue}
		owner_field:=u8(0) if building.team==0 else 1
		if owner_field!=team {continue}
		center:=[2]int{int(building.x)+building.footprint/2,int(building.y)+building_height(building)/2}
		if native_vision_contains(building.kind,center,point) {return true}
	}
	for mine in mines {
		if int(mine.team)>=native_owner_count() || native_player_control(mine.team)!=0 || !native_mine_occupies(mine) {continue}
		owner_field:=u8(0) if mine.team==0 else 1
		if owner_field!=team {continue}
		center:=[2]int{int(mine.x)+1,int(mine.y)+1}
		if native_vision_contains(50,center,point) {return true}
	}
	return false
}

native_fog_reset :: proc() {
	for &state in native_fog_overlay {state=0x0a0a}
}

native_fog_team_state :: proc(cell: int,team: u8) -> u8 {
	if net_session_active && net_lobby.match_started && int(team)<native_playable_owners() && cell>=0 && cell<MAP_W*MAP_H {return net_fog[team][cell]}
	if cell<0 || cell>=MAP_W*MAP_H || team>=2 {return 10}
	return u8((native_fog_overlay[cell]>>(u32(team)*8))&0x1f)
}

native_fog_store_team_state :: proc(cell: int,team: u8,state: u8) {
	if net_session_active && net_lobby.match_started && int(team)<native_playable_owners() && cell>=0 && cell<MAP_W*MAP_H && state<=10 {net_fog[team][cell]=state;return}
	if cell<0 || cell>=MAP_W*MAP_H || team>=2 || state>10 {return}
	shift:=u32(team)*8
	mask:=u16(0x1f)<<shift
	native_fog_overlay[cell]=(native_fog_overlay[cell]&~mask)|(u16(state)<<shift)
}

native_vision_share_target_team :: proc(unit: Unit) -> (u8, bool) {
	// FUN_0050ac40 reads the current target pointer at +0x58 and then its owner.
	// Unit targets are retained through their native callback; buildings use the
	// same primary target slot while an attack order is active.
	if unit.order_target>=0 && unit.order_target<len(units) {return units[unit.order_target].team,true}
	if unit.building_target>=0 && unit.building_target<len(buildings) {return buildings[unit.building_target].team,true}
	return 0,false
}

native_vision_shares_to_other_owner :: proc(unit: Unit) -> bool {
	// The original multiplayer handshake sets 00746838 after connection, and
	// disconnect clears it. 0050a850 then asks 0050ac40 whether this order also
	// dispatches to the other player's fog field.
	return network_active && native_vision_target_relation(unit)
}

native_vision_target_relation :: proc(unit: Unit) -> bool {
	// In FUN_0050a850's computer-controlled-owner branch, FUN_0050ac40 is
	// checked even with 00746838 clear. That callback reveals only player 0's
	// 5x5 area; human-controlled owners need the network gate as well.
	if int(unit.team)>=native_owner_count() {return false}
	order:=int(unit.native_callback_order)
	if order>=len(NATIVE_FOG_ORDER_FLAGS) {return false}
	flags:=NATIVE_FOG_ORDER_FLAGS[order]
	if flags==0 {return false}
	if flags&2==0 {return flags&1!=0}
	target_team,has_target:=native_vision_share_target_team(unit)
	if !has_target || int(target_team)>=native_owner_count() {return false}
	return native_team_relation(unit.team,target_team)!=0
}

native_reveal_source :: proc(team: u8,kind: int,center: [2]int,update_atlas,current_visibility: bool) {
	if net_session_active && net_lobby.match_started {net_stamp_vision(team,kind,center);return}
	if team>=2 && !(net_session_active && net_lobby.match_started && int(team)<native_playable_owners()) {return}
	source_kind:=native_vision_kind(kind)
	if source_kind<0 || source_kind>=len(NATIVE_VISION_KIND_SIZE) {return}
	size:=int(NATIVE_VISION_KIND_SIZE[source_kind]);shape:=native_vision_shape_index(size)
	if shape<0 {return}
	left,top:=center.x-size/2,center.y-size/2
	for row in 0..<size {
		for column in 0..<size {
			incoming:=NATIVE_FOG_STENCILS[shape][row][column]
			if incoming==10 {continue}
			x,y:=left+column,top+row
			if x<0 || y<0 || x>=MAP_W || y>=MAP_H {continue}
			cell:=y*MAP_W+x
			if update_atlas {
				old:=native_fog_team_state(cell,team)
				native_fog_store_team_state(cell,team,NATIVE_FOG_COMBINE[int(old)][int(incoming)])
				if team==local_player_team {explored[cell]=true}
			}
			if team==local_player_team {
				if current_visibility {visible[cell]=true}
			}
		}
	}
}

update_visibility :: proc() {
	if net_session_active && net_lobby.match_started {net_update_visibility();return}
	visible = {}
	for cell in 0..<MAP_W*MAP_H {explored[cell]=native_fog_team_state(cell,local_player_team)!=10}
	for &unit in units {
		// The native fog dispatcher returns for status & 0x207. Odin's
		// death and reserved-slot state are its represented status sources.
		if int(unit.team)>=native_owner_count() || !native_unit_alive(unit) || unit.native_ai_reserved {continue}
		center:=unit_ground_point(unit)
		control:=native_player_control(unit.team)
		owner_field:=u8(0) if unit.team==0 else 1
		own_marker:=u16(0x20) if unit.team==0 else 0x100
		other_marker:=u16(0x100) if unit.team==0 else 0x20
		primary_update,secondary_update,ai_update:=false,false,false
		if unit.native_callback_order==3 {
			// The native movement callback clears both dispatch markers each
			// time it runs, then dispatches only for a human-controlled owner.
			unit.native_fog_dispatch_flags=0
			if control==0 {
				primary_update=true
			}
		} else if control==0 {
			if unit.native_fog_dispatch_flags&own_marker==0 {
				unit.native_fog_dispatch_flags|=own_marker
				primary_update=true
			}
			if network_active && unit.native_fog_dispatch_flags&other_marker==0 && native_vision_target_relation(unit) {
				unit.native_fog_dispatch_flags|=other_marker
				secondary_update=true
			}
		} else if unit.native_fog_dispatch_flags&0x20==0 && native_vision_target_relation(unit) {
			// The computer/neutral branch writes a small reveal into player 0's
			// field and uses status bit 0x20 as its one-shot marker.
			unit.native_fog_dispatch_flags|=0x20
			ai_update=true
		}

		if control==0 {
			// 0050a898/0050a8b0 use the fixed 5x5 callback while moving,
			// without setting either one-shot marker. Stationary orders use
			// the per-kind callback and retain their dispatch markers.
			vision_kind:=0 if unit.native_callback_order==3 else unit.kind
			native_reveal_source(owner_field,vision_kind,center,primary_update,owner_field==local_player_team)
			if native_vision_shares_to_other_owner(unit) {
				other_owner:=u8(1)-owner_field
				native_reveal_source(other_owner,0,center,secondary_update,other_owner==local_player_team)
			}
		} else if unit.native_callback_order!=3 && native_vision_target_relation(unit) {
			native_reveal_source(0,0,center,ai_update,local_player_team==0)
		}
	}
	for &building in buildings {
		if int(building.team)<native_owner_count() && native_player_control(building.team)==0 && building.health>0 && !building.native_ai_reserved {
			owner_field:=u8(0) if building.team==0 else 1
			marker:=u16(0x20) if building.team==0 else 0x100
			update_atlas:=building.native_fog_dispatch_flags&marker==0
			building.native_fog_dispatch_flags|=marker
			center:=[2]int{int(building.x)+building.footprint/2,int(building.y)+building_height(building)/2}
			native_reveal_source(owner_field,building.kind,center,update_atlas,owner_field==local_player_team)
		}
	}
	for mine in mines {
		if int(mine.team)<native_owner_count() && native_player_control(mine.team)==0 && native_mine_occupies(mine) {
			owner_field:=u8(0) if mine.team==0 else 1
			native_reveal_source(owner_field,50,{int(mine.x)+1,int(mine.y)+1},true,owner_field==local_player_team)
		}
	}
	// 0050a080 derives entity visibility from the persistent fog field:
	// any footprint cell whose low five bits are not 10 reveals the actor.
	// Campaign fog is not a current-sight mask. In particular, an AI combat
	// reveal must survive the next movement callback or target change.
	for cell in 0..<MAP_W*MAP_H {
		seen:=native_fog_team_state(cell,local_player_team)!=10
		explored[cell]=seen
		visible[cell]=seen
	}
}

unit_fog_visible :: proc(unit: Unit) -> bool {
	// 0050a080 reads logical entity coordinates (+0x0a/+0x0c), not the
	// interpolated sprite position which may still occupy the previous cell.
	if net_session_active && net_lobby.match_started {return cell_visible(unit.x,unit.y)}
	point:=unit_ground_point(unit)
	return cell_visible(f32(point.x),f32(point.y))
}

cell_visible :: proc(x,y: f32) -> bool {
	xx,yy := int(x),int(y)
	return xx >= 0 && yy >= 0 && xx < MAP_W && yy < MAP_H && visible[yy*MAP_W+xx]
}

// Multiplayer commands may be authorized by a peer whose local fog belongs
// to another player. Recompute this build's current reveal rules for the
// command owner rather than consulting that peer-local visible array.
network_cell_visible :: proc(team: u8,x,y: f32) -> bool {
	if x<0 || y<0 || x>=f32(MAP_W) || y>=f32(MAP_H) {return false}
	if net_session_active && net_lobby.match_started {return net_owner_sees(team,int(y)*MAP_W+int(x))}
	xx,yy:=int(x),int(y)
	if xx<0 || yy<0 || xx>=MAP_W || yy>=MAP_H {return false}
	if team==local_player_team {return visible[yy*MAP_W+xx]}
	return native_team_cell_revealed(team,xx,yy)
}

update_campaign_result :: proc() {
	if mission_result != 0 {return}
	// Header-driven conditions recovered from callbacks 0050b7e0 / 0050ba60.
	friends,workers,enemies,enemy_buildings,production,farm_count:=0,0,0,0,0,0
	townhall,busy:=false,false
	exit_units,exit_heroes:=0,0
	hero_lost,protected_tower_lost:=false,false
	for u in units {
		if (u.kind==15 || u.kind==18) && !native_unit_alive(u) {hero_lost=true}
		if !native_unit_alive(u) {continue}
		if hostile(u.team) {enemies+=1}
		if !friendly(u.team) {continue}
		friends+=1
		if is_worker(u) {workers+=1}
		point:=unit_ground_point(u);x,y:=point.x,point.y
		if terrain_flags[y*MAP_W+x]&32!=0 {
			exit_units+=1
			if u.kind==15 || u.kind==18 {exit_heroes+=1}
		}
	}
	for b in buildings {
		if !custom_game_active && campaign_race==1 && campaign_number==6 && b.kind==38 && b.health<=0 {protected_tower_lost=true}
		if b.health<=0 {continue}
		if hostile(b.team) {enemy_buildings+=1}
		if !friendly(b.team) {continue}
		if b.constructing {busy=true;continue}
		if b.kind==32 || b.kind==33 {farm_count+=1}
		if b.kind>=34 && b.kind<=41 || b.kind==48 || b.kind==49 {production+=1}
		if b.kind==40 || b.kind==41 || b.kind==48 || b.kind==49 {townhall=true}
		if len(b.queue)>0 {busy=true}
	}
	flags:=current_scenario.objective_flags
	victory:=true
	if flags&1!=0 {victory=farm_count>=6 && production>=2 && townhall} else {
		if flags&16!=0 {victory=enemies==0 && enemy_buildings==1} else if flags&2!=0 {victory=enemies==0 && enemy_buildings==0}
		if flags&(4|128)!=0 {
			if flags&4!=0 {victory= victory && exit_heroes>=current_scenario.required_exit_heroes} else {victory= victory && exit_units>0}
		}
	}
	defeat:=hero_lost || protected_tower_lost
	if !busy {
		if friends==0 {defeat=defeat || production==0 || player_gold<400
		} else if friends==workers && !townhall {defeat=defeat || player_gold<400 || player_wood<400}
	}
	if defeat {
		mission_result=-1;native_score_finalize_mission(false)
		set_native_result_music(false);native_play_result_voice(7,native_result_enemy_race())
		message("Your forces have been defeated")
	} else if victory {
		mission_result=1;native_score_finalize_mission(true)
		set_native_result_music(true);native_play_result_voice(6,native_result_enemy_race())
		if !custom_game_active {
			campaign_unlocked[campaign_race]=max(campaign_unlocked[campaign_race],min(12,campaign_number+1))
			if !campaign_progress_save() {message("Campaign progress could not be saved")}
			save_preferences()
		}
	}
}

update_network_match_result :: proc() {
 if net_session_active {
  alive: [NET_MAX_PLAYERS]bool
  for u in units {if int(u.team)<native_playable_owners() && native_unit_alive(u) {alive[net_lobby.players[u.team].team]=true}}
  for b in buildings {if int(b.team)<native_playable_owners() && b.health>0 {alive[net_lobby.players[b.team].team]=true}}
  count:=0;for a in alive {if a {count+=1}}
  local_alive:=alive[net_lobby.players[local_player_team].team]
  if count>1 {
   if !local_alive && !net_local_eliminated {net_local_eliminated=true;message("Your team has been eliminated. You can watch and chat until the match ends.")}
   return
  }
  if mission_result!=0 {return}
  mission_result=1 if local_alive else -1
  native_score_finalize_mission(local_alive);set_native_result_music(local_alive)
  message("Your team wins" if local_alive else "The match has ended")
  return
 }

	if mission_result != 0 { return }
	local_alive, opposing_alive := false, false
	for u in units {
		if !native_unit_alive(u) { continue }
		if net_teams_allied(u.team,local_player_team) { local_alive=true } else if int(u.team)<native_playable_owners() { opposing_alive=true }
	}
	for b in buildings {
		if b.health<=0 { continue }
		if net_teams_allied(b.team,local_player_team) { local_alive=true } else if int(b.team)<native_playable_owners() { opposing_alive=true }
	}
	if !local_alive {
		mission_result=-1;native_score_finalize_mission(false)
		set_native_result_music(false);native_play_result_voice(7,native_result_enemy_race())
		message("Your forces have been eliminated")
	} else if !opposing_alive {
		mission_result=1;native_score_finalize_mission(true)
		set_native_result_music(true);native_play_result_voice(6,native_result_enemy_race())
		message("Victory")
	}
}

native_result_player_race :: proc() -> int {
	return clamp(team_race(local_player_team),0,1)
}

native_result_enemy_race :: proc() -> int {
	if custom_game_active {return clamp(custom_enemy_race,0,1)}
	if network_active {
		// Network results use the opponent's starting faction. Scenario entities
		// remain available after elimination through team_race's static fallback.
		for team in 0..<native_playable_owners() {
			if u8(team)==local_player_team {continue}
			for entity in current_scenario.entities {
				if entity.owner != u8(team) {continue}
				race, known := scenario_entity_race(entity.kind)
				if known {return race}
			}
			for unit in units {if unit.team==u8(team) && native_unit_alive(unit) {return team_race(u8(team))}}
			for building in buildings {if building.team==u8(team) && building.health>0 {return team_race(u8(team))}}
		}
		return 1-native_result_player_race()
	}
	// DAT_0070e85c starts with enemy race 1 in the original PE. The campaign
	// faction callbacks change only its player-race half.
	return 1
}

// FUN_004da1a0 resolves the result track through FUN_004f4090. The native
// trace captures its selected audio resource in both music modes. The DOS
// branch preserves the native lookup into its legacy OPL track sequence.
native_result_music_filename :: proc(victory: bool, race: int) -> string {
	param:=8
	if victory {param=10}
	if race==1 {param+=1}
	if !music_classic {
		switch param {
		case 8: return "humandth_r.ogg"
		case 9: return "orcdeath_r.ogg"
		case 10: return "humanv_r.ogg"
		case 11: return "orcv_r.ogg"
		}
	} else {
		switch 0x238+param {
		case 576: return "orc3_opl.ogg"
		case 577: return "humdth_opl.ogg"
		case 578: return "orcdth_opl.ogg"
		case 579: return "humv_opl.ogg"
		}
	}
	return ""
}

native_result_music_metadata_filename :: proc(victory: bool, race: int) -> string {
	param:=8
	if victory {param=10}
	if race==1 {param+=1}
	if !music_classic {
		switch param {
		case 8: return "humandth.txt"
		case 9: return "orcdeath.txt"
		case 10: return "humanv.txt"
		case 11: return "orcv.txt"
		}
	} else {
		switch param {
		case 8: return "orc3_opl.txt"
		case 9: return "humdth_opl.txt"
		case 10: return "orcdth_opl.txt"
		case 11: return "humv_opl.txt"
		}
	}
	return ""
}

set_native_result_music :: proc(victory: bool) {
	if audio_mixer==nil || music_track==nil {return}
	_=mix.StopTrack(music_track,0)
	_=mix.SetTrackAudio(music_track,nil)
	if music_audio!=nil {mix.DestroyAudio(music_audio);music_audio=nil}
	race:=native_result_player_race()
	filename:=native_result_music_filename(victory,race)
	if filename=="" {return}
	music_audio=load_audio(fmt.tprintf("sound/music/%s",filename))
	metadata_filename:=native_result_music_metadata_filename(victory,race)
	if music_audio!=nil && !play_music_with_native_loop(music_track,music_audio,filename,metadata_filename) {fmt.println("Result music playback failed:",sdl.GetError())}
}

set_campaign_music :: proc() {
	if audio_mixer == nil || music_track == nil { return }
	_ = mix.StopTrack(music_track,0)
    _ = mix.SetTrackAudio(music_track,nil)
	if music_audio != nil { mix.DestroyAudio(music_audio);music_audio = nil }
	suffix:="_r" if !music_classic else "_opl"
	filename:=fmt.tprintf("%s%d%s.ogg",race_name(campaign_race),(campaign_number-1)%3+1,suffix)
	music_audio = load_audio(fmt.tprintf("sound/music/%s",filename))
	if music_audio != nil && !play_music_with_native_loop(music_track,music_audio,filename) {fmt.println("Campaign music playback failed:",sdl.GetError())}
}

issue_order :: proc(wx,wy: f32) {
	issuing_spell:=spell_mode!=""
	spell_order_accepted:=false
	refresh_navigation()
	clicked_target:=native_click_hit_test(wx,wy)
	x,y := clamp(int(wx),0,MAP_W-1),clamp(int(wy),0,MAP_H-1)
	selected_order:=native_selected_unit_order()
	coordinate_target:=[2]int{x,y}
	if clicked_target.kind==.Unit && clicked_target.index>=0 && clicked_target.index<len(units) {
		coordinate_target=unit_ground_point(units[clicked_target.index])
	} else if clicked_target.kind==.Building && clicked_target.index>=0 && clicked_target.index<len(buildings) {
		coordinate_target={int(buildings[clicked_target.index].x),int(buildings[clicked_target.index].y)}
	} else if clicked_target.kind==.Mine && clicked_target.index>=0 && clicked_target.index<len(mines) {
		coordinate_target={int(mines[clicked_target.index].x),int(mines[clicked_target.index].y)}
	}
	group_targets:=make([dynamic]Native_Group_Move_Target,0,0,context.temp_allocator)
	if clicked_target.kind==.None {group_targets=native_group_coordinate_targets(selected_order[:],coordinate_target)}
	if !cell_visible(wx,wy) && attack_command {message("Choose a visible enemy to attack");return}
	if !issuing_spell {
		has_orderable:=false
		for i in selected_order {
			if clicked_target.kind==.Unit && clicked_target.index==i {continue}
			u:=units[i]
			if friendly(u.team) && unit_accepts_orders(u) {has_orderable=true;break}
		}
		if has_orderable && !native_local_command_begin() {return}
	}
	if !cell_visible(wx,wy) && spell_mode == "" && worker_mode=="" {
		for i in selected_order {
			if clicked_target.kind==.Unit && clicked_target.index==i {continue}
			u:=&units[i]
			if friendly(u.team) && unit_accepts_orders(u^) {
				if !native_unit_has_action_callback(u^,0x004ecaa0) {continue}
				point:=native_group_coordinate_target(group_targets[:],i,coordinate_target)
				stop_unit(u,true);native_set_coordinate_move(u,point);native_group_order_queued(u)
			}
		}
		move_command=false
		return
	}
	for i in selected_order {
		u := &units[i]
		if !friendly(u.team) || !unit_accepts_orders(u^) { continue }
		if clicked_target.kind==.Unit && clicked_target.index==i {continue}
		if spell_mode != "" {if cast_spell(i,wx,wy) {spell_order_accepted=true};continue}
		can_move:=native_unit_has_action_callback(u^,0x004ecaa0)
		can_harvest:=native_unit_has_action_callback(u^,0x004eca00)
		can_return:=native_unit_has_action_callback(u^,0x004ecc20)
		can_repair:=native_unit_has_action_callback(u^,0x004ecbe0)
		can_attack:=native_unit_has_action_callback(u^,0x004ec860)
		if move_command && !can_move {continue}
		if worker_mode=="harvest" && !can_harvest || worker_mode=="repair" && !can_repair {continue}
		stop_unit(u,true)
		if move_command {
			point:=native_group_coordinate_target(group_targets[:],i,coordinate_target)
			native_set_coordinate_move(u,point);native_group_order_queued(u);continue
		}
		if worker_mode!="" && is_worker(u^) {
			if worker_mode=="harvest" {
				mine_target:=clicked_target.index if clicked_target.kind==.Mine else -1
				if clicked_target.kind==.None && native_player_control(u.team)==0 {mine_target=native_ground_mine_at(x,y)}
				if mine_target>=0 {native_queue_worker_harvest(u,-1,mine_target)
				} else if is_tree_tile(x,y) {native_queue_worker_harvest(u,native_cell(native_group_coordinate_target(group_targets[:],i,coordinate_target)),-1)
				} else {message("Choose a forest or gold mine")}
			} else if worker_mode=="repair" {
				repair_building:=-1
				if clicked_target.kind==.Building {
					b:=buildings[clicked_target.index]
					if friendly(b.team)&&b.health>0&&(b.constructing || b.health<b.max_health) {repair_building=clicked_target.index}
				}
				if repair_building>=0 {native_queue_worker_repair(u,repair_building)} else {message("Choose a damaged friendly building")}
			}
			continue
		}
		generic_worker_dispatch:=is_worker(u^) && worker_mode=="" && !move_command && !attack_command
		if generic_worker_dispatch && can_harvest && u.carried_gold==0 && u.carried_wood==0 {
			mine_target:=-1
			if clicked_target.kind==.Mine {mine_target=clicked_target.index}
			if clicked_target.kind==.None && native_player_control(u.team)==0 {mine_target=native_ground_mine_at(x,y)}
			if mine_target>=0 && mine_target<len(mines) && native_mine_alive(mines[mine_target]) {
				native_queue_worker_harvest(u,-1,mine_target);continue
			}
			if is_tree_tile(x,y) {
				native_queue_worker_harvest(u,y*MAP_W+x,-1);continue
			}
		}
		cargo_dispatch:=generic_worker_dispatch && can_return && (u.carried_gold>0 || u.carried_wood>0)
		if cargo_dispatch {
			mine_target:=-1
			if clicked_target.kind==.Mine {mine_target=clicked_target.index}
			if clicked_target.kind==.None && native_player_control(u.team)==0 {mine_target=native_ground_mine_at(x,y)}
			depot:=native_receiving_building(u.team)
			depot_click:=clicked_target.kind==.Building && clicked_target.index==depot
			if depot_click {
				native_queue_worker_return(u);continue
			}
			if mine_target>=0 && mine_target<len(mines) && native_mine_alive(mines[mine_target]) {
				if u.carried_wood>0 && can_harvest {native_queue_worker_harvest(u,-1,mine_target)
				} else {native_queue_worker_return(u)}
				continue
			}
			if is_tree_tile(x,y) {
				if u.carried_gold>0 && can_harvest {native_queue_worker_harvest(u,y*MAP_W+x,-1)
				} else {native_queue_worker_return(u)}
				continue
			}
		}
		if generic_worker_dispatch && can_repair && clicked_target.kind==.Building {
			b:=buildings[clicked_target.index]
			if friendly(b.team) && b.health>0 && (b.constructing || b.health<b.max_health) {native_queue_worker_repair(u,clicked_target.index);continue}
		}
		if wall_health[y*MAP_W+x] > 0 && can_attack {native_set_wall_approach(u,{x,y});continue}
		if clicked_target.kind==.Unit && can_attack {
			target:=units[clicked_target.index]
			if hostile(target.team) && native_unit_alive(target) && !unit_is_contained(target) {native_queue_entity_attack(u,clicked_target.index,-1);native_group_order_queued(u);continue}
		} else if clicked_target.kind==.Building && can_attack {
			target:=buildings[clicked_target.index]
			if target.health>0 && hostile(target.team) {native_queue_entity_attack(u,-1,clicked_target.index);native_group_order_queued(u);continue}
		}
		if attack_command && can_attack && u.order_target<0 && u.building_target<0 {message("Choose an enemy unit, building, or wall");continue}
		u.target_x,u.target_y = f32(x),f32(y)
		u.move_order=u.order_target<0 && u.building_target<0 && u.wall_target<0 && !u.mining && !u.gathering && u.repair_target<0 && u.construction_target<0
		if u.move_order {
			if !can_move {stop_unit(u);continue}
			point:=native_group_coordinate_target(group_targets[:],i,coordinate_target)
			u.target_x,u.target_y=f32(point.x),f32(point.y)
			native_set_coordinate_move(u,point)
			native_group_order_queued(u)
		}
	}
	if issuing_spell && spell_order_accepted {native_order_acknowledgment()}
	// FUN_004ed9a0 returns before clearing DAT_007478a8 when the native
	// command gate is occupied. Keep the target cursor active for that retry.
	if !issuing_spell || spell_order_accepted || !native_local_command_pending {spell_mode = ""}
	worker_mode = ""
	move_command=false
	attack_command=false
}

// Human spell commands schedule the native order; opcode 9 applies the effect.
cast_spell :: proc(index: int,wx,wy: f32) -> bool {
	if index<0 || index>=len(units) {return false}
	u:=&units[index]
	if !native_unit_alive(u) || unit_is_contained(u^) {return false}
	order:u8=0;feature:=0
	switch spell_mode {
	case "heal":order=17;feature=15
	case "vision":order=18;feature=16
	case "invisible":order=19;feature=17
	case "raise":order=20;feature=15
	case "shield":order=21;feature=17
	case "elemental":order=22 if u.kind==10 else 23;feature=20
	case "summon":order=25 if u.kind==10 else 24;feature=18
	case "rain":order=26 if u.kind==10 else 27;feature=19
	case:return false
	}
	if !native_ai_spell_order_valid(u.kind,order) {message("Select the appropriate spellcaster");return false}
	if !feature_allowed(feature) {message("This spell is unavailable in this mission");return false}
	if !spell_available(spell_mode) {message("Research this spell first");return false}
	if int(u.mana)<native_spell_command_cost(order) {message("Not enough mana");return false}
	point:=[2]int{clamp(int(wx),0,MAP_W-1),clamp(int(wy),0,MAP_H-1)}
	target_id:u32=0
	if order==17 || order==19 || order==21 {
		// The original resolves the first hit entity in native slot order with
		// the per-kind sprite extents at 007085b8, not the exact occupied tile.
		target:=native_click_hit_test(wx,wy)
		switch target.kind {
		case .Unit:
			clicked:=units[target.index]
			if !native_unit_alive(clicked) || clicked.invisible_seconds>0 {stop_unit(u,true);return false}
			target_id=clicked.entity_id
			point=unit_ground_point(clicked)
		case .Building:
			clicked:=buildings[target.index]
			if clicked.health<=0 {stop_unit(u,true);return false}
			if order!=17 {
				message(custom_ui_label("error_cannot_cast_buildings","This spell cannot target buildings"))
				stop_unit(u,true)
				return false
			}
			target_id=clicked.entity_id
			point={int(clicked.x),int(clicked.y)}
		case .Mine:
			clicked:=mines[target.index]
			if !native_mine_alive(clicked) {stop_unit(u,true);return false}
			if order!=17 {
				message(custom_ui_label("error_cannot_cast_buildings","This spell cannot target buildings"))
				stop_unit(u,true)
				return false
			}
			target_id=clicked.entity_id
			point={int(clicked.x),int(clicked.y)}
		case .None:
			// 00509430 resets a targeted spell order when its target pointer is null.
			stop_unit(u,true)
			return false
		}
	}
	if !native_local_command_begin() {return false}
	native_queue_spell(u,order,point,target_id)
	return true
}

summon_location :: proc(x,y: f32) -> ([2]f32,bool) {
	return native_spawn_location(int(x),int(y),1,1)
}

spawn_spell_unit :: proc(kind: int,team: u8,point: [2]f32) -> bool {
	if !entity_slot_available() {return false}
	new_unit:=Unit{entity_id=allocate_entity_id(),native_slot=native_allocate_entity_slot(),x=point.x,y=point.y,target_x=point.x,target_y=point.y,team=team,kind=kind,native_sound_id=0,sprite_name=sprite_for_kind(kind),order_target=-1,building_target=-1,wall_target=-1,gather_index=-1,mine_index=-1}
	configure_unit(&new_unit)
	// 005095a0 initializes order 2/state 2 before adding its startup wait.
	new_unit.native_callback_order,new_unit.native_callback_suborder=2,31
	new_unit.native_idle_script=native_animation_begin(kind,2)
	native_spawn_rng(&new_unit);append(&units,new_unit);native_unit_grid_register(&units[len(units)-1]);native_score_register_unit(&units[len(units)-1])
	return true
}

update_simulation :: proc(dt: f32) {
	if (paused && !network_active) || mission_result != 0 { return }
	native_local_command_pending=false
	if network_active { net_apply_due_commands() }
	native_sync_worker_target_mode()
	mission_elapsed += dt
	if !network_active {update_native_ai_focus(dt)}
	// Rescue ownership is transferred only after a friendly unit reaches a prisoner.
	for i in 0..<len(units) {
		if units[i].team != native_neutral_owner() || !native_unit_alive(units[i]) { continue }
		for friend in units {
			// 004df7f0 also transfers ownership when healing raises HP above five.
			if (!network_active && units[i].health>5) || (int(friend.team)<native_playable_owners() if network_active else friendly(friend.team)) && native_unit_alive(friend) && abs(int(friend.x)-int(units[i].x))<=1 && abs(int(friend.y)-int(units[i].y))<=1 {
				units[i].team=friend.team if network_active else 0
				if units[i].kind==16 {units[i].kind=8;units[i].native_sound_id=0;units[i].sprite_name=sprite_for_kind(8);units[i].max_health=original_max_health(8);units[i].damage=f32(ORIGINAL_PIERCING_DAMAGE[8]);units[i].attack_range=f32(ORIGINAL_RANGE[8])}
				message("Prisoner rescued");break
			}
		}
	}

	refresh_navigation()
    // Walk native slots dynamically: a summon into a later slot can receive
    // its first update this tick; reuse of an earlier slot waits until next tick.
    for slot in 1..=200 {
        building_index:=-1
        for building,index in buildings {if int(building.native_slot)==slot && (building.health>0 || building.death.phase<2 || building.death.release_pending || building.native_ai_reserved) {building_index=index;break}}
        if building_index>=0 {update_native_building(building_index,dt);continue}
        mine_index:=-1
        for mine,index in mines {if int(mine.native_slot)==slot && (native_mine_alive(mine) || mine.death.phase<2 || mine.death.release_pending) {mine_index=index;break}}
        if mine_index>=0 {
            if native_mine_alive(mines[mine_index]) {_=native_startup_wait(&mines[mine_index].native_startup_delay,&mines[mine_index].native_startup_clock,dt)
            } else {update_native_mine_death(mine_index,dt)}
            continue
        }
        i:=-1
        for unit,index in units {if int(unit.native_slot)==slot && (native_unit_alive(unit) || unit.death_phase<3 || unit.native_release_pending || unit.native_ai_reserved) {i=index;break}}
        if i<0 {continue}
        u := &units[i]
		u.native_status_checkpoint_consumed=false
		if !native_unit_alive(u) {advance_unit_death(u,dt);continue}
		u.animation_clock += dt;u.attack_animation+=dt;u.attack_wait = max(0,u.attack_wait-dt)
		u.attack_windup=max(0,u.attack_windup-dt)
		u.native_alert_seconds=max(0,u.native_alert_seconds-dt)
		if native_startup_wait(&u.native_startup_delay,&u.native_startup_clock,dt) {continue}
		if native_collision_status_update(u) {continue}
		if update_order_transition(i,dt) || native_collision_consume_checkpoint(u) {continue}
		collision_waiting,collision_finished:=native_collision_wait(u,dt)
		if collision_waiting || native_collision_consume_checkpoint(u) {continue}
		was_walking:=u.motion.active && (!u.motion_checkpoint || abs(u.x-u.next_x)+abs(u.y-u.next_y)>=0.02)
		if continue_native_walk(u,dt) || native_collision_consume_checkpoint(u) {continue}
		action_dt:=f32(0) if was_walking || collision_finished else dt
		if update_native_wall(u,action_dt) || native_collision_consume_checkpoint(u) {continue}
		if update_worker_entry(u,action_dt) || native_collision_consume_checkpoint(u) {continue}
		if update_unit_construction(u,i,action_dt) || native_collision_consume_checkpoint(u) {continue}
		if update_resource_containment(u,action_dt) || native_collision_consume_checkpoint(u) {continue}
		if update_native_worker_arrival(u,action_dt) || native_collision_consume_checkpoint(u) {continue}
		if update_native_ai_spell(i,action_dt) || native_collision_consume_checkpoint(u) {continue}
		// An invalid repair primary still consumes suborder 14 through
		// 005093a0. Its work script reaches Stop at the following checkpoint;
		// the failed primary validation does not invalidate the old route.
		if u.native_callback_order==3 && u.native_callback_suborder==14 && u.repair_target>=0 && buildings[u.repair_target].health<=0 {
			u.repair_target=-1
			u.native_callback_order,u.native_callback_suborder=14,31
			u.motion.active=false;u.motion_clock=0
			u.repair_script=native_animation_begin(u.kind,4,u.motion.frame);u.repair_clock=0
			native_apply_group_delay(u);continue
		}
		// 004ee130 validates the approach primary before its range/path
		// callback. An invalid primary still consumes attack suborder 6/8
		// through 005093a0, retaining the old path cursor.
		if u.native_callback_order==3 && (u.native_callback_suborder==6 || u.native_callback_suborder==8) && (u.order_target>=0 || u.building_target>=0) && !native_attack_target_alive(u^) {
			if u.order_target>=0 && u.order_target<len(units) && u.native_secondary_target_id==units[u.order_target].entity_id {u.native_secondary_target_id=0}
			u.order_target,u.building_target=-1,-1
			u.native_callback_order,u.native_callback_suborder=u.native_callback_suborder,31
			u.motion.active=false;u.motion_clock=0;u.move_order=false
			u.attack_script=native_animation_begin(u.kind,4,u.motion.frame);u.attack_clock=0
			native_apply_group_delay(u)
			continue
		}
		if u.order_target >= len(units) || !u.attack_script.active && u.order_target >= 0 && (!native_unit_alive(units[u.order_target]) || unit_is_contained(units[u.order_target])) { u.order_target = -1 }
		moving_callback,moving_changed:=native_movement_target_callback(i)
		if moving_changed {continue}
		wall_callback:=u.wall_target>=0 || u.native_callback_order==7
		idle_response:=u.order_target<0 && u.building_target<0 && u.wall_target<0 && !u.move_order && !native_computer_worker_has_task(u^)
		checkpoint_response:=wall_callback || u.attack_script.active || u.repair_script.active || u.harvest_script.active || idle_response
		if !checkpoint_response && u.native_secondary_target_id!=0 && native_secondary_target_index(u.native_secondary_target_id)<0 {u.native_secondary_target_id=0}
		if !moving_callback && !checkpoint_response && native_player_control(u.team)!=2 && (u.kind==2 || u.kind==3) && u.native_secondary_target_id!=0 {
			// Human worker response: 004db970 offsets a destination from the
			// worker by four cells along the attacker facing, with two masked
			// gameplay RNG draws; 004ec650 queues order 3. Computer workers run
			// 00506970 first; it may replace a previous harvesting or repair job.
			attacker:=native_secondary_target_index(u.native_secondary_target_id)
			if attacker>=0 {
				if native_player_control(u.team)==1 && native_computer_worker_allocate(i) {
					u.native_secondary_target_id=0
				} else {
					point:=native_aggressor_retreat_point(u^,units[attacker])
					stop_unit(u,true)
					u.target_x,u.target_y=f32(point.x),f32(point.y);u.move_order=true;u.native_secondary_target_id=0
					u.native_callback_order,u.native_callback_suborder=3,31
					// 004db550 queues the retreat and 0050a2f0 consumes it
					// at this walking checkpoint, resetting state 3 immediately.
					u.motion=native_animation_begin(u.kind,3,u.motion.frame);u.motion_clock=0;u.motion_checkpoint=false
				}
				if native_player_control(u.team)==0 {native_secondary_scenario_alert(i)}
				continue
			}
		}
		if !moving_callback && !checkpoint_response {
			if secondary:=native_secondary_computer_attack_target(u^);secondary>=0 && secondary!=u.order_target {
				// 004daf60/004db550 replace the computer unit's current target
				// through 0050a630, which suppresses a pending old attack at its
				// animation checkpoint before order 3/suborder 6 takes over.
				stop_unit(u,true)
				u.order_target=secondary
				target_point:=unit_ground_point(units[secondary])
				u.target_x,u.target_y=f32(target_point.x),f32(target_point.y)
				u.native_secondary_target_id=0
				u.native_callback_order,u.native_callback_suborder=3,6
				continue
			}
			if secondary:=native_human_secondary_target(i);secondary>=0 {
				stop_unit(u,true)
				u.order_target=secondary
				target_point:=unit_ground_point(units[secondary])
				u.target_x,u.target_y=f32(target_point.x),f32(target_point.y)
				u.native_callback_order,u.native_callback_suborder=native_human_secondary_callback(u.kind)
				native_human_secondary_alert_allies(i,secondary)
				native_secondary_scenario_alert(i)
				continue
			}
		}
		if u.building_target >= len(buildings) || !u.attack_script.active && u.building_target >= 0 && buildings[u.building_target].health <= 0 { u.building_target = -1 }
		if u.wall_target >= 0 && wall_health[u.wall_target] <= 0 && !u.attack_script.active && u.native_callback_order!=7 { u.wall_target = -1 }
		idle_combatant:=u.order_target<0 && u.building_target<0 && u.wall_target<0 && !u.move_order && !u.attack_script.active
		if native_player_control(u.team)==1 && is_worker(u^) && idle_combatant && !native_computer_worker_has_task(u^) {
			native_computer_worker_idle_tick(i,action_dt)
			continue
		}
		computer_combatant:=native_player_control(u.team)==1 && !is_worker(u^) && (u.kind<10 || u.kind>14) && (u.kind<16 || u.kind>18)
		if native_player_control(u.team)==1 && (u.kind>=10 && u.kind<=13) {
			if idle_combatant {native_ai_caster_idle_tick(u,action_dt);continue} else {u.native_idle_script={};u.native_idle_clock=0}
		} else if computer_combatant {
			if idle_combatant {native_ai_idle_target_tick(u,action_dt);continue} else {u.native_idle_script={};u.native_idle_clock=0}
		} else if (native_player_control(u.team)!=1 || u.kind>=16 && u.kind<=18) && idle_combatant && !native_computer_worker_has_task(u^) {
			native_human_idle_tick(u,action_dt)
			continue
		} else {u.native_idle_script={};u.native_idle_clock=0}

		attack_distance: f32 = 1e9
		attack_anchor:=unit_ground_point(u^)
		if u.order_target >= 0 {
			target := units[u.order_target];attack_anchor=unit_ground_point(target);attack_distance=f32(native_target_distance(unit_ground_point(u^),attack_anchor,target.kind));u.target_x,u.target_y = f32(attack_anchor.x),f32(attack_anchor.y)
		} else if u.building_target >= 0 {
			b := buildings[u.building_target]
			attack_anchor={int(b.x),int(b.y)}
			point:=native_target_point(unit_ground_point(u^),{int(b.x),int(b.y)},b.kind)
			attack_distance=f32(max(abs(unit_ground_point(u^).x-point.x),abs(unit_ground_point(u^).y-point.y)))
			u.target_x,u.target_y=f32(point.x),f32(point.y)
		} else if u.wall_target >= 0 {
			x,y := u.wall_target%MAP_W,u.wall_target/MAP_W;attack_anchor={x,y};attack_distance=f32(max(abs(unit_ground_point(u^).x-x),abs(unit_ground_point(u^).y-y)))
			u.target_x,u.target_y = f32(x),f32(y)
		}
		if u.attack_script.active || attack_distance <= u.attack_range && abs(u.x-u.next_x)+abs(u.y-u.next_y)<0.02 {
			u.motion.active=false;u.motion_clock=0
			if !u.attack_script.active {
				native_invalidate_path(u)
				if u.wall_target>=0 {u.native_callback_order,u.native_callback_suborder=7,31
				} else if u.native_callback_order==3 && (u.native_callback_suborder==6 || u.native_callback_suborder==8) {
					u.native_callback_order,u.native_callback_suborder=u.native_callback_suborder,31
				} else {u.native_callback_order=8}
				// Arrival dispatch initializes the attack script without turning;
				// 004dbb70 updates facing at that script's first checkpoint.
				u.attack_script=native_animation_begin(u.kind,4,u.motion.frame);u.attack_clock=0
				// Commands clear +9; the attack callback arms it at opcode zero.
				u.attack_sound=0
			}
			u.attack_clock+=action_dt
			for u.attack_clock>=ANIMATION_TICK-0.00001 {
				u.attack_clock=max(0,u.attack_clock-ANIMATION_TICK)
				level:=mounted_level;if network_active || !friendly(u.team) {level=int(current_scenario.upgrades[2][u.team])}
				events:=native_animation_tick(&u.attack_script,level,u.carried_gold>0 || u.carried_wood>0)
				if events.sounds>0 {play_native_sound_id(u.attack_sound,u);u.attack_sound=0}
				// 004dab40 clears native unit +0x36 (invisibility ticks) before
				// dispatching an attack event.
				if events.attacks>0 {u.invisible_seconds=0}
				// 004dab40 dispatches committed animation events before the
				// callback validates a newly dead primary. These still consume
				// caster mana and launch/damage RNG until that checkpoint.
				for event in 0..<events.attacks {execute_unit_attack(u,i)}
				native_collision_status_checkpoint(u,events.checkpoint)
				if u.native_status_checkpoint_consumed {break}
				// 0050a2f0 calls 004dbb70 only at opcode zero. Range and
				// facing changes take effect there, after the attack events.
				if events.checkpoint {
					if !native_attack_checkpoint_guard(u) {break}
				}
			}
			continue
		}
		u.attack_pending=false;u.attack_script.active=false;u.attack_clock=0
		if update_unit_repair(u,action_dt) || native_collision_consume_checkpoint(u) {continue}
		if u.mining || u.gathering {
			carrying := u.carried_gold > 0 || u.carried_wood > 0
			if carrying {
				u.native_callback_order,u.native_callback_suborder=3,11
				thall:=-1
				if !u.native_worker_return.active {stop_unit(u);continue}
				for b,index in buildings {if b.entity_id==u.native_worker_return.depot_id {thall=index;break}}
				if thall >= 0 {
					if buildings[thall].health<=0 {u.native_worker_return.depot_id=0;native_begin_worker_arrival(u,11,-1,true);continue}
					b:=buildings[thall];point:=native_worker_site_destination(u^,b.x,b.y,b.footprint,building_height(b));u.target_x,u.target_y=f32(point.x),f32(point.y)
					if native_worker_at_site(u^,b.x,b.y,b.footprint,building_height(b)) {
						native_begin_worker_arrival(u,11,thall);continue
					}
				} else if u.native_worker_return.depot_id!=0 {u.native_worker_return.depot_id=0;native_begin_worker_arrival(u,11,-1,true);continue
				} else {
					point:=u.native_worker_return.point
					u.target_x,u.target_y=f32(point.x),f32(point.y)
					cell:=unit_ground_point(u^)
					if max(abs(cell.x-point.x),abs(cell.y-point.y))<=1 {native_begin_worker_arrival(u,11,-1);continue}
				}
			} else if u.mining && u.mine_index >= 0 && u.mine_index < len(mines) {
				u.native_callback_order,u.native_callback_suborder=3,10
				mine := &mines[u.mine_index]
				if !native_mine_alive(mine^) {
					u.mine_index=-1;native_begin_worker_arrival(u,10,-1,true);continue
				} else {
					point:=native_worker_site_destination(u^,mine.x,mine.y,3,3);u.target_x,u.target_y=f32(point.x),f32(point.y)
					if native_worker_at_site(u^,mine.x,mine.y,3,3) {
						native_begin_worker_arrival(u,10,u.mine_index);continue
					}
				}
			} else if u.gathering && u.gather_index >= 0 {
				if u.harvest_script.active && update_unit_harvest(u,action_dt) {continue}
				update_harvest_destination(u)
				if update_unit_harvest(u,action_dt) {continue}
			}
		}
		if abs(u.x-u.target_x)+abs(u.y-u.target_y)<0.02 {
			// 004edf70 invalidates the route through 00508be0 before
			// 004ee130 dispatches arrival and enters idle at the checkpoint.
			native_invalidate_path(u)
			native_enter_movement_idle(u);continue
		}
		if native_wall_approach_reached(u^) {
			u.motion.active=false;u.motion_clock=0;u.next_x,u.next_y=u.x,u.y
			// 005093a0 consumes approach suborder 7 at arrival. The wall
			// attack callback starts on the following animation visit.
			u.wall_target=navigation_cell(u.target_x,u.target_y);u.move_order=false
			u.native_callback_order,u.native_callback_suborder=7,31
			native_invalidate_path(u)
			continue
		}
		motion_started_this_tick:=false
		if !u.motion.active {
			if action_dt<=0 {continue}
			u.next_x,u.next_y=u.x,u.y
			u.native_sound_id=native_unit_sound_id_next(u.kind)
			u.motion=native_motion_begin(u.kind);u.motion_clock=0;u.motion_checkpoint=false
			// 0050a2f0 advances state 3 before calling its order callback. Its
			// first opcode-zero checkpoint accepts the first path direction.
			advance_native_walk(u,action_dt)
			motion_started_this_tick=true
			if native_collision_consume_checkpoint(u) {continue}
			if !u.motion_checkpoint {continue}
		}
		// Checkpoint callbacks are synchronous with the animation tick. The
		// native script, rather than a separate time delay, paces each step.
		if u.motion_checkpoint {u.path_wait=0}
		u.path_wait -= action_dt
		waypoint_reached:=abs(u.x-u.next_x)+abs(u.y-u.next_y)<0.02
		blocked:=!navigation_step_open(int(math.round(u.next_x)),int(math.round(u.next_y)),i)
		if (waypoint_reached || blocked) && u.path_wait<=0 {
			if blocked {
				native_collision_retry(i,navigation_cell(u.next_x,u.next_y))
				continue
			}
			old_reservation:=navigation_cell(u.next_x,u.next_y)
			if navigation_reservations[old_reservation]==i {navigation_reservations[old_reservation]=-1}
			point:=next_path_point(u.x,u.y,u.target_x,u.target_y,i)
			stalled:=abs(point.x-u.x)+abs(point.y-u.y)<0.02
			// FUN_004ee130 calls 004edf10 when 00508850 cannot produce
			// a path for harvest suborder 10. A new tree target causes the
			// same order callback and path reset as 004ec5f0/004ee200.
			if stalled && (u.kind==2 || u.kind==3) && u.native_callback_order==3 && u.native_callback_suborder==10 && native_forest_retarget(u) {u.motion_checkpoint=false;continue}
			// Static path failure takes the immediate idle branch in 004ee130.
			if stalled {
				// Immediate 0050a5b0(order 2), not a replacement Stop order:
				// no retained walk, route reset, or worker-memory reset.
				native_enter_movement_idle(u)
				continue
			}
			if !navigation_step_open(int(point.x),int(point.y),i) {
				native_collision_retry(i,navigation_cell(point.x,point.y))
				continue
			}
			// FUN_00508b10 writes the accepted direction and advances the
			// cursor before FUN_004ee130 transfers tile occupancy. Keep that
			// ordering here; blocked steps leave both values untouched.
			if u.native_path_valid && u.native_path_cursor>=0 && u.native_path_cursor<len(u.native_path) {
				direction:=u.native_path[u.native_path_cursor]
				if direction<8 {
					u.direction=direction
					u.native_path_cursor+=1
					u.native_path_expected=navigation_cell(point.x,point.y)
				}
			}
			u.motion_checkpoint=false
			u.path_wait=ANIMATION_TICK
			u.next_x,u.next_y=point.x,point.y;u.path_revision=world_revision
			if abs(u.x-u.next_x)+abs(u.y-u.next_y)>0.02 {navigation_reservations[navigation_cell(u.next_x,u.next_y)]=i}
		}
		dx,dy:=u.next_x-u.x,u.next_y-u.y;distance:=math.sqrt(dx*dx+dy*dy)
		if distance>0.02 && navigation_step_open(int(math.round(u.next_x)),int(math.round(u.next_y)),i) {
			if !u.motion.active {u.native_sound_id=native_unit_sound_id_next(u.kind);u.motion=native_motion_begin(u.kind);u.motion_clock=0;u.motion_checkpoint=false}
			commit_unit_ground_step(u)
			if !motion_started_this_tick {advance_native_walk(u,action_dt)}
		}
	}
	update_projectiles(dt)
	update_construction_sites()
	// 0050a2f0 dispatches effect callbacks and construction before calling
	// 0050ae90, whose first operation updates the global wind.
	native_maintenance_wind_tick()
	native_unit_maintenance_tick(dt)
	if network_active {
		player_gold=team_gold[local_player_team]
		player_wood=team_wood[local_player_team]
	}
	campaign_check_ticks+=1
	if campaign_check_ticks>=160 {
		campaign_check_ticks=0
		if network_active { update_network_match_result() } else { update_campaign_result() }
	}
	// 0050a2f0 dispatches 0050a850 during entity updates, after movement has
	// committed its logical ground cell. Refresh the fog state after this tick's
	// entity and construction changes so rendering reveals the committed cell
	// immediately. `visible` from the previous completed tick remains valid for
	// decisions earlier in this update.
	update_visibility()
}

// 0050a2f0 dispatches order callbacks at opcode-0 checkpoints. Repair order
// 14 maps to animation state 4 (0070bf90); 004df970 restores eight HP per
// callback, paying one gold and one lumber, then stops on completion/failure.
update_unit_repair :: proc(u: ^Unit, dt: f32) -> bool {
	if u.repair_target<0 || u.repair_target>=len(buildings) {
		if u.repair_script.active && u.native_callback_order==14 {
			u.repair_clock+=dt
			for u.repair_clock>=ANIMATION_TICK-0.00001 {
				u.repair_clock=max(0,u.repair_clock-ANIMATION_TICK)
				events:=native_animation_tick(&u.repair_script,0,false)
				if events.attacks>0 {u.invisible_seconds=0}
				native_collision_status_checkpoint(u,events.checkpoint)
				if u.native_status_checkpoint_consumed {return true}
				if events.checkpoint {native_work_stop_checkpoint(u);break}
			}
			return true
		}
		u.repair_script.active=false;u.repair_clock=0
		return false
	}
	b:=&buildings[u.repair_target]
	if !u.repair_script.active && (b.health<=0 || b.team!=u.team || !is_worker(u^)) {stop_unit(u);return false}
	point:=native_worker_site_destination(u^,b.x,b.y,b.footprint,building_height(b^))
	u.target_x,u.target_y=f32(point.x),f32(point.y)
	if !u.repair_script.active && !native_worker_at_site(u^,b.x,b.y,b.footprint,building_height(b^)) {
		u.native_callback_order,u.native_callback_suborder=3,14
		return false
	}
	u.motion.active=false;u.motion_clock=0
	if !u.repair_script.active {
		// Successful 004edf70 arrival invalidates the approach route.
		native_invalidate_path(u)
		u.repair_script=native_animation_begin(u.kind,4,u.motion.frame);u.repair_clock=0
		u.native_callback_order,u.native_callback_suborder=14,31
		return true
	}
	u.repair_clock+=dt
	for u.repair_clock>=ANIMATION_TICK-0.00001 {
		u.repair_clock=max(0,u.repair_clock-ANIMATION_TICK)
		events:=native_animation_tick(&u.repair_script,0,false)
		// Repair never arms +9; opcode 8 therefore has no audible sound.
		if events.attacks>0 {u.invisible_seconds=0}
		native_collision_status_checkpoint(u,events.checkpoint)
		if u.native_status_checkpoint_consumed {return true}
		if !events.checkpoint {continue}
		if native_work_checkpoint_retaliation(u) {return true}
		if b.health<=0 || b.team!=u.team || !is_worker(u^) {native_work_stop_checkpoint(u);return true}
		if !native_worker_at_site(u^,b.x,b.y,b.footprint,building_height(b^)) {
			u.repair_script.active=false;u.repair_clock=0
			u.native_callback_order,u.native_callback_suborder=3,14
			return true
		}
		// 004df970 enters an unfinished site only when +0x52 is zero.
		// The contained active builder represents that byte in this model.
		if b.constructing {
			occupied:=false
			for worker in units {
				if native_unit_alive(worker) && worker.construction_inside && !worker.construction_waiting && worker.construction_target==u.repair_target {occupied=true;break}
			}
			if !occupied {
				target:=u.repair_target
				u.repair_script.active=false;u.repair_clock=0;u.repair_target=-1
				u.construction_target=target
				begin_worker_entry(u,1,target,{int(b.x),int(b.y)})
				return true
			}
		}
		if b.health>=b.max_health {native_work_stop_checkpoint(u);return true}
		gold,wood:=team_gold[u.team],team_wood[u.team]
		if !network_active && friendly(u.team) {gold,wood=player_gold,player_wood}
		if gold<1 || wood<1 {
			if friendly(u.team) {message("Not enough lumber to repair" if wood<1 else "Not enough gold to repair")}
			native_work_stop_checkpoint(u);return true
		}
		u.direction=native_entry_direction(unit_ground_point(u^),{int(b.x),int(b.y)})
		b.health=min(b.max_health,b.health+8)
		// Original +0x56 is shared with construction progress. Increment as
		// a signed word; only a positive result charges and restores it.
		credit:=int(i16(u16(b.build_progress)+u16(1)))
		if credit<1 {b.build_progress=credit;continue}
		if !network_active && friendly(u.team) {player_gold-=1;player_wood-=1
		} else {team_gold[u.team]-=1;team_wood[u.team]-=1}
	}
	return true
}

// Unit-record scan in FUN_0050ae90, following its wind update.
native_unit_maintenance_tick :: proc(dt: f32) {
	// 0050ae90 visits surviving entities after all entity/effect callbacks.
	// A caster killed later in slot order must not regenerate on this tick.
	for index in native_unit_slot_order() {
		u:=&units[index]
		if !native_unit_alive(u) || u.native_ai_reserved {continue}
		u.invisible_seconds=max(0,u.invisible_seconds-dt);u.invulnerable_seconds=max(0,u.invulnerable_seconds-dt)
		if u.kind>=10 && u.kind<=14 {
			u.mana_clock+=dt
			for u.mana_clock>=ANIMATION_TICK-0.00001 {
				u.mana_clock=max(0,u.mana_clock-ANIMATION_TICK)
				native_mana_tick(&u.mana,&u.mana_ticks,native_player_control(u.team)==1)
			}
		} else if u.kind>=0 && u.kind<32 && ORIGINAL_DECAY_TICKS[u.kind]>0 {
			u.decay_clock+=dt
			interval:=f32(ORIGINAL_DECAY_TICKS[u.kind])*ANIMATION_TICK
			for u.decay_clock>=interval-0.00001 {
				u.decay_clock=max(0,u.decay_clock-interval)
				if u.mana>0 {u.mana-=1
				} else if u.health<5 {u.health=0;begin_native_unit_death(u)
				} else {u.health-=5;u.native_zero_health_active=u.health==0}
			}
		}
	}
}

// Wind update at the start of FUN_0050ae90, before its unit-record scan.
native_maintenance_wind_tick :: proc() {
	if (native_game_rand15()&15)!=0 {return}
	if (native_game_rand15()&1)==0 {
		native_wind_y+=native_game_rand15()%3-1
	} else {
		native_wind_x+=native_game_rand15()%3-1
	}
	native_wind_x=clamp(native_wind_x,-2,2)
	native_wind_y=clamp(native_wind_y,-2,2)
}

find_harvest_tree :: proc(x,y: int,require_explored := true) -> int {
	best,best_distance: int = -1,100000
	for yy in max(0,y-8)..=min(MAP_H-1,y+8) {for xx in max(0,x-8)..=min(MAP_W-1,x+8) {
		if !is_tree_tile(xx,yy) || require_explored && !explored[yy*MAP_W+xx] {continue}
		accessible := false
		offsets:=[4][2]int{{1,0},{-1,0},{0,1},{0,-1}}
		for offset in offsets {if is_walkable_tile(xx+offset.x,yy+offset.y) {accessible=true}}
		d:=(xx-x)*(xx-x)+(yy-y)*(yy-y)
		if accessible && d<best_distance {best,best_distance=yy*MAP_W+xx,d}
	}}
	return best
}

apply_hit :: proc(target,building,wall: int,damage: f32,attacker_index: int) {
	if target>=0 && target<len(units) {
		u:=&units[target]
		// 004dad40 links a hostile attacker into the target's +0x3c slot
		// before checking the target's +0x38 protection timer.
		native_register_aggressor(target,attacker_index)
		if u.invulnerable_seconds>0 || unit_is_contained(u^) {return}
		// 004dad40 registers the aggressor even when its damage byte is zero,
		// but a zero-damage hit cannot kill an active zero-HP summon.
		if damage<=0 {return}
		if native_unit_alive(u) && damage>=u.health && attacker_index>=0 && attacker_index<len(units) {native_score_award_kill(units[attacker_index].team,u.team,false)}
		was_alive:=native_unit_alive(u)
		u.health=max(0,u.health-damage)
		if was_alive && u.health<=0 {
			begin_native_unit_death(u)
			// 004dad40 validates the attacker's primary/secondary pointers
			// through 004ee360 immediately after the lethal death dispatch.
			if attacker_index>=0 && attacker_index<len(units) {
				attacker:=&units[attacker_index]
				if attacker.order_target==target {
					attacker.order_target=-1
					if attacker.native_secondary_target_id==u.entity_id {attacker.native_secondary_target_id=0}
				}
			}
		}
	} else if building>=0 && building<len(buildings) {
		b:=&buildings[building];was_alive:=b.health>0
		if was_alive && damage>=b.health && attacker_index>=0 && attacker_index<len(units) {native_score_award_kill(units[attacker_index].team,b.team,true)}
		b.health=max(0,b.health-damage)
		if was_alive && b.health==0 {
			world_revision+=1;begin_native_building_death(building)
		}
	} else if wall>=0 && wall<MAP_W*MAP_H {
		damage_native_wall(wall,int(damage))
	}
}

apply_mine_hit :: proc(index: int,damage: f32,attacker_index: int) {
	if index<0 || index>=len(mines) || !native_mine_alive(mines[index]) {return}
	mine:=&mines[index];was_alive:=mine.health>0
	if was_alive && damage>=mine.health && attacker_index>=0 && attacker_index<len(units) {
		native_score_award_kill(units[attacker_index].team,mine.team,true)
	}
	mine.health=max(0,mine.health-damage)
	if was_alive && mine.health<=0 {
		world_revision+=1
		update_native_mine_death(index,0)
	}
}

projectile_active_count :: proc() -> int {
	active:=0;for p in projectiles {if p.active {active+=1}}
	return active
}

projectile_slot_available :: proc() -> bool {
	return projectile_active_count()<100
}

launch_projectile :: proc(value: Projectile) {
	if !projectile_slot_available() {return}
	p:=value
	if p.effect {p.speed=1}
	if !p.effect && !p.native.initialized {
		p.native=native_projectile_begin(p.kind,{int(math.round(p.x*16)),int(math.round(p.y*16))},{int(math.round(p.target_x*16)),int(math.round(p.target_y*16))},int(p.damage),p.target>=0 || p.building>=0,&native_game_random_state)
	}
	for &existing in projectiles {if !existing.active {existing=p;return}}
	append(&projectiles,p)
}

native_explosion_effect :: proc(x,y: int,team: u8,source: int) -> Projectile {
	effect:=Projectile{x=f32(x)/16,y=f32(y)/16,target_x=f32(x)/16,target_y=f32(y)/16,kind=7,team=team,source=source,target=-1,building=-1,wall=-1,speed=1,active=true}
	effect.native=Native_Projectile{initialized=true,active=true,kind=7,flags=2,x=x,y=y,animation=native_projectile_animation(7,0)}
	return effect
}

apply_projectile_impact :: proc(p: Projectile) {
	if p.native.kind!=1 {
		if p.target>=0 || p.building>=0 {apply_hit(p.target,p.building,-1,p.damage,p.source)
		} else {point:=[2]int{p.native.x>>4,p.native.y>>4};if native_inside(point) {apply_hit(-1,-1,native_cell(point),f32(native_wall_damage(int(p.damage))),p.source)}}
		return
	}
	center:=[2]int{p.native.x>>4,p.native.y>>4}
	// Native area damage scans occupancy by tile: a building may be hit
	// at several cells. Neighbour damage is quartered; buildings quarter it again.
	for y in max(0,center.y-1)..=min(MAP_H-1,center.y+1) {for x in max(0,center.x-1)..=min(MAP_W-1,center.x+1) {
		occupied:=false
		for u,i in units {
			if !native_unit_alive(u) || !unit_occupies_ground(u) || unit_ground_cell(u)!=y*MAP_W+x {continue}
			occupied=true
			if i!=p.source {apply_hit(i,-1,-1,f32(native_splash_cell_damage(center,{x,y},false)),p.source)}
			break
		}
		if occupied {continue}
		for b,i in buildings {
			if b.health<=0 || x<int(b.x) || x>=int(b.x)+b.footprint || y<int(b.y) || y>=int(b.y)+building_height(b) {continue}
			occupied=true;apply_hit(-1,i,-1,f32(native_splash_cell_damage(center,{x,y},true)),p.source);break
		}
		if !occupied {for mine,i in mines {
			if !native_mine_occupies(mine) || x<int(mine.x) || x>=int(mine.x)+3 || y<int(mine.y) || y>=int(mine.y)+3 {continue}
			occupied=true
			if native_mine_alive(mine) {apply_mine_hit(i,f32(native_splash_cell_damage(center,{x,y},true)),p.source)}
			break
		}}
		if !occupied {damage:=native_splash_cell_damage(center,{x,y},false);apply_hit(-1,-1,y*MAP_W+x,f32(native_wall_damage(damage)),p.source)}
	}}
}

// FUN_004dcbf0 calls FUN_004e8210 at projectile impact. Types 0 and 2 map to
// events 39 (firehit) and 42 (bowhit); the negative table entries suppress
// misses. The event source is the projectile's target pointer, or null for a
// coordinate shot, so target-bound cues use the target's visibility flags.
native_projectile_impact_sound :: proc(p: Projectile) {
	if p.native.damage==0 {return}
	sound:^mix.Audio=nil
	switch p.native.kind {
	case 0,10,11: sound=sfx_firehit
	case 2: sound=sfx_bowhit
	case: return
	}
	native_record_parity_audio(42 if p.native.kind==2 else 39)
	if server_worker_mode {server_record_sound(42 if p.native.kind==2 else 39,p.x,p.y);return}
	if p.target>=0 && p.target<len(units) {
		target:=&units[p.target]
		point:=unit_ground_point(target^)
		if !audio_position_visible(f32(point.x),f32(point.y)) || native_audio_source_suppressed(target) {return}
	} else if p.building>=0 && p.building<len(buildings) {
		target:=&buildings[p.building]
		if !audio_position_visible(target.x,target.y) || native_audio_building_suppressed(target) {return}
	}
	play_sound(sound)
}

update_projectiles :: proc(dt: f32) {
	// Lethal impacts can allocate destruction effects while this loop holds
	// projectile pointers. The original pool has 100 stable slots.
	reserve(&projectiles,max(100,len(projectiles)))
	ensure_native_building_fires()
	// 0050a2f0 visits all hundred slots in ascending order. A child placed
	// after the current slot runs this tick; a reused earlier slot waits.
	// Read len each visit so newly appended slots take part in that scan.
	for slot:=0;slot<len(projectiles);slot+=1 {
		p:=&projectiles[slot]
		if !p.active {continue}
		if p.effect {
			p.native_clock+=dt
			if p.kind==8 || p.kind==9 {
				for p.native_clock>=ANIMATION_TICK-0.00001 && p.active {
					p.native_clock=max(0,p.native_clock-ANIMATION_TICK)
					events:=native_animation_tick(&p.effect_animation,0,false)
					if !p.effect_animation.active {p.active=false
					} else if events.checkpoint {
						if p.effect_ticks==0 {p.effect_ticks=1;p.effect_animation=native_projectile_animation(p.kind,5)
						} else {p.active=false}
					}
				}
				continue
			}
			if p.kind==3 {
				for p.native_clock>=ANIMATION_TICK-0.00001 && p.effect_hits>0 {
					p.native_clock=max(0,p.native_clock-ANIMATION_TICK)
					events:=native_animation_tick(&p.effect_animation,0,false)
					if events.checkpoint {
						if p.effect_ticks==0 {
							// FUN_004dca30 performs the first transition from
							// callback state 0 to state 3, without a damage pulse.
							frame:=p.effect_animation.frame
							p.effect_ticks=1
							p.effect_animation=native_projectile_animation(3,1)
							p.effect_animation.frame=frame
							continue
						}
						p.x+=f32(native_wind_x)/16
						p.y+=f32(native_wind_y)/16
						if p.x>=0 && p.y>=0 && p.x<f32(MAP_W) && p.y<f32(MAP_H) {
							apply_poison_cloud_pulse(p^)
							p.effect_hits-=1
						} else {p.effect_hits=0}
					}
				}
				if p.effect_hits<=0 {p.active=false}
				continue
			}
			for p.native_clock>=ANIMATION_TICK-0.00001 && p.active {
				p.native_clock=max(0,p.native_clock-ANIMATION_TICK)
				events:=native_animation_tick(&p.effect_animation,0,false)
				if events.checkpoint {
					if p.effect_hits==0 {
						// 004dca30 changes callback state 0 to 4 before the
						// first descent. effect_hits is Rain's intro marker.
						p.effect_hits=1;frame:=p.effect_animation.frame
						p.effect_animation=native_projectile_animation(4,4);p.effect_animation.frame=frame
						continue
					}
					if p.effect_ticks==3 {p.active=false;continue}
					// FUN_004dcd10 uses the high bit to reset the next fall to
					// 120 pixels above the same landing point.
					if p.effect_ticks&0x80!=0 {
						p.y=p.target_y-7.5
						p.effect_ticks&=0x7f
					} else {
						p.y=min(p.target_y,p.y+0.25)
						if p.y>=p.target_y {
							p.y=p.target_y
							p.effect_ticks=(p.effect_ticks+1)|0x80
							launch_projectile(native_explosion_effect(int(math.round(p.x*16)),int(math.round(p.target_y*16)),p.team,p.source))
							apply_rain_impact(p^)
							// Type 4's callback dispatches event 11 after the impact
							// area update; its spawned type-7 child dispatches again
							// at its first animation callback.
							if server_worker_mode {server_record_sound(11,p.x,p.y)} else {play_sound(sfx_explode)}
						}
					}
					if !p.effect_animation.active {p.active=false}
				}
			}
			continue
		}
		p.native_clock+=dt
		for p.native_clock>=ANIMATION_TICK-0.00001 && p.native.active {
			p.native_clock=max(0,p.native_clock-ANIMATION_TICK)
			previous_state:=p.native.state
			impact:=native_projectile_tick(&p.native,&native_game_random_state)
			p.x,p.y=f32(p.native.x)/16,f32(p.native.y)/16
			if p.native.kind==7 && previous_state==0 && p.native.state==5 {
				// FUN_004dca30 runs on the child effect's first animation
				// checkpoint and routes its positive event-11 table entry.
				if server_worker_mode {server_record_sound(11,p.x,p.y)} else {play_sound(sfx_explode)}
			}
			if impact {
				if p.native.kind!=1 {native_projectile_impact_sound(p^)}
				apply_projectile_impact(p^)
				if p.native.kind==1 {
					launch_projectile(native_explosion_effect(p.native.x,p.native.y,p.team,p.source))
				}
			}
		}
		p.active=p.native.active
	}
}

// FUN_004dccb0 moves the cloud by global wind, then calls FUN_004dd240 with
// an unquartered 3x3 damage byte of 5. Structures take the callback's
// additional quartering; the cloud owner is excluded by the shared grid path.
apply_poison_cloud_pulse :: proc(p: Projectile) {
	center:=[2]int{int(p.x),int(p.y)}
	if !native_inside(center) {return}
	if !native_unit_grid_initialized {native_unit_grid_rebuild()}
	for y in max(0,center.y-1)..=min(MAP_H-1,center.y+1) {for x in max(0,center.x-1)..=min(MAP_W-1,center.x+1) {
		cell:=y*MAP_W+x
		target:=native_ai_spell_grid_entity_at(cell)
		if !target.valid {continue}
		damage:=5
		if target.kind>=32 && target.kind<=50 {damage=damage>>2}
		switch native_occupancy_owner_kind[cell] {
		case NATIVE_OCCUPANT_UNIT:
			if target.unit_index>=0 && target.unit_index!=p.source {apply_hit(target.unit_index,-1,-1,f32(damage),p.source)}
		case NATIVE_OCCUPANT_BUILDING:
			for building,index in buildings {if building.native_slot==native_unit_grid_owner[cell] {apply_hit(-1,index,-1,f32(damage),p.source);break}}
		case NATIVE_OCCUPANT_MINE:
			for mine,index in mines {if mine.native_slot==native_unit_grid_owner[cell] {apply_mine_hit(index,f32(damage),p.source);break}}
		case:
		}
	}}
}

apply_rain_impact :: proc(p: Projectile) {
	center:=[2]int{int(p.target_x),int(p.target_y)}
	for y in max(0,center.y-1)..=min(MAP_H-1,center.y+1) {for x in max(0,center.x-1)..=min(MAP_W-1,center.x+1) {
		damage:=32
		if x!=center.x || y!=center.y {damage=damage>>2}
		unit_occupies:=false
		for i in 0..<len(units) {
			if !native_unit_alive(units[i]) || !unit_occupies_ground(units[i]) || unit_ground_cell(units[i])!=y*MAP_W+x {continue}
			unit_occupies=true
			if i!=p.source {apply_hit(i,-1,-1,f32(damage),p.source)}
			break
		}
		if unit_occupies {continue}
		for i in 0..<len(buildings) {
			b:=buildings[i]
			if b.health<=0 || x<int(b.x) || x>=int(b.x)+b.footprint || y<int(b.y) || y>=int(b.y)+building_height(b) {continue}
			apply_hit(-1,i,-1,f32(damage>>2),p.source)
			break
		}
		for i in 0..<len(mines) {
			mine:=mines[i]
			if !native_mine_occupies(mine) || x<int(mine.x) || x>=int(mine.x)+3 || y<int(mine.y) || y>=int(mine.y)+3 {continue}
			unit_occupies=true
			if native_mine_alive(mine) {apply_mine_hit(i,f32(damage>>2),p.source)}
			break
		}
		if !unit_occupies {
			building_occupies:=false
			for b in buildings {if b.health>0 && x>=int(b.x) && x<int(b.x)+b.footprint && y>=int(b.y) && y<int(b.y)+building_height(b) {building_occupies=true;break}}
			if !building_occupies {for mine in mines {if native_mine_occupies(mine) && x>=int(mine.x) && x<int(mine.x)+3 && y>=int(mine.y) && y<int(mine.y)+3 {building_occupies=true;break}}}
			if !building_occupies && wall_health[y*MAP_W+x]>0 {
				damage_native_wall(y*MAP_W+x,native_wall_damage(damage))
			}
		}
	}}
}

projectile_sprite :: proc(kind: int) -> string {
	switch kind {case 0:return "fireball";case 1:return "stone";case 2:return "arrow";case 3:return "poison";case 4:return "rainfire";case 5:return "ltfire";case 6:return "hvfire";case 7:return "cathit";case 8:return "sparkle";case 9:return "boom";case 10:return "water";case 11:return "water2"}
	return ""
}

draw_projectiles :: proc(r: ^sdl.Renderer) {
	for p in projectiles {
		if !p.active || p.kind==5 || p.kind==6 || !cell_visible(p.x,p.y) {continue}
		if !p.effect && p.native.flags&2!=0 || p.effect && (p.kind==8 || p.kind==9) && p.effect_ticks==0 {continue}
		draw_projectile_sprite(r,p)
	}
}

draw_projectile_sprite :: proc(r: ^sdl.Renderer,p: Projectile) {
	building_sprites:=graphics_world_atlas(building_sprites)
	direction:=p.direction;flip:sdl.FlipMode=.NONE
	if direction>4 {direction=8-direction;flip=.HORIZONTAL}
	kind:=p.native.kind
	if p.effect {kind=p.kind}
	name:=projectile_sprite(kind);if name=="" {return}
	frame_index:=p.native.animation.frame
	if p.effect {frame_index=p.effect_animation.frame}
	if p.native.kind!=7 {frame_index+=direction}
	key:=fmt.tprintf("common/other/%s.grp/%s_%d",name,name,frame_index)
	if frame,ok:=building_sprites.frames[key];ok {
		scale:=f32(TILE)/340
		record:=building_sprites.records[key]
		x_offset:=f32(record.spriteSourceSize.x)*scale
		if flip==.HORIZONTAL {x_offset=f32(record.sourceSize.w-record.spriteSourceSize.x-record.frame.w)*scale}
		dst:=sdl.FRect{p.x*TILE-camera_x-f32(record.sourceSize.w)*scale/2+x_offset,p.y*TILE-camera_y-f32(record.sourceSize.h)*scale/2+f32(record.spriteSourceSize.y)*scale,frame.w*scale,frame.h*scale}
		if graphics_classic {dst=graphics_classic_destination(record,p.x*TILE-camera_x,p.y*TILE-camera_y,flip)}
		_ = sdl.RenderTextureRotated(r,building_sprites.texture,&frame,&dst,0,nil,flip)
	}
}

draw_map_details :: proc(r: ^sdl.Renderer) {
	for y in 0..<MAP_H {for x in 0..<MAP_W {
		index:=y*MAP_W+x
		if !explored[index] {continue}
		px,py:=f32(x*TILE)-camera_x,f32(y*TILE)-camera_y
		if px < -TILE || py < -TILE || px > f32(WORLD_W) || py > WINDOW_H-HUD_H {continue}
		if road_cells[index] {draw_detail_tile(r,connection_tile(x,y,false),px,py)}
		if wall_health[index]>0 {draw_detail_tile(r,connection_tile(x,y,true),px,py)}
	}}
}

connection_tile :: proc(x,y: int,wall: bool) -> int {
	return int(terrain_tiles[y*MAP_W+x]&0x7ff)
}

draw_detail_tile :: proc(r: ^sdl.Renderer,tile: int,px,py: f32) {
	terrain_atlas,terrain_frames:=graphics_terrain()
	if terrain_atlas==nil || tile<0 || tile>=len(terrain_frames) || terrain_frames[tile].w<=0 {return}
	src:=terrain_frames[tile];dst:=sdl.FRect{px,py,TILE,TILE}
	_ = sdl.RenderTexture(r,terrain_atlas,&src,&dst)
}

draw_fog :: proc(r: ^sdl.Renderer) {
	terrain_atlas,terrain_frames:=graphics_terrain()
	for y in 0..<MAP_H {for x in 0..<MAP_W {
		index:=y*MAP_W+x
		px,py:=f32(x*TILE)-camera_x,f32(y*TILE)-camera_y
		if px < -TILE || py < -TILE || px > f32(WORLD_W) || py > WINDOW_H-HUD_H {continue}
		if net_session_active && net_lobby.match_started && explored[index] && !visible[index] {
   // The eight-player extension darkens explored terrain outside current
   // sight, but must still draw the native shroud edge over that terrain.
    _=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_BLEND);_=sdl.SetRenderDrawColor(r,0,0,0,160)
    fill(r,px,py,TILE,TILE);_=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_NONE)
  }
		state:=native_fog_team_state(index,local_player_team)
		if state==0 {continue}
		// 00511c10 shares DAT_00749084 with terrain rendering (00511d10).
		// In HD mode these are bgs_{Forest,Swamp,Dung} entries, not the
		// separate 16px classic atlas used by the native minimap path.
		fog_frame:=int(state);if state==10 {fog_frame=0}
		if terrain_atlas!=nil && fog_frame>=0 && fog_frame<len(terrain_frames) && terrain_frames[fog_frame].w>0 {
			src:=terrain_frames[fog_frame];dst:=sdl.FRect{px,py,TILE,TILE}
			_ = sdl.RenderTexture(r,terrain_atlas,&src,&dst)
		} else {
			alpha:u8=255;if state<10 {alpha=160}
			_ = sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_BLEND)
			_ = sdl.SetRenderDrawColor(r,0,0,0,alpha);fill(r,px,py,TILE,TILE)
			_ = sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_NONE)
		}
	}}
}

// Damage and projectile release occur only on bytecode opcode nine.
execute_unit_attack :: proc(u: ^Unit,source: int) {
	if u.kind>=0 && u.kind<32 && ORIGINAL_ATTACK_TYPE[u.kind]!=12 {
		if u.kind>=10 && u.kind<=14 {
			cost:=f32(5 if native_player_control(u.team)==0 else 1)
			if u.mana<cost {return};u.mana-=cost
		}
		if !projectile_slot_available() {return}
		damage:=combat_damage(u^,u.order_target,u.building_target)
		tx,ty:=u.target_x+0.5,u.target_y+0.5
		if u.order_target>=0 && u.order_target<len(units) {
			// 004dce50 aims at the target's current sprite position plus its
			// center offset, rather than the already-committed logical tile.
			target:=units[u.order_target];tx,ty=target.x+0.5,target.y+0.5
		}
		if u.building_target>=0 {b:=buildings[u.building_target];tx,ty=b.x+f32(b.footprint)/2,b.y+f32(building_height(b))/2}
		if u.wall_target>=0 {tx,ty=f32(u.wall_target%MAP_W)+0.5,f32(u.wall_target/MAP_W)+0.5}
		kind:=int(ORIGINAL_ATTACK_TYPE[u.kind])
		launch_projectile(Projectile{x=u.x+0.5,y=u.y+0.5,target_x=tx,target_y=ty,damage=damage,speed=1,team=u.team,target=u.order_target,building=u.building_target,wall=u.wall_target,kind=kind,source=source,direction=int(u.direction),active=true})
	} else {
		damage:=combat_damage(u^,u.order_target,u.building_target)
		if u.wall_target>=0 {damage=f32(native_wall_damage(int(damage)))}
		apply_hit(u.order_target,u.building_target,u.wall_target,damage,source)
	}
}

// Production and research are dispatched at the building's shared entity slot.
update_native_building :: proc(index: int,dt: f32) {
    b:=&buildings[index]
    if b.native_ai_reserved {native_ai_reserved_building_tick(b,dt);return}
    if b.health<=0 {update_native_building_death(index,dt);return}
    if native_startup_wait(&b.native_startup_delay,&b.native_startup_clock,dt) {return}
	if update_native_building_wall(b,dt) {return}
    if len(b.queue)==0 && b.research=="" {
	update_native_ai_building(index,dt)
	return
	}
	if b.health <= 0 { return }
	if b.max_health == 0 { b.max_health = original_max_health(b.kind) }
	if b.constructing {return} else if b.research!="" {
		if !b.research_counter.active {
			if native_building_pending_production(b,dt) {
				cancel:=b.research_counter.cancel_requested
				// Order 16 uses state 2 in 0070bf90; training order 15 uses 5.
				b.research_counter=native_production_begin(b.kind,research_counter_limit(b.research),2)
				b.research_counter.cancel_requested=cancel
			}
			return
		}
		completed:=native_production_tick(&b.research_counter)
		b.research_time=min(b.research_duration,native_production_elapsed(b.research_counter))
		if completed {
			b.native_ai_idle=native_animation_begin(b.kind,2,b.research_counter.script.frame);b.native_ai_clock=0
			if b.research_counter.cancel_requested {
				// 004dfc00 refunds the current native price, even for free AI work.
				native_production_refund(b.team,native_research_price(b.team,b.research)*3/4,0)
				b.research="";b.research_time=0;b.research_counter={}
				return
			}
			finish_research(b.team,b.research)
			b.research="";b.research_time=0;b.research_counter={};message("Research complete")
		}
	} else if len(b.queue) > 0 {
		if !b.training_counter.active {
			if native_building_pending_production(b,dt) {
				cancel:=b.training_counter.cancel_requested
				b.training_counter=native_production_begin(b.kind,int(ORIGINAL_BUILD_TICKS[b.queue[0]]))
				b.training_counter.cancel_requested=cancel
			}
			return
		}
		completed:=native_production_tick(&b.training_counter)
		b.queue_time=native_production_elapsed(b.training_counter)
		if completed {
			b.native_ai_idle=native_animation_begin(b.kind,2,b.training_counter.script.frame);b.native_ai_clock=0
			if b.training_counter.cancel_requested {
				gold,wood,_:=unit_cost(b.queue[0])
				native_production_refund(b.team,gold*3/4,wood*3/4)
				ordered_remove(&b.queue,0);b.queue_time=0;b.training_counter={};b.native_ai_free_training=false
				return
			}
			point,available := native_spawn_location(int(b.x),int(b.y),b.footprint,building_height(b^))
			if available && entity_slot_available() {
				kind := b.queue[0]
				new_unit := Unit{entity_id=allocate_entity_id(),native_slot=native_allocate_entity_slot(),x=point.x,y=point.y,target_x=point.x,target_y=point.y,team=b.team,kind=kind,native_sound_id=0,sprite_name=sprite_for_kind(kind),order_target=-1,building_target=-1,wall_target=-1,gather_index=-1,mine_index=-1}
				configure_unit(&new_unit)
				new_unit.native_callback_order,new_unit.native_callback_suborder=2,31
				new_unit.native_idle_script=native_animation_begin(kind,2)
				native_spawn_rng(&new_unit);append(&units,new_unit);native_unit_grid_register(&units[len(units)-1]);native_score_register_unit(&units[len(units)-1])
				if server_worker_mode {server_record_player_sound(17,b.team,b.x,b.y)} else if b.team==0 {native_scenario_message(17)}
			} else {
				// 004dfa90 refunds the full price if creation cannot find a cell.
				// The native refund is unconditional, including free computer training.
				gold,wood,_:=unit_cost(b.queue[0])
				if !network_active && friendly(b.team) {player_gold+=gold;player_wood+=wood
				} else {team_gold[b.team]+=gold;team_wood[b.team]+=wood}
				if friendly(b.team) {message("Cannot create unit: no free ground around the building")}
			}
			ordered_remove(&b.queue,0);b.queue_time=0;b.training_counter={};b.native_ai_free_training=false
		}
	}
}
