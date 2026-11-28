package warcraft2

import sdl "vendor:sdl3"

Pause_Scene :: struct {target,gray:^sdl.Texture,valid,dirty:bool,captures:int}

// Original pause/resume (004d8c90 / 004d8c20) selects effect 1 / 0.
// 005a1420 applies it to game/HUD rendering, before drawing the dialog layer.
// The embedded fragment shader at 0086b810 uses these Rec.709 coefficients.
pause_scene_luma :: proc(r,g,b:u8) -> u8 {return u8(clamp(int(f32(r)*0.2126+f32(g)*0.7152+f32(b)*0.0722+0.5),0,255))}
pause_scene_pixels :: proc(pixels:[]u8,width,height,pitch:int) -> bool {
 if width<0 || height<0 || pitch<width*4 || len(pixels)<height*pitch {return false}
 for y in 0..<height {for x in 0..<width {
  at:=y*pitch+x*4;v:=pause_scene_luma(pixels[at],pixels[at+1],pixels[at+2])
  pixels[at]=v;pixels[at+1]=v;pixels[at+2]=v;pixels[at+3]=255
 }}
 return true
}
pause_scene_required :: proc(online,paused,menu_open:bool) -> bool {return !online && (paused || menu_open)}
pause_scene_event :: proc(scene:^Pause_Scene,e:sdl.Event,menu_open:bool) {
 // Modal hover affects only the colored dialog layer. Gameplay mouse motion
 // can change a selection box or placement ghost while manually paused.
 if e.type!=.MOUSE_MOTION || !menu_open {scene.dirty=true}
}
pause_scene_destroy :: proc(scene:^Pause_Scene) {
 if scene.target!=nil {sdl.DestroyTexture(scene.target)}
 if scene.gray!=nil {sdl.DestroyTexture(scene.gray)}
 scene^={}
}
pause_scene_begin :: proc(renderer:^sdl.Renderer,scene:^Pause_Scene) -> bool {
 scene.valid=false
 if scene.target==nil {scene.target=sdl.CreateTexture(renderer,.RGBA32,.TARGET,1280,800)}
 if scene.target==nil || !sdl.SetRenderTarget(renderer,scene.target) {return false}
 _=sdl.SetRenderLogicalPresentation(renderer,1280,800,.DISABLED)
 return true
}
pause_scene_finish :: proc(renderer:^sdl.Renderer,scene:^Pause_Scene) -> bool {
 surface:=sdl.RenderReadPixels(renderer,nil)
 _=sdl.SetRenderTarget(renderer,nil)
 if surface==nil {return false};defer sdl.DestroySurface(surface)
 rgba:=sdl.ConvertSurface(surface,.RGBA32)
 if rgba==nil {return false};defer sdl.DestroySurface(rgba)
 if !sdl.LockSurface(rgba) {return false}
 pixels:=(cast([^]u8)rgba.pixels)[:int(rgba.pitch)*int(rgba.h)]
 converted:=pause_scene_pixels(pixels,int(rgba.w),int(rgba.h),int(rgba.pitch))
 sdl.UnlockSurface(rgba)
 if !converted {return false}
 if scene.gray==nil {scene.gray=sdl.CreateTexture(renderer,.RGBA32,.STREAMING,1280,800)}
 if scene.gray==nil || !sdl.UpdateTexture(scene.gray,nil,rgba.pixels,rgba.pitch) {return false}
 _=sdl.SetTextureBlendMode(scene.gray,sdl.BLENDMODE_NONE)
 scene.valid=true;scene.dirty=false;scene.captures+=1
 return true
}
pause_scene_draw :: proc(renderer:^sdl.Renderer,scene:^Pause_Scene) {
 if scene.valid {r:=sdl.FRect{0,0,1280,800};_=sdl.RenderTexture(renderer,scene.gray,nil,&r)}
}
