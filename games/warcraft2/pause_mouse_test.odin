package warcraft2

import "core:testing"
import "core:os"
import "core:sync"
import sdl "vendor:sdl3"

@(test)
pause_conversion_uses_original_shader_weights_and_preserves_row_padding :: proc(t:^testing.T) {
 pixels:=[16]u8{255,0,0,0,0,255,0,10,0,0,255,20,19,20,21,22}
 testing.expect(t,pause_scene_pixels(pixels[:],3,1,16))
 testing.expect(t,pixels==[16]u8{54,54,54,255,182,182,182,255,18,18,18,255,19,20,21,22})
 testing.expect(t,!pause_scene_pixels(pixels[:],4,2,16))
 testing.expect(t,pause_scene_luma(255,255,255)==255 && pause_scene_luma(0,0,0)==0)
}

@(test)
paused_scene_cache_tracks_world_changes_without_recapturing_modal_hover :: proc(t:^testing.T) {
 testing.expect(t,pause_scene_required(false,false,true) && pause_scene_required(false,true,false))
 testing.expect(t,!pause_scene_required(true,false,true) && !pause_scene_required(false,false,false))
 scene:Pause_Scene;e:sdl.Event;e.motion.type=.MOUSE_MOTION
 pause_scene_event(&scene,e,true);testing.expect(t,!scene.dirty)
 pause_scene_event(&scene,e,false);testing.expect(t,scene.dirty)
 scene.dirty=false;e={};e.key.type=.KEY_DOWN;pause_scene_event(&scene,e,true);testing.expect(t,scene.dirty)
}

@(test)
mouse_preferences_edit_drafts_and_slider_drag_is_clamped_and_cancelled :: proc(t:^testing.T) {
 menu:Game_Menu;game_menu_open(&menu,game_settings_defaults());menu.page=.PREFERENCES
 e:sdl.Event;e.button.type=.MOUSE_BUTTON_DOWN;e.button.button=sdl.BUTTON_LEFT
 r:=game_menu_row(&menu,2);e.button.x,e.button.y=r.x+300,r.y+40
 _,_=game_menu_event(&menu,e,0);testing.expect(t,menu.draft.warcraft1_mouse && !menu.settings.warcraft1_mouse)
 r=game_menu_row(&menu,3);e.button.x,e.button.y=r.x+400,r.y+45
 _,_=game_menu_event(&menu,e,0);testing.expect(t,menu.mouse_size_drag && menu.draft.mouse_size>=99)
 e={};e.motion.type=.MOUSE_MOTION;e.motion.x=-100;_,_=game_menu_event(&menu,e,0)
 testing.expect(t,menu.draft.mouse_size==15 && menu.settings.mouse_size==30)
 e={};e.key.type=.KEY_DOWN;e.key.scancode=.ESCAPE;_,_=game_menu_event(&menu,e,0)
 testing.expect(t,!menu.mouse_size_drag && menu.page==.OPTIONS && menu.draft==menu.settings)
}

@(test)
warcraft1_mouse_recenter_never_replaces_targeting_cancel_or_default_orders :: proc(t:^testing.T) {
 world:=Pud{width=64,height=64};cx,cy:=f32(10),f32(20)
 e:sdl.Event;e.button.type=.MOUSE_BUTTON_DOWN;e.button.button=sdl.BUTTON_RIGHT;e.button.x,e.button.y=1000,600
 testing.expect(t,!game_warcraft1_mouse_event(false,e,&world,32,&cx,&cy,false) && cx==10 && cy==20)
 testing.expect(t,!game_warcraft1_mouse_event(true,e,&world,32,&cx,&cy,true) && cx==10 && cy==20)
 testing.expect(t,game_warcraft1_mouse_event(true,e,&world,32,&cx,&cy,false) && cx==16 && cy==16)
 e.button.x=10;testing.expect(t,!game_warcraft1_mouse_event(true,e,&world,32,&cx,&cy,false))
}

@(test)
old_settings_keep_native_mouse_defaults_and_explicit_values_are_clamped :: proc(t:^testing.T) {
 path:="analysis/mouse-preferences-check.json";defer {_=os.remove(path)}
 testing.expect(t,os.write_entire_file(path,`{"version":4,"game_speed":5,"qwerty_hotkeys":true}`)==nil)
 settings:=game_settings_load(path)
 testing.expect(t,settings.mouse_size==30 && !settings.warcraft1_mouse && settings.game_speed==5 && settings.qwerty_hotkeys)
 settings.mouse_size=300;settings.warcraft1_mouse=true;testing.expect(t,game_settings_save(path,settings))
 settings=game_settings_load(path);testing.expect(t,settings.mouse_size==100 && settings.warcraft1_mouse)
 settings.mouse_size=-20;testing.expect(t,game_settings_save(path,settings));settings=game_settings_load(path)
 testing.expect(t,settings.mouse_size==15)
}

@(test)
connected_warcraft1_mouse_style_moves_only_camera_without_sending_an_order :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 active,seat,chat,orders,replay:=online_active,online_seat,online_chat_open,online_orders,online_replay
 online_active=true;online_seat=0;online_chat_open=false;online_orders=nil;online_replay={}
 defer {delete(online_orders);online_active=active;online_seat=seat;online_chat_open=chat;online_orders=orders;online_replay=replay}
 units:=[1]Placed_Unit{{kind=0,owner=0}};alive:=[1]bool{true};selected:=[1]bool{true};motions:=[1]Native_Motion{{x=320,y=320}};rules:[110]Unit_Rule
 m:=Match_State{world=Pud{width=64,height=64,units=units[:]},assets=Unit_Assets{rules=rules[:]},alive=alive[:],selected_flags=selected[:],motions=motions[:],selected=0}
 cx,cy,zoom:=f32(10),f32(20),f32(32);choice,page:=0,0;placing:=false;spell:Spell_Target_Mode;order:Hud_Order_Target
 e:sdl.Event;e.button.type=.MOUSE_BUTTON_DOWN;e.button.button=sdl.BUTTON_RIGHT;e.button.x,e.button.y=1000,600
 leave:=online_match_input(&m,e,&cx,&cy,&zoom,&choice,&placing,&page,&spell,&order,true)
 testing.expect(t,!leave && len(online_orders)==0 && cx==16 && cy==16 && alive[0])
}
