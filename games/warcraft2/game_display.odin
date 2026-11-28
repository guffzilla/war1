package warcraft2

import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"

game_menu_read_displays :: proc(menu:^Game_Menu,window:^sdl.Window) {
 for name in menu.display_names {delete(name)}
 menu.display_names={};menu.display_count=0;menu.current_display=0
 count:i32;displays:=sdl.GetDisplays(&count);if displays==nil {return};defer sdl.free(rawptr(displays))
 menu.display_count=min(int(count),len(menu.display_names))
 current:=sdl.GetDisplayForWindow(window)
 for i in 0..<menu.display_count {
  if displays[i]==current {menu.current_display=i}
  name:=sdl.GetDisplayName(displays[i]);text:=string(name) if name!=nil else "Display"
  menu.display_names[i]=strings.clone(fmt.tprintf("%d: %s",i+1,text))
 }
}
game_menu_display_index :: proc(menu:^Game_Menu) -> int {return clamp(menu.draft.display_screen if menu.draft.display_screen>=0 else menu.current_display,0,max(0,menu.display_count-1))}
game_menu_display_label :: proc(menu:^Game_Menu,index:int) -> string {
 if index<0 || index>=menu.display_count {return "Current Display"}
 return menu.display_names[index]
}
game_menu_display_popup :: proc(menu:^Game_Menu) -> sdl.FRect {
 r:=game_menu_row(menu,1);view:=game_menu_content_rect();height:=f32(min(7,menu.display_count))*28
 return {r.x,clamp(r.y+60,view.y,view.y+view.h-height),412,height}
}

// Keep the current window placement until a monitor is explicitly selected.
// Display IDs are enumerated afresh because SDL IDs are not persistent settings.
game_settings_apply_window :: proc(window:^sdl.Window,settings:^Game_Settings,previous:Game_Settings,startup:bool=false) -> bool {
 if window==nil {return false}
 success:=true
 if settings.display_screen>=0 && (startup || previous.display_screen!=settings.display_screen) {
  count:i32;displays:=sdl.GetDisplays(&count)
  if displays!=nil && settings.display_screen<int(count) {
   display:=displays[settings.display_screen]
   if sdl.GetDisplayForWindow(window)!=display {
    if .FULLSCREEN in sdl.GetWindowFlags(window) {success=sdl.SetWindowFullscreen(window,false)}
    if success {position:=sdl.WINDOWPOS_CENTERED_DISPLAY(i32(display));success=sdl.SetWindowPosition(window,position,position)}
   }
  } else {settings.display_screen=-1;success=false}
  if displays!=nil {sdl.free(rawptr(displays))}
 }
 if settings.fullscreen!=(.FULLSCREEN in sdl.GetWindowFlags(window)) {
  if !sdl.SetWindowFullscreen(window,settings.fullscreen) {settings.fullscreen=.FULLSCREEN in sdl.GetWindowFlags(window);success=false}
 }
 return success
}
