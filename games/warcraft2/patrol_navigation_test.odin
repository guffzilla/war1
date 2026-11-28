package warcraft2
import "core:testing"
import "core:encoding/json"

patrol_test_start :: proc(m:^Match_State,gx,gy:int) -> bool {
 return start_tactical_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,gx,gy,.PATROL)
}
patrol_test_finish_leg :: proc(t:^testing.T,m:^Match_State) -> int {
 chunks:=0
 for _ in 0..<10 {
  if !testing.expect(t,match_point_prepare_motion(m,1) && len(m.orders[1].path)>0) {return -1}
  chunks+=1
  last:=m.orders[1].path[len(m.orders[1].path)-1]
  reached:=last==(Move_Point{m.orders[1].native_goal_x,m.orders[1].native_goal_y})
  m.motions[1].x,m.motions[1].y=last.x*32+16,last.y*32+16;m.orders[1].next=len(m.orders[1].path)-1
  tick_move_order(nil,&m.motions[1],m.world.units[1],&m.assets,&m.orders[1])
  if reached {testing.expect(t,!match_point_prepare_motion(m,1));return chunks}
 }
 return -1
}

@(test)
patrol_native_caches_repeat_both_legs_beyond_twenty_points :: proc(t:^testing.T) {
 m:=attack_route_test_match();defer transport_test_destroy(&m)
 if !testing.expect(t,patrol_test_start(&m,110,8)) {return}
 testing.expect(t,m.attacks[1].native_patrol && m.orders[1].native_pending && m.orders[1].native_order==5 && len(m.orders[1].path)==0)
 for leg in 0..<4 {
  testing.expect(t,patrol_test_finish_leg(t,&m)==6)
  expected:=i16(4 if leg%2==0 else 110)
  testing.expect(t,m.orders[1].native_order==5 && m.orders[1].native_goal_x==expected && m.attacks[1].goal_x==expected && m.attacks[1].origin_x==(110 if leg%2==0 else 4) && !m.attacks[1].point_idle)
 }
}

@(test)
patrol_arrival_records_the_actual_clipped_endpoint :: proc(t:^testing.T) {
 m:=attack_route_test_match();defer transport_test_destroy(&m)
 for y in 0..<32 {for x in 64..<128 {m.world.terrain_flags[y*128+x]=0x40;m.world.region_ids[y*128+x]=0xffff}}
 if !testing.expect(t,patrol_test_start(&m,110,8)) {return}
 testing.expect(t,m.orders[1].native_goal_x==64 && m.attacks[1].goal_x==110)
 // Supply the arrival callback at the admitted coordinate. This unit test
 // does not claim the blocked boundary itself can be physically entered.
 m.motions[1].x=64*32+16
 match_point_finish(&m,1,true,true)
 testing.expect(t,m.attacks[1].origin_x==64 && m.attacks[1].goal_x==4 && m.orders[1].native_goal_x==4,"The requested 110 must not remain the next return endpoint")
}

@(test)
patrol_combat_resume_keeps_memory_and_gates_reissue_once :: proc(t:^testing.T) {
 m:=attack_route_test_match();defer transport_test_destroy(&m)
 if !testing.expect(t,patrol_test_start(&m,110,8)) {return}
 move_order_clear(&m.orders[1]);m.motions[1].x=30*32+16;m.attacks[1].resume_pending=true
 _=match_acquire_combat_targets(&m)
 testing.expect(t,m.orders[1].native_order==5 && m.orders[1].native_goal_x==110 && m.attacks[1].origin_x==4 && m.attacks[1].resume_cooldown==40 && !m.attacks[1].resume_pending)
 match_point_finish(&m,1,true)
 _=match_acquire_combat_targets(&m)
 testing.expect(t,m.attacks[1].point_idle && !m.attacks[1].resume_pending && !m.orders[1].active)
 m.attacks[1].resume_cooldown=0
 _=match_acquire_combat_targets(&m)
 testing.expect(t,m.attacks[1].point_idle && !m.orders[1].active,"Cooldown expiry alone must not poll an idle remembered order")
 m.attacks[1].resume_pending=true;_=match_acquire_combat_targets(&m)
 testing.expect(t,m.orders[1].native_order==5 && m.attacks[1].resume_cooldown==40)
 m.motions[1].x=110*32+16;match_point_finish(&m,1,true,true)
 testing.expect(t,m.attacks[1].resume_cooldown==0 && m.orders[1].native_goal_x==4,"The leg callback's word write also clears the resume cooldown")
}

