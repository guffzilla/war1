package warcraft2
import "core:testing"
import "core:encoding/json"
import "core:sync"
import hk "../../shared/hotkeys"
import sdl "vendor:sdl3"

oil_work_test_match :: proc(delivery,refinery,resume:bool) -> Match_State {
 m:=point_test_match()
 for &v in m.world.terrain_flags {v=0x40}
 m.assets.rules[26]={kind=26,flags=0x208,movement_class=2,footprint_w=1,footprint_h=1,max_hp=150}
 m.assets.rules[27]=m.assets.rules[26];m.assets.rules[27].kind=27
 for k in ([4]int{72,73,84,85}) {m.assets.rules[k]={kind=k,flags=0x1010020,footprint_w=3,footprint_h=3,max_hp=1000}}
 for k in ([2]int{86,87}) {m.assets.rules[k]={kind=k,flags=0x820,footprint_w=3,footprint_h=3,max_hp=1000}}
 m.world.units[1]={kind=26,owner=0,x=10,y=12};m.motions[1]={x=10*32+16,y=12*32+16,state=2};m.hit_points[1]=150
 m.world.units[4]={kind=86,owner=0,x=12,y=12};m.motions[4]={x=12*32+48,y=12*32+48};m.alive[4]=true;m.hit_points[4]=1000;m.gold_mine_stock[4]=20
 m.world.units[8]={kind=84 if refinery else 72,owner=0,x=24,y=24};m.motions[8]={x=24*32+48,y=24*32+48};m.alive[8]=true;m.hit_points[8]=1000
 m.world.player_resources[0]={oil=1000};m.selected=1;m.selected_flags[1]=true
 script:=make([]u8,160,context.temp_allocator);script[52]=80;script[54]=80;script[84]=120;script[86]=110
 script[110]=0;script[111]=3;script[112]=110;script[120]=0;script[121]=3;script[122]=120;m.assets.script=script
 m.harvest_orders[1]={active=true,source=.Oil,phase=.To_Depot if delivery else .To_Mine,mine=4,depot=8 if delivery else -1,return_only=delivery && !resume,cargo_flags=(0x28 if resume else 0x20) if delivery else 0}
 if delivery {m.world.units[1].x=22;m.world.units[1].y=24;m.motions[1].x=22*32+16;m.motions[1].y=24*32+16}
 fog_of_war_destroy(&m.fog);m.fog=fog_of_war_create(m.world.width,m.world.height)
 return m
}

oil_test_enter :: proc(m:^Match_State) {
 match_advance_oil_work(m)
 for _ in 0..<3 {match_tick_oil_entry(m,1)}
 match_sync_oil_platform_frames(m)
}

@(test)
oil_platform_entry_hides_on_its_first_callback_and_reserves_once :: proc(t:^testing.T) {
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m)
 before:=m.world.ai_unit_kind_counts
 match_advance_oil_work(&m);for _ in 0..<2 {match_tick_oil_entry(&m,1)}
 testing.expect(t,m.alive[1] && m.motions[1].mine_entry_stage==1 && m.gold_mine_stock[4]==20 && m.selected==-1)
 match_tick_oil_entry(&m,1);match_sync_oil_platform_frames(&m)
 testing.expect(t,!m.alive[1] && match_oil_contained(&m,1) && match_unit_living(&m,1) && m.hit_points[1]==150 && m.harvest_orders[1].cargo_flags==0x38 && m.harvest_orders[1].work_ticks==150 && m.gold_mine_stock[4]==19 && m.motions[4].frame==2 && m.world.ai_unit_kind_counts==before)
 match_advance_oil_work(&m);testing.expect(t,m.harvest_orders[1].work_ticks==149 && m.gold_mine_stock[4]==19)
}

