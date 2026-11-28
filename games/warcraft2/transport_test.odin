package warcraft2

import "core:testing"
import "core:encoding/json"
import "core:sync"
import sdl "vendor:sdl3"

transport_test_match :: proc() -> Match_State {
 m:Match_State
 m.world={width=32,height=16,units=make([]Placed_Unit,10),tiles=make([]u16,512),terrain_flags=make([]u16,512),region_ids=make([]u16,512)}
 for y in 0..<16 {for x in 0..<32 {
  i:=y*32+x;m.world.terrain_flags[i]=1;m.world.region_ids[i]=0x4000
  if x>=10 && x<=21 {m.world.terrain_flags[i]=0x40;m.world.region_ids[i]=0xffff}
  if x==10 || x==21 {m.world.terrain_flags[i]=2;m.world.region_ids[i]=0x4000}
 }}
 m.assets.rules=make([]Unit_Rule,128);m.assets.movement_masks=make([]u16,4);m.assets.movement_flags=make([]u16,4)
 m.assets.movement_masks[0]=0x9ce;m.assets.movement_masks[1]=0x200;m.assets.movement_masks[2]=0x903;m.assets.movement_masks[3]=0x901
 m.assets.movement_flags[1]=6;m.assets.movement_flags[2]=10;m.assets.movement_flags[3]=10
 m.assets.rules[2]={kind=2,flags=0x101,footprint_w=1,footprint_h=1,max_hp=30}
 m.assets.rules[10]={kind=10,flags=0x20001,footprint_w=1,footprint_h=1,max_hp=60,initial_mana=50}
 m.assets.rules[28]={kind=28,flags=0x408,footprint_w=1,footprint_h=1,max_hp=150,movement_class=2}
 m.assets.rules[29]=m.assets.rules[28];m.assets.rules[29].kind=29
 for &unit,i in m.world.units {unit={x=8,y=u16(7+i%3),kind=2,owner=0}}
 m.world.units[0]={x=10,y=8,kind=28,owner=0};m.world.units[8]={x=21,y=8,kind=29,owner=1};m.world.units[9]={x=28,y=10,kind=2,owner=1}
 match_grow_entity_state(&m)
 for unit,i in m.world.units {m.alive[i]=true;m.hit_points[i]=m.assets.rules[unit.kind].max_hp;m.motions[i]={x=i16(int(unit.x)*32+16),y=i16(int(unit.y)*32+16)}}
 m.world.ai_unit_kind_counts=native_ai_unit_kind_counts_for_world(&m.world)
 m.world.ai_condition_counters=native_ai_condition_counters_for_world(&m.world,&m.assets)
 for owner in 0..<8 {m.offline_relationships[owner][owner]=1}
 m.fog=fog_of_war_create(32,16);for &v in m.fog.visible {v=true};for &e in m.fog.explored {e=true}
 m.render_order=make([]int,10);m.render_order_count=initialize_native_draw_order(m.render_order,m.motions)
 return m
}
transport_test_destroy :: proc(m:^Match_State) {
 destroy_pud(&m.world);delete(m.assets.rules);delete(m.assets.movement_masks);delete(m.assets.movement_flags)
 for &order in m.orders {move_order_clear(&order)}
 delete(m.orders);delete(m.attacks);delete(m.motions);delete(m.alive);delete(m.hit_points);delete(m.selected_flags)
 delete(m.speed_modifiers);delete(m.bloodlust_ticks);delete(m.invisibility_ticks);delete(m.flame_shield_ticks);delete(m.unholy_armor_ticks)
 delete(m.mana);delete(m.mana_regen_timer);delete(m.ai_dispatch_states);delete(m.ai_resume_states)
 delete(m.construction);delete(m.build_orders);delete(m.harvest_orders);delete(m.capture_targets);delete(m.transport_tasks);delete(m.transport);delete(m.passenger_carriers);delete(m.passenger_delivered)
 delete(m.training_orders);delete(m.research_orders);delete(m.gold_mine_stock);delete(m.raised_corpse_used);delete(m.render_order)
 fog_of_war_destroy(&m.fog)
}

