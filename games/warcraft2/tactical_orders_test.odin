package warcraft2
import "core:testing"
import "core:sync"
import hk "../../shared/hotkeys"
import sdl "vendor:sdl3"

Tactical_Test_Fixture :: struct {
 m:Match_State,
 units:[4]Placed_Unit,rules:[110]Unit_Rule,script:[512]u8,terrain:[1024]u16,
 alive:[4]bool,motions:[4]Native_Motion,orders:[4]Move_Order,attacks:[4]Attack_Order,
 builds:[4]Build_Order,harvest:[4]Harvest_Order,invisibility:[4]int,
 fog:[8]Fog_Of_War,movement_flags:[2]u16,
}
tactical_test_init :: proc(f:^Tactical_Test_Fixture) {
 f.units={{x=2,y=4,kind=0,owner=0},{x=5,y=4,kind=1,owner=1},{x=4,y=5,kind=1,owner=2},{x=4,y=3,kind=30,owner=1}}
 for kind in ([3]int{0,1,8}) {f.rules[kind]={kind=kind,flags=0x80001,footprint_w=1,footprint_h=1,sight_range=1,acquire_human=4,acquire_computer=6,vision_range=6,target_mask=1,target_priority=128,weapon_type=0x1d}}
 f.rules[8].sight_range=4;f.rules[8].weapon_type=15
 f.rules[30]={kind=30,flags=0x80002,footprint_w=1,footprint_h=1,movement_class=1,target_priority=255}
 f.movement_flags[1]=4
 f.alive={true,true,true,true}
 for unit,i in f.units {f.motions[i]={x=i16(int(unit.x)*32+16),y=i16(int(unit.y)*32+16)}}
 f.fog[0]=fog_of_war_create(32,32);for &seen in f.fog[0].visible {seen=true}
 f.m={world=Pud{width=32,height=32,units=f.units[:],terrain_flags=f.terrain[:]},assets=Unit_Assets{rules=f.rules[:],script=f.script[:],movement_flags=f.movement_flags[:]},alive=f.alive[:],motions=f.motions[:],orders=f.orders[:],attacks=f.attacks[:],build_orders=f.builds[:],harvest_orders=f.harvest[:],invisibility_ticks=f.invisibility[:],targeting_fog=f.fog[:],campaign_local_player=-1}
 for &status in f.m.offline_setup.statuses {status=2};f.m.offline_setup.statuses[0]=0
 f.m.offline_relationships[0][0]=1;f.m.offline_relationships[0][2]=1
}
tactical_test_destroy :: proc(f:^Tactical_Test_Fixture) {for &order in f.orders {move_order_clear(&order)};fog_of_war_destroy(&f.fog[0])}
tactical_test_start :: proc(f:^Tactical_Test_Fixture,mode:Tactical_Order) -> bool {
 return start_tactical_order(&f.m.world,&f.m.assets,f.m.motions,f.m.alive,f.m.orders,f.m.attacks,f.m.build_orders,f.m.harvest_orders,0,8,4,mode)
}

@(test)
patrol_keeps_endpoints_across_combat_and_repeats_the_return_leg :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 testing.expect(t,tactical_test_start(&f,.PATROL))
 testing.expect(t,match_acquire_combat_targets(&f.m)==1 && f.attacks[0].target==1,"Patrol must choose the visible hostile ground unit, excluding ally and unattackable air")
 testing.expect(t,!f.orders[0].active && f.attacks[0].origin_x==2 && f.attacks[0].goal_x==8)
 f.alive[1]=false;f.motions[0].x=5*32+16
 _=match_acquire_combat_targets(&f.m)
 testing.expect(t,!f.attacks[0].active && f.orders[0].active && f.orders[0].path[len(f.orders[0].path)-1]==(Move_Point{8,4}),"A dead combat target must restore the patrol destination")
 move_order_clear(&f.orders[0]);f.motions[0].x=8*32+16
 _=match_acquire_combat_targets(&f.m)
 testing.expect(t,f.attacks[0].returning && f.orders[0].active && f.orders[0].path[len(f.orders[0].path)-1]==(Move_Point{2,4}))
 move_order_clear(&f.orders[0]);f.motions[0].x=2*32+16
 _=match_acquire_combat_targets(&f.m)
 testing.expect(t,!f.attacks[0].returning && f.orders[0].path[len(f.orders[0].path)-1]==(Move_Point{8,4}),"Patrol must continue for more than one round trip")
 flags:=[4]bool{true,false,false,false};captures:[4]int
 testing.expect(t,hud_stop_selection(&f.m.world,&f.m.assets,f.alive[:],flags[:],f.motions[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],captures[:],0)==1 && f.attacks[0].tactical==.NONE && !f.orders[0].active)
}

