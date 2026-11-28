package warcraft1

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:math"
import "core:strings"

native_parity_audio_recording: bool
native_parity_audio_events: [dynamic]int
native_record_parity_audio :: proc(id: int) {
	if native_parity_audio_recording {append(&native_parity_audio_events,id)}
}

Native_Interaction_Actor :: struct {kind: int,start,goal: [2]int,carrying: bool,team: u8,mana,health,extra_idle_wait: int}
Native_Interaction_Producer :: struct {kind: int,team: u8,position: [2]int}
Native_Interaction_Focus :: struct {anchor: [2]int,sector_timer: u16,attack_timer: u32,quotas: [OWNER_CAPACITY]u16}
Native_Interaction_Spawn :: struct {
	slot,kind,team,health,mana,counter: int,
	pixels,logical: [2]int,
	pc,wait,frame,direction,order: int,
}
Native_Interaction_Production :: struct {order,pc,wait,frame: int,busy,cancel,reserved,constructing: bool,countdown,progress,limit,gold,wood,timer,health,owned,owner,reserve_timer,build_wait,build_progress,contained: int,upgrades: [10]u8,tiles,flags: [16]u16}
Native_Interaction_Combat :: struct {health,mana: int,primary,secondary: u32,ai_flags: u16,invisible,protection,mana_timer,lifetime_counter: int}
Native_Interaction_Resource :: struct {
	contained: bool,
	cargo,reserve,gold,harvested,score,wood,wood_harvested,chops: int,
	health,primary: int,
	tree_tiles: [9]u16,
}
Native_Interaction_Action :: struct {tick,actor,producer: int,kind: string,goal: [2]int,order: u8,target,value: int,targeted: bool,members: [dynamic]int}
Native_Interaction_Effect :: struct {slot,kind,stage: int,pixels: [2]int,pc,wait,frame,counter: int}
Native_Interaction_Frame :: struct {
	tick: int,
	actors: [dynamic]Native_Movement_Parity_Frame,
	random_state: u32,
	wind: [2]int,
	resource: Native_Interaction_Resource,
	workers: [dynamic]Native_Interaction_Resource,
	resource_tiles,resource_flags: [dynamic]u16,
	combat: [dynamic]Native_Interaction_Combat,
	audio_events: [dynamic]int,
	sound_state: u32,
	focus: Native_Interaction_Focus,
	spawned: [dynamic]Native_Interaction_Spawn,
	production: Native_Interaction_Production,
	producers: [dynamic]Native_Interaction_Production,
	reserved_pool_count: int,
	entity_slots: [dynamic]int,
	effects: [dynamic]Native_Interaction_Effect,
	food_used,food_limit: [2]int,
	score,units_lost,buildings_lost: [OWNER_CAPACITY]int,
	score_pool: int,
}
Native_Interaction_Case :: struct {
	name: string,
	actors: [dynamic]Native_Interaction_Actor,
	blocked: [dynamic][2]int,
	worker_cycle: bool,
	shared_workers: bool,
	resource_cells: [dynamic][2]int,
	resource_targets: bool,
	network_humans: bool,
	occupied_slots: int,
	decaying_slot: bool,
	effect_trace: bool,
	entity_trace: bool,
	occupied_effects: int,
	lumber: bool,
	battle: bool,
	audio_trace: bool,
	reserve: int,
	actions: [dynamic]Native_Interaction_Action,
	forest_points: [dynamic][2]int,
	research: [dynamic][2]int,
	focus_schedule: bool,
	status_timers: bool,
	spawn_trace: bool,
	production: bool,
	production_kind: int,
	producer_first: bool,
	food_trace,construction,score_trace: bool,
	initial_food_used,initial_food_limit: [2]int,
	extra_producers: [dynamic]Native_Interaction_Producer,
	research_trace: bool,
	production_team: u8,
	ai_production: bool,
	production_death: bool,
	production_rebuild: bool,
	worker_rebuild: bool,
	rebuild_gold: int,
	rebuild_wood: int,
	frames: [dynamic]Native_Interaction_Frame,
}
Native_Interaction_Result :: struct {
	name: string,
	passed: bool,
	matched_ticks,total_ticks,first_actor: int,
	expected,actual: Native_Interaction_Frame,
}

// Project Odin's separate action scripts onto the native record's single
// animation PC/wait/frame. Comparison is by state, not by Odin's storage.
native_parity_actor_frame :: proc(index,tick: int) -> Native_Movement_Parity_Frame {
	u:=units[index];cell:=unit_ground_cell(u)
	animation:=native_unit_animation_state(u)
	order:=int(u.native_callback_order)
	if u.order_transition.active && u.order_transition.callback_order!=0 {order=int(u.order_transition.callback_order)}
	occupied,claimed:=0,0
	for flags in terrain_flags {if flags&0x100!=0 {occupied+=1}}
	for owner,owner_cell in native_unit_grid_owner {
		if native_occupancy_owner_kind[owner_cell]==NATIVE_OCCUPANT_UNIT && owner==u.native_slot {claimed+=1}
	}
	return Native_Movement_Parity_Frame{
		tick=tick,pixels={int(u.x*16),int(u.y*16)},logical=unit_ground_point(u),
		pc=animation.pc,wait=animation.wait,frame=animation.frame,cursor=u.native_path_cursor,
		direction=int(u.direction),order=order,occupied_cells=occupied,claimed_cells=claimed,
		owns_cell=native_occupancy_owner_kind[cell]==NATIVE_OCCUPANT_UNIT && native_unit_grid_owner[cell]==u.native_slot,
		occupancy_bit=terrain_flags[cell]&0x100!=0,
	}
}

