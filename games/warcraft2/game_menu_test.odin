package warcraft2

import "core:testing"
import "core:os"
import sdl "vendor:sdl3"

@(test)
campaign_menu_navigation_cancel_and_confirmations :: proc(t:^testing.T) {
    testing.expect(t,verify_game_menu_controls())
}

@(test)
campaign_gameplay_dropdown_and_scrolling_preserve_draft_until_ok :: proc(t:^testing.T) {
    menu:Game_Menu;game_menu_open(&menu,game_settings_defaults());menu.page=.GAMEPLAY
    event:sdl.Event;event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT
    row:=game_menu_row(&menu,0);event.button.x,event.button.y=row.x+50,row.y+40
    _,_=game_menu_event(&menu,event,0)
    testing.expect(t,menu.dropdown)
    event.button.y=row.y+70;_,_=game_menu_event(&menu,event,0)
    testing.expect(t,!menu.dropdown && menu.draft.healthbar_mode==0 && menu.settings.healthbar_mode==2)
    event={};event.wheel.type=.MOUSE_WHEEL;event.wheel.y=-20;_,_=game_menu_event(&menu,event,0)
    testing.expect(t,menu.scroll==game_menu_scroll_limit(&menu))
    event={};event.key.type=.KEY_DOWN;event.key.scancode=.ESCAPE;_,_=game_menu_event(&menu,event,0)
    testing.expect(t,menu.page==.OPTIONS && menu.settings.healthbar_mode==2 && menu.draft.healthbar_mode==2 && menu.scroll==0)
}

@(test)
online_menu_cannot_save_load_restart_or_change_host_speed :: proc(t:^testing.T) {
    menu:Game_Menu;game_menu_open(&menu,game_settings_defaults());menu.online=true
    event:sdl.Event;event.key.type=.KEY_DOWN;event.key.scancode=.F11
    action,_:=game_menu_event(&menu,event,0)
    testing.expect(t,action==.NONE && menu.page==.MAIN)
    event.key.scancode=.F12;action,_=game_menu_event(&menu,event,0)
    testing.expect(t,action==.NONE && menu.page==.MAIN)
    menu.page=.SPEEDS;event={};event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT
    slider:=game_menu_slider_rect(.SPEEDS,0);event.button.x,event.button.y=slider.x+slider.w-1,slider.y+10
    _,_=game_menu_event(&menu,event,0)
    testing.expect(t,menu.draft.game_speed==0 && menu.slider==0)
    menu.page=.END_SCENARIO;button:=game_menu_rect(16,40,224,28);event.button.x,event.button.y=button.x+10,button.y+10
    action,_=game_menu_event(&menu,event,0)
    testing.expect(t,action==.NAVIGATE && menu.page==.CONFIRM_LOBBY)
}

@(test)
campaign_preferences_migrate_existing_speed_and_grid_without_muting_audio :: proc(t:^testing.T) {
    path:="analysis/campaign-menu-settings-test.json";defer {_=os.remove(path)}
    old:=Game_Settings{version=3,game_speed=6,qwerty_hotkeys=true}
    testing.expect(t,game_settings_save(path,old))
    settings:=game_settings_load(path)
    testing.expect(t,settings.version==4 && settings.game_speed==6 && settings.qwerty_hotkeys)
    testing.expect(t,settings.music_volume==100 && settings.sfx_volume==100 && settings.unit_speech && settings.unit_acknowledgements && settings.building_sounds)
    settings.music_volume=-30;settings.sfx_volume=500;settings.healthbar_mode=99;settings.mouse_scroll=-10;settings.key_scroll=100
    testing.expect(t,game_settings_save(path,settings))
    settings=game_settings_load(path)
    testing.expect(t,settings.music_volume==0 && settings.sfx_volume==100 && settings.healthbar_mode==2 && settings.mouse_scroll==0 && settings.key_scroll==6)
}

@(test)
campaign_hud_top_strip_matches_menu_pause_and_graphics_entry_points :: proc(t:^testing.T) {
 testing.expect(t,game_hud_top_action(20,16)==.GRAPHICS)
 testing.expect(t,game_hud_top_action(130,16)==.MENU)
 testing.expect(t,game_hud_top_action(260,16)==.PAUSE)
 testing.expect(t,game_hud_top_action(130,775)==.NONE,"The former bottom Menu hitbox must not remain active")
 testing.expect(t,game_hud_top_action(400,16)==.NONE,"The resource strip cannot open a sidebar menu")
}
