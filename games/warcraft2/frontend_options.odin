package warcraft2

import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"
import ttf "vendor:sdl3/ttf"

frontend_options_commit :: proc(menu:^Game_Menu,audio:^Frontend_Audio,window:^sdl.Window) {
 menu.status=""
 previous:=game_settings_load(game_settings_path())
 if previous.qwerty_hotkeys!=menu.settings.qwerty_hotkeys {hotkeys_preset(menu.settings.qwerty_hotkeys)}
 if !game_settings_apply_window(window,&menu.settings,previous) {menu.status="Could not apply display settings."}
 menu.draft=menu.settings
 if !game_settings_save(game_settings_path(),menu.settings) {menu.status="Could not save preferences."}
 game_audio_apply_settings(&audio.audio,menu.settings)
 if audio.music_track!=nil { // Music has an independent mixer so SFX mute cannot mute it.
  frontend_audio_music_version(audio,menu.settings.classic_music)
  frontend_audio_set_music_gain(audio,menu.settings.music_volume)
 }
}

frontend_options_finish :: proc(menu:^Game_Menu,audio:^Frontend_Audio,window:^sdl.Window) {
 menu.settings=menu.draft;frontend_options_commit(menu,audio,window)
 status:=menu.status;game_menu_previous(menu);menu.status=status
}

