package warcraft2

import "core:fmt"
import sdl "vendor:sdl3"

game_menu_content_rect :: proc() -> sdl.FRect {p:=GAME_MENU_PANEL;return {p.x+50.667,p.y+80,424,364}}
// Preferences follows the taller row spacing visible at tutorial 16:50.
game_menu_scroll_limit :: proc(menu:^Game_Menu) -> f32 {return 388 if menu.page==.PREFERENCES else 148}
game_menu_row :: proc(menu:^Game_Menu,row:int) -> sdl.FRect {
 r:=game_menu_content_rect();pitch:=f32(90 if menu.page==.PREFERENCES else 80);r.y+=f32(row)*pitch-menu.scroll;r.h=pitch-4;return r
}
game_menu_scroll_event :: proc(menu:^Game_Menu,e:sdl.Event) -> (bool,Game_Menu_Action) {
 if menu.page!=.PREFERENCES && menu.page!=.GAMEPLAY {return false,.NONE}
 content:=game_menu_content_rect();p:=GAME_MENU_PANEL;limit:=game_menu_scroll_limit(menu)
 if e.type==.KEY_DOWN && menu.dropdown {
  if e.key.scancode==.ESCAPE || e.key.scancode==.RETURN {menu.dropdown=false;return true,.NAVIGATE}
  if e.key.scancode==.UP || e.key.scancode==.DOWN {
   delta:=1 if e.key.scancode==.DOWN else -1
   if menu.page==.PREFERENCES {
    menu.draft.display_screen=clamp(game_menu_display_index(menu)+delta,0,max(0,menu.display_count-1))
    menu.dropdown_first=clamp(menu.dropdown_first,menu.draft.display_screen-6,menu.draft.display_screen)
    menu.dropdown_first=clamp(menu.dropdown_first,0,max(0,menu.display_count-7))
   } else {menu.draft.healthbar_mode=clamp(menu.draft.healthbar_mode+delta,0,2)}
   return true,.NAVIGATE
  }
 }
 if e.type==.MOUSE_WHEEL && menu.page==.PREFERENCES && menu.dropdown {menu.dropdown_first=clamp(menu.dropdown_first-int(e.wheel.y),0,max(0,menu.display_count-7));return true,.NAVIGATE}
 if e.type==.MOUSE_WHEEL {menu.scroll=clamp(menu.scroll-e.wheel.y*40,0,limit);menu.dropdown=false;return true,.NAVIGATE}
 if e.type==.MOUSE_BUTTON_UP {menu.scroll_drag=false;menu.mouse_size_drag=false;return false,.NONE}
 if e.type==.MOUSE_MOTION && menu.mouse_size_drag {game_menu_set_mouse_size(menu,e.motion.x);return true,.NONE}
 if e.type==.MOUSE_MOTION && menu.scroll_drag {menu.scroll=clamp((e.motion.y-p.y-118)/280*limit,0,limit);return true,.NONE}
 if e.type!=.MOUSE_BUTTON_DOWN || e.button.button!=sdl.BUTTON_LEFT {return false,.NONE}
 x,y:=e.button.x,e.button.y
 if game_menu_contains({p.x+477,p.y+76,22,368},x,y) {
  if y<p.y+100 {menu.scroll=max(0,menu.scroll-40)} else if y>p.y+420 {menu.scroll=min(limit,menu.scroll+40)} else {menu.scroll_drag=true;menu.scroll=clamp((y-p.y-118)/280*limit,0,limit)}
  menu.dropdown=false;return true,.NAVIGATE
 }
 if menu.page==.PREFERENCES && menu.dropdown {
  list:=game_menu_display_popup(menu)
  if game_menu_contains(list,x,y) {menu.draft.display_screen=clamp(menu.dropdown_first+int((y-list.y)/28),0,max(0,menu.display_count-1))}
  menu.dropdown=false;return true,.NAVIGATE
 }
 if !game_menu_contains(content,x,y) {return false,.NONE}
 if menu.page==.GAMEPLAY && menu.dropdown {
  row:=game_menu_row(menu,0);list:=sdl.FRect{row.x,row.y+60,412,84}
  if game_menu_contains(list,x,y) {menu.draft.healthbar_mode=clamp(int((y-list.y)/28),0,2)}
  menu.dropdown=false;return true,.NAVIGATE
 }
 row:=clamp(int((y-content.y+menu.scroll)/f32(90 if menu.page==.PREFERENCES else 80)),0,8 if menu.page==.PREFERENCES else 6);r:=game_menu_row(menu,row)
 if menu.page==.PREFERENCES {
  switch row {
  case 0:if y>=r.y+30 {menu.draft.fullscreen=x>=r.x+212}
  case 1:if y>=r.y+30 && menu.display_count>0 {menu.dropdown=true;menu.dropdown_first=clamp(game_menu_display_index(menu)-3,0,max(0,menu.display_count-7))}
  case 2:if y>=r.y+30 {menu.draft.warcraft1_mouse=x>=r.x+212}
  case 3:if y>=r.y+30 {menu.mouse_size_drag=true;game_menu_set_mouse_size(menu,x)}
  case 4:if y>=r.y+30 {menu.draft.classic_graphics=x>=r.x+212}
  case 5:if y>=r.y+30 {menu.draft.hide_minimap_terrain=x>=r.x+212}
  case 6:menu.draft.trap_mouse=!menu.draft.trap_mouse
  case 7:menu.draft.hide_objectives=!menu.draft.hide_objectives
  case 8:menu.draft.skip_intro=!menu.draft.skip_intro
  case:}
 } else {
  switch row {
  case 0:if y>=r.y+30 {menu.dropdown=true}
  case 1:if y>=r.y+30 {menu.draft.healthbars_below=x>=r.x+212}
  case 2:if y>=r.y+30 {menu.draft.resource_alignment=clamp(int((x-r.x)/140),0,2)}
  case 3:if y>=r.y+30 {menu.draft.portrait_cropped=x>=r.x+212}
  case 4:menu.draft.hide_button_hotkeys=!menu.draft.hide_button_hotkeys
  case 5:menu.draft.qwerty_hotkeys=!menu.draft.qwerty_hotkeys
  case 6:return true,.HOTKEYS
  }
 }
 return true,.NAVIGATE
}
game_menu_check_draw :: proc(renderer:^sdl.Renderer,menu:^Game_Menu,cache:int,text:string,r:sdl.FRect,on:bool,radio:bool=false) {
 key:="radio_enabled" if on else "radio" if radio else "check_enabled" if on else "check"
 if !radio {key="check_enabled" if on else "check"}
 game_menu_draw_sprite(renderer,menu,menu.widgets,key,r.x,r.y+4,24,24)
 game_menu_text(renderer,menu,cache,text,{r.x+28,r.y,r.w-28,32})
}
game_menu_radio_pair :: proc(renderer:^sdl.Renderer,menu:^Game_Menu,index:int,title,left,right:string,r:sdl.FRect,value:bool) {
 game_menu_text(renderer,menu,1+index*3,title,{r.x,r.y,r.w,28})
 game_menu_check_draw(renderer,menu,2+index*3,left,{r.x,r.y+32,210,32},!value)
 game_menu_check_draw(renderer,menu,3+index*3,right,{r.x+212,r.y+32,210,32},value)
}
game_menu_scroll_draw :: proc(renderer:^sdl.Renderer,menu:^Game_Menu,mx,my:f32) {
 c:=game_menu_content_rect();p:=GAME_MENU_PANEL
 screen_clip:=game_menu_transform_rect(menu,c)
 clip:=sdl.Rect{i32(screen_clip.x),i32(screen_clip.y),i32(screen_clip.w),i32(screen_clip.h)};_=sdl.SetRenderClipRect(renderer,&clip)
 if menu.page==.PREFERENCES {
  game_menu_radio_pair(renderer,menu,0,"Display Mode","Windowed","Full Screen",game_menu_row(menu,0),menu.draft.fullscreen)
  r:=game_menu_row(menu,1);game_menu_text(renderer,menu,4,"Display Screen",{r.x,r.y,r.w,28})
  box:=sdl.FRect{r.x,r.y+30,412,30};game_menu_fill(renderer,menu,box.x,box.y,box.w,box.h,93,56,48,255)
  game_menu_text(renderer,menu,5,game_menu_display_label(menu,game_menu_display_index(menu)),{box.x+8,box.y,box.w-38,box.h})
  game_menu_text(renderer,menu,6,"v",{box.x+box.w-24,box.y,20,box.h},true)
  game_menu_radio_pair(renderer,menu,2,"Mouse Interface","Warcraft II Style","Warcraft I Style",game_menu_row(menu,2),menu.draft.warcraft1_mouse)
  r=game_menu_row(menu,3);game_menu_text(renderer,menu,10,fmt.tprintf("Mouse Size: %d%%",menu.draft.mouse_size),{r.x,r.y,r.w,28})
  slider:=sdl.FRect{r.x+10,r.y+42,392,6};game_menu_fill(renderer,menu,slider.x,slider.y,slider.w,slider.h,44,39,33,255)
  fraction:=f32(menu.draft.mouse_size-15)/85
  game_menu_fill(renderer,menu,slider.x,slider.y,slider.w*fraction,slider.h,255 if menu.orc else 63,63 if menu.orc else 115,63 if menu.orc else 232,255)
  game_menu_draw_sprite(renderer,menu,menu.widgets,"scroll_slider_active" if menu.mouse_size_drag else "scroll_slider",slider.x+slider.w*fraction-13,slider.y-10,26,26)
  game_menu_radio_pair(renderer,menu,4,"Graphics","HD","Classic",game_menu_row(menu,4),menu.draft.classic_graphics)
  game_menu_radio_pair(renderer,menu,5,"Minimap Mode","Terrain Info On","Terrain Info Off",game_menu_row(menu,5),menu.draft.hide_minimap_terrain)
  game_menu_check_draw(renderer,menu,32,"Trap Mouse in Window",game_menu_row(menu,6),menu.draft.trap_mouse)
  game_menu_check_draw(renderer,menu,33,"Hide Objectives HUD Display",game_menu_row(menu,7),menu.draft.hide_objectives)
  game_menu_check_draw(renderer,menu,34,"Play Introduction",game_menu_row(menu,8),!menu.draft.skip_intro)
  if menu.dropdown {
   list:=game_menu_display_popup(menu)
   for i in 0..<min(7,menu.display_count) {index:=menu.dropdown_first+i;item:=sdl.FRect{list.x,list.y+f32(i)*28,list.w,28};game_menu_fill(renderer,menu,item.x,item.y,item.w,item.h,77,43,36,255);game_menu_text(renderer,menu,24+i,game_menu_display_label(menu,index),{item.x+8,item.y,item.w-16,item.h},false,index==game_menu_display_index(menu))}
  }
 } else {
  r:=game_menu_row(menu,0);game_menu_text(renderer,menu,1,"Show Healthbars",{r.x,r.y,r.w,28})
  box:=sdl.FRect{r.x,r.y+30,412,30};game_menu_fill(renderer,menu,box.x,box.y,box.w,box.h,93,56,48,255)
  values:=[3]string{"Always","Never","Only When Not Full"}
  game_menu_text(renderer,menu,2,values[menu.draft.healthbar_mode],{box.x+8,box.y,box.w-30,box.h})
  game_menu_text(renderer,menu,3,"v",{box.x+box.w-24,box.y,20,box.h},true)
  game_menu_radio_pair(renderer,menu,1,"Healthbar Location","Above","Below",game_menu_row(menu,1),menu.draft.healthbars_below)
  r=game_menu_row(menu,2);game_menu_text(renderer,menu,7,"Resource Bar Alignment",{r.x,r.y,r.w,28})
  for value,i in ([3]string{"Left","Center","Right"}) {game_menu_check_draw(renderer,menu,8+i,value,{r.x+f32(i)*140,r.y+32,140,32},menu.draft.resource_alignment==i)}
  game_menu_radio_pair(renderer,menu,3,"Portrait Icon Style","Scaled","Cropped",game_menu_row(menu,3),menu.draft.portrait_cropped)
  game_menu_check_draw(renderer,menu,14,"Show Button Hotkeys",game_menu_row(menu,4),!menu.draft.hide_button_hotkeys)
  game_menu_check_draw(renderer,menu,15,"Grid layout hot keys",game_menu_row(menu,5),menu.draft.qwerty_hotkeys)
  r=game_menu_row(menu,6);r.w=412;r.h=32;game_menu_draw_button(renderer,menu,16,"Edit Hotkeys...",r,mx,my)
  if menu.dropdown {
   r=game_menu_row(menu,0)
   for value,i in values {box={r.x,r.y+60+f32(i)*28,412,28};game_menu_fill(renderer,menu,box.x,box.y,box.w,box.h,77,43,36,255);game_menu_text(renderer,menu,24+i,value,{box.x+8,box.y,box.w-16,box.h},false,game_menu_contains(box,mx,my))}
  }
 }
 _=sdl.SetRenderClipRect(renderer,nil)
 game_menu_draw_sprite(renderer,menu,menu.widgets,"scroll_up",p.x+477,p.y+76,22,22)
 game_menu_draw_sprite(renderer,menu,menu.widgets,"scroll_v",p.x+481,p.y+102,14,316)
 fraction:=menu.scroll/game_menu_scroll_limit(menu)
 game_menu_draw_sprite(renderer,menu,menu.widgets,"scrollbar_cursor",p.x+477,p.y+103+fraction*256,22,60)
 game_menu_draw_sprite(renderer,menu,menu.widgets,"scroll_down",p.x+477,p.y+422,22,22)
}

game_menu_set_mouse_size :: proc(menu:^Game_Menu,x:f32) {r:=game_menu_row(menu,3);menu.draft.mouse_size=clamp(int((x-r.x-10)/392*85+15+0.5),15,100)}
