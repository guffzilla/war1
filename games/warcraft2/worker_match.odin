package warcraft2

// 00529530 maps race choices to human/orc/random; 005290b0 resolves random
// using 004a0230. 004d6800 resolves random resources to one of three presets.
custom_scenario_resolve_race :: proc(option: int, rng: ^u32) -> u8 {
 if option==1 {return 0}
 if option==2 {return 1}
 return u8(native_random_range(rng,0,1))
}

custom_scenario_resolve_resources :: proc(option: int, rng: ^u32) -> (Player_Resources,bool) {
 if option==0 {return {},false}
 preset:=option-1
 if option==1 {preset=int(native_random_range(rng,1,3))}
 presets:=[3]Player_Resources{{2100,1100,1000},{5000,2000,2000},{10000,5000,5000}}
 if preset<1 || preset>len(presets) {return {},false}
 return presets[preset-1],true
}

// 004d6800 broadcasts explicit presets to all eight slots. With map-default
// resources and one worker, 004d6fe0 broadcasts slot zero after applying the
// original minimums; ordinary map-default games retain their authored values.
custom_scenario_apply_resources :: proc(world: ^Pud, option: int, one_worker: bool, rng: ^u32) {
 resources,override:=custom_scenario_resolve_resources(option,rng)
 if !override && option==0 && one_worker {
  resources=world.player_resources[0]
  resources.gold=max(resources.gold,2100)
  resources.lumber=max(resources.lumber,1100)
  resources.oil=max(resources.oil,1000)
  override=true
 }
 if override {for slot in 0..<8 {world.player_resources[slot]=resources}}
}

// UNIT loading at 004d1d60 chooses the faction table at 0083f578/0083f5e8.
// Paired types change faction; heroes and neutral types retain their identity.
// Start markers (94/95) map to worker types, not to town halls.
worker_faction_kind :: proc(kind,race: u8) -> u8 {
    if unit_is_start_location_marker(kind) {return 2+race}
    if kind<20 || kind>=26 && kind<34 || kind>=36 && kind<44 || kind>=58 && kind<92 || kind>=96 && kind<100 {
        return (kind & 0xfe)+race
    }
    return kind
}

// 004d60e0 scans from a fresh random starting slot for each opponent. It
// exhausts computer slots (4), then fills open player slots (5).
native_custom_assign_ai_slots :: proc(statuses: ^[16]u8, count: int, randomize: bool, rng: ^u32) {
    remaining:=count
    for desired in ([2]u8{4,5}) {
        for remaining>0 {
            start:=int(native_random(rng)&7) if randomize else 0
            found:=-1
            for offset in 0..<8 {slot:=(start+offset)&7;if statuses[slot]==desired {found=slot;break}}
            if found<0 {break}
            statuses[found]=1;remaining-=1
        }
    }
}

// Custom setup follows the custom-game branch of 004d6d30, rather than the
// campaign's deterministic player initialization.
native_custom_player_setup :: proc(initial: [16]u8, opponents: int, randomize: bool, rng: ^u32) -> (Ai_Offline_Scenario_Player_Setup,bool) {
    result:=Ai_Offline_Scenario_Player_Setup{statuses=initial,human_slot=8}
    start:=int(native_random(rng)&7) if randomize else 0
    for offset in 0..<8 {slot:=(start+offset)&7;if result.statuses[slot]==5 {result.human_slot=u8(slot);break}}
    if result.human_slot>=8 {return result,false}
    result.statuses[result.human_slot]=0
    desired:=opponents
    if desired==0 {for slot in 0..<8 {if result.statuses[slot]==4 {desired+=1}};desired=max(desired,1)}
    native_custom_assign_ai_slots(&result.statuses,desired,randomize,rng)
    for slot in 0..<8 {if result.statuses[slot]==4 || result.statuses[slot]==5 {result.statuses[slot]=3}}
    return result,true
}

custom_scenario_prepare_units :: proc(world: ^Pud, statuses: [16]u8, one_worker: bool) {
    count:=0
    for unit in world.units {
        if unit.owner>=16 {continue}
        if statuses[unit.owner]==3 {continue}
        if one_worker && statuses[unit.owner]!=2 && !unit_is_start_location_marker(unit.kind) {continue}
        if !one_worker && statuses[unit.owner]!=2 && unit_is_start_location_marker(unit.kind) {continue}
        placed:=unit
        placed.kind=worker_faction_kind(unit.kind,1 if world.player_side[unit.owner]==1 else 0)
        world.units[count]=placed;count+=1
    }
    world.units=world.units[:count]
}

worker_prepare_starting_units :: proc(world: ^Pud,players: [8]Worker_Player,army: u8) {
    // Filter before allocating entity state and counters. Excluded map records
    // must not contribute to food, prerequisites or the starting army counts.
    count:=0
    for unit in world.units {
        race:=u8(1) if world.player_side[unit.owner]==1 else u8(0)
        if unit.owner<8 {
            if !players[unit.owner].occupied {continue}
            if unit_is_start_location_marker(unit.kind)!=(army==1) {continue}
            race=players[unit.owner].race
        }
        placed:=unit
        placed.kind=worker_faction_kind(unit.kind,race)
        world.units[count]=placed;count+=1
    }
    world.units=world.units[:count]
    for player,slot in players {if player.occupied {world.player_side[slot]=player.race}}
}

