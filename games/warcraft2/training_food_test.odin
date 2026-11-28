package warcraft2
import "core:testing"
import "core:sync"
import sdl "vendor:sdl3"

training_food_test_match :: proc() -> Match_State {
 m:=transport_test_match()
 initialize_native_player_defaults(&m.world)
 for &rule,i in m.assets.rules {rule={kind=i,flags=0x20 if i>=58 else 1,footprint_w=1,footprint_h=1,max_hp=100}}
 m.assets.rules[2].gold_cost=400;m.assets.rules[2].construction_rate=1
 m.world.units[0]={kind=74,owner=0,x=2,y=2}
 m.world.units[1]={kind=2,owner=0,x=2,y=8}
 m.world.units[2]={kind=0,owner=0,x=4,y=8}
 m.world.units[3]={kind=0,owner=0,x=6,y=8}
 m.world.units[4]={kind=58,owner=0,x=2,y=11}
 m.world.units[5]={kind=74,owner=0,x=6,y=2}
 m.world.units[6]={kind=2,owner=0,x=8,y=8}
 m.world.units[7]={kind=0,owner=0,x=8,y=11}
 m.world.units[8]={kind=75,owner=1,x=26,y=2}
 m.world.units[9]={kind=3,owner=1,x=26,y=8}
 m.world.player_resources[0]={gold=10000,lumber=10000,oil=10000}
 for unit,i in m.world.units {m.motions[i]={x=i16(unit.x*32+16),y=i16(unit.y*32+16)}}
 return m
}

training_food_test_advance :: proc(m:^Match_State) {
 advance_training_orders(&m.world,&m.assets,&m.motions,&m.alive,&m.hit_points,&m.orders,&m.attacks,&m.construction,&m.build_orders,&m.harvest_orders,&m.gold_mine_stock,&m.training_orders,&m.render_order,&m.render_order_count)
 match_grow_entity_state(m)
}

@(test)
training_food_rejection_preserves_banks_and_recovers_with_ready_farms :: proc(t:^testing.T) {
 m:=training_food_test_match();defer transport_test_destroy(&m)
 m.construction[4]={active=true,complete=false}
 bank:=m.world.player_resources[0]
 testing.expect(t,!start_training_order(&m.world,&m.assets,m.training_orders,m.alive,m.construction,0,2,m.research_orders))
 testing.expect(t,!m.training_orders[0].active && m.world.player_resources[0]==bank)
 m.construction[4].complete=true
 testing.expect(t,start_training_order(&m.world,&m.assets,m.training_orders,m.alive,m.construction,0,2,m.research_orders))
 testing.expect(t,m.world.player_resources[0].gold==bank.gold-400)
}

@(test)
training_food_worker_commands_include_contained_workers :: proc(t:^testing.T) {
 m:=training_food_test_match();defer transport_test_destroy(&m)
 m.world.units[9].owner=0;m.world.units[8].kind=92;m.world.units[8].owner=15
 m.harvest_orders[6]={active=true,inside_mine=true,source=.Gold,phase=.Mining,mine=8};m.alive[6]=false
 state:=Worker_State{match=m};state.players[0].occupied=true
 bank:=m.world.player_resources[0]
 testing.expect(t,native_food_for_match(&m,0)==(Native_Food_Count{used=6,capacity=6}))
 testing.expect(t,!worker_apply_order(&state,{slot=0,entity=1,command=7,argument=2}) && m.world.player_resources[0]==bank)
 m.hit_points[6]=0;state.match=m
 testing.expect(t,worker_apply_order(&state,{slot=0,entity=1,command=7,argument=2}))
 testing.expect(t,state.match.training_orders[0].active)
}

@(test)
training_food_does_not_reserve_slots_or_block_accepted_completion :: proc(t:^testing.T) {
 m:=training_food_test_match();defer transport_test_destroy(&m)
 before:=native_food_for_match(&m,0)
 for producer in ([2]int{0,5}) {
  testing.expect(t,start_training_order(&m.world,&m.assets,m.training_orders,m.alive,m.construction,producer,2,m.research_orders,native_food_for_match(&m,0)))
  testing.expect(t,native_food_for_match(&m,0)==before,"Queued training must not reserve food")
 }
 m.alive[4]=false
 bank:=m.world.player_resources[0]
 training_food_test_advance(&m);training_food_test_advance(&m);training_food_test_advance(&m)
 testing.expect(t,len(m.world.units)==12 && !m.training_orders[0].active && !m.training_orders[5].active)
 testing.expect(t,m.world.player_resources[0]==bank && native_food_for_match(&m,0)==(Native_Food_Count{used=7,capacity=2}))
 testing.expect(t,!start_training_order(&m.world,&m.assets,m.training_orders,m.alive,m.construction,0,2,m.research_orders,native_food_for_match(&m,0)))
 testing.expect(t,m.world.player_resources[0]==bank)
}

