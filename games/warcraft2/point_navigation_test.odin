package warcraft2
import "core:testing"
import "core:encoding/json"

point_test_match :: proc() -> Match_State {
 m:=transport_test_match()
 delete(m.world.tiles);delete(m.world.terrain_flags);delete(m.world.region_ids)
 m.world.width=128;m.world.height=32
 m.world.tiles=make([]u16,4096);m.world.terrain_flags=make([]u16,4096);m.world.region_ids=make([]u16,4096)
 for &flag in m.world.terrain_flags {flag=1};for &region in m.world.region_ids {region=0x4000}
 for &alive in m.alive {alive=false};m.alive[1]=true
 m.world.units[1]={kind=2,owner=0,x=4,y=8};m.motions[1]={x=4*32+16,y=8*32+16}
 return m
}

@(test)
ground_point_move_keeps_its_goal_across_native_cache_boundaries :: proc(t:^testing.T) {
 m:=point_test_match();defer transport_test_destroy(&m)
 route,valid:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,110,8)
 m.orders[1]=route
 if !testing.expect(t,valid && route.native_point && route.native_goal_x==110 && match_point_prepare_motion(&m,1) && len(m.orders[1].path)==20) {return}
 chunks:=0
 for _ in 0..<8 {
  if !testing.expect(t,match_point_prepare_motion(&m,1) && len(m.orders[1].path)>0) {return}
  chunks+=1
  last:=m.orders[1].path[len(m.orders[1].path)-1]
  m.motions[1].x,m.motions[1].y=last.x*32+16,last.y*32+16
  m.orders[1].next=len(m.orders[1].path)-1
  tick_move_order(nil,&m.motions[1],m.world.units[1],&m.assets,&m.orders[1])
  testing.expect(t,m.orders[1].native_point && m.orders[1].active && len(m.orders[1].path)==0 && m.orders[1].native_goal_x==110,"Consuming twenty directions must not discard the final coordinate")
  if last.x==110 {break}
 }
 testing.expect(t,chunks==6 && !match_point_prepare_motion(&m,1) && !m.orders[1].active && !m.orders[1].native_point)
}

@(test)
ground_point_move_waits_for_a_moving_ally_and_never_walks_through_a_blocker :: proc(t:^testing.T) {
 m:=point_test_match();defer transport_test_destroy(&m)
 m.alive[8]=true;m.world.units[8]={kind=2,owner=0,x=5,y=8};m.motions[8]={x=5*32+16,y=8*32+16,state=3}
 m.orders[8]={active=true,path=make([]Move_Point,1)};m.orders[8].path[0]={7,8}
 route,valid:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,20,8);m.orders[1]=route
 if !testing.expect(t,valid) {return}
 x,y:=m.motions[1].x,m.motions[1].y
 testing.expect(t,!match_point_prepare_motion(&m,1) && m.orders[1].native_wait==15 && m.orders[1].native_failures==1 && len(m.orders[1].path)>0)
 testing.expect(t,m.orders[1].path[0]==(Move_Point{5,8}),"Passive planning ignores a moving ally, with final admission handled separately")
 for _ in 0..<14 {testing.expect(t,!match_point_prepare_motion(&m,1))}
 testing.expect(t,m.motions[1].x==x && m.motions[1].y==y)
 m.motions[8].y=12*32+16
 testing.expect(t,match_point_prepare_motion(&m,1) && m.orders[1].native_wait==0)
 m.motions[8].y=y;m.orders[1].native_failures=14
 testing.expect(t,!match_point_prepare_motion(&m,1) && m.orders[1].native_stop && m.orders[1].native_wait==15 && len(m.orders[1].path)==0)
 for _ in 0..<15 {_=match_point_prepare_motion(&m,1)}
 testing.expect(t,!m.orders[1].active && !m.orders[1].native_point && m.motions[1].x==x && m.motions[1].y==y)
}

