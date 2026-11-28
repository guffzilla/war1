package warcraft2
import "core:testing"
import "core:encoding/json"

attack_route_test_match :: proc() -> Match_State {
 m:=point_test_match()
 m.assets.rules[0]={kind=0,flags=0x8080001,footprint_w=1,footprint_h=1,max_hp=60,basic_damage=6,weapon_type=0x1d}
 m.world.units[1].kind=0;m.hit_points[1]=60
 m.offline_relationships[0][0]=1
 return m
}

@(test)
attack_move_native_caches_keep_the_raw_goal_and_finish_one_leg :: proc(t:^testing.T) {
 m:=attack_route_test_match();defer transport_test_destroy(&m)
 if !testing.expect(t,start_attack_move(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,110,8)) {return}
 testing.expect(t,m.orders[1].native_order==10 && len(m.orders[1].path)==0 && m.attacks[1].goal_x==110,"The first attack-move cache is deferred until live match policy is available")
 chunks:=0
 for _ in 0..<8 {
  if !testing.expect(t,match_point_prepare_motion(&m,1) && len(m.orders[1].path)>0) {return}
  chunks+=1
  last:=m.orders[1].path[len(m.orders[1].path)-1]
  m.motions[1].x,m.motions[1].y=last.x*32+16,last.y*32+16;m.orders[1].next=len(m.orders[1].path)-1
  tick_move_order(nil,&m.motions[1],m.world.units[1],&m.assets,&m.orders[1])
  if last.x==110 {break}
 }
 testing.expect(t,chunks==6 && !match_point_prepare_motion(&m,1) && !m.orders[1].active && m.attacks[1].tactical==.NONE && !m.attacks[1].point_idle,"Ordinary completion clears memory within the original 3x3 resume threshold")
}

@(test)
attack_move_cache_uses_alliance_motion_retry_and_new_order_flags :: proc(t:^testing.T) {
 m:=attack_route_test_match();defer transport_test_destroy(&m)
 m.alive[8]=true;m.world.units[8]={kind=0,owner=0,x=8,y=8};m.motions[8]={x=8*32+16,y=8*32+16,state=2}
 start :: proc(m:^Match_State) -> bool {return start_attack_move(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,16,8) && match_point_prepare_motion(m,1)}
 if !testing.expect(t,start(&m)) {return}
 detour:=false;for p in m.orders[1].path {if p.y!=8 {detour=true}}
 testing.expect(t,detour,"A stationary allied surface unit blocks attack-move's relationship row")
 m.motions[8].state=3
 if !testing.expect(t,start(&m)) {return}
 straight:=true;for p in m.orders[1].path {straight=straight && p.y==8}
 testing.expect(t,straight,"A moving ally with a clear retry word is ignored during direct planning")
 m.orders[8].native_failures=1
 if !testing.expect(t,start(&m)) {return}
 detour=false;for p in m.orders[1].path {if p.y!=8 {detour=true}}
 testing.expect(t,detour,"An ally's native retry word prevents the moving-unit exception")
 m.orders[8].native_failures=0;m.motions[8].state=2;m.orders[8].native_pending=true
 if !testing.expect(t,start(&m)) {return}
 straight=true;for p in m.orders[1].path {straight=straight && p.y==8}
 testing.expect(t,straight,"A newly queued order maps to the original 4000 status exception")
}

@(test)
attack_move_reclips_a_remembered_goal_after_combat_and_idles_on_missing_route :: proc(t:^testing.T) {
 m:=attack_route_test_match();defer transport_test_destroy(&m)
 for y in 0..<32 {for x in 64..<128 {m.world.terrain_flags[y*128+x]=0x40;m.world.region_ids[y*128+x]=0xffff}}
 if !testing.expect(t,start_attack_move(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,110,8)) {return}
 testing.expect(t,m.orders[1].native_goal_x==64 && m.attacks[1].goal_x==110,"Clipped travel and original remembered coordinates are separate")
 match_point_finish(&m,1,false)
 for _ in 0..<4 {_=match_acquire_combat_targets(&m)}
 testing.expect(t,m.attacks[1].point_idle && m.attacks[1].tactical==.ATTACK_MOVE && !m.orders[1].active && !m.attacks[1].resume_pending,"Immediate idle retains memory without continuously rebuilding an impossible route")
 // A temporary fight ends at another location after terrain has changed.
 for &flag in m.world.terrain_flags {flag=1};for &region in m.world.region_ids {region=0x4000}
 m.motions[1].x=30*32+16;m.attacks[1].resume_pending=true
 _=match_acquire_combat_targets(&m)
 testing.expect(t,m.orders[1].native_order==10 && m.orders[1].native_goal_x==110 && m.attacks[1].goal_x==110 && !m.attacks[1].point_idle && !m.attacks[1].resume_pending && m.attacks[1].resume_cooldown==20,"Resume must clip again from the new position, not restore the old partial route")
}

