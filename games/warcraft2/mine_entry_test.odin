package warcraft2
import "core:testing"
import "core:encoding/json"
import "core:sync"

// Authored fixture: checkpoint, two half-tile steps, checkpoint. The native
// script itself is supplied only to the ignored differential trace tool.
mine_entry_test_match :: proc() -> Match_State {
 m:=mine_test_match();script:=make([]u8,80,context.temp_allocator)
 script[4]=16;script[6]=16;script[20]=60;script[22]=40
 program:=[11]u8{0,5,16,1,1,5,16,0,3,40,0};copy(script[40:],program[:])
 script[60]=0;script[61]=3;script[62]=60
 m.assets.script=script
 return m
}

@(test)
mine_entry_releases_occupancy_before_hiding_or_reserving :: proc(t:^testing.T) {
 m:=mine_entry_test_match();defer transport_test_destroy(&m)
 before:=m.motions[1];match_advance_gold_harvest(&m)
 testing.expect(t,m.harvest_orders[1].phase==.Entering_Mine && m.motions[1].mine_entry_stage==1 && m.motions[1].wait==3 && m.gold_mine_stock[8]==20 && m.alive[1])
 for _ in 0..<3 {match_tick_mine_entry(&m,1)}
 testing.expect(t,m.motions[1].mine_entry_stage==2 && m.world.units[1].x==12 && m.world.units[1].y==9 && m.motions[1].x==before.x && m.motions[1].y==before.y)
 sqm:=movement_live_sqm(&m.world,&m.assets,m.motions,m.alive);defer delete(sqm)
 testing.expect(t,sqm[9*m.world.width+11]&0x100==0 && move_point_clear(&m.world,&m.assets,m.motions,m.alive,3,11,9))
 testing.expect(t,m.alive[1] && m.selected==1 && m.selected_flags[1] && m.gold_mine_stock[8]==20 && m.harvest_orders[1].cargo_flags==0x90)
 occupants:=live_waypoint_occupants(&m.world,&m.assets,m.motions,m.alive,nil,nil);defer delete(occupants)
 testing.expect(t,!occupants[9*m.world.width+11].present)
}

@(test)
mine_entry_reserves_only_on_the_second_animation_checkpoint :: proc(t:^testing.T) {
 m:=mine_entry_test_match();defer transport_test_destroy(&m)
 match_advance_gold_harvest(&m)
 for _ in 0..<4 {match_tick_mine_entry(&m,1)}
 testing.expect(t,m.alive[1] && m.motions[1].x==11*32+32 && m.gold_mine_stock[8]==20)
 match_tick_mine_entry(&m,1);match_sync_mine_frames(&m)
 testing.expect(t,match_mine_contained(&m,1) && !m.alive[1] && m.motions[1].mine_entry_stage==0 && m.motions[1].wait==150 && m.harvest_orders[1].work_ticks==150 && m.gold_mine_stock[8]==19 && m.motions[8].frame==1 && m.selected==-1)
 match_advance_gold_harvest(&m)
 testing.expect(t,m.harvest_orders[1].work_ticks==149 && m.gold_mine_stock[8]==19)
}

@(test)
invalidated_mine_entry_cancels_before_the_step_and_retires_after_it :: proc(t:^testing.T) {
 for walked in ([2]bool{false,true}) {
  m:=mine_entry_test_match();defer transport_test_destroy(&m)
  match_advance_gold_harvest(&m)
  if walked {for _ in 0..<3 {match_tick_mine_entry(&m,1)}}
  m.alive[8]=false
  before:=m.world.ai_unit_kind_counts.peons[0]
  for _ in 0..<4 {if m.motions[1].mine_entry_stage!=0 {match_tick_mine_entry(&m,1)}}
  testing.expect(t,m.motions[1].mine_entry_stage==0 && !m.harvest_orders[1].active && m.gold_mine_stock[8]==20)
  testing.expect(t,m.alive[1]==!walked && m.world.ai_unit_kind_counts.peons[0]==before-(1 if walked else 0))
 }
}

