package warcraft1

import "core:encoding/json"
import "core:fmt"
import "core:os"

Native_Navigation_Case :: struct {
	start,goal: [2]int,
	blocked: [dynamic][2]int,
	native: struct {available: bool,directions: [20]u8},
}

run_native_navigation_check :: proc() -> bool {
	bytes,err:=os.read_entire_file("analysis/native_navigation_cases.json",context.allocator)
	if err!=nil {fmt.println("FAIL reading native navigation fixtures");return false};defer delete(bytes)
	cases: [dynamic]Native_Navigation_Case
	if json.unmarshal(bytes,&cases)!=nil {fmt.println("FAIL decoding native navigation fixtures");return false}
	defer delete(cases)
	failures:=0
	for example,i in cases {
		// Match NativeOracle.path: its obstacle words are 0x80 and its
		// occupancy pointers are empty. The planner reads terrain_flags,
		// not the legacy navigation_ground projection.
		terrain_flags={};native_unit_grid_flags={};native_unit_grid_owner={}
		native_occupancy_owner_kind={};native_unit_grid_initialized=true
		for point in example.blocked {terrain_flags[point.y*MAP_W+point.x]=0x80}
		actual:=native_plan_path(example.start,example.goal)
		matches:=(actual[0]<8)==example.native.available
		for direction,j in actual {if direction!=example.native.directions[j] {matches=false;break}}
		if !matches {failures+=1;if failures<=8 {fmt.printf("FAIL native route %d: %v -> %v\nExpected %v\nActual   %v\n",i,example.start,example.goal,example.native.directions,actual)}}
		delete(example.blocked)
	}
	fmt.printf("Native route comparison: %d/%d matched\n",len(cases)-failures,len(cases))
	return failures==0
}

Native_Motion_Frame :: struct {x,y,pc,wait,frame: int,checkpoint: bool}

Native_Movement_Parity_Frame :: struct {
	tick: int,
	pixels,logical: [2]int,
	pc,wait,frame,cursor,direction,order: int,
	occupied_cells,claimed_cells: int,
	owns_cell,occupancy_bit: bool,
}
Native_Movement_Parity_Case :: struct {
	name: string,
	kind,upgrade: int,
	start,goal: [2]int,
	carrying: bool,
	blocked: [dynamic][2]int,
	changes: [dynamic]struct {tick: int,point: [2]int,flags: u16},
	frames: [dynamic]Native_Movement_Parity_Frame,
}
Native_Movement_Parity_Result :: struct {
	name: string,
	passed: bool,
	matched_ticks,total_ticks: int,
	expected,actual: Native_Movement_Parity_Frame,
}

Native_Occupancy_Parity_State :: struct {
	name: string,
	flags: u16,
	owner: int,
	spawn_open,summon_open: bool,
}

run_native_occupancy_parity_states :: proc(states: []Native_Occupancy_Parity_State) -> bool {
	if len(states)!=4 {fmt.println("FAIL incomplete occupancy fixture");return false}
	clear(&units);clear(&buildings);clear(&mines)
	terrain_flags={};native_unit_grid_flags={};native_unit_grid_owner={};native_occupancy_owner_kind={}
	native_unit_grid_initialized=true
	cell:=2*MAP_W+2;terrain_flags[cell]=0x20
	first:=Unit{x=2,y=2,native_slot=1,entity_id=1,kind=0}
	configure_unit(&first)
	second:=first;second.native_slot=2;second.entity_id=2
	for expected,index in states {
		switch index {
		case 0:native_unit_grid_register(&first)
		case 1:native_unit_grid_register(&second)
		case 2:native_unit_grid_clear(&first)
		case 3:native_unit_grid_clear(&second)
		}
		actual:=Native_Occupancy_Parity_State{name=expected.name,flags=terrain_flags[cell],
			owner=int(native_unit_grid_owner[cell]),spawn_open=spawn_cell_open(2,2),
			summon_open=native_spawn_terrain_valid(2,2,26)}
		if actual!=expected {fmt.printf("FAIL occupancy %s\nExpected %v\nActual   %v\n",expected.name,expected,actual);return false}
	}
	// Exercise the load-time migration from the old separate occupancy bit.
	native_unit_grid_flags[cell]=true
	native_occupancy_write_owner(cell,NATIVE_OCCUPANT_BUILDING,7)
	native_sync_unit_terrain_flags()
	if terrain_flags[cell]!=0x120 || native_unit_grid_owner[cell]!=7 || native_occupancy_owner_kind[cell]!=NATIVE_OCCUPANT_BUILDING {fmt.println("FAIL occupancy save migration");return false}
	native_unit_grid_flags[cell]=false;native_sync_unit_terrain_flags()
	if terrain_flags[cell]!=0x20 {fmt.println("FAIL occupancy save migration clear");return false}
	fmt.println("PASS native occupancy overlap/removal, spawn/summon masks, save migration")
	return true
}

