package warcraft1

import sdl "vendor:sdl3"

Pause_Menu_Page :: enum {Main,Objectives,Quit,Confirm}
Pause_Action :: enum {Restart,Main_Menu,Desktop}
pause_menu_page: Pause_Menu_Page
pause_menu_action: Pause_Action
pause_objectives_scroll:f32

pause_menu_panel :: proc() -> sdl.FRect {return options_pause_panel()}
pause_content_rect :: proc() -> sdl.FRect {p:=pause_menu_panel();s:=FRONTEND_SCALE;return {p.x+150*s,p.y+230*s,1350*s,1090*s}}
pause_nav_rect :: proc(back:bool=false) -> sdl.FRect {
 p:=pause_menu_panel();s:=FRONTEND_SCALE
 return {p.x+150*s,p.y+1418*s,1350*s,120*s}
}
pause_action_label :: proc() -> string {
 keys:=[3]string{"menu_restart","menu_quit_menu","menu_quit_desktop"}
 return custom_ui_label(keys[int(pause_menu_action)],"Confirm")
}
pause_question :: proc() -> string {
 keys:=[3]string{"menu_restart_confirmation","menu_quit_menu_confirmation","menu_quit_desktop_confirmation"}
 return custom_ui_label(keys[int(pause_menu_action)],"Are you sure?")
}
pause_confirm_rect :: proc() -> sdl.FRect {
 c:=pause_content_rect();rows:=campaign_wrapped_line_count(menu_text,c.w,pause_question())
 return {c.x,c.y+f32(rows+1)*120*FRONTEND_SCALE,c.w,120*FRONTEND_SCALE}
}
pause_menu_button_rect :: proc(index:int) -> sdl.FRect {
 c:=pause_content_rect();s:=FRONTEND_SCALE
 switch index {
 case 0:return {c.x,c.y,675*s,120*s}
 case 1:return {c.x+675*s,c.y,675*s,120*s}
 case 2:return {c.x,c.y+120*s,c.w,120*s}
 case 3:return {c.x,c.y+240*s,c.w,120*s}
 case 4:return {c.x,c.y+360*s,c.w,120*s}
 case 5:return pause_nav_rect()
 }
 return {}
}
pause_objectives_height :: proc() -> f32 {
 box:=pause_content_rect();rows:=0
 for value in mission_objective_lines() {rows+=campaign_wrapped_line_count(menu_text,box.w,value)}
 return f32(rows)*120*FRONTEND_SCALE
}
pause_objectives_limit :: proc() -> f32 {return max(0,pause_objectives_height()-pause_content_rect().h)}
pause_objectives_scroll_by :: proc(delta:f32) {pause_objectives_scroll=clamp(pause_objectives_scroll-delta*120*FRONTEND_SCALE,0,pause_objectives_limit())}
pause_request_action :: proc(action:Pause_Action) {
 if action==.Restart && net_session_active {message("Restart is unavailable during a multiplayer match");return}
 pause_menu_action=action;pause_menu_page=.Confirm
}
pause_complete_action :: proc() {
 action:=pause_menu_action;pause_menu_page=.Main;pause_menu_options_open=false
 switch action {
 case .Restart:_=open_mission(campaign_race,campaign_number,custom_game_path)
 case .Main_Menu:
  if net_session_active {net_lobby_leave();return}
  stop_campaign_briefing_media();game_started,briefing_screen,paused=false,false,false;menu_page=0
 case .Desktop:app_quit_requested=true
 }
}
draw_pause_menu :: proc(r:^sdl.Renderer) {
 _=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_BLEND);_=sdl.SetRenderDrawColor(r,0,0,0,112);fill(r,0,0,WINDOW_W,WINDOW_H);_=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_NONE)
 p:=pause_menu_panel();s:=FRONTEND_SCALE
 draw_atlas_sprite(r,frontend_sprites,"pause_bg_human" if campaign_race==0 else "pause_bg_orc",p.x,p.y,p.w,p.h)
 title:=custom_ui_label("menu_title","Warcraft")
 if pause_menu_page==.Objectives {title=custom_ui_label("menu_objectives_title","Objectives")}
 if pause_menu_page==.Quit || pause_menu_page==.Confirm {title=custom_ui_label("menu_quit_title","Quit Game")}
 frontend_label(r,{p.x,p.y+70*s,p.w,120*s},title,1)
 content:=pause_content_rect()
 switch pause_menu_page {
 case .Main:
  labels:=[5]string{custom_ui_label("menu_save","Save Game"),custom_ui_label("menu_load","Load Game"),custom_ui_label("menu_opts","Options"),custom_ui_label("menu_objectives","Objectives"),custom_ui_label("menu_quit","Quit")}
  for label,index in labels {b:=pause_menu_button_rect(index);ui_button(r,b.x,b.y,b.w,b.h,label)}
 case .Objectives:
  pause_objectives_scroll=clamp(pause_objectives_scroll,0,pause_objectives_limit())
  clip:=frontend_clip_push(r,content);y:=content.y-pause_objectives_scroll
  for value in mission_objective_lines() {
   count:=draw_campaign_wrapped_text(r,menu_text,content.x,y,content.w,120*s,value)
   y+=f32(count)*120*s
  }
  frontend_clip_pop(r,clip)
  limit:=pause_objectives_limit()
  if limit>0 {
   track:=sdl.FRect{content.x+content.w+10*s,content.y,16*s,content.h}
   set_color(r,44,39,31);fill(r,track.x,track.y,track.w,track.h)
   thumb_h:=max(40*s,content.h*content.h/pause_objectives_height())
   set_color(r,175,153,106);fill(r,track.x,track.y+(track.h-thumb_h)*pause_objectives_scroll/limit,track.w,thumb_h)
  }
 case .Quit:
  labels:=[3]string{custom_ui_label("menu_restart","Restart Game"),custom_ui_label("menu_quit_menu","Quit to Menu"),custom_ui_label("menu_quit_desktop","Quit to Desktop")}
  for label,i in labels {ui_button(r,content.x,content.y+f32(i)*120*s,content.w,120*s,label)}
 case .Confirm:
  question:=pause_question()
  _=draw_campaign_wrapped_text(r,menu_text,content.x,content.y,content.w,120*s,question)
  b:=pause_confirm_rect();ui_button(r,b.x,b.y,b.w,b.h,pause_action_label())
 }
 label:=custom_ui_label("menu_continue","Continue")
 if pause_menu_page!=.Main {label=custom_ui_label("menu_previous","Previous")}
 if pause_menu_page==.Confirm {label=custom_ui_label("menu_cancel","Cancel")}
 nav:=pause_nav_rect();ui_button(r,nav.x,nav.y,nav.w,nav.h,label)
}
pause_menu_back :: proc() {pause_menu_page=.Quit if pause_menu_page==.Confirm else .Main}
pause_menu_click :: proc(x,y:f32) -> bool {
 if !paused || mission_result!=0 {return false}
 if options_contains(pause_nav_rect(),x,y) {if pause_menu_page==.Main {paused=false} else {pause_menu_back()};return true}
 if pause_menu_page==.Objectives {return true}
 content:=pause_content_rect();s:=FRONTEND_SCALE
 if pause_menu_page==.Confirm {
  if options_contains(pause_confirm_rect(),x,y) {pause_complete_action()};return true
 }
 if pause_menu_page==.Quit {
  if options_contains({content.x,content.y,content.w,360*s},x,y) {pause_request_action(Pause_Action(int((y-content.y)/(120*s))))}
  return true
 }
 for index in 0..<5 {
  if !options_contains(pause_menu_button_rect(index),x,y) {continue}
  if net_session_active && (index==0 || index==1) {message("Save and load are unavailable in multiplayer");return true}
  switch index {
  case 0:_=save_game()
  case 1:_=load_game()
  case 2:pause_menu_options_open=true;menu_page=5;options_scroll_offset=0
  case 3:pause_menu_page=.Objectives;pause_objectives_scroll=0
  case 4:pause_menu_page=.Quit
  }
  return true
 }
 return false
}
pause_menu_key :: proc(key:sdl.Scancode) -> bool {
 if key==.ESCAPE {if pause_menu_page!=.Main {pause_menu_back();return true};return false}
 if key==.F10 || key==.F5 {return false}
 if key==.C {if pause_menu_page==.Main {paused=false} else {pause_menu_back()};return true}
 if (key==.SPACE || key==.RETURN) && pause_menu_page==.Main {paused=false;return true}
 if pause_menu_page==.Objectives {
  if key==.UP || key==.PAGEUP {pause_objectives_scroll_by(3)}
  if key==.DOWN || key==.PAGEDOWN {pause_objectives_scroll_by(-3)}
  if key==.HOME {pause_objectives_scroll=0};if key==.END {pause_objectives_scroll=pause_objectives_limit()}
  return true
 }
 if pause_menu_page==.Confirm {
  action_key:sdl.Scancode=.R if pause_menu_action==.Restart else .Q if pause_menu_action==.Main_Menu else .X
  if key==action_key || key==.RETURN {pause_complete_action()};return true
 }
 if pause_menu_page==.Quit {
  #partial switch key {case .R:pause_request_action(.Restart);case .Q:pause_request_action(.Main_Menu);case .X:pause_request_action(.Desktop)}
  return true
 }
 index:=-1
 #partial switch key {case .S:index=0;case .L:index=1;case .O:index=2;case .B:index=3;case .Q:index=4}
 if index>=0 {b:=pause_menu_button_rect(index);_=pause_menu_click(b.x+b.w/2,b.y+b.h/2)}
 return true
}