run_frontend_options :: proc(renderer:^sdl.Renderer,window:^sdl.Window,background,plain:^sdl.Texture,data_dir:string,audio:^Frontend_Audio,screenshot:string="",initial:Game_Menu_Page=.OPTIONS) -> bool {
 menu,ok:=game_menu_create(renderer,data_dir,true);if !ok {return false};defer game_menu_destroy(&menu)
 ttf.CloseFont(menu.font);ttf.CloseFont(menu.render_font);font_path,_:=strings.clone_to_cstring(fmt.tprintf("%s/Font/BLQ55.ttf",data_dir),context.temp_allocator);menu.font=ttf.OpenFont(font_path,11);menu.render_font=ttf.OpenFont(font_path,44)
 if menu.font==nil || menu.render_font==nil {return false}
 menu.frontend=true;menu.page=initial;menu.open=true
 defer {game_cursor_size=game_settings_load(game_settings_path()).mouse_size;update_menu_cursor(window)}
 option_pages:=[4]Game_Menu_Page{.SOUND,.SPEEDS,.PREFERENCES,.GAMEPLAY}
 mx,my:=f32(-1),f32(-1)
 for {
  event:sdl.Event
  for sdl.PollEvent(&event) {
   _=sdl.ConvertEventToRenderCoordinates(renderer,&event)
   if hotkeys_event(renderer,event) {continue}
   if event.type==.QUIT || event.type==.WINDOW_CLOSE_REQUESTED {return true}
   if event.type==.MOUSE_MOTION {mx,my=event.motion.x,event.motion.y}
   if event.type==.MOUSE_BUTTON_DOWN || event.type==.MOUSE_BUTTON_UP {mx,my=event.button.x,event.button.y}
   if event.type==.KEY_DOWN && event.key.scancode==.ESCAPE && menu.page==.OPTIONS {return false}
   if event.type==.KEY_DOWN && event.key.scancode==.RETURN && menu.page!=.OPTIONS && !menu.dropdown {frontend_options_finish(&menu,audio,window);continue}
   if menu.page==.OPTIONS {
    if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
     if game_menu_contains({213,284,214,20},mx,my) {_=frontend_audio_click(audio);return false}
     for i in 0..<4 {if game_menu_contains({190,122+f32(i)*26.667,260,24},mx,my) {menu.page=option_pages[i];menu.draft=menu.settings;menu.scroll=0;_=frontend_audio_click(audio)}}
    }
    continue
   }
   if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
    if game_menu_contains({160,324,160,18},mx,my) {game_menu_previous(&menu);_=frontend_audio_click(audio);continue}
    if game_menu_contains({320,324,160,18},mx,my) {frontend_options_finish(&menu,audio,window);_=frontend_audio_click(audio);continue}
   }
   if menu.page==.PREFERENCES || menu.page==.GAMEPLAY {
    translated:=event
    if event.type==.MOUSE_BUTTON_DOWN || event.type==.MOUSE_BUTTON_UP {translated.button.x=GAME_MENU_PANEL.x+50.667+(event.button.x-184)/0.66;translated.button.y=GAME_MENU_PANEL.y+80+(event.button.y-60)/0.66}
    if event.type==.MOUSE_MOTION {translated.motion.x=GAME_MENU_PANEL.x+50.667+(event.motion.x-184)/0.66;translated.motion.y=GAME_MENU_PANEL.y+80+(event.motion.y-60)/0.66}
    action,_:=game_menu_event(&menu,translated,menu.settings.game_speed)
    if action==.HOTKEYS {hotkeys_open()};if action==.NAVIGATE {_=frontend_audio_click(audio)}
   } else {
    if event.type==.KEY_DOWN && event.key.scancode==.ESCAPE {game_menu_previous(&menu);continue}
    if event.type==.MOUSE_BUTTON_UP {menu.slider=0}
    if event.type==.MOUSE_MOTION && menu.slider>0 {
     r:=game_menu_slider_rect(menu.page,menu.slider-1);game_menu_set_slider(&menu,menu.slider-1,r.x+(mx-197)/234*r.w)
    }
    if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
     for i in 0..<(2 if menu.page==.SOUND else 3) {if game_menu_contains({197,72+f32(i)*30,234,12},mx,my) {r:=game_menu_slider_rect(menu.page,i);menu.slider=i+1;game_menu_set_slider(&menu,i,r.x+(mx-197)/234*r.w)}}
     if menu.page==.SOUND {
      if game_menu_contains({190,135,120,16},mx,my) {menu.draft.classic_music=false}
      if game_menu_contains({315,135,120,16},mx,my) {menu.draft.classic_music=true}
      if game_menu_contains({190,152,124,20},mx,my) {_=game_audio_play_unit_sound(&audio.audio,0,39)}
     }
     if menu.page==.SOUND {for i in 0..<3 {if game_menu_contains({190,184+f32(i)*20,240,18},mx,my) {
      switch i {case 0:menu.draft.unit_speech=!menu.draft.unit_speech;case 1:menu.draft.unit_acknowledgements=!menu.draft.unit_acknowledgements;case:menu.draft.building_sounds=!menu.draft.building_sounds};_=frontend_audio_click(audio)
     }}}
    }
   }
  }
  game_cursor_size=menu.draft.mouse_size if menu.page==.PREFERENCES else menu.settings.mouse_size
  settings:=menu.draft if menu.page==.SOUND else menu.settings
  game_audio_apply_settings(&audio.audio,settings);frontend_audio_music_version(audio,settings.classic_music);frontend_audio_set_music_gain(audio,settings.music_volume)
  _=sdl.SetRenderDrawColor(renderer,16,12,8,255);_=sdl.RenderClear(renderer)
  bg:=plain if plain!=nil else background;src:=sdl.FRect{640,0,3840,2160};dst:=sdl.FRect{0,0,640,360};_=sdl.RenderTexture(renderer,bg,&src,&dst)
  frontend_draw_sprite(renderer,menu.graphics,"title_banner_blank",145,0,350,53)
  title:="Game Options";#partial switch menu.page {case .SOUND:title="Sound";case .SPEEDS:title="Speeds";case .PREFERENCES:title="Preferences";case .GAMEPLAY:title="Gameplay"}
  game_menu_text(renderer,&menu,0,title,{180,25,280,22},true)
  if menu.page==.OPTIONS {
   frontend_draw_nine_slice(renderer,menu.graphics,"frame_large",{160,92,320,164},300,30)
   for value,i in ([4]string{"Sound","Speeds","Preferences","Gameplay"}) {game_menu_draw_button(renderer,&menu,1+i,value,{190,122+f32(i)*26.667,260,24},mx,my)}
   game_menu_draw_button(renderer,&menu,20,"Previous",{213,284,214,20},mx,my)
  } else {
   frontend_draw_nine_slice(renderer,menu.graphics,"frame_small02",{160,54,320,262},40,5)
   if menu.page==.PREFERENCES || menu.page==.GAMEPLAY {menu.transform_scroll=true;game_menu_scroll_draw(renderer,&menu,GAME_MENU_PANEL.x+50.667+(mx-184)/0.66,GAME_MENU_PANEL.y+80+(my-60)/0.66);menu.transform_scroll=false}
   else {
    names:=[3]string{"Game Speed","Mouse Scroll","Key Scroll"};if menu.page==.SOUND {names={"Music Volume","SFX Volume",""}}
    for i in 0..<(2 if menu.page==.SOUND else 3) {
     game_menu_text(renderer,&menu,10+i,names[i],{190,55+f32(i)*30,248,16},menu.page==.SPEEDS)
     r:=sdl.FRect{197,72+f32(i)*30,234,12};value:=game_menu_slider_value(&menu,i);maximum:=100 if menu.page==.SOUND else 6
     hud_fill(renderer,r.x,r.y+5,r.w,2,44,39,33,255);hud_fill(renderer,r.x,r.y+5,r.w*f32(value)/f32(maximum),2,202,130,28,255)
     frontend_draw_sprite(renderer,menu.widgets,"scroll_slider",r.x+r.w*f32(value)/f32(maximum)-7,r.y-1,14,14)
    }
    if menu.page==.SOUND {
     game_menu_text(renderer,&menu,22,"Music Version",{190,117,240,16})
     frontend_draw_sprite(renderer,menu.widgets,"check_enabled" if !menu.draft.classic_music else "check",190,135,12,12)
     game_menu_text(renderer,&menu,23,"Remastered",{206,133,104,16})
     frontend_draw_sprite(renderer,menu.widgets,"check_enabled" if menu.draft.classic_music else "check",315,135,12,12)
     game_menu_text(renderer,&menu,24,"Classic",{331,133,100,16})
     game_menu_draw_button(renderer,&menu,25,"Test SFX",{190,152,124,20},mx,my)
    }
    if menu.page==.SOUND {for value,i in ([3]string{"Unit Speech","Unit Acknowledgements","Building Sound"}) {
     on:=menu.draft.unit_speech if i==0 else menu.draft.unit_acknowledgements if i==1 else menu.draft.building_sounds
     frontend_draw_sprite(renderer,menu.widgets,"check_enabled" if on else "check",190,184+f32(i)*20,12,12)
     game_menu_text(renderer,&menu,14+i,value,{206,182+f32(i)*20,240,16})
    }}
   }
   game_menu_draw_button(renderer,&menu,20,"Cancel",{160,324,160,18},mx,my);game_menu_draw_button(renderer,&menu,21,"OK",{320,324,160,18},mx,my)
  }
  if menu.status!="" {game_menu_text(renderer,&menu,30,menu.status,{160,263,320,18},true)}
  hotkeys_draw(renderer,menu.font)
  if screenshot!="" {surface:=sdl.RenderReadPixels(renderer,nil);if surface!=nil {name,_:=strings.clone_to_cstring(screenshot);_=img.SavePNG(surface,name);delete(name);sdl.DestroySurface(surface)};return false}
  _=sdl.RenderPresent(renderer);update_menu_cursor(window);sdl.Delay(10)
 }
}
