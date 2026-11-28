package warcraft2

import "core:fmt"

// Shared by the windowed session and the authoritative worker. This state
// owns simulation arrays; no renderer, audio device or wall clock is required.
Match_Sound :: struct {id,source: int,at_position:bool}
// 004c4e80/004c5190 call dispatcher 004eea80 once per simulation visit.
// Its ordinary unit and projectile passes each visit 00484990 once. The
// dispatcher can additionally initialize a script on an order transition;
// that is separate from a steady animation visit, never a blanket 2x rate.
NATIVE_STEADY_ANIMATION_VISITS :: 1
Match_State :: struct {
    campaign_kind: int,
    campaign_mission: int,
    campaign_local_player: int,
    world: Pud,
    motions: []Native_Motion,
    speed_modifiers: []int,
    bloodlust_ticks: []int,
    invisibility_ticks: []int,
    flame_shield_ticks: []int,
    unholy_armor_ticks: []int,
    flame_shield_pending: [dynamic]Flame_Shield_Pending,
    orders: []Move_Order,
    attacks: []Attack_Order,
    ai_runtime: Ai_Profile_Runtime,
    ai_dispatch_states: []Ai_Unit_Order_State,
    ai_resume_states: []Ai_Strategic_Resume_State,
    alive: []bool,
    hit_points: []int,
    mana: []int,
    mana_regen_timer: []int,
    selected_flags: []bool,
    construction: []Construction_State,
    build_orders: []Build_Order,
    harvest_orders: []Harvest_Order,
    capture_targets: []int,
    transport: []Transport_State,
    transport_tasks: []int,
    passenger_carriers: []int,
    passenger_delivered: []bool,
    training_orders: []Training_Order,
    research_orders: []Research_Order,
    gold_mine_stock: []int,
    projectiles: []Projectile,
    death_effects: []Death_Effect,
    impact_effects: []Death_Effect,
    rune_traps: []Rune_Trap,
    combat_rng: u32,
    presentation_rng:u32,
    fog: Fog_Of_War,
    targeting_fog: []Fog_Of_War, // Borrowed per-owner views, never serialized or owned.
    selected: int,
    simulation_tick: int,
    assets: Unit_Assets,
    tree_table: Native_Tree_Table,
    demolition_tables: Native_Demolition_Tables,
    tree_table_ok: bool,
    offline_setup: Ai_Offline_Scenario_Player_Setup,
    offline_relationships: [16][8]u8,
    ai_bin: []u8,
    ai_bin_available: bool,
    render_order: []int,
    render_order_count: int,
    trace_script_events: bool,
    sounds: [dynamic]Match_Sound,
    raised_corpse_used: []bool,
}

