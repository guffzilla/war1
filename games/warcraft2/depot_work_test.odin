package warcraft2
import "core:testing"
import "core:encoding/json"
import "core:sync"

depot_work_test_match :: proc(lumber,mill,resume:bool) -> Match_State {
 m:=mine_entry_test_match()
 m.assets.rules[74]={kind=74,flags=0x1020,footprint_w=4,footprint_h=4,max_hp=1000}
 m.assets.rules[76]={kind=76,flags=0x40020,footprint_w=3,footprint_h=3,max_hp=1000}
 kind:=u8(76 if mill else 74);size:=3 if mill else 4
 m.world.units[4]={kind=kind,owner=0,x=12,y=8};m.motions[4]={x=i16(12*32+size*16),y=i16(8*32+size*16)};m.alive[4]=true;m.hit_points[4]=1000
 m.world.units[8].x=30;m.motions[8].x=30*32+48
 m.world.player_resources[0]={gold=1000,lumber=1000}
 m.harvest_orders[1]={active=true,source=.Lumber if lumber else .Gold,phase=.To_Depot,mine=12*128+50 if lumber else 8,depot=4,return_only=!resume,cargo_flags=0x60 if lumber else 0xa0}
 if lumber {m.tree_table={tile_base=100,columns=9,rows=3};m.world.tiles[12*128+50]=100;m.world.terrain_flags[12*128+50]=0x81}
 fog_of_war_destroy(&m.fog);m.fog=fog_of_war_create(m.world.width,m.world.height)
 return m
}

depot_test_enter :: proc(m:^Match_State) {
 match_advance_depot_work(m)
 for _ in 0..<5 {match_tick_depot_entry(m,1)}
}

@(test)
depot_credit_follows_the_visible_entry_and_occurs_once :: proc(t:^testing.T) {
 m:=depot_work_test_match(false,false,true);defer transport_test_destroy(&m)
 match_advance_depot_work(&m)
 testing.expect(t,m.harvest_orders[1].phase==.Entering_Depot && m.selected==-1 && !m.selected_flags[1] && m.world.player_resources[0].gold==1000)
 for _ in 0..<4 {match_tick_depot_entry(&m,1)}
 testing.expect(t,m.alive[1] && m.motions[1].mine_entry_stage==2 && m.world.player_resources[0].gold==1000)
 match_tick_depot_entry(&m,1)
 testing.expect(t,match_depot_contained(&m,1) && !m.alive[1] && match_unit_living(&m,1) && m.harvest_orders[1].work_ticks==150 && m.world.player_resources[0].gold==1100 && m.harvest_orders[1].cargo_flags==0x9c)
 for _ in 0..<149 {match_advance_depot_work(&m)}
 testing.expect(t,match_depot_contained(&m,1) && m.harvest_orders[1].work_ticks==1 && m.world.player_resources[0].gold==1100)
 match_advance_depot_work(&m)
 testing.expect(t,m.alive[1] && m.harvest_orders[1].phase==.Exiting_Depot && m.harvest_orders[1].exit_wait==25 && m.orders[1].native_pending && m.orders[1].native_target==9 && m.orders[1].native_order==23)
}

@(test)
lumber_depots_keep_bonus_credit_and_their_exit_rectangle :: proc(t:^testing.T) {
 for mill in ([2]bool{false,true}) {
  m:=depot_work_test_match(true,mill,true);defer transport_test_destroy(&m)
  depot_test_enter(&m)
  testing.expect(t,m.world.player_resources[0].lumber==1000+(125 if mill else 100) && m.harvest_orders[1].cargo_flags==u8(0x58 if mill else 0x5c))
  m.harvest_orders[1].work_ticks=1;match_advance_depot_work(&m)
  size:=3 if mill else 4;x,y:=motion_tile_anchor(m.motions[1],m.world.units[1],&m.assets)
  testing.expect(t,m.alive[1] && !(x>=12 && x<12+size && y>=8 && y<8+size) && m.harvest_orders[1].cargo_flags==0x50 && m.orders[1].native_order==23 && m.orders[1].native_target==0)
  m.harvest_orders[1].exit_wait=0;match_advance_depot_work(&m)
  testing.expect(t,m.harvest_orders[1].phase==.Returning && m.orders[1].active && !m.orders[1].native_point,"Timber approach retains its existing route after the native depot exit")
 }
}