@(test)
oil_depot_entry_credits_only_once_with_refinery_bonus :: proc(t:^testing.T) {
 for refinery in ([2]bool{false,true}) {
  m:=oil_work_test_match(true,refinery,true);defer transport_test_destroy(&m)
  oil_test_enter(&m)
  testing.expect(t,match_oil_contained(&m,1) && m.harvest_orders[1].phase==.Depositing && m.harvest_orders[1].cargo_flags==0x18 && m.world.player_resources[0].oil==1000+(125 if refinery else 100))
  for _ in 0..<149 {match_advance_oil_work(&m)}
  testing.expect(t,!m.alive[1] && m.harvest_orders[1].work_ticks==1 && m.world.player_resources[0].oil==1000+(125 if refinery else 100))
  match_advance_oil_work(&m)
  x,y:=motion_tile_anchor(m.motions[1],m.world.units[1],&m.assets)
  testing.expect(t,m.alive[1] && ((x|y)&1)==0 && m.world.terrain_flags[y*m.world.width+x]&0x40!=0 && m.harvest_orders[1].phase==.Exiting_Depot && m.harvest_orders[1].exit_wait==25 && m.harvest_orders[1].oil_route_pending)
 }
}

@(test)
oil_platform_exit_selects_a_depot_and_waits_before_planning_from_the_exit :: proc(t:^testing.T) {
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m)
 oil_test_enter(&m);m.harvest_orders[1].work_ticks=1;match_advance_oil_work(&m);match_sync_oil_platform_frames(&m)
 testing.expect(t,m.alive[1] && m.harvest_orders[1].phase==.To_Depot && m.harvest_orders[1].depot==8 && m.harvest_orders[1].exit_wait==25 && m.harvest_orders[1].oil_route_pending && !m.orders[1].active && m.motions[4].frame==0)
 m.harvest_orders[1].exit_wait=0;match_advance_oil_work(&m)
 testing.expect(t,m.orders[1].active && !m.harvest_orders[1].oil_route_pending && m.world.player_resources[0].oil==1000)
}

@(test)
oil_exit_requires_water_and_free_even_anchors :: proc(t:^testing.T) {
 for occupied in ([2]bool{false,true}) {
  m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m)
  oil_test_enter(&m);for &v in m.world.terrain_flags {v=0x140 if occupied else 1}
  m.harvest_orders[1].work_ticks=1;match_advance_oil_work(&m)
  testing.expect(t,!m.alive[1] && m.hit_points[1]==0 && m.raised_corpse_used[1] && !m.harvest_orders[1].active)
  counts:=m.world.ai_unit_kind_counts;match_advance_oil_work(&m);testing.expect(t,m.world.ai_unit_kind_counts==counts)
 }
}

@(test)
oil_workers_without_depots_keep_their_load_and_idle_after_exit :: proc(t:^testing.T) {
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m)
 m.alive[8]=false;oil_test_enter(&m);m.harvest_orders[1].work_ticks=1;match_advance_oil_work(&m)
 testing.expect(t,m.alive[1] && !m.harvest_orders[1].active && m.harvest_orders[1].phase==.Wait_Depot && m.harvest_orders[1].cargo_flags==0x38 && m.harvest_orders[1].exit_wait==25 && !m.harvest_orders[1].oil_route_pending)
}

@(test)
oil_return_after_a_depot_appears_preserves_the_remembered_platform :: proc(t:^testing.T) {
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m)
 m.alive[8]=false;oil_test_enter(&m);m.harvest_orders[1].work_ticks=1;match_advance_oil_work(&m)
 testing.expect(t,!m.harvest_orders[1].active && m.harvest_orders[1].cargo_flags==0x38)
 m.alive[8]=true;m.harvest_orders[1].exit_wait=0
 testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
 testing.expect(t,m.harvest_orders[1].active && !m.harvest_orders[1].return_only && m.harvest_orders[1].mine==4 && m.harvest_orders[1].depot==8 && m.world.player_resources[0].oil==1000)
}

@(test)
last_oil_load_releases_both_tankers_without_double_reservation :: proc(t:^testing.T) {
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m)
 m.world.units[3]={kind=26,owner=0,x=10,y=14};m.motions[3]={x=10*32+16,y=14*32+16,state=2};m.alive[3]=true;m.hit_points[3]=150;m.harvest_orders[3]=m.harvest_orders[1]
 m.gold_mine_stock[4]=2;match_advance_oil_work(&m)
 for _ in 0..<3 {match_tick_oil_entry(&m,1);match_tick_oil_entry(&m,3)}
 testing.expect(t,m.gold_mine_stock[4]==0 && !m.alive[4] && match_oil_contained(&m,1) && match_oil_contained(&m,3) && m.harvest_orders[1].work_ticks==0 && m.harvest_orders[3].work_ticks==0)
 match_advance_oil_work(&m)
 testing.expect(t,m.alive[1] && m.alive[3] && m.harvest_orders[1].cargo_flags&0x20!=0 && m.harvest_orders[3].cargo_flags&0x20!=0 && (m.motions[1].x!=m.motions[3].x || m.motions[1].y!=m.motions[3].y))
}

