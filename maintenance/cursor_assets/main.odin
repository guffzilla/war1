package main
import "core:os"
import "core:fmt"
import w1 "../../games/warcraft1"
import w2 "../../games/warcraft2"
import cursors "../../shared/cursors"
import sdl "vendor:sdl3"
main :: proc() {
 if len(os.args)!=4 {fmt.eprintln("cursor_assets W1_DATA W2_DATA W2_RUNTIME");os.exit(2)}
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
 if os.change_directory(os.args[3])!=nil {os.exit(1)}
 w2.init_game_cursors(window,os.args[2])
 for classic in ([2]bool{false,true}) {
  cursors.Rebuild(&w2.game_cursors,window,classic,w2.game_cursor_size)
  for index in 0..<22 {
   if w2.game_cursors.sources[1][index]==nil || w2.game_cursors.cursors[index]==nil {fmt.eprintln("W2 cursor missing",classic,index,sdl.GetError());os.exit(1)}
   w2.set_game_cursor(index)
   if sdl.GetCursor()!=w2.game_cursors.cursors[index] {os.exit(1)}
  }
 }
 w2.destroy_game_cursors()
 if sdl.GetCursor()!=sdl.GetDefaultCursor() {os.exit(1)}
 fmt.println("W1: 16 installed cursor states; W2: 22 states in HD and Classic; hardware selection and cleanup PASS")
}
