package warcraft2

import "core:fmt"
import "core:strings"
import "core:os"
import "core:encoding/json"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

Game_Menu_Action :: enum { NONE, RESUME, SAVE, LOAD, RESTART, RETURN_TO_MENU, SPEED, HOTKEYS, SETTINGS, NAVIGATE, TEST_SFX, SURRENDER, EXIT_PROGRAM, RETURN_TO_LOBBY }
Game_Menu_Page :: enum { MAIN, OPTIONS, SOUND, SPEEDS, PREFERENCES, HELP, OBJECTIVES, END_SCENARIO, SAVE, LOAD, CONFIRM_QUIT, CONFIRM_RESTART, GAMEPLAY, CONFIRM_SURRENDER, CONFIRM_EXIT, CONFIRM_LOBBY }
Game_Menu_Text :: struct {hash:u64,label:Frontend_Label}
Game_Menu :: struct {
 open,confirm_return:bool,
 frontend,transform_scroll,drawing_button:bool,
 page:Game_Menu_Page,
 widgets,graphics:Frontend_Sprite_Atlas,
 font,render_font:^ttf.Font,
 text:[40]Game_Menu_Text,
 objectives:Frontend_Label,
 tips:[64]string,
 tip:Frontend_Label,
 tip_loaded:int,
 tip_count,tip_index:int,
 status:string,
 settings,draft:Game_Settings,
 slider:int,
 scroll:f32,
 scroll_drag,dropdown,mouse_size_drag:bool,
 orc,online:bool,
 observer,replay,finished:bool,
 display_names:[16]string,
 display_count,current_display,dropdown_first:int,
 saves:Save_Browser,
}
GAME_MENU_HUD_BUTTON :: sdl.FRect{74,0,122,36}
GAME_PAUSE_HUD_BUTTON :: sdl.FRect{196,0,122,36}
GAME_GRAPHICS_HUD_BUTTON :: sdl.FRect{2,0,72,36}
Hud_Top_Action :: enum { NONE, GRAPHICS, MENU, PAUSE }
game_hud_top_action :: proc(x,y:f32) -> Hud_Top_Action {
 if game_menu_contains(GAME_GRAPHICS_HUD_BUTTON,x,y) {return .GRAPHICS}
 if game_menu_contains(GAME_MENU_HUD_BUTTON,x,y) {return .MENU}
 if game_menu_contains(GAME_PAUSE_HUD_BUTTON,x,y) {return .PAUSE}
 return .NONE
}
GAME_MENU_PANEL :: sdl.FRect{533.333,140,549.333,549.333}
// Canonical child coordinates are recovered from the installed gamemenu.bin,
// options.bin, snd_dlg.bin, spd_dlg.bin and objctdlg.bin (86-byte records).
game_menu_rect :: proc(x,y,w,h:f32) -> sdl.FRect {return {GAME_MENU_PANEL.x+x*2,GAME_MENU_PANEL.y+y*2,w*2,h*2}}
game_menu_contains :: proc(r:sdl.FRect,x,y:f32) -> bool {return x>=r.x && x<r.x+r.w && y>=r.y && y<r.y+r.h}
// Measured from twitchtutorial.mov 15:30 / 18:40: an 824-pixel square
// pause background at 1920x1080, with 672x48 menu rows. The center tracks
// the battlefield when Arena's sidebar differs from the reference viewport.
game_menu_button :: proc(index:int) -> sdl.FRect {
 p:=GAME_MENU_PANEL
 if index==0 {return {p.x+50.667,p.y+80,221.333,32}}
 if index==1 {return {p.x+277.333,p.y+80,221.333,32}}
 return {p.x+50.667,p.y+120+f32(index-2)*40,448,32}
}
game_menu_option_button :: proc(index:int) -> sdl.FRect {p:=GAME_MENU_PANEL;return {p.x+50.667,p.y+80+f32(index)*53.333,448,44}}
game_menu_back_rect :: proc() -> sdl.FRect {p:=GAME_MENU_PANEL;return {p.x+50.667,p.y+476,448,32}}
game_menu_ok_rect :: proc(ok:bool) -> sdl.FRect {p:=GAME_MENU_PANEL;return {p.x+277.333 if ok else p.x+50.667,p.y+476,221.333,32}}
game_menu_slider_rect :: proc(page:Game_Menu_Page,index:int) -> sdl.FRect {
 p:=GAME_MENU_PANEL
 return {p.x+60,p.y+120+f32(index)*(64 if page==.SOUND else 64),400,28}
}
game_menu_speed_button :: proc(index:int) -> sdl.FRect {r:=game_menu_slider_rect(.SPEEDS,0);r.x+=f32(index)*r.w/7;r.w/=7;return r}
game_menu_open :: proc(menu:^Game_Menu,settings:Game_Settings) {menu.open=true;menu.page=.MAIN;menu.confirm_return=false;menu.status="";menu.slider=0;menu.settings=settings;menu.draft=settings;menu.scroll=0;menu.scroll_drag=false;menu.dropdown=false;menu.mouse_size_drag=false}
game_menu_create :: proc(renderer:^sdl.Renderer,data_dir:string,orc:bool=false,campaign_kind:int=-1,mission:int=0) -> (Game_Menu,bool) {
 menu:=Game_Menu{tip_loaded=-1,orc=orc,settings=game_settings_load(game_settings_path())};menu.draft=menu.settings
 menu.widgets=frontend_load_sprite_atlas(renderer,data_dir,"Modern_Widgets_Orc" if orc else "Modern_Widgets_Human")
 menu.graphics=frontend_load_sprite_atlas(renderer,data_dir,"Modern_Graphics")
 font_path,_:=strings.clone_to_cstring(fmt.tprintf("%s/Font/BLQ55.ttf",data_dir),context.temp_allocator)
 menu.font=ttf.OpenFont(font_path,22);menu.render_font=ttf.OpenFont(font_path,88)
 if menu.font==nil || menu.render_font==nil || menu.widgets.texture==nil || menu.graphics.texture==nil {game_menu_destroy(&menu);return {},false}
 game_menu_read_displays(&menu,sdl.GetRenderWindow(renderer))
 objectives:="Destroy your enemies."
 raw,e:=os.read_entire_file(fmt.tprintf("%s/Strings/enUS.json",data_dir),context.temp_allocator)
 if e==nil {locale:map[string]string;if json.unmarshal(raw,&locale,allocator=context.temp_allocator)==nil {
  key:=fmt.tprintf("%s_%d_objectives",frontend_campaign_prefix(campaign_kind),mission)
  if text,ok:=locale[key];campaign_kind>=0 && ok {objectives=text}
  for i in 1..=64 {if tip,ok:=locale[fmt.tprintf("tips_%d",i)];ok {menu.tips[menu.tip_count]=strings.clone(tip);menu.tip_count+=1}}
 }}
 menu.objectives=frontend_label_create_wrapped(renderer,menu.render_font,objectives,1632,{220,220,220,255})
 menu.objectives.w/=4;menu.objectives.h/=4;if menu.objectives.texture!=nil {_=sdl.SetTextureScaleMode(menu.objectives.texture,.LINEAR)}
 return menu,true
}
game_menu_destroy :: proc(menu:^Game_Menu) {
 for name in menu.display_names {delete(name)}
 save_browser_destroy(&menu.saves)
 for &text in menu.text {frontend_label_destroy(&text.label)}
 for tip in menu.tips {delete(tip)}
 frontend_label_destroy(&menu.tip)
 frontend_label_destroy(&menu.objectives)
 if menu.font!=nil {ttf.CloseFont(menu.font)}
 if menu.render_font!=nil {ttf.CloseFont(menu.render_font)}
 frontend_destroy_sprite_atlas(&menu.widgets);frontend_destroy_sprite_atlas(&menu.graphics);menu^={}
}
game_menu_apply_preferences :: proc(menu:^Game_Menu,settings:^Game_Settings,audio:^Game_Audio,window:^sdl.Window,hd:^bool,hud:^Game_Hud) {
 if menu.online {menu.settings.game_speed=settings.game_speed}
 if menu.settings.qwerty_hotkeys!=settings.qwerty_hotkeys {hotkeys_preset(menu.settings.qwerty_hotkeys)}
 previous:=settings^;settings^=menu.settings;menu.draft=settings^
 game_audio_apply_settings(audio,settings^)
 hd^=!settings.classic_graphics
 if !game_settings_apply_window(window,settings,previous) {menu.status="Could not apply display settings."}
 menu.settings=settings^;menu.draft=settings^
 _=sdl.SetWindowMouseGrab(window,settings.trap_mouse)
 hud.preferences=settings^
 hud.hide_minimap_terrain=settings.hide_minimap_terrain;hud.minimap_tile_hash=0
 if !game_settings_save(game_settings_path(),settings^) {menu.status="Could not save preferences."}
}
game_menu_previous :: proc(menu:^Game_Menu) {
 menu.slider=0;menu.scroll=0;menu.scroll_drag=false;menu.dropdown=false;menu.mouse_size_drag=false;menu.confirm_return=false;menu.status=""
 #partial switch menu.page {
 case .SOUND,.SPEEDS,.PREFERENCES,.GAMEPLAY:menu.page=.OPTIONS;menu.draft=menu.settings
 case .CONFIRM_QUIT,.CONFIRM_RESTART,.CONFIRM_SURRENDER,.CONFIRM_EXIT,.CONFIRM_LOBBY:menu.page=.END_SCENARIO
 case:menu.page=.MAIN
 }
}
game_menu_slider_value :: proc(menu:^Game_Menu,index:int) -> int {
 if menu.page==.SOUND {return menu.draft.music_volume if index==0 else menu.draft.sfx_volume}
 switch index {case 0:return menu.draft.game_speed;case 1:return menu.draft.mouse_scroll;case:return menu.draft.key_scroll}
}
game_menu_set_slider :: proc(menu:^Game_Menu,index:int,x:f32) {
 r:=game_menu_slider_rect(menu.page,index);maximum:=100 if menu.page==.SOUND else 6
 value:=clamp(int((x-r.x)/r.w*f32(maximum)+0.5),0,maximum)
 if menu.page==.SOUND {if index==0 {menu.draft.music_volume=value} else {menu.draft.sfx_volume=value}}
 else {switch index {case 0:menu.draft.game_speed=value;case 1:menu.draft.mouse_scroll=value;case:menu.draft.key_scroll=value}}
}
// Every event remains modal, including wheel, mouse-up and targeting hotkeys.
game_menu_event :: proc(menu:^Game_Menu,event:sdl.Event,speed:int) -> (Game_Menu_Action,int) {
 if menu.page==.SAVE || menu.page==.LOAD {return game_menu_save_event(menu,event,speed)}
 if handled,action:=game_menu_scroll_event(menu,event);handled {return action,speed}
 if event.type==.MOUSE_BUTTON_UP {menu.slider=0;return .NONE,speed}
 if event.type==.MOUSE_MOTION && menu.slider>0 {game_menu_set_slider(menu,menu.slider-1,event.motion.x);return .NONE,speed}
 choice:=-999
 if event.type==.KEY_DOWN {
  if event.key.repeat {return .NONE,speed}
  key:=event.key.scancode
  if key==.F10 {return .RESUME,speed}
  if key==.ESCAPE {if menu.page==.MAIN {return .RESUME,speed};game_menu_previous(menu);return .NAVIGATE,speed}
  if key==.RETURN {choice=-2;if menu.page==.MAIN {return .RESUME,speed}}
  if menu.page==.MAIN {
   #partial switch key {case .F11:choice=1;case .F12:choice=2;case .F5:choice=3;case .F1:choice=4;case .O:choice=5;case .E:choice=6;case:}
  } else if menu.page==.OPTIONS {
   #partial switch key {case .F7:choice=1;case .F8:choice=2;case .F9:choice=3;case:}
  } else if menu.page==.END_SCENARIO {if key==.R {choice=1};if key==.S {choice=2};if key==.Q {choice=3};if key==.X {choice=4}}
  else if game_menu_end_confirmation(menu.page) {
   if key==.S && menu.page==.CONFIRM_SURRENDER || key==.X && menu.page==.CONFIRM_EXIT || key==.Q && menu.page==.CONFIRM_QUIT || key==.R && (menu.page==.CONFIRM_RESTART || menu.page==.CONFIRM_LOBBY) {choice=-2}
  }
  if delta:=game_speed_key_delta(event.key.key);delta!=0 {
   if menu.page==.SPEEDS && !menu.online {menu.draft.game_speed=game_speed_step(menu.draft.game_speed,delta);return .NAVIGATE,speed}
   if menu.page==.MAIN {return .SPEED,game_speed_step(speed,delta)}
  }
 } else if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
  x,y:=event.button.x,event.button.y
  if game_menu_contains(game_menu_back_rect(),x,y) {choice=-3}
  #partial switch menu.page {
  case .MAIN:for i in 0..<6 {if game_menu_contains(game_menu_button(i),x,y) {choice=i+1}}
  case .OPTIONS:for i in 0..<4 {if game_menu_contains(game_menu_option_button(i),x,y) {choice=i+1}}
  case .SOUND,.SPEEDS,.PREFERENCES,.GAMEPLAY:
   if game_menu_contains(game_menu_ok_rect(true),x,y) {choice=-2}
   if game_menu_contains(game_menu_ok_rect(false),x,y) {choice=-3}
   if menu.page==.SOUND || menu.page==.SPEEDS {
    for i in 0..<(2 if menu.page==.SOUND else 3) {if game_menu_contains(game_menu_slider_rect(menu.page,i),x,y) {if menu.online && menu.page==.SPEEDS && i==0 {menu.status="The host controls game speed.";return .NAVIGATE,speed};menu.slider=i+1;game_menu_set_slider(menu,i,x);return .NAVIGATE,speed}}
   }
   if menu.page==.SOUND {
    if game_menu_contains({GAME_MENU_PANEL.x+50.667,GAME_MENU_PANEL.y+214,212,30},x,y) {menu.draft.classic_music=false;return .NAVIGATE,speed}
    if game_menu_contains({GAME_MENU_PANEL.x+274,GAME_MENU_PANEL.y+214,212,30},x,y) {menu.draft.classic_music=true;return .NAVIGATE,speed}
    if game_menu_contains({GAME_MENU_PANEL.x+50.667,GAME_MENU_PANEL.y+254,224,32},x,y) {return .TEST_SFX,speed}
   }
   if menu.page==.SOUND {for i in 0..<3 {if game_menu_contains({GAME_MENU_PANEL.x+50.667,GAME_MENU_PANEL.y+310+f32(i)*40,424,32},x,y) {
    switch i {case 0:menu.draft.unit_speech=!menu.draft.unit_speech;case 1:menu.draft.unit_acknowledgements=!menu.draft.unit_acknowledgements;case:menu.draft.building_sounds=!menu.draft.building_sounds};return .NAVIGATE,speed
   }}}

  case .HELP:
   if game_menu_contains(game_menu_ok_rect(false),x,y) {choice=1}
   if game_menu_contains(game_menu_ok_rect(true),x,y) {choice=-2}
   if game_menu_contains({GAME_MENU_PANEL.x+50.667,GAME_MENU_PANEL.y+380,424,32},x,y) {menu.settings.show_tips=!menu.settings.show_tips;return .SETTINGS,speed}
  case .END_SCENARIO:for i in 0..<4 {if game_menu_contains(game_menu_end_button(i),x,y) {choice=i+1}}
  case .CONFIRM_QUIT,.CONFIRM_RESTART,.CONFIRM_SURRENDER,.CONFIRM_EXIT,.CONFIRM_LOBBY:if game_menu_contains(game_menu_rect(16,108,224,28),x,y) {choice=-2}
  case:}
 } else {return .NONE,speed}
 if choice==-3 {if menu.page==.MAIN {return .RESUME,speed};game_menu_previous(menu);return .NAVIGATE,speed}
 #partial switch menu.page {
 case .MAIN:switch choice {case 1:if menu.online {return .NONE,speed};game_menu_save_open(menu,.SAVE);case 2:if menu.online {return .NONE,speed};game_menu_save_open(menu,.LOAD);case 3:menu.page=.OPTIONS;case 4:menu.page=.HELP;case 5:menu.page=.OBJECTIVES;case 6:menu.page=.END_SCENARIO;case:return .NONE,speed}
 case .OPTIONS:switch choice {case 1:menu.page=.SOUND;case 2:menu.page=.SPEEDS;case 3:menu.page=.PREFERENCES;case 4:menu.page=.GAMEPLAY;case:return .NONE,speed};menu.draft=menu.settings
 case .SOUND,.SPEEDS,.PREFERENCES,.GAMEPLAY:if choice==-2 {menu.settings=menu.draft;menu.page=.OPTIONS;menu.slider=0;return .SETTINGS,menu.settings.game_speed};return .NONE,speed
 case .HELP:if choice==1 {if menu.tip_count>0 {menu.tip_index=(menu.tip_index+1)%menu.tip_count};return .NAVIGATE,speed};if choice==-2 {return .RESUME,speed};return .NONE,speed
 case .END_SCENARIO:return game_menu_end_choose(menu,choice-1),speed
 case .CONFIRM_QUIT,.CONFIRM_RESTART,.CONFIRM_SURRENDER,.CONFIRM_EXIT,.CONFIRM_LOBBY:if choice==-2 {return game_menu_end_confirm_action(menu),speed};return .NONE,speed
 case:return .NONE,speed
 }
 return .NAVIGATE,speed
}

