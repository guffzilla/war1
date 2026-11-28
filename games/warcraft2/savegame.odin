package warcraft2

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"

GAME_SAVE_VERSION :: 29
GAME_SAVE_PATH :: "war2arena-quicksave.w2save"
GAME_SAVE_TEST_PATH :: "analysis/savegame-roundtrip-check.w2save"

Game_Save :: struct {
	version: int,
	map_path: string,
 owns_map_path:bool `json:"-"`,
	campaign_kind, campaign_mission, campaign_local_player: int,
	world: Pud,
	motions: []Native_Motion,
	speed_modifiers, bloodlust_ticks, invisibility_ticks, flame_shield_ticks, unholy_armor_ticks: []int,
	flame_shield_pending: []Flame_Shield_Pending,
	orders: []Move_Order,
	attacks: []Attack_Order,
	ai_runtime: Ai_Profile_Runtime,
	ai_dispatch_states: []Ai_Unit_Order_State,
	ai_resume_states: []Ai_Strategic_Resume_State,
	alive: []bool,
	hit_points, mana, mana_regen_timer: []int,
	selected_flags: []bool,
	construction: []Construction_State,
	build_orders: []Build_Order,
	harvest_orders: []Harvest_Order,
	transport: []Transport_State,
	capture_targets, transport_tasks, passenger_carriers: []int,
	passenger_delivered: []bool,
	training_orders: []Training_Order,
	research_orders: []Research_Order,
	raised_corpse_used: []bool,
	gold_mine_stock: []int,
	projectiles: []Projectile,
	death_effects, impact_effects: []Death_Effect,
	rune_traps: []Rune_Trap,
	combat_rng: u32,
    presentation_rng:u32,
	fog: Fog_Of_War,
	selected: int,
	cam_x, cam_y, zoom: f32,
	paused, hd, markers, build_mode: bool,
	spell_target_mode: Spell_Target_Mode,
	build_choice, training_choice_cursor, research_choice_cursor, simulation_tick: int,
}

game_save_array_lengths_valid :: proc(save: ^Game_Save, unit_count: int) -> bool {
	return len(save^.motions) == unit_count && len(save^.speed_modifiers) == unit_count && len(save^.bloodlust_ticks) == unit_count && len(save^.invisibility_ticks) == unit_count && len(save^.flame_shield_ticks) == unit_count && len(save^.unholy_armor_ticks) == unit_count && len(save^.orders) == unit_count && len(save^.attacks) == unit_count && len(save^.ai_dispatch_states) == unit_count && len(save^.ai_resume_states) == unit_count && len(save^.alive) == unit_count && len(save^.hit_points) == unit_count && len(save^.mana) == unit_count && len(save^.mana_regen_timer) == unit_count && len(save^.selected_flags) == unit_count && len(save^.construction) == unit_count && len(save^.build_orders) == unit_count && len(save^.harvest_orders) == unit_count && len(save^.capture_targets) == unit_count && len(save^.transport_tasks) == unit_count && len(save^.passenger_carriers) == unit_count && len(save^.passenger_delivered) == unit_count && len(save^.training_orders) == unit_count && len(save^.research_orders) == unit_count && len(save^.raised_corpse_used) == unit_count && len(save^.gold_mine_stock) == unit_count
}

