package warcraft2

import "core:testing"
import "core:os"
import "core:strings"

@(test)
training_observes_ground_reservations_in_slot_order :: proc(t: ^testing.T) {
    for race in 0..<2 {
        for scenario in 0..<4 {
            mover := scenario % 2
            reload := scenario >= 2
            producer := 1-mover
            m := point_test_match()
            defer transport_test_destroy(&m)
            // Supply a walk script with an initial checkpoint, one displacement
            // and its final checkpoint. Both entities are due on this update.
            script: [512]u8
            item, building := u8(race), u8(60+race)
            script[int(item)*2]=160
            script[int(building)*2]=160
            script[160+2*2]=200
            script[160+3*2]=210
            script[160+5*2]=220
            script[211],script[212]=5,32
            m.assets.script=script[:]
            m.assets.rules[item]={kind=race, footprint_w=1, footprint_h=1, gold_cost=600, max_hp=60}
            m.assets.rules[building]={kind=int(building), footprint_w=3, footprint_h=3, flags=0x20}
            for &flag in m.world.terrain_flags {flag=0x80}
            for x in 7..=8 {m.world.terrain_flags[9*m.world.width+x]=1}
            m.world.units[mover]={kind=item,x=8,y=9}
            m.world.units[producer]={kind=building,x=14,y=14}
            m.alive[mover],m.alive[producer]=true,true
            m.motions[mover]=initialize_unit_motion(&m.assets,m.world.units[mover])
            m.motions[producer]=initialize_unit_motion(&m.assets,m.world.units[producer])
            _=native_motion_start(m.assets.script,&m.motions[producer],building,5)
            m.training_orders[producer]={item=item,active=true,scheduled=true,progress=2,duration=2}
            m.orders[mover]={active=true,native_point=true,native_order=3,native_goal_x=7,native_goal_y=9}
            m.world.player_resources[0].gold=9400
            before:=len(m.world.units)
            if reload { m.motions[producer].wait = 2 }
            match_step(&m)
            testing.expect_value(t,m.motions[mover].x,i16(8*32+16))
            testing.expect(t,m.motions[mover].ground_step && m.motions[mover].ground_x==7)
            testing.expect(t,ground_step_valid(m.motions[mover],m.world.width,m.world.height))
            if reload {
                testing.expect(t,m.training_orders[producer].active)
                if !roundtrip_training_reservation(t,&m) {return}
                match_step(&m)
                testing.expect(t,!m.training_orders[producer].active && !m.motions[mover].ground_step)
                testing.expect_value(t,m.motions[mover].x,i16(7*32+16))
                if !testing.expect(t,len(m.world.units)==before+1) {return}
                testing.expect_value(t,m.world.units[before],Placed_Unit{kind=item,x=8,y=9})
                match_step(&m)
                testing.expect_value(t,len(m.world.units),before+1)
                testing.expect_value(t,m.world.player_resources[0].gold,9400)
                continue
            }
            testing.expect_value(t,len(m.world.units),before+int(mover==0))
            testing.expect_value(t,m.world.player_resources[0].gold,9400 if mover==0 else 10000)
            if len(m.world.units)>before {
                testing.expect_value(t,m.world.units[before],Placed_Unit{kind=item,x=8,y=9})
            }
            m.selected_flags[mover]=true
            _=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0)
            match_step(&m)
            testing.expect(t,!m.motions[mover].ground_step && !m.orders[mover].active)
            testing.expect_value(t,m.motions[mover].x,i16(7*32+16))
        }
    }
}


roundtrip_training_reservation :: proc(t: ^testing.T, m: ^Match_State) -> bool {
    shots: [PROJECTILE_POOL_CAPACITY]Projectile
    deaths, impacts: [PROJECTILE_POOL_CAPACITY]Death_Effect
    runes: [RUNE_TRAP_CAPACITY]Rune_Trap
    fog := fog_of_war_create(m.world.width,m.world.height)
    defer fog_of_war_destroy(&fog)
    save := Game_Save{
        version=GAME_SAVE_VERSION,map_path="training-exit.wcamap",world=m.world,
        motions=m.motions,orders=m.orders,attacks=m.attacks,alive=m.alive,hit_points=m.hit_points,
        speed_modifiers=m.speed_modifiers,bloodlust_ticks=m.bloodlust_ticks,invisibility_ticks=m.invisibility_ticks,
        flame_shield_ticks=m.flame_shield_ticks,unholy_armor_ticks=m.unholy_armor_ticks,
        ai_dispatch_states=m.ai_dispatch_states,ai_resume_states=m.ai_resume_states,
        mana=m.mana,mana_regen_timer=m.mana_regen_timer,selected_flags=m.selected_flags,
        construction=m.construction,build_orders=m.build_orders,harvest_orders=m.harvest_orders,
        capture_targets=m.capture_targets,transport=m.transport,transport_tasks=m.transport_tasks,
        passenger_carriers=m.passenger_carriers,passenger_delivered=m.passenger_delivered,
        training_orders=m.training_orders,research_orders=m.research_orders,
        raised_corpse_used=m.raised_corpse_used,gold_mine_stock=m.gold_mine_stock,
        projectiles=shots[:],death_effects=deaths[:],impact_effects=impacts[:],rune_traps=runes[:],
        fog=fog,selected=m.selected,zoom=24,simulation_tick=m.simulation_tick,
    }
    file, err := os.create_temp_file("", "training-exit-*.w2save")
    if !testing.expect(t,err==nil) {return false}
    path := strings.clone(os.name(file))
    _=os.close(file)
    defer { _=os.remove(path); delete(path) }
    if !testing.expect(t,game_save_write(path,&save)) {return false}
    restored, ok := game_save_load(path)
    if !testing.expect(t,ok) {return false}
    defer game_save_destroy(&restored)
    m.world,restored.world=restored.world,m.world
    m.motions,restored.motions=restored.motions,m.motions
    m.orders,restored.orders=restored.orders,m.orders
    m.training_orders,restored.training_orders=restored.training_orders,m.training_orders
    m.simulation_tick=restored.simulation_tick
    return true
}

