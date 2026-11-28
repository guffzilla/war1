package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import "core:strings"
import "core:crypto/sha2"
import w "../../games/warcraft2"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"
import img "vendor:sdl3/image"

main :: proc() {
 if len(os.args)!=4 {fmt.eprintln("trace-json runtime-dir data-dir");os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct{source_sha256,unitdata_sha256:string,cases:[]struct{kind,owner:int,ready:bool,used,capacity:int}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=880 {os.exit(1)}
 if os.change_directory(os.args[2])!=nil {os.exit(1)}
 data,read_error:=os.read_entire_file(fmt.tprintf("%s/Rez/unitdata.dat",os.args[3]),context.temp_allocator);if read_error!=nil {os.exit(1)}
 hash:sha2.Context_256;sha2.init_256(&hash);sha2.update(&hash,data);digest:[32]u8;sha2.final(&hash,digest[:])
 hex:[64]u8;alphabet:=string("0123456789abcdef");for byte,i in digest {hex[i*2]=alphabet[byte>>4];hex[i*2+1]=alphabet[byte&15]}
 if string(hex[:])!=trace.unitdata_sha256 {fmt.eprintln("Installed unit data identity differs");os.exit(1)}
 assets,loaded:=w.load_unit_assets(nil,0,os.args[3]);if !loaded {os.exit(1)};defer w.destroy_unit_assets(&assets)
 for test in trace.cases {
  actual:=w.hud_food_contribution(&assets,u8(test.kind),test.ready)
  if actual.used!=test.used || actual.capacity!=test.capacity {fmt.eprintln("Original food accounting differs",test,actual);os.exit(1)}
 }
 fmt.printf("PASS %d original food contribution cases, all kinds/owners and ready/unfinished states\n",len(trace.cases))
 if !sdl.Init({.VIDEO}) {os.exit(1)};defer sdl.Quit()
 if !ttf.Init() {os.exit(1)};defer ttf.Quit()
 window:=sdl.CreateWindow("Warcraft II resource strip",1280,264,{.HIDDEN});if window==nil {os.exit(1)};defer sdl.DestroyWindow(window)
 renderer:=sdl.CreateRenderer(window,nil);if renderer==nil {os.exit(1)};defer sdl.DestroyRenderer(renderer)
 hud:w.Game_Hud;defer w.game_hud_destroy(&hud)
 hud.widgets[0]=w.frontend_load_sprite_atlas(renderer,os.args[3],"Classic_HUD_Widgets")
 hud.widgets[1]=w.frontend_load_sprite_atlas(renderer,os.args[3],"Modern_HUD_Widgets")
 font,_:=strings.clone_to_cstring(fmt.tprintf("%s/Font/BLQ55.ttf",os.args[3]),context.temp_allocator);hud.resource_font=ttf.OpenFont(font,18)
 if hud.resource_font==nil || !w.read_json(fmt.tprintf("%s/Strings/enUS.json",os.args[3]),&hud.locale) {os.exit(1)}
 for atlas in hud.widgets {for key in ([]string{"icons_0","icons_1","icons_2","icons_4"}) {if _,found:=atlas.frames[key];!found || atlas.texture==nil {fmt.eprintln("Missing installed resource sprite",key);os.exit(1)}}}
 _=sdl.SetRenderDrawColor(renderer,38,50,41,255);_=sdl.RenderClear(renderer)
 world:w.Pud
 for i in 0..<6 {
  hud.preferences.resource_alignment=i%3
  world.player_resources[0]={gold=8800,lumber=4200,oil=5000}
  food:=w.Hud_Food_Count{used=12,capacity=17}
  if i%3==1 {world.player_resources[0]={gold=999999,lumber=1000000,oil=0};food={used=201,capacity=200}}
  if i%3==2 {world.player_resources[0]={gold=0,lumber=1,oil=999999};food={used=1,capacity=0}}
  viewport:=sdl.Rect{0,i32(i*44),1280,44};_=sdl.SetRenderViewport(renderer,&viewport)
  w.hud_resource_strip_draw(renderer,&hud,&world,0,i<3,food)
 }
 _=sdl.SetRenderViewport(renderer,nil)
 surface:=sdl.RenderReadPixels(renderer,nil);if surface==nil {os.exit(1)};defer sdl.DestroySurface(surface)
 if !img.SavePNG(surface,"analysis/hud-resource-strip.png") {os.exit(1)}
 fmt.println("PASS installed HD/Classic gold, lumber, oil, food icons; three alignments, TONS and over-capacity renders")
}
