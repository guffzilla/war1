package warcraft2

import sdl "vendor:sdl3"

// 004c8f40 selects 004c6660 when preference bit 0x800 is clear: right
// click recenters the camera instead of issuing a contextual order. Retain
// its use of the X camera origin for both click coordinates, confirmed in
// the original instructions at 004c667c and 004c6692.
game_warcraft1_mouse_pan :: proc(world:^Pud,x,y,zoom:f32,cam_x,cam_y:^f32) -> bool {
 if zoom<=0 || x<HUD_WIDTH || x>=1280 || y<0 || y>=800 {return false}
 origin:=int(cam_x^*32)
 tx:=clamp((int((x-HUD_WIDTH)*32/zoom)+origin)/32,0,max(0,world.width-1))
 ty:=clamp((int(y*32/zoom)+origin)/32,0,max(0,world.height-1))
 width,height:=(1280-HUD_WIDTH)/zoom,800/zoom
 cam_x^=clamp(f32(tx-int(width/2)),0,max(f32(0),f32(world.width)-width))
 cam_y^=clamp(f32(ty-int(height/2)),0,max(f32(0),f32(world.height)-height))
 return true
}
game_warcraft1_mouse_event :: proc(enabled:bool,e:sdl.Event,world:^Pud,zoom:f32,cam_x,cam_y:^f32,targeting:bool) -> bool {
 return enabled && !targeting && e.type==.MOUSE_BUTTON_DOWN && e.button.button==sdl.BUTTON_RIGHT && game_warcraft1_mouse_pan(world,e.button.x,e.button.y,zoom,cam_x,cam_y)
}
