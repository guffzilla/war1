package network

import "core:fmt"
import sdl "vendor:sdl3"

Replay_Status :: struct {
 generation: u64,
 active,paused: bool,
 speed: f64,
 position_ms,duration_ms: u64,
 frame,total_frames: int,
}
Replay_Control :: struct {action: string,position_ms: i64,speed: f64}
replay_speed :: proc(current: f64,delta: int) -> f64 {
 speeds:=[5]f64{0.5,1,2,4,8}
 index:=1;for rate,i in speeds {if rate==current {index=i}}
 return speeds[clamp(index+delta,0,4)]
}
replay_key :: proc(status: Replay_Status,key: sdl.Scancode) -> (Replay_Control,bool) {
 if !status.active {return {},false}
 #partial switch key {
 case .SPACE:return {action="toggle"},true
 case .LEFT:return {action="skip",position_ms=-10000},true
 case .RIGHT:return {action="skip",position_ms=10000},true
 case .HOME:return {action="restart"},true
 case .END:return {action="seek",position_ms=i64(status.duration_ms)},true
 case .PERIOD:return {action="step"},true
 case .EQUALS,.KP_PLUS:return {action="speed",speed=replay_speed(status.speed,1)},true
 case .MINUS,.KP_MINUS:return {action="speed",speed=replay_speed(status.speed,-1)},true
 }
 return {},false
}
replay_button_rect :: proc(index: int,x,y,w: f32) -> sdl.FRect {width:=(w-7*6)/8;return {x+f32(index)*(width+6),y,width,30}}
replay_button_label :: proc(status: Replay_Status,index: int) -> string {
 switch index {
 case 0:return "Restart"
 case 1:return "-10s"
 case 2:return "Play" if status.paused else "Pause"
 case 3:return "+10s"
 case 4:return fmt.tprintf("%.1fx",status.speed)
 case 5:return "Step"
 case 6:return "+60s"
 case 7:return "End"
 }
 return ""
}
replay_click :: proc(status: Replay_Status,mx,my,x,y,w: f32) -> (Replay_Control,bool) {
 if !status.active {return {},false}
 if mx>=x && mx<=x+w && my>=y+36 && my<=y+52 {return {action="seek",position_ms=i64(f64(clamp((mx-x)/w,0,1))*f64(status.duration_ms))},true}
 for i in 0..<8 {
  rect:=replay_button_rect(i,x,y,w)
  if mx<rect.x || mx>=rect.x+rect.w || my<rect.y || my>=rect.y+rect.h {continue}
  switch i {
  case 0:return {action="restart"},true
  case 1:return {action="skip",position_ms=-10000},true
  case 2:return {action="toggle"},true
  case 3:return {action="skip",position_ms=10000},true
  case 4:return {action="speed",speed=0.5 if status.speed>=8 else replay_speed(status.speed,1)},true
  case 5:return {action="step"},true
  case 6:return {action="skip",position_ms=60000},true
  case 7:return {action="seek",position_ms=i64(status.duration_ms)},true
  }
 }
 return {},false
}
replay_time_label :: proc(status: Replay_Status) -> string {
 seconds,total:=status.position_ms/1000,status.duration_ms/1000
 return fmt.tprintf("Replay  %d:%02d / %d:%02d  |  Space: play/pause  Arrows: skip  +/-: speed",seconds/60,seconds%60,total/60,total%60)
}

replay_drag :: proc(status: Replay_Status,event: sdl.Event,x,y,w: f32) -> (Replay_Control,bool) {
 if !status.active || event.type!=.MOUSE_MOTION || !(.LEFT in event.motion.state) {return {},false}
 if event.motion.y<y+36 || event.motion.y>y+52 {return {},false}
 return {action="seek",position_ms=i64(f64(clamp((event.motion.x-x)/w,0,1))*f64(status.duration_ms))},true
}