// Replay the live simulation against combined native animation/planner/step
// fixtures. First divergence is retained, so later differences cannot obscure
// the event that caused them. The original fixture stubs fog/audio output.
run_native_movement_parity_check :: proc() -> bool {
	load_animation_script()
	bytes,err:=os.read_entire_file("analysis/native_movement_parity.json",context.allocator)
	if err!=nil {fmt.println("FAIL reading movement parity fixtures; run python tools/trace_native_movement_parity.py");return false}
	defer delete(bytes)
	fixture: struct {format_version: int,source,source_sha256,script_sha256: string,stubs: [dynamic]string,occupancy_states: [dynamic]Native_Occupancy_Parity_State,cases: [dynamic]Native_Movement_Parity_Case}
	if json.unmarshal(bytes,&fixture)!=nil || fixture.format_version!=1 || len(fixture.cases)==0 {fmt.println("FAIL decoding movement parity fixtures");return false}
	defer delete(fixture.cases)
	defer delete(fixture.stubs)
	defer delete(fixture.occupancy_states)
	results:=make([dynamic]Native_Movement_Parity_Result)
	defer delete(results)
	failures,total:=0,0
	for example in fixture.cases {
		if len(example.frames)==0 {fmt.println("FAIL empty movement case",example.name);return false}
		clear(&units);clear(&buildings);clear(&mines);clear(&projectiles)
		terrain_flags={};terrain_tiles={};wall_health={};native_unit_grid_initialized=false
		current_scenario={};current_scenario.objective_flags=1
		current_scenario.upgrades[2][0]=u8(example.upgrade)
		mission_result=0;paused=false;network_active=false;local_player_team=0
		mission_elapsed=0;campaign_check_ticks=-1000000;ai_clock=0
		mounted_level=example.upgrade;native_game_random_state=1;native_fog_reset()
		for point in example.blocked {terrain_flags[native_cell(point)]=0x80}
		u:=Unit{entity_id=1,native_slot=1,kind=example.kind,team=0,
			x=f32(example.start.x),y=f32(example.start.y),
			target_x=f32(example.goal.x),target_y=f32(example.goal.y),
			order_target=-1,building_target=-1,mine_index=-1,gather_index=-1,move_order=true}
		configure_unit(&u)
		u.direction=2;u.native_callback_order=3;u.native_callback_suborder=31
		if example.carrying {u.carried_gold=100}
		append(&units,u)
		native_unit_grid_rebuild()
		result:=Native_Movement_Parity_Result{name=example.name,passed=true,total_ticks=len(example.frames)}
		for expected,frame_index in example.frames {
			if expected.tick!=frame_index+1 {fmt.println("FAIL nonconsecutive movement fixture ticks",example.name);return false}
			for change in example.changes {if change.tick==expected.tick {terrain_flags[native_cell(change.point)]=change.flags;world_revision+=1}}
			update_simulation(ANIMATION_TICK)
			actual_unit:=units[0];cell:=unit_ground_cell(actual_unit)
			animation:=actual_unit.motion
			if actual_unit.native_collision_script.active {animation=actual_unit.native_collision_script}
			occupied_cells,claimed_cells:=0,0
			for flags in terrain_flags {if flags&0x100!=0 {occupied_cells+=1}}
			for owner,index in native_unit_grid_owner {if native_occupancy_owner_kind[index]==NATIVE_OCCUPANT_UNIT && owner==actual_unit.native_slot {claimed_cells+=1}}
			actual:=Native_Movement_Parity_Frame{
				tick=expected.tick,pixels={int(actual_unit.x*16),int(actual_unit.y*16)},
				logical=unit_ground_point(actual_unit),pc=animation.pc,
				wait=animation.wait,frame=animation.frame,
				cursor=actual_unit.native_path_cursor,direction=int(actual_unit.direction),
				order=int(actual_unit.native_callback_order),
				occupied_cells=occupied_cells,claimed_cells=claimed_cells,
				owns_cell=native_occupancy_owner_kind[cell]==NATIVE_OCCUPANT_UNIT && native_unit_grid_owner[cell]==actual_unit.native_slot,
				occupancy_bit=terrain_flags[cell]&0x100!=0,
			}
			if actual!=expected {
				result.passed=false;result.expected=expected;result.actual=actual;failures+=1
				fmt.printf("FAIL movement %s tick %d\nExpected %v\nActual   %v\n",example.name,expected.tick,expected,actual)
				break
			}
			result.matched_ticks+=1;total+=1
		}
		append(&results,result)
		if result.passed {fmt.printf("PASS movement %s: %d ticks\n",example.name,result.matched_ticks)}
		delete(example.blocked);delete(example.frames);delete(example.changes)
	}
	occupancy_passed:=run_native_occupancy_parity_states(fixture.occupancy_states[:])
	report_data:=struct {source_sha256,script_sha256: string,occupancy_passed: bool,results: []Native_Movement_Parity_Result}{fixture.source_sha256,fixture.script_sha256,occupancy_passed,results[:]}
	report,report_error:=json.marshal(report_data)
	if report_error!=nil {fmt.println("FAIL encoding movement report");return false}
	defer delete(report)
	if os.write_entire_file("analysis/odin_movement_parity_report.json",report)!=nil {fmt.println("FAIL writing movement report");return false}
	fmt.printf("Native/live Odin movement: %d/%d cases passed; %d matching ticks\n",len(results)-failures,len(results),total)
	return failures==0 && occupancy_passed
}
Native_Attack_Frame :: struct {x,y,pc,wait,frame,attacks,sounds: int,checkpoint: bool}
Native_Attack_Case :: struct {kind: int,frames: [dynamic]Native_Attack_Frame}
Native_Damage_Case :: struct {kind,defender,weapon,armor: int,seed: u32,native: struct {damage: int,random_state: u32}}
Native_Range_Case :: struct {kind,defender: int,origin,target: [2]int,native: struct {distance: int,point: [2]int,in_range: bool}}
Native_Mana_Case :: struct {kind,initial: int,ai: bool,frames: [dynamic]struct{mana,counter: int}}
Native_Sound_ID_Fixture :: struct {table_va,selector_va: u32,ids: [dynamic]u8}