@(test)
attack_move_save_preserves_pending_cache_memory_and_idle_state :: proc(t:^testing.T) {
 m:=attack_route_test_match();defer transport_test_destroy(&m)
 if !testing.expect(t,start_attack_move(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,110,8)) {return}
 source:=Game_Save{version=GAME_SAVE_VERSION,world=m.world,orders=m.orders,attacks=m.attacks}
 raw,err:=json.marshal(source);if !testing.expect(t,err==nil) {return};defer delete(raw)
 restored:Game_Save;if !testing.expect(t,json.unmarshal(raw,&restored)==nil) {return};defer game_save_destroy(&restored)
 testing.expect(t,game_save_point_navigation_valid(&restored) && restored.orders[1].native_order==10 && restored.orders[1].native_pending && restored.attacks[1].goal_x==110)
 restored.version=14;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.version=15
 restored.attacks[1].point_idle=true;testing.expect(t,!game_save_point_navigation_valid(&restored))
 move_order_clear(&restored.orders[1]);testing.expect(t,game_save_point_navigation_valid(&restored),"Idle memory has no active coordinate cache")
 restored.attacks[1].point_idle=false;restored.attacks[1].tactical=.NONE
 restored.version=14;restored.orders[1]={active=true,native_point=true,native_goal_x=20,native_goal_y=8}
 testing.expect(t,game_save_point_navigation_valid(&restored),"Version-14 Move caches import without the new order byte")
}

@(test)
attack_move_combat_finish_obeys_cooldown_without_polling_for_a_new_route :: proc(t:^testing.T) {
 m:=attack_route_test_match();defer transport_test_destroy(&m)
 m.attacks[1]={target=-1,tactical=.ATTACK_MOVE,goal_x=110,goal_y=8,resume_pending=true,resume_cooldown=7}
 _=match_acquire_combat_targets(&m)
 testing.expect(t,m.attacks[1].point_idle && !m.attacks[1].resume_pending && !m.orders[1].active,"004ef080 queues idle when the remembered-order cooldown is still set")
 m.attacks[1].resume_cooldown=0
 _=match_acquire_combat_targets(&m)
 testing.expect(t,m.attacks[1].point_idle && !m.orders[1].active,"Cooldown expiry alone does not reissue a remembered coordinate")
 m.motions[1].x=109*32+16;m.attacks[1].resume_pending=true
 _=match_acquire_combat_targets(&m)
 testing.expect(t,m.attacks[1].tactical==.NONE && !m.attacks[1].point_idle && !m.attacks[1].resume_pending,"Near-goal completion clears both the memory and its idle marker")
}

@(test)
initialized_fallback_row_routes_workers_around_stationary_enemies :: proc(t:^testing.T) {
 m:=point_test_match();defer transport_test_destroy(&m)
 m.assets.rules[2].flags=0x8080101
 m.alive[8]=true;m.world.units[8]={kind=2,owner=1,x=8,y=8};m.motions[8]={x=8*32+16,y=8*32+16,state=2}
 for native_order in ([2]u8{3,10}) {
  move_order_clear(&m.orders[1])
  route,valid:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,16,8,native_order);m.orders[1]=route
  if !testing.expect(t,valid && match_point_prepare_motion(&m,1)) {return}
  detour:=false
  for p in m.orders[1].path {if p.y!=8 {detour=true};testing.expect(t,p!=(Move_Point{8,8}))}
  testing.expect(t,detour,"The initialized fallback row is ones: a worker cannot ignore an enemy ground pointer")
 }
}
