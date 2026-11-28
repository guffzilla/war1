package warcraft2
import "core:testing"
import "core:encoding/json"

harvest_route_test_match :: proc(depot:bool=false) -> Match_State {
 m:=point_test_match()
 kind:=u8(74 if depot else 92)
 m.assets.rules[kind]={kind=int(kind),flags=0x1020 if depot else 0x20,footprint_w=4 if depot else 3,footprint_h=4 if depot else 3,max_hp=1000}
 m.world.units[8]={kind=kind,owner=0 if depot else 15,x=110,y=8};m.alive[8]=true;m.hit_points[8]=1000;m.gold_mine_stock[8]=3
 m.motions[8]={x=110*32+i16(m.assets.rules[kind].footprint_w*16),y=8*32+i16(m.assets.rules[kind].footprint_h*16),state=2}
 return m
}

harvest_route_test_walk :: proc(t:^testing.T,m:^Match_State) -> int {
 chunks:=0
 for _ in 0..<300 {
  refill:=len(m.orders[1].path)==0
  if !match_point_prepare_motion(m,1) {if !m.orders[1].active {return chunks};continue}
  if !testing.expect(t,m.orders[1].next<len(m.orders[1].path)) {return -1}
  if refill {chunks+=1}
  point:=m.orders[1].path[m.orders[1].next]
  m.motions[1].x,m.motions[1].y=point.x*32+16,point.y*32+16
  tick_move_order(nil,&m.motions[1],m.world.units[1],&m.assets,&m.orders[1])
 }
 return -1
}

@(test)
gold_source_approach_refills_native_caches_before_reserving_stock :: proc(t:^testing.T) {
 m:=harvest_route_test_match();defer transport_test_destroy(&m)
 if !testing.expect(t,start_gold_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.gold_mine_stock,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,8)) {return}
 testing.expect(t,m.orders[1].native_order==23 && m.orders[1].native_target==9 && m.orders[1].native_pending && len(m.orders[1].path)==0)
 testing.expect(t,harvest_route_test_walk(t,&m)>=5 && !m.harvest_orders[1].route_blocked && m.gold_mine_stock[8]==3 && m.harvest_orders[1].cargo_flags==0,"Cache exhaustion is not source arrival or a resource reservation")
 x,y:=motion_tile_anchor(m.motions[1],m.world.units[1],&m.assets)
 reached,_,_:=native_ground_harvest_arrival(&m.world,m.assets.rules[2].flags,x,y,live_waypoint_target(&m.world,&m.assets,m.motions,8))
 testing.expect(t,reached)
 advance_gold_harvest_orders(&m.world,&m.assets,&m.motions,&m.alive,&m.orders,m.build_orders,&m.harvest_orders,&m.gold_mine_stock,m.construction)
 testing.expect(t,m.gold_mine_stock[8]==2 && m.harvest_orders[1].phase==.Mining && m.harvest_orders[1].cargo_flags==0xa0)
}

@(test)
native_return_cargo_reaches_the_building_range_before_deposit :: proc(t:^testing.T) {
 m:=harvest_route_test_match(true);defer transport_test_destroy(&m)
 m.harvest_orders[1]={cargo_flags=0xa0}
 if !testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1)) {return}
 before:=m.world.player_resources[0]
 testing.expect(t,m.orders[1].native_order==24 && m.orders[1].native_target==9 && m.harvest_orders[1].return_only)
 testing.expect(t,harvest_route_test_walk(t,&m)>=5 && m.world.player_resources[0]==before && !m.harvest_orders[1].route_blocked)
 advance_worker_manual_orders(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.construction,m.orders,m.harvest_orders)
 testing.expect(t,m.world.player_resources[0].gold==before.gold+100 && !m.harvest_orders[1].active && m.harvest_orders[1].cargo_flags&0xa0==0)
}

@(test)
blocked_source_cache_never_turns_into_remote_mining :: proc(t:^testing.T) {
 m:=harvest_route_test_match();defer transport_test_destroy(&m)
 m.world.units[9]=m.world.units[8];m.motions[9]=m.motions[8];m.alive[9]=true;m.gold_mine_stock[9]=3
 m.world.units[8]={kind=2,owner=0,x=5,y=8};m.motions[8]={x=5*32+16,y=8*32+16,state=3}
 m.orders[8]={active=true,path=make([]Move_Point,1)};m.orders[8].path[0]={7,8}
 if !testing.expect(t,start_gold_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.gold_mine_stock,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,9)) {return}
 m.orders[1].native_failures=14
 testing.expect(t,!match_point_prepare_motion(&m,1) && m.orders[1].native_stop)
 for _ in 0..<15 {_=match_point_prepare_motion(&m,1)}
 for _ in 0..<8 {advance_gold_harvest_orders(&m.world,&m.assets,&m.motions,&m.alive,&m.orders,m.build_orders,&m.harvest_orders,&m.gold_mine_stock,m.construction)}
 testing.expect(t,m.harvest_orders[1].route_blocked && !m.orders[1].active && m.harvest_orders[1].phase==.To_Mine && m.gold_mine_stock[9]==3 && m.harvest_orders[1].cargo_flags==0)
}

