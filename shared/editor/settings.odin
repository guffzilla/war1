package editor

import "core:fmt"
import "core:mem"
import maps "../maps"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

Settings_Page :: struct {
 title,help,footer,reset_label: string,
 items: []Kind,
 properties: []Property,
 value: proc(rawptr,^maps.Document,int,int) -> int,
 change: proc(rawptr,^maps.Document,int,int,int) -> string,
 reset: proc(rawptr,^maps.Document),
}

Settings_State :: struct {
 upgrades,availability: []u8,
 w1_present: bool,
 w1_allowed: u32,
 w1_upgrades: [10][8]u8,
}
copy_bytes :: proc(src: []u8) -> []u8 {out:=make([]u8,len(src));copy(out,src);return out}
capture_settings :: proc(d: ^maps.Document) -> Settings_State {
 return {copy_bytes(maps.Native_Section(d,"UGRD")),copy_bytes(maps.Native_Section(d,"ALOW")),d.warcraft1.present,d.warcraft1.allowed,d.warcraft1.upgrades}
}
free_settings :: proc(s: ^Settings_State) {delete(s.upgrades);delete(s.availability);s^={}}
restore_settings :: proc(d: ^maps.Document,s: Settings_State) {
 if d.game_id=="warcraft2" {maps.Set_Native_Section(d,"UGRD",s.upgrades);maps.Set_Native_Section(d,"ALOW",s.availability)}
 else {d.warcraft1.present=s.w1_present;d.warcraft1.allowed=s.w1_allowed;d.warcraft1.upgrades=s.w1_upgrades}
}
same_settings :: proc(a,z: Settings_State) -> bool {return string(a.upgrades)==string(z.upgrades) && string(a.availability)==string(z.availability) && a.w1_present==z.w1_present && a.w1_allowed==z.w1_allowed && a.w1_upgrades==z.w1_upgrades}

choose_settings :: proc(r: ^sdl.Renderer,font: ^ttf.Font,b: Backend,owner: int) -> int {
 scratch: mem.Dynamic_Arena;mem.dynamic_arena_init(&scratch);defer mem.dynamic_arena_destroy(&scratch)
 old_temp:=context.temp_allocator;context.temp_allocator=mem.dynamic_arena_allocator(&scratch);defer {context.temp_allocator=old_temp}
 for {
  event: sdl.Event
  for sdl.PollEvent(&event) {
   _=sdl.ConvertEventToRenderCoordinates(r,&event)
   if event.type==.QUIT || event.type==.WINDOW_CLOSE_REQUESTED {_=sdl.PushEvent(&event);return -1}
   if event.type==.KEY_DOWN && event.key.scancode==.ESCAPE {return -1}
   if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
    for _,i in b.settings {if inside({360,210+f32(i)*65,560,48},event.button.x,event.button.y) {return i}}
    if inside({490,650,300,38},event.button.x,event.button.y) {return -1}
   }
  }
  fill(r,{0,0,1280,800},{12,19,29});text(r,font,360,110,"Technology and Scenario Settings")
  text(r,font,360,155,fmt.tprintf("Selected player: %d. Some permissions are shared by paired unit types.",owner+1))
  for page,i in b.settings {button(r,font,{360,210+f32(i)*65,560,48},page.title)}
  button(r,font,{490,650,300,38},"Back (Escape)")
  _=sdl.RenderPresent(r);sdl.Delay(16);free_all(context.temp_allocator)
 }
}
