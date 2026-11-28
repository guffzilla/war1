package warcraft2

import "core:encoding/json"
import "core:fmt"
import "core:os"

Rng_Case :: struct { before,after,low,high,value: u32, ranged: bool }
Unit_Voice_Case :: struct { kind: u8, before: u32, ctx: u16, expected: u32, after: u32 }
Attack_Range_Case :: struct { kind, sight: u8, x,y,target_x,target_y: int, expected: bool }
Combat_Case :: struct { attacker_kind,defender_kind: u8, doubled: bool, seed,after_seed: u32, damage: u8 }
Projectile_Payload_Case :: struct { attacker_kind: u8, doubled: bool, payload: u16 }
Upgraded_Combat_Case :: struct { attacker_kind,defender_kind,group,level,side: u8, doubled: bool, seed,after_seed: u32, damage: u8, projectile_payload: u16 }
Splash_Case :: struct { weapon_class,defender_kind: u8, payload: u8, dx,dy: i16, seed,after_seed: u32, damage: u32 }
Damage_Gate_Case :: struct {attacker_owner,victim_owner: int, victim_flags: u16, victim_gate: i16, damage: u8, force_damage,scenario_override: bool, game_mode,hp,after_hp: u16}
Build_Goal_Case :: struct {kind: u8, width,height,target_x,target_y,worker_x,worker_y,goal_x,goal_y: int}
Coastal_Goal_Case :: struct {kind: u8, width,height,target_x,target_y,worker_x,worker_y: int, worker_region,target_region: u16, corner_regions: [4]u16, goal_x,goal_y: int, result: bool}
Terrain_Fixture_Cell :: struct {x,y: int, flags: u16}
Builder_Reposition_Case :: struct {worker_x,worker_y,target_x,target_y,building_w,building_h,movement_class,fill_flags: int, terrain: []Terrain_Fixture_Cell, found: bool, result_x,result_y: int, facing: u8}
Training_Prerequisite_Case :: struct {item,producer,groups: u8, upgrade_on: bool, player_flag: u8, expected: bool}
Ai_Condition_Case :: struct {
	condition,player: u8,
	state: [20]u8,
	global_0091b60c,global_0091b54c,global_0091b56c: u16,
	global_0091b66c: [8]u16,
	global_0091b9ec,global_0091ba0c,global_0091ba2c: u16,
	global_00919578_player_row: [8]u8,
	expected: bool,
}
Ai_Scenario_Player_Case :: struct {
	owner_types, expected_statuses, expected_offline_statuses: [16]u8,
	expected_human_slot: u8,
}
Ai_Condition_Unit_Counter_Case :: struct {
	units: []Ai_Condition_Unit_Entry,
	expected: [16]Ai_Condition_Unit_Counters,
}
Ai_Condition_Counter_Delta_Case :: struct {
	owner: u8,
	type_flags: u32,
	tracked: bool,
	delta: i16,
	initial,expected: [16]Ai_Condition_Unit_Counters,
	expected_updated: bool,
}
Ai_Relationship_Case :: struct {
	statuses,sides: [16]u8,
	expected_offline,expected_side: [16][8]u8,
}
Ai_Diplomacy_Case :: struct {
	mode,player,local_player: u8,
	packed: u16,
	shared_vision: u8,
	control_changed: bool,
	initial_rows,expected_rows: [16][16]u8,
	initial_shared_vision,expected_shared_vision: [16]u8,
	initial_changed_players,expected_changed_players: u8,
	expected_render_colors: [16]u8,
}
Ai_Command_Case :: struct {
	opcode: u8,
	state: [48]u8,
	program: [32]u8,
	opcode_offset,expected_cursor: int,
	expected_state: [48]u8,
}
Ai_Conditional_Command_Case :: struct {
	condition,player: u8,
	state,expected_state: [48]u8,
	program: [32]u8,
	opcode_offset,expected_cursor: int,
	global_0091b60c,global_0091b54c,global_0091b56c: u16,
	global_0091b66c: [8]u16,
	global_0091b9ec,global_0091ba0c,global_0091ba2c: u16,
	global_00919578_player_row: [8]u8,
}
Ai_Profile_Case :: struct {
	ai_bin: [192]u8,
	selectors: [8]u8,
	expected_states: [8][48]u8,
}
Ai_Scheduler_Case :: struct {
	ai_bin: [256]u8,
	active: [8]u8,
	condition_0: [8]u16,
	initial_states,expected_states: [8][48]u8,
}
Ai_Queue_Case :: struct {
	active, has_units: [8]u8,
	initial_states, expected_states: [8][48]u8,
	expected_counts: [8]u8,
	expected_requests: [8][3]Ai_Unit_Dispatch_Request,
}
Ai_Opponent_Case :: struct { active: [8]u8, priorities: [8]u16, expected: int }
Ai_Target_Selection_Case :: struct { units: []Ai_Target_Candidate, expected_found: bool, expected_x, expected_y: int }
Ai_Target_Selection_Lane2_Case :: struct { units: []Ai_Target_Candidate, anchor_x, anchor_y: int, expected_found: bool, expected_x, expected_y: int }
Ai_Contact_Anchor_Case :: struct { units: []Ai_Target_Candidate, target_index, expected_index: int }
Ai_Spatial_Score_Case :: struct {
	cells: [64]Ai_Spatial_Unit,
	type_flags: [112]u32,
	territory_flags: [112]u8,
	priorities: [112]u16,
	divisor: u16,
	expected: [16][2]i16,
}
Ai_Sector_Owner_Case :: struct {
	cells: [64]Ai_Spatial_Unit,
	type_flags: [112]u32,
	territory_flags: [112]u8,
	priorities: [112]u16,
	divisor: u16,
	terrain_status, expected_owner: u8,
}
Ai_Sector_Terrain_Case :: struct { cell_flags: [64]u16, expected_status: u8 }
Ai_Spatial_Profile_Case :: struct { territory_flags: []u8, kind_priorities: []u8, divisor: u16 }
Ai_Target_Normalization_Case :: struct {
	mode: u8,
	target_x,target_y: i16,
	trigger_mask,passable_flag,movement_mask: u16,
	terrain: []Terrain_Fixture_Cell,
	expected_found: bool,
	expected_x,expected_y: i16,
}
Ai_Order_Case :: struct {
	initial: Ai_Unit_Order_State,
	target_present: bool,
	target_x, target_y: i16,
	map_width: int,
	terrain, regions: []Terrain_Fixture_Cell,
	movement_masks: [3]u16,
	order_status: u8,
	expected_result: bool,
	expected: Ai_Unit_Order_State,
}
Ai_Dispatch_Case :: struct {
	lane: u8,
	active: [8]u8,
	priorities: [8]u16,
	expected_opponent: int,
	unit_limit: u8,
	target_units: []Ai_Target_Candidate,
	target_lane0_units: []Ai_Lane0_Unit,
	target_sectors: []Ai_Territory_Sector,
	target_found: bool,
	target_x,target_y: i16,
	movement_masks: [3]u16,
	initial_units,expected_units: []Ai_Unit_Order_State,
	expected_processed: int,
}
Ai_Lane0_Case :: struct { player: u8, units: []Ai_Lane0_Unit, sectors: []Ai_Territory_Sector, expected_found: bool, expected_x, expected_y: int }
Ai_Unit_Filter_Case :: struct {lane, unit_kind: u8, unit_flags: u32, expected: bool}
Ai_Profile_Flag_Case :: struct {
	player: u8,
	commands: [64]u8,
	active: bool,
	threshold_80,threshold_86,threshold_88,threshold_8c,threshold_8e,threshold_8a: u8,
	enabled_82,enabled_83,enabled_84,enabled_85: bool,
	native_flags: u32,
	expected: [64]u8,
}
verify_native_combat :: proc() -> bool {
    cases: []Combat_Case
    if !read_json("analysis/combat_cases.json",&cases) {fmt.eprintln("Run python tools/generate_combat_cases.py first.");return false}
    defer delete(cases)
    assets: Unit_Assets
    if !read_json("analysis/units/rules.json",&assets.rules) {return false}
    defer delete(assets.rules)
    if len(cases)==0 || len(assets.rules)<110 {fmt.eprintln("No combat fixtures or unit rules.");return false}
	upgrade_world:=Pud{}
	upgrade_world.player_upgrade_levels[0][1]=2
	if native_player_upgrade_levels(&upgrade_world,0)[1]!=2 || native_player_upgrade_levels(&upgrade_world,0x65)!=([11]u8{}) {
		fmt.eprintln("Per-owner combat upgrade lookup did not preserve player levels or guard neutral slots.");return false
	}
    for test,index in cases {
        state:=test.seed
        damage:=native_base_damage(&assets,test.attacker_kind,test.defender_kind,test.doubled,&state)
        if damage!=test.damage || state!=test.after_seed {fmt.eprintln("Native damage mismatch at case",index,"got",damage,"state",state,"expected",test.damage,test.after_seed);return false}
    }
    fmt.printf("%d native base-damage cases passed.\n",len(cases))
    payload_cases:[]Projectile_Payload_Case
    if !read_json("analysis/projectile_payload_cases.json",&payload_cases) {fmt.eprintln("Run python tools/generate_combat_cases.py first.");return false}
    defer delete(payload_cases)
    for test,index in payload_cases {
        payload:=native_projectile_payload(&assets,test.attacker_kind,test.doubled)
        if payload!=int(test.payload) {fmt.eprintln("Native projectile payload mismatch at case",index,"got",payload,"expected",test.payload);return false}
    }
    fmt.printf("%d native projectile-payload cases passed.\n",len(payload_cases))
	upgrade_cases:[]Upgraded_Combat_Case
	if !read_json("analysis/upgraded_combat_cases.json",&upgrade_cases) {fmt.eprintln("Run python tools/generate_combat_cases.py first.");return false}
	defer delete(upgrade_cases)
	for test,index in upgrade_cases {
		if test.group>=11 || test.side>1 {fmt.eprintln("Invalid upgrade combat fixture at",index);return false}
		attacker_levels:[11]u8
		defender_levels:[11]u8
		if test.side==0 {attacker_levels[test.group]=test.level} else {defender_levels[test.group]=test.level}
		payload:=native_projectile_payload_upgraded(&assets,test.attacker_kind,attacker_levels,test.doubled)
		state:=test.seed
		damage:=native_base_damage_upgraded(&assets,test.attacker_kind,test.defender_kind,attacker_levels,defender_levels,test.doubled,&state)
		if payload!=int(test.projectile_payload) || damage!=test.damage || state!=test.after_seed {
			fmt.eprintln("Native upgraded combat mismatch at case",index,"kind",test.attacker_kind,test.defender_kind,"group",test.group,"level",test.level,"side",test.side,"got",payload,damage,state,"expected",test.projectile_payload,test.damage,test.after_seed);return false
		}
	}
	fmt.printf("%d native upgraded damage and projectile-payload cases passed.\n",len(upgrade_cases))
	 splash_cases:[]Splash_Case
	 if !read_json("analysis/splash_cases.json",&splash_cases) {fmt.eprintln("Run python tools/generate_splash_cases.py first.");return false}
	 defer delete(splash_cases)
	 for test,index in splash_cases {
		 if int(test.weapon_class)>=len(PROJECTILE_CLASS_ARMOR_MODE) || int(test.defender_kind)>=len(assets.rules) {fmt.eprintln("Invalid splash fixture at",index);return false}
		 state:=test.seed
		 distance_sq:=max(int(test.dx)*int(test.dx),int(test.dy)*int(test.dy))
		 damage:=native_splash_damage(int(test.payload),assets.rules[test.defender_kind].armor,distance_sq,PROJECTILE_CLASS_ARMOR_MODE[test.weapon_class],&state)
		 if int(damage)!=int(test.damage) || state!=test.after_seed {fmt.eprintln("Native splash mismatch at case",index,"kind",test.defender_kind,"armor",assets.rules[test.defender_kind].armor,"class",test.weapon_class,"armor mode",PROJECTILE_CLASS_ARMOR_MODE[test.weapon_class],"got",damage,"state",state,"expected",test.damage,test.after_seed);return false}
	 }
	 fmt.printf("%d native splash-impact cases passed.\n",len(splash_cases))
	 gate_cases:[]Damage_Gate_Case
	 if !read_json("analysis/damage_gate_cases.json",&gate_cases) {fmt.eprintln("Run python tools/generate_damage_gate_cases.py first.");return false}
	 defer delete(gate_cases)
	 for test,index in gate_cases {
		 eligible:=native_unit_damage_eligible(test.attacker_owner,test.victim_owner,test.victim_flags,test.victim_gate,test.damage,test.force_damage,test.scenario_override,test.game_mode)
		 expected:=test.hp
		 if eligible {expected-=u16(test.damage)}
		 if expected!=test.after_hp {fmt.eprintln("Native unit-damage gate mismatch at",index,"eligibility",eligible,"expected hp",test.after_hp,"computed",expected);return false}
	 }
	 fmt.printf("%d native post-roll unit-damage-gate cases passed.\n",len(gate_cases))
    return true
}

verify_move_order_lifecycle :: proc() -> bool {
	script:=make([]u8,32)
	defer delete(script)
	assets:=Unit_Assets{rules=make([]Unit_Rule,3)}
	defer delete(assets.rules)
	assets.rules[2]=Unit_Rule{kind=2,footprint_w=1,footprint_h=1}
	order:=Move_Order{path=make([]Move_Point,1),active=true}
	order.path[0]=Move_Point{x=1,y=1}
	motion:=Native_Motion{x=48,y=48,direction=4,state=3}
	tick_move_order(script,&motion,Placed_Unit{kind=2},&assets,&order)
	if order.active || len(order.path)!=0 || order.next!=0 || motion.state!=2 {
		fmt.eprintln("Completed move order retained a route allocation or failed to return to idle:",order,motion)
		return false
	}
	// A second clear models the shutdown cleanup path and must be harmless.
	move_order_clear(&order)
	fmt.println("Completed move-order cleanup and repeated shutdown clear passed.")
	return true
}

verify_fog_of_war :: proc() -> bool {
	assets := Unit_Assets{rules=make([]Unit_Rule, 3)}
	defer delete(assets.rules)
	assets.rules[0] = Unit_Rule{kind=0,footprint_w=1,footprint_h=1,vision_range=2}
	assets.rules[1] = Unit_Rule{kind=1,footprint_w=1,footprint_h=1,vision_range=4}
	assets.rules[2] = Unit_Rule{kind=2,footprint_w=1,footprint_h=1,vision_range=7}
	world := Pud{width=12,height=8,units=make([]Placed_Unit,3)}
	defer delete(world.units)
	world.units[0] = Placed_Unit{x=3,y=3,kind=0,owner=0}
	world.units[1] = Placed_Unit{x=5,y=3,kind=1,owner=1}
	world.units[2] = Placed_Unit{x=11,y=0,kind=2,owner=0}
	motions := make([]Native_Motion,3)
	defer delete(motions)
	motions[0] = Native_Motion{x=3*32+16,y=3*32+16}
	motions[1] = Native_Motion{x=5*32+16,y=3*32+16}
	motions[2] = Native_Motion{x=11*32+16,y=16}
	alive := []bool{true,true,false}
	fog := fog_of_war_create(world.width,world.height)
	defer fog_of_war_destroy(&fog)
	fog_of_war_update(&fog,&world,&assets,motions,alive,0)
	if !fog_tile_visible(&fog,3,3) || !fog_tile_visible(&fog,5,3) || fog_tile_visible(&fog,5,5) || !fog_entity_visible(&fog,world.units[1],motions[1],&assets,0) {
		fmt.eprintln("Friendly sight did not reveal the expected tiles and spotted enemy.")
		return false
	}
	motions[0] = Native_Motion{x=10*32+16,y=6*32+16}
	fog_of_war_update(&fog,&world,&assets,motions,alive,0)
	if fog_tile_visible(&fog,3,3) || !fog_tile_explored(&fog,3,3) || !fog_tile_visible(&fog,10,6) || fog_entity_visible(&fog,world.units[1],motions[1],&assets,0) || fog_tile_explored(&fog,11,0) {
		fmt.eprintln("Fog did not clear current sight, preserve explored terrain, hide distant enemies, or ignore dead scouts.")
		return false
	}
	alive[0] = false
	fog_of_war_reveal_area(&fog,1,1,2,HOLY_VISION_DURATION_TICKS)
	fog_of_war_update(&fog,&world,&assets,motions,alive,0)
	if !fog_tile_visible(&fog,1,1) || !fog_tile_visible(&fog,3,1) || fog_tile_explored(&fog,1,1) { fmt.eprintln("Temporary Holy Vision reveal failed or permanently explored its target."); return false }
	for _ in 0..<HOLY_VISION_DURATION_TICKS-1 {
		fog_of_war_advance_temporary_vision(&fog)
		fog_of_war_update(&fog,&world,&assets,motions,alive,0)
	}
	if !fog_tile_visible(&fog,1,1) { fmt.eprintln("Holy Vision expired before its final tick."); return false }
	fog_of_war_advance_temporary_vision(&fog)
	fog_of_war_update(&fog,&world,&assets,motions,alive,0)
	if fog_tile_visible(&fog,1,1) || fog_tile_explored(&fog,1,1) { fmt.eprintln("Holy Vision failed to expire cleanly."); return false }
	if !native_sight_contains(1,1,1) || native_sight_contains(2,2,2) || !native_sight_contains(2,1,2) || native_sight_contains(5,4,5) || !native_sight_contains(5,3,5) {
		fmt.eprintln("Native sight stencil corner checks failed.")
		return false
	}
	fmt.println("Native sight stencil, enemy spotting, explored-terrain persistence, temporary Holy Vision, and dead-unit sight checks passed.")
	return true
}

verify_gameplay_selection_visibility :: proc() -> bool {
	assets := Unit_Assets{rules=make([]Unit_Rule, 110)}
	defer delete(assets.rules)
	assets.rules[0] = Unit_Rule{kind=0,footprint_w=1,footprint_h=1}
	assets.rules[1] = Unit_Rule{kind=1,footprint_w=2,footprint_h=2,flags=0x20}
	assets.rules[20] = Unit_Rule{kind=20,footprint_w=1,footprint_h=1}
	fog := fog_of_war_create(8,8)
	defer fog_of_war_destroy(&fog)
	for &visible in fog.visible {visible=true}
	fog.visible[5*8+5]=false
	units := [4]Placed_Unit{
		{kind=0,owner=1},
		{kind=1,owner=1},
		{kind=94,owner=1},
		{x=5,y=5,kind=20,owner=0},
	}
	motions := [4]Native_Motion{
		{x=2*32+16,y=2*32+16},
		{x=3*32+32,y=3*32+32},
		{x=4*32+16,y=4*32+16},
		{x=5*32+16,y=5*32+16},
	}
	invisibility := [4]int{}
	if !gameplay_selectable_entity_visible(&assets,&fog,invisibility[:],0,0,0,units[0],motions[0],1,false) {
		fmt.eprintln("Friendly mobile unit was not selectable in the drag-selection mode.")
		return false
	}
	if gameplay_selectable_entity_visible(&assets,&fog,invisibility[:],1,0,0,units[1],motions[1],1,false) || !gameplay_selectable_entity_visible(&assets,&fog,invisibility[:],1,0,0,units[1],motions[1],1,true) {
		fmt.eprintln("Building selection did not respect drag versus point-click rules.")
		return false
	}
	if gameplay_selectable_entity_visible(&assets,&fog,invisibility[:],2,0,0,units[2],motions[2],1,true) {
		fmt.eprintln("Start-location marker remained selectable.")
		return false
	}
	if gameplay_selectable_entity_visible(&assets,&fog,invisibility[:],3,2,1,units[3],motions[3],1,true) {
		fmt.eprintln("Hidden campaign rescue target remained selectable through fog.")
		return false
	}
	fog.visible[5*8+5]=true
	if !gameplay_selectable_entity_visible(&assets,&fog,invisibility[:],3,2,1,units[3],motions[3],1,true) {
		fmt.eprintln("Visible campaign rescue target could not be selected.")
		return false
	}
	invisibility[3]=1
	if gameplay_selectable_entity_visible(&assets,&fog,invisibility[:],3,2,1,units[3],motions[3],1,true) {
		fmt.eprintln("Invisible campaign rescue target remained selectable.")
		return false
	}
	fmt.println("Gameplay selection visibility, buildings, start markers, fog-hidden objectives, and invisibility checks passed.")
	return true
}

verify_gameplay_selection_combine :: proc() -> bool {
	selected := [3]bool{true, false, true}
	hits := [3]bool{false, true, false}
	primary, count := gameplay_selection_combine(selected[:], hits[:], false, false)
	if primary != 1 || count != 1 || selected[0] || !selected[1] || selected[2] {
		fmt.eprintln("A normal selection did not replace the previous group.")
		return false
	}
	hits = [3]bool{false, false, true}
	primary, count = gameplay_selection_combine(selected[:], hits[:], true, false)
	if primary != 1 || count != 2 || selected[0] || !selected[1] || !selected[2] {
		fmt.eprintln("Shift-drag did not add units to the existing group.")
		return false
	}
	hits = [3]bool{false, true, false}
	primary, count = gameplay_selection_combine(selected[:], hits[:], true, true)
	if primary != 2 || count != 1 || selected[0] || selected[1] || !selected[2] {
		fmt.eprintln("Shift-click did not toggle a unit out of the selected group.")
		return false
	}
	hits = [3]bool{}
	primary, count = gameplay_selection_combine(selected[:], hits[:], true, true)
	if primary != 2 || count != 1 || selected[0] || selected[1] || !selected[2] {
		fmt.eprintln("An empty additive selection cleared the existing group.")
		return false
	}
	fmt.println("Replace, Shift-add, Shift-toggle, and empty additive selection checks passed.")
	return true
}

verify_gameplay_control_groups :: proc() -> bool {
	groups: Control_Groups
	defer { for &group in groups { delete(group) } }
	selected := [4]bool{true, false, true, true}
	alive := [4]bool{true, true, false, true}
	if gameplay_control_group_assign(&groups,3,selected[:],alive[:]) != 2 || len(groups[3]) != 2 || groups[3][0] != 0 || groups[3][1] != 3 {
		fmt.eprintln("Control-group assignment did not store only selected living entities.")
		return false
	}
	alive[3] = false
	hits := [4]bool{}
	if gameplay_control_group_collect(&groups,3,hits[:],alive[:]) != 1 || !hits[0] || hits[1] || hits[2] || hits[3] {
		fmt.eprintln("Control-group recall did not skip dead entities.")
		return false
	}
	selected = [4]bool{false, true, false, false}
	alive[3] = true
	if gameplay_control_group_assign(&groups,3,selected[:],alive[:]) != 1 || len(groups[3]) != 1 || groups[3][0] != 1 {
		fmt.eprintln("Reassigning a control group did not replace its previous members.")
		return false
	}
	fmt.println("Control-group assign, replace, and dead-member filtering checks passed.")
	return true
}

verify_neutralize_callback :: proc() -> bool {
	assets := Unit_Assets{rules=make([]Unit_Rule,110)}
	defer delete(assets.rules)
	assets.rules[2].flags = 0x80001
	units := [1]Placed_Unit{{kind=2,owner=0}}
	world := Pud{units=units[:]}
	world.ai_unit_kind_counts = native_ai_unit_kind_counts_for_world(&world)
	world.ai_condition_counters = native_ai_condition_counters_for_world(&world,&assets)
	alive := [1]bool{true}
	if !native_apply_neutralize_callback(&world,&assets,alive[:],0) || world.units[0].owner!=15 {
		fmt.eprintln("Neutralize script callback did not transfer the living entity to player 15.")
		return false
	}
	counts := world.ai_unit_kind_counts
	if counts.peons[0]!=0 || counts.peons[15]!=1 || world.ai_condition_counters[0].b9ec!=0 || world.ai_condition_counters[15].b9ec!=1 {
		fmt.eprintln("Neutralize script callback left AI unit counters on the previous owner.")
		return false
	}
	if native_apply_neutralize_callback(&world,&assets,alive[:],0) {
		fmt.eprintln("Repeated neutralize callback changed an already neutral entity.")
		return false
	}
	alive[0]=false
	if native_apply_neutralize_callback(&world,&assets,alive[:],0) {
		fmt.eprintln("Neutralize callback accepted a dead entity.")
		return false
	}
	fmt.println("Neutralize animation callback, owner transfer, AI counter migration, and idempotence checks passed.")
	return true
}