@(test)
entry_order_rejects_stop_move_attack_build_and_harvest :: proc(t:^testing.T) {
 m:=mine_entry_test_match();defer transport_test_destroy(&m)
 match_advance_gold_harvest(&m)
 flags:=make([]bool,len(m.alive),context.temp_allocator);flags[1]=true
 testing.expect(t,hud_stop_selection(&m.world,&m.assets,m.alive,flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0)==0)
 route,ok:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,4,4);move_order_clear(&route)
 testing.expect(t,!ok && !start_attack_coordinate(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4,4))
 testing.expect(t,!start_build_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,1,74,4,4))
 testing.expect(t,!start_gold_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.gold_mine_stock,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,8))
 testing.expect(t,!match_start_board(&m,1,0))
 state:=Worker_State{match=m};state.players[0].occupied=true
 testing.expect(t,!worker_apply_order(&state,{slot=0,command=3,entity=2}) && m.harvest_orders[1].phase==.Entering_Mine)
}

@(test)
death_during_entry_clears_the_released_occupancy_state :: proc(t:^testing.T) {
 m:=mine_entry_test_match();defer transport_test_destroy(&m)
 match_advance_gold_harvest(&m);for _ in 0..<3 {match_tick_mine_entry(&m,1)}
 remove_dead_unit(&m.world,&m.assets,1,m.alive,m.hit_points,m.motions,m.assets.script,nil,nil,m.attacks,m.orders,nil,&m.selected,false)
 match_sync_mine_frames(&m)
 testing.expect(t,!m.alive[1] && m.motions[1].mine_entry_stage==0 && !m.harvest_orders[1].active && m.gold_mine_stock[8]==20)
}

@(test)
entry_save_restores_animation_checkpoint_without_reserving_twice :: proc(t:^testing.T) {
 m:=mine_entry_test_match();defer transport_test_destroy(&m)
 match_advance_gold_harvest(&m);for _ in 0..<3 {match_tick_mine_entry(&m,1)}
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
 restored.version=19;testing.expect(t,!game_save_mine_entry_valid(&restored));restored.version=20
 restored.motions[1].mine_entry_stage=3;testing.expect(t,!game_save_mine_entry_valid(&restored));restored.motions[1].mine_entry_stage=2
 restored.passenger_carriers[1]=0;testing.expect(t,!game_save_mine_entry_valid(&restored));restored.passenger_carriers[1]=-1
 loaded:=Match_State{world=restored.world,assets=m.assets,motions=restored.motions,alive=restored.alive,hit_points=restored.hit_points,orders=restored.orders,attacks=restored.attacks,build_orders=restored.build_orders,harvest_orders=restored.harvest_orders,gold_mine_stock=restored.gold_mine_stock,selected_flags=restored.selected_flags,selected=restored.selected,speed_modifiers=restored.speed_modifiers}
 for _ in 0..<2 {match_tick_mine_entry(&loaded,1)}
 testing.expect(t,loaded.harvest_orders[1].inside_mine && loaded.harvest_orders[1].work_ticks==150 && loaded.gold_mine_stock[8]==19 && !loaded.alive[1])
}

@(test)
online_entry_snapshots_preserve_logical_tile_separately_from_pixels :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 old_error:=online_error;online_error="";defer {delete(online_error);online_error=old_error}
 previous,seat,has_view,applied:=online_state,online_seat,online_has_view,online_applied_tick
 defer {online_state=previous;online_seat=seat;online_has_view=has_view;online_applied_tick=applied}
 m:=mine_entry_test_match();defer transport_test_destroy(&m)
 fog_of_war_destroy(&m.fog);m.fog=fog_of_war_create(m.world.width,m.world.height)
 entity:=Worker_Entity{id=2,kind=2,owner=0,hp=30,motion={x=11*32+16,y=9*32+16,state=3,mine_entry_stage=2},mine_entry_tile={12,9}}
 encoded,err:=json.marshal(entity);if !testing.expect(t,err==nil) {return};defer delete(encoded)
 decoded:Worker_Entity;testing.expect(t,json.unmarshal(encoded,&decoded)==nil)
 entities:=[dynamic]Worker_Entity{};defer delete(entities);append(&entities,decoded)
 online_seat=0;online_has_view=false;online_applied_tick=0
 online_state={has_view=true,view_tick=1,tick=1,view={slot=0,width=m.world.width,height=m.world.height,era=m.world.era,visible=m.fog.visible,explored=m.fog.explored,tiles=m.world.tiles,terrain_flags=m.world.terrain_flags,entities=entities}}
 testing.expect(t,online_project_match(&m))
 testing.expect(t,m.world.units[1].x==12 && m.world.units[1].y==9 && m.motions[1].x==11*32+16 && m.motions[1].mine_entry_stage==2)
 online_state.view_tick=2;online_state.view.entities[0].mine_entry_tile[0]=u16(m.world.width)
 testing.expect(t,!online_project_match(&m),"Out-of-map logical entry tiles must be rejected")
}