@(test)
transports_keep_six_live_passengers_and_unload_without_duplicate_counts :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 initial_counts:=m.world.ai_unit_kind_counts;initial_conditions:=m.world.ai_condition_counters
 m.selected=1;m.selected_flags[1]=true
 for passenger in 1..=6 {
  testing.expect(t,match_start_board(&m,passenger,0));match_advance_transports(&m)
  testing.expect(t,match_transport_loaded(&m,passenger) && !m.alive[passenger] && m.hit_points[passenger]>0)
 }
 testing.expect(t,transport_cargo_count(m.transport[0])==6 && !match_start_board(&m,7,0),"A full ship must retain exactly six living passengers")
 testing.expect(t,m.world.ai_unit_kind_counts==initial_counts && m.world.ai_condition_counters==initial_conditions,"Boarding is not a death or a new unit")
 testing.expect(t,m.selected<0 && !m.selected_flags[1],"Boarding drops the passenger's selection")
 testing.expect(t,!match_start_board(&m,7,8),"Allied/enemy ownership is not interchangeable with the native same-owner gate")
 m.render_order_count=compact_native_draw_order(m.render_order,m.render_order_count,m.alive)
 testing.expect(t,match_start_unload_current(&m,0,3));match_advance_transports(&m)
 testing.expect(t,m.alive[2] && !match_transport_loaded(&m,2) && transport_cargo_count(m.transport[0])==5)
 shown:=false;for i in 0..<m.render_order_count {if m.render_order[i]==2 {shown=true}}
 testing.expect(t,shown,"An unloaded unit must re-enter the renderer's compacted draw list")
 testing.expect(t,!match_start_unload_current(&m,0,3) && !match_start_unload_current(&m,0,999),"Duplicate and foreign IDs cannot unload a second copy")
 testing.expect(t,match_start_transport_move(&m,0,10,8,true));match_advance_transports(&m)
 testing.expect(t,transport_cargo_count(m.transport[0])==0 && m.world.ai_unit_kind_counts==initial_counts && m.world.ai_condition_counters==initial_conditions)
 for passenger in 1..=6 {testing.expect(t,m.alive[passenger] && m.passenger_carriers[passenger]<0)}
}

@(test)
transport_loss_retires_hidden_cargo_once_and_leaves_no_raisable_corpses :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 testing.expect(t,match_start_board(&m,1,0));match_advance_transports(&m)
 before:=m.world.ai_unit_kind_counts.peons[0]
 m.alive[0]=false;m.hit_points[0]=0
 match_transport_loss_cleanup(&m)
 testing.expect(t,!m.alive[1] && m.hit_points[1]==0 && m.passenger_carriers[1]<0 && m.raised_corpse_used[1] && transport_cargo_count(m.transport[0])==0,"A lost ship must retire its hidden passenger without a map corpse")
 testing.expect(t,m.world.ai_unit_kind_counts.peons[0]==before-1)
 counts:=m.world.ai_unit_kind_counts;match_transport_loss_cleanup(&m)
 testing.expect(t,m.world.ai_unit_kind_counts==counts && !match_start_unload_current(&m,0,2),"Later ticks cannot retire or unload the passenger again")
}

@(test)
transport_boarding_routes_and_stop_do_not_cross_land_water_masks :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 m.motions[0]={x=16*32+16,y=8*32+16};m.world.units[0].x=16
 testing.expect(t,match_start_board(&m,1,0))
 testing.expect(t,m.orders[0].custom_movement && m.orders[0].movement_class==3 && m.orders[0].active,"Carrier docking uses native shore movement class 3")
 for point in m.orders[0].path {testing.expect(t,m.world.terrain_flags[int(point.y)*32+int(point.x)]&m.assets.movement_masks[3]==0,"Ship route must remain on water/shore")}
 for point in m.orders[1].path {testing.expect(t,m.world.terrain_flags[int(point.y)*32+int(point.x)]&m.assets.movement_masks[0]==0,"Passenger route must remain on ground")}
 m.selected_flags[1]=true
 _=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)
 testing.expect(t,m.transport[1].action==.NONE && !m.orders[1].active,"Stop must cancel the pending boarding intention")
 for &flag in m.world.terrain_flags {flag=1}
 testing.expect(t,match_start_board(&m,1,0) && m.transport[0].route_pending && !m.orders[0].active,"The native intention may be admitted without inventing a reachable coast")
 _=match_transport_prepare_motion(&m,0)
 testing.expect(t,!m.orders[0].active && m.transport[0].native_order==32 && m.transport[0].action==.NONE)
}