verify_native_sound_registry :: proc() -> bool {
	if len(SOUND_REGISTRY_PATHS[0]) != 354 || len(SOUND_REGISTRY_PATHS[1]) != 354 || len(NATIVE_UNIT_SOUND_IDS) != 60 || len(NATIVE_UNIT_SELECTION_VOICES) != 58 {
		fmt.eprintln("Native indexed sound registry has an unexpected size.")
		return false
	}
	if NATIVE_UNIT_SOUND_IDS[0] != 39 || NATIVE_UNIT_SOUND_IDS[2] != 57 || NATIVE_UNIT_SOUND_IDS[4] != 33 || NATIVE_UNIT_SOUND_IDS[10] != 44 || NATIVE_UNIT_SOUND_IDS[11] != 83 || NATIVE_UNIT_SOUND_IDS[22] != 0 {
		fmt.eprintln("Native unit-kind-to-sound ID table mismatch.")
		return false
	}
	if SOUND_REGISTRY_PATHS[0][0] != "Gamesfx/misc/error.wav" || SOUND_REGISTRY_PATHS[0][38] != "Gamesfx/misc/sword1.wav" || SOUND_REGISTRY_PATHS[1][3] != "Gamesfx/orc/owhat1.wav" || SOUND_REGISTRY_PATHS[0][56] != "Gamesfx/misc/peonatak.wav" {
		fmt.eprintln("Native sound callback ID-to-WAV mapping mismatch.")
		return false
	}
	for bank in SOUND_REGISTRY_PATHS {
		for path in bank {
			if path == "" { fmt.eprintln("Native sound bank contains an empty callback resource.");return false }
		}
	}
	fmt.println("Native indexed sound registry checks passed (2 banks, 354 resources per bank, 60 sound kinds, 58 selection voice callbacks).")
	return true
}

verify_native_unit_selection_voices :: proc() -> bool {
	bytes,err:=os.read_entire_file("analysis/unit_voice_cases.json",context.allocator)
	if err!=nil {fmt.eprintln("Run python tools/generate_unit_voice_cases.py first.");return false}
	defer delete(bytes)
	cases:[]Unit_Voice_Case
	if json.unmarshal(bytes,&cases)!=nil {fmt.eprintln("Invalid native unit-selection voice fixtures.");return false}
	defer delete(cases)
	if len(cases)<500 {fmt.eprintln("Native unit-selection voice fixtures are incomplete.");return false}
	for test in cases {
		state:=test.before
		actual:=native_unit_selection_sound_id(test.kind,&state,test.ctx)
		if actual<0 || u32(actual)!=test.expected || state!=test.after {
			fmt.eprintln("Unit-selection voice mismatch for kind",test.kind,"seed",test.before,"context",test.ctx,"expected",test.expected,"after",test.after,"got",actual,"after",state)
			return false
		}
	}
	fmt.printf("Native unit-selection voice callbacks match %d executable fixtures.\n",len(cases))
	return true
}

verify_native_attack_range :: proc() -> bool {
	bytes,err:=os.read_entire_file("analysis/attack_range_cases.json",context.allocator)
	if err!=nil {fmt.eprintln("Run python tools/generate_attack_range_cases.py first.");return false}
	defer delete(bytes)
	cases:[]Attack_Range_Case
	if json.unmarshal(bytes,&cases)!=nil {fmt.eprintln("Invalid native attack-range fixtures.");return false}
	defer delete(cases)
	if len(cases)<1000 {fmt.eprintln("Native attack-range fixtures are incomplete.");return false}
	assets:=Unit_Assets{rules=make([]Unit_Rule,110)}
	defer delete(assets.rules)
	for &rule,kind in assets.rules {rule=Unit_Rule{kind=kind,footprint_w=1,footprint_h=1}}
	for test in cases {
		if int(test.kind)>=len(assets.rules) {fmt.eprintln("Attack-range fixture has invalid unit kind.");return false}
		assets.rules[test.kind].sight_range=int(test.sight)
	}
	for test in cases {
		attacker:=Placed_Unit{x=u16(test.x),y=u16(test.y),kind=test.kind}
		target:=Placed_Unit{x=u16(test.target_x),y=u16(test.target_y),kind=0}
		attacker_motion:=Native_Motion{x=i16(test.x*32+16),y=i16(test.y*32+16)}
		target_motion:=Native_Motion{x=i16(test.target_x*32+16),y=i16(test.target_y*32+16)}
		actual:=unit_in_weapon_range(&assets,attacker,attacker_motion,target,target_motion)
		if actual!=test.expected {
			fmt.eprintln("Native attack-range mismatch for kind",test.kind,"sight",test.sight,"at",test.x,test.y,"target",test.target_x,test.target_y,"expected",test.expected,"got",actual)
			return false
		}
	}
	fmt.printf("Viewer attack-range checks match %d native order-18 fixtures.\n",len(cases))
	return true
}

verify_native :: proc(data_dir: string) -> bool {
	if !verify_building_commands(data_dir) {return false}
	if !verify_worker_commands() {return false}
	if !verify_hud_build_menu() {return false}
	if !verify_hud_commands() {return false}
	if !verify_hud_health_bands() {return false}
	if !verify_game_menu_controls() {return false}
	if !verify_native_sound_registry() {return false}
	if !verify_native_unit_selection_voices() {return false}
	if !verify_native_attack_range() {return false}
    bytes,err:=os.read_entire_file("analysis/rng_cases.json",context.allocator)
    if err!=nil {fmt.eprintln("Run python tools/generate_native_cases.py first.");return false};defer delete(bytes)
    cases:[]Rng_Case
    if json.unmarshal(bytes,&cases)!=nil {fmt.eprintln("Invalid native fixtures");return false}
    defer delete(cases)
    if len(cases)==0 {fmt.eprintln("No native cases");return false}
	if !verify_fog_of_war() {return false}
	if !verify_gameplay_selection_visibility() {return false}
	if !verify_gameplay_selection_combine() {return false}
	if !verify_gameplay_control_groups() {return false}
	if !verify_neutralize_callback() {return false}
	if !verify_game_save_roundtrip() {return false}
    for test,i in cases {
        state:=test.before
        value:u32
        if test.ranged {value=native_random_range(&state,test.low,test.high)} else {value=native_random(&state)}
        if state!=test.after || value!=test.value {fmt.eprintln("Native RNG mismatch at case",i,"state",state,"value",value);return false}
    }
    fmt.printf("%d native RNG cases passed (value and state).\n",len(cases))
    if !verify_native_ai_scenario_players() {return false}
    if !verify_native_ai_condition_unit_counters() {return false}
    if !verify_native_ai_condition_counter_deltas() {return false}
	if !verify_native_ai_unit_kind_counts() {return false}
    if !verify_native_ai_offline_relationships() {return false}
    if !verify_native_ai_diplomacy_setters() {return false}
    if !verify_native_ai_conditions() {return false}
    if !verify_native_ai_profiles() {return false}
    if !verify_native_ai_profile_flags() {return false}
    if !verify_native_ai_commands() {return false}
    if !verify_native_ai_scheduler() {return false}
    if !verify_native_ai_queued_actions() {return false}
    if !verify_native_ai_opponent_selection() {return false}
    if !verify_native_ai_target_selection() {return false}
    if !verify_native_ai_target_selection_lane2() {return false}
    if !verify_native_ai_contact_anchors() {return false}
    if !verify_native_ai_spatial_scores() {return false}
    if !verify_native_ai_sector_terrain() {return false}
    if !verify_native_ai_sector_owners() {return false}
    if !verify_native_ai_target_selection_lane0() {return false}
    if !verify_native_ai_spatial_profile(data_dir) {return false}
    if !verify_native_ai_target_normalization() {return false}
    if !verify_native_ai_order_application() {return false}
    if !verify_native_ai_dispatch_batches() {return false}
    if !verify_native_ai_live_dispatch() {return false}
    if !verify_native_ai_auto_acquire() {return false}
    if !verify_native_ai_unit_filters() {return false}
    if !verify_native_player_defaults() {return false}
    if !verify_map_upgrade_overrides() {return false}
    if !verify_move_order_lifecycle() {return false}
    if !verify_native_construction() {return false}
    if !verify_native_build_costs() {return false}
    if !verify_native_training() {return false}
    if !verify_native_research() {return false}
	if !verify_native_spells() {return false}
	if !verify_native_harvest() {return false}
    if !verify_native_lumber_harvest(data_dir) {return false}
    if !verify_build_placement() {return false}
    if !verify_native_builder_reposition() {return false}
    if !verify_native_build_goal() {return false}
    return verify_native_motion(data_dir)
}

verify_native_player_defaults :: proc() -> bool {
    world: Pud
    initialize_native_player_defaults(&world)
    for flags, player in world.player_upgrade_flags {
        if flags != 0x4020 {
            fmt.eprintln("Native player upgrade default mismatch at slot", player, ":", flags)
            return false
        }
        if world.player_scenario_action_flags[player] != 0xffffffff || world.player_upgrade_availability[player] != 0xffffffff || world.player_upgrade_in_progress[player] != 0 || world.player_tech_availability[player] != 0xffffffff || world.player_pending_upgrades[player] != 0 {
            fmt.eprintln("Native player scenario/research default mismatch at slot", player)
            return false
        }
    }
    fmt.println("Native player upgrade, scenario-mask, and research defaults passed for all 16 slots.")
    return true
}

verify_native_ai_spatial_profile :: proc(data_dir: string) -> bool {
	cases: []Ai_Spatial_Profile_Case
	if !read_json("analysis/ai_spatial_profile.json",&cases) {fmt.eprintln("Run python tools/generate_ai_spatial_profile.py first.");return false}
	defer delete(cases)
	if len(cases)!=1 || len(cases[0].territory_flags)!=110 || len(cases[0].kind_priorities)!=58 {
		fmt.eprintln("Invalid native AI spatial-profile fixture.");return false
	}
	unitdata,unitdata_err:=os.read_entire_file(fmt.tprintf("%s/Rez/unitdata.dat",data_dir),context.allocator)
	if unitdata_err!=nil || len(unitdata)!=5948 {delete(unitdata);fmt.eprintln("Could not read the installed unitdata.dat for AI verification.");return false}
	defer delete(unitdata)
	script,script_err:=os.read_entire_file(fmt.tprintf("%s/Rez/script.bin",data_dir),context.allocator)
	if script_err!=nil {delete(script);fmt.eprintln("Could not read the installed script.bin for AI verification.");return false}
	defer delete(script)
	actual,ok:=native_ai_spatial_profile_from_data(unitdata[:5694],script)
	if !ok {fmt.eprintln("Native AI spatial-profile parser rejected installed game data.");return false}
	for kind in 0..<110 {
		if actual.territory_flags[kind]!=cases[0].territory_flags[kind] {
			fmt.eprintln("Native AI territory-flag mismatch for kind",kind);return false
		}
	}
	for kind in 0..<58 {
		if actual.kind_priorities[kind]!=u16(cases[0].kind_priorities[kind]) {
			fmt.eprintln("Native AI script influence-weight mismatch for kind",kind,"got",actual.kind_priorities[kind],"expected",cases[0].kind_priorities[kind]);return false
		}
	}
	if actual.divisor!=cases[0].divisor {
		fmt.eprintln("Native AI influence divisor mismatch",actual.divisor,"expected",cases[0].divisor);return false
	}
	fmt.println("Native AI territory weights and script settings match the installed game data.")
	return true
}

verify_native_ai_scenario_players :: proc() -> bool {
	cases: []Ai_Scenario_Player_Case
	if !read_json("analysis/ai_scenario_player_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_scenario_player_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 AI scenario-player fixtures, got",len(cases));return false}
	for test,index in cases {
		actual:=native_ai_scenario_player_statuses(test.owner_types)
		if actual!=test.expected_statuses {fmt.eprintln("Native scenario-player status mismatch at fixture",index,"owners",test.owner_types,"got",actual,"expected",test.expected_statuses);return false}
		offline:=native_ai_offline_scenario_player_setup(actual)
		if offline.statuses!=test.expected_offline_statuses || offline.human_slot!=test.expected_human_slot {
			fmt.eprintln("Native offline scenario-player setup mismatch at fixture",index,"owners",test.owner_types,"human",offline.human_slot,"expected human",test.expected_human_slot,"statuses",offline.statuses,"expected statuses",test.expected_offline_statuses);return false
		}
	}
	fmt.printf("%d native AI scenario-player status fixtures passed across all 16 PUD slots, including offline human/AI assignment.\n",len(cases))
	return true
}

verify_native_ai_condition_unit_counters :: proc() -> bool {
	cases: []Ai_Condition_Unit_Counter_Case
	if !read_json("analysis/ai_condition_unit_counter_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_condition_unit_counter_cases.py first.");return false}
	defer {
		for &test in cases { delete(test.units) }
		delete(cases)
	}
	if len(cases)!=512 {fmt.eprintln("Expected 512 AI condition-unit-counter fixtures, got",len(cases));return false}
	for test,index in cases {
		actual:=native_ai_initial_condition_counters(test.units)
		if actual!=test.expected {fmt.eprintln("Native AI condition-counter mismatch at fixture",index,"got",actual,"expected",test.expected);return false}
	}
	fmt.printf("%d native AI scenario-start unit-counter fixtures passed across all 16 player slots.\n",len(cases))
	return true
}

verify_native_ai_condition_counter_deltas :: proc() -> bool {
	cases: []Ai_Condition_Counter_Delta_Case
	if !read_json("analysis/ai_condition_counter_delta_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_condition_counter_delta_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 AI condition-counter delta fixtures, got",len(cases));return false}
	for test,index in cases {
		actual:=test.initial
		updated:=native_ai_condition_counter_delta(&actual[test.owner],test.type_flags,test.tracked,test.delta)
		if updated!=test.expected_updated || actual!=test.expected {
			fmt.eprintln("Native AI condition-counter delta mismatch at fixture",index,"owner",test.owner,"flags",test.type_flags,"tracked",test.tracked,"delta",test.delta,"updated",updated,test.expected_updated,"got",actual[test.owner],"expected",test.expected[test.owner]);return false
		}
	}
	fmt.printf("%d native AI live condition-counter delta fixtures passed for all 16 player slots.\n",len(cases))
	return true
}

verify_native_ai_unit_kind_counts :: proc() -> bool {
	cases: []Ai_Native_Unit_Kind_Count_Case
	if !read_json("analysis/ai_unit_kind_count_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_unit_kind_count_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=1920 {fmt.eprintln("Expected 1,920 native AI unit-kind-count fixtures, got",len(cases));return false}
	for test,index in cases {
		actual:=test.initial
		added:=native_ai_unit_kind_count_delta(&actual,test.kind,test.owner,test.native_active,1)
		expected_update:=test.expected_counted && test.native_active
		if added!=expected_update || actual!=test.expected_after_add {
			fmt.eprintln("Native AI unit-kind-count add mismatch at fixture",index,"kind",test.kind,"owner",test.owner,"active",test.native_active,"updated",added,"expected",expected_update,"counts",actual,"expected",test.expected_after_add);return false
		}
		removed:=native_ai_unit_kind_count_delta(&actual,test.kind,test.owner,test.native_active,-1)
		if removed!=expected_update || actual!=test.expected_after_remove {
			fmt.eprintln("Native AI unit-kind-count remove mismatch at fixture",index,"kind",test.kind,"owner",test.owner,"active",test.native_active,"updated",removed,"expected",expected_update,"counts",actual,"expected",test.expected_after_remove);return false
		}
	}
	world:=Pud{units=make([]Placed_Unit,10)}
	defer delete(world.units)
	world.units[0]=Placed_Unit{kind=2,owner=0}
	world.units[1]=Placed_Unit{kind=3,owner=0}
	world.units[2]=Placed_Unit{kind=16,owner=1}
	world.units[3]=Placed_Unit{kind=17,owner=15}
	world.units[4]=Placed_Unit{kind=0,owner=0}
	world.units[5]=Placed_Unit{kind=72,owner=0}
	world.units[6]=Placed_Unit{kind=73,owner=2}
	world.units[7]=Placed_Unit{kind=88,owner=0}
	world.units[8]=Placed_Unit{kind=90,owner=2}
	world.units[9]=Placed_Unit{kind=91,owner=0}
	initial_counts:=native_ai_unit_kind_counts_for_world(&world)
	if initial_counts.peons[0]!=2 || initial_counts.peons[1]!=1 || initial_counts.peons[15]!=1 || initial_counts.shipyards[0]!=1 || initial_counts.shipyards[2]!=1 || initial_counts.keeps[0]!=1 || initial_counts.castles[0]!=1 || initial_counts.castles[2]!=1 {
		fmt.eprintln("Native AI unit-kind scenario-start count mismatch:",initial_counts);return false
	}
	world.ai_unit_kind_counts = initial_counts
	world.ai_condition_counters[0] = Ai_Condition_Unit_Counters{b9ec=4,ba0c=5,ba2c=6}
	row: [8]u8
	row[1] = 1
	ctx := native_ai_condition_context_for_world(&world,0,row)
	if ctx.global_0091b60c!=1 || ctx.global_0091b54c!=1 || ctx.global_0091b56c!=1 || ctx.global_0091b66c[0]!=2 || ctx.global_0091b66c[1]!=1 || ctx.global_0091b9ec!=4 || ctx.global_0091ba0c!=5 || ctx.global_0091ba2c!=6 || ctx.global_00919578_player_row!=row {
		fmt.eprintln("Viewer counters were not assembled into native AI condition context:",ctx);return false
	}
	condition_state: [20]u8
	condition_state[0x13] = 2
	if !native_ai_condition(0,condition_state,ctx) || !native_ai_condition(1,condition_state,ctx) || !native_ai_condition(2,condition_state,ctx) || !native_ai_condition(3,condition_state,ctx) || !native_ai_condition(7,condition_state,ctx) {
		fmt.eprintln("Native AI conditions did not consume the assembled live viewer counters:",ctx);return false
	}
	fmt.printf("%d native AI unit-kind-count add/remove fixtures passed across all 110 unit kinds and 16 owner slots, including peons, shipyards, keeps, castles, and inactive-bit gating.\n",len(cases))
	return true
}

verify_native_ai_offline_relationships :: proc() -> bool {
	cases: []Ai_Relationship_Case
	if !read_json("analysis/ai_offline_relationship_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_offline_relationship_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 offline relationship fixtures, got",len(cases));return false}
	for test,index in cases {
		actual_offline:=native_ai_offline_relationship_rows(test.statuses)
		if actual_offline!=test.expected_offline {fmt.eprintln("Native offline relationship mismatch at fixture",index,"statuses",test.statuses,"got",actual_offline,"expected",test.expected_offline);return false}
		actual_side:=native_ai_side_relationship_rows(test.sides)
		if actual_side!=test.expected_side {fmt.eprintln("Native SIDE relationship mismatch at fixture",index,"sides",test.sides,"got",actual_side,"expected",test.expected_side);return false}
	}
	fmt.printf("%d native offline and SIDE-based relationship-matrix fixtures passed for all 16 slots.\n",len(cases))
	return true
}

verify_native_ai_diplomacy_setters :: proc() -> bool {
	cases: []Ai_Diplomacy_Case
	if !read_json("analysis/ai_diplomacy_setter_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_diplomacy_setter_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 AI diplomacy-setter fixtures, got",len(cases));return false}
	for test,index in cases {
		state:=Ai_Relationship_State{rows=test.initial_rows,shared_vision=test.initial_shared_vision,changed_players=test.initial_changed_players,local_player=test.local_player}
		ok:=false
		if test.mode==0 {ok=native_ai_diplomacy_set_simple(&state,test.player,u8(test.packed),test.control_changed)}
		else if test.mode==1 {ok=native_ai_diplomacy_set_extended(&state,test.player,test.packed,test.shared_vision,test.control_changed)}
		if !ok || state.rows!=test.expected_rows || state.shared_vision!=test.expected_shared_vision || state.changed_players!=test.expected_changed_players || state.render_colors!=test.expected_render_colors {
			fmt.eprintln("Native AI diplomacy-setter mismatch at fixture",index,"mode",test.mode,"player",test.player,"local player",test.local_player,"rows",state.rows[test.player],"expected",test.expected_rows[test.player],"allied-vision mask",state.shared_vision[test.player],test.expected_shared_vision[test.player],"changed",state.changed_players,test.expected_changed_players,"render colors",state.render_colors,test.expected_render_colors);return false
		}
	}
	fmt.printf("%d native live-diplomacy setter and render-cache fixtures passed for both packed row formats.\n",len(cases))
	return true
}