@(test)
ground_move_contention_with_mid_step_commands :: proc(t: ^testing.T) {
    for redirect in ([2]bool{false,true}) {
        m := point_test_match()
        defer transport_test_destroy(&m)
        script: [256]u8
        script[4] = 100
        script[104],script[106] = 120,130
        script[121],script[122] = 3,120
        script[131],script[132] = 5,32
        script[134],script[135] = 3,131
        m.assets.script = script[:]

        for i in 0..<2 {
            unit := Placed_Unit{kind=2,x=u16(4+i*2),y=8}
            m.world.units[i] = unit
            m.motions[i] = initialize_unit_motion(&m.assets,unit)
            m.alive[i] = true
            path := make([]Move_Point,1)
            path[0] = {5,8}
            m.orders[i] = {active=true,native_point=true,native_order=3,native_goal_x=5,native_goal_y=8,path=path}
        }
        match_step(&m)
        testing.expect(t,m.motions[0].ground_step && m.motions[0].ground_x==5)
        testing.expect(t,!m.motions[1].ground_step && m.motions[0].x==4*32+16)

        if redirect {
            order, ok := player_point_move_route(&m.world,&m.assets,m.motions,m.alive,0,5,9)
            if !testing.expect(t,ok) {return}
            move_order_clear(&m.orders[0])
            m.orders[0] = order
        } else {
            m.selected_flags[0] = true
            _=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0)
        }

        match_step(&m)
        testing.expect_value(t,m.motions[0].x,i16(5*32+16))
        testing.expect_value(t,m.motions[0].y,i16(8*32+16))
        for _ in 0..<50 {
            match_step(&m)
            x0,y0 := motion_tile_anchor(m.motions[0],m.world.units[0],&m.assets)
            x1,y1 := motion_tile_anchor(m.motions[1],m.world.units[1],&m.assets)
            testing.expect(t,x0!=x1 || y0!=y1,"Two units must never own the same ground tile")
        }
        testing.expect_value(t,m.motions[0].y,i16((9 if redirect else 8)*32+16))
        testing.expect(t,!m.orders[0].active && !m.motions[0].ground_step)
        if redirect {
            // Reissue after the winner vacates the formerly contested tile.
            order, ok := player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,5,8)
            if !testing.expect(t,ok) {return}
            move_order_clear(&m.orders[1])
            m.orders[1] = order
            for _ in 0..<20 {match_step(&m)}
            testing.expect_value(t,m.motions[1].x,i16(5*32+16))
            testing.expect_value(t,m.motions[1].y,i16(8*32+16))
        }
    }
}

@(test)
ground_move_replans_when_blocker_leaves_before_retry :: proc(t: ^testing.T) {
    for clears_early in ([2]bool{true,false}) {
        m := point_test_match()
        defer transport_test_destroy(&m)
        script: [256]u8
        script[4] = 100
        script[104],script[106] = 120,130
        script[121],script[122] = 3,120
        script[131],script[132] = 5,32
        script[134],script[135] = 3,131
        m.assets.script = script[:]
        for &flag in m.world.terrain_flags {flag=0x80}
        for x in 4..=9 {m.world.terrain_flags[8*m.world.width+x]=1}
        for i in 0..<2 {
            m.world.units[i]={kind=2,x=u16(4+2*i),y=8}
            m.motions[i]=initialize_unit_motion(&m.assets,m.world.units[i])
        }
        m.alive[0],m.alive[1]=true,false
        order, ok := player_point_move_route(&m.world,&m.assets,m.motions,m.alive,0,8,8)
        if !testing.expect(t,ok) {return}
        m.orders[0]=order
        for _ in 0..<20 {
            if m.motions[0].ground_step {break}
            match_step(&m)
        }
        if !testing.expect(t,m.motions[0].ground_step && m.motions[0].ground_x==5) {return}
        // Introduce the blocker after route planning and the first reservation.
        m.alive[1]=true
        match_step(&m)
        testing.expect_value(t,m.motions[0].x,i16(5*32+16))
        testing.expect(t,!m.motions[0].ground_step && m.orders[0].active && m.orders[0].native_failures==1)

        if !clears_early {
            for _ in 0..<20 {match_step(&m)}
            testing.expect(t,!m.orders[0].active)
        }
        // Relocate the blocker before or after the original order expires.
        m.world.units[1].x=9
        m.motions[1]=initialize_unit_motion(&m.assets,m.world.units[1])
        for _ in 0..<30 {
            match_step(&m)
            x,y:=motion_tile_anchor(m.motions[0],m.world.units[0],&m.assets)
            testing.expect(t,x!=9 || y!=8)
        }
        testing.expect_value(t,m.motions[0].x,i16((8 if clears_early else 5)*32+16))
        testing.expect(t,!m.orders[0].active && !m.motions[0].ground_step)
    }
}
