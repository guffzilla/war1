package warcraft2

import "core:os"
import "core:strings"
import sdl "vendor:sdl3"

// The shared executable owns game selection. Mission -> title transitions
// unwind the current session before starting another, without spawning an exe.
arena_return_menu,arena_skip_intro: bool
arena_last_error: string
arena_host_window: ^sdl.Window
arena_next_map:string
arena_tips_shown:bool
arena_exit_program,arena_open_lobby:bool

arena_queue_map :: proc(path:string) {delete(arena_next_map);arena_next_map=strings.clone(path);arena_return_menu=true}

Run :: proc(host_window: ^sdl.Window=nil,quit_program:^bool=nil) -> string {
 Arena_Reset()
 defer {if quit_program!=nil {quit_program^=arena_exit_program}}
 defer hotkeys_shutdown()
 defer {delete(arena_next_map);arena_next_map=""}
 arena_host_window=host_window
 if !os.is_file("analysis/units/rules.json") || !os.is_directory("analysis/terrain") {
  return "Warcraft II needs its generated runtime assets. Configure its runtime folder in arena.json."
 }
 for {
  arena_return_menu=false
  run_session()
  if arena_exit_program || !arena_return_menu {return arena_last_error}
  arena_skip_intro=true
 }
}