@(test)
online_transport_portraits_and_unload_key_send_authoritative_intentions :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 old_seat,old_active,old_chat,old_orders:=online_seat,online_active,online_chat_open,online_orders
 defer {delete(online_orders);online_orders=old_orders;online_seat=old_seat;online_active=old_active;online_chat_open=old_chat}
 online_orders=nil;online_seat=0;online_active=true;online_chat_open=false
 hotkeys_ensure("",false);defer hotkeys_shutdown()
 m:=transport_test_match();defer transport_test_destroy(&m)
 testing.expect(t,match_start_board(&m,1,0));match_advance_transports(&m)
 m.selected=0;m.selected_flags[0]=true
 cam_x,cam_y,zoom:=f32(0),f32(0),f32(24);choice,page:=0,0;build:=false;spell:Spell_Target_Mode;mode:Hud_Order_Target
 event:sdl.Event;event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT;event.button.x,event.button.y=120,290
 _=online_match_input(&m,event,&cam_x,&cam_y,&zoom,&choice,&build,&page,&spell,&mode)
 testing.expect(t,len(online_orders)==1 && online_orders[0].command==19 && online_orders[0].entity==1 && online_orders[0].argument==2 && !m.alive[1],"A cargo portrait queues Unload One without changing projected state or panning the minimap")
 event.key.type=.KEY_DOWN;event.key.scancode=.U
 _=online_match_input(&m,event,&cam_x,&cam_y,&zoom,&choice,&build,&page,&spell,&mode)
 testing.expect(t,len(online_orders)==2 && online_orders[1].command==19 && online_orders[1].argument==0,"The editable Unload key activates the native slot-2 command")
 m.selected_flags[0]=false;m.selected_flags[2]=true;m.selected=2
 mode=.MOVE;event={};event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT;event.button.x=HUD_WIDTH+10.5*24;event.button.y=8.5*24
 _=online_match_input(&m,event,&cam_x,&cam_y,&zoom,&choice,&build,&page,&spell,&mode)
 testing.expect(t,len(online_orders)==3 && online_orders[2].command==18 && online_orders[2].entity==3 && online_orders[2].argument==1 && mode==.NONE,"Explicit Move onto an owned carrier resolves to boarding")
 mode=.MOVE
 handled,issued:=transport_offline_input(&m,event,0,cam_x,cam_y,zoom,&mode,false)
 testing.expect(t,handled && issued==1 && mode==.NONE && m.transport[2].action==.BOARD,"Offline explicit Move uses the same boarding intention")
}

