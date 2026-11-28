package warcraft1

import "core:fmt"
import "core:math"
import "core:strings"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

// Original entity UI records at 0070e058: portrait ID and meter flag.
NATIVE_HUD_PORTRAITS := [52]int{0,1,4,5,6,7,8,9,10,11,2,3,12,13,54,53,10,56,55,44,44,45,46,47,48,58,49,50,51,44,44,52,14,15,16,17,28,29,18,19,20,21,22,23,24,25,26,27,31,32,30,26}
NATIVE_HUD_METER := [52]bool{10=true,11=true,12=true,13=true,21=true,24=true,26=true,28=true,31=true}

HUD_GRID_SCALE: f32 = 3
hud_text: ^ttf.Text
hud_fonts: [65]^ttf.Font

hud_update_layout :: proc() {
 // 004bc390 chooses an integer fit for Automatic, caps Fixed at that fit,
 // and uses a fractional fit for Classic. 0050-era video setup passes a
 // 240-unit GUI base height to 004a0ff0. Frontend scale stays independent.
 density:=f32(1)
 if game_window!=nil {
  pixels_w,pixels_h:i32
  if sdl.GetWindowSizeInPixels(game_window,&pixels_w,&pixels_h) && pixels_w>0 && pixels_h>0 {density=min(f32(pixels_w)/WINDOW_W,f32(pixels_h)/WINDOW_H)}
 }
 fit:=f32(WINDOW_H)*density/240
 scale:=max(1,f32(math.floor(fit)))
 if ui_scale_mode==1 {scale=min(scale,f32(clamp(ui_scale_fixed,2,9)))}
 if ui_scale_mode==2 {scale=fit}
 scale/=density
 HUD_GRID_SCALE=scale
 old_width:=WORLD_W;HUD_W=int(110*scale);WORLD_W=WINDOW_W-HUD_W
 if game_started && old_width!=WORLD_W {camera_x=clamp(camera_x+f32(old_width-WORLD_W)/2,0,f32(MAP_W*TILE-WORLD_W))}
 COMMAND_GRID_X=7*scale;COMMAND_GRID_Y=165*scale
 COMMAND_GRID_CELL_W=31*scale;COMMAND_GRID_CELL_H=24*scale
 COMMAND_GRID_STEP_X=31*scale;COMMAND_GRID_STEP_Y=23*scale
}
hud_rect :: proc(x,y,w,h: f32) -> sdl.FRect {s:=HUD_GRID_SCALE;return {x*s,y*s,w*s,h*s}}
hud_menu_rect :: proc() -> sdl.FRect {return hud_rect(21,1,64,11)}
hud_minimap_rect :: proc() -> sdl.FRect {return hud_rect(21,13,64,64)}
hud_prepare_text :: proc(size: f32=9) -> ^ttf.Text {
 pixels:=clamp(int(size*HUD_GRID_SCALE+0.5),6,64)
 if hud_fonts[pixels]==nil {
  path,_:=strings.clone_to_cstring(fmt.tprintf("%sfonts/BLQ55.ttf",DATA_DIR),context.temp_allocator)
  hud_fonts[pixels]=ttf.OpenFont(path,f32(pixels))
 }
 if hud_fonts[pixels]==nil || text_engine==nil {return nil}
 if hud_text==nil {hud_text=ttf.CreateText(text_engine,hud_fonts[pixels],"",0)}
 if hud_text!=nil {_=ttf.SetTextFont(hud_text,hud_fonts[pixels])}
 return hud_text
}
hud_label :: proc(r: ^sdl.Renderer,box: sdl.FRect,value: string,size: f32=9,align:int=0) {
 object:=hud_prepare_text(size);if object==nil || value=="" {return}
 c,_:=strings.clone_to_cstring(value,context.temp_allocator);_=ttf.SetTextString(object,c,0)
 w,h:i32;_=ttf.GetTextSize(object,&w,&h)
 x:=box.x;if align==1 {x+=(box.w-f32(w))/2} else if align==2 {x+=box.w-f32(w)}
 y:=box.y+(box.h-f32(h))/2
 clip:=frontend_clip_push(r,box);defer frontend_clip_pop(r,clip)
 _=ttf.SetTextColor(object,0,0,0,255);_=ttf.DrawRendererText(object,x+0.75*HUD_GRID_SCALE,y+0.75*HUD_GRID_SCALE)
 _=ttf.SetTextColor(object,255,255,255,255);_=ttf.DrawRendererText(object,x,y)
}
hud_wrap_lines :: proc(value:string,width:f32,size:f32=9) -> []string {
 lines:=make([dynamic]string,0,8,context.temp_allocator);object:=hud_prepare_text(size)
 line:="";at:=0
 for at<len(value) {
  if value[at]=='\n' {if line!="" {append(&lines,line);line=""};at+=1;continue}
  if value[at]==' ' || value[at]=='\r' {at+=1;continue}
  end:=at;for end<len(value) && value[end]!=' ' && value[end]!='\n' && value[end]!='\r' {end+=1}
  word:=value[at:end];candidate:=word if line=="" else fmt.tprintf("%s %s",line,word)
  if line!="" && campaign_text_width(object,candidate)>width {append(&lines,line);line=word} else {line=candidate}
  at=end
 }
 if line!="" {append(&lines,line)}
 return lines[:]
}
hud_destroy :: proc() {
 if hud_text!=nil {ttf.DestroyText(hud_text);hud_text=nil}
 for &font in hud_fonts {if font!=nil {ttf.CloseFont(font);font=nil}}
}

