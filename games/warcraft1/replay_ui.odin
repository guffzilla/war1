package warcraft1

import network "../../shared/network"
import sdl "vendor:sdl3"

online_replay_scrub_time: u64

online_replay_event :: proc(event: sdl.Event) -> bool {
 if !online_replay.active {return false}
 if event.type==.MOUSE_MOTION {
  control,handled:=network.replay_drag(online_replay,event,f32(HUD_W+12),WINDOW_H-96,f32(WORLD_W-24))
  if handled {if sdl.GetTicks()-online_replay_scrub_time>=80 {online_replay_scrub_time=sdl.GetTicks();_=online_send_data("replay_control",control)};return true}
 }
 if event.type==.KEY_DOWN {
  if event.key.scancode==.RETURN {return true}
  control,handled:=network.replay_key(online_replay,event.key.scancode)
  if handled {_=online_send_data("replay_control",control);return true}
 }
 if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
  control,handled:=network.replay_click(online_replay,event.button.x,event.button.y,f32(HUD_W+12),WINDOW_H-96,f32(WORLD_W-24))
  if handled {_=online_send_data("replay_control",control);return true}
  if event.button.x>=f32(HUD_W) && event.button.y>=WINDOW_H-102 {return true}
 }
 return false
}
draw_online_replay :: proc(r: ^sdl.Renderer) {
 if !game_started || !online_replay.active {return}
 x,y,w:=f32(HUD_W+12),f32(WINDOW_H-96),f32(WORLD_W-24)
 online_panel(r,x-6,y-6,w+12,88)
 for i in 0..<8 {rect:=network.replay_button_rect(i,x,y,w);ui_button(r,rect.x,rect.y,rect.w,rect.h,network.replay_button_label(online_replay,i))}
 set_color(r,45,51,60);fill(r,x,y+36,w,16)
 if online_replay.duration_ms>0 {set_color(r,186,153,83);fill(r,x,y+36,w*f32(f64(online_replay.position_ms)/f64(online_replay.duration_ms)),16)}
 set_color(r,235,225,201);text_at(r,x,y+59,network.replay_time_label(online_replay))
}