game_save_validate :: proc(save: ^Game_Save) -> bool {
	world := &save^.world
	if save^.version < 1 || save^.version > GAME_SAVE_VERSION || save^.map_path == "" || world.width <= 0 || world.height <= 0 || world.width > 256 || world.height > 256 {return false}
	for tile in world.tiles {if tile&NATIVE_TERRAIN_TILE_TAG!=0 && (save.version<8 || tile&0x7800!=0) {return false}}
	cell_count := world.width*world.height
    if len(world.wall_damage)!=0 && (save.version<9 || len(world.wall_damage)!=cell_count || len(world.terrain_flags)!=cell_count) {return false}
    for damage,i in world.wall_damage {if damage>19 || damage!=0 && world.terrain_flags[i]&0xc==0 {return false}}
	if len(world.tiles) != cell_count || len(world.terrain_flags) != 0 && len(world.terrain_flags) != cell_count || len(world.region_ids) != 0 && len(world.region_ids) != cell_count {return false}
	if !game_save_array_lengths_valid(save,len(world.units)) {return false}
 if len(save.transport)!=len(world.units) && (save.version>=10 || len(save.transport)!=0) {return false}
 if !game_save_transport_valid(save) {return false}
 if !game_save_mine_containment_valid(save) || !game_save_mine_entry_valid(save) || !game_save_depot_work_valid(save) || !game_save_oil_work_valid(save) || !game_save_tanker_navigation_valid(save) || !game_save_lumber_valid(save) || !game_save_repair_valid(save) {return false}
	pool_count:=len(save^.projectiles)
	if pool_count!=PROJECTILE_POOL_CAPACITY && !(save.version<=4 && pool_count==PROJECTILE_POOL_LEGACY_CAPACITY) {return false}
	if len(save^.death_effects)!=pool_count || len(save^.impact_effects)!=pool_count || len(save^.rune_traps)!=RUNE_TRAP_CAPACITY {return false}
	if save^.fog.width != world.width || save^.fog.height != world.height || len(save^.fog.visible) != cell_count || len(save^.fog.explored) != cell_count || len(save^.fog.temporary_vision_ticks) != cell_count {return false}
	if len(save^.fog.visible_shade)!=0 && len(save^.fog.visible_shade)!=cell_count || len(save^.fog.explored_shade)!=0 && len(save^.fog.explored_shade)!=cell_count {return false}
	for shade in save^.fog.visible_shade {if shade>16 {return false}}
	for shade in save^.fog.explored_shade {if shade>16 {return false}}
	if save^.campaign_local_player < 0 || save^.campaign_local_player >= 16 || save^.selected < -1 || save^.selected >= len(world.units) || save^.zoom < 8 || save^.zoom > 96 || save^.simulation_tick < 0 {return false}
    for attack in save.attacks {if attack.wall && (attack.target!=-1 || attack.ground || attack.demolish) {return false}}
	for attack in save^.attacks {if attack.demolish && (attack.ground || attack.target < -1 || attack.target>=len(world.units)) {return false}}
	for attack in save^.attacks {if attack.aggressor_id>u32(len(world.units)) {return false}}
	for attack in save^.attacks {if (attack.ground || attack.demolish || attack.wall) && (attack.target_x<0 || attack.target_y<0 || int(attack.target_x)>=world.width || int(attack.target_y)>=world.height) {return false}}
	for attack in save^.attacks {if (attack.tactical==.PATROL || attack.tactical==.ATTACK_MOVE) && (attack.origin_x<0 || attack.origin_y<0 || attack.goal_x<0 || attack.goal_y<0 || int(attack.origin_x)>=world.width || int(attack.origin_y)>=world.height || int(attack.goal_x)>=world.width || int(attack.goal_y)>=world.height) {return false}}
	for order in save^.orders {if order.custom_movement && order.movement_class!=3 {return false}}
	for order in save^.orders {if order.next < 0 || order.next > len(order.path) {return false}}
    for motion,i in save.motions {
        if !ground_step_valid(motion,world.width,world.height) {return false}
        if motion.ground_step && (save.version<29 || !save.alive[i] || int(world.units[i].x)!=int(motion.ground_x) || int(world.units[i].y)!=int(motion.ground_y)) {return false}
    }
    if !game_save_point_navigation_valid(save) {return false}
	return true
}

// Replace only after the complete new file has been written. A failed write or
// rename leaves the previous save available rather than truncating it.
game_save_atomic_write :: proc(path:string,bytes:[]byte) -> bool {
 temporary,err:=os.create_temp_file(os.dir(path),".wca-save-*")
 if err!=nil {return false}
 temporary_path:=strings.clone(os.name(temporary));os.close(temporary)
 defer {_=os.remove(temporary_path);delete(temporary_path)}
 if os.write_entire_file(temporary_path,bytes)!=nil {return false}
 return os.rename(temporary_path,path)==nil
}

