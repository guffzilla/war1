package main
import "core:os"
import "core:fmt"
import w1 "../../games/warcraft1"
import sdl "vendor:sdl3"
main :: proc() {
 if len(os.args)!=2 {fmt.eprintln("cursor_assets W1_DATA");os.exit(2)}
 if !sdl.Init({.VIDEO}) {os.exit(1)};defer sdl.Quit()
 window:=sdl.CreateWindow("Cursor asset verification",1280,800,{.HIDDEN});if window==nil {os.exit(1)};defer sdl.DestroyWindow(window)
 w1.DATA_DIR=os.args[1];w1.game_window=window;w1.mouse_size=100
 w1.init_native_cursor()
 for index in 0..<16 {
  if w1.native_cursor_surfaces[index]==nil || w1.native_cursors[index]==nil {fmt.eprintln("W1 cursor missing",index,sdl.GetError());os.exit(1)}
  w1.set_native_cursor(index)
  if sdl.GetCursor()!=w1.native_cursors[index] {os.exit(1)}
 }
 w1.destroy_native_cursor()
 if sdl.GetCursor()!=sdl.GetDefaultCursor() {os.exit(1)}
 fmt.println("W1: 16 installed cursor states verified")
}