// The original converts HD art dimensions to HUD units by integer division
// by nine (004cfc40), then tiles and crops each section (004cf4c0).
hud_art_size :: proc(atlas:Sprite_Atlas,key:string) -> (f32,f32) {
 frame:=atlas.frames[key];divisor:=f32(1) if graphics_classic else 9
 return f32(int(frame.w/divisor))*HUD_GRID_SCALE,f32(int(frame.h/divisor))*HUD_GRID_SCALE
}
hud_tile_art :: proc(r:^sdl.Renderer,atlas:Sprite_Atlas,key:string,box:sdl.FRect,horizontal:bool=false) {
 w,h:=hud_art_size(atlas,key);if w<=0 || h<=0 || box.w<=0 || box.h<=0 {return}
 clip:=frontend_clip_push(r,box);defer frontend_clip_pop(r,clip)
 at:=f32(0);limit:=box.w if horizontal else box.h
 for at<limit {
  draw_atlas_sprite(r,atlas,key,box.x+at if horizontal else box.x,box.y if horizontal else box.y+at,w,h)
  at+=w if horizontal else h
 }
}
draw_hud_background :: proc(r:^sdl.Renderer) {
 atlas:=graphics_faction_hud(campaign_race)
 tw,th:=hud_art_size(atlas,"TopLeft");bw,bh:=hud_art_size(atlas,"BottomLeft")
 draw_atlas_sprite(r,atlas,"TopLeft",0,0,tw,th)
 hud_tile_art(r,atlas,"TileableLeft",{0,th,tw,max(0,f32(WINDOW_H)-th)})
 draw_atlas_sprite(r,atlas,"BottomLeft",0,f32(WINDOW_H)-bh,bw,bh)
 // Classic has the complete surrounding frame; HD deliberately supplies
 // only left sections. Respect the atlas rather than inventing missing art.
 rw,rh:=hud_art_size(atlas,"TopRight")
 draw_atlas_sprite(r,atlas,"TopRight",f32(WINDOW_W)-rw,0,rw,rh)
 rbw,rbh:=hud_art_size(atlas,"BottomRight")
 draw_atlas_sprite(r,atlas,"BottomRight",f32(WINDOW_W)-rbw,f32(WINDOW_H)-rbh,rbw,rbh)
 sidew,_:=hud_art_size(atlas,"Right")
 hud_tile_art(r,atlas,"Right",{f32(WINDOW_W)-sidew,rh,sidew,max(0,f32(WINDOW_H)-rh-rbh)})
 _,bottomh:=hud_art_size(atlas,"Bottom")
 hud_tile_art(r,atlas,"Top",{tw,0,max(0,f32(WINDOW_W)-tw-rw),rh},true)
 hud_tile_art(r,atlas,"Bottom",{bw,f32(WINDOW_H)-bottomh,max(0,f32(WINDOW_W)-bw-rbw),bottomh},true)
 box:=hud_menu_rect();widgets:=graphics_widgets();hover:=frontend_hover(r,box)
 key:="menu_hovered" if hover else "menu"
 if _,ok:=widgets.frames[key];!ok {key="menu"}
 border:=f32(2) if graphics_classic else 18
 draw_ui_frame(r,widgets,key,box.x,box.y,box.w,box.h,border,HUD_GRID_SCALE if graphics_classic else HUD_GRID_SCALE/9)
 hud_label(r,box,custom_ui_label("hud_menu","Menu"),9,1)
 draw_graphics_toggle(r)
}
mission_objective_lines :: proc() -> []string {
 values:=make([dynamic]string,0,4,context.temp_allocator)
 if custom_game_active {
  append(&values,custom_ui_label("menu_game_objectives_destroy_enemy_town","Destroy enemy town"));return values[:]
 }
 // 00517350 enumerates localized rows until the next key is absent.
 for i in 1..<32 {
  value,ok:=campaign_texts[fmt.tprintf("%s_%d_objectives_%d",race_name(campaign_race),campaign_number,i)]
  if !ok || value=="" {break};append(&values,value)
 }
 return values[:]
}
draw_hud_objectives :: proc(r:^sdl.Renderer) {
 if hide_objectives || net_session_active {return}
 s:=HUD_GRID_SCALE;width:=120*s
 lines:=make([dynamic]string,0,8,context.temp_allocator)
 for value in mission_objective_lines() {append(&lines,..hud_wrap_lines(value,width))}
 if len(lines)==0 {return}
 box:=hud_rect(115,17,120,f32(len(lines)*12))
 clip:=frontend_clip_push(r,box);defer frontend_clip_pop(r,clip)
 _=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_BLEND);_=sdl.SetRenderDrawColor(r,0,0,0,63);fill(r,box.x,box.y,box.w,box.h);_=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_NONE)
 for value,i in lines {hud_label(r,{box.x,box.y+f32(i)*12*s,width,12*s},value)}
}
draw_hud_resources :: proc(r:^sdl.Renderer) {
 s:=HUD_GRID_SCALE;area_x:=110*s;area_w:=f32(WINDOW_W)-118*s
 offset:=f32(0);if resourcebar_alignment==1 {offset=(area_w-162*s)/2} else if resourcebar_alignment==2 {offset=area_w-162*s}
 for value,i in ([3]int{player_gold,player_wood,network_population_used(local_player_team)}) {
  x:=area_x+offset+f32(i)*54*s
  draw_atlas_sprite(r,graphics_widgets(),fmt.tprintf("icons_%d",i),x,0,16*s,10*s)
  text:=fmt.tprintf("%d",value) if i<2 else fmt.tprintf("%d/%d",value,network_population_limit(local_player_team))
  hud_label(r,{x+16*s,0,38*s,10*s},text)
 }
}