@(test)
manual_oil_return_preserves_cargo_and_finishes_idle :: proc(t:^testing.T) {
 m:=oil_work_test_match(true,true,false);defer transport_test_destroy(&m)
 m.harvest_orders[1]={cargo_flags=0x20}
 testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
 testing.expect(t,m.harvest_orders[1].source==.Oil && m.harvest_orders[1].return_only)
 advance_worker_manual_orders(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.construction,m.orders,m.harvest_orders)
 testing.expect(t,m.harvest_orders[1].active)
 move_order_clear(&m.orders[1]);oil_test_enter(&m);m.harvest_orders[1].work_ticks=1;match_advance_oil_work(&m)
 m.harvest_orders[1].exit_wait=0;match_advance_oil_work(&m)
 testing.expect(t,!m.harvest_orders[1].active && !m.orders[1].active && m.world.player_resources[0].oil==1125)
}

@(test)
oil_hidden_workers_remain_in_campaign_counts_without_mine_vision :: proc(t:^testing.T) {
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m)
 oil_test_enter(&m);m.alive[4]=false;m.alive[8]=false
 fog_of_war_update(&m.fog,&m.world,&m.assets,m.motions,m.alive,0,m.construction,m.harvest_orders)
 visible:=false;for v in m.fog.visible {visible=visible || v}
 hostile:[16]bool
 status:=campaign_objective_status_with_transport_cargo(&m.world,&m.assets,m.alive,m.construction,m.motions,hostile,m.passenger_carriers,m.passenger_delivered,0,1,0,m.harvest_orders)
 testing.expect(t,match_unit_living(&m,1) && status.living_units==1 && !visible)
}

@(test)
oil_harvest_return_bindings_and_online_context_emit_resource_orders :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 hotkeys_ensure("",false);defer hotkeys_shutdown()
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m)
 event:sdl.Event;event.key.type=.KEY_DOWN;event.key.scancode=.G
 testing.expect(t,hotkey_command(event,&m.world,&m.assets,m.alive,m.construction,m.training_orders,m.research_orders,1,0,0,false).return_cargo)
 id:=hk.Find(&command_hotkeys,"return");command_hotkeys.entries[id].current=hk.Chord{key=.J};event.key.scancode=.J
 testing.expect(t,hotkey_command(event,&m.world,&m.assets,m.alive,m.construction,m.training_orders,m.research_orders,1,0,0,false).return_cargo)
 old_orders,active,seat,chat,replay:=online_orders,online_active,online_seat,online_chat_open,online_replay
 online_orders={};online_active=true;online_seat=0;online_chat_open=false;online_replay={}
 defer {delete(online_orders);online_orders=old_orders;online_active=active;online_seat=seat;online_chat_open=chat;online_replay=replay}
 for &v in m.fog.visible {v=true}
 cam_x,cam_y,zoom:=f32(0),f32(0),f32(32);choice,page:=0,0;placing:=false;spell:Spell_Target_Mode;order:Hud_Order_Target
 _=online_match_input(&m,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,len(online_orders)==1 && online_orders[0].command==10 && online_orders[0].entity==2)
 event={};event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_RIGHT;event.button.x=HUD_WIDTH+12*32+1;event.button.y=12*32+1
 _=online_match_input(&m,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,len(online_orders)==2 && online_orders[1].command==4 && online_orders[1].argument==5)
}

