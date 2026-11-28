package warcraft2

import "core:testing"
import "core:sync"
import sdl "vendor:sdl3"

online_test_mutex: sync.Mutex

@(test)
online_box_and_shift_click_select_only_live_owned_units :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 old_seat:=online_seat;online_seat=0;online_selection_reset();defer {online_selection_reset();online_seat=old_seat}
 entities:=[5]Placed_Unit{{kind=2,owner=0},{kind=2,owner=0},{kind=3,owner=1},{kind=74,owner=0},{kind=2,owner=0}}
 motions:=[5]Native_Motion{{x=80,y=80},{x=112,y=80},{x=144,y=80},{x=112,y=112},{x=80,y=112}}
 alive:=[5]bool{true,true,true,true,false};selected:[5]bool;draw_order:=[5]int{0,1,2,3,4};rules:[128]Unit_Rule;rules[74].flags=0x20
 m:=Match_State{world=Pud{units=entities[:]},motions=motions[:],alive=alive[:],selected_flags=selected[:],assets=Unit_Assets{rules=rules[:]},render_order=draw_order[:],render_order_count=5}
 event:sdl.Event;event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT;event.button.x=HUD_WIDTH+40;event.button.y=40
 testing.expect(t,online_selection_event(&m,event,0,0,32,false))
 event.motion.type=.MOUSE_MOTION;event.motion.x=HUD_WIDTH+200;event.motion.y=150
 _=online_selection_event(&m,event,0,0,32,false)
 event.button.type=.MOUSE_BUTTON_UP;event.button.button=sdl.BUTTON_LEFT;event.button.x=HUD_WIDTH+200;event.button.y=150
 _=online_selection_event(&m,event,0,0,32,false)
 testing.expect(t,selected==([5]bool{true,true,false,false,false}),"Box selects owned mobile units and excludes enemy/building/dead entities")
 event.button.type=.MOUSE_BUTTON_DOWN;event.button.x=HUD_WIDTH+80;event.button.y=80
 _=online_selection_event(&m,event,0,0,32,false);online_selection.additive=true
 event.button.type=.MOUSE_BUTTON_UP
 _=online_selection_event(&m,event,0,0,32,false)
 testing.expect(t,selected==([5]bool{false,true,false,false,false}),"Shift click toggles an already selected unit without dropping its group")
}

@(test)
online_selection_groups_respect_owner_liveness_and_fog :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 previous:=online_seat;online_seat=0;defer {online_selection_reset();online_seat=previous}
 online_selection_reset()
 entities:=[4]Placed_Unit{{kind=2,owner=0},{kind=2,owner=0},{kind=3,owner=1},{kind=3,owner=1}}
 motions:=[4]Native_Motion{{x=80,y=80},{x=112,y=80},{x=144,y=80},{x=176,y=80}}
 alive:=[4]bool{true,true,true,true};selected:=[4]bool{true,true,true,true};invisible:[4]int
 fog:=fog_of_war_create(16,16);defer fog_of_war_destroy(&fog)
 m:=Match_State{world=Pud{units=entities[:]},motions=motions[:],alive=alive[:],selected_flags=selected[:],invisibility_ticks=invisible[:],fog=fog}
 testing.expect(t,online_selection_eligible(&m,0,true) && !online_selection_eligible(&m,2,true) && !online_selection_eligible(&m,2,false),"Enemy ownership and fog must filter selection")
 for &visible in m.fog.visible {visible=true}
 testing.expect(t,online_selection_eligible(&m,2,false),"Visible enemy can be inspected")
 invisible[2]=10
 testing.expect(t,!online_selection_eligible(&m,2,false),"Invisible enemy cannot be selected")
 event:sdl.Event;event.key.type=.KEY_DOWN;event.key.scancode=._1;event.key.mod=sdl.KMOD_CTRL
 testing.expect(t,online_selection_group_key(&m,event))
 for &flag in selected {flag=false}
 alive[1]=false;event.key.mod={}
 _=online_selection_group_key(&m,event)
 testing.expect(t,selected[0] && !selected[1] && !selected[2] && !selected[3] && m.selected==0,"Group recall filters dead and foreign units")
 online_seat=8
 testing.expect(t,online_selection_eligible(&m,2,false) && !online_selection_eligible(&m,0,true),"Observer inspection must not grant command ownership")
}

@(test)
online_chat_channel_keyboard :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 previous_seat,previous_open,previous_allies:=online_seat,online_chat_open,online_chat_allies
 defer {online_seat=previous_seat;online_chat_open=previous_open;online_chat_allies=previous_allies}
 online_seat=0;online_chat_open=true;online_chat_allies=false
 m:Match_State;zoom:=f32(24);cam_x,cam_y:=f32(0),f32(0);choice,page:=0,0;build:=false;spell:Spell_Target_Mode;order:Hud_Order_Target
 event:sdl.Event;event.key.type=.KEY_DOWN;event.key.scancode=.TAB
 _=online_match_input(&m,event,&cam_x,&cam_y,&zoom,&choice,&build,&page,&spell,&order)
 testing.expect(t,online_chat_allies,"Tab switches player chat to Allies")
 online_seat=8;online_chat_allies=false
 _=online_match_input(&m,event,&cam_x,&cam_y,&zoom,&choice,&build,&page,&spell,&order)
 testing.expect(t,!online_chat_allies,"Observers cannot select Allies")
 event.key.scancode=.ESCAPE
 _=online_match_input(&m,event,&cam_x,&cam_y,&zoom,&choice,&build,&page,&spell,&order)
 testing.expect(t,!online_chat_open,"Escape closes chat")
}
