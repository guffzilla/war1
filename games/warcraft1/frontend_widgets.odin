package warcraft1

import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

FRONTEND_SCALE :: f32(WINDOW_H)/2160
FRONTEND_FONT_SIZE :: f32(80)*FRONTEND_SCALE
frontend_label_text: ^ttf.Text
frontend_small_fonts: [33]^ttf.Font

frontend_title :: proc(r: ^sdl.Renderer,label: string) {
 draw_atlas_sprite(r,frontend_sprites,"title_banner",(3840.0/2-1049.5)*FRONTEND_SCALE,150*FRONTEND_SCALE,2099*FRONTEND_SCALE,149*FRONTEND_SCALE)
 frontend_label(r,{0,150*FRONTEND_SCALE,f32(WINDOW_W),120*FRONTEND_SCALE},label,1)
}

Frontend_Clip :: struct {enabled: bool,rect: sdl.Rect}
frontend_clip_push :: proc(r: ^sdl.Renderer,box: sdl.FRect) -> Frontend_Clip {
 previous:=Frontend_Clip{enabled=sdl.RenderClipEnabled(r)}
 _=sdl.GetRenderClipRect(r,&previous.rect)
 rect:=sdl.Rect{i32(box.x),i32(box.y),max(0,i32(box.w)),max(0,i32(box.h))}
 if previous.enabled {
  right:=min(rect.x+rect.w,previous.rect.x+previous.rect.w)
  bottom:=min(rect.y+rect.h,previous.rect.y+previous.rect.h)
  rect.x=max(rect.x,previous.rect.x);rect.y=max(rect.y,previous.rect.y)
  rect.w=max(0,right-rect.x);rect.h=max(0,bottom-rect.y)
 }
 _=sdl.SetRenderClipRect(r,&rect);return previous
}
frontend_clip_pop :: proc(r: ^sdl.Renderer,previous: Frontend_Clip) {
 rect:=previous.rect;_=sdl.SetRenderClipRect(r,&rect if previous.enabled else nil)
}
frontend_hover :: proc(r: ^sdl.Renderer,box: sdl.FRect) -> bool {
 if ui_mouse_x<box.x || ui_mouse_x>=box.x+box.w || ui_mouse_y<box.y || ui_mouse_y>=box.y+box.h {return false}
 if sdl.RenderClipEnabled(r) {
  clip: sdl.Rect;_=sdl.GetRenderClipRect(r,&clip)
  return ui_mouse_x>=f32(clip.x) && ui_mouse_x<f32(clip.x+clip.w) && ui_mouse_y>=f32(clip.y) && ui_mouse_y<f32(clip.y+clip.h)
 }
 return true
}
frontend_label_font :: proc(size: f32) -> ^ttf.Font {
 if size>=FRONTEND_FONT_SIZE-0.1 {return menu_font}
 pixels:=clamp(int(size),10,32)
 if frontend_small_fonts[pixels]==nil {
  path,_:=strings.clone_to_cstring(fmt.tprintf("%sfonts/BLQ55.ttf",DATA_DIR),context.temp_allocator)
  frontend_small_fonts[pixels]=ttf.OpenFont(path,f32(pixels))
 }
 return frontend_small_fonts[pixels] if frontend_small_fonts[pixels]!=nil else menu_font
}
// Shared frontend labels use the shipped 80px font at 2160 canvas scale.
// Fit only where an extension/smaller control cannot hold that native size.
frontend_label :: proc(r: ^sdl.Renderer,box: sdl.FRect,label: string,align: int=0,highlight: bool=false,shade: u8=255,max_size: f32=FRONTEND_FONT_SIZE) {
 if label=="" || box.w<=0 || box.h<=0 {return}
 if menu_font==nil || text_engine==nil {
  clip:=frontend_clip_push(r,box);defer frontend_clip_pop(r,clip)
  value,_:=strings.clone_to_cstring(label,context.temp_allocator);set_color(r,shade,shade,shade)
  _=sdl.RenderDebugText(r,box.x,box.y+(box.h-8)/2,value);return
 }
 if frontend_label_text==nil {frontend_label_text=ttf.CreateText(text_engine,menu_font,"",0)}
 object:=frontend_label_text;if object==nil {return}
 size:=min(FRONTEND_FONT_SIZE,max_size)
 _=ttf.SetTextFont(object,frontend_label_font(size))
 value,_:=strings.clone_to_cstring(label,context.temp_allocator);_=ttf.SetTextString(object,value,0)
 w,h:i32;_=ttf.GetTextSize(object,&w,&h)
 if f32(w)>box.w || f32(h)>box.h {
  size=max(10,size*min(box.w/max(1,f32(w)),box.h/max(1,f32(h))))
  _=ttf.SetTextFont(object,frontend_label_font(size));_=ttf.GetTextSize(object,&w,&h)
 }
 x:=box.x;if align==1 {x+=(box.w-f32(w))/2} else if align==2 {x+=box.w-f32(w)}
 y:=box.y+(box.h-f32(h))/2
 clip:=frontend_clip_push(r,box);defer frontend_clip_pop(r,clip)
 _=ttf.SetTextColor(object,0,0,0,255);_=ttf.DrawRendererText(object,x+5*FRONTEND_SCALE,y+5*FRONTEND_SCALE)
 _=ttf.SetTextColor(object,shade,210 if highlight else shade,80 if highlight else shade,255)
 _=ttf.DrawRendererText(object,x,y)
}
frontend_widgets_destroy :: proc() {
 if frontend_label_text!=nil {ttf.DestroyText(frontend_label_text);frontend_label_text=nil}
 for &font in frontend_small_fonts {if font!=nil {ttf.CloseFont(font);font=nil}}
}
