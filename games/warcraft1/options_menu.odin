package warcraft1

import "core:fmt"
import sdl "vendor:sdl3"

// FUN_004d5080(0): half-width frontend paper at (960,350,1920,1530),
// nested main_content (125,125,1670,1352), on the 3840x2160 canvas.
OPTIONS_VIEW_X :: f32(1085)*FRONTEND_SCALE
OPTIONS_VIEW_Y :: f32(475)*FRONTEND_SCALE
OPTIONS_VIEW_W :: f32(1670)*FRONTEND_SCALE
OPTIONS_VIEW_H :: f32(1352)*FRONTEND_SCALE
OPTIONS_ROW_H :: f32(120)*FRONTEND_SCALE
options_popup: int = -1
options_scroll_arrow: int
Options_Kind :: enum {Label,Slider,Check,Radio,Dropdown,Button}
Options_Widget :: struct {kind: Options_Kind,id,choice: int,box: sdl.FRect,label: string}
Options_Layout :: struct {items: [dynamic]Options_Widget,height: f32}
options_contains :: proc(rect: sdl.FRect,x,y: f32) -> bool {return x>=rect.x && y>=rect.y && x<rect.x+rect.w && y<rect.y+rect.h}
options_ingame :: proc() -> bool {return game_started && paused && pause_menu_options_open}
options_pause_panel :: proc() -> sdl.FRect {
 size:=1648*FRONTEND_SCALE;return {(f32(WINDOW_W)-size)/2,(f32(WINDOW_H)-size)/2,size,size}
}
options_view :: proc() -> sdl.FRect {
 if options_ingame() {panel:=options_pause_panel();return {panel.x+150*FRONTEND_SCALE,panel.y+230*FRONTEND_SCALE,1350*FRONTEND_SCALE,1162*FRONTEND_SCALE}}
 return {OPTIONS_VIEW_X,OPTIONS_VIEW_Y,OPTIONS_VIEW_W,OPTIONS_VIEW_H}
}
options_add :: proc(l: ^Options_Layout,kind: Options_Kind,id,choice: int,x,y,w,h: f32,label: string="") {
 view:=options_view();append(&l.items,Options_Widget{kind,id,choice,{view.x+x*FRONTEND_SCALE,view.y+y*FRONTEND_SCALE-options_scroll_offset,w*FRONTEND_SCALE,h*FRONTEND_SCALE},label})
}
options_layout :: proc() -> Options_Layout {
 l:=Options_Layout{items=make([dynamic]Options_Widget,0,48,context.temp_allocator)}
 width:=options_view().w/FRONTEND_SCALE-72;y:=f32(0)
 options_add(&l,.Label,18,0,0,y,width,90,"Graphics");y+=94
 options_add(&l,.Radio,18,0,0,y,width/2,120,"HD")
 options_add(&l,.Radio,18,1,width/2,y,width/2,120,"Classic");y+=248
	options_add(&l,.Label,21,0,0,y,width,90,"Keyboard Hotkeys");y+=94
	options_add(&l,.Button,21,0,0,y,width,120,"Edit Hotkeys...");y+=160
 // Preserve the original control order and native 90/120px row heights.
 for id in ([3]int{0,1,2}) {
  key:=[3]string{"options_speed","menu_options_music_volume","menu_options_sound_effect_volume"}
  fallback:=[3]string{"Game Speed","Music Volume","Sound Effect"}
  options_add(&l,.Label,id,0,0,y,width,120,custom_ui_label(key[id],fallback[id]));y+=124
  options_add(&l,.Slider,id,0,0,y,width,120);y+=124
 }
 options_add(&l,.Label,3,0,0,y,width,90,custom_ui_label("menu_options_musicversion_title","Music Version"));y+=94
 options_add(&l,.Check,3,0,0,y,width/2,120,custom_ui_label("menu_options_musicversion_remastered","Remastered"))
 options_add(&l,.Check,3,1,width/2,y,width/2,120,custom_ui_label("menu_options_musicversion_dos","Classic"));y+=248
 options_add(&l,.Label,4,0,0,y,width,90,custom_ui_label("option_display_mode","Display Mode"));y+=94
 options_add(&l,.Check,4,0,0,y,width/2,120,custom_ui_label("option_windowed","Windowed"))
 options_add(&l,.Check,4,1,width/2,y,width/2,120,custom_ui_label("option_full_screen","Full Screen"));y+=180
 options_add(&l,.Label,5,0,0,y,width,120,custom_ui_label("option_display_screen","Display Screen"));y+=124
 options_add(&l,.Dropdown,5,0,0,y,width/2,120);y+=150
 for id in ([2]int{6,8}) {
  options_add(&l,.Label,id,0,0,y,width,120,custom_ui_label("menu_options_mouse_scroll_speed" if id==6 else "menu_options_mouse_size","Mouse Scroll Speed" if id==6 else "Mouse Size"));y+=124
  options_add(&l,.Slider,id,0,0,y,width,120);y+=124
 }
 y+=120
 options_add(&l,.Label,14,0,0,y,width,90,custom_ui_label("menu_options_ui_scale","UI Scale"));y+=94
 options_add(&l,.Radio,14,0,0,y,width,120,custom_ui_label("menu_options_ui_scale_auto","Automatic"));y+=124
 options_add(&l,.Radio,14,1,0,y,width/2,120,custom_ui_label("menu_options_ui_scale_fixed","Fixed"))
 options_add(&l,.Slider,15,0,width/2,y,width/2,120);y+=124
 options_add(&l,.Radio,14,2,0,y,width,120,custom_ui_label("menu_options_ui_scale_classic","Classic"));y+=124
 options_add(&l,.Check,16,0,0,y,width,120,custom_ui_label("menu_options_ui_scale_aspect","Use Window Aspect Ratio"));y+=124
 options_add(&l,.Check,17,0,0,y,width,120,custom_ui_label("menu_options_pixel_ratio","Render using non-square pixels"));y+=248
 options_add(&l,.Label,9,0,0,y,width/2,120,custom_ui_label("menu_options_healthbar_show","Show Healthbars"));y+=124
 options_add(&l,.Dropdown,9,0,0,y,width/2,120);y+=124
 options_add(&l,.Label,10,0,0,y,width,90,custom_ui_label("menu_options_healthbar_location","Healthbar Location"));y+=94
 options_add(&l,.Check,10,0,0,y,width/2,120,custom_ui_label("menu_options_healthbar_location_above","Above"))
 options_add(&l,.Check,10,1,width/2,y,width/2,120,custom_ui_label("menu_options_healthbar_location_below","Below"));y+=248
 options_add(&l,.Label,11,0,0,y,width,90,custom_ui_label("menu_options_resourcebar_align_title","Resource Bar Alignment"));y+=94
 for choice in 0..<3 {
  keys:=[3]string{"menu_options_resourcebar_align_left","menu_options_resourcebar_align_center","menu_options_resourcebar_align_right"}
  labels:=[3]string{"Left","Center","Right"}
  options_add(&l,.Radio,11,choice,f32(choice)*width/3,y,width/3,120,custom_ui_label(keys[choice],labels[choice]))
 };y+=248
 options_add(&l,.Label,7,0,0,y,width,120,custom_ui_label("menu_options_keyboard_scroll_speed","Keyboard Scroll Speed"));y+=124
 options_add(&l,.Slider,7,0,0,y,width,120);y+=124
 options_add(&l,.Check,12,0,0,y,width,120,custom_ui_label("menu_options_mouse_trapped","Trap Mouse in Window"));y+=124
 options_add(&l,.Check,13,0,0,y,width,120,custom_ui_label("menu_options_hide_objectives","Hide Objectives HUD Display"));y+=124
 y+=124
 options_add(&l,.Label,19,0,0,y,width,90,"Default Game Installation");y+=94
 options_add(&l,.Label,19,0,0,y,width,120,installation_options_label());y+=124
 options_add(&l,.Button,19,0,0,y,width,120,"Choosing Folder..." if installation_options_choosing else "Change Installation Folder...");y+=124
 options_add(&l,.Label,19,0,0,y,width,120,"Applies after restarting the game.");y+=124
 if installation_options_status!="" {options_add(&l,.Label,19,0,0,y,width,120,installation_options_status);y+=124}
 l.height=y*FRONTEND_SCALE;return l
}
options_scroll_limit :: proc() -> f32 {return max(0,options_layout().height-options_view().h)}
options_selected :: proc(item: Options_Widget) -> bool {
 switch item.id {
 case 3:return music_classic==(item.choice==1)
 case 4:return window_fullscreen==(item.choice==1)
 case 10:return healthbar_above==(item.choice==0)
 case 11:return resourcebar_alignment==item.choice
 case 12:return mouse_trapped
 case 13:return hide_objectives
 case 14:return ui_scale_mode==item.choice
 case 16:return use_window_aspect
 case 17:return non_square_pixels
 case 18:return graphics_classic==(item.choice==1)
	case 20:return qwerty_hotkeys==(item.choice==1)
 };return false
}
options_disabled :: proc(id: int) -> bool {return id==15 && ui_scale_mode!=1 || id==10 && healthbar_mode==1 || id==0 && net_session_active || id==19 && installation_options_choosing}
options_slider_value :: proc(id: int) -> f32 {
 switch id {
 case 0:return clamp(f32(game_speed-1)/5,0,1)
 case 1:return music_volume
 case 2:return sfx_volume
 case 6:return f32(mouse_scroll_speed)/6
 case 7:return f32(keyboard_scroll_speed)/6
 case 8:return clamp(f32(mouse_size-15)/85,0,1)
 case 15:return clamp(f32(ui_scale_fixed-2)/7,0,1)
 };return 0
}
options_slider_rect :: proc(row: int) -> sdl.FRect {
 for item in options_layout().items {if item.kind==.Slider && item.id==row {return {item.box.x+44*FRONTEND_SCALE,item.box.y+50*FRONTEND_SCALE,item.box.w-88*FRONTEND_SCALE,20*FRONTEND_SCALE}}}
 return {}
}
draw_options_slider :: proc(r: ^sdl.Renderer,item: Options_Widget) {
 value:=options_slider_value(item.id);bar:=options_slider_rect(item.id);enabled:=!options_disabled(item.id)
 set_color(r,182 if enabled else 91,199 if enabled else 99,225 if enabled else 112);fill(r,bar.x,bar.y,bar.w,bar.h)
 set_color(r,59 if enabled else 29,61 if enabled else 30,72 if enabled else 36);fill(r,bar.x,bar.y,bar.w*value,bar.h)
 key:="scroll_slider_active" if options_slider_drag==item.id else "scroll_slider_hovered" if enabled && options_popup<0 && frontend_hover(r,item.box) else "scroll_slider"
 if !enabled {_=sdl.SetTextureColorMod(widget_sprites.texture,127,127,127)}
 draw_atlas_sprite(r,widget_sprites,key,bar.x+value*bar.w-44*FRONTEND_SCALE,item.box.y+16*FRONTEND_SCALE,88*FRONTEND_SCALE,88*FRONTEND_SCALE)
 if !enabled {_=sdl.SetTextureColorMod(widget_sprites.texture,255,255,255)}
}
options_health_label :: proc(choice: int) -> string {
 keys:=[3]string{"menu_options_healthbar_show_always","menu_options_healthbar_show_never","menu_options_healthbar_show_not_full"}
 values:=[3]string{"Always","Never","Only When Not Full"}
 return custom_ui_label(keys[clamp(choice,0,2)],values[clamp(choice,0,2)])
}
options_dropdown_bounds :: proc() -> sdl.FRect {
 for item in options_layout().items {if item.kind==.Dropdown && item.id==options_popup {return item.box}}
 return {}
}
options_popup_count :: proc() -> int {
 if options_popup==9 {return 3}
 count:i32;displays:=sdl.GetDisplays(&count);if displays!=nil {sdl.free(rawptr(displays))};return clamp(int(count),0,16)
}
options_popup_label :: proc(choice: int) -> string {
 if options_popup==9 {return options_health_label(choice)}
 count:i32;displays:=sdl.GetDisplays(&count);if displays==nil {return ""};defer sdl.free(rawptr(displays))
 if choice<0 || choice>=int(count) {return ""}
 name:=sdl.GetDisplayName(displays[choice]);return string(name) if name!=nil else fmt.tprintf("Display %d",choice+1)
}
options_popup_bounds :: proc() -> sdl.FRect {
 box:=options_dropdown_bounds();height:=f32(options_popup_count())*OPTIONS_ROW_H
 return {box.x,min(box.y+box.h,f32(WINDOW_H)-height-12),max(box.w,700*FRONTEND_SCALE),height}
}
options_back_rect :: proc() -> sdl.FRect {
 if options_ingame() {panel:=options_pause_panel();return {panel.x+150*FRONTEND_SCALE,panel.y+(1648-230)*FRONTEND_SCALE,1350*FRONTEND_SCALE,120*FRONTEND_SCALE}}
 return {328,1930*FRONTEND_SCALE,312,120*FRONTEND_SCALE}
}
draw_options_menu :: proc(r: ^sdl.Renderer) {
 if options_ingame() {
  panel:=options_pause_panel()
  _=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_BLEND);_=sdl.SetRenderDrawColor(r,0,0,0,112);fill(r,0,0,WINDOW_W,WINDOW_H);_=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_NONE)
  draw_atlas_sprite(r,frontend_sprites,"pause_bg_human" if campaign_race==0 else "pause_bg_orc",panel.x,panel.y,panel.w,panel.h)
  frontend_label(r,{panel.x,panel.y+70*FRONTEND_SCALE,panel.w,120*FRONTEND_SCALE},custom_ui_label("menu_opts","Options"),1)
 } else {
  set_color(r,12,18,29);_=sdl.RenderClear(r);draw_frontend_background(r,frontend_background)
  frontend_title(r,custom_ui_label("menu_opts","Options"))
  draw_ui_frame(r,frontend_sprites,"frame_paper01",960*FRONTEND_SCALE,350*FRONTEND_SCALE,1920*FRONTEND_SCALE,1530*FRONTEND_SCALE,100,FRONTEND_SCALE)
 }
 if options_scroll_arrow!=0 {arrow:=options_arrow_rect(options_scroll_arrow);if options_contains(arrow,ui_mouse_x,ui_mouse_y) {options_menu_scroll(-f32(options_scroll_arrow)*0.1)}}
 options_scroll_offset=clamp(options_scroll_offset,0,options_scroll_limit())
 layout:=options_layout();view:=options_view();clip:=frontend_clip_push(r,view)
 for item in layout.items {
  if item.box.y+item.box.h<view.y || item.box.y>view.y+view.h {continue}
  disabled:=options_disabled(item.id)
  switch item.kind {
  case .Button:ui_button(r,item.box.x,item.box.y,item.box.w,item.box.h,item.label)
  case .Label:frontend_label(r,item.box,item.label,0,false,127 if disabled else 255)
  case .Slider:draw_options_slider(r,item)
  case .Check,.Radio:
   selected:=options_selected(item);hover:=!disabled && options_popup<0 && frontend_hover(r,item.box)
   key:="check" if item.kind==.Check else "radio"
   if selected {key=fmt.tprintf("%s_enabled",key)}
   if hover {key=fmt.tprintf("%s_hovered",key)}
   if disabled {_=sdl.SetTextureColorMod(widget_sprites.texture,127,127,127)}
   draw_atlas_sprite(r,widget_sprites,key,item.box.x,item.box.y+16*FRONTEND_SCALE,88*FRONTEND_SCALE,88*FRONTEND_SCALE)
   if disabled {_=sdl.SetTextureColorMod(widget_sprites.texture,255,255,255)}
   frontend_label(r,{item.box.x+100*FRONTEND_SCALE,item.box.y,item.box.w-104*FRONTEND_SCALE,item.box.h},item.label,0,false,110 if disabled else 220)
  case .Dropdown:
   hover:=options_popup<0 && frontend_hover(r,item.box)
   draw_ui_frame_borders(r,widget_sprites,"dropdown_closed_hover" if hover else "dropdown_closed_default",item.box.x,item.box.y,item.box.w,item.box.h,21 if hover else 14,28 if hover else 14,96,15 if hover else 8,FRONTEND_SCALE)
   label:=options_health_label(healthbar_mode) if item.id==9 else options_display_label()
   frontend_label(r,{item.box.x+25*FRONTEND_SCALE,item.box.y,item.box.w-125*FRONTEND_SCALE,item.box.h},label,1,hover)
  }
 }
 frontend_clip_pop(r,clip)
 options_draw_scrollbar(r)
 back:=options_back_rect();ui_button(r,back.x,back.y,back.w,back.h,custom_ui_label("global_back","Back"))
 if options_popup>=0 {
  box:=options_popup_bounds();set_color(r,16,20,27);fill(r,box.x,box.y,box.w,box.h)
  for choice in 0..<options_popup_count() {
   row:=sdl.FRect{box.x,box.y+f32(choice)*OPTIONS_ROW_H,box.w,OPTIONS_ROW_H};hover:=frontend_hover(r,row)
   draw_ui_frame_borders(r,widget_sprites,"dropdown_open_hover" if hover else "dropdown_open_default",row.x,row.y,row.w,row.h,21 if hover else 14,28 if hover else 14,21 if hover else 14,15 if hover else 8,FRONTEND_SCALE)
   frontend_label(r,{row.x+8,row.y,row.w-16,row.h},options_popup_label(choice),1,hover)
  }
 }
}
options_menu_click :: proc(x,y: f32) {
 if options_popup>=0 {
  box:=options_popup_bounds()
  if options_contains(box,x,y) {choice:=clamp(int((y-box.y)/OPTIONS_ROW_H),0,max(0,options_popup_count()-1));if options_popup==9 {healthbar_mode=choice} else {move_window_to_display(choice)};save_preferences()}
  options_popup=-1;return
 }
 if options_contains(options_back_rect(),x,y) {options_back();return}
 if !options_contains(options_view(),x,y) {return}
 for item in options_layout().items {
  if !options_contains(item.box,x,y) || options_disabled(item.id) {continue}
  if item.kind==.Label {return}
  if item.kind==.Button {if item.id==21 {hotkeys_open()} else {installation_options_browse()};return}
  if item.kind==.Dropdown {options_popup=item.id;return}
  if item.kind==.Slider {options_slider_drag=item.id;options_set_slider(item.id,x);save_preferences();return}
  switch item.id {
  case 3:music_classic=!music_classic;set_campaign_music()
  case 4:
   wanted:=!window_fullscreen
   if game_window==nil || sdl.SetWindowFullscreen(game_window,wanted) {window_fullscreen=wanted}
  case 10:healthbar_above=!healthbar_above
  case 11:resourcebar_alignment=item.choice
  case 12:
   wanted:=!mouse_trapped
   if game_window==nil || sdl.SetWindowMouseGrab(game_window,wanted) {mouse_trapped=wanted}
  case 13:hide_objectives=!hide_objectives
  case 14:ui_scale_mode=item.choice
  case 16:use_window_aspect=!use_window_aspect;if game_window!=nil {_=sdl.SetWindowAspectRatio(game_window,16.0/9.0 if use_window_aspect else 0,16.0/9.0 if use_window_aspect else 0)}
  case 17:non_square_pixels=!non_square_pixels
  case 18:set_graphics_classic(item.choice==1)
	  case 20:qwerty_hotkeys=item.choice==1;hotkeys_preset(qwerty_hotkeys)
  }
  save_preferences();return
 }
}
options_back :: proc() {save_preferences();menu_page=0;pause_menu_options_open=false;options_popup=-1;options_scroll_offset=0;options_slider_drag=-1;options_scroll_drag=false;options_scroll_arrow=0}
options_menu_scroll :: proc(delta: f32) {options_popup=-1;options_scroll_offset=clamp(options_scroll_offset-delta*options_view().h*0.1,0,options_scroll_limit())}
options_menu_key :: proc(key: sdl.Scancode) -> bool {
 if key==.F5 && game_started {set_graphics_classic(!graphics_classic);return true}
 if key==.ESCAPE {if options_popup>=0 {options_popup=-1} else {options_back()};return true}
 if key==.F10 && game_started {options_back();paused=false;return true}
 if key==.PAGEUP {options_menu_scroll(9)} else if key==.PAGEDOWN {options_menu_scroll(-9)}
 else if key==.HOME {options_popup=-1;options_scroll_offset=0} else if key==.END {options_popup=-1;options_scroll_offset=options_scroll_limit()}
 return true
}
options_arrow_rect :: proc(direction: int) -> sdl.FRect {view:=options_view();return {view.x+view.w-72*FRONTEND_SCALE,view.y if direction<0 else view.y+view.h-72*FRONTEND_SCALE,72*FRONTEND_SCALE,72*FRONTEND_SCALE}}
options_scroll_track_rect :: proc() -> sdl.FRect {view:=options_view();return {view.x+view.w-72*FRONTEND_SCALE,view.y+72*FRONTEND_SCALE,72*FRONTEND_SCALE,view.h-144*FRONTEND_SCALE}}
options_scroll_thumb_rect :: proc() -> sdl.FRect {
 track:=options_scroll_track_rect();height:=max(90*FRONTEND_SCALE,track.h*options_view().h/(options_scroll_limit()+options_view().h))
 return {track.x,track.y+(track.h-height)*options_scroll_offset/max(1,options_scroll_limit()),track.w,height}
}
options_draw_scrollbar :: proc(r: ^sdl.Renderer) {
 for direction in ([2]int{-1,1}) {
  rect:=options_arrow_rect(direction);hover:=frontend_hover(r,rect);key:="scroll_up" if direction<0 else "scroll_down"
  if hover {key=fmt.tprintf("%s_%s",key,"active" if options_scroll_arrow==direction else "hovered")}
  draw_atlas_sprite(r,widget_sprites,key,rect.x,rect.y,rect.w,rect.h)
 }
 track:=options_scroll_track_rect();thumb:=options_scroll_thumb_rect();hover:=frontend_hover(r,thumb)
 draw_ui_frame_borders(r,widget_sprites,"scroll_v",track.x,track.y,track.w,track.h,0,15,0,20,FRONTEND_SCALE)
 draw_ui_frame_borders(r,widget_sprites,"scrollbar_cursor_active" if options_scroll_drag else "scrollbar_cursor_hovered" if hover else "scrollbar_cursor",thumb.x,thumb.y,thumb.w,thumb.h,0,45,0,45,FRONTEND_SCALE)
}
options_scroll_start :: proc(x,y: f32) -> bool {
 if menu_page!=5 || options_popup>=0 {return false}
 for direction in ([2]int{-1,1}) {if options_contains(options_arrow_rect(direction),x,y) {options_scroll_arrow=direction;options_menu_scroll(-f32(direction));return true}}
 track:=options_scroll_track_rect();if !options_contains(track,x,y) {return false}
 thumb:=options_scroll_thumb_rect();options_scroll_drag=true
 options_scroll_grab_offset=y-thumb.y if options_contains(thumb,x,y) else thumb.h/2
 options_scroll_drag_to(y);return true
}
options_scroll_drag_to :: proc(y: f32) {
 if !options_scroll_drag {return};track:=options_scroll_track_rect();thumb:=options_scroll_thumb_rect();travel:=track.h-thumb.h
 if travel>0 {options_scroll_offset=clamp((y-options_scroll_grab_offset-track.y)/travel,0,1)*options_scroll_limit()}
}
