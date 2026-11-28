package warcraft2
import "core:testing"
import "core:encoding/json"

repair_test_match :: proc() -> Match_State {
 m:=depot_work_test_match(false,false,false)
 // Authored script: a work checkpoint, four waiting visits, repeat.
 m.assets.script[24]=60;copy(m.assets.script[60:],([]u8{0,7,4,3,60,0}))
 m.harvest_orders[1]={active=true,repair=true,native_repair=true,phase=.Mining,repair_target=4,cargo_flags=0xa0}
 m.hit_points[4]=979;m.construction[4].hp=979;m.world.player_resources[0]={gold=20,lumber=20}
 _=native_motion_start(m.assets.script,&m.motions[1],2,4);m.motions[1].wait=3
 return m
}

repair_test_visit :: proc(m:^Match_State) {
 r:=native_unit_motion_tick(m.assets.script,&m.motions[1],2,0,m.harvest_orders[1].cargo_flags&0x20!=0)
 if r.checkpoint {match_repair_work_checkpoint(m,1)}
}

@(test)
repair_work_waits_for_script_checkpoints_and_shares_target_credit :: proc(t:^testing.T) {
 m:=repair_test_match();defer transport_test_destroy(&m)
 for _ in 0..<100 {advance_worker_manual_orders(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.construction,m.orders,m.harvest_orders)}
 testing.expect(t,m.hit_points[4]==979 && m.world.player_resources[0].gold==20)
 repair_test_visit(&m);repair_test_visit(&m);testing.expect(t,m.hit_points[4]==979)
 repair_test_visit(&m);testing.expect(t,m.hit_points[4]==983 && m.construction[4].repair_credit==1 && m.world.player_resources[0].gold==20)
 m.world.units[3]={kind=3,owner=0};m.harvest_orders[3]=m.harvest_orders[1]
 match_repair_work_checkpoint(&m,3)
 testing.expect(t,m.hit_points[4]==987 && m.construction[4].repair_credit==0 && m.world.player_resources[0].gold==19 && m.world.player_resources[0].lumber==19)
}

@(test)
repair_stop_waits_for_the_checkpoint_without_an_extra_heal :: proc(t:^testing.T) {
 m:=repair_test_match();defer transport_test_destroy(&m)
 for _ in 0..<4 {repair_test_visit(&m)}
 before:=m.motions[1];hp,bank:=m.hit_points[4],m.world.player_resources[0]
 testing.expect(t,hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0)==1)
 testing.expect(t,m.motions[1]==before && m.harvest_orders[1].repair_stop && m.harvest_orders[1].active)
 for _ in 0..<10 {if !m.harvest_orders[1].active {break};repair_test_visit(&m)}
 testing.expect(t,!m.harvest_orders[1].active && m.hit_points[4]==hp && m.world.player_resources[0]==bank && m.harvest_orders[1].cargo_flags==0xa0 && m.motions[1].wait==3)
}

@(test)
repair_completion_resources_and_target_death_resolve_at_checkpoints :: proc(t:^testing.T) {
 for mode in 0..<4 {
  m:=repair_test_match();defer transport_test_destroy(&m)
  for _ in 0..<3 {repair_test_visit(&m)}
  before:=m.hit_points[4]
  if mode==0 {m.hit_points[4]=1000} else if mode==1 {m.world.player_resources[0].gold=0} else if mode==2 {m.world.player_resources[0].lumber=0} else {m.alive[4]=false}
  hp:=m.hit_points[4]
  advance_worker_manual_orders(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.construction,m.orders,m.harvest_orders)
  testing.expect(t,m.harvest_orders[1].active && (mode!=0 || hp>before))
  for _ in 0..<10 {if !m.harvest_orders[1].active {break};repair_test_visit(&m)}
  testing.expect(t,!m.harvest_orders[1].active && m.hit_points[4]==hp && m.harvest_orders[1].cargo_flags==0xa0)
 }
}

@(test)
repair_native_routes_arrive_before_work_and_unreachable_routes_cancel :: proc(t:^testing.T) {
 m:=repair_test_match();defer transport_test_destroy(&m);m.harvest_orders[1]={cargo_flags=0x60}
 testing.expect(t,start_worker_repair(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4))
 testing.expect(t,m.orders[1].native_order==27 && m.orders[1].native_target==5 && m.orders[1].native_pending && m.harvest_orders[1].phase==.To_Mine)
 testing.expect(t,match_point_prepare_motion(&m,1) && !m.orders[1].active && m.harvest_orders[1].phase==.Mining && m.hit_points[4]==979)
 testing.expect(t,m.motions[1].wait==3 && m.motions[1].state==4)
 m.harvest_orders[1].phase=.To_Mine;m.orders[1]={active=true,native_point=true,native_order=27,native_target=5}
 match_point_finish(&m,1,false)
 testing.expect(t,!m.harvest_orders[1].active && m.harvest_orders[1].cargo_flags==0x60 && !m.orders[1].active)
}

