package warcraft2
import "core:testing"
import "core:encoding/json"
import "core:sync"

tanker_test_match :: proc(delivery:bool=false) -> Match_State {
 m:=oil_route_test_match()
 script:=make([]u8,256,context.temp_allocator);script[52]=80;script[54]=80
 script[84]=140;script[86]=160;script[88]=140
 copy(script[140:],([]u8{0,3,140,0}));copy(script[160:],([]u8{0,13,16,7,1,13,16,7,1,3,160,0}))
 m.assets.script=script;m.motions[1].state=2;m.motions[1].pc=140;m.motions[1].wait=1
 if delivery {
  m.world.units[8].x,m.world.units[8].y=110,24;m.motions[8].x,m.motions[8].y=110*32+48,24*32+48
  m.harvest_orders[1]={source=.Oil,cargo_flags=0x30}
  _=start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1)
 } else {_=start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4)}
 return m
}

tanker_test_odd_step :: proc(t:^testing.T,m:^Match_State) {
 for _ in 0..<30 {
  if !testing.expect(t,match_tick_tanker_navigation(m,1)) {return}
  x,y:=(int(m.motions[1].x)-16)/32,(int(m.motions[1].y)-16)/32
  if ((x|y)&1)!=0 {return}
 }
 testing.expect(t,false,"No intermediate odd sprite tile")
}

@(test)
tanker_reserves_the_even_destination_before_sprite_motion :: proc(t:^testing.T) {
 m:=tanker_test_match();defer transport_test_destroy(&m)
 for _ in 0..<4 {testing.expect(t,match_tick_tanker_navigation(&m,1))}
 testing.expect(t,m.motions[1].tanker_active && m.motions[1].tanker_x==6 && m.motions[1].tanker_y==8 && m.motions[1].x==4*32+16)
 sqm:=movement_live_sqm(&m.world,&m.assets,m.motions,m.alive);defer delete(sqm)
 testing.expect(t,sqm[8*m.world.width+4]&0x100==0 && sqm[8*m.world.width+6]&0x100!=0)
 testing.expect(t,m.world.units[1].x==6 && m.world.units[1].y==8)
}

@(test)
tanker_stop_waits_for_the_walking_checkpoint_and_keeps_cargo :: proc(t:^testing.T) {
 m:=tanker_test_match(true);defer transport_test_destroy(&m);tanker_test_odd_step(t,&m)
 x,y:=m.motions[1].tanker_x,m.motions[1].tanker_y;before:=m.motions[1]
 testing.expect(t,hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)==1)
 testing.expect(t,m.motions[1].pc==before.pc && m.motions[1].x==before.x && m.motions[1].tanker_stop)
 for _ in 0..<8 {if !m.motions[1].tanker_active {break};_=match_tick_tanker_navigation(&m,1)}
 testing.expect(t,!m.motions[1].tanker_active && !m.orders[1].active && m.motions[1].x==x*32+16 && m.motions[1].y==y*32+16 && m.motions[1].wait==3 && m.harvest_orders[1].cargo_flags==0x30)
}

@(test)
tanker_move_and_resource_reissues_use_the_reserved_anchor :: proc(t:^testing.T) {
 for move in ([2]bool{false,true}) {
  m:=tanker_test_match();defer transport_test_destroy(&m);tanker_test_odd_step(t,&m)
  before:=m.motions[1]
  if move {route,ok:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,60,20);testing.expect(t,ok && route.native_point);move_order_clear(&m.orders[1]);m.orders[1]=route;worker_harvest_cancel(&m.harvest_orders[1])}
  else {m.world.units[4].x=90;m.motions[4].x=90*32+48;testing.expect(t,start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4))}
  testing.expect(t,m.motions[1].pc==before.pc && m.motions[1].x==before.x && m.orders[1].native_pending)
  for _ in 0..<8 {if !m.orders[1].native_pending {break};_=match_tick_tanker_navigation(&m,1)}
  testing.expect(t,m.motions[1].tanker_order==(3 if move else 23) && !m.orders[1].native_pending && m.motions[1].wait==3 && m.gold_mine_stock[4]==20)
 }
}