@(test)
manual_return_stays_inactive_after_the_exit_hold :: proc(t:^testing.T) {
 m:=depot_work_test_match(false,false,false);defer transport_test_destroy(&m)
 depot_test_enter(&m);m.harvest_orders[1].work_ticks=1;match_advance_depot_work(&m)
 x,y:=m.motions[1].x,m.motions[1].y
 for &alive,i in m.alive {if i!=1 {alive=false}}
 for _ in 0..<24 {match_step(&m)}
 testing.expect(t,m.harvest_orders[1].phase==.Exiting_Depot && m.harvest_orders[1].exit_wait==1 && m.motions[1].x==x && m.motions[1].y==y && m.world.player_resources[0].gold==1100)
 match_step(&m)
 testing.expect(t,!m.harvest_orders[1].active && !m.orders[1].active && m.motions[1].x==x && m.motions[1].y==y)
}

@(test)
blocked_depot_exits_retire_once_after_retaining_the_deposit :: proc(t:^testing.T) {
 m:=depot_work_test_match(false,false,true);defer transport_test_destroy(&m)
 depot_test_enter(&m);before:=m.world.ai_unit_kind_counts.peons[0]
 for &flag in m.world.terrain_flags {flag=0x100}
 m.harvest_orders[1].work_ticks=1;match_advance_depot_work(&m)
 testing.expect(t,!m.alive[1] && m.hit_points[1]==0 && m.raised_corpse_used[1] && !m.harvest_orders[1].active && m.world.ai_unit_kind_counts.peons[0]==before-1 && m.world.player_resources[0].gold==1100)
 match_advance_depot_work(&m);testing.expect(t,m.world.ai_unit_kind_counts.peons[0]==before-1 && m.world.player_resources[0].gold==1100)
}

@(test)
invalidated_depot_entries_cannot_credit_cargo :: proc(t:^testing.T) {
 for walked in ([2]bool{false,true}) {
  m:=depot_work_test_match(false,false,false);defer transport_test_destroy(&m)
  match_advance_depot_work(&m)
  if walked {for _ in 0..<3 {match_tick_depot_entry(&m,1)}}
  m.alive[4]=false
  for _ in 0..<5 {if m.motions[1].mine_entry_stage!=0 {match_tick_depot_entry(&m,1)}}
  testing.expect(t,m.world.player_resources[0].gold==1000 && m.alive[1]==!walked && !m.harvest_orders[1].active)
 }
}

@(test)
contained_depot_workers_count_as_living_without_granting_mine_vision :: proc(t:^testing.T) {
 m:=depot_work_test_match(false,false,false);defer transport_test_destroy(&m)
 depot_test_enter(&m);m.alive[4]=false;m.alive[8]=false
 fog_of_war_update(&m.fog,&m.world,&m.assets,m.motions,m.alive,0,m.construction,m.harvest_orders)
 seen:=false;for visible in m.fog.visible {seen=seen || visible}
 hostile:[16]bool
 status:=campaign_objective_status_with_transport_cargo(&m.world,&m.assets,m.alive,m.construction,m.motions,hostile,m.passenger_carriers,m.passenger_delivered,0,1,0,m.harvest_orders)
 testing.expect(t,match_unit_living(&m,1) && status.living_units==1 && !seen)
}

@(test)
depot_arrival_and_queued_return_do_not_treat_no_route_as_arrival :: proc(t:^testing.T) {
 m:=depot_work_test_match(false,false,true);defer transport_test_destroy(&m)
 m.motions[1].x=2*32+16
 match_commit_depot_entries(&m)
 testing.expect(t,m.harvest_orders[1].route_blocked && m.harvest_orders[1].phase==.To_Depot && m.world.player_resources[0].gold==1000)
 m.harvest_orders[1].route_blocked=false;m.motions[1].x=16*32+16
 m.world.units[8].x=9;m.motions[8].x=9*32+48
 depot_test_enter(&m);m.harvest_orders[1].work_ticks=1;match_advance_depot_work(&m)
 testing.expect(t,m.harvest_orders[1].phase==.Exiting_Depot && m.orders[1].active && m.orders[1].native_pending && m.orders[1].native_target==9)
}