game_save_write :: proc(path: string, save: ^Game_Save) -> bool {
	if !game_save_validate(save) {fmt.eprintln("Refusing to write an invalid or incomplete game save.");return false}
	bytes, err := json.marshal(save^)
	if err != nil {fmt.eprintln("Could not serialize the game save:",err);return false}
	defer delete(bytes)
	if !game_save_atomic_write(path,bytes) {fmt.eprintln("Could not write game save:",path);return false}
	return true
}

game_save_load :: proc(path: string) -> (Game_Save, bool) {
	bytes, err := os.read_entire_file(path,context.allocator)
	if err != nil {return {},false}
	defer delete(bytes)
	save: Game_Save
	parse_error:=json.unmarshal(bytes,&save)
 save.owns_map_path=true
	if parse_error != nil || !game_save_validate(&save) {
		game_save_destroy(&save)
		return {},false
	}
    if save.version<26 {save.presentation_rng=1}
	if len(save.transport)==0 {save.transport=make([]Transport_State,len(save.world.units))}
	// Version 1 had unlimited oil and left oil-site entries in this array at
	// zero. Seed them from the saved map records when importing an old save.
	if save.version==1 {
		for unit,index in save.world.units {
			if save.alive[index] && (unit.kind==93 || oil_platform_kind(unit.kind)) {save.gold_mine_stock[index]=native_gold_mine_stock(unit.value)}
		}
		save.version=GAME_SAVE_VERSION
	}
	// Older Arena saves used the legacy 200-slot limit. Preserve active slots
	// and zero-initialize the enhanced engine's additional capacity.
	save.projectiles=game_save_expand_effect_pool(save.projectiles)
	save.death_effects=game_save_expand_effect_pool(save.death_effects)
	save.impact_effects=game_save_expand_effect_pool(save.impact_effects)
	save.version=GAME_SAVE_VERSION
 if !game_save_validate(&save) {game_save_destroy(&save);return {},false}
	return save,true
}

game_save_expand_effect_pool :: proc(items:[]$T) -> []T {
 if len(items)==PROJECTILE_POOL_CAPACITY {return items}
 expanded:=make([]T,PROJECTILE_POOL_CAPACITY)
 copy(expanded,items);delete(items)
 return expanded
}

game_save_destroy :: proc(save: ^Game_Save) {
 if save.owns_map_path {delete(save.map_path)}
	destroy_pud(&save^.world)
	for &order in save^.orders {delete(order.path)}
	delete(save^.motions)
	delete(save^.speed_modifiers);delete(save^.bloodlust_ticks);delete(save^.invisibility_ticks);delete(save^.flame_shield_ticks);delete(save^.unholy_armor_ticks)
	delete(save^.flame_shield_pending)
	delete(save^.orders);delete(save^.attacks);delete(save^.ai_dispatch_states);delete(save^.ai_resume_states)
	delete(save^.alive);delete(save^.hit_points);delete(save^.mana);delete(save^.mana_regen_timer);delete(save^.selected_flags)
	delete(save^.construction);delete(save^.build_orders);delete(save^.harvest_orders);delete(save^.capture_targets);delete(save^.transport);delete(save^.transport_tasks);delete(save^.passenger_carriers);delete(save^.passenger_delivered)
	delete(save^.training_orders);delete(save^.research_orders);delete(save^.raised_corpse_used);delete(save^.gold_mine_stock)
	delete(save^.projectiles);delete(save^.death_effects);delete(save^.impact_effects);delete(save^.rune_traps)
	fog_of_war_destroy(&save^.fog)
	save^ = {}
}