worker_start_match :: proc(state: ^Worker_State,request: Worker_Request) -> string {
    m:=&state.match
    ok: bool
    m.world,ok=load_pud(state.maps[request.map_index].path)
    if !ok {return "Could not load the selected Warcraft II map."}
    m.assets,ok=load_unit_assets(nil,m.world.era,state.data_dir)
    if !ok {return "Could not load Warcraft II simulation rules."}
    if !apply_map_unit_overrides(&m.assets,m.world.unit_data_overrides) || !apply_map_upgrade_overrides(&m.assets,m.world.upgrade_data_overrides) {return "Invalid map rule overrides."}
    if len(m.world.unit_data_overrides)==5694 {
        for kind in 0..<110 {m.assets.ai_spatial_profile.territory_flags[kind]=m.world.unit_data_overrides[5144+kind]}
    }
    m.tree_table,m.tree_table_ok=load_native_tree_table(state.data_dir,m.world.era)
    if !m.tree_table_ok {return "Could not load tree harvesting tables."}
    m.demolition_tables,ok=load_native_demolition_tables(state.data_dir,m.world.era,m.tree_table)
    if !ok {return "Could not load demolition terrain tables."}
    state.players=request.players;state.speed=int(request.speed);state.shared_vision=request.shared_vision
    // Player display names arrive in the per-request temporary arena; match
    // state only needs occupancy, faction and team after this request ends.
    for &player in state.players {player.name=""}
    m.selected=-1;m.combat_rng=max(request.seed,1);m.presentation_rng=1
    // Campaign-specific callbacks stay disabled in multiplayer.
    m.campaign_kind=-1;m.campaign_mission=-1;m.campaign_local_player=-1
    for slot in 0..<16 {m.offline_setup.statuses[slot]=2}
    for player,slot in state.players {
        if player.occupied {m.offline_setup.statuses[slot]=0}
        for other,index in state.players {
            m.offline_relationships[slot][index]=1 if slot==index || player.occupied && other.occupied && player.team==other.team else 0
        }
    }
    custom_scenario_apply_resources(&m.world,int(request.resources),request.army==1,&m.combat_rng)
    worker_prepare_starting_units(&m.world,state.players,request.army)
    n:=len(m.world.units)
    m.motions=make([]Native_Motion,n)
    m.speed_modifiers=make([]int,n)
    m.bloodlust_ticks=make([]int,n)
    m.invisibility_ticks=make([]int,n)
    m.flame_shield_ticks=make([]int,n)
    m.unholy_armor_ticks=make([]int,n)
    m.orders=make([]Move_Order,n)
    m.attacks=make([]Attack_Order,n)
    m.ai_dispatch_states=make([]Ai_Unit_Order_State,n)
    m.ai_resume_states=make([]Ai_Strategic_Resume_State,n)
    m.alive=make([]bool,n)
    m.hit_points=make([]int,n)
    m.mana=make([]int,n)
    m.mana_regen_timer=make([]int,n)
    m.raised_corpse_used=make([]bool,n)
    m.selected_flags=make([]bool,n)
    m.construction=make([]Construction_State,n)
    m.build_orders=make([]Build_Order,n)
    m.harvest_orders=make([]Harvest_Order,n)
    m.capture_targets=make([]int,n)
    m.transport=make([]Transport_State,n)
    m.transport_tasks=make([]int,n)
    m.passenger_carriers=make([]int,n)
    m.passenger_delivered=make([]bool,n)
    m.training_orders=make([]Training_Order,n)
    m.research_orders=make([]Research_Order,n)
    m.gold_mine_stock=make([]int,n)
    m.projectiles=make([]Projectile,PROJECTILE_POOL_CAPACITY)
    m.death_effects=make([]Death_Effect,PROJECTILE_POOL_CAPACITY)
    m.impact_effects=make([]Death_Effect,PROJECTILE_POOL_CAPACITY)
    m.rune_traps=make([]Rune_Trap,RUNE_TRAP_CAPACITY)
    m.flame_shield_pending=make([dynamic]Flame_Shield_Pending)
    m.sounds=make([dynamic]Match_Sound)
    for unit,index in m.world.units {
        m.motions[index]=initialize_unit_motion(&m.assets,unit)
        m.alive[index]=true
        base:=unit_base_kind(unit.kind)
        if int(base)<len(m.assets.rules) {m.hit_points[index]=m.assets.rules[base].max_hp}
        if unit.kind==92 || unit.kind==93 || oil_platform_kind(unit.kind) {m.gold_mine_stock[index]=native_gold_mine_stock(unit.value)}
        m.capture_targets[index]=-1;m.transport_tasks[index]=CAMPAIGN_TRANSPORT_TASK_IDLE;m.passenger_carriers[index]=CAMPAIGN_TRANSPORT_TASK_IDLE
    }
    initialize_spell_mana(&m.assets,m.world.units,m.mana,m.mana_regen_timer)
    m.world.ai_unit_kind_counts=native_ai_unit_kind_counts_for_world(&m.world)
    m.world.ai_condition_counters=native_ai_condition_counters_for_world(&m.world,&m.assets)
    m.render_order=make([]int,n);m.render_order_count=initialize_native_draw_order(m.render_order,m.motions)
    for player,slot in state.players {if player.occupied {
        state.fog[slot]=fog_of_war_create(m.world.width,m.world.height)
        state.raw_visible[slot]=make([]bool,m.world.width*m.world.height)
        state.raw_shade[slot]=make([]u8,m.world.width*m.world.height)
        state.known_tiles[slot]=make([]u16,m.world.width*m.world.height)
        state.known_flags[slot]=make([]u16,m.world.width*m.world.height)
    }}
    worker_refresh_vision(state)
    return ""
}