@(test)
tanker_latest_resource_command_replaces_a_queued_stop :: proc(t:^testing.T) {
 m:=tanker_test_match(true);defer transport_test_destroy(&m);tanker_test_odd_step(t,&m)
 _=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)
 testing.expect(t,m.motions[1].tanker_stop)
 testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
 testing.expect(t,!m.motions[1].tanker_stop && m.orders[1].native_pending)
 for _ in 0..<8 {if !m.orders[1].native_pending {break};_=match_tick_tanker_navigation(&m,1)}
 testing.expect(t,m.motions[1].tanker_active && m.motions[1].tanker_order==24 && m.harvest_orders[1].return_only && m.harvest_orders[1].cargo_flags==0x30)
}

@(test)
tanker_retry_exhaustion_queues_idle_without_losing_the_load :: proc(t:^testing.T) {
 m:=tanker_test_match(true);defer transport_test_destroy(&m)
 for _ in 0..<4 {_=match_tick_tanker_navigation(&m,1)}
 point:=m.orders[1].path[m.orders[1].next]
 m.world.units[9]={kind=26,owner=0,x=u16(point.x),y=u16(point.y)};m.motions[9]={x=point.x*32+16,y=point.y*32+16,state=3};m.alive[9]=true;m.hit_points[9]=150
 m.orders[9]={active=true,path=make([]Move_Point,1)};m.orders[9].path[0]={point.x+2,point.y}
 terminal:=false
 for _ in 0..<1000 {
  if !m.motions[1].tanker_active {break};_=match_tick_tanker_navigation(&m,1)
  testing.expect(t,m.motions[1].tanker_x!=point.x || m.motions[1].tanker_y!=point.y)
  if m.orders[1].native_stop {terminal=true;testing.expect(t,m.motions[1].tanker_stop && m.motions[1].wait==15);break}
 }
 testing.expect(t,terminal)
 for _ in 0..<20 {if !m.motions[1].tanker_active {break};_=match_tick_tanker_navigation(&m,1)}
 testing.expect(t,!m.orders[1].active && !m.motions[1].tanker_active && m.harvest_orders[1].route_blocked && m.harvest_orders[1].cargo_flags==0x30)
}

@(test)
tanker_native_move_finishes_without_resource_work :: proc(t:^testing.T) {
 m:=tanker_test_match();defer transport_test_destroy(&m)
 move_order_clear(&m.orders[1]);worker_harvest_cancel(&m.harvest_orders[1])
 route,ok:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,100,20);testing.expect(t,ok && route.native_order==3);m.orders[1]=route
 for _ in 0..<1000 {if !m.orders[1].active && !m.motions[1].tanker_active {break};_=match_tick_tanker_navigation(&m,1)}
 testing.expect(t,!m.orders[1].active && !m.motions[1].tanker_active && m.gold_mine_stock[4]==20 && m.world.player_resources[0].oil==1000)
 x,y:=motion_tile_anchor(m.motions[1],m.world.units[1],&m.assets);testing.expect(t,((x|y)&1)==0 && max(abs(x-100),abs(y-20))<=1)
}