@(test)
transport_save_roundtrip_preserves_manifest_pending_boarding_and_timers :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 testing.expect(t,match_start_board(&m,1,0));match_advance_transports(&m)
 testing.expect(t,match_start_board(&m,2,0))
 match_transport_loss_cleanup(&m)
 testing.expect(t,m.transport[1].native_order==36,"A living passenger's hidden-map state is not a carrier-loss cleanup target")
 testing.expect(t,match_start_transport_move(&m,0,16,8) && m.transport[0].departing && m.transport[0].native_order==31)
 m.transport[0].route_failures=2;m.transport[0].route_wait=15
 m.speed_modifiers[1]=-99;m.bloodlust_ticks[1]=77
 shots:=make([]Projectile,PROJECTILE_POOL_CAPACITY);defer delete(shots)
 deaths:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(deaths)
 impacts:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(impacts)
 runes:=make([]Rune_Trap,RUNE_TRAP_CAPACITY);defer delete(runes)
 source:=Game_Save{version=GAME_SAVE_VERSION,map_path="transport-fixture.wcamap",world=m.world,motions=m.motions,speed_modifiers=m.speed_modifiers,bloodlust_ticks=m.bloodlust_ticks,invisibility_ticks=m.invisibility_ticks,flame_shield_ticks=m.flame_shield_ticks,unholy_armor_ticks=m.unholy_armor_ticks,orders=m.orders,attacks=m.attacks,ai_dispatch_states=m.ai_dispatch_states,ai_resume_states=m.ai_resume_states,alive=m.alive,hit_points=m.hit_points,mana=m.mana,mana_regen_timer=m.mana_regen_timer,selected_flags=m.selected_flags,construction=m.construction,build_orders=m.build_orders,harvest_orders=m.harvest_orders,capture_targets=m.capture_targets,transport=m.transport,transport_tasks=m.transport_tasks,passenger_carriers=m.passenger_carriers,passenger_delivered=m.passenger_delivered,training_orders=m.training_orders,research_orders=m.research_orders,raised_corpse_used=m.raised_corpse_used,gold_mine_stock=m.gold_mine_stock,projectiles=shots,death_effects=deaths,impact_effects=impacts,rune_traps=runes,fog=m.fog,selected=0,zoom=24}
 if !testing.expect(t,game_save_validate(&source)) {return}
 raw,err:=json.marshal(source);defer delete(raw)
 if !testing.expect(t,err==nil) {return}
 restored:Game_Save;defer game_save_destroy(&restored)
 parse_error:=json.unmarshal(raw,&restored);restored.owns_map_path=true
 if !testing.expect(t,parse_error==nil && game_save_validate(&restored)) {return}
 testing.expect(t,!restored.alive[1] && restored.hit_points[1]==30 && restored.transport[0].cargo[0]==2 && restored.passenger_carriers[1]==0 && restored.transport[2].action==.BOARD && restored.transport[2].target==1 && restored.speed_modifiers[1]==-99 && restored.bloodlust_ticks[1]==77)
 testing.expect(t,restored.transport[0].route_failures==2 && restored.transport[0].route_wait==15)
 testing.expect(t,restored.transport[0].route_step==2)
 restored.transport[0].route_step=3
 testing.expect(t,!game_save_validate(&restored),"Only original fine/coarse waypoint strides are valid")
 restored.transport[0].route_step=2;restored.version=12
 testing.expect(t,!game_save_validate(&restored),"A version-12 save cannot claim native waypoint metadata")
 restored.transport[0].route_step=0
 testing.expect(t,game_save_validate(&restored),"Previous saves remain readable without native-cache metadata")
 restored.version=GAME_SAVE_VERSION;restored.transport[0].route_step=2
 restored.transport[0].route_failures=15
 testing.expect(t,!game_save_validate(&restored),"The terminal native retry count must already have been cleared")
 restored.transport[0].route_failures=0;restored.transport[0].route_stop=true
 testing.expect(t,!game_save_validate(&restored),"A queued idle transition cannot retain an active walk route")
 restored.transport[0].route_stop=false;restored.transport[0].route_failures=2
 testing.expect(t,restored.transport[0].departing && restored.transport[0].native_order==31 && restored.transport[0].goal_x==16 && restored.transport[0].goal_y==8,"A departure save must retain the final destination, not replace it with the intermediate anchor")
 restored.transport[0].native_order=30
 testing.expect(t,!game_save_validate(&restored),"A departure cannot claim it is already in the approach leg")
 restored.transport[0].native_order=31
 restored.transport[0].cargo[1]=2
 testing.expect(t,!game_save_validate(&restored),"Duplicate cargo IDs must not survive a save")
 restored.transport[0].cargo[1]=0;restored.alive[1]=true
 testing.expect(t,!game_save_validate(&restored),"A unit cannot be simultaneously on the map and aboard")
 restored.alive[1]=false;restored.passenger_carriers[1]=8
 testing.expect(t,!game_save_validate(&restored),"Manifest/carrier disagreement must be rejected")
 restored.passenger_carriers[1]=0;restored.orders[0].custom_movement=true;restored.orders[0].movement_class=99
 testing.expect(t,!game_save_validate(&restored),"A save cannot select an arbitrary movement table")
}