match_step :: proc(match_state: ^Match_State) {
    match_grow_entity_state(match_state)
    match_transport_loss_cleanup(match_state)
    clear(&match_state.sounds)
    match_state.simulation_tick += 1
    match_lumber_reconcile(match_state)
    match_repair_cleanup(match_state)
    match_advance_tanker_holds(match_state)
    for &task,i in match_state.harvest_orders {if task.exit_wait>0 && task.source!=.Oil {
     task.exit_wait-=1
    }}
    for &attack,index in match_state.attacks {if match_state.alive[index] && attack.resume_cooldown>0 {attack.resume_cooldown-=1}}
    advance_build_orders(&match_state.world,&match_state.assets,&match_state.motions,&match_state.alive,&match_state.orders,&match_state.attacks,&match_state.hit_points,&match_state.construction,&match_state.build_orders,&match_state.render_order,&match_state.render_order_count,&match_state.gold_mine_stock)
    for i:=len(match_state.mana); i<len(match_state.world.units); i+=1 {
    	unit:=match_state.world.units[i]
    	initial:=0
    	timer:=0
    	if int(unit.kind)<len(match_state.assets.rules) {
    		initial=match_state.assets.rules[unit.kind].initial_mana
    		if match_state.assets.rules[unit.kind].flags&0x20000!=0 {timer=NATIVE_MANA_REGEN_FIRST_TICK}
    	}
    	match_state.mana=append_value(int,match_state.mana,initial)
    	match_state.mana_regen_timer=append_value(int,match_state.mana_regen_timer,timer)
    }
    for len(match_state.transport_tasks)<len(match_state.world.units) { match_state.transport_tasks=append_value(int,match_state.transport_tasks,CAMPAIGN_TRANSPORT_TASK_IDLE) }
    for len(match_state.passenger_carriers)<len(match_state.world.units) { match_state.passenger_carriers=append_value(int,match_state.passenger_carriers,CAMPAIGN_TRANSPORT_TASK_IDLE) }
    for len(match_state.passenger_delivered)<len(match_state.world.units) { match_state.passenger_delivered=append_value(bool,match_state.passenger_delivered,false) }
    match_advance_depot_work(match_state)
    advance_worker_manual_orders(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,match_state.hit_points,match_state.construction,match_state.orders,match_state.harvest_orders)
    match_advance_gold_harvest(match_state)
    if match_state.tree_table_ok { advance_lumber_harvest_orders(&match_state.world,match_state.tree_table,&match_state.assets,&match_state.motions,&match_state.alive,&match_state.orders,match_state.build_orders,&match_state.harvest_orders,match_state.construction) }
    match_advance_oil_work(match_state)
    match_grow_entity_state(match_state)
    for i:=len(match_state.training_orders); i<len(match_state.world.units); i+=1 {match_state.training_orders=append_value(Training_Order,match_state.training_orders,Training_Order{})}
    for i:=len(match_state.research_orders); i<len(match_state.world.units); i+=1 {match_state.research_orders=append_value(Research_Order,match_state.research_orders,Research_Order{})}
    living:=make([]bool,len(match_state.alive),context.temp_allocator)
    for _,i in match_state.alive {living[i]=match_unit_living(match_state,i)}
    advance_spell_mana(&match_state.assets,match_state.world.units,living,match_state.mana,match_state.mana_regen_timer)
    for i:=len(match_state.speed_modifiers); i<len(match_state.world.units); i+=1 {match_state.speed_modifiers=append_value(int,match_state.speed_modifiers,0)}
    advance_spell_speed_modifiers(match_state.speed_modifiers,living)
    for i:=len(match_state.bloodlust_ticks); i<len(match_state.world.units); i+=1 {match_state.bloodlust_ticks=append_value(int,match_state.bloodlust_ticks,0)}
    advance_spell_bloodlust(match_state.bloodlust_ticks,living)
    for i:=len(match_state.unholy_armor_ticks); i<len(match_state.world.units); i+=1 {match_state.unholy_armor_ticks=append_value(int,match_state.unholy_armor_ticks,0)}
    advance_spell_unholy_armor(match_state.unholy_armor_ticks,living)
    for i:=len(match_state.invisibility_ticks); i<len(match_state.world.units); i+=1 {match_state.invisibility_ticks=append_value(int,match_state.invisibility_ticks,0)}
    advance_spell_invisibility(match_state.invisibility_ticks,living)
    for i:=len(match_state.flame_shield_ticks); i<len(match_state.world.units); i+=1 {match_state.flame_shield_ticks=append_value(int,match_state.flame_shield_ticks,0)}
    advance_spell_flame_shield(match_state.flame_shield_ticks,living)
    advance_native_flame_shield_effects(&match_state.assets,&match_state.world,match_state.motions,match_state.alive,&match_state.flame_shield_pending,match_state.projectiles,match_state.death_effects,match_state.impact_effects)
    rune_dead:=advance_native_rune_traps(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,match_state.hit_points,match_state.unholy_armor_ticks,match_state.rune_traps,match_state.assets.script,match_state.projectiles,match_state.death_effects,match_state.impact_effects)
    for dead_index in rune_dead {remove_dead_unit(&match_state.world,&match_state.assets,dead_index,match_state.alive,match_state.hit_points,match_state.motions,match_state.assets.script,match_state.death_effects,match_state.impact_effects,match_state.attacks,match_state.orders,match_state.projectiles,&match_state.selected)}
    delete(rune_dead)
    fog_of_war_advance_temporary_vision(&match_state.fog)
    if match_state.ai_bin_available {
    	failed_players:=native_ai_profile_runtime_step(&match_state.ai_runtime,&match_state.world,match_state.offline_relationships,match_state.ai_bin,128)
    	if failed_players!=0 {
    		for player in 0..<8 {if (failed_players&(u8(1)<<u8(player)))!=0 {fmt.printf("AI profile for player %d failed and was disabled.\n",player)}}
    	}
    	issued:=native_ai_dispatch_profile_tick(&match_state.ai_runtime,&match_state.world,&match_state.assets,match_state.motions,match_state.alive,match_state.orders,match_state.attacks,&match_state.ai_dispatch_states,&match_state.ai_resume_states,match_state.offline_setup.statuses)
    	if issued>0 {fmt.printf("Native AI dispatched %d unit order(s).\n",issued)}
    }
    if match_state.simulation_tick%AI_ECONOMY_INTERVAL==0 {
        issued:=native_ai_economy_step(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,match_state.orders,match_state.attacks,match_state.construction,match_state.build_orders,match_state.harvest_orders,match_state.training_orders,match_state.research_orders,match_state.gold_mine_stock,match_state.tree_table,match_state.tree_table_ok,match_state.offline_setup.statuses,match_state)
    	if issued>0 {fmt.printf("Offline AI economy issued %d production or harvest order(s).\n",issued)}
    }
    _=match_acquire_combat_targets(match_state)
    for &effect in match_state.death_effects {
        if !effect.active {continue}
        tick_native_effect(match_state.assets.script,&effect)
    }
    for &effect in match_state.impact_effects {tick_native_effect(match_state.assets.script,&effect)}
    // A spawn can reallocate all entity slices. Resolve pointers anew on each
    // slot and visit only entities that existed when the dispatcher started.
    dispatch_count := len(match_state.motions)
    for index in 0..<dispatch_count {
        production_visit := false
        defer match_finish_production_slot(match_state,index,production_visit)
    	if !match_state.alive[index] { continue }
        m := &match_state.motions[index]
        if m.mine_entry_stage!=0 {match_tick_mine_entry(match_state,index);continue}
        if m.tanker_hold>0 {continue}
        if match_state.harvest_orders[index].exit_wait>0 {continue}
        if match_tick_tanker_navigation(match_state,index) || match_tick_ground_move(match_state,index) {continue}
    	attack:=&match_state.attacks[index]
        if attack.active && attack.demolish {prepare_demolition(match_state,index)}
        if attack.active && attack.wall {prepare_wall_attack(match_state,index)}
        if attack.active && attack.ground {prepare_ground_attack(match_state,index)}
        if attack.active && !attack.ground && !attack.demolish && !attack.wall {
    		if attack.target<0 || attack.target>=len(match_state.world.units) || !match_state.alive[attack.target] {
    			attack.active=false
    			delete(match_state.orders[index].path);match_state.orders[index]={}
    		} else {
    			target:=match_state.world.units[attack.target];tx,ty:=motion_tile_anchor(match_state.motions[attack.target],target,&match_state.assets)
    			if tx!=int(attack.target_x) || ty!=int(attack.target_y) {
                    // Native target caches survive a target move until exhausted,
                    // blocked or in range. Legacy approaches retain their replan rule.
                    if match_state.orders[index].native_target==0 {move_order_clear(&match_state.orders[index])}
                    attack.target_x=i16(tx);attack.target_y=i16(ty);attack.approach_planned=false
    			}
    			melee:=match_state.assets.rules[match_state.world.units[index].kind].weapon_type==0x1d
    			if !melee {
                    if unit_in_ground_target_attack_range(&match_state.world,&match_state.assets,match_state.world.units[index],m^,target,match_state.motions[attack.target]) {
    					if match_state.orders[index].active {delete(match_state.orders[index].path);match_state.orders[index]={}}
    					facing:=motion_facing_toward(int(match_state.motions[attack.target].x)-int(m.x),int(match_state.motions[attack.target].y)-int(m.y))
                        if m.state!=4 || m.direction!=facing {m.direction=facing;_=native_motion_start(match_state.assets.script,m,match_state.world.units[index].kind,4)}
    					attack.approach_planned=true
                    } else if attack.tactical!=.STAND_GROUND && !match_state.orders[index].active && !attack.approach_planned {
                        approach,reachable:=plan_attack_approach(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,index,attack.target,12 if attack.automatic else 9)
    					if reachable {delete(match_state.orders[index].path);match_state.orders[index]=approach;attack.approach_planned=true}
    				}
                } else if unit_in_ground_target_attack_range(&match_state.world,&match_state.assets,match_state.world.units[index],m^,target,match_state.motions[attack.target]) {
    				if match_state.orders[index].active {delete(match_state.orders[index].path);match_state.orders[index]={}}
    				facing:=motion_facing_toward(int(match_state.motions[attack.target].x)-int(m.x),int(match_state.motions[attack.target].y)-int(m.y))
                    if m.state!=4 || m.direction!=facing {m.direction=facing;_=native_motion_start(match_state.assets.script,m,match_state.world.units[index].kind,4)}
    				attack.approach_planned=true
                } else if attack.tactical!=.STAND_GROUND && !match_state.orders[index].active && !attack.approach_planned {
                    approach,reachable:=plan_attack_approach(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,index,attack.target,12 if attack.automatic else 9)
    				if reachable {delete(match_state.orders[index].path);match_state.orders[index]=approach;attack.approach_planned=true}
    			}
    		}
    	}
        if transport_kind(match_state.world.units[index].kind) && !match_transport_prepare_motion(match_state,index) {continue}
        if !match_point_prepare_motion(match_state,index) {continue}
    	order := &match_state.orders[index]
        if order.active && order.next < len(order.path) && !order.native_point && !(transport_kind(match_state.world.units[index].kind) && match_state.transport[index].route_step>0) {
    		point := order.path[order.next]
        if !move_point_clear(&match_state.world, &match_state.assets, match_state.motions, match_state.alive, index, int(point.x), int(point.y),int(order.movement_class) if order.custom_movement else -1) {
    			reroute_move_order(&match_state.world, &match_state.assets, match_state.motions, match_state.alive, index, order)
    		}
    	}
        tick_move_order(match_state.assets.script,m,match_state.world.units[index],&match_state.assets,&match_state.orders[index])
        if !match_point_admit_waypoint(match_state,index) {continue}
		for _ in 0..<NATIVE_STEADY_ANIMATION_VISITS {
    		state:=m.state
			result:Motion_Result
            timber:=match_state.harvest_orders[index].native_lumber && match_state.harvest_orders[index].phase==.Mining && match_state.harvest_orders[index].active
            if timber {result=native_motion_tick(match_state.assets.script,m,native_spell_motion_modifier(match_state.speed_modifiers[index]),false)}
            else {result=native_unit_motion_tick(match_state.assets.script,m,match_state.world.units[index].kind,native_spell_motion_modifier(match_state.speed_modifiers[index]),match_state.harvest_orders[index].cargo_flags&0x20!=0)}
            if timber && result.valid && result.checkpoint {match_lumber_work_checkpoint(match_state,index)}
            if result.valid && result.checkpoint {match_repair_work_checkpoint(match_state,index)}
    		if !result.valid {
    			fmt.eprintln("Invalid motion script state; resetting unit",index,"to idle.")
                _=native_motion_start(match_state.assets.script,m,match_state.world.units[index].kind,2)
    			continue
    		}
            if result.checkpoint {
                if match_state.training_orders[index].active {
                    production_visit=native_production_checkpoint(match_state.assets.script,m,match_state.world.units[index].kind,&match_state.training_orders[index].scheduled)
                } else if match_state.research_orders[index].active {
                    production_visit=native_production_checkpoint(match_state.assets.script,m,match_state.world.units[index].kind,&match_state.research_orders[index].scheduled)
                } else if m.state==5 && int(match_state.world.units[index].kind)<len(match_state.assets.rules) && match_state.assets.rules[match_state.world.units[index].kind].flags&0x20!=0 {
                    _=native_production_return_to_idle(match_state.assets.script,m,match_state.world.units[index].kind)
                }
            }
    		if result.events&MOTION_EVENT_NEUTRALIZE!=0 && native_apply_neutralize_callback(&match_state.world,&match_state.assets,match_state.alive,index) {
    			match_state.selected_flags[index]=false
    			if match_state.selected==index {match_state.selected=-1}
    		}
        if result.events&MOTION_EVENT_ORDER_ACTION!=0 && attack.active && attack.demolish {match_detonate_demolition(match_state,index);if !match_state.alive[index] {break}}
        if result.events&MOTION_EVENT_ORDER_ACTION!=0 && attack.active && attack.wall {wall_attack_action(match_state,index)}
        if result.events&MOTION_EVENT_ORDER_ACTION!=0 && attack.active && attack.ground {launch_ground_attack(match_state,index)}
        if result.events&MOTION_EVENT_ORDER_ACTION!=0 && attack.active && !attack.demolish && attack.target>=0 && attack.target<len(match_state.world.units) && match_state.alive[attack.target] {
    			// Order 45's invisibility ends when the target match_state.attacks.
    			native_spell_break_invisibility(match_state.invisibility_ticks,index)
    			weapon_type:=match_state.assets.rules[match_state.world.units[index].kind].weapon_type
    			attacker_levels:=native_player_upgrade_levels(&match_state.world,match_state.world.units[index].owner)
    			target_levels:=native_player_upgrade_levels(&match_state.world,match_state.world.units[attack.target].owner)
    			if weapon_type!=0x1d {
    			bloodlusted:=native_spell_damage_doubled(match_state.bloodlust_ticks,index)
    			payload:=native_projectile_payload_upgraded(&match_state.assets,match_state.world.units[index].kind,attacker_levels,bloodlusted) if weapon_type<len(PROJECTILE_CLASS_DAMAGE_MODE) && PROJECTILE_CLASS_DAMAGE_MODE[weapon_type]!=0 else int(native_base_damage_upgraded(&match_state.assets,match_state.world.units[index].kind,match_state.world.units[attack.target].kind,attacker_levels,target_levels,bloodlusted,&match_state.combat_rng))
    				target_motion:=match_state.motions[attack.target]
    				target_x:=int(target_motion.x)+int(native_random(&match_state.combat_rng)&7)-3
    				target_y:=int(target_motion.y)+int(native_random(&match_state.combat_rng)&7)-3
    				line:=projectile_line_init(int(m.x),int(m.y),target_x,target_y)
    				travel:=max(line.major,0)
    				water_flags:=projectile_goal_sqm_flags(&match_state.world,int(attack.target_x),int(attack.target_y))
    				// Attack match_state.orders in this viewer are user-issued; the native player-slot predicate is not modeled.
    				travel=max(travel,projectile_minimum_travel_pixels(weapon_type,water_flags,true))
    				animation_interval:=(travel+4)/5
    				slot:=native_pool_first_free_slot(match_state.projectiles,match_state.death_effects,match_state.impact_effects)
    				if slot>=0 {match_state.projectiles[slot]=Projectile{x=m.x,y=m.y,line=line,remaining_distance=travel,animation_interval=animation_interval,handler_state=2,native_flags=0x20,target=attack.target,attacker=index,weapon_type=weapon_type,aim_x=i16(target_x),aim_y=i16(target_y),damage=u8(min(255,payload)),active=true}}
                } else if unit_in_ground_target_attack_range(&match_state.world,&match_state.assets,match_state.world.units[index],m^,match_state.world.units[attack.target],match_state.motions[attack.target]) {
    				damage:=native_base_damage_upgraded(&match_state.assets,match_state.world.units[index].kind,match_state.world.units[attack.target].kind,attacker_levels,target_levels,native_spell_damage_doubled(match_state.bloodlust_ticks,index),&match_state.combat_rng)
                record_combat_aggressor(&match_state.world,&match_state.assets,match_state.alive,match_state.attacks,match_state.offline_setup.statuses,match_state.offline_relationships,attack.target,index)
    				if native_unit_damage_eligible(int(match_state.world.units[index].owner),int(match_state.world.units[attack.target].owner),0,native_spell_invulnerability_gate(match_state.unholy_armor_ticks,attack.target),damage,false,false,0) {
    					match_state.hit_points[attack.target]=max(0,match_state.hit_points[attack.target]-int(damage))
    					fmt.printf("Melee hit: #%d -> #%d for %d damage (%d HP left)\n",index,attack.target,damage,match_state.hit_points[attack.target])
    					if match_state.hit_points[attack.target]==0 {remove_dead_unit(&match_state.world,&match_state.assets,attack.target,match_state.alive,match_state.hit_points,match_state.motions,match_state.assets.script,match_state.death_effects,match_state.impact_effects,match_state.attacks,match_state.orders,match_state.projectiles,&match_state.selected)}
    				}
    			}
    		}
    		if result.events&MOTION_EVENT_SOUND!=0 {append(&match_state.sounds,Match_Sound{id=int(result.sound_id),source=index})}
    		if match_state.trace_script_events {trace_motion_events(index,match_state.world.units[index].kind,state,result)}
    	}
    }
    match_advance_transports(match_state)
    advance_human10_transport_tasks(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,match_state.orders,match_state.attacks,match_state.transport_tasks,match_state.passenger_carriers,match_state.passenger_delivered,match_state.campaign_local_player)
    advance_objective_capture_orders(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,match_state.orders,match_state.attacks,match_state.capture_targets,match_state.campaign_local_player,match_state.campaign_kind,match_state.campaign_mission)
    for &shot in match_state.projectiles {
    	if !shot.active {continue}
    	ballistic:=shot.weapon_type==1 || shot.weapon_type==2
        if !shot.ground && (shot.target<0 || shot.target>=len(match_state.world.units) || (!match_state.alive[shot.target] && !ballistic)) {shot.active=false;continue}
    	speed:=12
    	if shot.weapon_type>=0 && shot.weapon_type<len(PROJECTILE_CLASS_STEP) && PROJECTILE_CLASS_STEP[shot.weapon_type]>0 {speed=int(PROJECTILE_CLASS_STEP[shot.weapon_type])}
    	// Native projectile handlers run only at animation checkpoints. State 0
    	// first dispatches through updater 0 to select the weapon-class handler.
    	impact_resolved:=false
		for _ in 0..<NATIVE_STEADY_ANIMATION_VISITS {
    		state_before:=shot.visual.state
    		visual_result:=tick_projectile_visual(match_state.assets.script,&shot)
    		if !visual_result.valid {shot.active=false;break}
    		if !visual_result.checkpoint {continue}
    		if state_before==0 {continue}
    		if shot.update_class==6 {impact_resolved=true;break}
    		pulse:=false
    		transitioned:=false
    		if shot.update_class==7 {
    			transitioned,pulse=projectile_update_class7_step(&shot,speed,&match_state.combat_rng)
    		} else if shot.update_class==9 {
    			owner_flags:u8=0
    			if shot.attacker<0 || shot.attacker>=len(match_state.world.units) || !match_state.alive[shot.attacker] {owner_flags=1}
    			owner_motion:=Native_Motion{}
                if owner_flags==0 {owner_motion=match_state.motions[shot.attacker]}
    			transitioned,pulse=projectile_update_class9_step(&shot,int(owner_motion.x),int(owner_motion.y),owner_flags)
    		} else if shot.update_class==10 {
    			transitioned=projectile_update_class10_step(&shot,speed)
            if transitioned {shot.class10_rng_pending=shot.tail_ticks>0;_=native_map_wall_damage(&match_state.world,match_state.tree_table,match_state.demolition_tables,int(shot.x),int(shot.y),shot.damage,true)} else {_=native_random(&match_state.combat_rng)}
    		} else if shot.update_class==11 {
    			transitioned,pulse=projectile_update_class11_step(&shot)
    		} else if shot.update_class==12 {
                if (shot.tail_ticks&1)!=0 {apply_projectile_splash(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,match_state.hit_points,match_state.unholy_armor_ticks,match_state.death_effects,match_state.impact_effects,match_state.attacks,match_state.orders,match_state.projectiles,&match_state.selected,shot,&match_state.combat_rng,match_state.offline_setup.statuses,match_state.offline_relationships,match_state.tree_table,match_state.demolition_tables)}
    			transitioned,pulse=projectile_update_class12_step(&shot,&match_state.combat_rng)
    			pulse=false
    		} else if shot.update_class==5 {
    			projectile_update_class5_step(&shot)
    			shot.active=false
    		} else if shot.update_class==13 {
    			projectile_update_class13_step(&shot)
    		} else if shot.update_class==0 {
    			projectile_update_class0_step(&shot)
    		} else if shot.update_class==8 {
    			transitioned=projectile_update_class8_step(&shot,speed,&match_state.combat_rng)
    		} else if shot.update_class==2 {
    			transitioned=projectile_update_class2_step(&shot,speed,&match_state.combat_rng)
    		} else if shot.update_class==1 {
    			transitioned=projectile_update_class1_step(&shot,speed,&match_state.combat_rng)
    	} else {
    			dx,dy:=projectile_vector_step(&shot.line)
    			shot.x+=i16(dx*speed);shot.y+=i16(dy*speed)
    			shot.remaining_distance-=speed
    			transitioned=shot.remaining_distance<0
    			if transitioned {shot.update_class=6}
    		}
    		if shot.weapon_type==13 || shot.weapon_type==24 {shot.visual.frame=u8(shot.animation_frame)}
            if pulse {apply_projectile_splash(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,match_state.hit_points,match_state.unholy_armor_ticks,match_state.death_effects,match_state.impact_effects,match_state.attacks,match_state.orders,match_state.projectiles,&match_state.selected,shot,&match_state.combat_rng,match_state.offline_setup.statuses,match_state.offline_relationships,match_state.tree_table,match_state.demolition_tables)}
    		if transitioned {
    			start_projectile_visual_terminal(match_state.assets.script,&shot,PROJECTILE_TERMINAL_SCRIPT_STATE)
    			break
    		}
    		if !shot.active {break}
    	}
    	impacted:=impact_resolved
    	if impacted {
    		impact_shot:=shot
            apply_projectile_wall_impact(match_state,impact_shot)
            effect_kind:=u8(0)
            if impact_shot.weapon_type==13 || impact_shot.weapon_type==14 {effect_kind=0x15}
            else if impact_shot.weapon_type==24 || impact_shot.weapon_type==7 {effect_kind=0x1a}
            else if impact_shot.weapon_type==17 || impact_shot.weapon_type==18 {effect_kind=0x17}
            if effect_kind!=0 {spawn_native_effect(match_state.assets.script,match_state.impact_effects,match_state.death_effects,match_state.projectiles,Native_Motion{x=impact_shot.x,y=impact_shot.y},effect_kind)}
    		if shot.weapon_type==5 {
                apply_projectile_splash(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,match_state.hit_points,match_state.unholy_armor_ticks,match_state.death_effects,match_state.impact_effects,match_state.attacks,match_state.orders,match_state.projectiles,&match_state.selected,impact_shot,&match_state.combat_rng,match_state.offline_setup.statuses,match_state.offline_relationships)
    			if impact_shot.tail_ticks>0 {
    				impact_shot.tail_ticks-=1
    				slot:=native_pool_first_free_slot(match_state.projectiles,match_state.death_effects,match_state.impact_effects)
    				if slot>=0 {projectile_update_class10_child(impact_shot,&match_state.projectiles[slot],&match_state.combat_rng)}
    			}
    			if impact_shot.class10_rng_pending {_=native_random(&match_state.combat_rng)}
    		} else if shot.weapon_type==6 {
    			// The timed-area handler already applied its last live splash.
    		} else if shot.weapon_type==FLAME_SHIELD_RING_CLASS {
    			// Updater 9 is a persistent owner-orbit area effect, not a direct hit.
    		} else if shot.weapon_type==12 {
    			// Class 12 applies splash before movement, on odd timer values.
    		} else if shot.weapon_type<len(PROJECTILE_CLASS_DAMAGE_MODE) && PROJECTILE_CLASS_DAMAGE_MODE[shot.weapon_type]!=0 {
                apply_projectile_splash(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,match_state.hit_points,match_state.unholy_armor_ticks,match_state.death_effects,match_state.impact_effects,match_state.attacks,match_state.orders,match_state.projectiles,&match_state.selected,impact_shot,&match_state.combat_rng,match_state.offline_setup.statuses,match_state.offline_relationships)
            } else if impact_shot.target>=0 && impact_shot.target<len(match_state.world.units) && match_state.alive[impact_shot.target] {
                record_combat_aggressor(&match_state.world,&match_state.assets,match_state.alive,match_state.attacks,match_state.offline_setup.statuses,match_state.offline_relationships,impact_shot.target,impact_shot.attacker)
                if native_unit_damage_eligible(int(match_state.world.units[impact_shot.attacker].owner),int(match_state.world.units[impact_shot.target].owner),0,native_spell_invulnerability_gate(match_state.unholy_armor_ticks,impact_shot.target),impact_shot.damage,false,false,0) {
    			match_state.hit_points[impact_shot.target]=max(0,match_state.hit_points[impact_shot.target]-int(impact_shot.damage))
    			fmt.printf("Projectile hit: #%d -> #%d for %d damage (%d HP left)\n",impact_shot.attacker,impact_shot.target,impact_shot.damage,match_state.hit_points[impact_shot.target])
    			if match_state.hit_points[impact_shot.target]==0 {remove_dead_unit(&match_state.world,&match_state.assets,impact_shot.target,match_state.alive,match_state.hit_points,match_state.motions,match_state.assets.script,match_state.death_effects,match_state.impact_effects,match_state.attacks,match_state.orders,match_state.projectiles,&match_state.selected)}
    		}
            }
    		shot.active=false
    	}
    }
    resumed:=native_ai_resume_strategic_orders(&match_state.world,&match_state.assets,match_state.motions,match_state.alive,match_state.orders,match_state.attacks,match_state.build_orders,match_state.harvest_orders,match_state.ai_resume_states,match_state.offline_setup.statuses)
    if resumed>0 {fmt.printf("Offline AI resumed %d strategic movement order(s) after combat.\n",resumed)}
    for &state,index in match_state.construction {
    	if !match_state.alive[index] || !state.active || state.complete {continue}
    	kind:=match_state.world.units[index].kind
    	rule:=match_state.assets.rules[kind]
    	state.hp=i16(match_state.hit_points[index])
    	if native_construction_tick(&state,rule.max_hp,rule.construction_rate,false) {
    		fmt.printf("Construction complete: unit #%d kind %d\n",index,kind)
    	}
        match_state.hit_points[index]=int(state.hp)
        if state.complete && native_wall_kind(kind) {_=match_complete_wall(match_state,index)}
    }
    // Saved games from earlier Arena builds may retain completed wall entities.
    // Convert them once without charging resources or repeating construction.
    for unit,index in match_state.world.units {if native_wall_kind(unit.kind) {_=match_complete_wall(match_state,index)}}
    match_release_completed_builders(match_state)
    restore_destroyed_oil_platform_patches(match_state)
    match_transport_loss_cleanup(match_state)
    match_sync_mine_frames(match_state)
    match_sync_oil_platform_frames(match_state)
}

