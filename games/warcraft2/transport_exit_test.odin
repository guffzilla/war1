package warcraft2

import "core:testing"

@(test)
transport_exit_keeps_region_limit_and_live_occupancy :: proc(t:^testing.T) {
 flags,regions:[1024]u16
 for &flag in flags {flag=0x100}
 for &region in regions {region=0x4000}
 masks:=[1]u16{2510};movement_flags:[1]u16;rules:[110]Unit_Rule
 rules[2]={kind=2,footprint_w=1,footprint_h=1};rules[28]={kind=28,footprint_w=2,footprint_h=2}
 units:=[3]Placed_Unit{{kind=28},{kind=2},{kind=2}}
 motions:=[3]Native_Motion{{x=10*32+32,y=10*32+32},{},{x=9*32+16,y=10*32+16}}
 alive:=[3]bool{true,false,true}
 assets:=Unit_Assets{rules=rules[:],movement_masks=masks[:],movement_flags=movement_flags[:]}
 world:=Pud{width=32,height=32,units=units[:],terrain_flags=flags[:],region_ids=regions[:]}
 // Native spiral starts west. A live ground unit blocks that anchor even
 // when the authored map omits dynamic occupancy; another region cannot win.
 flags[10*32+9]=0
 flags[11*32+9]=0;regions[11*32+9]=0x4001
 _,_,found:=native_transport_unload_tile(&world,&assets,motions[:],alive[:],1,0)
 testing.expect(t,!found,"A full shoreline cannot unload onto a unit or a disconnected region")
 alive[2]=false
 x,y,found2:=native_transport_unload_tile(&world,&assets,motions[:],alive[:],1,0)
 testing.expect(t,found2 && x==9 && y==10,"Freeing the original first candidate must allow unloading")
 flags[10*32+9]=0x100;flags[10*32+6]=0
 _,_,found=native_transport_unload_tile(&world,&assets,motions[:],alive[:],1,0)
 testing.expect(t,!found,"Transport limit 6 cannot use a distant construction-exit candidate")
 _,_,found=native_builder_reposition_tile(&world,&assets,0,10,10,10,10,1,1,-1,nil,nil)
 testing.expect(t,found,"Construction's limit 12 can reach the separate farther candidate")
 world.region_ids=nil
 _,_,found=native_transport_unload_tile(&world,&assets,motions[:],alive[:],1,0)
 testing.expect(t,!found,"Missing region data must not invent connectivity")
}

@(test)
campaign_transport_unloads_near_ship_and_preserves_blocked_cargo :: proc(t:^testing.T) {
 flags,regions:[1024]u16;for &flag in flags {flag=0x100}
 masks:=[1]u16{2510};movement_flags:[1]u16;rules:[110]Unit_Rule
 for kind in ([3]int{2,28,100}) {rules[kind]={kind=kind,footprint_w=1,footprint_h=1}}
 script:[512]u8
 units:=[3]Placed_Unit{{x=10,y=10,kind=28,owner=6},{kind=2,owner=4},{x=11,y=10,kind=100,owner=15}}
 motions:=[3]Native_Motion{{x=336,y=336},{},{x=368,y=336}}
 alive:=[3]bool{true,false,true};tasks:=[3]int{-2,-1,-1};carriers:=[3]int{-1,0,-1};delivered:[3]bool
 orders:[3]Move_Order;attacks:[3]Attack_Order
 assets:=Unit_Assets{rules=rules[:],movement_masks=masks[:],movement_flags=movement_flags[:],script=script[:]}
 world:=Pud{width=32,height=32,units=units[:],terrain_flags=flags[:],region_ids=regions[:]}
 flags[10*32+10]=2
 n:=advance_human10_transport_tasks(&world,&assets,motions[:],alive[:],orders[:],attacks[:],tasks[:],carriers[:],delivered[:],6)
 testing.expect(t,n==0 && !alive[1] && carriers[1]==0 && !delivered[1],"Blocked exits leave cargo aboard without a delivery credit")
 tasks[0]=CAMPAIGN_TRANSPORT_TASK_UNLOAD
 flags[10*32+9]=0
 n=advance_human10_transport_tasks(&world,&assets,motions[:],alive[:],orders[:],attacks[:],tasks[:],carriers[:],delivered[:],6)
 x,y:=motion_tile_anchor(motions[1],units[1],&assets)
 testing.expect(t,n==1 && alive[1] && carriers[1]<0 && delivered[1] && x==9 && y==10,"The passenger exits by its ship, not on the Circle's far side")
 testing.expect(t,units[1].owner==6,"The existing campaign rescue transfer remains connected")
 // The shoreline gate applies to Unload All. A single-passenger native
 // unload has separate eligibility, covered by the original trace checker.
 alive[1]=false;carriers[1]=0;delivered[1]=false;tasks[0]=-2;flags[10*32+10]=0
 n=advance_human10_transport_tasks(&world,&assets,motions[:],alive[:],orders[:],attacks[:],tasks[:],carriers[:],delivered[:],6)
 testing.expect(t,n==0 && !alive[1] && carriers[1]==0 && !delivered[1],"Unload All away from shoreline must retain its cargo")
}