@(test)
transport_projection_keeps_cargo_hidden_and_rejects_duplicate_or_enemy_manifests :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 prior,prior_seat,prior_has,prior_tick,prior_error:=online_state,online_seat,online_has_view,online_applied_tick,online_error
 online_state={};online_error="";online_seat=0;online_has_view=false
 defer {delete(online_error);online_state=prior;online_seat=prior_seat;online_has_view=prior_has;online_applied_tick=prior_tick;online_error=prior_error}
 m:=transport_test_match();defer transport_test_destroy(&m)
 e:=Worker_Entity{id=1,kind=28,owner=0,motion=m.motions[0],hp=150,max_hp=150,transport_order=32}
 e.passengers=make([]Worker_Passenger,6);defer delete(e.passengers)
 e.passengers[0]={id=2,kind=2,hp=23,max_hp=30}
 entities:=make([dynamic]Worker_Entity);defer delete(entities);append(&entities,e)
 online_state.has_view=true;online_state.view_tick=1
 online_state.view={slot=0,width=32,height=16,era=0,tiles=m.world.tiles,terrain_flags=m.world.terrain_flags,visible=m.fog.visible,explored=m.fog.explored,entities=entities}
 testing.expect(t,online_project_match(&m) && m.alive[0] && !m.alive[1] && m.transport[0].cargo[0]==2 && m.world.units[1].kind==2 && m.hit_points[1]==23 && m.passenger_carriers[1]==0)
 online_state.view_tick=2;online_state.view.entities[0].passengers[1]=e.passengers[0]
 testing.expect(t,!online_project_match(&m),"A duplicate projected passenger cannot overwrite another entity")
 online_state.view.entities[0].passengers[1]={};online_state.view.entities[0].owner=1
 testing.expect(t,!online_project_match(&m),"A playing recipient cannot receive enemy cargo metadata")
 online_seat=8;online_has_view=false
 testing.expect(t,online_project_match(&m),"Observers can inspect cargo without acquiring a playing seat")
}

@(test)
passive_transport_keeps_its_route_when_it_remembers_an_aggressor :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 m.transport[0].action=.DOCK;m.attacks[0].aggressor_id=10
 _=match_acquire_combat_targets(&m)
 testing.expect(t,m.transport[0].action==.DOCK,"A passive transport cannot cancel its docking intention to start an attack it cannot perform")
}

@(test)
transport_leaves_shore_then_reissues_sailing_with_its_cargo :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 testing.expect(t,match_start_board(&m,1,0));match_advance_transports(&m)
 testing.expect(t,match_start_transport_move(&m,0,16,8))
 testing.expect(t,m.transport[0].departing && m.transport[0].native_order==31 && m.orders[0].custom_movement,"A shoreline departure must use a separate class-3 leg")
 last:=m.orders[0].path[len(m.orders[0].path)-1]
 testing.expect(t,((int(last.x)|int(last.y))&1)==0 && m.world.terrain_flags[int(last.y)*32+int(last.x)]&m.assets.movement_masks[2]==0,"Departure searches select even normal-water anchors")
 m.motions[0].x,m.motions[0].y=last.x*32+16,last.y*32+16
 move_order_clear(&m.orders[0]);match_advance_transports(&m)
 testing.expect(t,!m.transport[0].departing && m.transport[0].native_order==3 && m.transport[0].action==.DOCK && m.orders[0].active && !m.orders[0].custom_movement,"The completed departure reissues the final goal under the ordinary ship mask")
 testing.expect(t,m.transport[0].cargo[0]==2 && match_transport_loaded(&m,1),"Changing movement legs must preserve manifested cargo")
 for point in m.orders[0].path {testing.expect(t,m.world.terrain_flags[int(point.y)*32+int(point.x)]&m.assets.movement_masks[2]==0,"Open-water sailing cannot cut across shore cells")}
 final:=m.orders[0].path[len(m.orders[0].path)-1]
 testing.expect(t,final.x==16 && final.y==8)
 m.motions[0].x,m.motions[0].y=16*32+16,8*32+16
 move_order_clear(&m.orders[0]);match_advance_transports(&m)
 testing.expect(t,m.transport[0].action==.NONE && m.transport[0].native_order==2 && match_transport_loaded(&m,1))
}

@(test)
transport_departure_replacement_and_blocked_exit_preserve_valid_orders :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 testing.expect(t,match_start_transport_move(&m,0,16,8) && m.transport[0].departing)
 testing.expect(t,match_start_transport_move(&m,0,18,10) && m.transport[0].departing && m.transport[0].goal_x==18 && m.transport[0].goal_y==10,"A replacement must not resume the previous sailing destination")
 m.selected_flags[0]=true
 _=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)
 testing.expect(t,m.transport[0].action==.NONE && !m.transport[0].departing && !m.orders[0].active,"Stop cancels both the departure leg and its deferred destination")
 // Keep a reachable shore route but remove all normal-water exit anchors.
 // The old implementation sailed the entire trip under class 3.
 for y in 0..<16 {for x in 10..=21 {m.world.terrain_flags[y*32+x]=2}}
 testing.expect(t,match_start_transport_move(&m,0,20,8) && !m.orders[0].active && m.transport[0].route_pending,"No-exit commands are admitted, then resolved by the native handler decision")
 _=match_transport_prepare_motion(&m,0)
 testing.expect(t,m.transport[0].native_order==32 && !m.orders[0].active && m.transport[0].action==.NONE,"A failed departure cannot invent a normal sailing leg")
}

