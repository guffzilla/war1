package warcraft2
import "core:testing"

depot_test_match :: proc() -> Match_State {
 m:=point_test_match()
 m.assets.rules[74]={kind=74,flags=0x1020,footprint_w=4,footprint_h=4}
 m.assets.rules[76]={kind=76,flags=0x40020,footprint_w=3,footprint_h=3}
 m.assets.rules[84]={kind=84,flags=0x1000020,footprint_w=3,footprint_h=3}
 m.assets.rules[26]={kind=26,flags=0x208,footprint_w=2,footprint_h=2,movement_class=2}
 m.world.units[2]={kind=74,owner=0,x=12,y=8};m.motions[2]={x=12*32+64,y=8*32+64};m.alive[2]=true
 m.world.units[3]={kind=74,owner=0,x=4,y=20};m.motions[3]={x=4*32+64,y=20*32+64};m.alive[3]=true
 return m
}

@(test)
depot_selection_uses_native_distance_before_searching_a_route :: proc(t:^testing.T) {
 m:=depot_test_match();defer transport_test_destroy(&m)
 for y in 2..=18 {m.world.terrain_flags[y*128+10]=0x40}
 index,route,found:=find_gold_depot_route(&m.world,&m.assets,m.motions,m.alive,1,m.construction);defer move_order_clear(&route)
 legacy:=m.world;legacy.region_ids=nil
 old,old_route,old_found:=find_gold_depot_route(&legacy,&m.assets,m.motions,m.alive,1,m.construction);defer move_order_clear(&old_route)
 testing.expect(t,found && index==2 && route.native_order==24 && route.native_pending && old_found && old==3,"The native selector chooses the closer footprint before a deferred native return cache, independently of A* path length")
}

@(test)
depot_equal_distance_replaces_in_scan_order_and_runtime_prefers_oldest_creation :: proc(t:^testing.T) {
 m:=depot_test_match();defer transport_test_destroy(&m)
 m.world.units[3]=m.world.units[2];m.motions[3]=m.motions[2]
 index,route,_,handled:=find_native_harvest_depot_route(&m.world,&m.assets,m.motions,m.alive,1,m.construction,0xa0);defer move_order_clear(&route)
 testing.expect(t,handled && index==2,"Original creation prepends to the list, so its <= replacement retains the earlier creation on a tie")
 candidates:=[2]Native_Harvest_Depot{{id=1,owner=0,x=12,y=8,width=4,height=4,flags=0x1020,ready=true},{id=2,owner=0,x=12,y=8,width=4,height=4,flags=0x1020,ready=true}}
 testing.expect(t,native_harvest_depot_select(&m.world,4,8,0,0x101,0xa0,candidates[:])==2)
 candidates[0],candidates[1]=candidates[1],candidates[0]
 testing.expect(t,native_harvest_depot_select(&m.world,4,8,0,0x101,0xa0,candidates[:])==1)
}

@(test)
refinery_region_accepts_any_footprint_cell_but_ground_depots_require_the_anchor :: proc(t:^testing.T) {
 m:=depot_test_match();defer transport_test_destroy(&m)
 m.alive[3]=false;m.world.units[1].kind=26;m.motions[1]={x=4*32+32,y=8*32+32}
 m.world.units[2].kind=84;m.motions[2]={x=12*32+48,y=8*32+48}
 for y in 8..<11 {for x in 12..<15 {m.world.region_ids[y*128+x]=0x4001}}
 m.world.region_ids[10*128+14]=0x4000
 testing.expect(t,same_oil_region(&m.world,&m.assets,m.motions,1,2))
 index,route,_,handled:=find_native_harvest_depot_route(&m.world,&m.assets,m.motions,m.alive,1,m.construction,0x20);defer move_order_clear(&route)
 testing.expect(t,handled && index==2)
 m.world.units[1].kind=2;m.motions[1]={x=4*32+16,y=8*32+16}
 testing.expect(t,!same_oil_region(&m.world,&m.assets,m.motions,1,2),"A ground worker does not get the naval footprint-region exception")
 m.world.units[1].kind=26;m.motions[1]={x=4*32+32,y=8*32+32};m.world.region_ids[10*128+14]=0x4001
 testing.expect(t,!same_oil_region(&m.world,&m.assets,m.motions,1,2))
}