@(test)
training_barracks_share_one_exit_in_entity_slot_order :: proc(t: ^testing.T) {
 for race in 0..<2 {
  for swapped in ([2]bool{false, true}) {
   m := training_food_test_match()
   defer transport_test_destroy(&m)
   kind, item := u8(60+race), u8(race)
   m.assets.rules[kind].footprint_w = 3
   m.assets.rules[kind].footprint_h = 3
   m.assets.rules[item].gold_cost = 600
   for &flag in m.world.terrain_flags { flag = 0xffff }
   m.world.terrain_flags[10*m.world.width+13] = 0
   for index in 0..<2 {
    x := 10 if (index == 0) != swapped else 14
    unit := Placed_Unit{kind=kind, owner=u8(index), x=u16(x), y=10}
    m.world.units[index] = unit
    m.motions[index] = initialize_unit_motion(&m.assets, unit)
    m.world.player_resources[index].gold = 9400
    m.training_orders[index] = {active=true, scheduled=true, item=item, progress=2, duration=2}
   }
   before := len(m.world.units)
   training_food_test_advance(&m)
   testing.expect_value(t, len(m.world.units), before+1)
   if len(m.world.units) > before {
    testing.expect_value(t, m.world.units[before], Placed_Unit{kind=item, owner=0, x=13, y=10})
   }
   testing.expect_value(t, m.world.player_resources[0].gold, 9400)
   testing.expect_value(t, m.world.player_resources[1].gold, 10000)
  }
 }
}

@(test)
training_food_cancellation_and_failed_spawn_refund_without_food_reservations :: proc(t:^testing.T) {
 m:=training_food_test_match();defer transport_test_destroy(&m)
 bank:=m.world.player_resources[0];food:=native_food_for_match(&m,0)
 testing.expect(t,building_command_start(&m.world,&m.assets,m.alive,m.construction,m.training_orders,m.research_orders,0,0,0,food))
 testing.expect(t,building_command_cancel(&m.world,&m.assets,m.alive,m.training_orders,m.research_orders,0,0))
 testing.expect(t,m.world.player_resources[0]==bank && native_food_for_match(&m,0)==food)
 testing.expect(t,building_command_start(&m.world,&m.assets,m.alive,m.construction,m.training_orders,m.research_orders,0,0,0,food))
 for &flag in m.world.terrain_flags {flag=0xffff}
 training_food_test_advance(&m);training_food_test_advance(&m);training_food_test_advance(&m)
 testing.expect(t,len(m.world.units)==10 && !m.training_orders[0].active && m.world.player_resources[0]==bank && native_food_for_match(&m,0)==food)
}

@(test)
training_food_online_preflight_uses_authoritative_hidden_army_total :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 previous,seat,chat,replay:=online_state,online_seat,online_chat_open,online_replay
 previous_error:=online_error;online_error=""
 defer {online_state=previous;online_seat=seat;online_chat_open=chat;online_replay=replay;delete(online_error);online_error=previous_error}
 m:=training_food_test_match();defer transport_test_destroy(&m);m.selected=0
 online_seat=0;online_chat_open=false;online_replay={}
 online_state={has_view=true,view=Worker_View{slot=0,food=Native_Food_Count{used=6,capacity=6},has_food=true}}
 event:sdl.Event;event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT;event.button.x=30;event.button.y=490
 x,y,zoom:=f32(0),f32(0),f32(32);choice,page:=0,0;placing:=false;spell:=Spell_Target_Mode.NONE;order:=Hud_Order_Target.NONE
 _=online_match_input(&m,event,&x,&y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,online_error=="Not enough food...build more farms." && !m.training_orders[0].active)
}

@(test)
training_food_ai_uses_the_shared_food_gate :: proc(t:^testing.T) {
 m:=training_food_test_match();defer transport_test_destroy(&m);m.world.units[9].owner=0
 statuses:[16]u8;statuses[0]=1
 _=native_ai_economy_step(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.construction,m.build_orders,m.harvest_orders,m.training_orders,m.research_orders,m.gold_mine_stock,{},false,statuses,&m)
 for job in m.training_orders {testing.expect(t,!job.active,"AI must not train above the same food gate as a player")}
}
