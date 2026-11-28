package warcraft2

import "core:fmt"
import "core:os"
import sdl "vendor:sdl3"

verify_game_menu_controls :: proc() -> bool {
    menu:Game_Menu;game_menu_open(&menu,game_settings_defaults())
    menu.saves.directory="analysis/game-menu-save-check"
    defer {save_browser_destroy(&menu.saves);_=os.remove("analysis/game-menu-save-check")}
    event:sdl.Event;event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT
    // Original top row opens Save/Load pages, rather than immediately saving.
    r:=game_menu_button(0);event.button.x,event.button.y=r.x+r.w/2,r.y+r.h/2
    action,speed:=game_menu_event(&menu,event,0)
    if action!=.NAVIGATE || menu.page!=.SAVE {return false}
    event={};event.key.type=.KEY_DOWN;event.key.scancode=.RETURN
    action,_=game_menu_event(&menu,event,0);if action!=.SAVE {return false}
    event.key.scancode=.ESCAPE;_,_=game_menu_event(&menu,event,0)
    if menu.page!=.MAIN {return false}
    // Options -> Speeds has draft settings; Cancel must discard the slider.
    event.key.scancode=.F5;_,_=game_menu_event(&menu,event,0)
    if menu.page!=.OPTIONS {return false}
    event.key.scancode=.F8;_,_=game_menu_event(&menu,event,0)
    if menu.page!=.SPEEDS {return false}
    event={};event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT
    r=game_menu_slider_rect(.SPEEDS,0);event.button.x,event.button.y=r.x+r.w-1,r.y+r.h/2
    _,_=game_menu_event(&menu,event,0)
    if menu.draft.game_speed!=6 || menu.settings.game_speed!=0 {return false}
    r=game_menu_ok_rect(false);event.button.x,event.button.y=r.x+10,r.y+10;_,_=game_menu_event(&menu,event,0)
    if menu.page!=.OPTIONS || menu.draft.game_speed!=0 {return false}
    menu.page=.SPEEDS
    r=game_menu_slider_rect(.SPEEDS,0);event.button.x,event.button.y=r.x+r.w-1,r.y+r.h/2;_,_=game_menu_event(&menu,event,0)
    r=game_menu_ok_rect(true);event.button.x,event.button.y=r.x+10,r.y+10
    action,speed=game_menu_event(&menu,event,0)
    if action!=.SETTINGS || speed!=6 || menu.page!=.OPTIONS {return false}
    // End Scenario confirmations are modal and require an explicit action.
    game_menu_open(&menu,game_settings_defaults());menu.page=.END_SCENARIO
    r=game_menu_end_button(2);event.button.x,event.button.y=r.x+10,r.y+10;_,_=game_menu_event(&menu,event,3)
    if menu.page!=.CONFIRM_QUIT || !menu.confirm_return {return false}
    r=game_menu_button(0);event.button.x,event.button.y=r.x+10,r.y+10
    action,speed=game_menu_event(&menu,event,3);if action!=.NONE || speed!=3 {return false}
    event={};event.key.type=.KEY_DOWN;event.key.scancode=.ESCAPE;_,_=game_menu_event(&menu,event,3)
    if menu.page!=.END_SCENARIO || menu.confirm_return {return false}
    _,_=game_menu_event(&menu,event,3);if menu.page!=.MAIN {return false}
    action,_=game_menu_event(&menu,event,3);if action!=.RESUME {return false}
    event.key.scancode=.F10;event.key.repeat=true;action,_=game_menu_event(&menu,event,3);if action!=.NONE {return false}
    event.key.repeat=false;event.key.scancode=.N;action,_=game_menu_event(&menu,event,3);if action!=.NONE {return false}
    event.key.key=sdl.K_KP_PLUS;_,speed=game_menu_event(&menu,event,6);if speed!=6 {return false}
    event.key.key=sdl.K_MINUS;_,speed=game_menu_event(&menu,event,0);if speed!=0 {return false}
	// Exercise persisted levels and migration without touching the player's settings.
	settings_path := "analysis/game-settings-roundtrip-check.json"
	defer { _ = os.remove(settings_path) }
	for index in 0..<GAME_SPEED_COUNT {
		settings := game_settings_defaults();settings.game_speed=index
		if !game_settings_save(settings_path, settings) || game_settings_load(settings_path) != settings {fmt.eprintln("Speed settings failed roundtrip for level", index+1);return false}
	}
	if !game_settings_save(settings_path, Game_Settings{version=1,game_speed=2}) {return false}
	migrated := game_settings_load(settings_path)
	if migrated.version != GAME_SETTINGS_VERSION || migrated.game_speed != 0 || game_settings_load(settings_path) != migrated {fmt.eprintln("Provisional speed migration did not persist.");return false}
	fmt.println("Campaign menu navigation, draft/Cancel/OK, seven speed levels, modal quit, keyboard shielding and settings migration passed.")
	return true
}
