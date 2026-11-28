package warcraft2

import network "../../shared/network"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

online_replay_scrub_time: u64

draw_online_replay :: proc(renderer: ^sdl.Renderer,font: ^ttf.Font) {
 x,y,w:=f32(HUD_WIDTH+12),f32(704),f32(1280-HUD_WIDTH-24)
 panel:=sdl.FRect{x-6,y-6,w+12,88}
 _=sdl.SetRenderDrawColor(renderer,7,12,19,245);_=sdl.RenderFillRect(renderer,&panel)
 _=sdl.SetRenderDrawColor(renderer,157,132,80,255);_=sdl.RenderRect(renderer,&panel)
 for i in 0..<8 {
  rect:=network.replay_button_rect(i,x,y,w)
  _=sdl.SetRenderDrawColor(renderer,37,36,56,255);_=sdl.RenderFillRect(renderer,&rect)
  _=sdl.SetRenderDrawColor(renderer,157,132,80,255);_=sdl.RenderRect(renderer,&rect)
  label:=frontend_label_create(renderer,font,network.replay_button_label(online_replay,i))
  frontend_draw_label(renderer,label,rect.x+(rect.w-label.w)/2,rect.y+(rect.h-label.h)/2);frontend_label_destroy(&label)
 }
 bar:=sdl.FRect{x,y+36,w,16};_=sdl.SetRenderDrawColor(renderer,45,51,60,255);_=sdl.RenderFillRect(renderer,&bar)
 if online_replay.duration_ms>0 {
  bar.w*=f32(f64(online_replay.position_ms)/f64(online_replay.duration_ms))
  _=sdl.SetRenderDrawColor(renderer,186,153,83,255);_=sdl.RenderFillRect(renderer,&bar)
 }
 online_text(renderer,font,x,y+59,network.replay_time_label(online_replay))
}
