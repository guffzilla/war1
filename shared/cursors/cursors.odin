package cursors

import "core:os"
import "core:strings"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"

CAPACITY :: 32
Point :: struct {x,y:i32}
Bank :: struct {
 sources:[2][CAPACITY]^sdl.Surface,
 hotspots:[2][CAPACITY]Point,
 cursors:[CAPACITY]^sdl.Cursor,
 window:^sdl.Window,
 height:i32,
 classic:bool,
 native_percent:int,
 active:int,
}

Load_HD :: proc(b:^Bank,index:int,path:string,hotspot:Point) -> bool {
 if index<0 || index>=CAPACITY {return false}
 filename,_:=strings.clone_to_cstring(path,context.temp_allocator)
 surface:=img.Load(filename)
 if surface==nil {return false}
 b.sources[0][index]=surface;b.hotspots[0][index]=hotspot
 return true
}

// Warcraft's .cur is its own indexed bitmap: four little-endian words
// (hotspot x/y, width/height), followed by width*height palette indices.
// It is not a Windows CUR/ICO file. Decode without trusting dimensions.
Indexed_Surface :: proc(bytes,palette:[]u8) -> (^sdl.Surface,Point) {
 if len(bytes)<8 || len(palette)!=1024 {return nil,{}}
 values:[4]int
 for i in 0..<4 {values[i]=int(bytes[i*2]) | int(bytes[i*2+1])<<8}
 hx,hy,w,h:=values[0],values[1],values[2],values[3]
 if w<1 || h<1 || w>128 || h>128 || hx>=w || hy>=h || len(bytes)!=8+w*h {return nil,{}}
 surface:=sdl.CreateSurface(i32(w),i32(h),.RGBA32)
 if surface==nil {return nil,{}}
 pixels:=cast([^]u8)surface.pixels
 for y in 0..<h {for x in 0..<w {
  index:=int(bytes[8+y*w+x]);at:=y*int(surface.pitch)+x*4
  for channel in 0..<3 {pixels[at+channel]=palette[index*4+channel]}
  pixels[at+3]=0 if index==0 else 255
 }}
 return surface,{i32(hx),i32(hy)}
}
Load_Indexed :: proc(b:^Bank,index:int,path:string,palette:[]u8) -> bool {
 if index<0 || index>=CAPACITY {return false}
 bytes,err:=os.read_entire_file(path,context.temp_allocator);if err!=nil {return false}
 surface,hotspot:=Indexed_Surface(bytes,palette)
 if surface==nil {return false}
 b.sources[1][index]=surface;b.hotspots[1][index]=hotspot
 return true
}

Native_Dimensions :: proc(width,height:i32,point:Point,percent:int) -> (w,h:i32,hotspot:Point) {
 scale:=f32(clamp(percent,15,100))/100
 w,h=max(i32(1),i32(f32(width)*scale)),max(i32(1),i32(f32(height)*scale))
 hotspot={w/2,h/2} if point.x==0 && point.y==0 else Point{i32(f32(point.x)*scale),i32(f32(point.y)*scale)}
 hotspot.x=clamp(hotspot.x,0,w-1);hotspot.y=clamp(hotspot.y,0,h-1)
 return
}
Rebuild :: proc(b:^Bank,window:^sdl.Window,classic:bool,native_percent:int=0) {
 width,height:i32
 if !sdl.GetWindowSizeInPixels(window,&width,&height) {return}
 if b.window==window && b.height==height && b.classic==classic && b.native_percent==native_percent {return}
 b.window=window;b.height=height;b.classic=classic;b.native_percent=native_percent
 previous:=b.active
 _=sdl.SetCursor(sdl.GetDefaultCursor())
 for &cursor in b.cursors {if cursor!=nil {sdl.DestroyCursor(cursor)};cursor=nil}
 for index in 0..<CAPACITY {
  bank:=1 if classic else 0
  if native_percent>0 {bank=0} // Original W2 hardware cursor overrides the indexed cursor in both graphics modes.
  if b.sources[bank][index]==nil {bank=1-bank}
  surface:=b.sources[bank][index];if surface==nil {continue}
  base:=f32(32) if bank==1 else 160
  scale:=f32(max(height,1))/800*32/base
  w,h:=max(i32(1),i32(f32(surface.w)*scale)),max(i32(1),i32(f32(surface.h)*scale))
  point:=b.hotspots[bank][index]
  hot:=Point{clamp(i32(f32(point.x)*scale),0,w-1),clamp(i32(f32(point.y)*scale),0,h-1)}
  if native_percent>0 {
   if bank==0 {w,h,hot=Native_Dimensions(surface.w,surface.h,point,native_percent)}
   else { // The old indexed-only arrow has no PNG counterpart.
    scale=f32(clamp(native_percent,15,100))/20
    w,h=max(i32(1),i32(f32(surface.w)*scale)),max(i32(1),i32(f32(surface.h)*scale))
    hot={clamp(i32(f32(point.x)*scale),0,w-1),clamp(i32(f32(point.y)*scale),0,h-1)}
   }
  }
  // Original W2 004b7510 -> 0066e300 -> SDL_UpperBlitScaled uses mode 0.
  scaled:=sdl.ScaleSurface(surface,w,h,.NEAREST if bank==1 || native_percent>0 else .LINEAR)
  if scaled==nil {continue}
  b.cursors[index]=sdl.CreateColorCursor(scaled,hot.x,hot.y)
  sdl.DestroySurface(scaled)
 }
 b.active=-1
 Set(b,max(previous,0))
}
Set :: proc(b:^Bank,requested:int) {
 index:=clamp(requested,0,CAPACITY-1)
 if b.active==index {return}
 cursor:=b.cursors[index];if cursor==nil {cursor=b.cursors[0]}
 if cursor==nil {cursor=sdl.GetDefaultCursor()}
 _=sdl.SetCursor(cursor);_=sdl.ShowCursor();b.active=index
}
Destroy :: proc(b:^Bank) {
 _=sdl.SetCursor(sdl.GetDefaultCursor());_=sdl.ShowCursor()
 for cursor in b.cursors {if cursor!=nil {sdl.DestroyCursor(cursor)}}
 for bank in b.sources {for surface in bank {if surface!=nil {sdl.DestroySurface(surface)}}}
 b^={}
}

// Clockwise native edge indices: N, NE, E, SE, S, SW, W, NW.
// Coordinates outside the client canvas must never produce edge scrolling.
Edge :: proc(x,y,left,top,right,bottom:f32,margin:f32=8) -> int {
 if x<left || y<top || x>=right || y>=bottom {return -1}
 west,east:=x<left+margin,x>=right-margin
 north,south:=y<top+margin,y>=bottom-margin
 if north {return 7 if west else 1 if east else 0}
 if south {return 5 if west else 3 if east else 4}
 if west {return 6};if east {return 2}
 return -1
}