@(test)
depot_eligibility_distinguishes_cargo_owner_and_completion :: proc(t:^testing.T) {
 m:=depot_test_match();defer transport_test_destroy(&m)
 m.alive[3]=false;m.world.units[2].kind=76;m.motions[2]={x=12*32+48,y=8*32+48}
 gold,gr,gf,_:=find_native_harvest_depot_route(&m.world,&m.assets,m.motions,m.alive,1,m.construction,0xa0);defer move_order_clear(&gr)
 lumber,lr,lf,_:=find_native_harvest_depot_route(&m.world,&m.assets,m.motions,m.alive,1,m.construction,0x60);defer move_order_clear(&lr)
 testing.expect(t,gold==-1 && !gf && lumber==2 && lf)
 m.construction[2]={active=true}
 unfinished,ur,_,_:=find_native_harvest_depot_route(&m.world,&m.assets,m.motions,m.alive,1,m.construction,0x60);defer move_order_clear(&ur)
 testing.expect(t,unfinished==-1)
 m.construction[2].complete=true;m.world.units[2].owner=1
 other_owner,fr,_,_:=find_native_harvest_depot_route(&m.world,&m.assets,m.motions,m.alive,1,m.construction,0x60);defer move_order_clear(&fr)
 testing.expect(t,other_owner==-1)
}

@(test)
unreachable_native_depot_does_not_fall_through_or_deposit_cargo :: proc(t:^testing.T) {
 m:=depot_test_match();defer transport_test_destroy(&m)
 // Buildings can block every approach without changing the terrain's REGM.
 // Keep a farther depot reachable on the same connected land region.
 m.assets.rules[76].footprint_w=8;m.assets.rules[76].footprint_h=4
 m.assets.rules[84].footprint_w=4;m.assets.rules[84].footprint_h=4
 m.world.units[4]={kind=76,owner=1,x=10,y=4};m.motions[4]={x=10*32+128,y=4*32+64};m.alive[4]=true
 m.world.units[5]={kind=76,owner=1,x=10,y=12};m.motions[5]={x=10*32+128,y=12*32+64};m.alive[5]=true
 m.world.units[6]={kind=84,owner=1,x=8,y=8};m.motions[6]={x=8*32+64,y=8*32+64};m.alive[6]=true
 m.world.units[7]={kind=84,owner=1,x=16,y=8};m.motions[7]={x=16*32+64,y=8*32+64};m.alive[7]=true
 index,route,found:=find_gold_depot_route(&m.world,&m.assets,m.motions,m.alive,1,m.construction);defer move_order_clear(&route)
 testing.expect(t,index==2 && found && route.native_order==24,"The native order is admitted before its first cache; it must not switch to the farther depot")
 m.alive[0]=true;m.world.units[0]={kind=92,owner=7,x=80,y=8};m.gold_mine_stock[0]=20
 m.harvest_orders[1]={active=true,source=.Gold,phase=.To_Depot,mine=0,depot=2,cargo_flags=0xa0}
 m.orders[1]=route;route={}
 // Supply the no-route transition; the route tests separately exercise the
 // real cache/collision pipeline. A stopped cache cannot mean arrival.
 match_harvest_route_finish(&m,1,false)
 before:=m.world.player_resources[0]
 advance_gold_harvest_orders(&m.world,&m.assets,&m.motions,&m.alive,&m.orders,m.build_orders,&m.harvest_orders,&m.gold_mine_stock,m.construction)
 testing.expect(t,m.harvest_orders[1].route_blocked && m.harvest_orders[1].phase==.To_Depot && m.harvest_orders[1].cargo_flags==0xa0 && m.world.player_resources[0]==before && !m.orders[1].active)
}

@(test)
manual_cargo_return_uses_the_same_native_depot_as_automatic_harvesting :: proc(t:^testing.T) {
 m:=depot_test_match();defer transport_test_destroy(&m)
 for y in 2..=18 {m.world.terrain_flags[y*128+10]=0x40}
 m.harvest_orders[1]={cargo_flags=0xa0}
 testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1) && m.harvest_orders[1].depot==2 && m.harvest_orders[1].return_only && m.harvest_orders[1].cargo_flags==0xa0)
}
