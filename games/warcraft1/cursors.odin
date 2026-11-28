package warcraft1

import cursors "../../shared/cursors"
import sdl "vendor:sdl3"

native_cursor_height:i32
update_game_cursor :: proc() {
 if server_worker_mode {return}
 width,height:i32
 if game_window!=nil && sdl.GetWindowSizeInPixels(game_window,&width,&height) && height!=native_cursor_height {apply_native_cursor_size();native_cursor_height=height}
 index:=0
 if sdl.GetMouseFocus()==game_window && game_started && !paused && mission_result==0 && !net_chat_open && !command_hotkey_editor.active && ui_mouse_x>=f32(HUD_W) && ui_mouse_x<f32(WINDOW_W) && ui_mouse_y>=0 && ui_mouse_y<f32(WINDOW_H) {
  wx,wy:=(ui_mouse_x-f32(HUD_W)+camera_x)/TILE,(ui_mouse_y+camera_y)/TILE
  target:=native_click_hit_test(wx,wy)
  entity,ally,enemy:=false,false,false
  switch target.kind {
  case .Unit:
   u:=units[target.index]
   entity=friendly(u.team) || unit_fog_visible(u) && u.invisible_seconds<=0
   ally=entity && friendly(u.team);enemy=entity && hostile(u.team)
  case .Building:
   b:=buildings[target.index];entity=friendly(b.team) || cell_visible(b.x,b.y);ally=entity && friendly(b.team);enemy=entity && hostile(b.team)
  case .Mine:entity=cell_visible(mines[target.index].x,mines[target.index].y)
  case .None:
  }
  if entity {index=5}
  if move_command || worker_mode=="harvest" || build_mode!="" {index=3}
  if attack_command {index=4 if enemy else 1}
  if worker_mode=="repair" {index=6 if ally else 1}
  if spell_mode!="" {index=6 if ally else 3}
  edge:=cursors.Edge(ui_mouse_x,ui_mouse_y,f32(HUD_W),0,f32(WINDOW_W),f32(WINDOW_H-HUD_H))
  if edge>=0 {index=8+edge}
 }
 set_native_cursor(index)
}
