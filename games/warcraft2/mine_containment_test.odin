package warcraft2
import "core:testing"
import "core:encoding/json"

mine_test_match :: proc() -> Match_State {
 m:=point_test_match()
 m.assets.rules[2].flags=0x101;m.assets.rules[2].vision_range=6
 m.assets.rules[92]={kind=92,flags=0x20,footprint_w=3,footprint_h=3,max_hp=1000,vision_range=3}
 m.world.units[8]={kind=92,owner=15,x=12,y=8};m.alive[8]=true;m.hit_points[8]=1000;m.gold_mine_stock[8]=20
 m.motions[8]={x=12*32+48,y=8*32+48,state=2}
 m.harvest_orders[1]={active=true,source=.Gold,phase=.To_Mine,mine=8,depot=-1}
 m.motions[1]={x=11*32+16,y=9*32+16,state=2};m.selected=1;m.selected_flags[1]=true
 return m
}

@(test)
mine_entry_removes_map_presence_without_retiring_the_worker :: proc(t:^testing.T) {
 m:=mine_test_match();defer transport_test_destroy(&m)
 counts,conditions:=m.world.ai_unit_kind_counts,m.world.ai_condition_counters
 hp:=m.hit_points[1]
 match_advance_gold_harvest(&m);match_sync_mine_frames(&m)
 testing.expect(t,!m.alive[1] && match_mine_contained(&m,1) && match_unit_living(&m,1) && m.hit_points[1]==hp && m.harvest_orders[1].work_ticks==150 && m.harvest_orders[1].cargo_flags==0xa0 && m.gold_mine_stock[8]==19)
 testing.expect(t,!m.selected_flags[1] && m.selected==-1 && m.world.ai_unit_kind_counts==counts && m.world.ai_condition_counters==conditions && m.motions[8].frame==1)
 x,y:=motion_tile_anchor(m.motions[1],m.world.units[1],&m.assets)
 testing.expect(t,x==12 && y==8)
}

@(test)
contained_mining_advances_then_exits_and_waits_without_a_depot :: proc(t:^testing.T) {
 m:=mine_test_match();defer transport_test_destroy(&m)
 match_advance_gold_harvest(&m)
 for _ in 0..<149 {match_advance_gold_harvest(&m)}
 testing.expect(t,match_mine_contained(&m,1) && m.harvest_orders[1].work_ticks==1 && m.gold_mine_stock[8]==19)
 match_advance_gold_harvest(&m);match_sync_mine_frames(&m)
 testing.expect(t,m.alive[1] && !m.harvest_orders[1].inside_mine && m.harvest_orders[1].phase==.Wait_Depot && m.harvest_orders[1].exit_wait==25 && m.harvest_orders[1].cargo_flags==0xa0 && m.motions[8].frame==0)
 x,y:=motion_tile_anchor(m.motions[1],m.world.units[1],&m.assets)
 testing.expect(t,x<12 || x>=15 || y<8 || y>=11,"The exit must be outside the native 3x3 mine rectangle")
}

@(test)
miners_exit_to_a_native_depot_route_after_the_contained_wait :: proc(t:^testing.T) {
 m:=mine_test_match();defer transport_test_destroy(&m)
 m.assets.rules[74]={kind=74,flags=0x1020,footprint_w=4,footprint_h=4}
 m.world.units[9]={kind=74,owner=0,x=3,y=3};m.motions[9]={x=3*32+64,y=3*32+64};m.alive[9]=true
 match_advance_gold_harvest(&m);m.harvest_orders[1].work_ticks=1
 match_advance_gold_harvest(&m)
 testing.expect(t,m.alive[1] && !m.harvest_orders[1].inside_mine && m.harvest_orders[1].exit_wait==25 && m.orders[1].native_order==24 && m.orders[1].native_pending && m.harvest_orders[1].depot==9)
 remaining:=m.harvest_orders[1].exit_wait
 match_advance_gold_harvest(&m)
 testing.expect(t,m.harvest_orders[1].exit_wait==remaining && m.orders[1].native_pending,"Only match visits consume the exit wait; the economy callback cannot move the worker early")
}