// 004ee380 recreates the underlying oil patch when a platform is destroyed
// with oil remaining. Reuse the hidden source patch where possible.
restore_destroyed_oil_platform_patches :: proc(m: ^Match_State) {
    initial_count:=len(m.world.units)
    changed:=false
    for index in 0..<initial_count {
        unit:=m.world.units[index]
        if !oil_platform_kind(unit.kind) || index>=len(m.alive) || m.alive[index] || index>=len(m.gold_mine_stock) || m.gold_mine_stock[index]<=0 {continue}
        patch:=-1
        competing_platform:=false
        for candidate,other in m.world.units {
            if candidate.x!=unit.x || candidate.y!=unit.y {continue}
            if oil_platform_kind(candidate.kind) && other<len(m.alive) && m.alive[other] {competing_platform=true;break}
            if candidate.kind==93 && other<len(m.alive) {patch=other}
        }
        if competing_platform {continue}
        if patch<0 {
            replacement:=Placed_Unit{x=unit.x,y=unit.y,kind=93,owner=15}
            m.world.units=append_value(Placed_Unit,m.world.units,replacement)
            patch=len(m.world.units)-1
            match_grow_entity_state(m)
            m.motions[patch]=initialize_unit_motion(&m.assets,replacement)
            m.render_order=append_value(int,m.render_order,0)
        }
        m.alive[patch]=true
        if len(m.assets.rules)>93 {m.hit_points[patch]=m.assets.rules[93].max_hp}
        m.gold_mine_stock[patch]=m.gold_mine_stock[index]
        m.gold_mine_stock[index]=0
        changed=true
    }
    if changed {m.render_order_count=initialize_native_draw_order(m.render_order,m.motions)}
}