@(test)
repair_worker_stop_uses_the_same_checkpoint_as_offline_controls :: proc(t:^testing.T) {
 m:=repair_test_match();defer transport_test_destroy(&m)
 state:=Worker_State{match=m};state.players[0].occupied=true
 before:=m.motions[1]
 testing.expect(t,worker_apply_order(&state,{slot=0,entity=2,command=3}) && m.motions[1]==before && m.harvest_orders[1].repair_stop)
 for _ in 0..<3 {repair_test_visit(&m)}
 testing.expect(t,!m.harvest_orders[1].active && m.hit_points[4]==979 && m.world.player_resources[0].gold==20)
}

@(test)
legacy_saved_repair_keeps_the_previous_representation_until_reissued :: proc(t:^testing.T) {
 m:=repair_test_match();defer transport_test_destroy(&m);m.harvest_orders[1].native_repair=false
 advance_worker_manual_orders(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.construction,m.orders,m.harvest_orders)
 testing.expect(t,m.hit_points[4]==983 && !m.harvest_orders[1].native_repair)
}

@(test)
dead_repair_workers_clear_the_job_before_a_paused_save :: proc(t:^testing.T) {
 m:=repair_test_match();defer transport_test_destroy(&m)
 m.alive[1]=false;m.hit_points[1]=0;m.motions[1].state=1
 match_repair_cleanup(&m)
 testing.expect(t,!m.harvest_orders[1].active && !m.harvest_orders[1].native_repair && m.harvest_orders[1].cargo_flags==0xa0 && m.motions[1].state==1)
}

@(test)
repair_saves_preserve_approach_work_credit_and_a_queued_stop :: proc(t:^testing.T) {
 for stage in 0..<3 {
 m:=repair_test_match();defer transport_test_destroy(&m)
 if stage==0 {testing.expect(t,start_worker_repair(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4))}
 else {for _ in 0..<4 {repair_test_visit(&m)};if stage==2 {_=native_repair_queue_stop(&m.harvest_orders[1])}}
 shots:=make([]Projectile,PROJECTILE_POOL_CAPACITY);defer delete(shots)
 deaths:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(deaths)
 impacts:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(impacts)
 runes:=make([]Rune_Trap,RUNE_TRAP_CAPACITY);defer delete(runes)
 source:=Game_Save{version=GAME_SAVE_VERSION,map_path="repair.wcamap",world=m.world,motions=m.motions,speed_modifiers=m.speed_modifiers,bloodlust_ticks=m.bloodlust_ticks,invisibility_ticks=m.invisibility_ticks,flame_shield_ticks=m.flame_shield_ticks,unholy_armor_ticks=m.unholy_armor_ticks,orders=m.orders,attacks=m.attacks,ai_dispatch_states=m.ai_dispatch_states,ai_resume_states=m.ai_resume_states,alive=m.alive,hit_points=m.hit_points,mana=m.mana,mana_regen_timer=m.mana_regen_timer,selected_flags=m.selected_flags,construction=m.construction,build_orders=m.build_orders,harvest_orders=m.harvest_orders,capture_targets=m.capture_targets,transport=m.transport,transport_tasks=m.transport_tasks,passenger_carriers=m.passenger_carriers,passenger_delivered=m.passenger_delivered,training_orders=m.training_orders,research_orders=m.research_orders,raised_corpse_used=m.raised_corpse_used,gold_mine_stock=m.gold_mine_stock,projectiles=shots,death_effects=deaths,impact_effects=impacts,rune_traps=runes,fog=m.fog,selected=m.selected,zoom=24}
 testing.expect(t,game_save_validate(&source))
 raw,err:=json.marshal(source);if !testing.expect(t,err==nil) {return};defer delete(raw)
 restored:Game_Save;if !testing.expect(t,json.unmarshal(raw,&restored)==nil) {return};defer game_save_destroy(&restored);restored.owns_map_path=true
 testing.expect(t,game_save_validate(&restored) && restored.harvest_orders[1]==m.harvest_orders[1] && restored.construction[4].repair_credit==m.construction[4].repair_credit)
 backup:=restored.harvest_orders[1]
 restored.version=26;testing.expect(t,!game_save_repair_valid(&restored));restored.version=GAME_SAVE_VERSION
 restored.harvest_orders[1].repair_stop=true;restored.harvest_orders[1].phase=.To_Mine;testing.expect(t,!game_save_repair_valid(&restored));restored.harvest_orders[1]=backup
 loaded:=Match_State{world=restored.world,assets=m.assets,motions=restored.motions,harvest_orders=restored.harvest_orders,alive=restored.alive,hit_points=restored.hit_points,orders=restored.orders,construction=restored.construction}
 if stage==0 {_=match_point_prepare_motion(&loaded,1);_=match_point_prepare_motion(&m,1)}
 for _ in 0..<10 {repair_test_visit(&m);repair_test_visit(&loaded)}
 testing.expect(t,loaded.hit_points[4]==m.hit_points[4] && loaded.world.player_resources[0]==m.world.player_resources[0] && loaded.harvest_orders[1]==m.harvest_orders[1] && loaded.motions[1]==m.motions[1])
 }
}
