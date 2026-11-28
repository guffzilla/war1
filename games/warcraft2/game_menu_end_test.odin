package warcraft2

import "core:testing"
import "core:strings"
import sdl "vendor:sdl3"

@(test)
end_scenario_actions_require_confirmation_and_cancel_preserves_session :: proc(t:^testing.T) {
 pages:=[4]Game_Menu_Page{.CONFIRM_RESTART,.CONFIRM_SURRENDER,.CONFIRM_QUIT,.CONFIRM_EXIT}
 actions:=[4]Game_Menu_Action{.RESTART,.SURRENDER,.RETURN_TO_MENU,.EXIT_PROGRAM}
 for page,i in pages {
  menu:Game_Menu;game_menu_open(&menu,game_settings_defaults());menu.page=.END_SCENARIO
  e:sdl.Event;e.button.type=.MOUSE_BUTTON_DOWN;e.button.button=sdl.BUTTON_LEFT
  r:=game_menu_end_button(i);e.button.x,e.button.y=r.x+10,r.y+10
  action,_:=game_menu_event(&menu,e,0);testing.expect(t,action==.NAVIGATE && menu.page==page)
  // A game-menu action behind the confirmation cannot restart or surrender.
  r=game_menu_button(0);e.button.x,e.button.y=r.x+10,r.y+10
  action,_=game_menu_event(&menu,e,0);testing.expect(t,action==.NONE && menu.page==page)
  e={};e.key.type=.KEY_DOWN;e.key.scancode=.ESCAPE;action,_=game_menu_event(&menu,e,0)
  testing.expect(t,action==.NAVIGATE && menu.page==.END_SCENARIO)
  _=game_menu_end_choose(&menu,i);e.key.scancode=.RETURN
  action,_=game_menu_event(&menu,e,0);testing.expect(t,action==actions[i])
 }
}

@(test)
online_end_menu_distinguishes_players_observers_replays_and_completed_matches :: proc(t:^testing.T) {
 menu:Game_Menu;game_menu_open(&menu,game_settings_defaults());menu.online=true;menu.page=.END_SCENARIO
 testing.expect(t,game_menu_end_caption(&menu,0)=="Return to Lobby")
 testing.expect(t,game_menu_end_choose(&menu,0)==.NAVIGATE && menu.page==.CONFIRM_LOBBY)
 testing.expect(t,game_menu_end_confirm_action(&menu)==.RETURN_TO_LOBBY)
 lines,_:=game_menu_end_confirmation_text(&menu);testing.expect(t,strings.contains(lines[2],"surrenders"))
 menu.page=.END_SCENARIO;_=game_menu_end_choose(&menu,1)
 testing.expect(t,game_menu_end_confirm_action(&menu)==.SURRENDER)
 for mode in 0..<3 {
  menu.observer=mode==0;menu.replay=mode==1;menu.finished=mode==2;menu.page=.END_SCENARIO
  testing.expect(t,!game_menu_end_enabled(&menu,1) && game_menu_end_choose(&menu,1)==.NONE && menu.page==.END_SCENARIO)
  menu.page=.CONFIRM_SURRENDER;testing.expect(t,game_menu_end_confirm_action(&menu)==.NONE,"A stale confirmation must not surrender a replay, observer or completed match")
  menu.page=.CONFIRM_LOBBY;lines,_=game_menu_end_confirmation_text(&menu)
  testing.expect(t,!strings.contains(lines[2],"surrenders") && game_menu_end_confirm_action(&menu)==.RETURN_TO_LOBBY)
 }
}

@(test)
display_dropdown_is_draft_only_and_escape_closes_popup_before_options :: proc(t:^testing.T) {
 menu:Game_Menu;game_menu_open(&menu,game_settings_defaults());menu.page=.PREFERENCES;menu.display_count=2;menu.current_display=0
 e:sdl.Event;e.button.type=.MOUSE_BUTTON_DOWN;e.button.button=sdl.BUTTON_LEFT
 r:=game_menu_row(&menu,1);e.button.x,e.button.y=r.x+10,r.y+40
 _,_=game_menu_event(&menu,e,0);testing.expect(t,menu.dropdown)
 e={};e.key.type=.KEY_DOWN;e.key.scancode=.DOWN;_,_=game_menu_event(&menu,e,0)
 testing.expect(t,menu.draft.display_screen==1 && menu.settings.display_screen==-1)
 e.key.scancode=.ESCAPE;_,_=game_menu_event(&menu,e,0)
 testing.expect(t,!menu.dropdown && menu.page==.PREFERENCES)
 _,_=game_menu_event(&menu,e,0)
 testing.expect(t,menu.page==.OPTIONS && menu.settings.display_screen==-1 && menu.draft.display_screen==-1)
}

@(test)
last_preference_and_gameplay_controls_are_fully_visible_at_scroll_end :: proc(t:^testing.T) {
 for page in ([2]Game_Menu_Page{.PREFERENCES,.GAMEPLAY}) {
  menu:=Game_Menu{page=page};menu.scroll=game_menu_scroll_limit(&menu)
  r:=game_menu_row(&menu,8 if page==.PREFERENCES else 6);c:=game_menu_content_rect()
  testing.expect(t,r.y>=c.y && r.y+32<=c.y+c.h)
 }
}