native_parity_entity_slot :: proc(id: u32) -> u32 {
	if id==0 {return 0}
	for u in units {if u.entity_id==id {return u32(u.native_slot)}}
	for b in buildings {if b.entity_id==id {return u32(b.native_slot)}}
	for m in mines {if m.entity_id==id {return u32(m.native_slot)}}
	return 0
}

native_parity_resource_frame :: proc(index,reserve: int,owner: u8,lumber,targets: bool) -> Native_Interaction_Resource {
	u:=units[index]
	gold,wood:=team_gold[owner],team_wood[owner]
	if !network_active && friendly(owner) {gold,wood=player_gold,player_wood}
	state:=Native_Interaction_Resource{contained=u.resource_inside || u.death_hidden,cargo=u.carried_gold,reserve=reserve,gold=gold,harvested=team_gold_harvested[owner],score=team_score[owner]}
	if targets {
		state.health=int(u.health)
		primary:u32=0
		if u.mine_index>=0 && (u.mining || u.death_phase>0) {primary=mines[u.mine_index].entity_id}
		if u.native_worker_return.active && (u.mining || u.gathering) {primary=u.native_worker_return.depot_id}
		if u.resource_inside && u.resource_deposit {primary=buildings[u.resource_target].entity_id}
		if u.building_target>=0 {primary=buildings[u.building_target].entity_id}
		state.primary=int(native_parity_entity_slot(primary))
	}
	if lumber {
		state.cargo=u.carried_gold+u.carried_wood;state.wood=wood;state.wood_harvested=team_wood_harvested[owner];state.chops=u.harvest_ticks
		for y in 9..<12 {for x in 10..<13 {state.tree_tiles[(y-9)*3+x-10]=terrain_tiles[y*MAP_W+x]}}
	}
	return state
}