verify_native_ai_conditions :: proc() -> bool {
	cases: []Ai_Condition_Case
	if !read_json("analysis/ai_condition_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_condition_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=2048 {fmt.eprintln("Expected 2,048 AI condition fixtures, got",len(cases));return false}
	for test,index in cases {
		ctx:=Ai_Condition_Context{
			player=test.player,
			global_0091b60c=test.global_0091b60c,
			global_0091b54c=test.global_0091b54c,
			global_0091b56c=test.global_0091b56c,
			global_0091b66c=test.global_0091b66c,
			global_0091b9ec=test.global_0091b9ec,
			global_0091ba0c=test.global_0091ba0c,
			global_0091ba2c=test.global_0091ba2c,
			global_00919578_player_row=test.global_00919578_player_row,
		}
		actual:=native_ai_condition(test.condition,test.state,ctx)
		if actual!=test.expected {fmt.eprintln("Native AI condition mismatch at",index,"condition",test.condition,"player",test.player,"got",actual,"expected",test.expected);return false}
	}
	fmt.printf("%d native AI-condition cases passed across all eight callbacks.\n",len(cases))
	return true
}

verify_native_ai_profiles :: proc() -> bool {
	cases: []Ai_Profile_Case
	if !read_json("analysis/ai_profile_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_profile_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=32 {fmt.eprintln("Expected 32 native AI-profile fixtures, got",len(cases));return false}
	for test,index in cases {
		ai_bin:=test.ai_bin
		for player in 0..<8 {
			state,ok:=native_ai_profile_initialize(test.selectors[player],ai_bin[:])
			if !ok {fmt.eprintln("AI profile initialization rejected fixture",index,"selector",test.selectors[player]);return false}
			ctx:=Ai_Condition_Context{player=u8(player)}
			if !native_ai_command_step(&state,ai_bin[:],ctx) {fmt.eprintln("First AI profile command was rejected at fixture",index,"player",player);return false}
			if state.bytes!=test.expected_states[player] {
				fmt.eprintln("Native AI profile startup mismatch at fixture",index,"player",player,"selector",test.selectors[player],"cursor",ai_profile_state_u32(&state,4),"expected cursor",test.expected_states[player][4]);return false
			}
		}
	}
	fmt.printf("%d native AI profile-startup fixtures passed across eight player slots.\n",len(cases))
	return true
}

verify_native_ai_profile_flags :: proc() -> bool {
	cases: []Ai_Profile_Flag_Case
	if !read_json("analysis/ai_profile_flag_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_profile_flag_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=256 {fmt.eprintln("Expected 256 AI profile-flag fixtures, got",len(cases));return false}
	for test,index in cases {
		ctx:=Ai_Profile_Flag_Context{
			active=test.active,
			threshold_80=test.threshold_80,
			threshold_86=test.threshold_86,
			threshold_88=test.threshold_88,
			threshold_8c=test.threshold_8c,
			threshold_8e=test.threshold_8e,
			threshold_8a=test.threshold_8a,
			enabled_82=test.enabled_82,
			enabled_83=test.enabled_83,
			enabled_84=test.enabled_84,
			enabled_85=test.enabled_85,
			native_flags=test.native_flags,
		}
		actual:=native_ai_profile_flags(test.commands,ctx)
		if actual!=test.expected {fmt.eprintln("Native AI profile-flag mismatch at fixture",index,"player",test.player,"active",test.active,"flags",test.native_flags);return false}
	}
	fmt.printf("%d native AI profile-marker postprocessing cases passed.\n",len(cases))
	return true
}

verify_native_ai_commands :: proc() -> bool {
	cases: []Ai_Command_Case
	if !read_json("analysis/ai_command_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_command_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=4096 {fmt.eprintln("Expected 4,096 AI command fixtures, got",len(cases));return false}
	for test,index in cases {
		if (test.opcode>2 && test.opcode<7) || (test.opcode>10 && test.opcode!=17) || test.opcode_offset<0 || test.opcode_offset>=len(test.program) {fmt.eprintln("Invalid AI command fixture at",index);return false}
		state:=Ai_Profile_State{bytes=test.state}
		program:=test.program
		ai_profile_set_u32(&state,4,u32(test.opcode_offset))
		if !native_ai_command_step(&state,program[:],Ai_Condition_Context{}) {fmt.eprintln("AI command was rejected at",index,"opcode",test.opcode);return false}
		if state.bytes!=test.expected_state || int(ai_profile_state_u32(&state,4))!=test.expected_cursor {
			fmt.eprintln("Native AI command mismatch at",index,"opcode",test.opcode,"cursor",ai_profile_state_u32(&state,4),"expected",test.expected_cursor);return false
		}
	}
	fmt.printf("%d native AI-command cases passed across opcodes 0-3, 7-10, and 17.\n",len(cases))
	conditional_cases: []Ai_Conditional_Command_Case
	if !read_json("analysis/ai_conditional_command_cases.json",&conditional_cases) {fmt.eprintln("Run python tools/generate_ai_command_cases.py after generating AI condition cases.");return false}
	defer delete(conditional_cases)
	if len(conditional_cases)!=2048 {fmt.eprintln("Expected 2,048 conditional AI-command fixtures, got",len(conditional_cases));return false}
	for test,index in conditional_cases {
		if test.condition>=8 || test.player>=8 || test.opcode_offset<0 || test.opcode_offset+1>=len(test.program) || test.program[test.opcode_offset]!=3 || test.program[test.opcode_offset+1]!=test.condition {
			fmt.eprintln("Invalid conditional AI command fixture at",index);return false
		}
		ctx:=Ai_Condition_Context{
			player=test.player,
			global_0091b60c=test.global_0091b60c,
			global_0091b54c=test.global_0091b54c,
			global_0091b56c=test.global_0091b56c,
			global_0091b66c=test.global_0091b66c,
			global_0091b9ec=test.global_0091b9ec,
			global_0091ba0c=test.global_0091ba0c,
			global_0091ba2c=test.global_0091ba2c,
			global_00919578_player_row=test.global_00919578_player_row,
		}
		state:=Ai_Profile_State{bytes=test.state}
		program:=test.program
		ai_profile_set_u32(&state,4,u32(test.opcode_offset))
		if !native_ai_command_step(&state,program[:],ctx) {fmt.eprintln("Conditional AI command was rejected at",index,"condition",test.condition);return false}
		if state.bytes!=test.expected_state || int(ai_profile_state_u32(&state,4))!=test.expected_cursor {
			fmt.eprintln("Native conditional AI command mismatch at",index,"condition",test.condition,"cursor",ai_profile_state_u32(&state,4),"expected",test.expected_cursor);return false
		}
	}
	fmt.printf("%d native conditional AI-command cases passed across all eight conditions.\n",len(conditional_cases))
	return true
}

verify_native_ai_scheduler :: proc() -> bool {
	cases: []Ai_Scheduler_Case
	if !read_json("analysis/ai_scheduler_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_scheduler_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=65 {fmt.eprintln("Expected 65 native AI scheduler fixtures, got",len(cases));return false}
	for test,index in cases {
		ai_bin:=test.ai_bin
		for player in 0..<8 {
			state:=Ai_Profile_State{bytes=test.initial_states[player]}
			ctx:=Ai_Condition_Context{player=u8(player),global_0091b60c=test.condition_0[player]}
			if !native_ai_scheduler_step(&state,ai_bin[:],ctx,test.active[player]!=0,128) {
				fmt.eprintln("AI scheduler rejected fixture",index,"player",player);return false
			}
			if state.bytes!=test.expected_states[player] {
				fmt.eprintln("Native AI scheduler mismatch at fixture",index,"player",player,"wait",ai_profile_state_u32(&state,0),"cursor",ai_profile_state_u32(&state,4))
				for offset in 0..<len(state.bytes) {if state.bytes[offset]!=test.expected_states[player][offset] {fmt.eprintln("  byte",offset,"got",state.bytes[offset],"expected",test.expected_states[player][offset])}}
				return false
			}
		}
	}
	fmt.printf("%d native AI scheduler fixtures passed across eight player slots, including wait countdown, command batches, jumps, conditions, and a 60-command batch.\n",len(cases))
	program:=make([]u8,521)
	defer delete(program)
	program[2]=0;program[3]=2 // selector 1 -> profile header at 512
	program[4]=0xff;program[5]=0xff // selector 2 -> invalid profile offset
	program[512]=4;program[513]=2 // both profile header pointers -> 516
	program[514]=4;program[515]=2
	program[516]=2;program[517]=5 // first command waits five ticks
	selectors: [16]u8
	selectors[0]=1;selectors[1]=2;selectors[2]=2
	statuses: [16]u8
	statuses[0]=1;statuses[2]=1
	world:=Pud{}
	relationships: [16][8]u8
	runtime,failed_players:=native_ai_profile_runtime_initialize(&world,selectors,statuses,relationships,program,128)
	if failed_players!=4 || !runtime.active[0] || runtime.active[1] || runtime.active[2] || ai_profile_state_u32(&runtime.states[0],0)!=5 || ai_profile_state_u32(&runtime.states[0],4)!=521 {
		fmt.eprintln("AI runtime profile startup mismatch:",runtime,"failed players",failed_players);return false
	}
	failed_players=native_ai_profile_runtime_step(&runtime,&world,relationships,program,128)
	if failed_players!=0 || ai_profile_state_u32(&runtime.states[0],0)!=4 || runtime.active[2] {
		fmt.eprintln("AI runtime profile tick mismatch:",runtime,"failed players",failed_players);return false
	}
	fmt.println("AI profile runtime initializes active offline players, skips human/sentinel slots, disables invalid profiles, and advances profile waits.")
	return true
}

verify_native_ai_queued_actions :: proc() -> bool {
	cases: []Ai_Queue_Case
	if !read_json("analysis/ai_queue_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_queue_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=96 {fmt.eprintln("Expected 96 native AI queue fixtures, got",len(cases));return false}
	for test,index in cases {
		for player in 0..<8 {
			state:=Ai_Profile_State{bytes=test.initial_states[player]}
			requests:=native_ai_take_unit_dispatch_requests(&state,test.active[player]!=0,test.has_units[player]!=0)
			if state.bytes!=test.expected_states[player] || requests.count!=test.expected_counts[player] {
				fmt.eprintln("Native AI queue mismatch at fixture",index,"player",player,"requests",requests.count,"expected",test.expected_counts[player]);return false
			}
			for request_index in 0..<int(requests.count) {
				if requests.entries[request_index]!=test.expected_requests[player][request_index] {
					fmt.eprintln("AI queue request decode mismatch at fixture",index,"player",player,"request",request_index);return false
				}
			}
		}
	}
	fmt.printf("%d native AI queue fixtures passed across eight player slots and three request lanes.\n",len(cases))
	return true
}

verify_native_ai_unit_filters :: proc() -> bool {
	cases: []Ai_Unit_Filter_Case
	if !read_json("analysis/ai_unit_filter_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_unit_filter_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=3072 {fmt.eprintln("Expected 3,072 native AI unit-filter fixtures, got",len(cases));return false}
	for test,index in cases {
		if native_ai_unit_matches_dispatch_lane(test.lane,test.unit_flags)!=test.expected {
			fmt.eprintln("Native AI unit-filter mismatch at fixture",index,"lane",test.lane,"flags",test.unit_flags);return false
		}
	}
	for lane in 3..<8 {
		if native_ai_unit_matches_dispatch_lane(u8(lane),0xffffffff) {fmt.eprintln("Unsupported AI unit-filter lane matched",lane);return false}
	}
	fmt.printf("%d native AI unit-filter fixtures passed across all three dispatch lanes.\n",len(cases))
	return true
}

verify_native_ai_opponent_selection :: proc() -> bool {
	cases: []Ai_Opponent_Case
	if !read_json("analysis/ai_opponent_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_opponent_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=768 {fmt.eprintln("Expected 768 native AI opponent-selection fixtures, got",len(cases));return false}
	for test,index in cases {
		actual:=native_ai_select_opponent(test.active,test.priorities)
		if actual!=test.expected {fmt.eprintln("Native AI opponent-selection mismatch at fixture",index,"active",test.active,"priorities",test.priorities,"got",actual,"expected",test.expected);return false}
	}
	fmt.printf("%d native AI opponent-selection fixtures passed, including signed-boundary priorities.\n",len(cases))
	return true
}

verify_native_ai_target_selection :: proc() -> bool {
	cases: []Ai_Target_Selection_Case
	if !read_json("analysis/ai_target_selection_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_target_selection_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 native AI unit-target fixtures, got",len(cases));return false}
	for test,index in cases {
		anchor_x,anchor_y: i16
		if len(test.units)>0 {anchor_x=test.units[0].x;anchor_y=test.units[0].y}
		actual:=native_ai_choose_unit_target(test.units,anchor_x,anchor_y)
		if actual.found!=test.expected_found || (actual.found && (int(actual.x)!=test.expected_x || int(actual.y)!=test.expected_y)) {
			fmt.eprintln("Native AI unit-target mismatch at fixture",index,"found",actual.found,"position",actual.x,actual.y,"expected",test.expected_found,test.expected_x,test.expected_y);return false
		}
	}
	fmt.printf("%d native AI unit-target selection fixtures passed for strategy lane 1.\n",len(cases))
	return true
}

verify_native_ai_target_selection_lane2 :: proc() -> bool {
	cases: []Ai_Target_Selection_Lane2_Case
	if !read_json("analysis/ai_target_selection_lane2_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_target_selection_lane2_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 native AI lane-2 target fixtures, got",len(cases));return false}
	for test,index in cases {
		actual:=native_ai_choose_unit_target_lane2(test.units,i16(test.anchor_x),i16(test.anchor_y))
		if actual.found!=test.expected_found || (actual.found && (int(actual.x)!=test.expected_x || int(actual.y)!=test.expected_y)) {
			fmt.eprintln("Native AI lane-2 target mismatch at fixture",index,"anchor",test.anchor_x,test.anchor_y,"found",actual.found,"position",actual.x,actual.y,"expected",test.expected_found,test.expected_x,test.expected_y);return false
		}
	}
	fmt.printf("%d native AI unit-target selection fixtures passed for strategy lane 2.\n",len(cases))
	return true
}

verify_native_ai_contact_anchors :: proc() -> bool {
	cases: []Ai_Contact_Anchor_Case
	if !read_json("analysis/ai_contact_anchor_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_contact_anchor_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 native AI contact-anchor fixtures, got",len(cases));return false}
	for test,index in cases {
		actual:=native_ai_find_contact_anchor(test.units,test.target_index)
		if actual!=test.expected_index {
			fmt.eprintln("Native AI contact-anchor mismatch at fixture",index,"target",test.target_index,"got",actual,"expected",test.expected_index);return false
		}
	}
	fmt.printf("%d native AI contact-anchor fixtures passed, including region filtering and footprint distance.\n",len(cases))
	return true
}

verify_native_ai_spatial_scores :: proc() -> bool {
	cases: []Ai_Spatial_Score_Case
	if !read_json("analysis/ai_spatial_score_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_spatial_score_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 native AI spatial-score fixtures, got",len(cases));return false}
	for test,index in cases {
		actual:=native_ai_spatial_scores(test.cells,test.type_flags,test.territory_flags,test.priorities,test.divisor)
		if actual!=test.expected {
			fmt.eprintln("Native AI spatial-score mismatch at fixture",index,"divisor",test.divisor,"got",actual,"expected",test.expected);return false
		}
	}
	fmt.printf("%d native AI 8x8 spatial-score fixtures passed across both territory lanes and all 16 owners.\n",len(cases))
	return true
}

verify_native_ai_sector_owners :: proc() -> bool {
	cases: []Ai_Sector_Owner_Case
	if !read_json("analysis/ai_sector_owner_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_sector_owner_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 native AI sector-owner fixtures, got",len(cases));return false}
	for test,index in cases {
		scores:=native_ai_spatial_scores(test.cells,test.type_flags,test.territory_flags,test.priorities,test.divisor)
		owner:=native_ai_select_sector_owner(scores,test.terrain_status)
		if owner!=test.expected_owner {fmt.eprintln("Native AI sector-owner mismatch at",index,"got",owner,"expected",test.expected_owner);return false}
	}
	fmt.printf("%d native AI sector-owner fixtures passed across both influence lanes, neutral terrain, signed scores, and ties.\n",len(cases))
	return true
}

verify_native_ai_sector_terrain :: proc() -> bool {
	cases: []Ai_Sector_Terrain_Case
	if !read_json("analysis/ai_sector_terrain_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_sector_terrain_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 native AI sector-terrain fixtures, got",len(cases));return false}
	for test,index in cases {
		status:=native_ai_sector_terrain_status(test.cell_flags)
		if status!=test.expected_status {fmt.eprintln("Native AI sector-terrain mismatch at",index,"got",status,"expected",test.expected_status);return false}
	}
	fmt.printf("%d native AI sector-terrain fixtures passed for land, water, and ties.\n",len(cases))
	return true
}

verify_native_ai_target_selection_lane0 :: proc() -> bool {
	cases: []Ai_Lane0_Case
	if !read_json("analysis/ai_target_selection_lane0_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_target_selection_lane0_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 native AI lane-0 target fixtures, got",len(cases));return false}
	for test,index in cases {
		actual:=native_ai_choose_unit_target_lane0(test.units,test.sectors,8,8,test.player)
		if actual.found!=test.expected_found || (actual.found && (int(actual.x)!=test.expected_x || int(actual.y)!=test.expected_y)) {
			fmt.eprintln("Native AI lane-0 destination mismatch at",index,"got",actual,"expected",test.expected_found,test.expected_x,test.expected_y);return false
		}
	}
	fmt.printf("%d native AI lane-0 destination fixtures passed for sector selection and friendly-unit redirection.\n",len(cases))
	return true
}

verify_native_ai_order_application :: proc() -> bool {
	cases: []Ai_Order_Case
	if !read_json("analysis/ai_order_application_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_order_application_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 native AI order-application fixtures, got",len(cases));return false}
	terrain:=make([]u16,64*64);defer delete(terrain)
	regions:=make([]u16,64*64);defer delete(regions)
	for test,index in cases {
		if test.map_width!=64 {fmt.eprintln("Unexpected map width in AI order fixture",index,test.map_width);return false}
		for &flags in terrain {flags=0}
		for &region in regions {region=0}
		for cell in test.terrain {
			if cell.x<0 || cell.y<0 || cell.x>=64 || cell.y>=64 {fmt.eprintln("AI order terrain out of bounds at",index);return false}
			terrain[cell.y*64+cell.x]=cell.flags
		}
		for cell in test.regions {
			if cell.x<0 || cell.y<0 || cell.x>=64 || cell.y>=64 {fmt.eprintln("AI order region out of bounds at",index);return false}
			regions[cell.y*64+cell.x]=cell.flags
		}
		actual:=test.initial
		result:=native_ai_apply_order(&actual,test.target_present,test.target_x,test.target_y,test.map_width,terrain[:],regions[:],test.movement_masks,test.order_status)
		if result!=test.expected_result || actual!=test.expected {
			fmt.eprintln("Native AI order-application mismatch at",index,"result/state",result,actual,"expected",test.expected_result,test.expected);return false
		}
	}
	fmt.printf("%d full native AI order-callback fixtures passed for eligibility, blocked-target search, region handoff, null targets, and order-state writes.\n",len(cases))
	return true
}