@(test)
ground_point_move_uses_surface_admission_and_hard_building_detours :: proc(t:^testing.T) {
 m:=point_test_match();defer transport_test_destroy(&m)
 m.alive[8]=true;m.assets.rules[58]={kind=58,flags=0x20,footprint_w=2,footprint_h=2}
 m.world.units[8]={kind=58,owner=1,x=10,y=8};m.motions[8]={x=10*32+32,y=8*32+32}
 route,valid:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,22,8);m.orders[1]=route
 if !testing.expect(t,valid && match_point_prepare_motion(&m,1) && len(m.orders[1].path)>0) {return}
 detour:=false
 for point in m.orders[1].path {if point.y!=8 {detour=true};testing.expect(t,!(point.x>=10 && point.x<12 && point.y>=8 && point.y<10))}
 testing.expect(t,detour)
 first:=m.orders[1].path[0]
 m.world.units[8]={kind=38,owner=1,x=u16(first.x),y=u16(first.y)};m.assets.rules[38]={kind=38,movement_class=1,footprint_w=1,footprint_h=1};m.motions[8]={x=first.x*32+16,y=first.y*32+16}
 testing.expect(t,match_point_prepare_motion(&m,1),"A flying unit does not block a ground step")
 m.world.units[8].kind=2
 testing.expect(t,!match_point_prepare_motion(&m,1) && m.orders[1].native_wait==1 && len(m.orders[1].path)==0,"A stationary surface unit invalidates the cache instead of allowing an overlap")
}

@(test)
ground_point_navigation_survives_serialization_and_rejects_invalid_metadata :: proc(t:^testing.T) {
 m:=point_test_match();defer transport_test_destroy(&m)
 route,valid:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,1,110,8);m.orders[1]=route
 if !testing.expect(t,valid) {return}
 if !testing.expect(t,match_point_prepare_motion(&m,1)) {return}
 m.orders[1].native_pending=false;m.orders[1].native_failures=3;m.orders[1].native_wait=15;m.orders[1].next=2
 source:=Game_Save{version=GAME_SAVE_VERSION,world=m.world,orders=m.orders}
 raw,err:=json.marshal(source);if !testing.expect(t,err==nil) {return};defer delete(raw)
 restored:Game_Save
 if !testing.expect(t,json.unmarshal(raw,&restored)==nil) {return};defer game_save_destroy(&restored)
 testing.expect(t,game_save_point_navigation_valid(&restored) && restored.orders[1].native_goal_x==110 && restored.orders[1].native_wait==15 && restored.orders[1].next==2)
 restored.version=13;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.version=14
 restored.orders[1].native_goal_x=128;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.orders[1].native_goal_x=110
 restored.orders[1].path[1].x+=3;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.orders[1].path[1].x-=3
 restored.orders[1].native_stop=true;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.orders[1].native_stop=false
 restored.orders[1].native_point=false;testing.expect(t,!game_save_point_navigation_valid(&restored))
 move_order_clear(&restored.orders[1]);restored.version=13
 testing.expect(t,game_save_point_navigation_valid(&restored),"Earlier saves without native point metadata remain valid")
}

@(test)
ground_point_move_admits_the_next_waypoint_before_animation :: proc(t:^testing.T) {
 m:=point_test_match();defer transport_test_destroy(&m)
 m.motions[1].x=5*32+24
 m.orders[1]={active=true,native_point=true,native_goal_x=20,native_goal_y=8,path=make([]Move_Point,2)}
 m.orders[1].path[0]={5,8};m.orders[1].path[1]={6,8}
 m.alive[8]=true;m.world.units[8]={kind=2,owner=0,x=6,y=8};m.motions[8]={x=6*32+16,y=8*32+16}
 if !testing.expect(t,match_point_prepare_motion(&m,1)) {return}
 x,y:=m.motions[1].x,m.motions[1].y
 local:=m.motions[1]
 tick_move_order(nil,&local,m.world.units[1],&m.assets,&m.orders[1])
 testing.expect(t,m.orders[1].next==1 && !match_point_admit_waypoint(&m,1),"Consuming a clear waypoint cannot authorize animation into the blocked next one")
 testing.expect(t,m.orders[1].native_wait==1 && len(m.orders[1].path)==0 && m.motions[1].x==x && m.motions[1].y==y)
}