run_native_interaction_parity_check :: proc(case_prefix: string="",fixture_path: string="analysis/native_interaction_parity.json") -> bool {
	load_animation_script()
	bytes,err:=os.read_entire_file(fixture_path,context.allocator)
	if err!=nil {fmt.println("FAIL reading interaction fixtures; run python tools/trace_native_interaction_parity.py");return false}
	defer delete(bytes)
	fixture: struct {format_version: int,source_sha256,script_sha256,dispatcher: string,stubs: [dynamic]string,cases: [dynamic]Native_Interaction_Case}
	if decode_error:=json.unmarshal(bytes,&fixture);decode_error!=nil {fmt.println("FAIL decoding interaction fixtures",decode_error);return false}
	if fixture.format_version!=1 || fixture.dispatcher!="0050a2f0" || len(fixture.cases)==0 {fmt.println("FAIL invalid interaction fixture metadata");return false}
	defer {
		for example in fixture.cases {
			for frame in example.frames {delete(frame.actors);delete(frame.combat);delete(frame.audio_events);delete(frame.spawned);delete(frame.effects);delete(frame.producers);delete(frame.workers);delete(frame.resource_tiles);delete(frame.resource_flags);delete(frame.entity_slots)}
			delete(example.resource_cells)
			for action in example.actions {delete(action.members)}
			delete(example.frames);delete(example.actors);delete(example.blocked);delete(example.actions);delete(example.forest_points);delete(example.research);delete(example.extra_producers)
		}
		delete(fixture.cases);delete(fixture.stubs)
	}
	results:=make([dynamic]Native_Interaction_Result)
	defer delete(results)
	failures,total:=0,0
	defer {native_parity_audio_recording=false;delete(native_parity_audio_events);native_parity_audio_events=nil}
	for example in fixture.cases {
		if !strings.has_prefix(example.name,case_prefix) {continue}
		for viewer in 0..<(2 if example.network_humans else 1) {
		native_parity_audio_recording=example.audio_trace
		if len(example.frames)==0 || len(example.actors)==0 {fmt.println("FAIL empty interaction case",example.name);return false}
		clear(&units);clear(&buildings);clear(&mines);clear(&projectiles)
		next_entity_id=u32(len(example.actors)+1)
		terrain_flags={};terrain_tiles={};wall_health={};road_cells={};native_unit_grid_initialized=false
		current_scenario={};current_scenario.control_types={0,1,1,1,2,2,2,2,2};current_scenario.objective_flags=1
		for upgrade in example.research {current_scenario.upgrades[upgrade.x][upgrade.y]=1}
		mission_result=0;paused=false;network_active=false;local_player_team=0
		if example.network_humans {
			network_active=true;current_scenario.control_types={0,0,2,2,2,2,2,2,2};net_runtime.simulation_tick=0
			local_player_team=u8(viewer)
		}
		mission_elapsed=0;campaign_check_ticks=-1000000;ai_clock=0;mounted_level=0
		weapon_level,armor_level,ranged_level=0,0,0;native_score_pool=0
		native_ai_focus=Native_AI_Focus{sector_timer=60000,attack_timer=60000}
		if example.focus_schedule {
			current_scenario.objective_flags=0x85
			native_ai_focus=Native_AI_Focus{anchor={-1,-1},sector_timer=1,attack_timer=3,quotas={0,1,0,0,0,0,0,0,0}}
		}
		native_game_random_state=1;native_wind_x=0;native_wind_y=0;native_fog_reset()
		native_sound_random_state=1
		native_depot_ids={};native_depot_anchors={}
		native_ai_tree_search_start={};native_ai_tree_search_end={};native_ai_base_anchor={}
		player_gold,player_wood=0,0;team_gold={};team_wood={}
		team_gold_harvested={};team_wood_harvested={};team_score={}
		if !load_native_terrain_tables() {fmt.println("FAIL loading native terrain tables");return false}
		for point in example.blocked {terrain_flags[native_cell(point)]=0x80}
		for spec,index in example.actors {
			u:=Unit{entity_id=u32(index+1),native_slot=u16(index+1+int(example.producer_first)),kind=spec.kind,team=spec.team,
				x=f32(spec.start.x),y=f32(spec.start.y),target_x=f32(spec.goal.x),target_y=f32(spec.goal.y),
				order_target=-1,building_target=-1,mine_index=-1,gather_index=-1,move_order=true}
			configure_unit(&u);u.direction=2;u.native_callback_order=3;u.native_callback_suborder=31
			if spec.health>0 {u.health=f32(spec.health)}
			if spec.mana>0 || spec.kind>=10 && spec.kind<=14 {u.mana=f32(spec.mana)}
			if spec.carrying {u.carried_gold=100}
			if example.battle {u.move_order=false;u.native_callback_order=2;u.native_idle_script=native_animation_begin(u.kind,2);u.native_idle_script.wait+=spec.extra_idle_wait}
			append(&units,u)
		}
		if example.production {
			kind:=example.production_kind;if kind==0 {kind=34}
			widths,heights:=NATIVE_SPAWN_FOOTPRINT_WIDTH,NATIVE_SPAWN_FOOTPRINT_HEIGHT
			append(&buildings,Building{entity_id=u32(len(example.actors)+1),native_slot=1 if example.producer_first else u16(len(example.actors)+1),kind=kind,team=example.production_team,x=10,y=10,health=800,max_health=800,footprint=int(widths[kind]),height=int(heights[kind]),builder=-1,native_ai_idle=native_animation_begin(kind,2),native_ai_rebuild=example.production_rebuild})
			next_entity_id=u32(len(example.actors)+2);player_gold,player_wood=1000,1000
			if example.research_trace {player_gold=5000}
			if example.production_team!=0 {team_gold[example.production_team]=player_gold;team_wood[example.production_team]=player_wood;player_gold,player_wood=0,0}
			if example.ai_production {buildings[0].native_ai_timer=1;current_scenario.ai_production_periods[kind-32]=60000;current_scenario.allowed=1}
			if example.worker_rebuild {
				b:=&buildings[0];b.health=0;b.native_ai_reserved=true;b.native_ai_reserve_timer=1;b.death.phase=2;b.death.script=native_animation_begin(kind,0)
				gold:=example.rebuild_gold;if gold==0 {gold=5000}
				wood:=example.rebuild_wood;if wood==0 {wood=1000}
				team_wood[example.production_team]=wood
				team_gold[example.production_team]=gold;current_scenario.ai_production_periods[kind-32]=60000
			}
			if example.construction {
				b:=&buildings[0];b.health=original_max_health(kind);b.max_health=b.health
				b.constructing=true;b.build_wait=10;b.native_startup_delay=u8(native_game_rand15()&7)
			}
		}
		if example.network_humans && example.production {
			team_gold[example.production_team]=1000;team_wood[example.production_team]=1000
		}
		for spec in example.extra_producers {
			slot:=len(example.actors)+len(buildings)+1
			widths,heights:=NATIVE_SPAWN_FOOTPRINT_WIDTH,NATIVE_SPAWN_FOOTPRINT_HEIGHT
			append(&buildings,Building{entity_id=u32(slot),native_slot=u16(slot),kind=spec.kind,team=spec.team,x=f32(spec.position.x),y=f32(spec.position.y),health=800,max_health=800,footprint=int(widths[spec.kind]),height=int(heights[spec.kind]),builder=-1,native_ai_idle=native_animation_begin(spec.kind,2)})
			next_entity_id=u32(slot+1);team_gold[spec.team]=1000;team_wood[spec.team]=1000
		}
		if example.worker_cycle {
			reserve:=example.reserve;if reserve==0 {reserve=1000}
			mine_slot:=len(example.actors)+1
			if !example.lumber {append(&mines,Mine{entity_id=u32(mine_slot),native_slot=u16(mine_slot),x=11,y=10,team=4,health=25500,max_health=25500,gold=reserve})}
			depot_count:=0
			for team in 0..<2 {
				kind:=-1;for spec in example.actors {if int(spec.team)==team {kind=40+spec.kind%2;break}}
				if kind<0 {continue}
				slot:=mine_slot+1+depot_count;y:=10+depot_count*10
				append(&buildings,Building{entity_id=u32(slot),native_slot=u16(slot),x=3,y=f32(y),team=u8(team),kind=kind,health=1200,max_health=1200,footprint=3,height=3,builder=-1})
				native_depot_ids[team]=u32(slot);native_depot_anchors[team]={3,y};depot_count+=1
			}
			next_entity_id=u32(mine_slot+1+depot_count)
			if example.lumber {
				if len(example.forest_points)==0 {terrain_tiles[10*MAP_W+11]=u16(native_tree_base);terrain_flags[10*MAP_W+11]=0x80
				} else {for point in example.forest_points {terrain_tiles[native_cell(point)]=u16(native_tree_base);terrain_flags[native_cell(point)]=0x80}}
			}
			for index in 0..<(len(example.actors) if example.shared_workers else 1) {
				if example.lumber {native_set_worker_harvest(&units[index],native_cell(example.actors[index].goal),-1)
				} else {native_set_worker_harvest(&units[index],-1,0)}
			}
		}
		if example.occupied_slots>0 {
			first:=len(example.actors)+len(buildings)
			next_entity_id=u32(first+example.occupied_slots+1)
			for index in first..<first+example.occupied_slots {
				if example.decaying_slot && index==first+example.occupied_slots-1 {
					u:=Unit{entity_id=u32(index+1),native_slot=u16(index+1),kind=24,team=0,x=30,y=30,target_x=30,target_y=30,order_target=-1,building_target=-1,mine_index=-1,gather_index=-1}
					configure_unit(&u);u.health=6;u.mana=1;u.direction=2;u.native_callback_order=2;u.native_callback_suborder=31;u.native_idle_script=native_animation_begin(24,2)
					append(&units,u);continue
				}
				append(&units,Unit{entity_id=u32(index+1),native_slot=u16(index+1),kind=0,team=4,health=0,death_phase=3,native_ai_reserved=true,native_ai_reserve_timer=65535})
			}
		}
		native_unit_grid_rebuild()
		if example.effect_trace {ensure_native_building_fires()}
		for index in 0..<example.occupied_effects {
			animation:=native_projectile_animation(8,0);animation.wait=255
			launch_projectile(Projectile{kind=8,effect=true,active=true,x=50,y=50,target_x=50,target_y=50,target=-1,building=-1,wall=-1,source=-1,effect_animation=animation})
		}
		update_visibility()
		if example.score_trace {
			team_score={300,300,300,300,300,0,0,0,0};native_score_pool=120;native_score_cap=1500
			reset_native_score_stats()
			// Reserved pool fillers are not registered live entities in the PE.
			for &u in units {if !u.native_ai_reserved {native_score_register_unit(&u)}}
			for &b in buildings {native_score_register_building(&b)}
		}
		if example.food_trace {
			for team in 0..<2 {
				if network_population_used(u8(team))!=example.initial_food_used[team] || network_population_limit(u8(team))!=example.initial_food_limit[team] {fmt.println("FAIL initial food",example.name,team);return false}
			}
		}
		result:=Native_Interaction_Result{name=example.name,passed=true,total_ticks=len(example.frames),first_actor=-1}
		if example.network_humans {result.name=fmt.tprintf("%s/viewer-%d",example.name,viewer)}
		for expected,frame_index in example.frames {
			clear(&native_parity_audio_events)
			if expected.tick!=frame_index+1 || len(expected.actors)!=len(example.actors) {fmt.println("FAIL malformed interaction frame",example.name);return false}
			for action in example.actions {
				if action.tick!=expected.tick {continue}
				switch action.kind {
				case "group_move":
					points:=native_group_coordinate_targets(action.members[:],action.goal)
					for member in action.members {
						if !unit_accepts_orders(units[member]) {continue}
						point:=native_group_coordinate_target(points[:],member,action.goal)
						stop_unit(&units[member],true);native_set_coordinate_move(&units[member],point)
						native_group_order_queued(&units[member])
					}
				case "group_stop":
					for member in action.members {if unit_accepts_orders(units[member]) {stop_unit(&units[member])}}
				case "group_attack":
					for member in action.members {
						if !unit_accepts_orders(units[member]) {continue}
						unit:=&units[member];native_queue_entity_attack(unit,action.target,-1)
						native_group_order_queued(unit)
					}
				case "group_harvest", "group_return", "group_repair", "group_context":
					points:=native_group_coordinate_targets(action.members[:],action.goal)
					for member in action.members {
						if !unit_accepts_orders(units[member]) {continue}
						unit:=&units[member]
						if example.network_humans {
							packet:=Net_Packet{kind=.Command,player=unit.team,entity=unit.entity_id}
							if action.kind=="group_harvest" || action.kind=="group_context" {
								packet.command=.Harvest
								if example.lumber {
									point:=action.goal
									if action.kind=="group_harvest" {point=native_group_coordinate_target(points[:],member,action.goal);packet.flags=NET_FOREST_GROUP_TARGET;packet.argument=u32(native_cell(action.goal))}
									packet.x,packet.y=i32(point.x),i32(point.y)
								} else {m:=mines[0];packet.argument=m.entity_id;packet.x,packet.y=i32(m.x),i32(m.y)}
							} else if action.kind=="group_return" {packet.command=.Return_Goods
							} else {packet.command=.Repair;packet.argument=buildings[action.producer].entity_id;packet.flags=NET_TARGET_IS_BUILDING}
							// Round-trip the real grouped wire representation before applying
							// the command; these comparisons do not open a live connection.
							batch:=packet;batch.action_count=1
							batch.actions[0]=Net_Action{command=packet.command,flags=packet.flags,entity=packet.entity,x=packet.x,y=packet.y,argument=packet.argument}
							encoded,encoded_ok:=net_encode_packet(batch)
							decoded,decoded_ok:=net_decode_packet(encoded[:])
							if !encoded_ok || !decoded_ok || decoded.actions[0]!=batch.actions[0] || packet.player==1 && !net_host_authorize(decoded) {fmt.println("FAIL worker command encoding/admission",example.name,expected.tick,member);return false}
							if !net_apply_command(decoded) {fmt.println("FAIL worker command application",example.name,expected.tick,member);return false}
							continue
						}
						if action.kind=="group_harvest" || action.kind=="group_context" {
							if example.lumber {
								point:=native_group_coordinate_target(points[:],member,action.goal)
								if action.kind=="group_context" {point=action.goal}
								native_queue_worker_harvest(unit,native_cell(point),-1)
							} else {native_queue_worker_harvest(unit,-1,0)}
						} else if action.kind=="group_return" {native_queue_worker_return(unit)
						} else {native_queue_worker_repair(unit,action.producer)}
					}
				case "stop":stop_unit(&units[action.actor])
				case "move":stop_unit(&units[action.actor],true);native_set_coordinate_move(&units[action.actor],action.goal)
				case "cast":
					point:=action.goal;target_id:u32=0
					if action.targeted {target:=units[action.target];point=unit_ground_point(target);target_id=target.entity_id}
					native_queue_spell(&units[action.actor],action.order,point,target_id)
				case "mana":units[action.actor].mana=f32(action.value)
				case "kill":units[action.actor].health=0;begin_native_unit_death(&units[action.actor])
				case "hit":apply_hit(action.target,-1,-1,f32(action.value),action.actor)
				case "train":
					b:=&buildings[action.producer];gold,wood,_:=unit_cost(action.value)
					if network_active {team_gold[b.team]-=gold;team_wood[b.team]-=wood} else {player_gold-=gold;player_wood-=wood}
					append(&b.queue,action.value);b.training_counter={}
				case "cancel_train":native_cancel_training(&buildings[action.producer])
				case "research":
					for slot,index in NET_RESEARCH_SLOTS {
						if slot!=action.value {continue}
						b:=&buildings[0];name:=NET_RESEARCH_ACTIONS[index]
						cost:=native_research_price(b.team,name)
						player_gold-=cost;b.research=name;b.research_cost=cost;b.research_duration=native_production_duration(b.kind,research_counter_limit(name),2);b.research_time=0;b.research_counter={}
						break
					}
				case "cancel_research":native_cancel_research(&buildings[0])
				case "destroy_mine":mines[0].health=0;update_native_mine_death(0,0)
				case "destroy_depot":buildings[0].health=0;begin_native_building_death(0)
				case "destroy_producer":buildings[0].health=0;begin_native_building_death(0)
				case "producer_health":buildings[0].health=f32(action.value)
				case "owner_gold":
					if example.production_team==0 {player_gold=action.value} else {team_gold[example.production_team]=action.value}
				case "owner_wood":
					if example.production_team==0 {player_wood=action.value} else {team_wood[example.production_team]=action.value}
				case "unblock":terrain_flags[native_cell(action.goal)]&=~u16(0x80)
				case "block":terrain_flags[native_cell(action.goal)]|=0x80
				case "assist":
					producer:=0;for b,index in buildings {if b.native_slot==u16(len(example.actors)+1) && b.health>0 {producer=index}}
					stop_unit(&units[action.actor],true);units[action.actor].repair_target=producer
					units[action.actor].native_callback_order,units[action.actor].native_callback_suborder=3,14
				}
			}
			update_simulation(ANIMATION_TICK)
			actual:=Native_Interaction_Frame{tick=expected.tick,random_state=native_game_random_state,wind={native_wind_x,native_wind_y}}
			if example.entity_trace {
				actual.entity_slots=make([dynamic]int,0,200,context.temp_allocator)
				used:=native_entity_slots_used()
				for occupied,index in used {if occupied {append(&actual.entity_slots,index+1)}}
			}
			if example.food_trace {
				for team in 0..<2 {actual.food_used[team]=network_population_used(u8(team));actual.food_limit[team]=network_population_limit(u8(team))}
			}
			if example.score_trace {actual.score=team_score;actual.score_pool=native_score_pool;actual.units_lost=native_score_units_lost;actual.buildings_lost=native_score_buildings_lost}
			if example.occupied_slots>0 {for u in units {if u.native_ai_reserved {actual.reserved_pool_count+=1}}}
			if example.effect_trace {
				actual.effects=make([dynamic]Native_Interaction_Effect,0,100,context.temp_allocator)
				for p,slot in projectiles {
					if !p.active {continue}
					animation:=p.native.animation;stage:=p.native.state;counter:=0
					if p.effect {
						animation=p.effect_animation
						switch p.kind {
						case 3:stage=3 if p.effect_ticks!=0 else 0;counter=p.effect_hits
						case 4:stage=4 if p.effect_hits!=0 else 0;counter=p.effect_ticks
						case 8,9:stage=5 if p.effect_ticks!=0 else 0
						}
					}
					append(&actual.effects,Native_Interaction_Effect{slot,p.kind,stage,{int(math.round(p.x*16)),int(math.round(p.y*16))},animation.pc,animation.wait,animation.frame,counter})
				}
			}
			if example.focus_schedule {actual.focus=Native_Interaction_Focus{native_ai_focus.anchor,native_ai_focus.sector_timer,native_ai_focus.attack_timer,native_ai_focus.quotas}}
			if example.audio_trace {
				actual.sound_state=native_sound_random_state
				actual.audio_events=make([dynamic]int,len(native_parity_audio_events),context.temp_allocator)
				copy(actual.audio_events[:],native_parity_audio_events[:])
			}
			if example.battle {
				actual.combat=make([dynamic]Native_Interaction_Combat,len(example.actors),context.temp_allocator)
				for u,index in units[:len(example.actors)] {
					primary:u32=0;if u.order_target>=0 {primary=units[u.order_target].entity_id}
					if u.building_target>=0 {primary=buildings[u.building_target].entity_id}
					if u.repair_target>=0 {primary=buildings[u.repair_target].entity_id}
					if u.construction_target>=0 {primary=buildings[u.construction_target].entity_id}
					if u.order_transition.active && u.order_transition.attack && !u.order_transition.suppress_attack && u.order_transition.target>=0 {primary=units[u.order_transition.target].entity_id}
					if u.order_transition.active && u.order_transition.work && !u.order_transition.suppress_attack && u.order_transition.callback_order==14 && u.order_transition.building>=0 {primary=buildings[u.order_transition.building].entity_id}
					if u.order_transition.active && !u.order_transition.suppress_attack && u.order_transition.spell.target_id!=0 {primary=u.order_transition.spell.target_id}
					actual.combat[index]=Native_Interaction_Combat{health=int(u.health),mana=int(u.mana),primary=native_parity_entity_slot(primary),secondary=native_parity_entity_slot(u.native_secondary_target_id),ai_flags=u.native_ai_flags}
					if example.status_timers {
						actual.combat[index].invisible=int(math.round(u.invisible_seconds/ANIMATION_TICK))
						actual.combat[index].protection=int(math.round(u.invulnerable_seconds/ANIMATION_TICK))
						if u.kind>=10 && u.kind<=14 && u.death_phase<2 {actual.combat[index].mana_timer=u.mana_ticks}
						if u.kind>=0 && u.kind<32 && ORIGINAL_DECAY_TICKS[u.kind]>0 {actual.combat[index].lifetime_counter=int(ORIGINAL_DECAY_TICKS[u.kind])-int(math.round(u.decay_clock/ANIMATION_TICK))}
					}
				}
			}
			if example.spawn_trace {
				actual.spawned=make([dynamic]Native_Interaction_Spawn,0,8,context.temp_allocator)
				for index in native_unit_slot_order() {
					u:=units[index]
					if u.native_ai_reserved || int(u.native_slot)<=len(example.actors)+int(example.producer_first) || u.health<=0 && u.death_phase>=3 && !u.native_release_pending {continue}
					animation:=native_unit_animation_state(u)
					counter:=0
					if u.kind>=0 && u.kind<32 && ORIGINAL_DECAY_TICKS[u.kind]>0 {counter=int(ORIGINAL_DECAY_TICKS[u.kind])-int(math.round(u.decay_clock/ANIMATION_TICK))}
					append(&actual.spawned,Native_Interaction_Spawn{slot=int(u.native_slot),kind=u.kind,team=int(u.team),health=int(u.health),mana=int(u.mana),counter=counter,
						pixels={int(u.x*16),int(u.y*16)},logical=unit_ground_point(u),pc=animation.pc,wait=animation.wait+int(u.native_startup_delay),frame=animation.frame,direction=int(u.direction),order=int(u.native_callback_order)})
				}
			}
			if example.production {
				producer_index:=0
				if example.worker_rebuild {for candidate,index in buildings {if candidate.native_slot==u16(len(example.actors)+1) && (candidate.health>0 || candidate.native_ai_reserved) {producer_index=index}}}
				b:=buildings[producer_index];counter:=b.training_counter;animation:=b.native_ai_idle
				busy:=len(b.queue)>0;order:=2
				if example.research_trace {counter=b.research_counter;busy=b.research!=""}
				if counter.active {animation=counter.script;order=16 if example.research_trace else 15}
				if b.health<=0 {animation=b.death.script;order=1 if b.death.phase<2 else 0}
				if (example.worker_rebuild || example.construction) && b.health>0 {animation.wait+=int(b.native_startup_delay)}
				actual.production=Native_Interaction_Production{order=order,pc=animation.pc,wait=animation.wait,frame=animation.frame,busy=busy,cancel=counter.cancel_requested,gold=player_gold,wood=player_wood}
				// Resource/upgrade snapshots follow the original owner even after
				// release changes the retained entity record's owner to neutral.
				owner:=example.production_team
				if network_active || owner!=0 {actual.production.gold=team_gold[owner];actual.production.wood=team_wood[owner]}
				if example.ai_production {actual.production.timer=b.native_ai_timer}
				if example.production_rebuild {
					actual.production.owner=int(b.team);actual.production.reserved=b.native_ai_reserved
					if b.native_ai_reserved {
						actual.production.reserve_timer=int(b.native_ai_reserve_timer)
						if example.ai_production {actual.production.timer=int(b.native_ai_reserve_timer)}
					}
				}
				if busy {
					actual.production.countdown=counter.wait;actual.production.progress=counter.progress
					actual.production.limit=research_counter_limit(b.research) if example.research_trace else int(ORIGINAL_BUILD_TICKS[b.queue[0]])
					if !counter.active {actual.production.countdown=2;actual.production.progress=1}
				}
				if example.research_trace {
					for slot in 0..<10 {actual.production.upgrades[slot]=current_scenario.upgrades[slot][owner]}
					if b.research!="" {for name,index in NET_RESEARCH_ACTIONS {if name==b.research {actual.production.upgrades[NET_RESEARCH_SLOTS[index]]|=128;break}}}
				}
				if example.production_death {
					actual.production.health=int(b.health)
					for slot,cell in native_unit_grid_owner {if slot==b.native_slot && native_occupancy_owner_kind[cell]==NATIVE_OCCUPANT_BUILDING {actual.production.owned+=1}}
					for y in 0..<building_height(b) {for x in 0..<b.footprint {
						cell:=(int(b.y)+y)*MAP_W+int(b.x)+x;offset:=y*b.footprint+x
						actual.production.tiles[offset]=terrain_tiles[cell];actual.production.flags[offset]=terrain_flags[cell]
					}}
				}
				if example.worker_rebuild || example.construction {
					actual.production.constructing=b.constructing
					if b.constructing {actual.production.build_wait=b.build_wait;actual.production.build_progress=b.build_progress}
					for u in units {
						if u.construction_inside && u.construction_target==producer_index || u.death_hidden && u.building_target==producer_index {actual.production.contained+=1}
					}
				}
			}
			if len(example.extra_producers)>0 {
				actual.producers=make([dynamic]Native_Interaction_Production,0,len(buildings),context.temp_allocator)
				for b in buildings {
					counter:=b.training_counter;animation:=b.native_ai_idle;busy:=len(b.queue)>0;order:=2
					if counter.active {animation=counter.script;order=15}
					state:=Native_Interaction_Production{order=order,pc=animation.pc,wait=animation.wait,frame=animation.frame,busy=busy,cancel=counter.cancel_requested,health=int(b.health),gold=team_gold[b.team],wood=team_wood[b.team]}
					if busy {
						state.countdown=counter.wait;state.progress=counter.progress;state.limit=int(ORIGINAL_BUILD_TICKS[b.queue[0]])
						if !counter.active {state.countdown=2;state.progress=1}
					}
					append(&actual.producers,state)
				}
			}
			if example.worker_cycle {
				reserve:=example.reserve;if reserve==0 {reserve=1000};if !example.lumber {reserve=mines[0].gold}
				actual.resource=native_parity_resource_frame(0,reserve,example.actors[0].team,example.lumber,example.resource_targets)
				if example.shared_workers {
					actual.workers=make([dynamic]Native_Interaction_Resource,len(example.actors),context.temp_allocator)
					for spec,index in example.actors {actual.workers[index]=native_parity_resource_frame(index,reserve,spec.team,example.lumber,true)}
					actual.resource_tiles=make([dynamic]u16,len(example.resource_cells),context.temp_allocator)
					actual.resource_flags=make([dynamic]u16,len(example.resource_cells),context.temp_allocator)
					for cell,index in example.resource_cells {actual.resource_tiles[index]=terrain_tiles[native_cell(cell)];actual.resource_flags[index]=terrain_flags[native_cell(cell)]}
				}
			}
			actual.actors=make([dynamic]Native_Movement_Parity_Frame,len(example.actors),context.temp_allocator)
			for index in 0..<len(example.actors) {actual.actors[index]=native_parity_actor_frame(index,expected.tick)}
			matches:=actual.random_state==expected.random_state && actual.wind==expected.wind && actual.resource==expected.resource && actual.focus==expected.focus && actual.production==expected.production && actual.reserved_pool_count==expected.reserved_pool_count && actual.food_used==expected.food_used && actual.food_limit==expected.food_limit && actual.score==expected.score && actual.score_pool==expected.score_pool && actual.units_lost==expected.units_lost && actual.buildings_lost==expected.buildings_lost
			if actual.sound_state!=expected.sound_state || len(actual.audio_events)!=len(expected.audio_events) {matches=false
			} else {for event,index in actual.audio_events {if event!=expected.audio_events[index] {matches=false;break}}}
			if len(actual.combat)!=len(expected.combat) {matches=false
			} else {for stats,index in actual.combat {if stats!=expected.combat[index] {matches=false;break}}}
			if len(actual.spawned)!=len(expected.spawned) {matches=false
			} else {for spawned,index in actual.spawned {if spawned!=expected.spawned[index] {matches=false;break}}}
			if len(actual.effects)!=len(expected.effects) {matches=false
			} else {for effect,index in actual.effects {if effect!=expected.effects[index] {matches=false;break}}}
			if len(actual.producers)!=len(expected.producers) {matches=false
			} else {for producer,index in actual.producers {if producer!=expected.producers[index] {matches=false;break}}}
			if len(actual.workers)!=len(expected.workers) {matches=false
			} else {for worker,index in actual.workers {if worker!=expected.workers[index] {matches=false;break}}}
			if len(actual.resource_tiles)!=len(expected.resource_tiles) || len(actual.resource_flags)!=len(expected.resource_flags) {matches=false
			} else {for tile,index in actual.resource_tiles {if tile!=expected.resource_tiles[index] || actual.resource_flags[index]!=expected.resource_flags[index] {matches=false;break}}}
			if len(actual.entity_slots)!=len(expected.entity_slots) {matches=false
			} else {for slot,index in actual.entity_slots {if slot!=expected.entity_slots[index] {matches=false;break}}}
			for actor,index in actual.actors {if actor!=expected.actors[index] {matches=false;result.first_actor=index;break}}
			if !matches {
				result.passed=false;result.expected=expected;result.actual=actual;failures+=1
				fmt.printf("FAIL interaction %s tick %d actor %d\n",example.name,expected.tick,result.first_actor)
				if result.first_actor>=0 {fmt.printf("Expected %v\nActual   %v\n",expected.actors[result.first_actor],actual.actors[result.first_actor])}
				fmt.printf("RNG expected=%d actual=%d; wind expected=%v actual=%v\n",expected.random_state,actual.random_state,expected.wind,actual.wind)
				if example.worker_cycle {fmt.printf("Resource expected=%v actual=%v\n",expected.resource,actual.resource)}
				if example.shared_workers {fmt.printf("Workers expected=%v\nActual=%v\nTiles expected=%v actual=%v; flags expected=%v actual=%v\n",expected.workers[:],actual.workers[:],expected.resource_tiles[:],actual.resource_tiles[:],expected.resource_flags[:],actual.resource_flags[:])}
				if example.battle {fmt.printf("Combat expected=%v actual=%v\n",expected.combat[:],actual.combat[:])}
				if example.audio_trace {fmt.printf("Audio expected=%v actual=%v; CRT expected=%d actual=%d\n",expected.audio_events[:],actual.audio_events[:],expected.sound_state,actual.sound_state)}
				if example.focus_schedule {fmt.printf("Focus expected=%v actual=%v\n",expected.focus,actual.focus)}
				if example.spawn_trace {fmt.printf("Spawn expected=%v\nActual=%v\n",expected.spawned[:],actual.spawned[:])}
				if example.entity_trace {fmt.printf("Entity slots expected=%v actual=%v\n",expected.entity_slots[:],actual.entity_slots[:])}
				if example.effect_trace {fmt.printf("Effects expected=%v\nActual=%v\n",expected.effects[:],actual.effects[:])}
				if example.production {fmt.printf("Production expected=%v actual=%v\n",expected.production,actual.production)}
				if example.food_trace {fmt.printf("Food used expected=%v actual=%v; limit expected=%v actual=%v\n",expected.food_used,actual.food_used,expected.food_limit,actual.food_limit)}
				if example.score_trace {fmt.printf("Score expected=%v actual=%v; pool expected=%d actual=%d; losses expected=%v/%v actual=%v/%v\n",expected.score,actual.score,expected.score_pool,actual.score_pool,expected.units_lost,expected.buildings_lost,actual.units_lost,actual.buildings_lost)}
				if len(example.extra_producers)>0 {fmt.printf("Producers expected=%v\nActual=%v\n",expected.producers[:],actual.producers[:])}
				break
			}
			result.matched_ticks+=1;total+=1
		}
		append(&results,result)
		if result.passed {fmt.printf("PASS interaction %s: %d ticks, %d actors\n",result.name,result.matched_ticks,len(example.actors))}
		}
	}
	if len(results)==0 {fmt.println("FAIL no matching interaction cases",case_prefix);return false}
	report_data:=struct {source_sha256,script_sha256: string,results: []Native_Interaction_Result}{fixture.source_sha256,fixture.script_sha256,results[:]}
	report,report_error:=json.marshal(report_data)
	if report_error!=nil {fmt.println("FAIL encoding interaction report");return false}
	defer delete(report)
	report_path:="analysis/odin_interaction_parity_report.json"
	if case_prefix!="" {report_path="analysis/odin_effect_pool_parity_report.json"}
	if case_prefix=="food_" {report_path="analysis/odin_food_lifecycle_parity_report.json"}
	if case_prefix=="resource_shared_" {report_path="analysis/odin_shared_resources_parity_report.json"}
	if case_prefix=="battle_multi_" {report_path="analysis/odin_combined_battles_parity_report.json"}
	if case_prefix=="spell_multi_" {report_path="analysis/odin_concurrent_spells_parity_report.json"}
	if case_prefix=="commands_multi_" {report_path="analysis/odin_group_orders_parity_report.json"}
	if os.write_entire_file(report_path,report)!=nil {fmt.println("FAIL writing interaction report");return false}
	fmt.printf("Native dispatcher/live Odin interaction: %d/%d cases passed; %d matching ticks\n",len(results)-failures,len(results),total)
	return failures==0
}

