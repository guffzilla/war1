package warcraft2
import "core:testing"
import "core:encoding/json"

pursuit_test_match :: proc() -> Match_State {
 m:=attack_route_test_match()
 m.assets.rules[0].sight_range=1
 m.alive[8]=true;m.hit_points[8]=30;m.world.units[8]={kind=2,owner=1,x=110,y=8};m.motions[8]={x=110*32+16,y=8*32+16,state=2}
 m.attacks[1]={active=true,target=8,target_x=110,target_y=8}
 return m
}

@(test)
pursuit_keeps_a_warm_cache_when_its_target_moves :: proc(t:^testing.T) {
 m:=pursuit_test_match();defer transport_test_destroy(&m)
 route,valid:=plan_attack_approach(&m.world,&m.assets,m.motions,m.alive,1,8);m.orders[1]=route
 if !testing.expect(t,valid && route.native_order==9 && route.native_target==9 && route.native_pending && len(route.path)==0 && match_point_prepare_motion(&m,1)) {return}
 original:[20]Move_Point;copy(original[:],m.orders[1].path)
 testing.expect(t,len(m.orders[1].path)==20 && m.orders[1].native_goal_x==110)
 m.motions[8].x,m.motions[8].y=90*32+16,12*32+16
 testing.expect(t,match_pursuit_update_goal(&m,1) && m.orders[1].native_goal_x==90 && m.orders[1].native_goal_y==12 && m.orders[1].next==0)
 for p,i in m.orders[1].path {testing.expect(t,p==original[i],"A moving target changes +84, not a valid cache")}
 m.motions[8].x,m.motions[8].y=5*32+16,8*32+16
 testing.expect(t,!match_pursuit_update_goal(&m,1) && !m.orders[1].active && m.attacks[1].active,"Arrival invalidates the cache and leaves the combat target active")
}

@(test)
pursuit_refills_until_attack_range_without_entering_the_target :: proc(t:^testing.T) {
 m:=pursuit_test_match();defer transport_test_destroy(&m)
 route,valid:=plan_attack_approach(&m.world,&m.assets,m.motions,m.alive,1,8);m.orders[1]=route
 if !testing.expect(t,valid) {return}
 chunks:=0;arrived:=false
 for _ in 0..<8 {
  if !match_point_prepare_motion(&m,1) {break}
  if !testing.expect(t,len(m.orders[1].path)>0 && len(m.orders[1].path)<=20) {return}
  chunks+=1
  count:=len(m.orders[1].path)
  for _ in 0..<count {
   point:=m.orders[1].path[m.orders[1].next]
   testing.expect(t,point!=(Move_Point{110,8}))
   m.motions[1].x,m.motions[1].y=point.x*32+16,point.y*32+16
   tick_move_order(nil,&m.motions[1],m.world.units[1],&m.assets,&m.orders[1])
   if unit_in_ground_target_attack_range(&m.world,&m.assets,m.world.units[1],m.motions[1],m.world.units[8],m.motions[8]) {_=match_point_prepare_motion(&m,1);arrived=true;break}
  }
  if arrived {break}
 }
 testing.expect(t,chunks==6 && !m.orders[1].active && m.attacks[1].active && m.motions[1].x==109*32+16)
 testing.expect(t,unit_in_ground_target_attack_range(&m.world,&m.assets,m.world.units[1],m.motions[1],m.world.units[8],m.motions[8]))
}

@(test)
pursuit_uses_building_footprints_and_shore_region_corners :: proc(t:^testing.T) {
 m:=pursuit_test_match();defer transport_test_destroy(&m)
 m.assets.rules[74]={kind=74,flags=0x20,footprint_w=4,footprint_h=4,max_hp=1200}
 m.world.units[8]={kind=74,owner=1,x=12,y=8};m.motions[8]={x=12*32+64,y=8*32+64,state=2}
 route,valid:=plan_attack_approach(&m.world,&m.assets,m.motions,m.alive,1,8);m.orders[1]=route
 if !testing.expect(t,valid && match_point_prepare_motion(&m,1)) {return}
 for p in m.orders[1].path {testing.expect(t,!(p.x>=12 && p.x<16 && p.y>=8 && p.y<12))}
 testing.expect(t,m.orders[1].native_goal_x==12 && m.orders[1].native_goal_y==8)
 move_order_clear(&m.orders[1])
 m.assets.rules[74].flags=0x10020;m.world.region_ids[8*128+12]=0xffff
 route,valid=plan_attack_approach(&m.world,&m.assets,m.motions,m.alive,1,8);m.orders[1]=route
 testing.expect(t,valid && route.native_goal_x==15 && route.native_goal_y==11,"The native cross-region helper tests the bottom-right footprint corner first")
}