@(test)
blocked_delivery_preserves_cargo_until_an_explicit_reissue :: proc(t:^testing.T) {
 m:=harvest_route_test_match(true);defer transport_test_destroy(&m)
 m.harvest_orders[1]={cargo_flags=0xa0}
 if !testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1)) {return}
 before:=m.world.player_resources[0]
 match_harvest_route_finish(&m,1,false)
 for _ in 0..<8 {advance_worker_manual_orders(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.construction,m.orders,m.harvest_orders)}
 testing.expect(t,m.harvest_orders[1].route_blocked && m.harvest_orders[1].cargo_flags==0xa0 && m.world.player_resources[0]==before)
 testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1) && !m.harvest_orders[1].route_blocked && m.orders[1].native_order==24)
}

@(test)
automatic_delivery_retains_its_retarget_path_after_a_depot_is_destroyed :: proc(t:^testing.T) {
 m:=harvest_route_test_match(true);defer transport_test_destroy(&m)
 m.world.units[0]={kind=92,owner=15,x=80,y=8};m.alive[0]=true;m.gold_mine_stock[0]=20
 m.world.units[9]={kind=74,owner=0,x=20,y=20};m.motions[9]={x=20*32+64,y=20*32+64};m.alive[9]=true
 m.harvest_orders[1]={active=true,source=.Gold,phase=.Mining,mine=0,cargo_flags=0xa0}
 if !testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1)) {return}
 target:=int(m.orders[1].native_target)-1;m.alive[target]=false
 testing.expect(t,!match_point_prepare_motion(&m,1) && m.harvest_orders[1].phase==.Wait_Depot && !m.harvest_orders[1].route_blocked)
 advance_gold_harvest_orders(&m.world,&m.assets,&m.motions,&m.alive,&m.orders,m.build_orders,&m.harvest_orders,&m.gold_mine_stock,m.construction)
 testing.expect(t,m.orders[1].native_order==24 && m.orders[1].native_target!=u32(target+1) && m.harvest_orders[1].cargo_flags==0xa0)
}

@(test)
harvest_save_checks_target_task_and_blocked_route_metadata :: proc(t:^testing.T) {
 m:=harvest_route_test_match();defer transport_test_destroy(&m)
 if !testing.expect(t,start_gold_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.gold_mine_stock,m.orders,m.attacks,m.build_orders,m.harvest_orders,1,8)) {return}
 source:=Game_Save{version=GAME_SAVE_VERSION,world=m.world,alive=m.alive,orders=m.orders,attacks=m.attacks,harvest_orders=m.harvest_orders}
 raw,err:=json.marshal(source);if !testing.expect(t,err==nil) {return};defer delete(raw)
 restored:Game_Save;if !testing.expect(t,json.unmarshal(raw,&restored)==nil) {return};defer game_save_destroy(&restored)
 testing.expect(t,game_save_point_navigation_valid(&restored))
 restored.version=17;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.version=18
 restored.harvest_orders[1].mine=7;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.harvest_orders[1].mine=8
 move_order_clear(&restored.orders[1]);restored.harvest_orders[1].route_blocked=true
 testing.expect(t,game_save_point_navigation_valid(&restored))
 restored.version=17;testing.expect(t,!game_save_point_navigation_valid(&restored));restored.harvest_orders[1].route_blocked=false
 testing.expect(t,game_save_point_navigation_valid(&restored),"Older ordinary harvest tasks still import without native resource metadata")
}

@(test)
stopped_resource_orders_allow_idle_worker_retaliation_without_losing_cargo :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 f.rules[2]=f.rules[0];f.rules[2].kind=2;f.rules[2].flags|=0x100
 f.rules[3]=f.rules[2];f.rules[3].kind=3
 f.units[0].kind=2;f.units[1].kind=3
 f.harvest[0]={active=true,source=.Gold,phase=.To_Depot,depot=2,cargo_flags=0xa0,route_blocked=true}
 f.attacks[0]={target=-1,aggressor_id=2}
 testing.expect(t,match_acquire_combat_targets(&f.m)==1 && f.attacks[0].target==1 && !f.harvest[0].active && !f.harvest[0].route_blocked && f.harvest[0].cargo_flags==0xa0)
}
