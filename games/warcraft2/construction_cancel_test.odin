package warcraft2

import "core:testing"
import "core:sync"
import sdl "vendor:sdl3"

@(test)
waypoint_completion_requires_the_requested_logical_tile :: proc(t:^testing.T) {
 rules:=[1]Unit_Rule{{footprint_w=1,footprint_h=1}}
 script:[16]u8;assets:=Unit_Assets{rules=rules[:],script=script[:]};unit:=Placed_Unit{kind=0}
 for location in ([2][2]i16{{265,272},{272,265}}) {
  motion:=Native_Motion{x=location[0],y=location[1],state=3,direction=4}
  route:=Move_Order{active=true,path=make([]Move_Point,1)};route.path[0]={8,8}
  tick_move_order(script[:],&motion,unit,&assets,&route)
  testing.expect(t,route.active,"Being within eight pixels on the previous tile must not complete the route")
  motion.x,motion.y=274,274
  tick_move_order(script[:],&motion,unit,&assets,&route)
  testing.expect(t,!route.active && len(route.path)==0,"Arriving in the requested tile completes and releases the route")
 }
 motion:=Native_Motion{x=146,y=686,state=3,direction=5}
 route:=Move_Order{active=true,path=make([]Move_Point,1)};route.path[0]={4,21}
 defer move_order_clear(&route)
 tick_move_order(script[:],&motion,unit,&assets,&route)
 testing.expect(t,route.active && motion.direction==4,"A reached X tile must not be crossed backwards while entering the requested Y tile")
 motion.y=690
 tick_move_order(script[:],&motion,unit,&assets,&route)
 testing.expect(t,!route.active,"Crossing the remaining logical boundary must finish the waypoint")
}

@(test)
construction_cancel_refunds_releases_builder_and_rejects_repeats :: proc(t:^testing.T) {
 for multiplayer in ([2]bool{false,true}) {for kind in ([5]u8{58,74,86,103,104}) {
  entities:=[2]Placed_Unit{{x=6,y=6,kind=2,owner=0},{x=5,y=5,kind=kind,owner=0}}
  rules:[110]Unit_Rule;rules[2]={kind=2,flags=1,footprint_w=1,footprint_h=1};rules[kind]={kind=int(kind),flags=0x20,footprint_w=3,footprint_h=3,gold_cost=50,lumber_cost=70,oil_cost=90}
  script:[512]u8;tiles,terrain:[256]u16;movement_masks,movement_flags:[1]u16
  alive:=[2]bool{true,true};hp:=[2]int{30,40};selected:=[2]bool{true,true}
  motions:=[2]Native_Motion{{x=208,y=208},{x=208,y=208}}
  construction:=[2]Construction_State{{},{active=true,flags=0x100}}
  orders:[2]Move_Order;attacks:[2]Attack_Order;harvest:[2]Harvest_Order
  builders:=[2]Build_Order{{active=true,building=1},{}}
  shots:[4]Projectile;deaths,impacts:[4]Death_Effect
  world:=Pud{width=16,height=16,units=entities[:],tiles=tiles[:],terrain_flags=terrain[:]};world.player_resources[0]={1000,2000,3000}
  m:=Match_State{world=world,assets=Unit_Assets{rules=rules[:],script=script[:],movement_masks=movement_masks[:],movement_flags=movement_flags[:]},alive=alive[:],hit_points=hp[:],selected_flags=selected[:],selected=1,motions=motions[:],construction=construction[:],orders=orders[:],attacks=attacks[:],harvest_orders=harvest[:],build_orders=builders[:],projectiles=shots[:],death_effects=deaths[:],impact_effects=impacts[:]}
  testing.expect(t,!match_cancel_construction(&m,1,1,multiplayer),"Foreign owner cannot cancel construction")
  construction[1].complete=true
  testing.expect(t,!match_cancel_construction(&m,1,0,multiplayer),"Completed construction cannot be cancelled")
  construction[1].complete=false
  orders[0]={active=true,path=make([]Move_Point,1)}
  testing.expect(t,match_cancel_construction(&m,1,0,multiplayer))
  testing.expect(t,m.world.player_resources[0]==(Player_Resources{1037,2052,3067 if multiplayer else 3000}),"Refund must truncate to 75%, with oil only in multiplayer")
  testing.expect(t,!alive[1] && hp[1]==0 && !selected[1] && selected[0] && m.selected<0,"Cancellation removes the structure and its selection")
  testing.expect(t,!builders[0].active && !orders[0].active && motions[0].state==2 && motions[0].wait==1,"Cancellation releases and wakes the builder")
  testing.expect(t,motions[0].x!=208 || motions[0].y!=208,"Contained builder must be placed outside its former construction site")
  testing.expect(t,deaths[0].active==(kind!=103 && kind!=104),"Native walls do not spawn the ordinary building death effect")
  paid:=m.world.player_resources[0]
  testing.expect(t,!match_cancel_construction(&m,1,0,multiplayer) && m.world.player_resources[0]==paid,"Repeated cancellation cannot duplicate a refund")
 }}
}

@(test)
construction_cancel_hotkey_uses_the_cancel_card_slot :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 hotkeys_ensure("",false);defer hotkeys_shutdown()
 entities:=[1]Placed_Unit{{kind=74,owner=0}};alive:=[1]bool{true};rules:[110]Unit_Rule;rules[74].flags=0x20
 construction:=[1]Construction_State{{active=true}};training:[1]Training_Order;research:[1]Research_Order
 world:=Pud{units=entities[:]};assets:=Unit_Assets{rules=rules[:]}
 event:sdl.Event;event.key.type=.KEY_DOWN;event.key.scancode=.ESCAPE
 command:=hotkey_command(event,&world,&assets,alive[:],construction[:],training[:],research[:],0,0,0,false)
 testing.expect(t,command.found && hud_build_slot(command.x,command.y)==8,"Unfinished structure Escape activates its actual Cancel button")
 // The connected input path must enqueue an authoritative intention rather
 // than deleting a locally projected building or opening the pause menu.
 old_active,old_seat,old_chat,old_orders:=online_active,online_seat,online_chat_open,online_orders
 online_active=true;online_seat=0;online_chat_open=false;online_orders=nil
 defer {delete(online_orders);online_active=old_active;online_seat=old_seat;online_chat_open=old_chat;online_orders=old_orders}
 m:=Match_State{world=world,assets=assets,alive=alive[:],construction=construction[:],training_orders=training[:],research_orders=research[:],selected=0}
 cam_x,cam_y,zoom:=f32(0),f32(0),f32(24);choice,page:=0,0;placing:=false;spell:Spell_Target_Mode;order:Hud_Order_Target
 leave:=online_match_input(&m,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,!leave && len(online_orders)==1 && online_orders[0].command==11 && online_orders[0].entity==1 && alive[0],"Online Escape must queue Cancel Construction while keeping the projected entity until its server update")
}