@(test)
transport_land_click_uses_native_coast_in_the_requested_region :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 for y in 0..<16 {for x in 21..<32 {m.world.region_ids[y*32+x]=0x4001}}
 m.world.units[0].x=16;m.motions[0].x=16*32+16
 m.world.units[8].y=12;m.motions[8].y=12*32+16
 if !testing.expect(t,match_start_transport_move(&m,0,29,8),"An inland click can clip to the coast even when no shore lies in Arena's former radius-6 candidate box") {return}
 testing.expect(t,m.transport[0].goal_x==21 && m.transport[0].goal_y==8 && m.transport[0].native_order==30 && !m.transport[0].departing,"The native line clip must keep the requested land region's shore")
 endpoint:=m.orders[0].path[len(m.orders[0].path)-1]
 testing.expect(t,endpoint.x==21 && endpoint.y==8 && m.orders[0].custom_movement)
 // Move onto an owned passenger on that landmass uses the same destination
 // gate, followed by a ground approach to the coast rather than to water.
 m.world.units[1].x,m.world.units[1].y=29,8
 m.motions[1].x,m.motions[1].y=29*32+16,8*32+16
 testing.expect(t,match_start_board(&m,1,0))
 testing.expect(t,m.transport[0].goal_x==21 && m.transport[1].action==.BOARD)
 for point in m.orders[1].path {testing.expect(t,point.x>=22 && m.world.terrain_flags[int(point.y)*32+int(point.x)]&m.assets.movement_masks[0]==0,"The passenger's approach stays on the requested landmass")}
}

@(test)
transport_blocked_native_goal_does_not_choose_a_cheaper_alternative_coast :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 for y in 0..<16 {for x in 21..<32 {m.world.region_ids[y*32+x]=0x4001}}
 m.world.units[0].x=16;m.motions[0].x=16*32+16
 m.world.units[8].y=12;m.motions[8].y=12*32+16
 testing.expect(t,match_start_transport_move(&m,0,16,10))
 m.world.units[2].x,m.world.units[2].y=21,8
 m.motions[2].x,m.motions[2].y=21*32+16,8*32+16
 sqm:=transport_live_sqm(&m);defer delete(sqm)
 testing.expect(t,sqm[8*32+21]&0x100!=0 && m.world.terrain_flags[8*32+21]==2,"Native selectors need live occupancy without mutating the terrain grid")
 testing.expect(t,match_start_transport_move(&m,0,29,8) && m.orders[0].active,"The native planner retains a route through unit occupancy; the step gate handles that occupant")
 testing.expect(t,m.transport[0].goal_x==21 && m.transport[0].goal_y==8 && m.orders[0].active && !m.transport[0].route_pending,"Admission must not replace the native destination with an adjacent beach")
 before:=m.transport[0]
 m.motions[1].x=-16
 testing.expect(t,!match_start_board(&m,1,0) && m.transport[0]==before,"An off-map passenger anchor must be rejected before indexing the native coordinate grid")
}

