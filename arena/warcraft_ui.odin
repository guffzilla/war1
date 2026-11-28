package main

import "core:strings"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

// Arena-owned ornament: beveled stone, bronze frames and inset parchment.
// No installed or redistributed game artwork is needed for the shared screens.
warcraft_frame :: proc(r:sdl.FRect,fill:Color={28,26,27},selected:bool=false) {
 box({r.x+3,r.y+4,r.w,r.h},{5,5,8});box(r,fill)
 border(r,{12,10,10});border({r.x+1,r.y+1,r.w-2,r.h-2},{169,140,86} if selected else {105,91,66})
 box({r.x+3,r.y+3,r.w-6,1},{205,175,112} if selected else {137,124,95})
 box({r.x+3,r.y+4,1,r.h-7},{120,104,74});box({r.x+3,r.y+r.h-4,r.w-6,1},{17,15,18})
 box({r.x+r.w-4,r.y+4,1,r.h-8},{13,12,15})
}
warcraft_panel :: proc(r:sdl.FRect) {
 warcraft_frame(r,{20,22,25})
 border({r.x+6,r.y+6,r.w-12,r.h-12},{53,49,42})
 for x in ([2]f32{r.x+9,r.x+r.w-13}) {for y in ([2]f32{r.y+9,r.y+r.h-13}) {
  box({x,y,4,4},{23,20,17});box({x,y,3,2},{157,133,82})
 }}
}
warcraft_backdrop :: proc() {
 box({0,0,1280,800},{13,17,23})
 for row in 0..<20 {for column in 0..<17 {
  x:=f32(column*84-42*(row%2));y:=f32(row*42)
  shade:=u8(23+(row*13+column*7)%9)
  box({x+1,y+1,82,40},{shade,shade+3,shade+7});box({x+3,y+3,78,1},{42,45,49})
  box({x+3,y+39,78,1},{11,14,19})
 }}
 border({22,18,1236,764},{124,103,65});border({26,22,1228,756},{47,43,35})
 box({240,96,800,1},{129,105,65});box({396,99,488,1},{65,57,43})
}
warcraft_text :: proc(value:string,x,y:f32,color:Color=ivory) {label(value,x,y,5,color)}
warcraft_fit :: proc(value:string,r:sdl.FRect,color:Color=ivory,font:int=5,center:bool=false) {
 c,_:=strings.clone_to_cstring(value,context.temp_allocator)
 text:=ttf.CreateText(engine,fonts[font],c,len(value));if text==nil {return};defer ttf.DestroyText(text)
 w,h:i32;_=ttf.GetTextSize(text,&w,&h)
 if f32(w)>r.w {
  n:=len(value)
  for n>0 {
   n-=1;for n>0 && value[n]&0xc0==0x80 {n-=1}
   clipped:=strings.concatenate({value[:n],"..."},context.temp_allocator)
   cc,_:=strings.clone_to_cstring(clipped,context.temp_allocator)
   _=ttf.SetTextString(text,cc,len(clipped));_=ttf.GetTextSize(text,&w,&h)
   if f32(w)<=r.w {break}
  }
 }
 left:=r.x;if center {left+=max(0,(r.w-f32(w))/2)}
 _=ttf.SetTextColor(text,color[0],color[1],color[2],255);_=ttf.DrawRendererText(text,left,r.y+(r.h-f32(h))/2)
}
warcraft_button :: proc(r:sdl.FRect,value:string,active:bool=false,enabled:bool=true) {
 warcraft_frame(r,{57,49,65} if enabled else {30,29,32},active)
 // Shallow striations give the button a carved stone face.
 for line in 0..<3 {box({r.x+7,r.y+7+f32(line)*(r.h-14)/3,r.w-14,1},{65,57,71} if enabled else {34,33,36})}
 warcraft_fit(value,{r.x+9,r.y+3,r.w-18,r.h-6},gold if active else ivory if enabled else muted,center=true)
}