game_menu_text :: proc(renderer:^sdl.Renderer,menu:^Game_Menu,index:int,value:string,rect:sdl.FRect,center:bool=false,highlight:bool=false) {
 r:=game_menu_transform_rect(menu,rect)
 cache:=&menu.text[index];hash:=hud_text_hash(value)+u64(1 if highlight else 0)
 if cache.label.texture==nil || cache.hash!=hash {frontend_label_destroy(&cache.label);cache.label=frontend_label_create(renderer,menu.render_font,value,{240,210,80,255} if highlight else {0,0,0,255} if menu.frontend && !menu.drawing_button else {220,220,220,255});cache.label.w/=4;cache.label.h/=4;if cache.label.texture!=nil {_=sdl.SetTextureScaleMode(cache.label.texture,.LINEAR)};cache.hash=hash}
 x,y:=r.x,r.y+(r.h-cache.label.h)/2;if center {x+=(r.w-cache.label.w)/2}
 if cache.label.texture!=nil && (!menu.frontend || menu.drawing_button) {offset:=f32(1 if menu.frontend else 2);_=sdl.SetTextureColorMod(cache.label.texture,0,0,0);frontend_draw_label(renderer,cache.label,x+offset,y+offset);_=sdl.SetTextureColorMod(cache.label.texture,255,255,255)}
 frontend_draw_label(renderer,cache.label,x,y)
}
game_menu_draw_button :: proc(renderer:^sdl.Renderer,menu:^Game_Menu,index:int,value:string,r:sdl.FRect,mx,my:f32,enabled:bool=true) {
 hovered:=enabled && game_menu_contains(r,mx,my)
 menu.drawing_button=true;defer {menu.drawing_button=false}
 drawn:=game_menu_transform_rect(menu,r)
 frontend_draw_nine_slice(renderer,menu.widgets,"large_hovered" if hovered else "large",drawn,14,3)
 game_menu_text(renderer,menu,index,value,r,true,hovered)
 if !enabled {hud_fill(renderer,drawn.x,drawn.y,drawn.w,drawn.h,0,0,0,120)}
}
game_menu_draw_slider :: proc(renderer:^sdl.Renderer,menu:^Game_Menu,index:int,caption:string,mx,my:f32) {
 r:=game_menu_slider_rect(menu.page,index);v:=game_menu_slider_value(menu,index);maximum:=100 if menu.page==.SOUND else 6
 game_menu_text(renderer,menu,10+index,caption,{r.x-32,r.y-34,r.w+32,28},true)
 hud_fill(renderer,r.x,r.y+r.h/2-3,r.w,6,44,39,33,255)
 hud_fill(renderer,r.x,r.y+r.h/2-3,r.w*f32(v)/f32(maximum),6,255 if menu.orc else 63,63 if menu.orc else 115,63 if menu.orc else 232,255)
 key:="scroll_slider_active" if menu.slider==index+1 else "scroll_slider_hovered" if game_menu_contains(r,mx,my) else "scroll_slider"
 frontend_draw_sprite(renderer,menu.widgets,key,r.x+r.w*f32(v)/f32(maximum)-13,r.y+r.h/2-13,26,26)
}
game_menu_draw :: proc(renderer:^sdl.Renderer,menu:^Game_Menu,speed:int,mx,my:f32) {
 p:=GAME_MENU_PANEL;frontend_draw_sprite(renderer,menu.graphics,"pause_bg_orc" if menu.orc else "pause_bg_human",p.x,p.y,p.w,p.h)
 headings:=[16]string{"Game Menu","Game Options","Sound Options","Speed Settings","Preferences","Warcraft Tips","Objectives","End Scenario","Save Game","Load Game","Quit to Menu","Restart Scenario","Gameplay","Surrender","Exit Program","Return to Lobby"}
 game_menu_text(renderer,menu,0,headings[int(menu.page)],{p.x+50.667,p.y+28,448,32},true)
 #partial switch menu.page {
 case .MAIN:
  values:=[6]string{"Save","Load","Options","Warcraft Tips","Objectives","End Scenario"}
  for value,i in values {game_menu_draw_button(renderer,menu,1+i,value,game_menu_button(i),mx,my,!menu.online || i>1)}
 case .OPTIONS:
  for value,i in ([4]string{"Sound","Speeds","Preferences","Gameplay"}) {game_menu_draw_button(renderer,menu,1+i,value,game_menu_option_button(i),mx,my)}
 case .SOUND:
  game_menu_draw_slider(renderer,menu,0,"Music Volume",mx,my);game_menu_draw_slider(renderer,menu,1,"SFX Volume",mx,my)
  game_menu_radio_pair(renderer,menu,2,"Music Version","Remastered","Classic",{p.x+50.667,p.y+182,424,76},menu.draft.classic_music)
  game_menu_draw_button(renderer,menu,23,"Test SFX",{p.x+50.667,p.y+254,224,32},mx,my)
  for value,i in ([3]string{"Unit Speech","Unit Acknowledgements","Building Sounds"}) {
   r:=sdl.FRect{p.x+50.667,p.y+310+f32(i)*40,424,32};on:=menu.draft.unit_speech if i==0 else menu.draft.unit_acknowledgements if i==1 else menu.draft.building_sounds
   frontend_draw_sprite(renderer,menu.widgets,"check_enabled" if on else "check",r.x,r.y,30,30)
   game_menu_text(renderer,menu,14+i,value,{r.x+40,r.y,r.w-40,r.h})
  }
 case .SPEEDS:for name,i in ([3]string{"Game Speed","Mouse Scroll","Key Scroll"}) {game_menu_draw_slider(renderer,menu,i,name,mx,my)}
 case .PREFERENCES,.GAMEPLAY:game_menu_scroll_draw(renderer,menu,mx,my)
 case .OBJECTIVES:frontend_draw_label(renderer,menu.objectives,p.x+32,p.y+100)
 case .HELP:
  if menu.tip_count>0 {
   if menu.tip_loaded!=menu.tip_index {frontend_label_destroy(&menu.tip);menu.tip=frontend_label_create_wrapped(renderer,menu.render_font,menu.tips[menu.tip_index],1632,{220,220,220,255});menu.tip.w/=4;menu.tip.h/=4;if menu.tip.texture!=nil {_=sdl.SetTextureScaleMode(menu.tip.texture,.LINEAR)};menu.tip_loaded=menu.tip_index}
   frontend_draw_label(renderer,menu.tip,p.x+50.667,p.y+80)
  }
  game_menu_check_draw(renderer,menu,12,"Show Tips at Startup",{p.x+50.667,p.y+380,424,32},menu.settings.show_tips)
 case .END_SCENARIO,.CONFIRM_QUIT,.CONFIRM_RESTART,.CONFIRM_SURRENDER,.CONFIRM_EXIT,.CONFIRM_LOBBY:game_menu_end_draw(renderer,menu,mx,my)
 case .SAVE,.LOAD:game_menu_save_draw(renderer,menu,mx,my)
 }
 if menu.page==.SAVE || menu.page==.LOAD {
  // Save/load supplies its own three-button footer or confirmation.
 } else if menu.page==.HELP {
  game_menu_draw_button(renderer,menu,20,"Next Tip",game_menu_ok_rect(false),mx,my)
  game_menu_draw_button(renderer,menu,21,"OK",game_menu_ok_rect(true),mx,my)
 } else if menu.page==.SOUND || menu.page==.SPEEDS || menu.page==.PREFERENCES || menu.page==.GAMEPLAY {
  game_menu_draw_button(renderer,menu,20,"Cancel",game_menu_ok_rect(false),mx,my)
  game_menu_draw_button(renderer,menu,21,"OK",game_menu_ok_rect(true),mx,my)
 } else {game_menu_draw_button(renderer,menu,20,"Return to Game" if menu.page==.MAIN else "Cancel" if game_menu_end_confirmation(menu.page) else "Previous",game_menu_back_rect(),mx,my)}
 if menu.status!="" {game_menu_text(renderer,menu,30,menu.status,game_menu_rect(12,214,232,30),true)}
}