@(test)
oil_saves_resume_entry_work_and_queued_legs_without_recredit :: proc(t:^testing.T) {
 for delivery in ([2]bool{false,true}) {for stage in 0..<3 {
  m:=oil_work_test_match(delivery,true,true);defer transport_test_destroy(&m)
  match_advance_oil_work(&m)
  if stage>=1 {for _ in 0..<3 {match_tick_oil_entry(&m,1)}}
  if stage==2 {m.harvest_orders[1].work_ticks=1;match_advance_oil_work(&m)}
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
  restored.version=21;testing.expect(t,!game_save_oil_work_valid(&restored));restored.version=GAME_SAVE_VERSION
  restored.alive[1]=!restored.alive[1];testing.expect(t,!game_save_oil_work_valid(&restored));restored.alive[1]=!restored.alive[1]
  loaded:=Match_State{world=restored.world,assets=m.assets,motions=restored.motions,alive=restored.alive,hit_points=restored.hit_points,orders=restored.orders,attacks=restored.attacks,build_orders=restored.build_orders,harvest_orders=restored.harvest_orders,gold_mine_stock=restored.gold_mine_stock,selected_flags=restored.selected_flags,selected=restored.selected,speed_modifiers=restored.speed_modifiers,construction=restored.construction}
  bank,stock:=loaded.world.player_resources[0].oil,loaded.gold_mine_stock[4]
  if stage==0 {match_tick_oil_entry(&loaded,1)}else{match_advance_oil_work(&loaded)}
  testing.expect(t,loaded.world.player_resources[0].oil==bank && loaded.gold_mine_stock[4]==stock)
  if stage==1 {testing.expect(t,loaded.harvest_orders[1].work_ticks==149 && !loaded.alive[1])}
 }}
}

@(test)
legacy_visible_oil_work_enters_containment_without_reserving_again :: proc(t:^testing.T) {
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m)
 m.harvest_orders[1].phase=.Mining;m.harvest_orders[1].cargo_flags=0x20;m.harvest_orders[1].work_ticks=77;m.gold_mine_stock[4]=19
 match_advance_oil_work(&m)
 testing.expect(t,match_oil_contained(&m,1) && m.harvest_orders[1].work_ticks==77 && m.gold_mine_stock[4]==19)
 match_advance_oil_work(&m)
 testing.expect(t,m.harvest_orders[1].work_ticks==76 && m.gold_mine_stock[4]==19 && m.world.player_resources[0].oil==1000)
}

@(test)
online_oil_entry_accepts_the_coarse_branch_and_drops_selection_once :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 previous,seat,has_view,applied:=online_state,online_seat,online_has_view,online_applied_tick
 defer {online_state=previous;online_seat=seat;online_has_view=has_view;online_applied_tick=applied}
 old_error:=online_error;online_error="";defer {delete(online_error);online_error=old_error}
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m)
 entities:=[dynamic]Worker_Entity{};defer delete(entities)
 append(&entities,Worker_Entity{id=2,kind=26,owner=0,hp=150,motion={x=10*32+16,y=12*32+16,state=3,mine_entry_stage=1}})
 online_seat=0;online_has_view=false;online_applied_tick=0
 online_state={has_view=true,view_tick=1,tick=1,view={slot=0,width=m.world.width,height=m.world.height,era=m.world.era,visible=m.fog.visible,explored=m.fog.explored,tiles=m.world.tiles,terrain_flags=m.world.terrain_flags,entities=entities}}
 testing.expect(t,online_project_match(&m) && !m.selected_flags[1] && m.selected==-1 && m.alive[1])
 m.selected_flags[1]=true;m.selected=1;online_state.view_tick=2
 testing.expect(t,online_project_match(&m) && m.selected_flags[1] && m.selected==1)
}

@(test)
oil_final_reservation_keeps_its_load_without_reinventing_a_return_source :: proc(t:^testing.T) {
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m);m.gold_mine_stock[4]=1;m.selected=4;m.selected_flags[4]=true
 oil_test_enter(&m)
 testing.expect(t,!m.alive[4] && m.hit_points[4]==0 && m.selected==-1 && !m.selected_flags[4] && m.gold_mine_stock[4]==0 && !m.alive[1] && m.harvest_orders[1].cargo_flags==0x30 && m.motions[1].wait==1 && m.motions[4].frame==2)
 match_advance_oil_work(&m)
 testing.expect(t,m.alive[1] && m.harvest_orders[1].return_only && m.harvest_orders[1].cargo_flags==0x30 && m.harvest_orders[1].phase==.To_Depot)
 move_order_clear(&m.orders[1]);tanker_motion_clear(&m.motions[1]);m.world.units[1].x,m.world.units[1].y=22,24;m.motions[1].x,m.motions[1].y=22*32+16,24*32+16;m.harvest_orders[1].exit_wait=0;m.harvest_orders[1].oil_route_pending=false
 oil_test_enter(&m)
 testing.expect(t,m.harvest_orders[1].phase==.Depositing && m.harvest_orders[1].cargo_flags==0x10 && m.world.player_resources[0].oil==1125)
 for _ in 0..<150 {match_advance_oil_work(&m)}
 testing.expect(t,m.alive[1] && m.harvest_orders[1].return_only && !m.harvest_orders[1].oil_route_pending)
}