run_native_sound_id_check :: proc() -> bool {
	bytes,err:=os.read_entire_file("analysis/native_sound_ids.json",context.allocator)
	if err!=nil {fmt.println("FAIL reading native sound-ID fixture");return false};defer delete(bytes)
	fixture:Native_Sound_ID_Fixture
	if json.unmarshal(bytes,&fixture)!=nil || fixture.table_va!=0x007090f0 || fixture.selector_va!=0x004e8100 || len(fixture.ids)!=len(NATIVE_UNIT_SOUND_IDS) {
		fmt.println("FAIL decoding native sound-ID fixture");return false
	}
	failures,table_matches:=0,0
	for id,kind in NATIVE_UNIT_SOUND_IDS {
		if id==fixture.ids[kind] {table_matches+=1} else {failures+=1;if failures<=4 {fmt.printf("FAIL native sound table kind=%d: got %d expected %d\n",kind,id,fixture.ids[kind])}}
		for variant in 0..<3 {
			actual:=native_unit_sound_id(kind,variant)
			expected:=fixture.ids[kind]
			if expected==35 {expected+=u8(variant)}
			if actual!=expected {failures+=1}
		}
	}
	for kind in 52..=55 {
		base:=2+kind%2
		if native_unit_sound_id(kind,0)!=native_unit_sound_id(base,0) {failures+=1}
	}
	fmt.printf("Native unit sound IDs: %d/32 table entries matched; random variants and carrying aliases checked\n",table_matches)
	return failures==0
}