@(test)
transport_cached_blocked_step_waits_without_moving_and_cancels_at_limit :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 testing.expect(t,match_start_board(&m,1,0));match_advance_transports(&m)
 m.world.units[0].x=16;m.motions[0].x=16*32+16
 m.world.units[8].y=12;m.motions[8].y=12*32+16
 if !testing.expect(t,match_start_transport_move(&m,0,20,8)) {return}
 first:=m.orders[0].path[m.orders[0].next]
 m.world.units[8].owner=0;m.world.units[8].x,m.world.units[8].y=u16(first.x),u16(first.y)
 m.motions[8].x,m.motions[8].y=first.x*32+16,first.y*32+16;m.motions[8].state=3
 m.orders[8]={path=make([]Move_Point,1),active=true};m.orders[8].path[0]={24,8}
 x,y:=m.motions[0].x,m.motions[0].y
 testing.expect(t,!match_transport_prepare_motion(&m,0) && m.transport[0].route_failures==1 && m.transport[0].route_wait==15 && m.orders[0].active && !m.transport[0].route_pending,"A moving ally retains the cached route and sets the native wait")
 for _ in 0..<14 {testing.expect(t,!match_transport_prepare_motion(&m,0))}
 testing.expect(t,m.motions[0].x==x && m.motions[0].y==y && match_transport_loaded(&m,1),"A blocked carrier and its cargo cannot drift through a waypoint during retry waits")
 m.world.units[8].x=24;m.motions[8].x=24*32+16
 testing.expect(t,match_transport_prepare_motion(&m,0) && m.transport[0].route_wait==0 && m.orders[0].active,"A freed waypoint resumes after the wait")
 m.world.units[8].x=u16(first.x);m.motions[8].x=first.x*32+16
 m.transport[0].route_failures=14
 testing.expect(t,!match_transport_prepare_motion(&m,0) && m.transport[0].route_stop && m.transport[0].route_wait==15 && !m.orders[0].active,"The fifteenth block queues idle instead of leaving a live walk route")
 for _ in 0..<15 {_=match_transport_prepare_motion(&m,0);match_advance_transports(&m)}
 testing.expect(t,m.transport[0].action==.NONE && !m.transport[0].route_stop && m.transport[0].route_failures==0 && m.transport[0].native_order==2 && match_transport_loaded(&m,1))
}

@(test)
transport_static_block_invalidates_the_route_without_animating_through_it :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 m.world.units[0].x=16;m.motions[0].x=16*32+16
 m.world.units[8].y=12;m.motions[8].y=12*32+16
 if !testing.expect(t,match_start_transport_move(&m,0,20,8)) {return}
 for &flag in m.world.terrain_flags {flag=1};m.world.terrain_flags[8*32+16]=0x40
 x,y:=m.motions[0].x,m.motions[0].y
 testing.expect(t,!match_transport_prepare_motion(&m,0) && m.transport[0].route_pending && m.transport[0].route_wait==1 && !m.orders[0].active)
 testing.expect(t,!match_transport_prepare_motion(&m,0) && m.transport[0].action==.NONE && m.transport[0].native_order==2 && !m.transport[0].route_pending,"A failed rebuilt sailing route enters idle")
 testing.expect(t,m.transport[0].route_failures==1,"The native no-route branch preserves the retry word until a replacement intention")
 testing.expect(t,m.motions[0].x==x && m.motions[0].y==y)
}

@(test)
transport_refills_native_twenty_direction_caches_until_the_final_goal :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 testing.expect(t,match_start_board(&m,1,0));match_advance_transports(&m)
 delete(m.world.tiles);delete(m.world.terrain_flags);delete(m.world.region_ids)
 m.world.width=128;m.world.height=16
 m.world.tiles=make([]u16,2048);m.world.terrain_flags=make([]u16,2048);m.world.region_ids=make([]u16,2048)
 for &flag in m.world.terrain_flags {flag=0x40};for &region in m.world.region_ids {region=0xffff}
 for &alive,i in m.alive {alive=i==0}
 m.world.units[0].x=4;m.motions[0].x=4*32+16
 if !testing.expect(t,match_start_transport_move(&m,0,110,8)) {return}
 chunks:=0
 for _ in 0..<6 {
  if !testing.expect(t,m.orders[0].active && len(m.orders[0].path)<=20 && m.transport[0].route_step==2) {return}
  chunks+=1
  end:=m.orders[0].path[len(m.orders[0].path)-1]
  m.motions[0].x,m.motions[0].y=end.x*32+16,end.y*32+16
  move_order_clear(&m.orders[0]);match_advance_transports(&m)
  testing.expect(t,match_transport_loaded(&m,1),"Cache refill cannot lose or expose a passenger")
  if m.transport[0].action==.NONE {break}
  testing.expect(t,m.transport[0].route_pending && m.transport[0].goal_x==110,"A cache endpoint is not the final travel destination")
  testing.expect(t,match_transport_prepare_motion(&m,0))
 }
 testing.expect(t,chunks==3 && m.transport[0].action==.NONE && m.transport[0].native_order==2 && m.motions[0].x==110*32+16,"A long voyage must refill the 20-entry cache, then finish at its retained goal")
}

