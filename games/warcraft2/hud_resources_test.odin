package warcraft2
import "core:testing"
import "core:encoding/json"
import "core:sync"

@(test)
hud_food_retains_contained_units_and_counts_only_ready_capacity :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 for &rule in m.assets.rules[58:] {rule.flags=0x20}
 m.world.units[4].kind=74;m.world.units[5].kind=58;m.world.units[6].kind=59
 m.construction[6]={active=true,complete=false}
 m.world.units[7].kind=55
 initial:=hud_food_for_match(&m,0)
 testing.expect(t,initial==(Hud_Food_Count{used=4,capacity=5}))
 m.transport[0].native_order=32
 testing.expect(t,match_board_passenger(&m,1,0))
 testing.expect(t,hud_food_for_match(&m,0)==initial,"Embarking must not free food")
 m.world.units[9].kind=92
 m.harvest_orders[2]={active=true,inside_mine=true,source=.Gold,phase=.Mining,mine=9};m.alive[2]=false
 testing.expect(t,hud_food_for_match(&m,0)==initial,"A worker inside a mine still consumes food")
 m.harvest_orders[3]={active=true,source=.Lumber,phase=.Depositing,depot=4};m.alive[3]=false
 testing.expect(t,hud_food_for_match(&m,0)==initial,"Depot delivery is not a death")
 m.construction[6].complete=true
 testing.expect(t,hud_food_for_match(&m,0)==(Hud_Food_Count{used=4,capacity=9}))
 m.hit_points[2]=0
 testing.expect(t,hud_food_for_match(&m,0).used==3,"Dead contained workers stop consuming food")
 m.alive[5]=false
 testing.expect(t,hud_food_for_match(&m,0).capacity==5,"Destroyed farms lose their capacity")
 testing.expect(t,hud_food_for_match(&m,16)==(Hud_Food_Count{}))
}

@(test)
hud_food_caps_capacity_and_ignores_dead_units_and_map_markers :: proc(t:^testing.T) {
 rules:[110]Unit_Rule;rules[58].flags=0x20
 units:[64]Placed_Unit;alive:[64]bool
 for &unit,i in units {unit={kind=58,owner=0};alive[i]=true}
 units[0].kind=2;units[1].kind=94;units[2].owner=1;units[3].kind=2;alive[3]=false
 m:=Match_State{world=Pud{units=units[:]},assets=Unit_Assets{rules=rules[:]},alive=alive[:]}
 testing.expect(t,hud_food_for_match(&m,0)==(Hud_Food_Count{used=1,capacity=200}))
}

@(test)
hud_resource_alignment_and_native_tons_threshold :: proc(t:^testing.T) {
 for alignment in 0..<3 {
  first,last:=hud_resource_rect(alignment,0),hud_resource_rect(alignment,3)
  testing.expect(t,first.x>=HUD_WIDTH && last.x+last.w<=1280 && first.y==0)
  testing.expect(t,last.x-first.x==300)
 }
 testing.expect(t,hud_resource_rect(0,0).x==HUD_WIDTH && hud_resource_rect(2,3).x==1180)
 testing.expect(t,hud_resource_amount(999999,nil)=="999999")
 testing.expect(t,hud_resource_amount(1000000,nil)=="*TONS*")
 testing.expect(t,hud_resource_amount(0,nil)=="0")
}

@(test)
hud_food_snapshots_are_owner_totals_and_old_views_remain_compatible :: proc(t:^testing.T) {
 m:=transport_test_match();defer transport_test_destroy(&m)
 m.transport[0].native_order=32
 testing.expect(t,match_board_passenger(&m,1,0))
 state:=Worker_State{match=m};state.fog[0]=m.fog;state.fog[1]=m.fog
 for slot in 0..<2 {state.known_tiles[slot]=m.world.tiles;state.known_flags[slot]=m.world.terrain_flags}
 for slot in 0..<3 {
  owner:=0 if slot==2 else slot
  view:=worker_view(&state,u8(owner),slot==2)
  testing.expect(t,view.has_food && view.food==hud_food_for_match(&m,owner))
  testing.expect(t,view.food.used==(8 if owner==0 else 2),"An enemy's units must not contribute to a player's private total")
  raw,err:=json.marshal(view,allocator=context.temp_allocator);testing.expect(t,err==nil)
  restored:Worker_View;testing.expect(t,json.unmarshal(raw,&restored,allocator=context.temp_allocator)==nil)
  testing.expect(t,restored.has_food && restored.food==view.food)
 }
 old:Worker_View;testing.expect(t,json.unmarshal([]u8{123,125},&old,allocator=context.temp_allocator)==nil && !old.has_food)
}

@(test)
hud_food_invalid_snapshot_is_rejected_before_projection :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 previous:=online_state;defer {online_state=previous}
 previous_error:=online_error;online_error="";defer {delete(online_error);online_error=previous_error}
 bad:=Hud_Food_Count{used=5,capacity=201}
 online_state={has_view=true,view_tick=online_applied_tick+1,view=Worker_View{food=bad,has_food=true}}
 m:Match_State
 testing.expect(t,!online_project_match(&m) && len(m.world.units)==0 && online_error=="Invalid food snapshot")
}