@(test)
tanker_full_saves_resume_reserved_odd_queued_and_dead_target_states :: proc(t:^testing.T) {
 for delivery in ([2]bool{false,true}) {for stage in 0..<19 {
  m:=tanker_test_match(delivery);defer transport_test_destroy(&m)
  if stage==0 {for _ in 0..<4 {_=match_tick_tanker_navigation(&m,1)}}else if stage==6 {_=match_tick_tanker_navigation(&m,1)}else{tanker_test_odd_step(t,&m)}
  if stage>=7 && stage<10 {
   move_order_clear(&m.orders[1]);tanker_motion_clear(&m.motions[1]);m.harvest_orders[1]={active=true,source=.Oil,phase=.Depositing if delivery else .Mining,mine=4,depot=8,cargo_flags=0x18 if delivery else 0x38,inside_mine=!delivery}
   parent:=8 if delivery else 4;m.world.units[1].x,m.world.units[1].y=m.world.units[parent].x,m.world.units[parent].y;m.alive[1]=false;match_exit_oil_work(&m,1)
   if stage==8 {m.selected_flags[1]=true;_=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)}
   if stage==9 {route,ok:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,60,20);testing.expect(t,ok);m.orders[1]=route;worker_harvest_cancel(&m.harvest_orders[1])}
  }
  if stage>=10 && stage<12 {
   tanker_motion_clear(&m.motions[1]);move_order_clear(&m.orders[1]);m.world.units[1].x,m.world.units[1].y=4,8;m.motions[1].x,m.motions[1].y=4*32+16,8*32+16;_=native_motion_start(m.assets.script,&m.motions[1],26,2);m.motions[1].wait=9
   if delivery {m.harvest_orders[1]={source=.Oil,cargo_flags=0x30};_=start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1)}else{_=start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4)}
   _=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)
   if stage==11 {route,ok:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,60,20);testing.expect(t,ok);m.orders[1]=route;worker_harvest_cancel(&m.harvest_orders[1])}
  }
  if stage>=12 {
   tanker_motion_clear(&m.motions[1]);move_order_clear(&m.orders[1]);m.world.units[1].x,m.world.units[1].y=4,8;m.motions[1].x,m.motions[1].y=4*32+16,8*32+16;_=native_motion_start(m.assets.script,&m.motions[1],26,2)
   m.harvest_orders[1]={source=.Oil,mine=4,cargo_flags=0x38}
   if stage==12 {_=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)}
   if stage==13 {m.motions[1].tanker_hold=25;m.motions[1].wait=25;_=start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1);m.alive[8]=false;m.hit_points[8]=0}
   if stage==14 {
    m.harvest_orders[1]={active=true,source=.Oil,mine=4,phase=.Mining,inside_mine=true,cargo_flags=0x38}
    m.world.units[1].x,m.world.units[1].y=m.world.units[4].x,m.world.units[4].y;m.alive[1]=false;match_exit_oil_work(&m,1);m.alive[8]=false;m.hit_points[8]=0
   }
  }
  if stage==15 {
   m.alive[4]=false;m.hit_points[4]=0
   _=start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1);_=match_tick_tanker_navigation(&m,1)
  }
  if stage==16 || stage==18 {
   m.world.units[1].x,m.world.units[1].y=108,8;m.motions[1].x,m.motions[1].y=108*32+16,8*32+16;m.gold_mine_stock[4]=1
   m.harvest_orders[1]={active=true,source=.Oil,mine=4,depot=-1,phase=.To_Mine}
   match_commit_oil_entry(&m,1,4,true);for _ in 0..<3 {match_tick_oil_entry(&m,1)};match_sync_oil_platform_frames(&m)
   if stage==18 {match_advance_oil_work(&m)}
  }
  if stage==17 {
   m.world.units[1].x,m.world.units[1].y=m.world.units[8].x,m.world.units[8].y;m.motions[1].x,m.motions[1].y=i16(int(m.world.units[8].x)*32+16),i16(int(m.world.units[8].y)*32+16)
   m.harvest_orders[1]={active=true,source=.Oil,mine=4,depot=8,phase=.Depositing,cargo_flags=0x18,work_ticks=1};m.motions[1].wait=1;m.alive[1]=false;m.alive[8]=false;m.hit_points[8]=0;m.selected_flags[1]=false;m.selected=-1
  }
  if stage==2 {_=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)}
  if stage==3 {target:=int(m.orders[1].native_target)-1;m.alive[target]=false;m.hit_points[target]=0}
  if stage==4 {route,ok:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,60,20);testing.expect(t,ok);move_order_clear(&m.orders[1]);m.orders[1]=route;worker_harvest_cancel(&m.harvest_orders[1])}
  if stage==5 {
   point:=m.orders[1].path[m.orders[1].next]
   m.world.units[9]={kind=26,owner=0,x=u16(point.x),y=u16(point.y)};m.motions[9]={x=point.x*32+16,y=point.y*32+16,state=3};m.alive[9]=true;m.hit_points[9]=150
   m.orders[9]={active=true,path=make([]Move_Point,1)};m.orders[9].path[0]={point.x+2,point.y}
   for _ in 0..<1000 {if m.orders[1].native_stop {break};_=match_tick_tanker_navigation(&m,1)}
   testing.expect(t,m.orders[1].native_stop && m.motions[1].tanker_stop)
  }
  shots:=make([]Projectile,PROJECTILE_POOL_CAPACITY);defer delete(shots)
  deaths:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(deaths)
  impacts:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(impacts)
  runes:=make([]Rune_Trap,RUNE_TRAP_CAPACITY);defer delete(runes)
  source:=Game_Save{version=GAME_SAVE_VERSION,map_path="tanker-step.wcamap",world=m.world,motions=m.motions,speed_modifiers=m.speed_modifiers,bloodlust_ticks=m.bloodlust_ticks,invisibility_ticks=m.invisibility_ticks,flame_shield_ticks=m.flame_shield_ticks,unholy_armor_ticks=m.unholy_armor_ticks,orders=m.orders,attacks=m.attacks,ai_dispatch_states=m.ai_dispatch_states,ai_resume_states=m.ai_resume_states,alive=m.alive,hit_points=m.hit_points,mana=m.mana,mana_regen_timer=m.mana_regen_timer,selected_flags=m.selected_flags,construction=m.construction,build_orders=m.build_orders,harvest_orders=m.harvest_orders,capture_targets=m.capture_targets,transport=m.transport,transport_tasks=m.transport_tasks,passenger_carriers=m.passenger_carriers,passenger_delivered=m.passenger_delivered,training_orders=m.training_orders,research_orders=m.research_orders,raised_corpse_used=m.raised_corpse_used,gold_mine_stock=m.gold_mine_stock,projectiles=shots,death_effects=deaths,impact_effects=impacts,rune_traps=runes,fog=m.fog,selected=m.selected,zoom=24}
  testing.expect(t,game_save_validate(&source))
  raw,err:=json.marshal(source);if !testing.expect(t,err==nil) {return};defer delete(raw)
  restored:Game_Save;if !testing.expect(t,json.unmarshal(raw,&restored)==nil) {return};defer game_save_destroy(&restored);restored.owns_map_path=true
  testing.expect(t,game_save_validate(&restored));if restored.motions[1].tanker_active || restored.motions[1].tanker_hold>0 {restored.version=23;testing.expect(t,!game_save_tanker_navigation_valid(&restored));restored.version=GAME_SAVE_VERSION}
  restored.motions[1].tanker_x+=1;testing.expect(t,!game_save_tanker_navigation_valid(&restored));restored.motions[1].tanker_x-=1
  if restored.motions[1].tanker_active || restored.motions[1].tanker_hold>0 {previous_state:=restored.motions[1].state;restored.motions[1].state=1;testing.expect(t,!game_save_tanker_navigation_valid(&restored));restored.motions[1].state=previous_state}
  if stage<7 && (restored.motions[1].x!=restored.motions[1].tanker_x*32+16 || restored.motions[1].y!=restored.motions[1].tanker_y*32+16) {
   facing:=restored.motions[1].direction;restored.motions[1].direction=(facing+4)&7;testing.expect(t,!game_save_tanker_navigation_valid(&restored));restored.motions[1].direction=facing
  }
  loaded:=Match_State{world=restored.world,assets=m.assets,motions=restored.motions,alive=restored.alive,hit_points=restored.hit_points,orders=restored.orders,attacks=restored.attacks,harvest_orders=restored.harvest_orders,transport=restored.transport,construction=restored.construction,build_orders=restored.build_orders,gold_mine_stock=restored.gold_mine_stock,speed_modifiers=restored.speed_modifiers,selected_flags=restored.selected_flags,selected=restored.selected}
  loaded.offline_relationships=m.offline_relationships
  for _ in 0..<2 {if stage>=7 && stage<10 || stage>=13 {match_advance_tanker_holds(&m);match_advance_tanker_holds(&loaded)};if stage==16 || stage==17 {match_advance_oil_work(&m);match_advance_oil_work(&loaded)};testing.expect(t,match_tick_tanker_navigation(&m,1)==match_tick_tanker_navigation(&loaded,1))};delete(loaded.render_order)
  testing.expect(t,m.motions[1]==loaded.motions[1] && m.harvest_orders[1]==loaded.harvest_orders[1] && m.gold_mine_stock[4]==loaded.gold_mine_stock[4] && m.world.player_resources[0]==loaded.world.player_resources[0])
 }}
}