@(test)
transport_native_planner_detours_around_hard_structure_footprints :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 m.world.units[0].x=16;m.motions[0].x=16*32+16
 m.assets.rules[58]={kind=58,footprint_w=2,footprint_h=2,flags=0x20,max_hp=400}
 m.world.units[8]={kind=58,owner=1,x=18,y=8};m.motions[8]={x=18*32+32,y=8*32+32}
 sqm:=transport_live_sqm(&m);defer delete(sqm)
 testing.expect(t,sqm[8*32+18]&0x800!=0 && m.world.terrain_flags[8*32+18]&0x800==0,"Structure marks must block planning without becoming persistent terrain")
 if !testing.expect(t,match_start_transport_move(&m,0,26,8) && m.orders[0].active) {return}
 detour:=false
 for point in m.orders[0].path {
  if point.y!=8 {detour=true}
  testing.expect(t,!(point.x>=18 && point.x<20 && point.y>=8 && point.y<10),"Native waypoints cannot enter the hard structure footprint")
 }
 testing.expect(t,detour,"Hard structures must be routed around, rather than treated as ignorable mobile occupancy")
}

@(test)
transport_arrival_uses_the_ship_type_tolerance_on_both_grid_modes :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 for step:u8=1;step<=2;step+=1 {
  m.transport[0].route_step=step;m.transport[0].native_order=3
  m.transport[0].goal_x,m.transport[0].goal_y=11,9
  testing.expect(t,transport_goal_reached(&m,0),"The ship-type range addition does not depend on the coarse-grid bit")
  m.transport[0].native_order=30
  testing.expect(t,!transport_goal_reached(&m,0),"Docking uses the exact order-32 range rather than ordinary Move's tolerance")
  m.transport[0].native_order=6;m.transport[0].goal_x,m.transport[0].goal_y=12,10
  testing.expect(t,transport_goal_reached(&m,0))
 }
}

@(test)
transport_step_admission_ignores_air_oil_and_special_marks_but_blocks_structures :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 m.world.units[0].x=16;m.motions[0].x=16*32+16
 m.world.units[8].y=12;m.motions[8].y=12*32+16
 if !testing.expect(t,match_start_transport_move(&m,0,26,8)) {return}
 point:=m.orders[0].path[m.orders[0].next]
 px,py:=int(point.x),int(point.y)
 m.assets.rules[38]={kind=38,footprint_w=1,footprint_h=1,movement_class=1}
 m.world.units[8]={kind=38,owner=1,x=u16(px),y=u16(py)};m.motions[8]={x=i16(px*32+16),y=i16(py*32+16)}
 _,_,clear:=transport_next_clear(&m,0)
 testing.expect(t,clear,"Ships can pass under air-layer occupancy")
 m.assets.rules[93]={kind=93,footprint_w=3,footprint_h=3}
 m.world.units[8].kind=93;m.motions[8].x,m.motions[8].y=i16(px*32+48),i16(py*32+48)
 _,_,clear=transport_next_clear(&m,0)
 testing.expect(t,clear,"An oil patch does not reserve a mobile-unit cell")
 m.assets.rules[100]={kind=100,footprint_w=1,footprint_h=1}
 m.world.units[8].kind=100;m.motions[8].x,m.motions[8].y=i16(px*32+16),i16(py*32+16)
 _,_,clear=transport_next_clear(&m,0)
 testing.expect(t,clear,"Special kind-100 footprint flags do not block the ship mask")
 m.assets.rules[58]={kind=58,footprint_w=2,footprint_h=2}
 m.world.units[8].kind=58;m.motions[8].x,m.motions[8].y=i16(px*32+32),i16(py*32+32)
 _,_,clear=transport_next_clear(&m,0)
 testing.expect(t,!clear,"A hard structure footprint must still block the step")
}

@(test)
transport_initialized_fallback_row_detours_around_a_stationary_enemy :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 for &alive,i in m.alive {alive=i==0 || i==8}
 for &flag in m.world.terrain_flags {flag=0x40};for &region in m.world.region_ids {region=0xffff}
 m.world.units[0].x=16;m.motions[0].x=16*32+16
 m.world.units[8].x=18;m.motions[8].x=18*32+16;m.motions[8].state=2
 if !testing.expect(t,match_start_transport_move(&m,0,26,8) && m.orders[0].active) {return}
 detour:=false
 for p in m.orders[0].path {if p.y!=8 {detour=true};testing.expect(t,p!=(Move_Point{18,8}))}
 testing.expect(t,detour,"Passive ship movement uses initialized row 15, not a zero-filled relation row")
}