@(test)
oil_destroyed_depot_releases_empty_depositors_at_the_next_update :: proc(t:^testing.T) {
 m:=oil_work_test_match(true,true,true);defer transport_test_destroy(&m);oil_test_enter(&m)
 m.alive[8]=false;m.hit_points[8]=0;match_sync_oil_platform_frames(&m)
 testing.expect(t,m.harvest_orders[1].work_ticks==1 && m.motions[1].wait==1)
 match_advance_oil_work(&m)
 testing.expect(t,m.alive[1] && m.harvest_orders[1].phase==.Exiting_Depot && m.harvest_orders[1].exit_wait==25 && m.harvest_orders[1].oil_route_pending && m.world.player_resources[0].oil==1125)
}

@(test)
oil_return_retains_a_dead_remembered_platform_until_exit_admission :: proc(t:^testing.T) {
 m:=oil_work_test_match(true,true,true);defer transport_test_destroy(&m)
 m.harvest_orders[1].active=false;m.harvest_orders[1].cargo_flags=0x38;m.alive[4]=false;m.hit_points[4]=0
 testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
 testing.expect(t,!m.harvest_orders[1].return_only && m.harvest_orders[1].mine==4)
 move_order_clear(&m.orders[1]);oil_test_enter(&m)
 for _ in 0..<150 {match_advance_oil_work(&m)}
 testing.expect(t,m.alive[1] && m.motions[1].tanker_stop && !m.harvest_orders[1].oil_route_pending && m.harvest_orders[1].mine==4 && m.harvest_orders[1].cargo_flags==0x10)
}

@(test)
oil_last_reservation_releases_both_contained_tankers_without_exit_overlap :: proc(t:^testing.T) {
 m:=oil_work_test_match(false,true,true);defer transport_test_destroy(&m);m.gold_mine_stock[4]=2
 match_advance_oil_work(&m)
 m.world.units[9]={kind=26,owner=0,x=16,y=12};m.motions[9]={x=16*32+16,y=12*32+16,state=2};m.alive[9]=true;m.hit_points[9]=150
 m.harvest_orders[9]={active=true,source=.Oil,mine=4,depot=-1,phase=.To_Mine}
 match_commit_oil_entry(&m,9,4,true)
 for _ in 0..<3 {match_tick_oil_entry(&m,1);match_tick_oil_entry(&m,9)}
 match_sync_oil_platform_frames(&m)
 testing.expect(t,!m.alive[4] && !m.alive[1] && !m.alive[9] && m.gold_mine_stock[4]==0 && m.harvest_orders[1].cargo_flags==0x38 && m.harvest_orders[9].cargo_flags==0x30 && m.motions[1].wait==1 && m.motions[9].wait==1)
 match_advance_oil_work(&m)
 testing.expect(t,m.alive[1] && m.alive[9] && !m.harvest_orders[1].return_only && m.harvest_orders[9].return_only && m.harvest_orders[1].exit_wait==25 && m.harvest_orders[9].exit_wait==25)
 testing.expect(t,m.world.units[1].x!=m.world.units[9].x || m.world.units[1].y!=m.world.units[9].y)
}

@(test)
oil_legacy_delivery_policy_is_normalized_from_the_saved_cargo_byte :: proc(t:^testing.T) {
 m:=oil_work_test_match(true,true,true);defer transport_test_destroy(&m)
 // Earlier saves could mark a depleted final load as resumable. The cargo
 // byte is authoritative, so entry must also make this state saveable.
 m.harvest_orders[1].cargo_flags=0x30;m.harvest_orders[1].return_only=false
 oil_test_enter(&m)
 testing.expect(t,m.harvest_orders[1].return_only && m.harvest_orders[1].cargo_flags==0x10 && m.harvest_orders[1].phase==.Depositing && m.world.player_resources[0].oil==1125)
}