@(test)
tanker_snapshots_keep_occupancy_public_and_queued_intentions_private :: proc(t:^testing.T) {
 m:=tanker_test_match();defer transport_test_destroy(&m);tanker_test_odd_step(t,&m)
 m.motions[1].tanker_stop=true
 for &v in m.fog.visible {v=true};for &v in m.fog.explored {v=true}
 state:=Worker_State{match=m};state.fog[0]=m.fog;state.fog[1]=m.fog
 for slot in 0..<2 {state.known_tiles[slot]=m.world.tiles;state.known_flags[slot]=m.world.terrain_flags}
 for slot in 0..<3 {
  view:=worker_view(&state,u8(slot if slot<2 else 0),slot==2);found:=false
  for e in view.entities {if e.id==2 {
   found=true;testing.expect(t,e.motion.tanker_active && e.motion.tanker_x==m.motions[1].tanker_x && e.motion.x==m.motions[1].x)
   if slot==1 {testing.expect(t,e.motion.tanker_order==0 && !e.motion.tanker_stop && e.motion.tanker_target==0 && e.motion.tanker_goal_x==0 && tanker_motion_valid(e.motion,e.kind,m.world.width,m.world.height,true))}
   else {testing.expect(t,e.motion.tanker_order==23 && e.motion.tanker_stop && e.motion.tanker_target!=0)}
  }}
  testing.expect(t,found)
 }
}

