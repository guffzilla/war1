package transition

import sdl "vendor:sdl3"
import "core:strings"
import ttf "vendor:sdl3/ttf"

// The launcher owns this surface across renderer replacement. A window resize
// invalidates the previous backbuffer, so the new renderer must present it again.
frame: ^sdl.Surface
Clear :: proc() {if frame!=nil {sdl.DestroySurface(frame);frame=nil}}
Capture :: proc(r: ^sdl.Renderer) {Clear();frame=sdl.RenderReadPixels(r,nil)}
Bounds :: proc(w,h,source_w,source_h: f32) -> sdl.FRect {
 scale:=min(w/source_w,h/source_h)
 return {(w-source_w*scale)/2,(h-source_h*scale)/2,source_w*scale,source_h*scale}
}
Present :: proc(r: ^sdl.Renderer,w,h: int) {
 if frame==nil {return}
 defer Clear()
 texture:=sdl.CreateTextureFromSurface(r,frame);if texture==nil {return};defer sdl.DestroyTexture(texture)
 _=sdl.SetRenderDrawColor(r,12,18,29,255);_=sdl.RenderClear(r)
 dest:=Bounds(f32(w),f32(h),f32(frame.w),f32(frame.h))
 _=sdl.RenderTexture(r,texture,nil,&dest);_=sdl.RenderPresent(r)
}

loading_text :: proc(r: ^sdl.Renderer,font: ^ttf.Font,value: string,cx,y,height,max_width: f32,color: sdl.Color) {
 c,_:=strings.clone_to_cstring(value,context.temp_allocator)
 surface:=ttf.RenderText_Blended(font,c,len(value),color);if surface==nil {return};defer sdl.DestroySurface(surface)
 texture:=sdl.CreateTextureFromSurface(r,surface);if texture==nil {return};defer sdl.DestroyTexture(texture)
 scale:=min(height/f32(max(1,surface.h)),max_width/f32(max(1,surface.w)))
 dest:=sdl.FRect{cx-f32(surface.w)*scale/2,y,f32(surface.w)*scale,f32(surface.h)*scale}
 _=sdl.RenderTexture(r,texture,nil,&dest)
}
Loading :: proc(r: ^sdl.Renderer,font: ^ttf.Font,title,detail: string,w,h: int,background: ^sdl.Texture=nil,capture: bool=false) {
 if r==nil || font==nil {return}
 target:=sdl.GetRenderTarget(r);_=sdl.SetRenderTarget(r,nil)
 defer _=sdl.SetRenderTarget(r,target)
 _=sdl.SetRenderClipRect(r,nil)
 _=sdl.SetRenderDrawColor(r,12,18,29,255);_=sdl.RenderClear(r)
 bounds:=sdl.FRect{0,0,f32(w),f32(h)}
 if background!=nil {_=sdl.RenderTexture(r,background,nil,&bounds)}
 _=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_BLEND)
 _=sdl.SetRenderDrawColor(r,0,0,0,150);_=sdl.RenderFillRect(r,&bounds)
 scale:=f32(h)/720
 loading_text(r,font,title,f32(w)/2,f32(h)/2-38*scale,32*scale,f32(w)*0.85,{240,218,163,255})
 loading_text(r,font,detail,f32(w)/2,f32(h)/2+16*scale,20*scale,f32(w)*0.85,{230,233,240,255})
 if capture {Capture(r)}
 _=sdl.RenderPresent(r)
}