@(test)
fully_blocked_mine_exits_retire_the_worker_once :: proc(t:^testing.T) {
 m:=mine_test_match();defer transport_test_destroy(&m)
 match_advance_gold_harvest(&m);m.harvest_orders[1].work_ticks=1
 for &flag in m.world.terrain_flags {flag=0x100}
 match_advance_gold_harvest(&m)
 testing.expect(t,!m.alive[1] && m.hit_points[1]==0 && !match_mine_contained(&m,1) && !match_unit_living(&m,1) && !m.harvest_orders[1].active && m.raised_corpse_used[1])
 counts:=m.world.ai_unit_kind_counts
 match_advance_gold_harvest(&m)
 testing.expect(t,m.world.ai_unit_kind_counts==counts,"Retirement cannot be applied again on the next update")
}

@(test)
depleted_mines_release_reserved_hidden_loads :: proc(t:^testing.T) {
 m:=mine_test_match();defer transport_test_destroy(&m)
 m.gold_mine_stock[8]=1
 match_advance_gold_harvest(&m)
 testing.expect(t,!m.alive[8] && match_mine_contained(&m,1) && m.harvest_orders[1].work_ticks==0)
 match_advance_gold_harvest(&m)
 testing.expect(t,m.alive[1] && m.harvest_orders[1].cargo_flags==0xa0 && !m.harvest_orders[1].inside_mine && m.gold_mine_stock[8]==0)
}

@(test)
contained_workers_grant_mine_vision_without_becoming_visible_entities :: proc(t:^testing.T) {
 m:=mine_test_match();defer transport_test_destroy(&m)
 match_advance_gold_harvest(&m)
 fog:=fog_of_war_create(m.world.width,m.world.height);defer fog_of_war_destroy(&fog)
 fog_of_war_update(&fog,&m.world,&m.assets,m.motions,m.alive,0,m.construction,m.harvest_orders)
 testing.expect(t,fog_tile_visible(&fog,13,9) && !fog_tile_visible(&fog,4,8) && !m.alive[1],"Mine vision is centered on the building, rather than the worker's old position")
}

@(test)
contained_save_metadata_roundtrips_and_rejects_forged_presence :: proc(t:^testing.T) {
 m:=mine_test_match();defer transport_test_destroy(&m)
 match_advance_gold_harvest(&m)
 fog_of_war_destroy(&m.fog);m.fog=fog_of_war_create(m.world.width,m.world.height)
 shots:=make([]Projectile,PROJECTILE_POOL_CAPACITY);defer delete(shots)
 deaths:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(deaths)
 impacts:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(impacts)
 runes:=make([]Rune_Trap,RUNE_TRAP_CAPACITY);defer delete(runes)
 source:=Game_Save{version=GAME_SAVE_VERSION,map_path="mine-fixture.wcamap",world=m.world,motions=m.motions,speed_modifiers=m.speed_modifiers,bloodlust_ticks=m.bloodlust_ticks,invisibility_ticks=m.invisibility_ticks,flame_shield_ticks=m.flame_shield_ticks,unholy_armor_ticks=m.unholy_armor_ticks,orders=m.orders,attacks=m.attacks,ai_dispatch_states=m.ai_dispatch_states,ai_resume_states=m.ai_resume_states,alive=m.alive,hit_points=m.hit_points,mana=m.mana,mana_regen_timer=m.mana_regen_timer,selected_flags=m.selected_flags,construction=m.construction,build_orders=m.build_orders,harvest_orders=m.harvest_orders,capture_targets=m.capture_targets,transport=m.transport,transport_tasks=m.transport_tasks,passenger_carriers=m.passenger_carriers,passenger_delivered=m.passenger_delivered,training_orders=m.training_orders,research_orders=m.research_orders,raised_corpse_used=m.raised_corpse_used,gold_mine_stock=m.gold_mine_stock,projectiles=shots,death_effects=deaths,impact_effects=impacts,rune_traps=runes,fog=m.fog,selected=m.selected,zoom=24}
 testing.expect(t,game_save_validate(&source))
 raw,err:=json.marshal(source);if !testing.expect(t,err==nil) {return};defer delete(raw)
 restored:Game_Save;if !testing.expect(t,json.unmarshal(raw,&restored)==nil) {return};defer game_save_destroy(&restored)
 restored.owns_map_path=true
 testing.expect(t,game_save_validate(&restored))
 loaded:=Match_State{world=restored.world,assets=m.assets,motions=restored.motions,alive=restored.alive,hit_points=restored.hit_points,orders=restored.orders,attacks=restored.attacks,build_orders=restored.build_orders,harvest_orders=restored.harvest_orders,gold_mine_stock=restored.gold_mine_stock,selected_flags=restored.selected_flags,selected=restored.selected}
 match_advance_gold_harvest(&loaded)
 testing.expect(t,!loaded.alive[1] && loaded.harvest_orders[1].work_ticks==149 && loaded.gold_mine_stock[8]==19)
 restored.alive[1]=true;testing.expect(t,!game_save_mine_containment_valid(&restored));restored.alive[1]=false
 restored.version=18;testing.expect(t,!game_save_mine_containment_valid(&restored));restored.version=19
 restored.passenger_carriers[1]=0;testing.expect(t,!game_save_mine_containment_valid(&restored));restored.passenger_carriers[1]=-1
 restored.harvest_orders[1].inside_mine=false;restored.alive[1]=true;restored.version=18
 testing.expect(t,game_save_mine_containment_valid(&restored),"Earlier visible-mining saves retain readable defaults")
}