@(test)
online_tanker_projection_preserves_separate_reserved_and_visible_positions :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 previous,seat,has_view,applied:=online_state,online_seat,online_has_view,online_applied_tick
 defer {online_state=previous;online_seat=seat;online_has_view=has_view;online_applied_tick=applied}
 old_error:=online_error;online_error="";defer {delete(online_error);online_error=old_error}
 m:=tanker_test_match();defer transport_test_destroy(&m);tanker_test_odd_step(t,&m)
 expected:=m.motions[1]
 entities:=[dynamic]Worker_Entity{};defer delete(entities);append(&entities,Worker_Entity{id=2,kind=26,owner=0,hp=150,motion=expected})
 online_seat=0;online_has_view=false;online_applied_tick=0
 online_state={has_view=true,view_tick=1,tick=1,view={slot=0,width=m.world.width,height=m.world.height,era=m.world.era,visible=m.fog.visible,explored=m.fog.explored,tiles=m.world.tiles,terrain_flags=m.world.terrain_flags,entities=entities}}
 testing.expect(t,online_project_match(&m) && m.motions[1]==expected && m.world.units[1].x==u16(expected.tanker_x) && m.world.units[1].y==u16(expected.tanker_y))
 entities[0].motion.tanker_x+=1;online_state.view_tick=2
 testing.expect(t,!online_project_match(&m))
}

@(test)
tanker_death_releases_the_reserved_tile_and_clears_saved_navigation :: proc(t:^testing.T) {
 m:=tanker_test_match();defer transport_test_destroy(&m);tanker_test_odd_step(t,&m)
 x,y:=int(m.motions[1].tanker_x),int(m.motions[1].tanker_y)
 remove_dead_unit(&m.world,&m.assets,1,m.alive,m.hit_points,m.motions,m.assets.script,m.death_effects,m.impact_effects,m.attacks,m.orders,m.projectiles,&m.selected,false)
 testing.expect(t,!m.alive[1] && m.hit_points[1]==0 && !m.motions[1].tanker_active && !m.orders[1].active)
 sqm:=movement_live_sqm(&m.world,&m.assets,m.motions,m.alive);defer delete(sqm)
 testing.expect(t,sqm[y*m.world.width+x]&0x100==0)
 save:=Game_Save{version=GAME_SAVE_VERSION,world=m.world,motions=m.motions}
 testing.expect(t,game_save_tanker_navigation_valid(&save))
}