@(test)
simultaneous_depot_workers_credit_once_and_reserve_distinct_exits :: proc(t:^testing.T) {
 m:=depot_work_test_match(false,false,true);defer transport_test_destroy(&m)
 m.world.units[3]={kind=2,owner=0,x=11,y=10};m.motions[3]={x=11*32+16,y=10*32+16,state=2};m.alive[3]=true;m.hit_points[3]=30
 m.harvest_orders[3]=m.harvest_orders[1];before:=m.world.ai_unit_kind_counts
 match_advance_depot_work(&m)
 for _ in 0..<5 {match_tick_depot_entry(&m,1);match_tick_depot_entry(&m,3)}
 testing.expect(t,match_depot_contained(&m,1) && match_depot_contained(&m,3) && m.world.player_resources[0].gold==1200 && m.world.ai_unit_kind_counts==before)
 m.harvest_orders[1].work_ticks=1;m.harvest_orders[3].work_ticks=1;match_advance_depot_work(&m)
 testing.expect(t,m.alive[1] && m.alive[3] && (m.motions[1].x!=m.motions[3].x || m.motions[1].y!=m.motions[3].y) && m.world.player_resources[0].gold==1200 && m.world.ai_unit_kind_counts==before)
}

@(test)
online_depot_arrival_drops_selection_once_before_the_visible_walk :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 previous,seat,has_view,applied:=online_state,online_seat,online_has_view,online_applied_tick
 defer {online_state=previous;online_seat=seat;online_has_view=has_view;online_applied_tick=applied}
 old_error:=online_error;online_error="";defer {delete(online_error);online_error=old_error}
 m:=depot_work_test_match(false,false,false);defer transport_test_destroy(&m)
 entities:=[dynamic]Worker_Entity{};defer delete(entities)
 append(&entities,Worker_Entity{id=2,kind=2,owner=0,hp=30,cargo=0xa0,motion={x=11*32+16,y=9*32+16,state=3,mine_entry_stage=1}})
 online_seat=0;online_has_view=false;online_applied_tick=0
 online_state={has_view=true,view_tick=1,tick=1,view={slot=0,width=m.world.width,height=m.world.height,era=m.world.era,visible=m.fog.visible,explored=m.fog.explored,tiles=m.world.tiles,terrain_flags=m.world.terrain_flags,entities=entities}}
 testing.expect(t,online_project_match(&m) && !m.selected_flags[1] && m.selected==-1 && m.alive[1])
 m.selected_flags[1]=true;m.selected=1
 online_state.view_tick=2;online_state.view.entities[0].motion.mine_entry_stage=2;online_state.view.entities[0].mine_entry_tile={12,9}
 testing.expect(t,online_project_match(&m) && m.selected_flags[1] && m.selected==1,"A deliberate inspection during the walk must survive later snapshots")
}

@(test)
depot_saves_resume_entry_hidden_work_and_queued_exits_without_recredit :: proc(t:^testing.T) {
 for lumber in ([2]bool{false,true}) {for stage in 0..<4 {
  m:=depot_work_test_match(lumber,lumber,true);defer transport_test_destroy(&m)
  match_advance_depot_work(&m)
  if stage>=1 {for _ in 0..<3 {match_tick_depot_entry(&m,1)}}
  if stage>=2 {for _ in 0..<2 {match_tick_depot_entry(&m,1)}}
  if stage==3 {m.harvest_orders[1].work_ticks=1;match_advance_depot_work(&m)}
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
  restored.version=20;testing.expect(t,!game_save_depot_work_valid(&restored));restored.version=21
  restored.alive[1]=!restored.alive[1];testing.expect(t,!game_save_depot_work_valid(&restored));restored.alive[1]=!restored.alive[1]
  restored.harvest_orders[1].cargo_flags~=0x20;testing.expect(t,!game_save_depot_work_valid(&restored));restored.harvest_orders[1].cargo_flags~=0x20
  loaded:=Match_State{world=restored.world,assets=m.assets,motions=restored.motions,alive=restored.alive,hit_points=restored.hit_points,orders=restored.orders,attacks=restored.attacks,build_orders=restored.build_orders,harvest_orders=restored.harvest_orders,gold_mine_stock=restored.gold_mine_stock,selected_flags=restored.selected_flags,selected=restored.selected,speed_modifiers=restored.speed_modifiers,construction=restored.construction}
  bank:=loaded.world.player_resources[0]
  if stage<2 {match_tick_depot_entry(&loaded,1)} else {match_advance_depot_work(&loaded)}
  testing.expect(t,loaded.world.player_resources[0]==bank)
  if stage==2 {testing.expect(t,loaded.harvest_orders[1].work_ticks==149 && !loaded.alive[1])}
 }}
}