@(test)
construction_blocked_exit_retires_once_for_completion_and_cancel :: proc(t:^testing.T) {
 for kind in ([4]u8{58,59,103,104}) {for cancelled in ([2]bool{false,true}) {for callbacks_done in ([2]bool{false,true}) {
  flags,tiles:[256]u16;for &flag in flags {flag=0x100}
  masks:=[1]u16{2510};movement_flags:[1]u16;rules:[110]Unit_Rule;script:[512]u8
  rules[2]={kind=2,flags=0x101,footprint_w=1,footprint_h=1}
  rules[kind]={kind=int(kind),flags=0x20,footprint_w=2,footprint_h=2,gold_cost=100,lumber_cost=100}
  units:=[2]Placed_Unit{{x=5,y=5,kind=2},{x=6,y=5,kind=kind}}
  alive:=[2]bool{true,true};hp:=[2]int{30,40};selected:=[2]bool{true,false}
  motions:=[2]Native_Motion{{x=176,y=176,state=4},{x=224,y=192}}
  states:=[2]Construction_State{{},{active=true,complete=!cancelled,completion_callbacks_done=callbacks_done}}
  build:=[2]Build_Order{{active=true,building=1},{}};orders:[2]Move_Order;attacks:[2]Attack_Order;harvest:[2]Harvest_Order
  deaths,impacts:[4]Death_Effect;shots:[4]Projectile
  assets:=Unit_Assets{rules=rules[:],script=script[:],movement_masks=masks[:],movement_flags=movement_flags[:]}
  m:=Match_State{world=Pud{width=16,height=16,units=units[:],tiles=tiles[:],terrain_flags=flags[:]},assets=assets,alive=alive[:],hit_points=hp[:],selected_flags=selected[:],selected=0,motions=motions[:],construction=states[:],build_orders=build[:],orders=orders[:],attacks=attacks[:],harvest_orders=harvest[:],death_effects=deaths[:],impact_effects=impacts[:],projectiles=shots[:]}
  for unit in units {
   _=native_ai_unit_kind_count_apply_unit(&m.world,unit,1)
   _=native_ai_condition_counter_apply_unit(&m.world,&assets,unit,1)
  }
  m.world.player_resources[0]={1000,1000,0}
  if cancelled {testing.expect(t,match_cancel_construction(&m,1,0,true))}
  else if native_wall_kind(kind) {testing.expect(t,match_complete_wall(&m,1))}
  else {match_release_completed_builders_at(&m,1)}
  testing.expect(t,!alive[0] && hp[0]==0 && !selected[0] && m.selected<0 && !build[0].active && !orders[0].active && !attacks[0].active,"A failed exit must retire the builder and release its selection/order")
  testing.expect(t,m.world.ai_unit_kind_counts==Ai_Native_Unit_Kind_Counts{},"Retirement must decrement the native unit-kind count once")
  if !cancelled {testing.expect(t,!deaths[0].active && !impacts[0].active,"A trapped contained builder must not spawn an explosion")}
  prior:=m.world.player_resources[0];counters:=m.world.ai_condition_counters[0]
  match_release_completed_builders_at(&m,1)
  testing.expect(t,m.world.player_resources[0]==prior && m.world.ai_condition_counters[0]==counters,"Repeated completion cannot duplicate refunds or retirement counters")
  flags[5*16+4]=0
  match_release_completed_builders_at(&m,1)
  testing.expect(t,!alive[0],"Opening an exit after retirement cannot resurrect the worker")
 }}}
}