@(test)
two_tankers_cross_without_reserving_the_same_tile :: proc(t:^testing.T) {
 m:=tanker_test_match();defer transport_test_destroy(&m)
 move_order_clear(&m.orders[1]);worker_harvest_cancel(&m.harvest_orders[1])
 m.world.units[9]={kind=26,owner=0,x=20,y=8};m.motions[9]={x=20*32+16,y=8*32+16,state=2,pc=140,wait=1};m.alive[9]=true;m.hit_points[9]=150
 for index in ([2]int{1,9}) {
  route,ok:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,index,20 if index==1 else 4,8);testing.expect(t,ok);m.orders[index]=route
 }
 for _ in 0..<2000 {
  for index in ([2]int{1,9}) {if m.orders[index].active || m.motions[index].tanker_active {_=match_tick_tanker_navigation(&m,index)}}
  ax,ay:=motion_tile_anchor(m.motions[1],m.world.units[1],&m.assets)
  bx,by:=motion_tile_anchor(m.motions[9],m.world.units[9],&m.assets)
  testing.expect(t,ax!=bx || ay!=by,"Two tankers reserved the same logical tile")
  if !m.orders[1].active && !m.orders[9].active && !m.motions[1].tanker_active && !m.motions[9].tanker_active {break}
 }
 ax,ay:=motion_tile_anchor(m.motions[1],m.world.units[1],&m.assets)
 bx,by:=motion_tile_anchor(m.motions[9],m.world.units[9],&m.assets)
 testing.expect(t,ax==20 && ay==8 && bx==4 && by==8 && !m.orders[1].active && !m.orders[9].active)
}

@(test)
tanker_exit_holds_survive_commands_and_move_caps_the_remaining_wait :: proc(t:^testing.T) {
 for delivery in ([2]bool{false,true}) {for command in 0..<3 {for elapsed in ([3]int{0,7,24}) {
  m:=tanker_test_match(delivery);defer transport_test_destroy(&m)
  move_order_clear(&m.orders[1]);tanker_motion_clear(&m.motions[1])
  m.harvest_orders[1]={active=true,source=.Oil,phase=.Depositing if delivery else .Mining,mine=4,depot=8,cargo_flags=0x18 if delivery else 0x38,inside_mine=!delivery}
  parent:=8 if delivery else 4;m.world.units[1].x,m.world.units[1].y=m.world.units[parent].x,m.world.units[parent].y;m.alive[1]=false
  match_exit_oil_work(&m,1)
  testing.expect(t,m.motions[1].tanker_hold==25 && m.motions[1].wait==25)
  for _ in 0..<elapsed {match_step(&m)}
  testing.expect(t,m.motions[1].tanker_hold==u8(25-elapsed))
  before:=m.motions[1];m.selected_flags[1]=true
  if command==0 {_=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)}
  else if command==1 {route,ok:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,60,20);testing.expect(t,ok);move_order_clear(&m.orders[1]);m.orders[1]=route;worker_harvest_cancel(&m.harvest_orders[1])}
  else if delivery {testing.expect(t,start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4))}
  else {testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))}
  remaining:=u8(min(10,25-elapsed) if command==1 else 25-elapsed)
  for i in 0..<int(remaining) {
   testing.expect(t,m.motions[1].tanker_hold==remaining-u8(i) && tanker_motion_valid(m.motions[1],26,m.world.width,m.world.height))
   match_step(&m)
   testing.expect(t,m.motions[1].x==before.x && m.motions[1].y==before.y && m.harvest_orders[1].cargo_flags==(0x10 if delivery else 0x38))
  }
  testing.expect(t,m.motions[1].tanker_hold==0 && m.motions[1].wait==3)
  if command==0 {testing.expect(t,!m.motions[1].tanker_active && !m.orders[1].active)}
  else {testing.expect(t,m.motions[1].tanker_active && m.motions[1].tanker_order==(3 if command==1 else 23 if delivery else 24))}
 }}}
}

