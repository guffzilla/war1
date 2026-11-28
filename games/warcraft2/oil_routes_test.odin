package warcraft2
import "core:testing"
import "core:encoding/json"

oil_route_test_match :: proc() -> Match_State {
 m:=oil_work_test_match(false,true,true)
 m.world.units[1].x,m.world.units[1].y=4,8;m.motions[1].x,m.motions[1].y=4*32+16,8*32+16
 m.world.units[4].x,m.world.units[4].y=110,8;m.motions[4].x,m.motions[4].y=110*32+48,8*32+48
 m.harvest_orders[1]={}
 return m
}

@(test)
oil_source_approach_consumes_coarse_caches_before_one_reservation :: proc(t:^testing.T) {
 m:=oil_route_test_match();defer transport_test_destroy(&m)
 testing.expect(t,start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4))
 testing.expect(t,m.orders[1].native_order==23 && m.orders[1].native_target==5 && m.orders[1].native_pending)
 testing.expect(t,harvest_route_test_walk(t,&m)>=3 && !m.harvest_orders[1].route_blocked && m.gold_mine_stock[4]==20 && m.harvest_orders[1].cargo_flags==0)
 x,y:=motion_tile_anchor(m.motions[1],m.world.units[1],&m.assets)
 testing.expect(t,((x|y)&1)==0)
 match_advance_oil_work(&m)
 testing.expect(t,m.harvest_orders[1].phase==.Entering_Mine && m.gold_mine_stock[4]==20)
 for _ in 0..<3 {match_tick_oil_entry(&m,1)}
 testing.expect(t,match_oil_contained(&m,1) && m.gold_mine_stock[4]==19)
}

@(test)
oil_automatic_delivery_and_return_plan_from_the_even_exit :: proc(t:^testing.T) {
 m:=oil_route_test_match();defer transport_test_destroy(&m)
 m.motions[1].x,m.motions[1].y=108*32+16,8*32+16
 m.harvest_orders[1]={active=true,source=.Oil,phase=.To_Mine,mine=4,depot=-1}
 oil_test_enter(&m);m.harvest_orders[1].work_ticks=1;match_advance_oil_work(&m)
 testing.expect(t,m.harvest_orders[1].oil_route_pending && !m.orders[1].active && m.harvest_orders[1].exit_wait==25)
 m.harvest_orders[1].exit_wait=0;match_advance_oil_work(&m)
 testing.expect(t,m.orders[1].native_order==24 && m.orders[1].native_target==9)
 testing.expect(t,harvest_route_test_walk(t,&m)>=2 && m.world.player_resources[0].oil==1000)
 match_advance_oil_work(&m);for _ in 0..<3 {match_tick_oil_entry(&m,1)}
 testing.expect(t,match_oil_contained(&m,1) && m.world.player_resources[0].oil==1125)
 m.harvest_orders[1].work_ticks=1;match_advance_oil_work(&m)
 m.harvest_orders[1].exit_wait=0;match_advance_oil_work(&m)
 testing.expect(t,m.orders[1].native_order==23 && m.orders[1].native_target==5 && m.harvest_orders[1].phase==.Returning)
 testing.expect(t,harvest_route_test_walk(t,&m)>=2 && m.world.player_resources[0].oil==1125 && m.gold_mine_stock[4]==19)
}

@(test)
oil_coarse_steps_do_not_arrive_on_an_intermediate_odd_tile :: proc(t:^testing.T) {
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m)
 m.world.units[4].x=13;m.motions[4].x=13*32+48
 testing.expect(t,start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4))
 testing.expect(t,match_point_prepare_motion(&m,1) && m.orders[1].path[0]==(Move_Point{12,12}))
 m.motions[1].x=11*32+16
 testing.expect(t,match_point_prepare_motion(&m,1) && m.orders[1].active)
 match_advance_oil_work(&m)
 testing.expect(t,m.motions[1].mine_entry_stage==0 && m.gold_mine_stock[4]==20)
 m.motions[1].x=12*32+16;tick_move_order(nil,&m.motions[1],m.world.units[1],&m.assets,&m.orders[1])
 testing.expect(t,!match_point_prepare_motion(&m,1) && !m.harvest_orders[1].route_blocked)
 match_advance_oil_work(&m)
 testing.expect(t,m.motions[1].mine_entry_stage==1)
}

@(test)
oil_waypoint_admission_checks_the_even_destination_only :: proc(t:^testing.T) {
 m:=oil_route_test_match();defer transport_test_destroy(&m)
 m.world.terrain_flags[8*m.world.width+5]=1
 testing.expect(t,start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4))
 testing.expect(t,match_point_prepare_motion(&m,1) && m.orders[1].path[0]==(Move_Point{6,8}) && m.orders[1].native_failures==0)
 // Block the actual destination after cache creation. The ship freezes and
 // retains its job/cargo without interpreting an empty path as arrival.
 m.world.terrain_flags[8*m.world.width+6]=0x140
 testing.expect(t,!match_point_prepare_motion(&m,1) && m.orders[1].native_failures==1 && m.orders[1].native_wait>0)
 match_advance_oil_work(&m)
 testing.expect(t,m.gold_mine_stock[4]==20 && m.motions[1].mine_entry_stage==0)
}

@(test)
oil_unreachable_source_cache_never_becomes_remote_extraction :: proc(t:^testing.T) {
 m:=oil_route_test_match();defer transport_test_destroy(&m)
 for y in 0..<m.world.height {m.world.terrain_flags[y*m.world.width+20]=1;m.world.terrain_flags[y*m.world.width+21]=1}
 testing.expect(t,start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4))
 testing.expect(t,harvest_route_test_walk(t,&m)>=0 && m.harvest_orders[1].route_blocked)
 for _ in 0..<10 {match_advance_oil_work(&m)}
 testing.expect(t,m.alive[1] && m.gold_mine_stock[4]==20 && m.world.player_resources[0].oil==1000 && m.motions[1].mine_entry_stage==0)
}