@(test)
contained_miners_remain_in_campaign_counts_but_not_occupancy_or_targets :: proc(t:^testing.T) {
 m:=mine_test_match();defer transport_test_destroy(&m)
 match_advance_gold_harvest(&m)
 sqm:=movement_live_sqm(&m.world,&m.assets,m.motions,m.alive);defer delete(sqm)
 testing.expect(t,sqm[9*128+11]&0x100==0,"The worker's old map cell must be free")
 targets,ids:=match_target_entities(&m)
 hidden:=false;for target,i in targets {if ids[i]==1 {hidden=target.status!=0}}
 testing.expect(t,hidden)
 hostile:[16]bool
 status:=campaign_objective_status_with_transport_cargo(&m.world,&m.assets,m.alive,m.construction,m.motions,hostile,m.passenger_carriers,m.passenger_delivered,0,1,0,m.harvest_orders)
 visible:=make([]bool,len(m.alive),context.temp_allocator);copy(visible,m.alive);visible[1]=true
 reference:=campaign_objective_status_with_motions(&m.world,&m.assets,visible,m.construction,m.motions,hostile,0,1,0)
 testing.expect(t,status.living_units==reference.living_units && status.living_units>0)
}

@(test)
multiple_miners_keep_the_busy_frame_and_reserve_distinct_exits :: proc(t:^testing.T) {
 m:=mine_test_match();defer transport_test_destroy(&m)
 m.world.units[3]={kind=2,owner=0,x=11,y=10};m.motions[3]={x=11*32+16,y=10*32+16};m.alive[3]=true;m.hit_points[3]=30
 m.harvest_orders[3]={active=true,source=.Gold,phase=.To_Mine,mine=8,depot=-1}
 match_advance_gold_harvest(&m);match_sync_mine_frames(&m)
 testing.expect(t,match_mine_contained(&m,1) && match_mine_contained(&m,3) && m.gold_mine_stock[8]==18 && m.motions[8].frame==1)
 m.harvest_orders[1].work_ticks=1;match_advance_gold_harvest(&m);match_sync_mine_frames(&m)
 testing.expect(t,m.alive[1] && match_mine_contained(&m,3) && m.motions[8].frame==1)
 m.harvest_orders[3].work_ticks=1;match_advance_gold_harvest(&m);match_sync_mine_frames(&m)
 x1,y1:=motion_tile_anchor(m.motions[1],m.world.units[1],&m.assets);x3,y3:=motion_tile_anchor(m.motions[3],m.world.units[3],&m.assets)
 testing.expect(t,m.alive[3] && (x1!=x3 || y1!=y3) && m.motions[8].frame==0)
}

@(test)
exit_wait_is_consumed_by_match_visits_before_route_planning :: proc(t:^testing.T) {
 m:=mine_test_match();defer transport_test_destroy(&m)
 m.assets.rules[74]={kind=74,flags=0x1020,footprint_w=4,footprint_h=4}
 m.world.units[9]={kind=74,owner=0,x=3,y=3};m.motions[9]={x=3*32+64,y=3*32+64};m.alive[9]=true
 match_advance_gold_harvest(&m);m.harvest_orders[1].work_ticks=1;match_advance_gold_harvest(&m)
 before:=m.motions[1]
 for _ in 0..<24 {match_step(&m)}
 testing.expect(t,m.harvest_orders[1].exit_wait==1 && m.orders[1].native_pending && m.motions[1].x==before.x && m.motions[1].y==before.y)
 match_step(&m)
 testing.expect(t,m.harvest_orders[1].exit_wait==0 && !m.orders[1].native_pending)
}
