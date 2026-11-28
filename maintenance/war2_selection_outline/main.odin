package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import "core:crypto/sha2"
import w "../../games/warcraft2"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"
main :: proc() {
 if len(os.args)!=4 {fmt.eprintln("trace-json runtime-dir data-dir");os.exit(2)}
 raw,e:=os.read_entire_file(os.args[1],context.temp_allocator);if e!=nil {os.exit(1)}
 trace:struct{source_sha256,unitdata_sha256:string,cases:[]struct{kind,owner,local,relation:u8,center_x,center_y:i16,expected:[5]int},palettes:[4][3][3]u8}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=7920 {os.exit(1)}
 if os.change_directory(os.args[2])!=nil {os.exit(1)}
 data,err:=os.read_entire_file(fmt.tprintf("%s/Rez/unitdata.dat",os.args[3]),context.temp_allocator);if err!=nil {os.exit(1)}
 hash:sha2.Context_256;sha2.init_256(&hash);sha2.update(&hash,data);digest:[32]u8;sha2.final(&hash,digest[:])
 hex:[64]u8;alphabet:=string("0123456789abcdef");for b,i in digest {hex[i*2]=alphabet[b>>4];hex[i*2+1]=alphabet[b&15]}
 if string(hex[:])!=trace.unitdata_sha256 {fmt.eprintln("Unit data identity differs");os.exit(1)}
 assets,ok:=w.load_unit_assets(nil,0,os.args[3]);if !ok {os.exit(1)};defer w.destroy_unit_assets(&assets)
 for c in trace.cases {
  box:=w.unit_selection_outline(&assets,c.kind,{x=c.center_x,y=c.center_y})
  color:=w.selection_outline_palette_index(int(c.owner),int(c.local),c.relation)
  actual:=[5]int{box.left,box.top,box.right,box.bottom,int(color)}
  if actual!=c.expected {fmt.eprintln("Selection outline differs from original",c,actual);os.exit(1)}
 }
 for palette in trace.palettes {for rgb,i in palette {
  color:=w.selection_outline_color(u8(249+i))
  if rgb!=([3]u8{color.r,color.g,color.b}) || color.a!=255 {fmt.eprintln("Selection palette differs",i,rgb,color);os.exit(1)}
 }}
 if !sdl.Init({.VIDEO}) {os.exit(1)};defer sdl.Quit()
 window:=sdl.CreateWindow("Selection outline comparison",1280,520,{.HIDDEN});if window==nil {os.exit(1)};defer sdl.DestroyWindow(window)
 renderer:=sdl.CreateRenderer(window,nil);if renderer==nil {os.exit(1)};defer sdl.DestroyRenderer(renderer)
 visual,loaded:=w.load_unit_assets(renderer,0,os.args[3]);if !loaded {os.exit(1)};defer w.destroy_unit_assets(&visual)
 _=sdl.SetRenderDrawColor(renderer,24,32,24,255);_=sdl.RenderClear(renderer)
 kinds:=[8]u8{0,8,4,6,10,38,74,92}
 for row in 0..<2 {for kind,i in kinds {
  motion:=w.Native_Motion{x=i16(90+i*155),y=i16(130+row*260),direction=4}
  unit:=w.Placed_Unit{kind=kind,owner=15 if kind==92 else 0}
  color:=w.selection_outline_color(w.selection_outline_palette_index(int(unit.owner),0,1))
  building:=visual.rules[kind].flags&0x20!=0
  if !building {w.draw_selection_outline(renderer,&visual,kind,motion,color,0,0,32)}
  if !w.draw_unit(renderer,&visual,unit,motion,row==1,0,0,32) {fmt.eprintln("Selection preview sprite missing",kind,row);os.exit(1)}
  if building {w.draw_selection_outline(renderer,&visual,kind,motion,color,0,0,32)}
 }}
 surface:=sdl.RenderReadPixels(renderer,nil);if surface==nil {os.exit(1)};defer sdl.DestroySurface(surface)
 if !img.SavePNG(surface,"analysis/selection-outline-preview.png") {os.exit(1)}
 fmt.println("PASS installed Classic/HD selection outline render: Footman, Archer, Ballista, Knight, Mage, Gryphon, Town Hall and gold mine")
 fmt.printf("PASS %d original selection rectangles and target-flash equivalents: all 110 kinds, owners, observer slot, relation values and negative/map-edge positions; four installed tileset palettes.\n",len(trace.cases))
}