verify_native_ai_dispatch_batches :: proc() -> bool {
	cases: []Ai_Dispatch_Case
	if !read_json("analysis/ai_dispatch_batch_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_dispatch_batch_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=1536 {fmt.eprintln("Expected 1,536 native AI dispatch-batch fixtures, got",len(cases));return false}
	terrain:=make([]u16,64*64);defer delete(terrain)
	regions:=make([]u16,64*64);defer delete(regions)
	for test,index in cases {
		if test.lane>2 {fmt.eprintln("Unexpected lane in AI dispatch fixture",index,test.lane);return false}
		actual:=test.initial_units
		result:=native_ai_dispatch_batch(test.lane,test.unit_limit,test.active,test.priorities,test.target_units,test.target_lane0_units,test.target_sectors,8,8,actual,64,terrain[:],regions[:],test.movement_masks)
		if result.opponent!=test.expected_opponent {
			fmt.eprintln("Native AI dispatch opponent mismatch at",index,"got",result.opponent,"expected",test.expected_opponent);return false
		}
		if result.target.found!=test.target_found || result.target.x!=test.target_x || result.target.y!=test.target_y {
			fmt.eprintln("Native AI dispatch target mismatch at",index,"got",result.target,"expected",test.target_found,test.target_x,test.target_y);return false
		}
		if result.processed!=test.expected_processed || len(actual)!=len(test.expected_units) {
			fmt.eprintln("Native AI dispatch-batch count mismatch at",index,"got",result.processed,"expected",test.expected_processed);return false
		}
		for unit_index in 0..<len(actual) {
			if actual[unit_index]!=test.expected_units[unit_index] {
				fmt.eprintln("Native AI dispatch-batch unit mismatch at",index,"unit",unit_index,"got",actual[unit_index],"expected",test.expected_units[unit_index]);return false
			}
		}
	}
	fmt.printf("%d native AI dispatch-batch fixtures passed across all three lanes, opponent/target selection, contact anchors, skip flags, and unit limits.\n",len(cases))
	return true
}

verify_native_ai_live_dispatch :: proc() -> bool {
	world:=Pud{width=16,height=16,terrain_flags=make([]u16,256),region_ids=make([]u16,256),units=make([]Placed_Unit,3)}
	defer {delete(world.terrain_flags);delete(world.region_ids);delete(world.units)}
	for &flags in world.terrain_flags {flags=0x40}
	for &region in world.region_ids {region=1}
	world.units[0]=Placed_Unit{x=2,y=2,kind=30,owner=0,value=10}
	world.units[1]=Placed_Unit{x=10,y=10,kind=31,owner=1,value=10}
	world.units[2]=Placed_Unit{x=11,y=10,kind=32,owner=1,value=10}
	assets:=Unit_Assets{rules=make([]Unit_Rule,110),movement_masks=make([]u16,64)}
	defer {delete(assets.rules);delete(assets.movement_masks)}
	assets.rules[30].flags=0x80009
	assets.rules[30].movement_class=2
	assets.rules[30].max_hp=100
	assets.rules[31].flags=0x821
	assets.rules[31].movement_class=2
	assets.rules[31].max_hp=100
	assets.rules[32].flags=1
	assets.rules[32].max_hp=100
	assets.movement_masks[0]=0x9ce
	assets.movement_masks[1]=0x200
	assets.movement_masks[2]=0x903
	assets.ai_spatial_profile.territory_flags[30]=1
	assets.ai_spatial_profile.territory_flags[31]=1
	assets.ai_spatial_profile.kind_priorities[30]=5
	assets.ai_spatial_profile.kind_priorities[31]=5
	assets.ai_spatial_profile.divisor=1
	motions:=make([]Native_Motion,3);defer delete(motions)
	motions[0]=Native_Motion{x=80,y=80}
	motions[1]=Native_Motion{x=336,y=336}
	motions[2]=Native_Motion{x=368,y=336}
	alive:=[3]bool{true,true,true}
	orders:=make([]Move_Order,3);defer {for &order in orders {move_order_clear(&order)};delete(orders)}
	attacks:=make([]Attack_Order,3);defer delete(attacks)
	states:=make([]Ai_Unit_Order_State,3);defer delete(states)
	resume_states:=make([]Ai_Strategic_Resume_State,3);defer delete(resume_states)
	runtime:=Ai_Profile_Runtime{}
	runtime.active[0]=true
	runtime.states[0].bytes[10]=1
	runtime.states[0].bytes[15]=1
	runtime.states[0].bytes[16]=1
	statuses:[16]u8
	statuses[0]=1
	issued:=native_ai_dispatch_profile_tick(&runtime,&world,&assets,motions,alive[:],orders,attacks,&states,&resume_states,statuses)
	if issued!=1 || !orders[0].active || states[0].order_status!=2 || states[0].goal_x!=10 || states[0].goal_y!=10 {
		fmt.eprintln("Live AI lane-1 dispatch failed to order the unit toward its normalized target:",issued,orders[0],states[0]);return false
	}
	runtime.states[0].bytes[10]=1
	issued=native_ai_dispatch_profile_tick(&runtime,&world,&assets,motions,alive[:],orders,attacks,&states,&resume_states,statuses)
	if issued!=0 || !orders[0].active {fmt.eprintln("Live AI dispatch repeated an order while its native order state was active.");return false}
	move_order_clear(&orders[0])
	attacks[0].active=true
	runtime.states[0].bytes[10]=1
	issued=native_ai_dispatch_profile_tick(&runtime,&world,&assets,motions,alive[:],orders,attacks,&states,&resume_states,statuses)
	if issued!=0 || !attacks[0].active {fmt.eprintln("Live AI dispatch replaced an active combat order.");return false}
	attacks[0]={}
	assets.rules[30].flags=0x80001
	assets.rules[30].movement_class=0
	assets.rules[31].flags=0x821
	assets.rules[32].flags=1
	for &flags in world.terrain_flags {flags=1}
	runtime.states[0].bytes[9]=1
	runtime.states[0].bytes[13]=1
	runtime.states[0].bytes[14]=1
	issued=native_ai_dispatch_profile_tick(&runtime,&world,&assets,motions,alive[:],orders,attacks,&states,&resume_states,statuses)
	if issued!=1 || !orders[0].active || states[0].goal_x!=11 || states[0].goal_y!=10 {
		fmt.eprintln("Live AI lane-0 dispatch failed to rally toward the opponent's owned sector:",issued,orders[0],states[0]);return false
	}
	move_order_clear(&orders[0])
	assets.rules[30].flags=0x80003
	runtime.states[0].bytes[11]=1
	runtime.states[0].bytes[17]=1
	runtime.states[0].bytes[18]=1
	issued=native_ai_dispatch_profile_tick(&runtime,&world,&assets,motions,alive[:],orders,attacks,&states,&resume_states,statuses)
	if issued!=1 || !orders[0].active || states[0].goal_x!=11 || states[0].goal_y!=10 {
		fmt.eprintln("Live AI lane-2 dispatch failed to order the unit toward its selected target:",issued,orders[0],states[0]);return false
	}
	if !resume_states[0].has_goal || resume_states[0].goal_x!=11 || resume_states[0].goal_y!=10 {
		fmt.eprintln("Live AI dispatch did not retain its strategic waypoint:",resume_states[0]);return false
	}
	fmt.println("Live AI lane-0, lane-1, and lane-2 requests issue viewer movement routes.")
	return true
}

verify_native_ai_auto_acquire :: proc() -> bool {
	world := Pud{width=16,height=16,units=make([]Placed_Unit,4)}
	defer {delete(world.units)}
	world.units[0]=Placed_Unit{x=2,y=2,kind=30,owner=1}
	world.units[1]=Placed_Unit{x=6,y=2,kind=31,owner=0}
	world.units[2]=Placed_Unit{x=3,y=2,kind=31,owner=2}
	world.units[3]=Placed_Unit{x=4,y=2,kind=31,owner=3}
	assets := Unit_Assets{rules=make([]Unit_Rule,32),movement_masks=make([]u16,3)}
	defer {delete(assets.rules);delete(assets.movement_masks)}
	assets.rules[30]=Unit_Rule{flags=0x80001,sight_range=5,acquire_computer=5,vision_range=5,target_priority=128,target_mask=1,weapon_type=0x1d,footprint_w=1,footprint_h=1}
	assets.rules[31]=Unit_Rule{flags=0x80001,sight_range=5,acquire_computer=5,vision_range=5,target_priority=128,target_mask=1,weapon_type=0x1d,footprint_w=1,footprint_h=1}
	motions:=make([]Native_Motion,4);defer delete(motions)
	for unit,index in world.units {motions[index]=Native_Motion{x=i16(int(unit.x)*32+16),y=i16(int(unit.y)*32+16)}}
	alive:=[4]bool{true,true,true,true}
	orders:=make([]Move_Order,4);defer {for &order in orders {move_order_clear(&order)};delete(orders)}
	attacks:=make([]Attack_Order,4);defer delete(attacks)
	build_orders:=make([]Build_Order,4);defer delete(build_orders)
	harvest_orders:=make([]Harvest_Order,4);defer delete(harvest_orders)
	resume_states:=make([]Ai_Strategic_Resume_State,4);defer delete(resume_states)
	resume_states[0]=Ai_Strategic_Resume_State{goal_x=10,goal_y=2,has_goal=true}
	orders[2].active=true
	statuses:[16]u8
	statuses[0]=0;statuses[1]=1;statuses[2]=1;statuses[3]=3
	relationships:=native_ai_offline_relationship_rows(statuses)
	acquisition:=Match_State{world=world,assets=assets,motions=motions,alive=alive[:],orders=orders,attacks=attacks,build_orders=build_orders,harvest_orders=harvest_orders,ai_resume_states=resume_states,offline_relationships=relationships,campaign_local_player=-1}
	acquisition.offline_setup.statuses=statuses
	// Only the computer owner is under test; human owners are targets.
	acquisition.offline_setup.statuses[0]=2

	if acquired:=match_acquire_combat_targets(&acquisition); acquired!=1 || !attacks[0].active || attacks[0].target!=3 || !resume_states[0].suspended {
		fmt.eprintln("Idle AI did not choose its nearest hostile while ignoring a closer allied unit:",acquired,attacks[0]);return false
	}
	attacks[0]={}
	resume_states[0].suspended=false
	motions[3].x=15*32+16
	if acquired:=match_acquire_combat_targets(&acquisition); acquired!=1 || !attacks[0].active || attacks[0].target!=1 || !resume_states[0].suspended {
		fmt.eprintln("Idle AI failed to choose the remaining hostile within sight:",acquired,attacks[0]);return false
	}
	attacks[0]={}
	orders[0].active=true
	if acquired:=match_acquire_combat_targets(&acquisition); acquired!=0 || attacks[0].active {
		fmt.eprintln("AI target scan interrupted an active movement order:",acquired,attacks[0]);return false
	}
	if resumed:=native_ai_resume_strategic_orders(&world,&assets,motions,alive[:],orders,attacks,build_orders,harvest_orders,resume_states,statuses); resumed!=0 || !resume_states[0].suspended {
		fmt.eprintln("AI resumed a strategic route before its current movement order ended:",resumed,resume_states[0]);return false
	}
	orders[0].active=false
	alive[1]=false
	if resumed:=native_ai_resume_strategic_orders(&world,&assets,motions,alive[:],orders,attacks,build_orders,harvest_orders,resume_states,statuses); resumed!=1 || !orders[0].active || resume_states[0].suspended || len(orders[0].path)==0 || orders[0].path[len(orders[0].path)-1]!=(Move_Point{x=10,y=2}) {
		fmt.eprintln("AI failed to resume its saved strategic waypoint after combat:",resumed,orders[0],resume_states[0]);return false
	}
	fmt.println("Offline AI target acquisition respects sight, diplomacy, and active routes, then resumes its saved waypoint after combat.")
	return true
}

verify_native_ai_target_normalization :: proc() -> bool {
	cases: []Ai_Target_Normalization_Case
	if !read_json("analysis/ai_target_normalization_cases.json",&cases) {fmt.eprintln("Run python tools/generate_ai_target_normalization_cases.py first.");return false}
	defer delete(cases)
	if len(cases)!=512 {fmt.eprintln("Expected 512 native AI target-normalization fixtures, got",len(cases));return false}
	terrain:=make([]u16,64*64);defer delete(terrain)
	for test,index in cases {
		for &flags in terrain {flags=0}
		for cell in test.terrain {
			if cell.x<0 || cell.y<0 || cell.x>=64 || cell.y>=64 {fmt.eprintln("AI target-normalization terrain out of bounds at",index);return false}
			terrain[cell.y*64+cell.x]=cell.flags
		}
		actual:=native_ai_resolve_blocked_target(64,terrain[:],test.target_x,test.target_y,test.trigger_mask,test.passable_flag,test.movement_mask)
		if actual.found!=test.expected_found || actual.x!=test.expected_x || actual.y!=test.expected_y {
			fmt.eprintln("Native AI target-normalization mismatch at",index,"mode",test.mode,"got",actual,"expected",test.expected_found,test.expected_x,test.expected_y);return false
		}
	}
	fmt.printf("%d native AI blocked-destination normalization fixtures passed across both movement classes and map-edge failures.\n",len(cases))
	return true
}

verify_map_upgrade_overrides :: proc() -> bool {
	assets:=Unit_Assets{upgrades=make([]Upgrade_Rule,52)}
	defer delete(assets.upgrades)
	for &upgrade,index in assets.upgrades {upgrade=Upgrade_Rule{duration=index+1,effect_group=7}}
	fixture:=make([]u8,780);defer delete(fixture)
	fixture[5]=77
	fixture[52+5*2]=0x34;fixture[52+5*2+1]=0x12
	fixture[156+5*2]=0x78;fixture[156+5*2+1]=0x56
	fixture[260+5*2]=0xbc;fixture[260+5*2+1]=0x9a
	fixture[364+5*2]=0x21;fixture[364+5*2+1]=0x43
	fixture[468+5*2]=0x65;fixture[468+5*2+1]=0x87
	fixture[572+5*4]=0x89;fixture[572+5*4+1]=0x67;fixture[572+5*4+2]=0x45;fixture[572+5*4+3]=0x23
	if !apply_map_upgrade_overrides(&assets,fixture) {fmt.eprintln("Valid PUD upgrade override was rejected.");return false}
	actual:=assets.upgrades[5]
	neighbor:=assets.upgrades[4]
	if actual.duration!=77 || actual.gold_cost!=0x1234 || actual.lumber_cost!=0x5678 || actual.oil_cost!=0x9abc || actual.icon!=0x4321 || actual.effect_group!=0x8765 || actual.completion_mask!=0x23456789 || neighbor!=(Upgrade_Rule{}) {
		fmt.eprintln("PUD upgrade override fields or record boundaries mismatch:",actual,assets.upgrades[4]);return false
	}
	if !apply_map_upgrade_overrides(&assets,nil) || apply_map_upgrade_overrides(&assets,fixture[:len(fixture)-1]) {
		fmt.eprintln("Empty or malformed PUD upgrade override handling mismatch.");return false
	}
	fmt.println("Descriptor-backed PUD UGRD overrides passed for all seven upgrade fields.")
	return true
}

verify_native_training :: proc() -> bool {
	native_cases: []Training_Prerequisite_Case
	if !read_json("analysis/training_prereq_cases.json",&native_cases) {fmt.eprintln("Run python tools/generate_training_prereq_cases.py first.");return false}
	defer delete(native_cases)
	group_kinds := [5]u8{76,82,66,68,78}
	fixture_world := Pud{units=make([]Placed_Unit,6)}
	defer delete(fixture_world.units)
	fixture_alive := make([]bool,6);defer delete(fixture_alive)
	for &is_alive in fixture_alive {is_alive=true}
	for test,index in native_cases {
		fixture_world.units[0] = Placed_Unit{kind=test.producer,owner=0}
		for group in 0..<5 {
			owner := u8(15)
			if test.groups & (u8(1) << u8(group)) != 0 {owner=0}
			fixture_world.units[group+1] = Placed_Unit{kind=group_kinds[group],owner=owner}
		}
		fixture_world.player_native_variant[0] = test.player_flag != 0
		fixture_world.player_upgrade_flags[0] = 0
		if test.upgrade_on {fixture_world.player_upgrade_flags[0]=0x100000}
		actual := native_training_prerequisites_met(&fixture_world,fixture_alive,0,test.item)
		if actual != test.expected {
			fmt.eprintln("Native producer prerequisite mismatch at",index,"item",test.item,"groups",test.groups,"upgrade",test.upgrade_on,"player flag",test.player_flag,"got",actual,"expected",test.expected)
			return false
		}
	}
	fmt.printf("%d native producer and technology prerequisite cases passed.\n",len(native_cases))

	choices, count := native_training_choices(60)
	if count != 6 || choices[0] != 0 || choices[1] != 4 || choices[2] != 6 || choices[3] != 8 || choices[4] != 12 || choices[5] != 18 {
		fmt.eprintln("Native producer-kind-60 training table mismatch:", choices, count)
		return false
	}
	choices, count = native_training_choices(74)
	if count != 1 || choices[0] != 2 {
		fmt.eprintln("Native producer-kind-74 training table mismatch:", choices, count)
		return false
	}
	choices, count = native_training_choices(72)
	if count != 5 || choices[0] != 26 || choices[1] != 28 || choices[2] != 30 || choices[3] != 32 || choices[4] != 38 {
		fmt.eprintln("Native goblin workshop training table mismatch:", choices, count)
		return false
	}

	tech_world := Pud{units=make([]Placed_Unit,8)}
    for &flags in tech_world.player_scenario_action_flags {flags=0xffffffff}
	defer delete(tech_world.units)
	tech_world.units[0] = Placed_Unit{kind=60,owner=0}
	tech_world.units[1] = Placed_Unit{kind=76,owner=0}
	tech_world.units[2] = Placed_Unit{kind=82,owner=0}
	tech_world.units[3] = Placed_Unit{kind=66,owner=0}
	tech_world.units[4] = Placed_Unit{kind=61,owner=1}
	tech_world.units[5] = Placed_Unit{kind=77,owner=1}
	tech_world.units[6] = Placed_Unit{kind=83,owner=1}
	tech_world.units[7] = Placed_Unit{kind=67,owner=1}
	tech_world.player_side[1] = 1
	tech_alive := make([]bool,len(tech_world.units));defer delete(tech_alive)
	for &is_alive in tech_alive {is_alive=true}
	tech_construction := make([]Construction_State,len(tech_world.units));defer delete(tech_construction)
	available, available_count := native_training_choices_for_producer(&tech_world,tech_alive,tech_construction,0)
	if available_count != 4 || available[0] != 0 || available[1] != 4 || available[2] != 6 || available[3] != 8 {
		fmt.eprintln("Native producer prerequisites did not gate units by building counts:",available,available_count)
		return false
	}
	tech_world.player_upgrade_flags[0] = 0x100000
	available, available_count = native_training_choices_for_producer(&tech_world,tech_alive,tech_construction,0)
	if available_count != 4 || available[0] != 0 || available[1] != 4 || available[2] != 8 || available[3] != 12 {
		fmt.eprintln("Native production upgrade bit did not switch the eligible product:",available,available_count)
		return false
	}
	tech_alive[2] = false // Losing the required building must revoke its options.
	available, available_count = native_training_choices_for_producer(&tech_world,tech_alive,tech_construction,0)
	if available_count != 2 || available[0] != 0 || available[1] != 8 {
		fmt.eprintln("Native production prerequisites retained options after a required building was lost:",available,available_count)
		return false
	}
	available, available_count = native_training_choices_for_producer(&tech_world,tech_alive,tech_construction,4)
	if available_count != 4 || available[0] != 1 || available[1] != 5 || available[2] != 7 || available[3] != 9 {
		fmt.eprintln("Native producer variant prerequisites mismatch:",available,available_count)
		return false
	}
	tech_world.player_native_variant[1] = true
	available, available_count = native_training_choices_for_producer(&tech_world,tech_alive,tech_construction,4)
	if available_count != 4 || available[0] != 1 || available[1] != 5 || available[2] != 7 || available[3] != 19 {
		fmt.eprintln("Native per-player variant flag did not switch producer choice:",available,available_count)
		return false
	}
	tech_construction[4] = native_construction_initialize(500,3)
	tech_order_assets := Unit_Assets{rules=make([]Unit_Rule,110)};defer delete(tech_order_assets.rules)
	tech_order_assets.rules[1].construction_rate = 1
	tech_orders := make([]Training_Order,len(tech_world.units));defer delete(tech_orders)
	available, available_count = native_training_choices_for_producer(&tech_world,tech_alive,tech_construction,4)
	// This producer/prerequisite component fixture supplies one free food slot.
	if available_count != 0 || start_training_order(&tech_world,&tech_order_assets,tech_orders,tech_alive,tech_construction,4,1,nil,{capacity=1}) {
		fmt.eprintln("An unfinished building offered or accepted a production order.")
		return false
	}
	tech_construction[4].complete = true
	available, available_count = native_training_choices_for_producer(&tech_world,tech_alive,tech_construction,4)
	if available_count != 4 || !start_training_order(&tech_world,&tech_order_assets,tech_orders,tech_alive,tech_construction,4,1,nil,{capacity=1}) {
		fmt.eprintln("A completed building did not restore its eligible production choices.")
		return false
	}
	duration_assets := Unit_Assets{rules=make([]Unit_Rule,1)}
	defer delete(duration_assets.rules)
	duration_assets.rules[0].construction_rate = 3
	if native_training_duration(&duration_assets,0) != 6 {
		fmt.eprintln("Native unit production duration did not use twice the unitdata rate.")
		return false
	}

	assets := Unit_Assets{rules=make([]Unit_Rule,110),movement_masks=make([]u16,64),script=make([]u8,128)}
	defer {delete(assets.rules);delete(assets.movement_masks);delete(assets.script)}
	ground_flags := [1]u16{0}
	assets.movement_flags = ground_flags[:]
	assets.rules[0] = Unit_Rule{kind=0,footprint_w=1,footprint_h=1,max_hp=60,construction_rate=1,gold_cost=10,movement_class=0,flags=0x80001}
	assets.rules[60] = Unit_Rule{kind=60,footprint_w=2,footprint_h=2,max_hp=500,flags=0x20}
	assets.movement_masks[0] = 0x80
	world := Pud{width=12,height=12,units=make([]Placed_Unit,1),terrain_flags=make([]u16,144)}
    world.player_scenario_action_flags[0]=0xffffffff
	defer {delete(world.units);delete(world.terrain_flags)}
	world.units[0] = Placed_Unit{x=5,y=5,kind=60,owner=0}
	world.ai_condition_counters=native_ai_condition_counters_for_world(&world,&assets)
	world.player_resources[0].gold = 100
	motions := make([]Native_Motion,1);defer delete(motions)
	motions[0] = Native_Motion{x=6*32,y=6*32}
	alive := make([]bool,1);defer delete(alive);alive[0]=true
	hit_points := make([]int,1);defer delete(hit_points);hit_points[0]=500
	move_orders := make([]Move_Order,1);defer delete(move_orders)
	attacks := make([]Attack_Order,1);defer delete(attacks)
	construction := make([]Construction_State,1);defer delete(construction)
	build_orders := make([]Build_Order,1);defer delete(build_orders)
	harvest_orders := make([]Harvest_Order,1);defer delete(harvest_orders)
	gold_mine_stock := make([]int,1);defer delete(gold_mine_stock)
	training_orders := make([]Training_Order,1);defer delete(training_orders)
	render_order := make([]int,1);defer delete(render_order);render_order[0]=0
	render_count := 1
	if !start_training_order(&world,&assets,training_orders,alive,construction,0,0,nil,{capacity=3}) || world.player_resources[0].gold != 90 {
		fmt.eprintln("Native training did not charge the unitdata cost when started.")
		return false
	}
	advance_training_orders(&world,&assets,&motions,&alive,&hit_points,&move_orders,&attacks,&construction,&build_orders,&harvest_orders,&gold_mine_stock,&training_orders,&render_order,&render_count)
	if len(world.units) != 1 || training_orders[0].progress != 1 {
		fmt.eprintln("Native training progress did not advance one unitdata tick.")
		return false
	}
	advance_training_orders(&world,&assets,&motions,&alive,&hit_points,&move_orders,&attacks,&construction,&build_orders,&harvest_orders,&gold_mine_stock,&training_orders,&render_order,&render_count)
	if len(world.units)!=1 || !training_orders[0].active || training_orders[0].progress!=2 {fmt.eprintln("Training should remain active for its full-progress visit.");return false}
	advance_training_orders(&world,&assets,&motions,&alive,&hit_points,&move_orders,&attacks,&construction,&build_orders,&harvest_orders,&gold_mine_stock,&training_orders,&render_order,&render_count)
	if len(world.units) != 2 || world.units[1].kind != 0 || world.units[1].owner != 0 || hit_points[1] != 60 || training_orders[0].active || world.player_resources[0].gold != 90 || render_count != 2 || world.ai_condition_counters[0].b9ec!=1 {
		fmt.eprintln("Native training completion, spawn, or cost accounting mismatch:",len(world.units),training_orders[0],world.player_resources[0],render_count)
		return false
	}

	// A full movement-blocked map makes the native completion attempt fail;
	// the unit is not created and its resources are refunded.
	for &flag in world.terrain_flags {flag=0x80}
	world.player_resources[0].gold = 90
	if !start_training_order(&world,&assets,training_orders,alive,construction,0,0,nil,{used=1,capacity=3}) {fmt.eprintln("Could not start blocked-spawn training fixture.");return false}
	advance_training_orders(&world,&assets,&motions,&alive,&hit_points,&move_orders,&attacks,&construction,&build_orders,&harvest_orders,&gold_mine_stock,&training_orders,&render_order,&render_count)
	advance_training_orders(&world,&assets,&motions,&alive,&hit_points,&move_orders,&attacks,&construction,&build_orders,&harvest_orders,&gold_mine_stock,&training_orders,&render_order,&render_count)
	advance_training_orders(&world,&assets,&motions,&alive,&hit_points,&move_orders,&attacks,&construction,&build_orders,&harvest_orders,&gold_mine_stock,&training_orders,&render_order,&render_count)
	if len(world.units) != 2 || world.player_resources[0].gold != 90 || training_orders[0].active {
		fmt.eprintln("Native failed spawn did not refund cost and clear the training order.")
		return false
	}
	// Exercise the native peon-kind count through the real viewer
	// spawn and death paths; the training fixture above creates a non-worker.
	assets.rules[2]=Unit_Rule{kind=2,footprint_w=1,footprint_h=1,max_hp=30,construction_rate=1,movement_class=0}
	for &flag in world.terrain_flags {flag=0}
	if !spawn_trained_unit(&world,&assets,&motions,&alive,&hit_points,&move_orders,&attacks,&construction,&build_orders,&harvest_orders,&gold_mine_stock,&training_orders,&render_order,&render_count,0,2) || world.ai_unit_kind_counts.peons[0]!=1 {
		fmt.eprintln("Viewer training spawn did not increment the native peon-class AI count:",world.ai_unit_kind_counts.peons[0]);return false
	}
	death_effects:=make([]Death_Effect,0);defer delete(death_effects)
	impact_effects:=make([]Death_Effect,0);defer delete(impact_effects)
	projectiles:=make([]Projectile,0);defer delete(projectiles)
	selected:=-1
	worker_index:=len(world.units)-1
	remove_dead_unit(&world,&assets,worker_index,alive,hit_points,motions,assets.script,death_effects,impact_effects,attacks,move_orders,projectiles,&selected)
	if world.ai_unit_kind_counts.peons[0]!=0 || alive[worker_index] {fmt.eprintln("Viewer worker death did not decrement the native peon-class AI count:",world.ai_unit_kind_counts.peons[0]);return false}
	remove_dead_unit(&world,&assets,worker_index,alive,hit_points,motions,assets.script,death_effects,impact_effects,attacks,move_orders,projectiles,&selected)
	if world.ai_unit_kind_counts.peons[0]!=0 {fmt.eprintln("Repeated worker death decremented the native peon-class AI count twice:",world.ai_unit_kind_counts.peons[0]);return false}
	fmt.println("Native producer tables, building-count prerequisites, upgrade gating, costs, duration, completion spawn, blocked-spawn refund, and peon-count lifecycle passed.")
	return true
}

verify_native_research :: proc() -> bool {
	assets := Unit_Assets{rules=make([]Unit_Rule,110),upgrades=make([]Upgrade_Rule,32)}
	defer {delete(assets.rules);delete(assets.upgrades)}
	assets.rules[8].max_hp=40
	assets.rules[9].max_hp=50
	assets.rules[18].max_hp=70
	assets.rules[19].max_hp=80
	for &rule,i in assets.upgrades {
		group := 1
		if i >= 4 && i < 8 {group=0}
		else if i >= 8 && i < 12 {group=2}
		else if i >= 12 && i < 16 {group=3}
		else if i >= 16 && i < 20 {group=4}
		else if i >= 20 && i < 24 {group=6}
		else if i >= 24 {group=7+(i-24)%4}
		mask:=u32(1)<<u32(i)
		if i>=24 {mask=u32(1)<<u32(16+(i-24)%4)} // Ranger/Berserker pairs share effect bits.
		rule=Upgrade_Rule{duration=1,gold_cost=10,lumber_cost=5,effect_group=group,completion_mask=mask}
	}
	world := Pud{units=make([]Placed_Unit,9)}
	defer delete(world.units)
	for player in 0..<16 { world.player_tech_availability[player] = 0xffffffff }
	world.units[0]=Placed_Unit{kind=82,owner=0}
	world.units[1]=Placed_Unit{kind=82,owner=0}
	world.units[2]=Placed_Unit{kind=76,owner=0}
	world.units[3]=Placed_Unit{kind=77,owner=0}
	world.units[4]=Placed_Unit{kind=35,owner=0} // Naval units do not satisfy the ranged candidate gate.
	world.units[5]=Placed_Unit{kind=8,owner=0}
	world.units[6]=Placed_Unit{kind=9,owner=0}
	world.units[7]=Placed_Unit{kind=8,owner=1}
	world.units[8]=Placed_Unit{kind=88,owner=0}
	world.player_resources[0]=Player_Resources{gold=1000,lumber=1000,oil=1000}
	alive:=make([]bool,9);defer delete(alive);for &value in alive {value=true};alive[8]=false
	construction:=make([]Construction_State,9);defer delete(construction)
	training:=make([]Training_Order,9);defer delete(training)
	orders:=make([]Research_Order,9);defer delete(orders)
	hit_points:=make([]int,9);defer delete(hit_points)
	hit_points[5]=25;hit_points[6]=30;hit_points[7]=45
	motions:=make([]Native_Motion,9);defer delete(motions)
	choices,count:=native_research_choices_for_building(&world,&assets,alive,construction,0)
	if count!=3 || choices[0]!=0 || choices[1]!=8 || choices[2]!=22 {
		fmt.eprintln("Native blacksmith research slots or level-zero gates mismatch:",choices,count);return false
	}
	if !native_campaign_apply_scenario_masks(&world,0,6) { fmt.eprintln("Could not apply the Human mission 6 native research-availability mask.");return false }
	choices,count=native_research_choices_for_building(&world,&assets,alive,construction,0)
	if count!=2 || choices[0]!=0 || choices[1]!=8 { fmt.eprintln("Campaign scenario tech mask did not hide unavailable upgrade slot 22:",choices,count);return false }
	world.player_tech_availability[0]=0xffffffff
	world.player_pending_upgrades[0]=0
	if !start_research_order(&world,&assets,orders,training,alive,construction,0,0) || world.player_resources[0]!=(Player_Resources{gold=990,lumber=995,oil=1000}) {
		fmt.eprintln("Native research start did not charge its upgrade cost.");return false
	}
	if world.player_pending_upgrades[0]!=1 || start_research_order(&world,&assets,orders,training,alive,construction,1,0) {
		fmt.eprintln("Native pending-upgrade mask did not block duplicate research.");return false
	}
	advance_research_orders(&world,&assets,alive,hit_points,motions,orders)
	if orders[0].progress!=1 || world.player_upgrade_levels[0][1]!=0 || world.player_pending_upgrades[0]!=1 {
		fmt.eprintln("Native research did not retain pending state through its first tick.");return false
	}
	advance_research_orders(&world,&assets,alive,hit_points,motions,orders)
	if !orders[0].active || orders[0].progress!=2 || world.player_upgrade_levels[0][1]!=0 {fmt.eprintln("Research should remain pending at full progress.");return false}
	advance_research_orders(&world,&assets,alive,hit_points,motions,orders)
	if orders[0].active || world.player_upgrade_levels[0][1]!=1 || world.player_pending_upgrades[0]!=0 {
		fmt.eprintln("Native research completion did not advance and clear its level gate.");return false
	}
	choices,count=native_research_choices_for_building(&world,&assets,alive,construction,0)
	if count!=3 || choices[0]!=1 || choices[1]!=8 || choices[2]!=22 {
		fmt.eprintln("Native research did not offer the next level after completion:",choices,count);return false
	}
	construction[1]=Construction_State{active=true}
	choices,count=native_research_choices_for_building(&world,&assets,alive,construction,1)
	if count!=0 || start_research_order(&world,&assets,orders,training,alive,construction,1,8) {
		fmt.eprintln("An unfinished building accepted a research order.");return false
	}
	construction[1]={}
	if !start_research_order(&world,&assets,orders,training,alive,construction,1,8) {fmt.eprintln("A completed research building could not start a second upgrade.");return false}
	alive[1]=false
	advance_research_orders(&world,&assets,alive,hit_points,motions,orders)
	if orders[1].active || world.player_pending_upgrades[0]&(u32(1)<<8)!=0 || world.player_resources[0]!=(Player_Resources{gold=990,lumber=995,oil=1000}) {
		fmt.eprintln("Destroyed research building did not clear pending state and refund resources.");return false
	}
	world.units[5].kind=18;world.units[6].kind=19
	choices,count=native_research_choices_for_building(&world,&assets,alive,construction,2)
	if count!=1 || choices[0]!=4 {fmt.eprintln("Ranger Training became available without a Keep/Castle:",choices,count);return false}
	alive[8]=true;_=native_ai_unit_kind_count_apply_unit(&world,world.units[8],1)
	world.units[5].kind=8;world.units[6].kind=9
	choices,count=native_research_choices_for_building(&world,&assets,alive,construction,2)
	if count!=2 || choices[0]!=4 || choices[1]!=24 {fmt.eprintln("Human lumber mill failed to expose Ranger Training with an owned Keep:",choices,count);return false}
	choices,count=native_research_choices_for_building(&world,&assets,alive,construction,3)
	if count!=2 || choices[0]!=6 || choices[1]!=28 {fmt.eprintln("Orc lumber mill failed to expose Berserker Training with an owned Keep:",choices,count);return false}
	if !start_research_order(&world,&assets,orders,training,alive,construction,2,24) || world.player_pending_upgrades[0]!=(u32(1)<<16) {
		fmt.eprintln("Ranger Training did not start with its shared owner-wide pending mask.");return false
	}
	choices,count=native_research_choices_for_building(&world,&assets,alive,construction,3)
	if count!=1 || choices[0]!=6 {fmt.eprintln("A pending Ranger Training did not block Berserker Training:",choices,count);return false}
	advance_research_orders(&world,&assets,alive,hit_points,motions,orders)
	advance_research_orders(&world,&assets,alive,hit_points,motions,orders)
	advance_research_orders(&world,&assets,alive,hit_points,motions,orders)
	if orders[2].active || world.player_upgrade_levels[0][7]!=1 || world.player_pending_upgrades[0]&(u32(1)<<16)!=0 {
		fmt.eprintln("Completing Ranger Training failed to advance group 7 and clear pending state.");return false
	}
	if world.units[5].kind!=18 || world.units[6].kind!=19 || world.units[7].kind!=8 || hit_points[5]!=55 || hit_points[6]!=60 || hit_points[7]!=45 {
		fmt.eprintln("Ranger Training did not convert only the owner's Archers/Axethrowers or adjust their health:",world.units[5],world.units[6],world.units[7],hit_points[5],hit_points[6],hit_points[7]);return false
	}
	choices,count=native_research_choices_for_building(&world,&assets,alive,construction,2)
	if count!=4 || choices[0]!=4 || choices[1]!=25 || choices[2]!=26 || choices[3]!=27 {fmt.eprintln("Completed Ranger Training did not unlock its row-7 ranged upgrades:",choices,count);return false}
	choices,count=native_research_choices_for_building(&world,&assets,alive,construction,3)
	if count!=4 || choices[0]!=6 || choices[1]!=29 || choices[2]!=30 || choices[3]!=31 {fmt.eprintln("Native-variant Troll lumber-mill Berserker upgrades did not match:",choices,count);return false}
	if !start_research_order(&world,&assets,orders,training,alive,construction,2,25) || world.player_pending_upgrades[0]!=(u32(1)<<17) {
		fmt.eprintln("Longbows did not use the shared Ranger/Berserker pending mask.");return false
	}
	choices,count=native_research_choices_for_building(&world,&assets,alive,construction,3)
	if count!=3 || choices[0]!=6 || choices[1]!=30 || choices[2]!=31 {fmt.eprintln("A pending Longbows research did not block its Berserker counterpart:",choices,count);return false}
	advance_research_orders(&world,&assets,alive,hit_points,motions,orders)
	advance_research_orders(&world,&assets,alive,hit_points,motions,orders)
	advance_research_orders(&world,&assets,alive,hit_points,motions,orders)
	if orders[2].active || world.player_upgrade_levels[0][8]!=1 || world.player_pending_upgrades[0]&(u32(1)<<17)!=0 {
		fmt.eprintln("Completing Longbows failed to advance group 8 and clear pending state.");return false
	}
	choices,count=native_research_choices_for_building(&world,&assets,alive,construction,2)
	if count!=3 || choices[0]!=4 || choices[1]!=26 || choices[2]!=27 {fmt.eprintln("Completed Longbows remained available or blocked later Ranger upgrades:",choices,count);return false}
	fmt.println("Native research producer slots, level gates, pending masks, costs, duration, cancellation refund, ranged candidate checks, unit conversion, and player-variant gates passed.")
	return true
}

verify_native_harvest :: proc() -> bool {
	if !verify_harvest_structure_bonuses() {return false}
	if !verify_harvest_depot_eligibility() {return false}
	resources := Player_Resources{}
	flags,accepted := native_harvest_deposit(&resources,0xa0,0,0x1000,Native_Harvest_Bonuses{})
	if !accepted || resources != (Player_Resources{gold=100}) || flags != 0x84 {
		fmt.eprintln("Native gold delivery/default payout mismatch:",resources,flags,accepted);return false
	}
	resources={}
	flags,accepted=native_harvest_deposit(&resources,0xa0,0,0x1000,Native_Harvest_Bonuses{gold_bonus=true,gold_secondary_bonus=true})
	if !accepted || resources.gold!=120 {fmt.eprintln("Native gold bonus priority mismatch:",resources);return false}
	resources={}
	_,accepted=native_harvest_deposit(&resources,0xa0,0,0x1000,Native_Harvest_Bonuses{gold_secondary_bonus=true})
	if !accepted || resources.gold!=110 {fmt.eprintln("Native secondary gold bonus mismatch:",resources);return false}
	resources={}
	_,accepted=native_harvest_deposit(&resources,0x60,0,0x40000,Native_Harvest_Bonuses{lumber_bonus=true})
	if !accepted || resources.lumber!=125 {fmt.eprintln("Native lumber mill delivery/bonus mismatch:",resources);return false}
	resources={}
	_,accepted=native_harvest_deposit(&resources,0x60,0,0x1000,Native_Harvest_Bonuses{})
	if !accepted || resources.lumber!=100 {fmt.eprintln("Native lumber-to-gold-depot delivery mismatch:",resources);return false}
	resources={}
	flags,accepted=native_harvest_deposit(&resources,0xa0,0,0x40000,Native_Harvest_Bonuses{})
	if !accepted || resources!=(Player_Resources{}) || flags!=0x80 {fmt.eprintln("Native gold cargo was deposited at a non-gold depot:",resources,flags);return false}
	resources={}
	flags,accepted=native_harvest_deposit(&resources,0x20,0x8,0x1000,Native_Harvest_Bonuses{oil_bonus=true})
	if !accepted || resources.oil!=125 || flags!=0 {fmt.eprintln("Native oil-carrier delivery mismatch:",resources,flags);return false}
	resources={}
	flags,accepted=native_harvest_deposit(&resources,0x80,0,0x1000,Native_Harvest_Bonuses{resource_callback_gate=true})
	if !accepted || resources!=(Player_Resources{}) || flags!=0x84 {fmt.eprintln("Native resource-callback gate mismatch:",resources,flags);return false}
	resources=Player_Resources{gold=11,lumber=22,oil=33}
	flags,accepted=native_harvest_deposit(&resources,0xa0,0,0x800,Native_Harvest_Bonuses{})
	if accepted || resources!=(Player_Resources{gold=11,lumber=22,oil=33}) || flags!=0xa0 {fmt.eprintln("Native harvest accepted an invalid drop-off:",resources,flags);return false}
	for kind_offset in 0..<2 {
		worker_kind:=2+kind_offset
		gold_sprite,has_gold:=native_worker_cargo_sprite(u8(worker_kind),2,0x100,0xa0)
		wood_sprite,has_wood:=native_worker_cargo_sprite(u8(worker_kind),2,0x100,0x60)
		expected_gold:=u8(112);expected_wood:=u8(110)
		if worker_kind==3 {expected_gold=113;expected_wood=111}
		if !has_gold || !has_wood || gold_sprite!=expected_gold || wood_sprite!=expected_wood {fmt.eprintln("Native worker cargo sprite mismatch:",worker_kind,gold_sprite,wood_sprite);return false}
		if _,visible:=native_worker_cargo_sprite(u8(worker_kind),4,0x100,0xa0);visible {fmt.eprintln("Native worker showed cargo during construction.");return false}
	}
	boat_sprite,has_boat_cargo:=native_worker_cargo_sprite(0x1a,2,0x200,0x20)
	if !has_boat_cargo || boat_sprite!=114 {fmt.eprintln("Native alternate worker cargo sprite mismatch:",boat_sprite);return false}
	if native_gold_mine_stock(14)!=350 || native_gold_mine_stock(0)!=3000 {fmt.eprintln("Native gold-mine PUD amount scaling mismatch.");return false}
	remaining:=1
	if !native_gold_mine_extract(&remaining) || remaining!=0 || native_gold_mine_extract(&remaining) {fmt.eprintln("Native gold-mine stock depletion mismatch.");return false}
	if !verify_gold_harvest_cycle() {return false}
	if !verify_gold_mine_concurrent_reservations() {return false}
	if !verify_oil_harvest_cycle() {return false}
	if !verify_harvest_entry_wait() {return false}
	fmt.println("Native gold, lumber, oil delivery, callback gating, worker cargo sprites, and complete gold/oil trips passed.")
	return true
}

verify_harvest_entry_wait :: proc() -> bool {
	world:=Pud{width=12,height=12,units=make([]Placed_Unit,4)};defer delete(world.units)
	world.units[0]={kind=2,owner=0,x=2,y=2};world.units[1]={kind=26,owner=0,x=2,y=6}
	world.units[2]={kind=92,owner=15,x=3,y=2};world.units[3]={kind=86,owner=0,x=3,y=6}
	assets:=Unit_Assets{rules=make([]Unit_Rule,110)};defer delete(assets.rules)
	assets.rules[2]={kind=2,footprint_w=1,footprint_h=1,flags=0x100}
	assets.rules[26]={kind=26,footprint_w=1,footprint_h=1,flags=0x208}
	assets.rules[92]={kind=92,footprint_w=1,footprint_h=1};assets.rules[86]={kind=86,footprint_w=1,footprint_h=1}
	motions:=[]Native_Motion{{x=80,y=80},{x=80,y=208},{x=112,y=80},{x=112,y=208}}
	alive:=[]bool{true,true,true,true};stock:=[]int{0,0,2,0}
	orders:=make([]Move_Order,4);defer {for &order in orders {delete(order.path)};delete(orders)}
	builds:=make([]Build_Order,4);defer delete(builds)
	harvest:=make([]Harvest_Order,4);defer delete(harvest)
	harvest[0]={active=true,source=.Gold,phase=.To_Mine,mine=2}
	harvest[1]={active=true,source=.Oil,phase=.To_Mine,mine=3}
	advance_gold_harvest_orders(&world,&assets,&motions,&alive,&orders,builds,&harvest,&stock)
	advance_oil_harvest_orders(&world,&assets,&motions,&alive,&orders,builds,&harvest)
	for _ in 0..<149 {
		advance_gold_harvest_orders(&world,&assets,&motions,&alive,&orders,builds,&harvest,&stock)
		advance_oil_harvest_orders(&world,&assets,&motions,&alive,&orders,builds,&harvest)
	}
	if harvest[0].phase!=.Mining || harvest[1].phase!=.Mining || harvest[0].work_ticks!=1 || harvest[1].work_ticks!=1 {fmt.eprintln("Mine or platform wait expired before native update 150.");return false}
	advance_gold_harvest_orders(&world,&assets,&motions,&alive,&orders,builds,&harvest,&stock)
	advance_oil_harvest_orders(&world,&assets,&motions,&alive,&orders,builds,&harvest)
	if harvest[0].phase!=.Wait_Depot || harvest[1].phase!=.Wait_Depot {fmt.eprintln("Mine or platform wait did not finish on native update 150.");return false}
	alive[3]=false
	harvest[1]={active=true,source=.Oil,phase=.Mining,mine=3,cargo_flags=0x20,work_ticks=30}
	advance_oil_harvest_orders(&world,&assets,&motions,&alive,&orders,builds,&harvest)
	if !harvest[1].active || harvest[1].phase!=.Wait_Depot || harvest[1].cargo_flags!=0x20 {fmt.eprintln("Destroying a platform discarded an oil tanker's reserved cargo.");return false}
	return true
}

verify_gold_mine_concurrent_reservations :: proc() -> bool {
	world:=Pud{width=12,height=12,units=make([]Placed_Unit,3)};defer delete(world.units)
	world.units[0]={kind=2,owner=0,x=3,y=4};world.units[1]={kind=3,owner=1,x=7,y=4};world.units[2]={kind=92,owner=15,x=5,y=4}
	assets:=Unit_Assets{rules=make([]Unit_Rule,110)};defer delete(assets.rules)
	assets.rules[2]={kind=2,footprint_w=1,footprint_h=1};assets.rules[3]={kind=3,footprint_w=1,footprint_h=1};assets.rules[92]={kind=92,footprint_w=1,footprint_h=1}
	motions:=[]Native_Motion{{x=112,y=144},{x=240,y=144},{x=176,y=144}}
	alive:=[]bool{true,true,true};stock:=[]int{0,0,2}
	orders:=make([]Move_Order,3);defer {for &order in orders {delete(order.path)};delete(orders)}
	builds:=make([]Build_Order,3);defer delete(builds)
	harvest:=make([]Harvest_Order,3);defer delete(harvest)
	harvest[0]={active=true,source=.Gold,phase=.To_Mine,mine=2}
	harvest[1]={active=true,source=.Gold,phase=.To_Mine,mine=2}
	advance_gold_harvest_orders(&world,&assets,&motions,&alive,&orders,builds,&harvest,&stock)
	if stock[2]!=0 || alive[2] || harvest[0].cargo_flags!=0xa0 || harvest[1].cargo_flags!=0xa0 || harvest[0].work_ticks!=0 || harvest[1].work_ticks!=0 {fmt.eprintln("Concurrent workers failed to reserve and release the final mine loads.");return false}
	advance_gold_harvest_orders(&world,&assets,&motions,&alive,&orders,builds,&harvest,&stock)
	if !harvest[0].active || !harvest[1].active || harvest[0].phase!=.Wait_Depot || harvest[1].phase!=.Wait_Depot {fmt.eprintln("Mine depletion discarded an already reserved load.");return false}
	alive[2]=false;stock[2]=5
	harvest[0]={active=true,source=.Gold,phase=.Mining,mine=2,cargo_flags=0xa0,work_ticks=8}
	advance_gold_harvest_orders(&world,&assets,&motions,&alive,&orders,builds,&harvest,&stock)
	if !harvest[0].active || harvest[0].phase!=.Wait_Depot || harvest[0].cargo_flags!=0xa0 {fmt.eprintln("Destroying a mine failed to release its worker's reserved load.");return false}
	return true
}

verify_harvest_depot_eligibility :: proc() -> bool {
	world:=Pud{width=20,height=20,units=make([]Placed_Unit,3),region_ids=make([]u16,400),terrain_flags=make([]u16,400)}
	defer {delete(world.units);delete(world.region_ids);delete(world.terrain_flags)}
	world.units[0]={kind=2,owner=0,x=2,y=2};world.units[1]={kind=74,owner=0,x=5,y=2};world.units[2]={kind=74,owner=0,x=12,y=2}
	assets:=Unit_Assets{rules=make([]Unit_Rule,110),movement_masks=make([]u16,64)}
	defer {delete(assets.rules);delete(assets.movement_masks)}
	assets.rules[2]={kind=2,footprint_w=1,footprint_h=1,movement_class=0}
	assets.rules[74]={kind=74,footprint_w=2,footprint_h=2,flags=0x1020}
	motions:=[]Native_Motion{{x=80,y=80},{x=192,y=96},{x=416,y=96}}
	alive:=[]bool{true,true,true};construction:=[]Construction_State{{},{active=true},{}}
	index,route,ok:=find_gold_depot_route(&world,&assets,motions,alive,0,construction);delete(route.path)
	if !ok || index!=2 {fmt.eprintln("An unfinished closer town hall was selected as a depot.");return false}
	world.region_ids[2*20+12]=1
	index,route,ok=find_gold_depot_route(&world,&assets,motions,alive,0,construction);delete(route.path)
	if ok {fmt.eprintln("A town hall in a different movement region was selected.");return false}
	construction[1].complete=true
	index,route,ok=find_gold_depot_route(&world,&assets,motions,alive,0,construction);delete(route.path)
	if !ok || index!=1 {fmt.eprintln("A completed reachable town hall was not selected.");return false}
	return true
}

verify_harvest_structure_bonuses :: proc() -> bool {
	world:=Pud{width=16,height=16,units=make([]Placed_Unit,6)}
	defer delete(world.units)
	world.units[0]={kind=2,owner=0,x=2,y=2};world.units[1]={kind=74,owner=0,x=3,y=2}
	world.units[2]={kind=88,owner=0,x=7,y=7};world.units[3]={kind=76,owner=0,x=8,y=8}
	world.units[4]={kind=84,owner=0,x=9,y=9};world.units[5]={kind=90,owner=1,x=10,y=10}
	alive:=[]bool{true,true,true,true,true,true}
	construction:=make([]Construction_State,6);defer delete(construction)
	bonuses:=native_harvest_structure_bonuses(&world,alive,construction,0)
	if !bonuses.gold_secondary_bonus || bonuses.gold_bonus || !bonuses.lumber_bonus || !bonuses.oil_bonus {fmt.eprintln("Resource bonus ownership mismatch.");return false}
	construction[3]={active=true};alive[4]=false
	bonuses=native_harvest_structure_bonuses(&world,alive,construction,0)
	if !bonuses.gold_secondary_bonus || bonuses.lumber_bonus || bonuses.oil_bonus {fmt.eprintln("Unfinished or destroyed structures granted a resource bonus.");return false}
	assets:=Unit_Assets{rules=make([]Unit_Rule,96)};defer delete(assets.rules)
	assets.rules[2]={kind=2,footprint_w=1,footprint_h=1,flags=0x100}
	assets.rules[74]={kind=74,footprint_w=1,footprint_h=1,flags=0x1000}
	motions:=make([]Native_Motion,6);defer delete(motions)
	for unit,i in world.units {motions[i]={x=i16(int(unit.x)*32+16),y=i16(int(unit.y)*32+16)}}
	hp:=make([]int,6);defer delete(hp)
	orders:=make([]Move_Order,6);defer delete(orders)
	harvest:=make([]Harvest_Order,6);defer delete(harvest)
	harvest[0]={active=true,return_only=true,depot=1,cargo_flags=0xa0,source=.Gold}
	advance_worker_manual_orders(&world,&assets,motions,alive,hp,construction,orders,harvest)
	if world.player_resources[0].gold!=110 || harvest[0].active {fmt.eprintln("Manual resource return did not apply the Keep bonus.");return false}
	return true
}

verify_native_lumber_harvest :: proc(data_dir: string) -> bool {
	expected_rows := [4]int{41,36,38,36}
	for era in 0..<4 {
		eradata,era_ok := load_native_tree_table(data_dir,era)
		if !era_ok { return false }
		if eradata.tile_base!=102 || eradata.columns!=10 || eradata.rows!=expected_rows[era] {
			fmt.eprintln("Unexpected tree-table layout for era",era,":",eradata.tile_base,eradata.columns,eradata.rows)
			destroy_native_tree_table(&eradata)
			return false
		}
		destroy_native_tree_table(&eradata)
	}
	table,ok := load_native_tree_table(data_dir,0)
	if !ok { return false }
	defer destroy_native_tree_table(&table)
	initial_tile := u16(table.tile_base)
	expected_tile,_,advanced := native_tree_advance(table,initial_tile,5)
	if !advanced || expected_tile==initial_tile {fmt.eprintln("Forest tree table did not advance its center tile.");return false}
	assets:=Unit_Assets{rules=make([]Unit_Rule,110),movement_masks=make([]u16,64),script=make([]u8,128)}
	defer {delete(assets.rules);delete(assets.movement_masks);delete(assets.script)}
	assets.rules[2]=Unit_Rule{kind=2,footprint_w=1,footprint_h=1,movement_class=0,flags=0x100}
	assets.rules[74]=Unit_Rule{kind=74,footprint_w=1,footprint_h=1,flags=0x1020}
	assets.movement_masks[0]=0x80
	assets.script[4]=32;assets.script[36]=80;assets.script[40]=90
	world:=Pud{width=16,height=12,units=make([]Placed_Unit,2),terrain_flags=make([]u16,16*12),tiles=make([]u16,16*12)}
	defer {delete(world.units);delete(world.terrain_flags);delete(world.tiles)}
	world.units[0]=Placed_Unit{x=4,y=6,kind=2,owner=0}
	world.units[1]=Placed_Unit{x=12,y=10,kind=74,owner=0}
	tree_index:=6*world.width+6
	world.tiles[tree_index]=NATIVE_TERRAIN_TILE_TAG|initial_tile
	world.terrain_flags[tree_index]=0x80
    // The original center stencil clears this tile; retain a neighboring tree
    // so the post-deposit return-leg fixture still has a valid forest source.
    world.tiles[tree_index+1]=NATIVE_TERRAIN_TILE_TAG|initial_tile;world.terrain_flags[tree_index+1]=0x80
	motions:=make([]Native_Motion,2);defer delete(motions)
	motions[0]=Native_Motion{x=4*32+16,y=6*32+16}
	motions[1]=Native_Motion{x=12*32+16,y=10*32+16}
	alive_storage:=[2]bool{true,true}
	alive:=alive_storage[:]
	orders:=make([]Move_Order,2);defer {for &order in orders {delete(order.path)};delete(orders)}
	attacks:=make([]Attack_Order,2);defer delete(attacks)
	build_orders:=make([]Build_Order,2);defer delete(build_orders)
	harvest_orders:=make([]Harvest_Order,2);defer delete(harvest_orders)
	if !start_lumber_harvest_order(&world,table,&assets,motions,alive[:],orders,attacks,build_orders,harvest_orders,0,6,6) {
		fmt.eprintln("Worker could not start a reachable lumber order.");return false
	}
	delete(orders[0].path);orders[0]={};motions[0].x=5*32+16
	advance_lumber_harvest_orders(&world,table,&assets,&motions,&alive,&orders,build_orders, &harvest_orders)
	for _ in 0..=TREE_CHOP_WORK_TICKS {advance_lumber_harvest_orders(&world,table,&assets,&motions,&alive,&orders,build_orders,&harvest_orders)}
	if world.tiles[tree_index]!=(NATIVE_TERRAIN_TILE_TAG|expected_tile) || harvest_orders[0].source!=.Lumber || harvest_orders[0].phase!=.To_Depot || harvest_orders[0].cargo_flags!=0x60 {
		fmt.eprintln("Lumber chopping did not advance the native tree stage and load wood:",world.tiles[tree_index],expected_tile,harvest_orders[0]);return false
	}
	delete(orders[0].path);orders[0]={};motions[0].x=11*32+16;motions[0].y=10*32+16
	advance_lumber_harvest_orders(&world,table,&assets,&motions,&alive,&orders,build_orders,&harvest_orders)
	if world.player_resources[0].lumber!=100 || harvest_orders[0].source!=.Lumber || harvest_orders[0].phase!=.Returning || harvest_orders[0].cargo_flags!=4 {
		fmt.eprintln("Lumber cargo did not reach the town hall and return to the forest:",world.player_resources[0],harvest_orders[0]);return false
	}
	fmt.println("Native forest tile transitions, worker chopping, lumber delivery, and return routing passed.")
	return true
}

verify_gold_harvest_cycle :: proc() -> bool {
	assets:=Unit_Assets{rules=make([]Unit_Rule,110),movement_masks=make([]u16,64),script=make([]u8,128)}
	defer {delete(assets.rules);delete(assets.movement_masks);delete(assets.script)}
	assets.rules[2]=Unit_Rule{kind=2,footprint_w=1,footprint_h=1,movement_class=0,flags=0x8080101}
	assets.rules[92]=Unit_Rule{kind=92,footprint_w=3,footprint_h=3,flags=0x400020}
	assets.rules[74]=Unit_Rule{kind=74,footprint_w=4,footprint_h=4,flags=0x1020}
	assets.script[4]=32
	assets.script[36]=80
	assets.script[40]=90
	world:=Pud{width=20,height=20,units=make([]Placed_Unit,3),terrain_flags=make([]u16,400)}
	defer {delete(world.units);delete(world.terrain_flags)}
	world.units[0]=Placed_Unit{x=1,y=1,kind=2,owner=0}
	world.units[1]=Placed_Unit{x=6,y=5,kind=92,owner=15,value=1}
	world.units[2]=Placed_Unit{x=12,y=12,kind=74,owner=0}
	motions:=make([]Native_Motion,3);defer delete(motions)
	motions[0]=Native_Motion{x=48,y=48}
	motions[1]=Native_Motion{x=240,y=208}
	motions[2]=Native_Motion{x=448,y=448}
	alive:=make([]bool,3);defer delete(alive);for &is_alive in alive {is_alive=true}
	stock:=make([]int,3);defer delete(stock);stock[1]=1
	orders:=make([]Move_Order,3);defer {for &order in orders {delete(order.path)};delete(orders)}
	attacks:=make([]Attack_Order,3);defer delete(attacks)
	build_orders:=make([]Build_Order,3);defer delete(build_orders)
	harvest_orders:=make([]Harvest_Order,3);defer delete(harvest_orders)
	if !start_gold_harvest_order(&world,&assets,motions,alive,stock,orders,attacks,build_orders,harvest_orders,0,1) {
		fmt.eprintln("Worker could not start a reachable gold-mine order.");return false
	}
	delete(orders[0].path);orders[0]={}
	motions[0].x=304;motions[0].y=208 // adjacent to the mine's east edge
	advance_gold_harvest_orders(&world,&assets,&motions,&alive,&orders,build_orders,&harvest_orders,&stock)
	if stock[1]!=0 || alive[1] || harvest_orders[0].phase!=.Mining || harvest_orders[0].cargo_flags!=0xa0 {
		fmt.eprintln("Gold was not reserved when the worker entered the mine:",stock[1],alive[1],harvest_orders[0]);return false
	}
	harvest_orders[0].work_ticks=0
	advance_gold_harvest_orders(&world,&assets,&motions,&alive,&orders,build_orders,&harvest_orders,&stock)
	if stock[1]!=0 || alive[1] || harvest_orders[0].phase!=.To_Depot || harvest_orders[0].cargo_flags!=0xa0 {
		fmt.eprintln("Gold-mine extraction did not load cargo and deplete the final stock:",stock[1],alive[1],harvest_orders[0]);return false
	}
	delete(orders[0].path);orders[0]={}
	motions[0].x=368;motions[0].y=448 // adjacent to the town hall's west edge
	advance_gold_harvest_orders(&world,&assets,&motions,&alive,&orders,build_orders,&harvest_orders,&stock)
	if world.player_resources[0].gold!=100 || harvest_orders[0].active || alive[1] {
		fmt.eprintln("Gold-mine cargo did not reach the town hall and replenish the bank:",world.player_resources[0],harvest_orders[0],alive[1]);return false
	}
	return true
}

verify_oil_harvest_cycle :: proc() -> bool {
	assets := Unit_Assets{rules=make([]Unit_Rule,110), movement_masks=make([]u16,64), script=make([]u8,128)}
	defer { delete(assets.rules); delete(assets.movement_masks); delete(assets.script) }
	assets.rules[26] = Unit_Rule{kind=26, footprint_w=2, footprint_h=2, movement_class=2, flags=0x208}
	assets.rules[86] = Unit_Rule{kind=86, footprint_w=3, footprint_h=3, flags=0x820}
	assets.rules[84] = Unit_Rule{kind=84, footprint_w=3, footprint_h=3, flags=0x1010020}
	assets.script[4]=32; assets.script[36]=80; assets.script[40]=90
	world := Pud{width=20,height=20,units=make([]Placed_Unit,3),region_ids=make([]u16,400)}
	defer { delete(world.units); delete(world.region_ids) }
	for &region in world.region_ids { region=7 }
	world.units[0]=Placed_Unit{x=1,y=1,kind=26,owner=0}
	world.units[1]=Placed_Unit{x=6,y=5,kind=86,owner=0}
	world.units[2]=Placed_Unit{x=12,y=12,kind=84,owner=0}
	motions:=make([]Native_Motion,3); defer delete(motions)
	motions[0]=Native_Motion{x=1*32+32,y=1*32+32}
	motions[1]=Native_Motion{x=6*32+48,y=5*32+48}
	motions[2]=Native_Motion{x=12*32+48,y=12*32+48}
	alive_storage:=[3]bool{true,true,true}; alive:=alive_storage[:]
	orders:=make([]Move_Order,3); defer { for &order in orders { delete(order.path) }; delete(orders) }
	attacks:=make([]Attack_Order,3); defer delete(attacks)
	build_orders:=make([]Build_Order,3); defer delete(build_orders)
	harvest_orders:=make([]Harvest_Order,3); defer delete(harvest_orders)
	if !start_oil_harvest_order(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,0,1) {
		fmt.eprintln("Oil tanker could not start a reachable oil-platform order."); return false
	}
	move_order_clear(&orders[0])
	motions[0].x=4*32+32; motions[0].y=5*32+32 // Beside the platform's west edge.
	advance_oil_harvest_orders(&world,&assets,&motions,&alive,&orders,build_orders,&harvest_orders)
	if harvest_orders[0].phase!=.Mining || harvest_orders[0].cargo_flags!=0x20 || harvest_orders[0].work_ticks!=OIL_PLATFORM_WORK_TICKS {
		fmt.eprintln("Oil tanker did not reserve cargo when entering the platform:",harvest_orders[0]);return false
	}
	harvest_orders[0].work_ticks=0
	advance_oil_harvest_orders(&world,&assets,&motions,&alive,&orders,build_orders,&harvest_orders)
	if harvest_orders[0].phase!=.To_Depot || harvest_orders[0].cargo_flags!=0x20 || harvest_orders[0].depot!=2 || !orders[0].active {
		fmt.eprintln("Oil platform did not load cargo and route to the same-region refinery:",harvest_orders[0]); return false
	}
	move_order_clear(&orders[0])
	motions[0].x=10*32+32; motions[0].y=12*32+32 // Beside the refinery's west edge.
	advance_oil_harvest_orders(&world,&assets,&motions,&alive,&orders,build_orders,&harvest_orders)
	if world.player_resources[0].oil!=125 || harvest_orders[0].phase!=.Returning || harvest_orders[0].cargo_flags!=0 || !orders[0].active {
		fmt.eprintln("Oil tanker failed to deliver 125 oil with its refinery bonus and route back to its platform:",world.player_resources[0],harvest_orders[0]); return false
	}
	move_order_clear(&orders[0])
	motions[0].x=4*32+32; motions[0].y=5*32+32
	advance_oil_harvest_orders(&world,&assets,&motions,&alive,&orders,build_orders,&harvest_orders)
	if harvest_orders[0].phase!=.Mining || harvest_orders[0].work_ticks!=OIL_PLATFORM_WORK_TICKS {
		fmt.eprintln("Oil tanker did not restart its platform work cycle after returning:",harvest_orders[0]); return false
	}
	world.region_ids[12*world.width+12]=8
	// 004b4d50 accepts the worker region anywhere inside the refinery.
	_, anchor_only_route, anchor_only_found := find_oil_refinery_route(&world,&assets,motions,alive,0)
	delete(anchor_only_route.path)
	if !anchor_only_found {fmt.eprintln("Refinery footprint region was incorrectly reduced to its anchor.");return false}
	for y in 12..<12+assets.rules[84].footprint_h {for x in 12..<12+assets.rules[84].footprint_w {world.region_ids[y*world.width+x]=8}}
	_, cross_region_route, cross_region_found := find_oil_refinery_route(&world,&assets,motions,alive,0)
	if cross_region_found { delete(cross_region_route.path); fmt.eprintln("Oil tanker selected a refinery in a different connected region."); return false }
	// Two tankers entering the last two loads release together when the site
	// is exhausted, while retaining their already reserved cargo.
	move_order_clear(&orders[0]); move_order_clear(&orders[2])
	world.units[2]=Placed_Unit{x=4,y=6,kind=26,owner=0}
	motions[2]=Native_Motion{x=4*32+32,y=6*32+32}
	stock:=[3]int{0,2,0}; stock_slice:=stock[:]
	harvest_orders[0]=Harvest_Order{mine=1,depot=-1,phase=.To_Mine,source=.Oil,active=true}
	harvest_orders[2]=Harvest_Order{mine=1,depot=-1,phase=.To_Mine,source=.Oil,active=true}
	advance_oil_harvest_orders(&world,&assets,&motions,&alive,&orders,build_orders,&harvest_orders,nil,&stock_slice)
	if alive[1] || stock[1]!=0 || harvest_orders[0].work_ticks!=0 || harvest_orders[2].work_ticks!=0 || harvest_orders[0].cargo_flags!=0x20 || harvest_orders[2].cargo_flags!=0x20 {
		fmt.eprintln("Oil depletion failed to release tankers with their reserved cargo.");return false
	}
	advance_oil_harvest_orders(&world,&assets,&motions,&alive,&orders,build_orders,&harvest_orders,nil,&stock_slice)
	if harvest_orders[0].phase!=.Wait_Depot || harvest_orders[2].phase!=.Wait_Depot {fmt.eprintln("Tankers did not retain their cargo after platform depletion.");return false}
	patch_alive:=[2]bool{true,true}; patch_stock:=[2]int{42,0}
	if !native_oil_transfer_patch(patch_alive[:],patch_stock[:],0,1) || patch_alive[0] || patch_stock[0]!=0 || patch_stock[1]!=42 {fmt.eprintln("Oil patch stock transfer failed.");return false}
	patch_world:=[2]Placed_Unit{{x=5,y=5,kind=93,owner=15},{x=5,y=5,kind=86,owner=0}}
	patch_motions:=[2]Native_Motion{}; patch_hp:=[2]int{}; patch_order:=[2]int{}
	patch_alive[1]=false
	m:=Match_State{world=Pud{units=patch_world[:]},assets=assets,alive=patch_alive[:],gold_mine_stock=patch_stock[:],motions=patch_motions[:],hit_points=patch_hp[:],render_order=patch_order[:]}
	restore_destroyed_oil_platform_patches(&m)
	if !patch_alive[0] || patch_stock[0]!=42 || patch_stock[1]!=0 || len(m.world.units)!=2 {fmt.eprintln("Destroyed oil platform did not restore its remaining patch.");return false}
	patch_alive[1]=true
	if !native_oil_transfer_patch(patch_alive[:],patch_stock[:],0,1) {return false}
	patch_alive[1]=false;patch_stock[1]=0
	restore_destroyed_oil_platform_patches(&m)
	if patch_alive[0] {fmt.eprintln("Depleted platform incorrectly restored an oil patch.");return false}
	fmt.println("Oil tanker platform, same-region refinery delivery, and return cycle passed.")
	return true
}

verify_native_builder_reposition :: proc() -> bool {
	cases:[]Builder_Reposition_Case
	if !read_json("analysis/builder_reposition_cases.json",&cases) {fmt.eprintln("Run python tools/generate_builder_reposition_cases.py first.");return false}
	defer {for test in cases {delete(test.terrain)};delete(cases)}
	assets:=Unit_Assets{}
	if !read_json("analysis/units/movement-masks.json",&assets.movement_masks) || !read_json("analysis/units/movement-flags.json",&assets.movement_flags) {return false}
	defer {delete(assets.movement_masks);delete(assets.movement_flags)}
	assets.rules=make([]Unit_Rule,110);defer delete(assets.rules)
	assets.rules[2]=Unit_Rule{kind=2,footprint_w=1,footprint_h=1}
	assets.rules[58]=Unit_Rule{kind=58,footprint_w=2,footprint_h=2,flags=0x20}
	world:=Pud{width=128,height=128,terrain_flags=make([]u16,128*128)}
	defer delete(world.terrain_flags)
	for test,index in cases {
		if test.movement_class<0 || test.movement_class>=len(assets.movement_masks) || test.building_w<=0 || test.building_h<=0 {fmt.eprintln("Invalid builder-reposition fixture at",index);return false}
		for &sqm in world.terrain_flags {sqm=u16(test.fill_flags)}
		for cell in test.terrain {
			if cell.x<0 || cell.y<0 || cell.x>=world.width || cell.y>=world.height {fmt.eprintln("Builder-reposition terrain fixture out of bounds at",index);return false}
			world.terrain_flags[cell.y*world.width+cell.x]=cell.flags
		}
		assets.rules[2].movement_class=test.movement_class
		assets.rules[58].footprint_w=test.building_w
		assets.rules[58].footprint_h=test.building_h
		worker:=Placed_Unit{kind=2}
		building:=Placed_Unit{x=u16(test.target_x),y=u16(test.target_y),kind=58}
		motion:=Native_Motion{x=i16(test.worker_x*32+16),y=i16(test.worker_y*32+16)}
		found:=native_builder_reposition(&world,&assets,worker,&motion,building,-1,nil,nil)
		actual_x,actual_y:=motion_tile_anchor(motion,worker,&assets)
		if found!=test.found || actual_x!=test.result_x || actual_y!=test.result_y || found && motion.direction!=test.facing {
			fmt.eprintln("Native builder-reposition mismatch at case",index,"class",test.movement_class,"got",actual_x,actual_y,found,"facing",motion.direction,"expected",test.result_x,test.result_y,test.found,"facing",test.facing)
			return false
		}
	}
	fmt.printf("%d native post-construction worker relocation and facing cases passed.\n",len(cases))
	return true
}

verify_native_build_goal :: proc() -> bool {
	cases:[]Build_Goal_Case
	if !read_json("analysis/build_goal_cases.json",&cases) {fmt.eprintln("Run python tools/generate_build_goal_cases.py first.");return false}
	defer delete(cases)
	for test,index in cases {
		actual_x,actual_y:=native_build_goal_snap(test.worker_x,test.worker_y,test.target_x,test.target_y,test.width,test.height)
		if actual_x!=test.goal_x || actual_y!=test.goal_y {
			fmt.eprintln("Native build-goal adjustment mismatch at case",index,"kind",test.kind,"got",actual_x,actual_y,"expected",test.goal_x,test.goal_y)
			return false
		}
	}
	assets:=Unit_Assets{rules=make([]Unit_Rule,110)}
	defer delete(assets.rules)
	assets.rules[2]=Unit_Rule{kind=2,footprint_w=1,footprint_h=1}
	assets.rules[78]=Unit_Rule{kind=78,footprint_w=3,footprint_h=3,flags=0x10000}
	assets.rules[86]=Unit_Rule{kind=86,footprint_w=3,footprint_h=3,flags=0x800}
	worker:=Placed_Unit{x=6,y=6,kind=2}
	motion:=Native_Motion{x=6*32+16,y=6*32+16}
	coast_world:=Pud{width=8,height=8,region_ids=make([]u16,64)}
	defer delete(coast_world.region_ids)
	for &region in coast_world.region_ids {region=1}
	coast_world.region_ids[6*8+6]=7
	coast_world.region_ids[2*8+2]=2
	coast_world.region_ids[4*8+4]=7
	coastal_x,coastal_y:=native_build_goal_adjust(&coast_world,&assets,worker,motion,78,2,2)
	if coastal_x!=4 || coastal_y!=4 {fmt.eprintln("Coastal route did not select the worker-connected bottom-right site corner.");return false}
	coast_world.region_ids[4*8+4]=2
	coast_world.region_ids[2*8+4]=7
	coastal_x,coastal_y=native_build_goal_adjust(&coast_world,&assets,worker,motion,78,2,2)
	if coastal_x!=4 || coastal_y!=2 {fmt.eprintln("Coastal route did not use native corner priority.");return false}
	coast_world.region_ids[2*8+2]=7
	coastal_x,coastal_y=native_build_goal_adjust(&coast_world,&assets,worker,motion,78,2,2)
	if coastal_x!=2 || coastal_y!=2 {fmt.eprintln("Coastal route changed a goal already in the worker's region.");return false}
	resource_x,resource_y:=native_build_goal_adjust(&coast_world,&assets,worker,motion,86,2,2)
	if resource_x!=3 || resource_y!=3 {fmt.eprintln("Oil-platform target adjustment did not add one tile on both axes.");return false}
	fmt.printf("%d native build-goal snapping cases and special-site adjustments passed.\n",len(cases))
	return verify_native_coastal_goal()
}

verify_native_coastal_goal :: proc() -> bool {
	cases:[]Coastal_Goal_Case
	if !read_json("analysis/coastal_goal_cases.json",&cases) {fmt.eprintln("Run python tools/generate_coastal_goal_cases.py first.");return false}
	defer delete(cases)
	regions:=make([]u16,128*128);defer delete(regions)
	world:=Pud{width=128,height=128,region_ids=regions}
	assets:=Unit_Assets{rules=make([]Unit_Rule,110)};defer delete(assets.rules)
	assets.rules[2]=Unit_Rule{kind=2,footprint_w=1,footprint_h=1}
	for test,index in cases {
		for &region in regions {region=0x4001}
			worker:=Placed_Unit{x=u16(test.worker_x),y=u16(test.worker_y),kind=2}
			motion:=Native_Motion{x=i16(test.worker_x*32+16),y=i16(test.worker_y*32+16)}
			assets.rules[test.kind]=Unit_Rule{kind=int(test.kind),footprint_w=test.width,footprint_h=test.height,flags=0x10000}
			regions[test.worker_y*128+test.worker_x]=test.worker_region
			regions[test.target_y*128+test.target_x]=test.target_region
			corner_x:=[4]int{test.target_x+test.width-1,test.target_x+test.width-1,test.target_x,test.target_x}
			corner_y:=[4]int{test.target_y+test.height-1,test.target_y,test.target_y+test.height-1,test.target_y}
			for corner in 0..<4 {regions[corner_y[corner]*128+corner_x[corner]]=test.corner_regions[corner]}
			actual_x,actual_y:=native_build_goal_adjust(&world,&assets,worker,motion,test.kind,test.target_x,test.target_y)
			if actual_x!=test.goal_x || actual_y!=test.goal_y {
				fmt.eprintln("Native coastal-region goal mismatch at case",index,"kind",test.kind,"got",actual_x,actual_y,"expected",test.goal_x,test.goal_y,"native found region",test.result)
				return false
			}
	}
	fmt.printf("%d native coastal connected-region goal cases passed.\n",len(cases))
	return true
}

verify_build_placement :: proc() -> bool {
	assets:=Unit_Assets{rules=make([]Unit_Rule,110),movement_masks=make([]u16,64),movement_flags=make([]u16,64)}
	defer {delete(assets.rules);delete(assets.movement_masks);delete(assets.movement_flags)}
	assets.script=make([]u8,24)
	defer delete(assets.script)
	assets.script[4]=8 // kind 2 header pointer, shifted right by one
	assets.script[12]=16 // idle-state script pointer
	assets.script[16]=20 // build-state script pointer
	assets.rules[2]=Unit_Rule{kind=2,footprint_w=1,footprint_h=1,movement_class=0}
	assets.rules[58]=Unit_Rule{kind=58,footprint_w=2,footprint_h=2,max_hp=400,construction_rate=60,gold_cost=500,lumber_cost=250,movement_class=0,flags=0x80021}
	assets.rules[78]=Unit_Rule{kind=78,footprint_w=3,footprint_h=3,flags=0x10020}
	assets.rules[86]=Unit_Rule{kind=86,footprint_w=3,footprint_h=3,flags=0x820}
	assets.rules[87]=Unit_Rule{kind=87,footprint_w=3,footprint_h=3,flags=0x820}
	assets.rules[93]=Unit_Rule{kind=93,footprint_w=3,footprint_h=3,flags=0x200020}
	assets.movement_masks[0]=0x100
	world:=Pud{width=6,height=6,units=make([]Placed_Unit,1),terrain_flags=make([]u16,36)}
	defer {delete(world.units);delete(world.terrain_flags)}
	world.units[0]=Placed_Unit{x=0,y=0,kind=2,owner=0}
	world.ai_condition_counters=native_ai_condition_counters_for_world(&world,&assets)
	world.player_resources[0]=Player_Resources{gold=500,lumber=250}
	motions:=make([]Native_Motion,1)
	motions[0]=Native_Motion{x=16,y=16}
	defer {delete(motions)}
	alive:=make([]bool,1)
	alive[0]=true
	defer {delete(alive)}
	orders:=make([]Move_Order,1)
	defer {for &order in orders {delete(order.path)};delete(orders)}
	attacks:=make([]Attack_Order,1)
	defer {delete(attacks)}
	hit_points:=make([]int,1)
	hit_points[0]=30
	defer {delete(hit_points)}
	construction:=make([]Construction_State,1)
	defer {delete(construction)}
	build_orders:=make([]Build_Order,1)
	defer {delete(build_orders)}
	render_order:=make([]int,1)
	render_order[0]=0
	defer {delete(render_order)}
	render_count:=1
	human_kind,human_ok:=builder_building_kind(2,0)
	orc_kind,orc_ok:=builder_building_kind(3,0)
	human_platform,human_platform_ok:=builder_building_kind(2,14)
	orc_platform,orc_platform_ok:=builder_building_kind(3,14)
	_,past_end_ok:=builder_building_kind(2,18)
	if !human_ok || !orc_ok || human_kind!=58 || orc_kind!=59 || !human_platform_ok || !orc_platform_ok || human_platform!=86 || orc_platform!=87 || past_end_ok || building_placement_clear(&world,&assets,motions,alive,58,2,2)==false {
		fmt.eprintln("Build menu faction mapping or clear-footprint check failed.");return false
	}
	if building_placement_clear(&world,&assets,motions,alive,58,0,0) || building_placement_clear(&world,&assets,motions,alive,58,5,5) {
		fmt.eprintln("Build footprint check accepted an occupied or out-of-bounds site.");return false
	}
	world.terrain_flags[2*world.width+3]=0x40
	if building_placement_clear(&world,&assets,motions,alive,58,2,2) {
		fmt.eprintln("Build footprint check accepted blocked terrain.");return false
	}
	world.terrain_flags[2*world.width+3]=0
	world.terrain_flags[2*world.width+3]=0x10
	if building_placement_clear(&world,&assets,motions,alive,58,2,2) {
		fmt.eprintln("Native building terrain mask accepted a water SQM.");return false
	}
	world.terrain_flags[2*world.width+3]=0
	if !start_build_order(&world,&assets,motions,alive,orders,attacks,build_orders,0,58,2,2) || !build_orders[0].active || !orders[0].active {
		fmt.eprintln("Worker failed to receive a reachable construction order.");return false
	}
	if len(orders[0].path)==0 || orders[0].path[len(orders[0].path)-1]!=(Move_Point{x=1,y=1}) {
		fmt.eprintln("Build approach did not choose the equally short tile nearest the native snapped goal.");return false
	}
	for point in orders[0].path {
		if point.x>=2 && point.x<4 && point.y>=2 && point.y<4 {
			fmt.eprintln("Build approach crossed the reserved construction footprint.");return false
		}
	}
	delete(orders[0].path)
	orders[0]=Move_Order{path=make([]Move_Point,1),active=false}
	motions[0]=Native_Motion{x=48,y=48}
	advance_build_orders(&world,&assets,&motions,&alive,&orders,&attacks,&hit_points,&construction,&build_orders,&render_order,&render_count)
	if len(world.units)!=2 || len(motions)!=2 || len(alive)!=2 || len(orders)!=2 || len(attacks)!=2 || len(hit_points)!=2 || len(construction)!=2 || len(build_orders)!=2 || len(render_order)!=2 || render_count!=2 || hit_points[1]!=40 || !construction[1].active || world.units[1].kind!=58 || !build_orders[0].active || build_orders[0].building!=1 || orders[0].active || len(orders[0].path)!=0 || motions[0].state!=4 || world.player_resources[0]!=(Player_Resources{}) {
		fmt.eprintln("Build placement state mismatch: entities",len(world.units),"motions",len(motions),"alive",len(alive),"orders",len(orders),"attacks",len(attacks),"hp",len(hit_points),"construction",len(construction),"build links",len(build_orders),"render",len(render_order),render_count,"hp",hit_points[1],"active",construction[1].active,"kind",world.units[1].kind,"link",build_orders[0],"move",orders[0].active,len(orders[0].path),"state",motions[0].state)
		return false
	}
	if world.ai_condition_counters[0].b9ec!=1 {fmt.eprintln("Building placement did not increment the native AI condition counter:",world.ai_condition_counters[0]);return false}
	construction[1]=native_construction_initialize(1,1)
	for _ in 0..<3 {_=native_construction_tick(&construction[1],1,1,true)}
	if !construction[1].complete {fmt.eprintln("Construction completion fixture failed to reach its completion branch.");return false}
	world.units=append_value(Placed_Unit,world.units,Placed_Unit{x=1,y=0,kind=2})
	release_completed_builders(&assets,&world,alive,motions,orders,attacks,construction,build_orders)
	repositioned_x,repositioned_y:=motion_tile_anchor(motions[0],world.units[0],&assets)
	if build_orders[0].active || motions[0].state!=2 || orders[0].active || attacks[0].active || !construction[1].completion_callbacks_done || (repositioned_x==1 && repositioned_y==0) {
		fmt.eprintln("Completed construction lifecycle mismatch: link",build_orders[0],"motion",motions[0],"move",orders[0].active,"attack",attacks[0].active,"done",construction[1].completion_callbacks_done,"complete",construction[1].complete)
		return false
	}
	failure_world:=Pud{width=8,height=8,units=make([]Placed_Unit,2),terrain_flags=make([]u16,64)}
	defer {delete(failure_world.units);delete(failure_world.terrain_flags)}
	failure_world.units[0]=Placed_Unit{kind=2};failure_world.units[1]=Placed_Unit{x=5,y=5,kind=58}
	for &sqm in failure_world.terrain_flags {sqm=0x100}
	failure_motions:=make([]Native_Motion,2);defer delete(failure_motions)
	failure_motions[0]=Native_Motion{x=3*32+16,y=3*32+16,state=4}
	failure_alive:=make([]bool,2);defer delete(failure_alive);failure_alive[0]=true;failure_alive[1]=true
	failure_orders:=make([]Move_Order,2);defer {for &order in failure_orders {delete(order.path)};delete(failure_orders)}
	failure_attacks:=make([]Attack_Order,2);defer delete(failure_attacks)
	failure_construction:=make([]Construction_State,2);defer delete(failure_construction)
	failure_construction[1]=Construction_State{active=true,complete=true}
	failure_build_orders:=make([]Build_Order,2);defer delete(failure_build_orders)
	failure_build_orders[0]=Build_Order{kind=58,x=5,y=5,building=1,active=true}
	failure_exits:[dynamic]int;defer delete(failure_exits)
	release_completed_builders_at(&assets,&failure_world,failure_alive,failure_motions,failure_orders,failure_attacks,failure_construction,failure_build_orders,1,&failure_exits)
	advance_build_orders(&failure_world,&assets,&failure_motions,&failure_alive,&failure_orders,&failure_attacks,&hit_points,&failure_construction,&failure_build_orders,&render_order,&render_count)
	if !failure_construction[1].completion_callbacks_done || failure_build_orders[0].active || len(failure_exits)!=1 || failure_exits[0]!=0 {
		fmt.eprintln("A failed native relocation did not request builder retirement and clear its attachment.");return false
	}
	coast_world:=Pud{width=8,height=8,units=make([]Placed_Unit,1),terrain_flags=make([]u16,64)}
	defer {delete(coast_world.units);delete(coast_world.terrain_flags)}
	coast_world.units[0]=Placed_Unit{x=0,y=0,kind=2}
	coast_motions:=make([]Native_Motion,1);defer delete(coast_motions)
	coast_motions[0]=Native_Motion{x=16,y=16}
	coast_alive:=make([]bool,1);defer delete(coast_alive);coast_alive[0]=true
	coast_world.terrain_flags[2*8+2]=0x0002
	if !building_placement_clear(&coast_world,&assets,coast_motions,coast_alive,78,2,2,2) {
		fmt.eprintln("Coastal-building SQM mask rejected a valid marker cell.");return false
	}
	coast_world.terrain_flags[2*8+2]=0
	if building_placement_clear(&coast_world,&assets,coast_motions,coast_alive,78,2,2,2) {
		fmt.eprintln("Coastal-building placement omitted its required SQM marker.");return false
	}
	coast_world.terrain_flags[2*8+2]=0x0002
	coast_world.units=append_value(Placed_Unit,coast_world.units,Placed_Unit{x=4,y=2,kind=93})
	coast_motions=append_value(Native_Motion,coast_motions,Native_Motion{})
	coast_alive=append_value(bool,coast_alive,true)
	if building_placement_clear(&coast_world,&assets,coast_motions,coast_alive,78,2,2,2) {
		fmt.eprintln("Coastal-building clearance ignored an adjacent oil patch.");return false
	}
	resource_world:=Pud{width=8,height=8,units=make([]Placed_Unit,2),terrain_flags=make([]u16,64)}
	defer {delete(resource_world.units);delete(resource_world.terrain_flags)}
	resource_world.units[0]=Placed_Unit{x=0,y=0,kind=2}
	resource_world.units[1]=Placed_Unit{x=4,y=4,kind=93}
	resource_motions:=make([]Native_Motion,2);defer delete(resource_motions)
	resource_motions[0]=Native_Motion{x=16,y=16}
	resource_alive:=make([]bool,2);defer delete(resource_alive);resource_alive[0]=true;resource_alive[1]=true
	if !building_placement_clear(&resource_world,&assets,resource_motions,resource_alive,86,4,4,2) {
		fmt.eprintln("Oil-platform placement did not accept its required resource entity.");return false
	}
	resource_world.units[1].x=3
	if building_placement_clear(&resource_world,&assets,resource_motions,resource_alive,86,4,4,2) {
		fmt.eprintln("Oil-platform placement accepted a resource at the wrong anchor.");return false
	}
	resource_world.units[0].kind=3
	resource_world.units[1].x=4
	if !building_placement_clear(&resource_world,&assets,resource_motions,resource_alive,orc_platform,4,4,3) {
		fmt.eprintln("Orc oil-platform choice did not use its faction-specific platform at the oil patch.");return false
	}
	death_effects:=make([]Death_Effect,0);defer delete(death_effects)
	impact_effects:=make([]Death_Effect,0);defer delete(impact_effects)
	projectiles:=make([]Projectile,0);defer delete(projectiles)
	selected:=-1
	remove_dead_unit(&world,&assets,1,alive,hit_points,motions,assets.script,death_effects,impact_effects,attacks,orders,projectiles,&selected)
	if world.ai_condition_counters[0].b9ec!=0 || alive[1] {fmt.eprintln("Building death did not decrement the native AI condition counter:",world.ai_condition_counters[0]);return false}
	remove_dead_unit(&world,&assets,1,alive,hit_points,motions,assets.script,death_effects,impact_effects,attacks,orders,projectiles,&selected)
	if world.ai_condition_counters[0].b9ec!=0 {fmt.eprintln("Repeated building death decremented the native AI condition counter twice:",world.ai_condition_counters[0]);return false}
	fmt.println("Native placement masks, coastal/resource markers, object clearance, worker approach, entity creation, and construction initialization passed.")
	return true
}

verify_native_construction :: proc() -> bool {
    cases: []Construction_Case
    if !read_json("analysis/construction_cases.json",&cases) {fmt.eprintln("Run python tools/generate_construction_cases.py first.");return false}
    defer {for test in cases {delete(test.snapshots)};delete(cases)}
    trace_count:=0
    for test,index in cases {
        if test.max_hp<=0 || test.rate<=0 || len(test.snapshots)==0 {fmt.eprintln("Invalid native construction fixture at",index);return false}
        state:=native_construction_initialize(test.max_hp,test.rate)
        for expected,tick in test.snapshots {
            complete:=native_construction_tick(&state,test.max_hp,test.rate,test.fast)
            actual:=Construction_Trace_State{state.timer,state.hp,state.hp_credit,state.progress,state.render_offset,state.flags}
            if actual!=expected || complete!=(expected.flags&0x80!=0) {
                fmt.eprintln("Native construction mismatch at case",index,"tick",tick,"kind",test.kind,"fast",test.fast,"got",actual,"complete",complete,"expected",expected)
                return false
            }
            trace_count+=1
        }
    }
    fmt.printf("%d native construction timer, health-growth, progress, and completion states passed.\n",trace_count)
    return true
}

verify_native_build_costs :: proc() -> bool {
	rule:=Unit_Rule{gold_cost=500,lumber_cost=250,oil_cost=100}
	resources:=Player_Resources{gold=499,lumber=250,oil=100}
	if native_player_can_afford(resources,rule) {
		fmt.eprintln("Building cost check accepted a short gold bank.")
		return false
	}
	resources.gold=500
	if !native_player_can_afford(resources,rule) {
		fmt.eprintln("Building cost check rejected an exact resource balance.")
		return false
	}
	native_player_pay_building_cost(&resources,rule)
	if resources!=(Player_Resources{}) {
		fmt.eprintln("Building cost payment left an unexpected balance:",resources)
		return false
	}
	override:=make([]u8,5694)
	defer delete(override)
	override[0x844+58]=9
	override[0x8b2+58]=11
	override[0x920+58]=13
	assets:=Unit_Assets{rules=make([]Unit_Rule,110),movement_masks=make([]u16,64),movement_flags=make([]u16,64),script=make([]u8,24)}
	defer {delete(assets.rules);delete(assets.movement_masks);delete(assets.movement_flags);delete(assets.script)}
	if !apply_map_unit_overrides(&assets,override) || assets.rules[58].gold_cost!=90 || assets.rules[58].lumber_cost!=110 || assets.rules[58].oil_cost!=130 {
		fmt.eprintln("PUD unit-data resource-cost override offsets did not match.")
		return false
	}
	assets.rules[2]=Unit_Rule{kind=2,footprint_w=1,footprint_h=1,movement_class=0}
	assets.rules[58]=Unit_Rule{kind=58,footprint_w=2,footprint_h=2,max_hp=400,construction_rate=60,gold_cost=500,lumber_cost=250,flags=0x20}
	assets.movement_masks[0]=0x100
	assets.script[4]=8
	assets.script[12]=16
	assets.script[16]=20
	world:=Pud{width=6,height=6,units=make([]Placed_Unit,1),terrain_flags=make([]u16,36)}
	defer {delete(world.units);delete(world.terrain_flags)}
	world.units[0]=Placed_Unit{kind=2,owner=0}
	world.player_resources[0]=Player_Resources{gold=499,lumber=250}
	motions:=make([]Native_Motion,1);defer delete(motions);motions[0]=Native_Motion{x=48,y=48}
	alive:=make([]bool,1);defer delete(alive);alive[0]=true
	orders:=make([]Move_Order,1);defer {for &order in orders {delete(order.path)};delete(orders)}
	attacks:=make([]Attack_Order,1);defer delete(attacks)
	hit_points:=make([]int,1);defer delete(hit_points)
	construction:=make([]Construction_State,1);defer delete(construction)
	build_orders:=make([]Build_Order,1);defer delete(build_orders)
	build_orders[0]=Build_Order{kind=58,x=2,y=2,building=-1,active=true}
	render_order:=make([]int,1);defer delete(render_order);render_order[0]=0
	render_count:=1
	advance_build_orders(&world,&assets,&motions,&alive,&orders,&attacks,&hit_points,&construction,&build_orders,&render_order,&render_count)
	if len(world.units)!=1 || build_orders[0].active || world.player_resources[0]!=(Player_Resources{gold=499,lumber=250}) || motions[0].state!=2 {
		fmt.eprintln("Insufficient-resource build order did not cancel cleanly.")
		return false
	}
	fmt.println("Native building affordability, payment, map overrides, and insufficient-bank cases passed.")
	return true
}

Motion_Case :: struct {before,after: Native_Motion,modifier: i8,carrying,checkpoint,start: bool,events,kind: u8}
Motion_Opcode_Case :: struct {script: []u8,before,after: Native_Motion,modifier: i8,carrying,checkpoint: bool,events: u8}
Distance_Case :: struct {x,y,anchor_x,anchor_y,width,height: i16,structure: bool,value: u16}
Projectile_Line_Step_Case :: struct {x,y,position_x,position_y: int}
Projectile_Line_Case :: struct {start_x,start_y,dest_x,dest_y: int, steps: []Projectile_Line_Step_Case}
Projectile_UpdateClass1_Case :: struct {weapon_class,x,y,dest_x,dest_y,remaining: int, seed,after_seed: u32, after_x,after_y,after_remaining,after_state: int}
Projectile_UpdateClass8_Case :: struct {x,y,dest_x,dest_y,remaining,tail_ticks: int, seed,after_seed: u32, after_x,after_y,after_remaining,after_state,after_tail: int}
Projectile_UpdateClass9_Case :: struct {owner_x,owner_y,direction,owner_flags,remaining,curve_frame,aim_x,aim_y: int, seed,after_seed: u32, after_x,after_y,after_aim_x,after_aim_y,after_remaining,after_state,after_frame,pulses: int}
Projectile_UpdateClass10_Case :: struct {x,y,dest_x,dest_y,remaining: int, seed,after_seed: u32, after_x,after_y,after_remaining,after_state: int}
Projectile_UpdateClass10_Child_Case :: struct {aim_x,aim_y,count: int, seed,after_seed: u32, x,y,target_x,target_y,remaining,interval,tail,weapon_type,damage: int}
Projectile_UpdateClass11_Case :: struct {x,y,timer: int, seed,after_seed: u32, after_x,after_y,after_state,after_timer,pulses: int}
Projectile_UpdateClass12_Case :: struct {x,y,dest_x,dest_y,aim_x,aim_y,timer: int, seed,after_seed: u32, after_x,after_y,after_aim_x,after_aim_y,after_state,after_timer,pulses: int}
Projectile_StateClass5_Case :: struct {flags,handler_state: int, native_aux,after_aux: u32, aux_word,after_aux_word,after_flags,after_state: int}
Projectile_StateClass13_Case :: struct {flags,handler_state,after_flags,after_state: int}
Projectile_StateClass0_Case :: struct {weapon_class,handler_state,after_state,after_impact: int}
Projectile_UpdateClass2_Case :: struct {weapon_class,x,y,dest_x,dest_y,remaining,progress,interval: int, seed,after_seed: u32, after_x,after_y,after_remaining,after_progress,frame: int}
Projectile_Ballistic_Case :: struct {weapon_class,x,y,dest_x,dest_y,remaining,tail_ticks,damage: int, seed,after_seed: u32, after_x,after_y,after_remaining,after_state,after_tail,pulses: int}
Render_Sort_Case :: struct {initial_y,y: []i16, initial_order,expected_order: []int}
verify_attack_approach :: proc() -> bool {
    assets:=Unit_Assets{rules=make([]Unit_Rule,2),movement_masks=make([]u16,1)}
    defer {delete(assets.rules);delete(assets.movement_masks)}
    assets.rules[0]=Unit_Rule{kind=0,footprint_w=1,footprint_h=1,movement_class=0,weapon_type=13,sight_range=4}
    assets.rules[1]=Unit_Rule{kind=1,footprint_w=1,footprint_h=1,movement_class=0,weapon_type=29,sight_range=1}
    assets.movement_masks[0]=1
    world:=Pud{width=20,height=10,units=make([]Placed_Unit,2),terrain_flags=make([]u16,200)}
    defer {delete(world.units);delete(world.terrain_flags)}
    world.units[0]=Placed_Unit{x=1,y=5,kind=0,owner=0}
    world.units[1]=Placed_Unit{x=11,y=5,kind=1,owner=1}
    // Block all eight adjacent anchors. A ranged attacker should still find
    // a reachable nonadjacent tile inside the provisional firing distance.
    for y in 4..=6 {for x in 10..=12 {if x!=11 || y!=5 {world.terrain_flags[y*20+x]=1}}}
    motions:=make([]Native_Motion,2);defer delete(motions)
    motions[0]=Native_Motion{x=48,y=176,direction=4}
    motions[1]=Native_Motion{x=368,y=176,direction=4}
    edge_attacker:=Placed_Unit{x=0,y=0,kind=0}
    edge_target:=Placed_Unit{x=4,y=0,kind=1}
    if !unit_in_weapon_range(&assets,edge_attacker,Native_Motion{x=16,y=16},edge_target,Native_Motion{x=144,y=16}) {
        fmt.eprintln("Native sight-range edge should remain attackable.");return false
    }
    edge_target.x=5
    if unit_in_weapon_range(&assets,edge_attacker,Native_Motion{x=16,y=16},edge_target,Native_Motion{x=176,y=16}) {
        fmt.eprintln("Native sight-range boundary accepted an out-of-range target.");return false
    }
    alive:=[]bool{true,true}
    order,reachable:=plan_attack_approach(&world,&assets,motions,alive,0,1)
    defer delete(order.path)
    if !reachable || len(order.path)==0 {fmt.eprintln("Ranged approach failed when only adjacent tiles were blocked.");return false}
    end:=order.path[len(order.path)-1]
    end_motion:=Native_Motion{x=i16(int(end.x)*32+16),y=i16(int(end.y)*32+16)}
    if unit_tiles_adjacent(&assets,world.units[0],end_motion,world.units[1],motions[1]) || !unit_in_weapon_range(&assets,world.units[0],end_motion,world.units[1],motions[1]) {
        fmt.eprintln("Ranged approach selected a nonfiring destination.");return false
    }
    fmt.println("Native sight-range boundary and ranged attack-approach obstacle cases passed.")
    return true
}
verify_native_pool_budget :: proc() -> bool {
    projectiles:=make([]Projectile,PROJECTILE_POOL_CAPACITY)
    defer delete(projectiles)
    death_effects:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(death_effects)
    impact_effects:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(impact_effects)
    if native_pool_first_free_slot(projectiles,death_effects,impact_effects)!=0 {fmt.eprintln("Native entity pool did not begin allocation at slot zero.");return false}
    death_effects[0].active=true
    impact_effects[1].active=true
    if native_pool_first_free_slot(projectiles,death_effects,impact_effects)!=2 {fmt.eprintln("Native projectile/effect slot sharing mismatch.");return false}
    for i in 2..<PROJECTILE_POOL_CAPACITY {projectiles[i].active=true}
    if native_pool_has_capacity(projectiles,death_effects,impact_effects) {fmt.eprintln("Native projectile/effect pool exceeded its 400-slot enhanced-engine limit.");return false}
    projectiles[73].active=false
    if native_pool_first_free_slot(projectiles,death_effects,impact_effects)!=73 {fmt.eprintln("Native entity pool did not reuse the first free slot.");return false}
    fmt.println("Shared 200-slot projectile/effect capacity and first-free slot order passed.")
    return true
}

verify_projectile_water_range :: proc() -> bool {
	world:=Pud{width=2,height=2,terrain_flags=make([]u16,4)}
	defer delete(world.terrain_flags)
	world.terrain_flags[1]=0x0004
	if projectile_goal_sqm_flags(&world,1,0)!=0x0004 || projectile_goal_sqm_flags(&world,2,0)!=0 || projectile_goal_sqm_flags(&world,-1,0)!=0 {
		fmt.eprintln("Projectile goal SQM lookup mismatch.");return false
	}
	world.terrain_flags=nil
	if projectile_goal_sqm_flags(&world,1,0)!=0 || projectile_minimum_travel_pixels(13,0,false)!=96 || projectile_minimum_travel_pixels(13,0x000c,true)!=64 || projectile_minimum_travel_pixels(13,0x000c,false)!=96 || projectile_minimum_travel_pixels(15,0x000c,true)!=0 || projectile_minimum_travel_pixels(32,0x000c,true)!=0 {
		fmt.eprintln("Projectile water minimum-travel cap mismatch.");return false
	}
	fmt.println("Native order-tile SQM lookup and long-range water minimum-travel cap passed (human-player condition approximated by issued orders).")
	return true
}

verify_native_render_sort :: proc() -> bool {
	cases:[]Render_Sort_Case
	if !read_json("analysis/render_sort_cases.json",&cases) {fmt.eprintln("Run python tools/generate_render_sort_cases.py first.");return false}
	defer {for test in cases {delete(test.initial_y);delete(test.y);delete(test.initial_order);delete(test.expected_order)};delete(cases)}
	for test,index in cases {
		if len(test.initial_y)!=len(test.y) || len(test.y)!=len(test.initial_order) || len(test.y)!=len(test.expected_order) {fmt.eprintln("Malformed native render-sort fixture at",index);return false}
		motions:=make([]Native_Motion,len(test.y));defer delete(motions)
		order:=make([]int,len(test.y));defer delete(order)
		for y,i in test.initial_y {motions[i].y=y}
		count:=initialize_native_draw_order(order,motions)
		for i in 0..<count {if order[i]!=test.initial_order[i] {fmt.eprintln("Native render-list insertion mismatch at",index,"slot",i,"got",order[i],"expected",test.initial_order[i]);return false}}
		for y,i in test.y {motions[i].y=y}
		resort_native_draw_order(order,count,motions)
		for i in 0..<count {if order[i]!=test.expected_order[i] {fmt.eprintln("Native per-frame render-sort mismatch at",index,"slot",i,"got",order[i],"expected",test.expected_order[i]);return false}}
	}
	fmt.printf("%d native draw-list insertion and per-frame sort cases passed.\n",len(cases))
	return true
}

verify_native_motion :: proc(data_dir: string) -> bool {
	if !verify_native_render_sort() {return false}
    sound_motion:=Native_Motion{wait=1,sound=9}
    sound_result:=native_motion_tick([]u8{10,0},&sound_motion,0,false)
    if !sound_result.valid || sound_result.events&MOTION_EVENT_SOUND==0 || sound_result.sound_id!=9 || sound_motion.sound!=0 {
        fmt.eprintln("Native sound callback did not expose its sound-set ID before clearing the motion state:",sound_motion,sound_result);return false
    }
    script,err:=os.read_entire_file(fmt.tprintf("%s/Rez/script.bin",data_dir),context.allocator)
    if err!=nil {return false};defer delete(script)
    cases:[]Motion_Case
    if !read_json("analysis/motion_cases.json",&cases) {return false};defer delete(cases)
    for test,i in cases {
        m:=test.before
        if test.start {
            m.pc=0;m.wait=0;m.state=0
            if !native_motion_start(script,&m,test.kind,test.before.state) || m!=test.before {fmt.eprintln("Native motion initialization mismatch at",i);return false}
        }
        result:=native_motion_tick(script,&m,test.modifier,test.carrying)
        if !result.valid || m!=test.after || result.checkpoint!=test.checkpoint || result.events!=test.events {
            fmt.eprintln("Native motion mismatch at",i,"got",m,result,"expected",test.after,test.checkpoint,test.events);return false
        }
    }
    opcode:[]Motion_Opcode_Case
    if !read_json("analysis/motion_opcode_cases.json",&opcode) {return false}
    defer {for test in opcode {delete(test.script)};delete(opcode)}
    for test,i in opcode {
        m:=test.before;result:=native_motion_tick(test.script,&m,test.modifier,test.carrying)
        if !result.valid || m!=test.after || result.checkpoint!=test.checkpoint || result.events!=test.events {fmt.eprintln("Native opcode mismatch at",i,"got",m,result,"expected",test.after,test.events);return false}
    }
    effect_kinds:=[3]u8{0x17,0x15,0x1a}
    for kind in effect_kinds {
        effect:=start_native_effect(script,Native_Motion{x=320,y=240},kind)
        if !effect.active || effect.motion.wait!=1 || (kind==0x17 && effect.motion.pc!=0x0f8e) {
            fmt.eprintln("Native impact-effect animation failed to initialize for type",kind);return false
        }
        if kind==0x17 {
            for tick in 0..<51 {
                tick_native_effect(script,&effect)
                if (tick==1 && (!effect.active || effect.motion.state!=1)) ||
                   (tick==5 && effect.motion.frame!=1) || (tick==8 && effect.motion.frame!=2) ||
                   (tick==47 && effect.motion.frame!=15) || (tick==49 && !effect.active) ||
                   (tick==50 && effect.active) {
                    fmt.eprintln("Native boom-effect lifecycle mismatch at tick",tick,"state",effect.motion.state,"frame",effect.motion.frame,"active",effect.active);return false
                }
            }
        } else {
            entered_update:=false
            finished:=false
            for tick in 0..<256 {
                tick_native_effect(script,&effect)
                if effect.motion.state==1 {entered_update=true}
                if !effect.active {finished=true;break}
            }
            if !entered_update || !finished {
                fmt.eprintln("Native impact effect did not complete its scripted update for type",kind);return false
            }
        }
    }
    fmt.println("Native sound callback IDs are preserved before reset; boom, cathit, and canboom effects initialize and clean up as expected.")
    for weapon_type in 0..<len(PROJECTILE_GROUP_NAME) {
        shot:=Projectile{x=320,y=240,weapon_type=weapon_type,aim_x=400,aim_y=300,active=true}
        update_class:=int(PROJECTILE_CLASS_UPDATE_CLASS[weapon_type])
        flight_checkpoint:=false
        for _ in 0..<512 {
            flight:=tick_projectile_visual(script,&shot)
            if !flight.valid {fmt.eprintln("Projectile flight script became invalid for weapon",weapon_type);return false}
            if flight.checkpoint {flight_checkpoint=true;break}
        }
        if !flight_checkpoint || int(shot.visual.state)!=int(PROJECTILE_UPDATE_SCRIPT_STATE[update_class]) {
            fmt.eprintln("Projectile initial updater did not select its native flight script for weapon",weapon_type);return false
        }
        start_projectile_visual_terminal(script,&shot,PROJECTILE_TERMINAL_SCRIPT_STATE)
        terminal_checkpoint:=false
        for _ in 0..<512 {
            terminal:=tick_projectile_visual(script,&shot)
            if !terminal.valid {fmt.eprintln("Projectile terminal script became invalid for weapon",weapon_type);return false}
            if terminal.checkpoint {terminal_checkpoint=true;break}
        }
        if !terminal_checkpoint || shot.visual.state!=PROJECTILE_TERMINAL_SCRIPT_STATE {
            fmt.eprintln("Projectile terminal script did not reach cleanup checkpoint for weapon",weapon_type);return false
        }
    }
    fmt.printf("%d projectile flight and terminal animation scripts reached their expected checkpoints.\n",len(PROJECTILE_GROUP_NAME))
    distance:[]Distance_Case
    if !read_json("analysis/distance_cases.json",&distance) {return false};defer delete(distance)
    for test,i in distance {
        value:=native_approach_distance(test.x,test.y,test.anchor_x,test.anchor_y,test.width,test.height,test.structure)
        if value!=test.value {fmt.eprintln("Native approach-distance mismatch at",i,"got",value,"expected",test.value);return false}
    }
    if !verify_attack_approach() || !verify_native_pool_budget() || !verify_projectile_water_range() {return false}
    line_cases:[]Projectile_Line_Case
    if !read_json("analysis/projectile_line_cases.json",&line_cases) {fmt.eprintln("Run python tools/generate_projectile_line_cases.py first.");return false}
    defer {for test in line_cases {delete(test.steps)};delete(line_cases)}
    for test,index in line_cases {
        line:=projectile_line_init(test.start_x,test.start_y,test.dest_x,test.dest_y)
        x,y:=test.start_x,test.start_y
        for expected,step_index in test.steps {
            dx,dy:=projectile_line_step(&line);x+=dx;y+=dy
            if dx!=expected.x || dy!=expected.y || x!=expected.position_x || y!=expected.position_y {
                fmt.eprintln("Native projectile line mismatch at",index,"step",step_index,"got",dx,dy,x,y,"expected",expected);return false
            }
        }
    }
	 update1_cases:[]Projectile_UpdateClass1_Case
	 if !read_json("analysis/projectile_update1_cases.json",&update1_cases) {fmt.eprintln("Run python tools/generate_projectile_update1_cases.py first.");return false}
	 defer delete(update1_cases)
	 for test,index in update1_cases {
		 if int(test.weapon_class)>=len(PROJECTILE_CLASS_STEP) || PROJECTILE_CLASS_UPDATE_CLASS[test.weapon_class]!=1 {fmt.eprintln("Invalid updater-1 fixture at",index);return false}
		 shot:=Projectile{x=i16(test.x),y=i16(test.y),line=projectile_line_init(test.x,test.y,test.dest_x,test.dest_y),remaining_distance=test.remaining}
		 state:=test.seed
		 impacted:=projectile_update_class1_step(&shot,int(PROJECTILE_CLASS_STEP[test.weapon_class]),&state)
		 if int(shot.x)!=test.after_x || int(shot.y)!=test.after_y || shot.remaining_distance!=test.after_remaining || int(shot.update_class)!=test.after_state || int(impacted)!=int(test.after_state==6) || state!=test.after_seed {
			fmt.eprintln("Native updater-1 projectile mismatch at",index,"got",shot.x,shot.y,shot.remaining_distance,shot.update_class,impacted,state,"expected",test.after_x,test.after_y,test.after_remaining,test.after_state,test.after_state==6,test.after_seed);return false
		 }
	 }
	 update8_cases:[]Projectile_UpdateClass8_Case
	 if !read_json("analysis/projectile_update8_cases.json",&update8_cases) {fmt.eprintln("Run python tools/generate_projectile_update8_cases.py first.");return false}
	 defer delete(update8_cases)
	 for test,index in update8_cases {
		 shot:=Projectile{x=i16(test.x),y=i16(test.y),line=projectile_line_init(test.x,test.y,test.dest_x,test.dest_y),remaining_distance=test.remaining,tail_ticks=test.tail_ticks,weapon_type=3}
		 state:=test.seed
		 impacted:=projectile_update_class8_step(&shot,int(PROJECTILE_CLASS_STEP[3]),&state)
		 if int(shot.x)!=test.after_x || int(shot.y)!=test.after_y || shot.remaining_distance!=test.after_remaining || int(shot.update_class)!=test.after_state || shot.tail_ticks!=test.after_tail || int(impacted)!=int(test.after_state==6) || state!=test.after_seed {
			fmt.eprintln("Native updater-8 projectile mismatch at",index,"got",shot.x,shot.y,shot.remaining_distance,shot.update_class,shot.tail_ticks,impacted,state,"expected",test.after_x,test.after_y,test.after_remaining,test.after_state,test.after_tail,test.after_state==6,test.after_seed);return false
		 }
	 }
	 update9_cases:[]Projectile_UpdateClass9_Case
	 if !read_json("analysis/projectile_update9_cases.json",&update9_cases) {fmt.eprintln("Run python tools/generate_projectile_update9_cases.py first.");return false}
	 defer delete(update9_cases)
	 for test,index in update9_cases {
		 shot:=Projectile{x=500,y=500,remaining_distance=test.remaining,tail_ticks=0,curve_frame=test.curve_frame,update_class=0,weapon_type=4,aim_x=i16(test.aim_x),aim_y=i16(test.aim_y)}
		 state:=test.seed
		 impacted,pulse:=projectile_update_class9_step(&shot,test.owner_x,test.owner_y,u8(test.owner_flags))
		 if int(shot.x)!=test.after_x || int(shot.y)!=test.after_y || int(shot.aim_x)!=test.after_aim_x || int(shot.aim_y)!=test.after_aim_y || shot.remaining_distance!=test.after_remaining || int(shot.update_class)!=test.after_state || shot.curve_frame!=test.after_frame || int(impacted)!=int(test.after_state==6) || int(pulse)!=test.pulses || state!=test.after_seed {
			fmt.eprintln("Native updater-9 projectile mismatch at",index,"got",shot.x,shot.y,shot.aim_x,shot.aim_y,shot.remaining_distance,shot.update_class,shot.curve_frame,impacted,pulse,state,"expected",test.after_x,test.after_y,test.after_aim_x,test.after_aim_y,test.after_remaining,test.after_state,test.after_frame,test.after_state==6,test.pulses,test.after_seed);return false
		 }
	 }
	 update10_cases:[]Projectile_UpdateClass10_Case
	 if !read_json("analysis/projectile_update10_cases.json",&update10_cases) {fmt.eprintln("Run python tools/generate_projectile_update10_cases.py first.");return false}
	 defer delete(update10_cases)
	 for test,index in update10_cases {
		 shot:=Projectile{x=i16(test.x),y=i16(test.y),line=projectile_line_init(test.x,test.y,test.dest_x,test.dest_y),remaining_distance=test.remaining}
		 state:=test.seed
		 impacted:=projectile_update_class10_step(&shot,int(PROJECTILE_CLASS_STEP[5]))
		 if !impacted {_=native_random(&state)}
		 if int(shot.x)!=test.after_x || int(shot.y)!=test.after_y || shot.remaining_distance!=test.after_remaining || int(shot.update_class)!=test.after_state || int(impacted)!=int(test.after_state==6) || state!=test.after_seed {
			fmt.eprintln("Native updater-10 projectile mismatch at",index,"got",shot.x,shot.y,shot.remaining_distance,shot.update_class,impacted,state,"expected",test.after_x,test.after_y,test.after_remaining,test.after_state,test.after_state==6,test.after_seed);return false
		 }
	 }
	 update10_children:[]Projectile_UpdateClass10_Child_Case
	 if !read_json("analysis/projectile_update10_child_cases.json",&update10_children) {return false}
	 defer delete(update10_children)
	 for test,index in update10_children {
		 parent:=Projectile{aim_x=i16(test.aim_x),aim_y=i16(test.aim_y),tail_ticks=test.count}
		 child:Projectile
		 state:=test.seed
		 projectile_update_class10_child(parent,&child,&state)
		 if int(child.x)!=test.x || int(child.y)!=test.y || int(child.aim_x)!=test.target_x || int(child.aim_y)!=test.target_y || child.remaining_distance!=test.remaining || child.animation_interval!=test.interval || child.tail_ticks!=test.tail || int(child.weapon_type)!=test.weapon_type || int(child.damage)!=test.damage || state!=test.after_seed {
			fmt.eprintln("Native updater-10 child mismatch at",index,"got",child.x,child.y,child.aim_x,child.aim_y,child.remaining_distance,child.animation_interval,child.tail_ticks,child.weapon_type,child.damage,state,"expected",test.x,test.y,test.target_x,test.target_y,test.remaining,test.interval,test.tail,test.weapon_type,test.damage,test.after_seed);return false
		 }
	 }
	 update11_cases:[]Projectile_UpdateClass11_Case
	 if !read_json("analysis/projectile_update11_cases.json",&update11_cases) {fmt.eprintln("Run python tools/generate_projectile_update11_cases.py first.");return false}
	 defer delete(update11_cases)
	 for test,index in update11_cases {
		 shot:=Projectile{x=i16(test.x),y=i16(test.y),tail_ticks=test.timer,weapon_type=6}
		 impacted,pulse:=projectile_update_class11_step(&shot)
		 if int(shot.x)!=test.after_x || int(shot.y)!=test.after_y || int(shot.update_class)!=test.after_state || shot.tail_ticks!=test.after_timer || int(impacted)!=int(test.after_state==6) || int(pulse)!=test.pulses || test.seed!=test.after_seed {
			fmt.eprintln("Native updater-11 projectile mismatch at",index,"got",shot.x,shot.y,shot.update_class,shot.tail_ticks,impacted,pulse,"expected",test.after_x,test.after_y,test.after_state,test.after_timer,test.pulses);return false
		 }
	 }
	 update12_cases:[]Projectile_UpdateClass12_Case
	 if !read_json("analysis/projectile_update12_cases.json",&update12_cases) {fmt.eprintln("Run python tools/generate_projectile_update12_cases.py first.");return false}
	 defer delete(update12_cases)
	 for test,index in update12_cases {
		 shot:=Projectile{x=i16(test.x),y=i16(test.y),line=projectile_line_init(test.x,test.y,test.dest_x,test.dest_y),remaining_distance=0,tail_ticks=test.timer,weapon_type=12,aim_x=i16(test.aim_x),aim_y=i16(test.aim_y)}
		 state:=test.seed
		 impacted,pulse:=projectile_update_class12_step(&shot,&state)
		 if int(shot.x)!=test.after_x || int(shot.y)!=test.after_y || int(shot.aim_x)!=test.after_aim_x || int(shot.aim_y)!=test.after_aim_y || int(shot.update_class)!=test.after_state || shot.tail_ticks!=test.after_timer || int(impacted)!=int(test.after_state==6) || int(pulse)!=test.pulses || state!=test.after_seed {
			fmt.eprintln("Native updater-12 projectile mismatch at",index,"got",shot.x,shot.y,shot.aim_x,shot.aim_y,shot.update_class,shot.tail_ticks,impacted,pulse,state,"expected",test.after_x,test.after_y,test.after_aim_x,test.after_aim_y,test.after_state,test.after_timer,test.after_state==6,test.pulses,test.after_seed);return false
		 }
	 }
	 class5_states:[]Projectile_StateClass5_Case
	 if !read_json("analysis/projectile_state_class5_cases.json",&class5_states) {fmt.eprintln("Run python tools/generate_projectile_state_cases.py first.");return false}
	 defer delete(class5_states)
	 for test,index in class5_states {
		 shot:=Projectile{native_flags=u8(test.flags),handler_state=u8(test.handler_state),native_aux=int(test.native_aux),native_aux_word=u16(test.aux_word)}
		 projectile_update_class5_step(&shot)
		 if int(shot.native_flags)!=test.after_flags || int(shot.handler_state)!=test.after_state || shot.native_aux!=int(test.after_aux) || int(shot.native_aux_word)!=test.after_aux_word {
			fmt.eprintln("Native updater-5 state mismatch at",index);return false
		 }
	 }
	 class13_states:[]Projectile_StateClass13_Case
	 if !read_json("analysis/projectile_state_class13_cases.json",&class13_states) {return false}
	 defer delete(class13_states)
	 for test,index in class13_states {
		 shot:=Projectile{native_flags=u8(test.flags),handler_state=u8(test.handler_state)}
		 projectile_update_class13_step(&shot)
		 if int(shot.native_flags)!=test.after_flags || int(shot.handler_state)!=test.after_state {fmt.eprintln("Native updater-13 state mismatch at",index);return false}
	 }
	 class0_states:[]Projectile_StateClass0_Case
	 if !read_json("analysis/projectile_state_class0_cases.json",&class0_states) {return false}
	 defer delete(class0_states)
	 for test,index in class0_states {
		 if int(test.weapon_class)>=len(PROJECTILE_CLASS_UPDATE_CLASS) || PROJECTILE_CLASS_UPDATE_CLASS[test.weapon_class]!=0 {fmt.eprintln("Invalid updater-0 fixture at",index);return false}
		 shot:=Projectile{weapon_type=test.weapon_class,handler_state=u8(test.handler_state),update_class=0xff}
		 projectile_update_class0_step(&shot)
		 if int(shot.handler_state)!=test.after_state || int(shot.update_class)!=test.after_impact {fmt.eprintln("Native updater-0 state mismatch at",index);return false}
	 }
	 update2_cases:[]Projectile_UpdateClass2_Case
	 if !read_json("analysis/projectile_update2_cases.json",&update2_cases) {fmt.eprintln("Run python tools/generate_projectile_update2_cases.py first.");return false}
	 defer delete(update2_cases)
	 for test,index in update2_cases {
		 shot:=Projectile{x=i16(test.x),y=i16(test.y),line=projectile_line_init(test.x,test.y,test.dest_x,test.dest_y),remaining_distance=test.remaining,animation_progress=test.progress,animation_interval=test.interval}
		 state:=test.seed
		 if int(test.weapon_class)>=len(PROJECTILE_CLASS_STEP) || PROJECTILE_CLASS_UPDATE_CLASS[test.weapon_class]!=2 {fmt.eprintln("Invalid updater-2 fixture at",index);return false}
		 _=projectile_update_class2_step(&shot,int(PROJECTILE_CLASS_STEP[test.weapon_class]),&state)
		 if int(shot.x)!=test.after_x || int(shot.y)!=test.after_y || shot.remaining_distance!=test.after_remaining || shot.animation_progress!=test.after_progress || int(shot.animation_frame)!=test.frame || state!=test.after_seed {
			fmt.eprintln("Native updater-2 projectile mismatch at",index,"got",shot.x,shot.y,shot.remaining_distance,shot.animation_progress,shot.animation_frame,state,"expected",test.after_x,test.after_y,test.after_remaining,test.after_progress,test.frame,test.after_seed);return false
		 }
	 }
	 ballistic_cases:[]Projectile_Ballistic_Case
	 if !read_json("analysis/projectile_ballistic_cases.json",&ballistic_cases) {fmt.eprintln("Run python tools/generate_projectile_ballistic_cases.py first.");return false}
	 defer delete(ballistic_cases)
	 for test,index in ballistic_cases {
		 if int(test.weapon_class)>=len(PROJECTILE_CLASS_STEP) || PROJECTILE_CLASS_UPDATE_CLASS[test.weapon_class]!=7 {fmt.eprintln("Invalid ballistic fixture at",index);return false}
		 shot:=Projectile{x=i16(test.x),y=i16(test.y),line=projectile_line_init(test.x,test.y,test.dest_x,test.dest_y),remaining_distance=test.remaining,tail_ticks=test.tail_ticks,weapon_type=test.weapon_class,damage=u8(test.damage)}
		 state:=test.seed
		 impacted,pulse:=projectile_update_class7_step(&shot,int(PROJECTILE_CLASS_STEP[test.weapon_class]),&state)
		 if int(shot.x)!=test.after_x || int(shot.y)!=test.after_y || shot.remaining_distance!=test.after_remaining || int(shot.update_class)!=test.after_state || shot.tail_ticks!=test.after_tail || int(impacted)!=int(test.after_state==6) || int(pulse)!=test.pulses || state!=test.after_seed {
			fmt.eprintln("Native ballistic projectile mismatch at",index,"got",shot.x,shot.y,shot.remaining_distance,shot.update_class,shot.tail_ticks,impacted,pulse,state,"expected",test.after_x,test.after_y,test.after_remaining,test.after_state,test.after_tail,test.pulses,test.after_seed);return false
		 }
	 }
    if len(cases)==0 || len(distance)==0 {return false}
	 fmt.printf("%d native script ticks, %d opcode edge cases, %d approach distances, %d projectile line cases, %d updater-0 states, %d updater-1 updates, %d updater-5 states, %d updater-8 updates, %d updater-9 updates, %d updater-10 updates, %d updater-10 child initializations, %d updater-11 updates, %d updater-12 updates, %d updater-13 states, %d updater-2 updates, and %d ballistic updates passed.\n",len(cases),len(opcode),len(distance),len(line_cases),len(class0_states),len(update1_cases),len(class5_states),len(update8_cases),len(update9_cases),len(update10_cases),len(update10_children),len(update11_cases),len(update12_cases),len(class13_states),len(update2_cases),len(ballistic_cases))
    return true
}