match_finish_production_slot :: proc(match_state: ^Match_State, index: int, visited: bool) {
    if !visited && match_state.alive[index] {return}
    if match_state.training_orders[index].active {
        count := len(match_state.world.units)
        advance_training_order(&match_state.world,&match_state.assets,&match_state.motions,&match_state.alive,&match_state.hit_points,&match_state.orders,&match_state.attacks,&match_state.construction,&match_state.build_orders,&match_state.harvest_orders,&match_state.gold_mine_stock,&match_state.training_orders,&match_state.render_order,&match_state.render_order_count,index,visited)
        if len(match_state.world.units) != count {match_grow_entity_state(match_state)}
    } else if match_state.research_orders[index].active {
        advance_research_order(&match_state.world,&match_state.assets,match_state.alive,match_state.hit_points,match_state.motions,match_state.research_orders,index,visited)
    }
    if visited && match_state.alive[index] && !match_state.training_orders[index].active && !match_state.research_orders[index].active && match_state.motions[index].state==5 {
        _=native_production_return_to_idle(match_state.assets.script,&match_state.motions[index],match_state.world.units[index].kind)
    }
}

// Production and spells append units. Bring every parallel state array up to
// date before any script, AI or command can index a newly created entity.
match_grow_entity_state :: proc(m: ^Match_State) {
    n:=len(m.world.units)
    for len(m.motions)<n {m.motions=append_value(Native_Motion,m.motions,Native_Motion{})}
    for len(m.speed_modifiers)<n {m.speed_modifiers=append_value(int,m.speed_modifiers,0)}
    for len(m.bloodlust_ticks)<n {m.bloodlust_ticks=append_value(int,m.bloodlust_ticks,0)}
    for len(m.invisibility_ticks)<n {m.invisibility_ticks=append_value(int,m.invisibility_ticks,0)}
    for len(m.flame_shield_ticks)<n {m.flame_shield_ticks=append_value(int,m.flame_shield_ticks,0)}
    for len(m.unholy_armor_ticks)<n {m.unholy_armor_ticks=append_value(int,m.unholy_armor_ticks,0)}
    for len(m.orders)<n {m.orders=append_value(Move_Order,m.orders,Move_Order{})}
    for len(m.attacks)<n {m.attacks=append_value(Attack_Order,m.attacks,Attack_Order{})}
    for len(m.ai_dispatch_states)<n {m.ai_dispatch_states=append_value(Ai_Unit_Order_State,m.ai_dispatch_states,Ai_Unit_Order_State{})}
    for len(m.ai_resume_states)<n {m.ai_resume_states=append_value(Ai_Strategic_Resume_State,m.ai_resume_states,Ai_Strategic_Resume_State{})}
    for len(m.alive)<n {m.alive=append_value(bool,m.alive,false)}
    for len(m.hit_points)<n {m.hit_points=append_value(int,m.hit_points,0)}
    for len(m.mana)<n {
        kind:=unit_base_kind(m.world.units[len(m.mana)].kind)
        initial:=0
        if int(kind)<len(m.assets.rules) {initial=m.assets.rules[kind].initial_mana}
        m.mana=append_value(int,m.mana,initial)
    }
    for len(m.mana_regen_timer)<n {
        kind:=unit_base_kind(m.world.units[len(m.mana_regen_timer)].kind)
        timer:=0
        if int(kind)<len(m.assets.rules) && m.assets.rules[kind].flags&0x20000!=0 {timer=NATIVE_MANA_REGEN_FIRST_TICK}
        m.mana_regen_timer=append_value(int,m.mana_regen_timer,timer)
    }
    for len(m.selected_flags)<n {m.selected_flags=append_value(bool,m.selected_flags,false)}
    for len(m.construction)<n {m.construction=append_value(Construction_State,m.construction,Construction_State{})}
    for len(m.build_orders)<n {m.build_orders=append_value(Build_Order,m.build_orders,Build_Order{})}
    for len(m.harvest_orders)<n {m.harvest_orders=append_value(Harvest_Order,m.harvest_orders,Harvest_Order{})}
    for len(m.capture_targets)<n {m.capture_targets=append_value(int,m.capture_targets,-1)}
    for len(m.transport)<n {m.transport=append_value(Transport_State,m.transport,Transport_State{})}
    for len(m.transport_tasks)<n {m.transport_tasks=append_value(int,m.transport_tasks,-1)}
    for len(m.passenger_carriers)<n {m.passenger_carriers=append_value(int,m.passenger_carriers,-1)}
    for len(m.passenger_delivered)<n {m.passenger_delivered=append_value(bool,m.passenger_delivered,false)}
    for len(m.training_orders)<n {m.training_orders=append_value(Training_Order,m.training_orders,Training_Order{})}
    for len(m.research_orders)<n {m.research_orders=append_value(Research_Order,m.research_orders,Research_Order{})}
    for len(m.gold_mine_stock)<n {m.gold_mine_stock=append_value(int,m.gold_mine_stock,0)}
    for len(m.raised_corpse_used)<n {m.raised_corpse_used=append_value(bool,m.raised_corpse_used,false)}
}