@(test)
oil_destroyed_delivery_target_reselects_before_building_a_new_cache :: proc(t:^testing.T) {
 m:=oil_route_test_match();defer transport_test_destroy(&m)
 m.world.units[9]={kind=84,owner=0,x=60,y=20};m.motions[9]={x=60*32+48,y=20*32+48,state=2};m.alive[9]=true;m.hit_points[9]=1000
 m.harvest_orders[1]={source=.Oil,mine=4,cargo_flags=0x38}
 testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
 target:=int(m.orders[1].native_target)-1;m.alive[target]=false
 testing.expect(t,!match_point_prepare_motion(&m,1) && m.harvest_orders[1].phase==.To_Depot && m.harvest_orders[1].oil_route_pending && !m.harvest_orders[1].route_blocked)
 match_advance_oil_work(&m);match_advance_oil_work(&m)
 testing.expect(t,m.orders[1].native_order==24 && m.orders[1].native_target!=u32(target+1) && m.harvest_orders[1].cargo_flags==0x38 && m.world.player_resources[0].oil==1000)
}

@(test)
oil_native_route_saves_preserve_pending_warm_and_intermediate_steps :: proc(t:^testing.T) {
 for delivery in ([2]bool{false,true}) {for stage in 0..<3 {
  m:=oil_route_test_match();defer transport_test_destroy(&m)
  if delivery {m.world.units[8].x=110;m.world.units[8].y=24;m.motions[8].x=110*32+48;m.motions[8].y=24*32+48;m.harvest_orders[1]={source=.Oil,cargo_flags=0x20};testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))}
  else {testing.expect(t,start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4))}
  if delivery && stage==0 {
   oil_retarget_test_alternative(&m);m.alive[8]=false;m.hit_points[8]=0
   testing.expect(t,!match_point_prepare_motion(&m,1) && m.harvest_orders[1].oil_route_pending)
   match_advance_oil_work(&m)
  }
  if stage>=1 {testing.expect(t,match_point_prepare_motion(&m,1))}
  if stage==2 {m.motions[1].x+=32}
  shots:=make([]Projectile,PROJECTILE_POOL_CAPACITY);defer delete(shots)
  deaths:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(deaths)
  impacts:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(impacts)
  runes:=make([]Rune_Trap,RUNE_TRAP_CAPACITY);defer delete(runes)
  source:=Game_Save{version=GAME_SAVE_VERSION,map_path="oil-route-fixture.wcamap",world=m.world,motions=m.motions,speed_modifiers=m.speed_modifiers,bloodlust_ticks=m.bloodlust_ticks,invisibility_ticks=m.invisibility_ticks,flame_shield_ticks=m.flame_shield_ticks,unholy_armor_ticks=m.unholy_armor_ticks,orders=m.orders,attacks=m.attacks,ai_dispatch_states=m.ai_dispatch_states,ai_resume_states=m.ai_resume_states,alive=m.alive,hit_points=m.hit_points,mana=m.mana,mana_regen_timer=m.mana_regen_timer,selected_flags=m.selected_flags,construction=m.construction,build_orders=m.build_orders,harvest_orders=m.harvest_orders,capture_targets=m.capture_targets,transport=m.transport,transport_tasks=m.transport_tasks,passenger_carriers=m.passenger_carriers,passenger_delivered=m.passenger_delivered,training_orders=m.training_orders,research_orders=m.research_orders,raised_corpse_used=m.raised_corpse_used,gold_mine_stock=m.gold_mine_stock,projectiles=shots,death_effects=deaths,impact_effects=impacts,rune_traps=runes,fog=m.fog,selected=m.selected,zoom=24}
  testing.expect(t,game_save_validate(&source))
  raw,err:=json.marshal(source);if !testing.expect(t,err==nil) {return};defer delete(raw)
  restored:Game_Save;if !testing.expect(t,json.unmarshal(raw,&restored)==nil) {return};defer game_save_destroy(&restored);restored.owns_map_path=true
  testing.expect(t,game_save_validate(&restored))
  restored.version=22;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.version=GAME_SAVE_VERSION
  if !delivery {restored.harvest_orders[1].phase=.Exiting_Depot;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.harvest_orders[1].phase=.To_Mine}
  if len(restored.orders[1].path)>0 {restored.orders[1].path[0].x+=1;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.orders[1].path[0].x-=1}
  loaded:=Match_State{world=restored.world,assets=m.assets,motions=restored.motions,alive=restored.alive,hit_points=restored.hit_points,orders=restored.orders,attacks=restored.attacks,harvest_orders=restored.harvest_orders,transport=restored.transport,construction=restored.construction,gold_mine_stock=restored.gold_mine_stock}
  loaded.offline_relationships=m.offline_relationships
  testing.expect(t,harvest_route_test_walk(t,&loaded)>=2 && !loaded.harvest_orders[1].route_blocked && loaded.gold_mine_stock[4]==20 && loaded.world.player_resources[0].oil==1000)
 }}
}

@(test)
legacy_odd_tanker_placements_keep_their_existing_approach :: proc(t:^testing.T) {
 m:=oil_route_test_match();defer transport_test_destroy(&m)
 m.world.units[1].x=5;m.motions[1].x=5*32+16
 testing.expect(t,start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4) && !m.orders[1].native_point)
}