run_native_combat_check :: proc() -> bool {
	load_animation_script()
	bytes,err:=os.read_entire_file("analysis/native_attack_cases.json",context.allocator)
	if err!=nil {fmt.println("FAIL reading attack fixtures");return false};defer delete(bytes)
	cases: [dynamic]Native_Attack_Case
	if json.unmarshal(bytes,&cases)!=nil {fmt.println("FAIL decoding attack fixtures");return false};defer delete(cases)
	frames,failures:=0,0
	for example in cases {
		state:=native_animation_begin(example.kind,4);x:=0
		for expected,tick in example.frames {
			events:=native_animation_tick(&state,0,false);x+=events.pixels;frames+=1
			if x!=expected.x || expected.y!=0 || state.pc!=expected.pc || state.wait!=expected.wait || state.frame!=expected.frame || events.checkpoint!=expected.checkpoint || events.attacks!=expected.attacks || events.sounds!=expected.sounds {
				failures+=1;if failures<=4 {fmt.printf("FAIL native attack kind=%d tick=%d: state=%v events=%v expected=%v\n",example.kind,tick,state,events,expected)}
			}
		}
		delete(example.frames)
	}
	fmt.printf("Native attack comparison: %d/%d frames matched\n",frames-failures,frames)
	damage_bytes,damage_err:=os.read_entire_file("analysis/native_damage_cases.json",context.allocator)
	if damage_err!=nil {fmt.println("FAIL reading damage fixtures");return false};defer delete(damage_bytes)
	damage_cases: [dynamic]Native_Damage_Case
	if json.unmarshal(damage_bytes,&damage_cases)!=nil {fmt.println("FAIL decoding damage fixtures");return false};defer delete(damage_cases)
	damage_failures:=0
	for example,i in damage_cases {
		seed:=example.seed;damage:=native_damage_roll(example.kind,example.defender,example.weapon,example.armor,&seed)
		if damage!=example.native.damage || seed!=example.native.random_state {
			damage_failures+=1;if damage_failures<=4 {fmt.printf("FAIL damage case %d: %d state=%d expected=%v\n",i,damage,seed,example)}
		}
	}
	fmt.printf("Native damage comparison: %d/%d matched\n",len(damage_cases)-damage_failures,len(damage_cases))
	range_bytes,range_err:=os.read_entire_file("analysis/native_range_cases.json",context.allocator)
	if range_err!=nil {fmt.println("FAIL reading range fixtures");return false};defer delete(range_bytes)
	range_cases: [dynamic]Native_Range_Case
	if json.unmarshal(range_bytes,&range_cases)!=nil {fmt.println("FAIL decoding range fixtures");return false};defer delete(range_cases)
	range_failures:=0
	for example,i in range_cases {
		point:=native_target_point(example.origin,example.target,example.defender)
		distance:=native_target_distance(example.origin,example.target,example.defender)
		in_range:=distance<=int(ORIGINAL_RANGE[example.kind])
		if point!=example.native.point || distance!=example.native.distance || in_range!=example.native.in_range {
			range_failures+=1;if range_failures<=6 {fmt.printf("FAIL range case %d: point=%v distance=%d in_range=%v expected=%v\n",i,point,distance,in_range,example)}
		}
	}
	fmt.printf("Native target/range comparison: %d/%d matched\n",len(range_cases)-range_failures,len(range_cases))
	mana_bytes,mana_err:=os.read_entire_file("analysis/native_mana_cases.json",context.allocator)
	if mana_err!=nil {fmt.println("FAIL reading mana fixtures");return false};defer delete(mana_bytes)
	mana_cases: [dynamic]Native_Mana_Case
	if json.unmarshal(mana_bytes,&mana_cases)!=nil {fmt.println("FAIL decoding mana fixtures");return false};defer delete(mana_cases)
	mana_frames,mana_failures:=0,0
	for example in mana_cases {
		mana:=f32(example.initial);counter:=40
		for expected,tick in example.frames {
			if tick==100 {mana=max(0,mana-40)}
			native_mana_tick(&mana,&counter,example.ai);mana_frames+=1
			if mana!=f32(expected.mana) || counter!=expected.counter {mana_failures+=1;if mana_failures<=4 {fmt.println("FAIL native mana",example.kind,example.ai,tick,mana,counter,expected)}}
		}
		delete(example.frames)
	}
	fmt.printf("Native mana comparison: %d/%d frames matched\n",mana_frames-mana_failures,mana_frames)
	return failures==0 && damage_failures==0 && range_failures==0 && mana_failures==0
}

Native_Motion_Case :: struct {kind,upgrade: int,carrying: bool,frames: [dynamic]Native_Motion_Frame}
run_native_motion_check :: proc() -> bool {
	load_animation_script()
	bytes,err:=os.read_entire_file("analysis/native_motion_cases.json",context.allocator)
	if err!=nil {fmt.println("FAIL reading motion fixtures");return false};defer delete(bytes)
	cases: [dynamic]Native_Motion_Case
	if json.unmarshal(bytes,&cases)!=nil {fmt.println("FAIL decoding motion fixtures");return false};defer delete(cases)
	frames,failures:=0,0
	for example in cases {
		state:=native_motion_begin(example.kind);x:=0
		for expected,tick in example.frames {
			pixels,checkpoint:=native_motion_tick(&state,example.upgrade,example.carrying);x+=pixels;frames+=1
			if x!=expected.x || expected.y!=0 || state.pc!=expected.pc || state.wait!=expected.wait || state.frame!=expected.frame || checkpoint!=expected.checkpoint {
				failures+=1;if failures<=4 {fmt.printf("FAIL native motion kind=%d tick=%d: x=%d pc=%d wait=%d frame=%d checkpoint=%v expected=%v\n",example.kind,tick,x,state.pc,state.wait,state.frame,checkpoint,expected)}
			}
		}
		delete(example.frames)
	}
	fmt.printf("Native motion comparison: %d/%d frames matched\n",frames-failures,frames)
	return failures==0
}