Native_Training_Capacity_Frame :: struct {producer: int,accepted: bool,gold,wood,queued,food_used,food_limit: int}
Native_Training_Capacity_Case :: struct {name: string,team: u8,unit_kinds,building_kinds: [dynamic]int,frames: [dynamic]Native_Training_Capacity_Frame}

// Isolate food accounting and actual multiplayer purchase admission. The
// dispatcher comparisons above separately follow completion and slot reuse.
run_native_training_capacity_check :: proc() -> bool {
	bytes,err:=os.read_entire_file("analysis/native_training_capacity.json",context.allocator)
	if err!=nil {fmt.println("FAIL reading training capacity fixture");return false}
	defer delete(bytes)
	fixture: struct {source_sha256: string,routines,stubs: [dynamic]string,limitation: string,registrations: [dynamic]struct {kind: int,team: u8,food_used,food_limit: int},cases: [dynamic]Native_Training_Capacity_Case}
	if json.unmarshal(bytes,&fixture)!=nil || len(fixture.source_sha256)!=64 || len(fixture.registrations)==0 || len(fixture.cases)==0 {fmt.println("FAIL training capacity fixture metadata");return false}
	defer {
		for example in fixture.cases {delete(example.unit_kinds);delete(example.building_kinds);delete(example.frames)}
		delete(fixture.cases);delete(fixture.registrations);delete(fixture.routines);delete(fixture.stubs)
	}
	registrations,requests,failures:=0,0,0
	for viewer in 0..<2 {
		local_player_team=u8(viewer);network_active=true
		for expected in fixture.registrations {
			clear(&units);clear(&buildings);clear(&mines)
			if expected.kind<32 {append(&units,Unit{kind=expected.kind,team=expected.team,health=1})
			} else {append(&buildings,Building{kind=expected.kind,team=expected.team,health=800})}
			used,limit:=network_population_used(expected.team),network_population_limit(expected.team)
			registrations+=1
			if used!=expected.food_used || limit!=expected.food_limit {
				failures+=1
				if failures<=8 {fmt.printf("FAIL food kind %d owner %d viewer %d: used=%d/%d limit=%d/%d\n",expected.kind,expected.team,viewer,used,expected.food_used,limit,expected.food_limit)}
			}
		}
		for example in fixture.cases {
			for b in buildings {delete(b.queue)}
			clear(&units);clear(&buildings);clear(&mines)
			current_scenario={};current_scenario.allowed=0x7fffff
			team_gold={};team_wood={};team_gold[example.team]=10000;team_wood[example.team]=10000
			for kind in example.unit_kinds {append(&units,Unit{kind=kind,team=example.team,health=1})}
			for kind in example.building_kinds {append(&buildings,Building{kind=kind,team=example.team,health=800})}
			for expected,index in example.frames {
				accepted:=network_queue_training(example.team,expected.producer,int(example.team))
				queued:=0;for b in buildings {queued+=len(b.queue)}
				actual:=Native_Training_Capacity_Frame{expected.producer,accepted,team_gold[example.team],team_wood[example.team],queued,network_population_used(example.team),network_population_limit(example.team)}
				requests+=1
				if actual!=expected {
					failures+=1
					if failures<=8 {fmt.printf("FAIL purchase %s viewer %d request %d: expected=%v actual=%v\n",example.name,viewer,index,expected,actual)}
				}
			}
		}
	}
	report:=struct {source_sha256: string,registrations,requests,failures: int}{fixture.source_sha256,registrations,requests,failures}
	encoded,encode_err:=json.marshal(report)
	if encode_err!=nil {return false}
	defer delete(encoded)
	if os.write_entire_file("analysis/odin_training_capacity_report.json",encoded)!=nil {return false}
	fmt.printf("Native food/purchase comparison: %d registration views, %d requests, %d mismatches\n",registrations,requests,failures)
	return failures==0
}
