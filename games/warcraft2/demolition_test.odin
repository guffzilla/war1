package warcraft2
import "core:testing"
import "core:sync"
import hk "../../shared/hotkeys"
import sdl "vendor:sdl3"

@(test)
demolition_blast_deduplicates_footprints_and_respects_air_and_invulnerability :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 f.units[0].kind=14;f.rules[14]={kind=14,flags=0xa080001,footprint_w=1,footprint_h=1,weapon_type=29}
 f.units[1]={x=3,y=4,kind=74,owner=0};f.rules[74]={kind=74,flags=0x21,footprint_w=2,footprint_h=2,armor=200}
 f.units[2]={x=1,y=3,kind=1,owner=1};f.units[3]={x=1,y=5,kind=30,owner=1}
 for unit,i in f.units {f.motions[i].x=i16(unit.x*32+16);f.motions[i].y=i16(unit.y*32+16)}
 hp:=[4]int{40,1000,1000,1000};inv:=[4]int{0,0,10,0};selected:=[4]bool{true,false,false,false}
 deaths,impacts:[16]Death_Effect;shots:[16]Projectile
 f.m.hit_points=hp[:];f.m.unholy_armor_ticks=inv[:];f.m.selected_flags=selected[:];f.m.death_effects=deaths[:];f.m.impact_effects=impacts[:];f.m.projectiles=shots[:]
 defer delete(f.m.sounds)
 testing.expect(t,start_demolition(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,1,3,4),"Manual Demolish permits a friendly building")
 match_detonate_demolition(&f.m,0)
 testing.expect(t,!f.alive[0] && !selected[0] && hp[1]==600,"A multi-cell allied building takes two armor-independent 200 hits, once")
 testing.expect(t,impacts[0].motion.y==f.motions[1].y-8,"The native impact is anchored eight pixels above its victim")
 testing.expect(t,hp[2]==1000 && hp[3]==1000,"Unholy armor and airborne occupancy exclude blast damage")
 testing.expect(t,len(f.m.sounds)==1 && f.m.sounds[0].id==17 && f.m.sounds[0].at_position,"Explosion sound survives the source unit's removal")
 match_detonate_demolition(&f.m,0)
 testing.expect(t,hp[1]==600 && len(f.m.sounds)==1,"A removed sapper cannot detonate twice")
}

@(test)
demolition_hotkeys_and_mouse_send_distinct_server_intentions :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 hotkeys_ensure("",false);defer hotkeys_shutdown()
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 f.units[0].kind=14;f.rules[14]={kind=14,flags=0xa080001,footprint_w=1,footprint_h=1,target_mask=1,acquire_human=4}
 construction:[4]Construction_State;training:[4]Training_Order;research:[4]Research_Order;flags:=[4]bool{true,false,false,false}
 f.m.construction=construction[:];f.m.training_orders=training[:];f.m.research_orders=research[:];f.m.selected=0;f.m.selected_flags=flags[:];f.m.fog=f.fog[0]
 event:sdl.Event;event.key.type=.KEY_DOWN;event.key.scancode=.D
 c:=hotkey_command(event,&f.m.world,&f.m.assets,f.alive[:],construction[:],training[:],research[:],0,0,0,false)
 testing.expect(t,c.found && c.order==.DEMOLISH)
 hk.Preset(&command_hotkeys,true);event.key.scancode=hk.Grid_Key(8)
 c=hotkey_command(event,&f.m.world,&f.m.assets,f.alive[:],construction[:],training[:],research[:],0,0,0,false)
 testing.expect(t,c.found && c.order==.DEMOLISH)
 testing.expect(t,hud_combat_slot(230,600,14)==8 && hud_combat_icon(14,8,{})==142 && hud_combat_icon(15,8,{})==143)
 testing.expect(t,!tactical_test_start(&f,.STAND_GROUND))
 testing.expect(t,start_attack_move(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,8,4))
 testing.expect(t,match_acquire_combat_targets(&f.m)==1 && f.attacks[0].demolish,"Remembered attack-move acquires through the original demolition branch")
 old_active,old_seat,old_chat,old_orders:=online_active,online_seat,online_chat_open,online_orders
 online_active=true;online_seat=0;online_chat_open=false;online_orders=nil
 defer {delete(online_orders);online_active=old_active;online_seat=old_seat;online_chat_open=old_chat;online_orders=old_orders}
 cam_x,cam_y,zoom:=f32(0),f32(0),f32(24);choice,page:=0,0;placing:=false;spell:Spell_Target_Mode;order:Hud_Order_Target
 click:sdl.Event;click.button.type=.MOUSE_BUTTON_DOWN;click.button.button=sdl.BUTTON_LEFT;click.button.x=230;click.button.y=600
 _=online_match_input(&f.m,click,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,order==.DEMOLISH && len(online_orders)==0)
 click.button.x=512;click.button.y=96
 _=online_match_input(&f.m,click,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,len(online_orders)==1 && online_orders[0].command==17 && online_orders[0].argument==0 && online_orders[0].x==8 && online_orders[0].y==4)
 click.button.button=sdl.BUTTON_RIGHT;click.button.x=HUD_WIDTH+5*24+1;click.button.y=4*24+1
 _=online_match_input(&f.m,click,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,len(online_orders)==2 && online_orders[1].command==17 && online_orders[1].argument==2,"Context-clicking a visible hostile sends Demolish")
 f.m.world.arena_teams_configured=true;f.m.world.arena_teams[0]=1;f.m.world.arena_teams[1]=1
 _=online_match_input(&f.m,click,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,len(online_orders)==3 && online_orders[2].command==1 && online_orders[2].argument==0,"Context-clicking a teammate sends Move")
}

@(test)
demolition_rejects_wrong_kind_self_and_invalid_coordinates :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 testing.expect(t,!start_demolition(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,1,5,4))
 f.units[0].kind=14;f.rules[14]={kind=14,flags=0xa080001,footprint_w=1,footprint_h=1}
 for target in ([3]int{-2,0,99}) {testing.expect(t,!start_demolition(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,target,5,4))}
 testing.expect(t,!start_demolition(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,-1,-1,4))
 testing.expect(t,!start_demolition(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,-1,32,4))
}
