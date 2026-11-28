package maps

import "core:os"
import "core:path/filepath"
import "core:strings"
import sdl "vendor:sdl3"

// User-created maps live outside both the installed game and the executable.
// WCA_MAPS_DIR may point a server or portable installation at a shared root.
Custom_Directory :: proc(game_id: string) -> string {
 if game_id != "warcraft1" && game_id != "warcraft2" { return "" }
 root: string
 if configured, ok := os.lookup_env("WCA_MAPS_DIR", context.temp_allocator); ok && configured != "" {
  root = configured
 } else {
  pref := sdl.GetPrefPath("wcarena", "Warcraft Arena")
  if pref == nil { return "" }
  defer sdl.free(pref)
  root = strings.clone(string(cstring(pref)), context.temp_allocator)
 }
 path, err := filepath.join([]string{root, "Maps", game_id}, context.allocator)
 if err != nil { return "" }
 if os.make_directory_all(path) != nil { delete(path); return "" }
 return path
}