@(test)
tanker_hold_save_and_snapshot_metadata_reject_invalid_delays :: proc(t:^testing.T) {
 m:=Native_Motion{x=4*32+16,y=8*32+16,state=2,wait=25,tanker_hold=25,tanker_stop=true}
 units:=[1]Placed_Unit{{kind=26,x=4,y=8}};motions:=[1]Native_Motion{m};alive:=[1]bool{true};hp:=[1]int{150};carriers:=[1]int{-1};attacks:[1]Attack_Order;builds:[1]Build_Order
 save:=Game_Save{version=GAME_SAVE_VERSION,world={width=64,height=64,units=units[:]},motions=motions[:],alive=alive[:],hit_points=hp[:],passenger_carriers=carriers[:],attacks=attacks[:],build_orders=builds[:]}
 testing.expect(t,game_save_tanker_navigation_valid(&save));save.version=24;testing.expect(t,!game_save_tanker_navigation_valid(&save));save.version=GAME_SAVE_VERSION
 raw,err:=json.marshal(m);testing.expect(t,err==nil);defer delete(raw);restored:Native_Motion;testing.expect(t,json.unmarshal(raw,&restored)==nil && restored==m)
 m.wait=24;testing.expect(t,!tanker_motion_valid(m,26,64,64));m.wait=25;m.tanker_hold=26;testing.expect(t,!tanker_motion_valid(m,26,64,64));m.tanker_hold=25;m.state=3;testing.expect(t,!tanker_motion_valid(m,26,64,64))
}

@(test)
tanker_stop_before_first_commit_preserves_idle_wait_and_target :: proc(t:^testing.T) {
 m:=tanker_test_match();defer transport_test_destroy(&m);m.motions[1].wait=9
 target:=m.orders[1].native_target;before:=m.motions[1]
 testing.expect(t,hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)==1)
 testing.expect(t,m.motions[1].tanker_active && m.motions[1].tanker_stop && m.motions[1].tanker_order==2 && m.motions[1].tanker_target==target && m.motions[1].wait==9 && m.motions[1].pc==before.pc)
 for _ in 0..<8 {_=match_tick_tanker_navigation(&m,1);testing.expect(t,m.motions[1].tanker_stop && m.motions[1].x==before.x)}
 _=match_tick_tanker_navigation(&m,1)
 testing.expect(t,!m.motions[1].tanker_active && !m.motions[1].tanker_stop && m.motions[1].wait==3 && m.gold_mine_stock[4]==20)
}

@(test)
tanker_initial_stop_resource_and_move_replacements_commit_the_last_order :: proc(t:^testing.T) {
 for delivery in ([2]bool{false,true}) {for first in 0..<3 {for second in 0..<3 {
  m:=tanker_test_match(delivery);defer transport_test_destroy(&m);m.motions[1].wait=15
  for command in ([2]int{first,second}) {
   if command==0 {_=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)}
   else if command==1 {route,ok:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,60,20);testing.expect(t,ok);move_order_clear(&m.orders[1]);m.orders[1]=route;worker_harvest_cancel(&m.harvest_orders[1])}
   else if delivery {testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))}
   else {testing.expect(t,start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4))}
  }
  remaining:=10 if first==1 || second==1 else 15
  before:=m.motions[1]
  for _ in 0..<remaining {_=match_tick_tanker_navigation(&m,1);testing.expect(t,m.motions[1].x==before.x && m.motions[1].y==before.y)}
  testing.expect(t,m.motions[1].wait==3)
  if second==0 {testing.expect(t,!m.orders[1].active && !m.motions[1].tanker_active)}else{testing.expect(t,m.motions[1].tanker_order==(3 if second==1 else 24 if delivery else 23) && !m.orders[1].native_pending)}
 }}}
}

