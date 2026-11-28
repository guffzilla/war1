package warcraft2

import "core:encoding/json"
import "core:fmt"
import "core:os"
import sdl "vendor:sdl3"

Game_Settings :: struct {
	version: int,
	game_speed: int,
	qwerty_hotkeys: bool,
    music_volume, sfx_volume: int,
    unit_speech, unit_acknowledgements, building_sounds: bool,
    classic_music:bool,
    mouse_scroll, key_scroll: int,
    classic_graphics, trap_mouse, hide_objectives, hide_minimap_terrain: bool,
    fullscreen,skip_intro,show_tips,hide_button_hotkeys,healthbars_below,portrait_cropped:bool,
    healthbar_mode,resource_alignment:int,
    display_screen:int, // -1 preserves current placement until explicitly chosen.
    mouse_size:int,
    warcraft1_mouse:bool,
}

GAME_SETTINGS_VERSION :: 4
GAME_SPEED_COUNT :: 7

// Recovered from Warcraft II BNE's speed table at 0083a460. The game advances
// its simulation deadline with one entry per tick, cycling through each row.
GAME_SPEED_TICK_INTERVALS_MS: [7][3]u64 = {
	{60, 60, 60},
	{50, 50, 60},
	{40, 50, 50},
	{40, 40, 40},
	{30, 30, 40},
	{20, 30, 30},
	{20, 20, 20},
}

game_settings_defaults :: proc() -> Game_Settings {
    return {version=GAME_SETTINGS_VERSION,game_speed=0,music_volume=100,sfx_volume=100,unit_speech=true,unit_acknowledgements=true,building_sounds=true,mouse_scroll=3,key_scroll=3,healthbar_mode=2,resource_alignment=1,show_tips=true,display_screen=-1,mouse_size=30}
}

// Warcraft II settings stay in its runtime directory when linked into Arena.
game_settings_path :: proc() -> string {return "war2arena-settings.json"}

game_settings_load :: proc(path: string) -> Game_Settings {
	settings := game_settings_defaults()
	bytes, err := os.read_entire_file(path, context.allocator)
	if err != nil { return settings }
	defer delete(bytes)
	if json.unmarshal(bytes, &settings) != nil {
		fmt.eprintln("Ignoring invalid game settings file:", path)
		return game_settings_defaults()
	}
	if settings.version == 1 {
		// Version 1 stored guessed 1x/1.5x/2x rates, not native Warcraft II levels.
		settings = game_settings_defaults()
		fmt.println("Reset provisional game speed to Warcraft II's native default.")
		_ = game_settings_save(path, settings)
		return settings
	}
	if settings.version == 2 || settings.version == 3 {
        previous_speed,previous_grid:=settings.game_speed,settings.qwerty_hotkeys
        settings=game_settings_defaults();settings.game_speed=previous_speed;settings.qwerty_hotkeys=previous_grid
		settings.version=GAME_SETTINGS_VERSION
		_ = game_settings_save(path,settings)
	}
	if settings.version != GAME_SETTINGS_VERSION || settings.game_speed < 0 || settings.game_speed >= GAME_SPEED_COUNT {
		fmt.eprintln("Ignoring invalid game settings file:", path)
		return game_settings_defaults()
	}
	settings.music_volume=clamp(settings.music_volume,0,100);settings.sfx_volume=clamp(settings.sfx_volume,0,100)
    settings.healthbar_mode=clamp(settings.healthbar_mode,0,2);settings.resource_alignment=clamp(settings.resource_alignment,0,2)
    settings.mouse_scroll=clamp(settings.mouse_scroll,0,6);settings.key_scroll=clamp(settings.key_scroll,0,6)
    settings.display_screen=clamp(settings.display_screen,-1,15)
    settings.mouse_size=clamp(settings.mouse_size,15,100)
    return settings
}

game_settings_save :: proc(path: string, settings: Game_Settings) -> bool {
	bytes, err := json.marshal(settings)
	if err != nil {
		fmt.eprintln("Could not serialize game settings:", err)
		return false
	}
	defer delete(bytes)
	if write_err := os.write_entire_file(path, bytes); write_err != nil {
		fmt.eprintln("Could not save game settings:", write_err)
		return false
	}
	return true
}

game_speed_name :: proc(speed: int) -> string {
	index := clamp(speed, 0, GAME_SPEED_COUNT-1)
	return fmt.tprintf("%d / %d", index+1, GAME_SPEED_COUNT)
}

game_speed_key_delta :: proc(key: sdl.Keycode) -> int {
	if key == sdl.K_PLUS || key == sdl.K_EQUALS || key == sdl.K_KP_PLUS { return 1 }
	if key == sdl.K_MINUS || key == sdl.K_UNDERSCORE || key == sdl.K_KP_MINUS { return -1 }
	return 0
}

game_speed_interval_ms :: proc(speed, phase: int) -> u64 {
	index := clamp(speed, 0, GAME_SPEED_COUNT-1)
	return GAME_SPEED_TICK_INTERVALS_MS[index][phase%3]
}

game_speed_step :: proc(speed, direction: int) -> int {
	return clamp(speed+direction, 0, GAME_SPEED_COUNT-1)
}

// Keep the original three-update chunks, but do not require a rendered frame
// between overdue chunks. Bound skipped presentations so input stays usable
// even if the simulation itself cannot keep up with the selected speed.
game_speed_needs_catchup :: proc(now,last_tick,interval:u64,updates,skipped:int) -> bool {
 return updates>0 && skipped<8 && interval>0 && now>=last_tick && now-last_tick>=interval
}

game_speed_cycle :: proc(speed: int) -> int {
	return (clamp(speed, 0, GAME_SPEED_COUNT-1)+1)%GAME_SPEED_COUNT
}