@(test)
stand_ground_never_chases_or_acquires_hidden_targets :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 f.units[0].kind=8
 testing.expect(t,tactical_test_start(&f,.STAND_GROUND))
 testing.expect(t,match_acquire_combat_targets(&f.m)==1 && f.attacks[0].target==1)
 original:=f.motions[0]
 f.motions[1].x=10*32+16
 _=match_acquire_combat_targets(&f.m)
 testing.expect(t,!f.attacks[0].active && !f.orders[0].active && f.motions[0].x==original.x && f.motions[0].y==original.y,"Stand Ground drops a fleeing target without planning an approach")
 f.motions[1].x=5*32+16;f.invisibility[1]=20
 testing.expect(t,match_acquire_combat_targets(&f.m)==0 && !f.attacks[0].active,"Invisibility must block automatic acquisition")
 f.invisibility[1]=0;for &seen in f.fog[0].visible {seen=false}
 testing.expect(t,match_acquire_combat_targets(&f.m)==0 && !f.attacks[0].active,"Fog-hidden targets must not be acquired from authoritative world knowledge")
 f.fog[0].visible[4*32+5]=true
 testing.expect(t,match_acquire_combat_targets(&f.m)==1 && f.attacks[0].tactical==.STAND_GROUND,"Revealing a legal target must resume stationary firing")
}

@(test)
combat_order_hotkeys_use_native_slots_and_online_intentions :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 hotkeys_ensure("",false);defer hotkeys_shutdown()
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 construction:[4]Construction_State;training:[4]Training_Order;research:[4]Research_Order
 f.m.construction=construction[:];f.m.training_orders=training[:];f.m.research_orders=research[:];f.m.selected=0
 selected:=[4]bool{true,false,false,false};f.m.selected_flags=selected[:]
 event:sdl.Event;event.key.type=.KEY_DOWN;event.key.scancode=.P
 c:=hotkey_command(event,&f.m.world,&f.m.assets,f.alive[:],construction[:],training[:],research[:],0,0,0,false)
 testing.expect(t,c.found && c.order==.PATROL)
 event.key.scancode=.T;c=hotkey_command(event,&f.m.world,&f.m.assets,f.alive[:],construction[:],training[:],research[:],0,0,0,false)
 testing.expect(t,c.found && hud_combat_slot(c.x,c.y)==4)
 hk.Preset(&command_hotkeys,true);event.key.scancode=hk.Grid_Key(4)
 c=hotkey_command(event,&f.m.world,&f.m.assets,f.alive[:],construction[:],training[:],research[:],0,0,0,false)
 testing.expect(t,c.found && hud_combat_slot(c.x,c.y)==4,"Grid Stand Ground must activate native card slot 4")
 old_active,old_seat,old_chat,old_orders:=online_active,online_seat,online_chat_open,online_orders
 online_active=true;online_seat=0;online_chat_open=false;online_orders=nil
 defer {delete(online_orders);online_active=old_active;online_seat=old_seat;online_chat_open=old_chat;online_orders=old_orders}
 cam_x,cam_y,zoom:=f32(0),f32(0),f32(24);choice,page:=0,0;placing:=false;spell:Spell_Target_Mode;order:Hud_Order_Target
 _=online_match_input(&f.m,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,len(online_orders)==1 && online_orders[0].command==16 && f.attacks[0].tactical==.NONE,"Connected commands must wait for server simulation")
 event.key.scancode=hk.Grid_Key(3)
 _=online_match_input(&f.m,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,order==.PATROL)
 click:sdl.Event;click.button.type=.MOUSE_BUTTON_DOWN;click.button.button=sdl.BUTTON_LEFT;click.button.x=512;click.button.y=96
 _=online_match_input(&f.m,click,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,len(online_orders)==2 && online_orders[1].command==15 && online_orders[1].argument==0 && online_orders[1].x==8 && online_orders[1].y==4,"Patrol sends coordinates without any hidden entity ID")
}

@(test)
custom_rules_preserve_acquisition_and_ranger_range_upgrade :: proc(t:^testing.T) {
 rules:[110]Unit_Rule;rules[18].kind=18;assets:=Unit_Assets{rules=rules[:]};data:[5694]u8
 data[3436+18]=9;data[3546+18]=6;data[3876+18]=77;data[5144+18]=7;data[3326+18]=4
 testing.expect(t,apply_map_unit_overrides(&assets,data[:]) && rules[18].acquire_computer==9 && rules[18].acquire_human==6 && rules[18].target_priority==77 && rules[18].target_mask==7)
 world:Pud;unit:=Placed_Unit{kind=18,owner=2}
 testing.expect(t,unit_player_attack_range(&world,&assets,unit)==4)
 world.player_upgrade_levels[2][8]=1
 testing.expect(t,unit_player_attack_range(&world,&assets,unit)==5,"Native Ranger range research must affect firing and approach distance, not only acquisition")
}
