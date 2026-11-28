package warcraft2
import "core:testing"
import "core:encoding/json"

oil_retarget_test_alternative :: proc(m:^Match_State) {
 m.world.units[9]={kind=84,owner=0,x=60,y=20};m.motions[9]={x=60*32+48,y=20*32+48,state=2};m.alive[9]=true;m.hit_points[9]=1000
}

@(test)
manual_and_automatic_oil_returns_reselect_dead_depots_with_cargo :: proc(t:^testing.T) {
 for manual in ([2]bool{false,true}) {for kind in ([2]u8{26,27}) {
  m:=oil_route_test_match();defer transport_test_destroy(&m)
  m.world.units[1].kind=kind;oil_retarget_test_alternative(&m)
  m.harvest_orders[1]={source=.Oil,mine=-1 if manual else 4,cargo_flags=0x30 if manual else 0x38}
  testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
  target:=int(m.orders[1].native_target)-1;m.alive[target]=false
  testing.expect(t,!match_point_prepare_motion(&m,1))
  testing.expect(t,m.harvest_orders[1].active && m.harvest_orders[1].oil_route_pending && m.harvest_orders[1].return_only==manual && m.harvest_orders[1].cargo_flags==(0x30 if manual else 0x38))
  match_advance_oil_work(&m)
  testing.expect(t,m.orders[1].native_order==24 && m.orders[1].native_target!=u32(target+1) && m.harvest_orders[1].source==.Oil && m.world.player_resources[0].oil==1000)
 }}
}

@(test)
lost_oil_depot_without_replacement_idles_loaded_and_preserves_return_policy :: proc(t:^testing.T) {
 for manual in ([2]bool{false,true}) {
  m:=oil_route_test_match();defer transport_test_destroy(&m)
  m.harvest_orders[1]={source=.Oil,mine=-1 if manual else 4,cargo_flags=0x30 if manual else 0x38}
  testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
  m.alive[8]=false;testing.expect(t,!match_point_prepare_motion(&m,1))
  for _ in 0..<20 {match_advance_oil_work(&m)}
  task:=m.harvest_orders[1]
  testing.expect(t,!task.active && task.phase==.Wait_Depot && task.depot==-1 && !task.oil_route_pending && !m.orders[1].active && task.cargo_flags==(0x30 if manual else 0x38) && m.world.player_resources[0].oil==1000)
  oil_retarget_test_alternative(&m)
  testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
  testing.expect(t,m.harvest_orders[1].return_only==manual && m.harvest_orders[1].depot==9 && m.orders[1].native_order==24)
 }
}

@(test)
pending_and_arrived_oil_delivery_losses_reselect_instead_of_erasing_the_job :: proc(t:^testing.T) {
 for pending in ([2]bool{false,true}) {
  m:=oil_route_test_match();defer transport_test_destroy(&m);oil_retarget_test_alternative(&m)
  m.motions[1].x,m.motions[1].y=22*32+16,24*32+16
  m.harvest_orders[1]={active=true,source=.Oil,phase=.To_Depot,depot=8,mine=-1,return_only=true,cargo_flags=0x30,oil_route_pending=pending}
  m.alive[8]=false
  match_advance_oil_work(&m)
  testing.expect(t,m.harvest_orders[1].active && m.harvest_orders[1].source==.Oil && m.harvest_orders[1].depot==9 && m.harvest_orders[1].oil_route_pending && m.motions[1].mine_entry_stage==0)
  match_advance_oil_work(&m)
  testing.expect(t,m.orders[1].native_order==24 && m.harvest_orders[1].return_only && m.harvest_orders[1].cargo_flags==0x30 && m.world.player_resources[0].oil==1000)
 }
}

@(test)
oil_target_loss_save_metadata_covers_reselected_and_loaded_idle_states :: proc(t:^testing.T) {
 for alternative in ([2]bool{false,true}) {for manual in ([2]bool{false,true}) {
  m:=oil_route_test_match();defer transport_test_destroy(&m)
  if alternative {oil_retarget_test_alternative(&m)}
  m.harvest_orders[1]={source=.Oil,mine=-1 if manual else 4,cargo_flags=0x30 if manual else 0x38}
  testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
  m.alive[8]=false;testing.expect(t,!match_point_prepare_motion(&m,1))
  save:=Game_Save{version=GAME_SAVE_VERSION,world=m.world,motions=m.motions,alive=m.alive,hit_points=m.hit_points,orders=m.orders,attacks=m.attacks,harvest_orders=m.harvest_orders,build_orders=m.build_orders,passenger_carriers=m.passenger_carriers,selected=m.selected,selected_flags=m.selected_flags}
  testing.expect(t,game_save_oil_work_valid(&save) && game_save_point_navigation_valid(&save))
  raw,err:=json.marshal(save);if !testing.expect(t,err==nil) {return};defer delete(raw)
  restored:Game_Save;if !testing.expect(t,json.unmarshal(raw,&restored)==nil) {return};defer game_save_destroy(&restored)
  testing.expect(t,game_save_oil_work_valid(&restored) && game_save_point_navigation_valid(&restored))
  testing.expect(t,restored.harvest_orders[1].return_only==manual && restored.harvest_orders[1].cargo_flags==(0x30 if manual else 0x38))
 }}
}