@(test)
patrol_immediate_idle_retains_memory_without_retrying_every_tick :: proc(t:^testing.T) {
 m:=attack_route_test_match();defer transport_test_destroy(&m)
 if !testing.expect(t,patrol_test_start(&m,110,8)) {return}
 match_point_finish(&m,1,false)
 for _ in 0..<8 {_=match_acquire_combat_targets(&m)}
 testing.expect(t,m.attacks[1].native_patrol && m.attacks[1].point_idle && m.attacks[1].origin_x==4 && m.attacks[1].goal_x==110 && !m.orders[1].active && !m.attacks[1].resume_pending)
}

@(test)
patrol_save_distinguishes_native_memory_from_legacy_endpoints :: proc(t:^testing.T) {
 m:=attack_route_test_match();defer transport_test_destroy(&m)
 if !testing.expect(t,patrol_test_start(&m,110,8)) {return}
 source:=Game_Save{version=GAME_SAVE_VERSION,world=m.world,orders=m.orders,attacks=m.attacks}
 raw,err:=json.marshal(source);if !testing.expect(t,err==nil) {return};defer delete(raw)
 restored:Game_Save;if !testing.expect(t,json.unmarshal(raw,&restored)==nil) {return};defer game_save_destroy(&restored)
 testing.expect(t,game_save_point_navigation_valid(&restored) && restored.attacks[1].native_patrol && restored.orders[1].native_order==5)
 restored.version=16;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.version=17
 move_order_clear(&restored.orders[1]);restored.attacks[1].point_idle=true;restored.attacks[1].resume_cooldown=7
 testing.expect(t,game_save_point_navigation_valid(&restored))
 restored.attacks[1].tactical=.NONE;testing.expect(t,!game_save_point_navigation_valid(&restored))
 restored.attacks[1]={tactical=.PATROL,origin_x=4,origin_y=8,goal_x=110,goal_y=8};restored.version=16
 testing.expect(t,game_save_point_navigation_valid(&restored),"Older Patrol saves retain their legacy fixed-endpoint routing")
}

@(test)
remembered_idle_orders_leave_idle_state_when_acquiring_a_target :: proc(t:^testing.T) {
 for mode in ([2]Tactical_Order{.PATROL,.ATTACK_MOVE}) {
  f:Tactical_Test_Fixture;tactical_test_init(&f)
  f.units[1].x=3;f.motions[1].x=3*32+16
  f.attacks[0]={target=-1,tactical=mode,native_patrol=mode==.PATROL,point_idle=true,origin_x=2,origin_y=4,goal_x=8,goal_y=4}
  testing.expect(t,match_acquire_combat_targets(&f.m)==1 && f.attacks[0].active && !f.attacks[0].point_idle && f.attacks[0].resume_pending,"A new combat order must not keep the idle marker during its pursuit cache")
  tactical_test_destroy(&f)
 }
}

@(test)
patrol_blocked_step_freezes_then_reissues_the_remembered_leg :: proc(t:^testing.T) {
 m:=attack_route_test_match();defer transport_test_destroy(&m)
 m.alive[8]=true;m.world.units[8]={kind=0,owner=0,x=5,y=8};m.motions[8]={x=5*32+16,y=8*32+16,state=3}
 m.orders[8]={active=true,path=make([]Move_Point,1)};m.orders[8].path[0]={7,8}
 if !testing.expect(t,patrol_test_start(&m,110,8)) {return}
 x,y:=m.motions[1].x,m.motions[1].y
 m.orders[1].native_failures=14
 testing.expect(t,!match_point_prepare_motion(&m,1) && m.orders[1].native_stop && m.orders[1].native_wait==15)
 for _ in 0..<15 {_=match_point_prepare_motion(&m,1)}
 testing.expect(t,m.motions[1].x==x && m.motions[1].y==y && m.attacks[1].point_idle && m.attacks[1].resume_pending && !m.orders[1].active)
 m.motions[8].y=12*32+16
 _=match_acquire_combat_targets(&m)
 testing.expect(t,m.orders[1].native_order==5 && m.orders[1].native_pending && m.attacks[1].origin_x==4 && m.attacks[1].goal_x==110 && m.attacks[1].resume_cooldown==40)
}