@(test)
tanker_move_caps_a_blocked_walking_wait_without_resetting_the_script :: proc(t:^testing.T) {
 m:=tanker_test_match();defer transport_test_destroy(&m);tanker_test_odd_step(t,&m)
 point:=m.orders[1].path[m.orders[1].next]
 m.world.units[9]={kind=26,owner=0,x=u16(point.x),y=u16(point.y)};m.motions[9]={x=point.x*32+16,y=point.y*32+16,state=3};m.alive[9]=true;m.hit_points[9]=150
 m.orders[9]={active=true,path=make([]Move_Point,1)};m.orders[9].path[0]={point.x+2,point.y}
 for _ in 0..<30 {if m.motions[1].wait==15 {break};_=match_tick_tanker_navigation(&m,1)}
 testing.expect(t,m.motions[1].wait==15);before:=m.motions[1]
 route,ok:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,60,20);testing.expect(t,ok);move_order_clear(&m.orders[1]);m.orders[1]=route;worker_harvest_cancel(&m.harvest_orders[1])
 testing.expect(t,m.motions[1].wait==10 && m.motions[1].pc==before.pc && m.motions[1].x==before.x && m.motions[1].tanker_x==before.tanker_x)
 for _ in 0..<9 {_=match_tick_tanker_navigation(&m,1);testing.expect(t,m.orders[1].native_pending)}
 _=match_tick_tanker_navigation(&m,1);testing.expect(t,!m.orders[1].native_pending && m.motions[1].tanker_order==3 && m.motions[1].wait==3)
}

@(test)
oil_stop_and_move_cancel_the_job_without_forgetting_the_loaded_source :: proc(t:^testing.T) {
 for stop in ([2]bool{false,true}) {
  m:=tanker_test_match(true);defer transport_test_destroy(&m)
  m.harvest_orders[1].mine=4;m.harvest_orders[1].return_only=false;m.harvest_orders[1].cargo_flags=0x38
  if stop {_=hud_stop_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,m.transport)}
  else {route,ok:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,60,20);testing.expect(t,ok);move_order_clear(&m.orders[1]);m.orders[1]=route;worker_harvest_cancel(&m.harvest_orders[1])}
  testing.expect(t,!m.harvest_orders[1].active && m.harvest_orders[1].source==.Oil && m.harvest_orders[1].mine==4 && m.harvest_orders[1].cargo_flags==0x38)
  testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
  testing.expect(t,!m.harvest_orders[1].return_only && m.harvest_orders[1].mine==4 && m.orders[1].native_pending)
 }
}

@(test)
oil_commands_already_in_range_still_commit_before_entry :: proc(t:^testing.T) {
 m:=tanker_test_match();defer transport_test_destroy(&m);move_order_clear(&m.orders[1])
 m.world.units[4].x,m.world.units[4].y=6,8;m.motions[4].x,m.motions[4].y=6*32+48,8*32+48
 testing.expect(t,start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,4))
 testing.expect(t,m.orders[1].active && m.orders[1].native_pending)
 _=match_tick_tanker_navigation(&m,1)
 testing.expect(t,m.motions[1].tanker_order==23 && m.motions[1].mine_entry_stage==0 && m.motions[1].wait==3 && m.gold_mine_stock[4]==20)
}

@(test)
oil_pending_exit_target_loss_waits_for_commit_and_the_next_checkpoint :: proc(t:^testing.T) {
 for replacement in ([2]bool{false,true}) {
  m:=tanker_test_match(true);defer transport_test_destroy(&m);move_order_clear(&m.orders[1]);tanker_motion_clear(&m.motions[1])
  m.harvest_orders[1]={active=true,source=.Oil,mine=4,phase=.Mining,inside_mine=true,cargo_flags=0x38};m.alive[1]=false
  match_exit_oil_work(&m,1);original:=m.harvest_orders[1].depot;m.alive[original]=false;m.hit_points[original]=0
  if replacement {oil_retarget_test_alternative(&m)}
  for _ in 0..<25 {match_step(&m)}
  testing.expect(t,m.motions[1].tanker_order==24 && m.motions[1].tanker_target==u32(original+1) && m.motions[1].wait==3 && m.harvest_orders[1].cargo_flags==0x38)
  for _ in 0..<3 {match_step(&m)}
  if replacement {testing.expect(t,m.motions[1].tanker_order==24 && m.harvest_orders[1].depot==9 && m.motions[1].tanker_target==10)}else{testing.expect(t,!m.motions[1].tanker_active && !m.harvest_orders[1].active && m.harvest_orders[1].source==.Oil && m.harvest_orders[1].mine==4)}
 }
}
