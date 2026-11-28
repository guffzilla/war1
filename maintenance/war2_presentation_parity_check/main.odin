package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import w "../../games/warcraft2"
import cursors "../../shared/cursors"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"
import ttf "vendor:sdl3/ttf"

Fixture :: struct {
 luma:[3]f32,
 cursors:[]struct {index,percent:int,hotspot:[2]i32,expected:[4]i32},
 camera:[]struct {cam_x,cam_y,x,y:f32,expected:[2]f32},
}
require :: proc(ok:bool,message:string) {if !ok {fmt.eprintln(message,sdl.GetError());os.exit(1)}}
main :: proc() {
 if len(os.args)<4 {fmt.eprintln("war2_presentation_parity_check TRACE_JSON RUNTIME_DIR DATA_DIR");os.exit(2)}
 bytes,err:=os.read_entire_file(os.args[1],context.allocator);require(err==nil,"Cannot read trace");defer delete(bytes)
 fixture:Fixture;require(json.unmarshal(bytes,&fixture,allocator=context.temp_allocator)==nil,"Cannot decode trace")
 require(fixture.luma==[3]f32{0.2126,0.7152,0.0722},"Original pause shader weights differ")
 for c in fixture.cursors {
  width,height,hot:=cursors.Native_Dimensions(160,160,{c.hotspot[0],c.hotspot[1]},c.percent)
  require([4]i32{width,height,hot.x,hot.y}==c.expected,"Original cursor geometry mismatch")
 }
 world:=w.Pud{width=64,height=64}
 for c in fixture.camera {x,y:=c.cam_x,c.cam_y;require(w.game_warcraft1_mouse_pan(&world,c.x,c.y,32,&x,&y) && [2]f32{x,y}==c.expected,"Original WC1-style camera mismatch")}
 runtime,data:=os.args[2],os.args[3];require(os.change_directory(runtime)==nil,"Cannot open runtime")
 require(sdl.Init({.VIDEO}),"SDL init failed");defer sdl.Quit()
 require(ttf.Init(),"Font init failed");defer ttf.Quit()
 window:=sdl.CreateWindow("Pause scene check",1280,800,{.HIDDEN});require(window!=nil,"Window failed");defer sdl.DestroyWindow(window)
 renderer:=sdl.CreateRenderer(window,nil);require(renderer!=nil,"Renderer failed");defer sdl.DestroyRenderer(renderer)
 _=sdl.SetRenderLogicalPresentation(renderer,1280,800,.LETTERBOX);_=sdl.SetRenderDrawBlendMode(renderer,sdl.BLENDMODE_BLEND)
 scene:w.Pause_Scene;defer w.pause_scene_destroy(&scene)
 require(w.pause_scene_begin(renderer,&scene),"Scene target failed")
 _=sdl.SetRenderDrawColor(renderer,200,40,80,255);_=sdl.RenderClear(renderer)
 require(w.pause_scene_finish(renderer,&scene),"Scene conversion failed")
 for _ in 0..<3 {w.pause_scene_draw(renderer,&scene)}
 require(scene.captures==1,"Idle pause recaptured its scene")
 menu,ok:=w.game_menu_create(renderer,data,true);require(ok,"Menu creation failed");defer w.game_menu_destroy(&menu)
 w.game_menu_open(&menu,w.game_settings_defaults());w.game_menu_draw(renderer,&menu,0,-1,-1)
 raw:=sdl.RenderReadPixels(renderer,nil);require(raw!=nil,"Readback failed");defer sdl.DestroySurface(raw)
 surface:=sdl.ConvertSurface(raw,.RGBA32);require(surface!=nil,"RGBA conversion failed");defer sdl.DestroySurface(surface)
 require(sdl.LockSurface(surface),"Cannot lock scene")
 pixels:=cast([^]u8)surface.pixels
 gray:=w.pause_scene_luma(200,40,80);require(pixels[0]==gray && pixels[1]==gray && pixels[2]==gray,"Scene did not retain the original luma")
 colored:=0
 for y in 180..<600 {for x in 570..<1050 {at:=y*int(surface.pitch)+x*4;if pixels[at]!=pixels[at+1] || pixels[at+1]!=pixels[at+2] {colored+=1}}}
 sdl.UnlockSurface(surface);require(colored>1000,"Pause dialog lost its color")
 name,_:=strings.clone_to_cstring("analysis/pause-layer-check.png",context.temp_allocator);_=img.SavePNG(surface,name)
 // The saved logical scene must remain correctly letterboxed after resize.
 _=sdl.SetWindowSize(window,1280,720);w.pause_scene_draw(renderer,&scene)
 require(scene.captures==1,"Window resizing needlessly recaptured the fixed scene")
 w.init_game_cursors(window,data);defer w.destroy_game_cursors()
 for c in fixture.cursors {require(w.game_cursors.hotspots[0][c.index]==cursors.Point{c.hotspot[0],c.hotspot[1]},"Installed hotspot metadata differs from the native cursor table")}
 for percent in ([3]int{15,30,100}) {for classic in ([2]bool{false,true}) {
  cursors.Rebuild(&w.game_cursors,window,classic,percent)
  for i in 0..<22 {require(w.game_cursors.cursors[i]!=nil,"Hardware cursor missing");if i!=13 {require(w.game_cursors.sources[0][i]!=nil,"Native PNG cursor missing")};w.set_game_cursor(i);require(sdl.GetCursor()==w.game_cursors.cursors[i],"Hardware cursor selection failed")}
 }}
 fmt.printf("PASS %d original cursor cases, %d original WC1-style camera cases, pause luma/color layering/cache and 22 installed cursor states at 15/30/100 percent in both graphics modes\n",len(fixture.cursors),len(fixture.camera))
}