verify_game_save_roundtrip :: proc() -> bool {
	source:=Game_Save{version=GAME_SAVE_VERSION,map_path="fixture.PUD",campaign_kind=2,campaign_mission=3,campaign_local_player=1,world=Pud{width=2,height=2,tiles=make([]u16,4),terrain_flags=make([]u16,4),region_ids=make([]u16,4),units=make([]Placed_Unit,1)}}
	defer game_save_destroy(&source)
	source.world.tiles[0]=NATIVE_TERRAIN_TILE_TAG|126;source.world.terrain_flags[0]=1;source.world.region_ids[0]=0x4002
	source.world.tiles[1]=NATIVE_TERRAIN_TILE_TAG|16;source.world.terrain_flags[1]=0xc;source.world.region_ids[1]=0xfffb;source.world.wall_damage=make([]u8,4);source.world.wall_damage[1]=19
	source.world.units[0]=Placed_Unit{x=1,y=1,kind=20,owner=1}
	source.world.player_resources[1]=Player_Resources{gold=1234,lumber=567,oil=89}
	source.motions=make([]Native_Motion,1);source.motions[0]=Native_Motion{x=47,y=83,state=3,frame=2}
	source.speed_modifiers=make([]int,1);source.bloodlust_ticks=make([]int,1);source.invisibility_ticks=make([]int,1);source.flame_shield_ticks=make([]int,1);source.unholy_armor_ticks=make([]int,1)
	source.flame_shield_pending=make([]Flame_Shield_Pending,1);source.flame_shield_pending[0]=Flame_Shield_Pending{target=0,updates_left=4}
	source.orders=make([]Move_Order,1);source.orders[0]=Move_Order{path=make([]Move_Point,2),next=1,active=true};source.orders[0].path[0]=Move_Point{x=6,y=7};source.orders[0].path[1]=Move_Point{x=8,y=9}
	source.attacks=make([]Attack_Order,1);source.attacks[0]={tactical=.PATROL,origin_x=1,origin_y=1,goal_x=0,goal_y=1,returning=true,automatic=true};source.ai_dispatch_states=make([]Ai_Unit_Order_State,1);source.ai_resume_states=make([]Ai_Strategic_Resume_State,1)
	source.alive=make([]bool,1);source.alive[0]=true;source.hit_points=make([]int,1);source.hit_points[0]=45;source.mana=make([]int,1);source.mana[0]=120;source.mana_regen_timer=make([]int,1);source.mana_regen_timer[0]=9;source.selected_flags=make([]bool,1);source.selected_flags[0]=true
	source.construction=make([]Construction_State,1);source.build_orders=make([]Build_Order,1);source.harvest_orders=make([]Harvest_Order,1);source.capture_targets=make([]int,1);source.capture_targets[0]=-1;source.transport=make([]Transport_State,1);source.transport_tasks=make([]int,1);source.transport_tasks[0]=CAMPAIGN_TRANSPORT_TASK_IDLE;source.passenger_carriers=make([]int,1);source.passenger_carriers[0]=CAMPAIGN_TRANSPORT_TASK_IDLE;source.passenger_delivered=make([]bool,1)
	source.training_orders=make([]Training_Order,1);source.training_orders[0]={item=2,progress=7,duration=90,active=true,scheduled=true};source.research_orders=make([]Research_Order,1);source.research_orders[0]={item=1,progress=4,duration=50,active=true,scheduled=true};source.raised_corpse_used=make([]bool,1);source.gold_mine_stock=make([]int,1)
	source.projectiles=make([]Projectile,PROJECTILE_POOL_CAPACITY);source.projectiles[0]=Projectile{x=31,y=48,target=0,attacker=1,weapon_type=13,damage=7,active=true}
	source.death_effects=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);source.impact_effects=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);source.rune_traps=make([]Rune_Trap,RUNE_TRAP_CAPACITY)
	source.combat_rng=0x12345678;source.fog=fog_of_war_create(2,2);source.fog.visible[3]=true;source.fog.explored[2]=true
	source.ai_runtime.active[1]=true;source.ai_runtime.states[1].bytes[7]=0xa5
	source.selected=0;source.cam_x=11.5;source.cam_y=6.25;source.zoom=24;source.paused=true;source.hd=false;source.markers=true;source.spell_target_mode=.BLIZZARD;source.build_choice=4;source.training_choice_cursor=2;source.research_choice_cursor=3;source.simulation_tick=456
	if !game_save_validate(&source) {fmt.eprintln("Game-save fixture failed validation before serialization.");return false}
	if os.exists(GAME_SAVE_TEST_PATH) {_=os.remove(GAME_SAVE_TEST_PATH)}
	defer {if os.exists(GAME_SAVE_TEST_PATH) {_=os.remove(GAME_SAVE_TEST_PATH)}}
	if !game_save_write(GAME_SAVE_TEST_PATH,&source) {fmt.eprintln("Game-save fixture failed to write its temporary file.");return false}
	restored,restored_ok:=game_save_load(GAME_SAVE_TEST_PATH)
	if !restored_ok {fmt.eprintln("Game-save fixture failed to load its temporary file.");return false}
	defer game_save_destroy(&restored)
	if restored.training_orders[0]!=source.training_orders[0] || restored.research_orders[0]!=source.research_orders[0] {fmt.eprintln("Game-save round-trip lost production scheduling state.");return false}
	if len(restored.world.wall_damage)!=4 || restored.world.wall_damage[1]!=19 || restored.world.tiles[1]!=source.world.tiles[1] || restored.world.tiles[0]!=source.world.tiles[0] || restored.world.terrain_flags[0]!=1 || restored.world.region_ids[0]!=0x4002 || restored.attacks[0]!=source.attacks[0] || !game_save_validate(&restored) || restored.map_path!="fixture.PUD" || restored.campaign_kind!=2 || restored.campaign_mission!=3 || restored.campaign_local_player!=1 || restored.world.player_resources[1]!=(Player_Resources{gold=1234,lumber=567,oil=89}) || restored.motions[0]!=(Native_Motion{x=47,y=83,state=3,frame=2}) || len(restored.orders[0].path)!=2 || restored.orders[0].path[1]!=(Move_Point{x=8,y=9}) || !restored.ai_runtime.active[1] || restored.ai_runtime.states[1].bytes[7]!=0xa5 || !restored.projectiles[0].active || restored.projectiles[0].damage!=7 || !restored.fog.visible[3] || !restored.fog.explored[2] || restored.combat_rng!=0x12345678 || restored.simulation_tick!=456 || restored.spell_target_mode!=.BLIZZARD || restored.selected!=0 || restored.cam_x!=11.5 || restored.cam_y!=6.25 || restored.paused!=true || restored.hd!=false {
		fmt.eprintln("Game-save round-trip lost simulation state, an active route/projectile, fog, camera controls, or campaign metadata.")
		return false
	}
    source.world.tiles[0]=0x8800
    if game_save_validate(&source) {fmt.eprintln("Invalid native terrain payload accepted.");return false}
    source.world.tiles[0]=NATIVE_TERRAIN_TILE_TAG|126
	// Preserve an interrupted attack-move separately from the Patrol fixture.
	source.attacks[0]={tactical=.ATTACK_MOVE,goal_x=1,goal_y=0,resume_pending=true,resume_cooldown=13,automatic=true,aggressor_id=1}
	if !game_save_write(GAME_SAVE_TEST_PATH,&source) {return false}
	attack_move,attack_move_ok:=game_save_load(GAME_SAVE_TEST_PATH)
	if !attack_move_ok {return false}
	if attack_move.attacks[0]!=source.attacks[0] {game_save_destroy(&attack_move);return false}
	game_save_destroy(&attack_move)
	source.attacks[0]={target=-1,active=true,demolish=true,target_x=1,target_y=0}
	if !game_save_write(GAME_SAVE_TEST_PATH,&source) {return false}
	demolition,demolition_ok:=game_save_load(GAME_SAVE_TEST_PATH)
	if !demolition_ok {return false}
	if demolition.attacks[0]!=source.attacks[0] {game_save_destroy(&demolition);return false}
	game_save_destroy(&demolition)
    source.attacks[0]={target=-1,active=true,wall=true,target_x=1,target_y=0}
    if !game_save_write(GAME_SAVE_TEST_PATH,&source) {return false}
    wall,wall_ok:=game_save_load(GAME_SAVE_TEST_PATH);if !wall_ok {return false}
    if wall.attacks[0]!=source.attacks[0] || wall.world.wall_damage[1]!=19 {game_save_destroy(&wall);return false}
    game_save_destroy(&wall)
    source.world.wall_damage[1]=20
    if game_save_validate(&source) {return false}
    source.world.wall_damage[1]=19
	source.attacks[0].target_x=-1
	if game_save_validate(&source) {return false}
	source.attacks[0]={tactical=.ATTACK_MOVE,origin_x=0,origin_y=0,goal_x=1,goal_y=0}
	source.attacks[0].goal_x=-1
	if game_save_validate(&source) {fmt.eprintln("Invalid remembered attack-move destination accepted.");return false}
	source.attacks[0].goal_x=1
	old_projectiles:=make([]Projectile,PROJECTILE_POOL_LEGACY_CAPACITY);copy(old_projectiles,source.projectiles);delete(source.projectiles);source.projectiles=old_projectiles
	old_deaths:=make([]Death_Effect,PROJECTILE_POOL_LEGACY_CAPACITY);copy(old_deaths,source.death_effects);delete(source.death_effects);source.death_effects=old_deaths
	old_impacts:=make([]Death_Effect,PROJECTILE_POOL_LEGACY_CAPACITY);copy(old_impacts,source.impact_effects);delete(source.impact_effects);source.impact_effects=old_impacts
	if game_save_validate(&source) {fmt.eprintln("Version 5 accepted undersized effect pools.");return false}
	delete(source.world.wall_damage);source.world.wall_damage=nil;source.world.tiles[1]=0
	source.world.tiles[0]=0 // Legacy saves contain authored CV4 references.
	source.version=4
	if !game_save_write(GAME_SAVE_TEST_PATH,&source) {return false}
	legacy,legacy_ok:=game_save_load(GAME_SAVE_TEST_PATH)
	if !legacy_ok {return false}
	if legacy.version!=GAME_SAVE_VERSION || len(legacy.projectiles)!=400 || len(legacy.death_effects)!=400 || len(legacy.impact_effects)!=400 || legacy.projectiles[0]!=source.projectiles[0] || legacy.projectiles[200].active || legacy.death_effects[200].active || legacy.impact_effects[200].active {game_save_destroy(&legacy);fmt.eprintln("Legacy effect-pool migration lost state or capacity.");return false}
	game_save_destroy(&legacy)
	// Version 1 did not track oil. Seed live sites, but do not revive a
	// previously destroyed platform through the new patch restoration logic.
	source.version=1;source.world.units[0].kind=86;source.world.units[0].value=2
	if !game_save_write(GAME_SAVE_TEST_PATH,&source) {return false}
	old,old_ok:=game_save_load(GAME_SAVE_TEST_PATH)
	if !old_ok {return false}
	if old.version!=GAME_SAVE_VERSION || old.gold_mine_stock[0]!=50 {game_save_destroy(&old);fmt.eprintln("Version 1 live oil site migration failed.");return false}
	game_save_destroy(&old)
	source.alive[0]=false
	if !game_save_write(GAME_SAVE_TEST_PATH,&source) {return false}
	dead,dead_ok:=game_save_load(GAME_SAVE_TEST_PATH)
	if !dead_ok {return false}
	if dead.gold_mine_stock[0]!=0 {game_save_destroy(&dead);fmt.eprintln("Version 1 dead oil site migration failed.");return false}
	game_save_destroy(&dead)
	fmt.println("Game save preserves campaign/map identity, player state, unit motion, routed orders, projectiles, fog, RNG, and controls.")
	return true
}