hud_portrait :: proc(r:^sdl.Renderer,box:sdl.FRect,kind:int,team:u8=255) {
 s:=HUD_GRID_SCALE;index:=portrait_for_kind(kind)
 if index>=0 {graphics_draw_team_sprite(r,graphics_portraits(),graphics_portrait_key(index),team,{box.x+s,box.y+2*s,box.w-2*s,box.h-4*s})}
 key:="portrait_frame_cropped" if graphics_classic && box.w<24*s else "portrait_frame"
 divisor:=f32(1) if graphics_classic else 9
 draw_ui_frame_borders(r,graphics_widgets(),key,box.x,box.y,box.w,box.h,divisor,divisor,divisor,3*divisor,s/divisor)
}
draw_hud_selection :: proc(r:^sdl.Renderer) {
 selection:=native_selected_entity_order()
 if len(selection)>1 {draw_selection_group_panel(r,selection[:]);return}
 if len(selection)==0 {return}
 entity:=selection[0];kind:=-1;training_kind:=-1;hp,maximum,meter:f32;progress:=f32(-1);gold:=0;team:=u8(255)
 switch entity.kind {
 case .Unit:
  if entity.index<0 || entity.index>=len(units) {return}
  u:=units[entity.index];kind,hp,maximum,meter=u.kind,u.health,u.max_health,u.mana;team=u.team
  if u.wall_construction.counter.active {progress=native_production_percent(u.wall_construction.counter)}
 case .Building:
  if entity.index<0 || entity.index>=len(buildings) {return}
  b:=buildings[entity.index];kind,hp,maximum=b.kind,b.health,b.max_health;team=b.team
  if b.constructing {progress=clamp(100*f32(b.build_progress)/f32(max(1,int(ORIGINAL_BUILD_TICKS[b.kind]))),0,100)}
  else if b.wall_construction.active {progress=native_production_percent(b.wall_construction.counter)}
  else if b.research!="" {progress=native_production_percent(b.research_counter)}
  else if len(b.queue)>0 {progress=native_production_percent(b.training_counter);training_kind=b.queue[0]}
 case .Mine:
  if entity.index<0 || entity.index>=len(mines) {return}
  m:=mines[entity.index];kind,hp,maximum,gold=50,m.health,m.max_health,m.gold
 case .None:return
 }
 if kind<0 {return}
 s:=HUD_GRID_SCALE
 if graphics_classic {draw_atlas_sprite(r,graphics_widgets(),"portrait_border",8*s,89*s,91*s,55*s)}
 hud_portrait(r,hud_rect(11,92,29,23),kind,team)
 if kind<len(NATIVE_HUD_METER) && NATIVE_HUD_METER[kind] {
  magic:=kind>=10 && kind<=13
  hud_label(r,hud_rect(42,92,29,5),custom_ui_label("stat_magic" if magic else "stat_summon","Magic" if magic else "Summon"),6)
  draw_native_health_bar(r,42*s,97*s,29*s,7*s,meter,255,"portrait_magic_cursor" if magic else "portrait_summon_cursor")
 }
 hud_label(r,hud_rect(42,103,29,5),custom_ui_label("stat_hp","HP"),6)
 draw_native_health_bar(r,42*s,108*s,29*s,7*s,hp,maximum,hp_style_cursor(hp,maximum))
 hud_label(r,hud_rect(11,115,85,8),native_entity_name(kind),9)
 if kind==32 || kind==33 {
  hud_label(r,hud_rect(11,123,85,6),custom_ui_label("stat_food_title","Food Usage"),6)
  hud_label(r,hud_rect(19,129,77,6),fmt.tprintf(custom_ui_label("stat_food_grown","Grown %d"),network_population_limit(local_player_team)),6)
  hud_label(r,hud_rect(19,135,77,6),fmt.tprintf(custom_ui_label("stat_food_used","Used %d"),network_population_used(local_player_team)),6)
 }
 if kind==50 {
  hud_label(r,hud_rect(11,123,85,6),custom_ui_label("stat_gold_title","Gold Left"),6)
  hud_label(r,hud_rect(19,129,77,6),fmt.tprintf(custom_ui_label("stat_gold_remaining","%d"),gold),6)
 }
 if training_kind>=0 && training_kind<14 {
  hud_portrait(r,hud_rect(11,122,24,20),training_kind,team)
  hud_label(r,hud_rect(38,123,58,6),custom_ui_label("stat_training","Training"),6)
  hud_label(r,hud_rect(38,130,58,9),native_entity_name(training_kind),7)
 }
 if progress>=0 {
  box:=hud_rect(8,145,91,11);atlas:=graphics_widgets();factor:=f32(1) if graphics_classic else 9
  draw_ui_frame_borders(r,atlas,"portrait_complete",box.x,box.y,box.w,box.h,2*factor,2*factor,2*factor,4*factor,s/factor)
  draw_atlas_sprite(r,atlas,"portrait_hp_green_cursor",box.x+2*s,box.y+2*s,87*s*clamp(progress/100,0,1),5*s)
  hud_label(r,hud_rect(8,145,91,9),custom_ui_label("stat_complete","% Complete"),6,1)
 }
}