@(test)
pursuit_save_roundtrip_rejects_stale_targets_and_old_version_claims :: proc(t:^testing.T) {
 m:=pursuit_test_match();defer transport_test_destroy(&m)
 route,valid:=plan_attack_approach(&m.world,&m.assets,m.motions,m.alive,1,8);m.orders[1]=route
 if !testing.expect(t,valid) {return}
 source:=Game_Save{version=GAME_SAVE_VERSION,world=m.world,alive=m.alive,orders=m.orders,attacks=m.attacks}
 raw,err:=json.marshal(source);if !testing.expect(t,err==nil) {return};defer delete(raw)
 restored:Game_Save;if !testing.expect(t,json.unmarshal(raw,&restored)==nil) {return};defer game_save_destroy(&restored)
 testing.expect(t,game_save_point_navigation_valid(&restored) && restored.orders[1].native_target==9 && restored.orders[1].native_pending)
 restored.version=15;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.version=16
 restored.orders[1].native_target=100;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.orders[1].native_target=9
 restored.alive[8]=false;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.alive[8]=true
 restored.attacks[1].target=7;testing.expect(t,!game_save_point_navigation_valid(&restored))
 move_order_clear(&restored.orders[1]);restored.attacks[1]={};restored.version=15
 testing.expect(t,game_save_point_navigation_valid(&restored),"Earlier coordinate-only saves remain readable")
}

@(test)
pursuit_no_route_enters_idle_without_discarding_attack_move_memory :: proc(t:^testing.T) {
 m:=pursuit_test_match();defer transport_test_destroy(&m)
 for &flag in m.world.terrain_flags {flag=4};m.world.terrain_flags[8*128+4]=1;m.world.terrain_flags[8*128+110]=1
 m.attacks[1]={active=true,target=8,automatic=true,tactical=.ATTACK_MOVE,goal_x=120,goal_y=8,resume_pending=true}
 route,valid:=plan_attack_approach(&m.world,&m.assets,m.motions,m.alive,1,8,12);m.orders[1]=route
 testing.expect(t,valid && !match_point_prepare_motion(&m,1) && !m.orders[1].active && !m.attacks[1].active)
 testing.expect(t,m.attacks[1].tactical==.ATTACK_MOVE && m.attacks[1].point_idle && !m.attacks[1].resume_pending && m.attacks[1].goal_x==120)
}

@(test)
manual_ground_pursuit_drops_a_target_that_leaves_visibility :: proc(t:^testing.T) {
 m:=pursuit_test_match();defer transport_test_destroy(&m)
 m.assets.rules[0].vision_range=4
 m.motions[8].x=7*32+16
 route,valid:=plan_attack_approach(&m.world,&m.assets,m.motions,m.alive,1,8);m.orders[1]=route
 if !testing.expect(t,valid) {return}
 _=match_acquire_combat_targets(&m)
 testing.expect(t,m.attacks[1].active,"A visible manual attack keeps its target")
 m.motions[8].x=40*32+16
 _=match_acquire_combat_targets(&m)
 testing.expect(t,!m.attacks[1].active && !m.orders[1].active,"Manual pursuit must not use a hidden target's new coordinates")
}

@(test)
target_scratch_marking_bounds_malformed_footprints_to_the_map :: proc(t:^testing.T) {
 sqm:[64]u16
 grid:=Native_Waypoint_Grid{width=8,height=8,step=1,sqm=sqm[:],target={present=true,x=1,y=1,w=1_000_000_000,h=1_000_000_000}}
 native_waypoint_mark_goal(&grid,0xffff)
 for flags in sqm {testing.expect(t,flags==0x8000,"Only the bounded map cells are visited, even with malformed footprint metadata")}
}
