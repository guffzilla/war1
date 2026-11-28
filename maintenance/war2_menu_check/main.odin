package main
import "core:os"
import "core:fmt"
import "core:strings"
import w "../../games/warcraft2"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"
import ttf "vendor:sdl3/ttf"
main :: proc() {
 if len(os.args)<3 {os.exit(2)}
 if os.change_directory(os.args[1])!=nil {os.exit(1)}
 if len(os.args)>3 && os.args[3]=="main" {_,_=w.run_frontend(os.args[2],"analysis/menu-title-reference-check.png");return}
 fixture,err:=os.make_directory_temp("analysis","menu-save-render-*",context.allocator);if err!=nil {os.exit(1)}
 files:[12]string
 for i in 0..<12 {files[i]=strings.clone(fmt.tprintf("%s/Mission %02d - Tol Barad.w2save",fixture,i));_=os.write_entire_file(files[i],"render fixture")}
 defer {for file in files {_=os.remove(file);delete(file)};_=os.remove(fixture);delete(fixture)}
 if !sdl.Init({.VIDEO}) {os.exit(1)};defer sdl.Quit()
 if !ttf.Init() {os.exit(1)};defer ttf.Quit()
 window:=sdl.CreateWindow("Warcraft II menu check",1280,800,{.HIDDEN});if window==nil {os.exit(1)};defer sdl.DestroyWindow(window)
 renderer:=sdl.CreateRenderer(window,nil);if renderer==nil {os.exit(1)};defer sdl.DestroyRenderer(renderer)
 missing:=w.game_settings_defaults();missing.display_screen=999
 before_x,before_y:i32;_=sdl.GetWindowPosition(window,&before_x,&before_y)
 if w.game_settings_apply_window(window,&missing,w.game_settings_defaults()) || missing.display_screen!=-1 {fmt.eprintln("Missing display did not fall back to current placement.");os.exit(1)}
 after_x,after_y:i32;_=sdl.GetWindowPosition(window,&after_x,&after_y)
 if before_x!=after_x || before_y!=after_y {fmt.eprintln("Missing display moved the window.");os.exit(1)}
 _=sdl.SetRenderDrawBlendMode(renderer,sdl.BLENDMODE_BLEND)
 for side in 0..<2 {
  menu,ok:=w.game_menu_create(renderer,os.args[2],side==1,side,1);if !ok {os.exit(1)};defer w.game_menu_destroy(&menu)
  w.game_menu_open(&menu,w.game_settings_defaults())
  menu.saves.directory=fixture
  pages:=[19]w.Game_Menu_Page{.MAIN,.OPTIONS,.SOUND,.SPEEDS,.PREFERENCES,.GAMEPLAY,.OBJECTIVES,.END_SCENARIO,.CONFIRM_QUIT,.HELP,.SAVE,.LOAD,.SAVE,.SAVE,.CONFIRM_RESTART,.CONFIRM_SURRENDER,.CONFIRM_EXIT,.PREFERENCES,.END_SCENARIO}
  for page,i in pages {
   menu.page=page;menu.scroll=0
   menu.online=i==18
   menu.dropdown=i==17
   if page==.SAVE || page==.LOAD {w.game_menu_save_open(&menu,page)}
   if i==12 {w.save_browser_select(&menu.saves,0);_=w.save_browser_request(&menu)}
   if i==13 {e:sdl.Event;e.key.type=.KEY_DOWN;e.key.scancode=.DELETE;_,_=w.game_menu_save_event(&menu,e,0)}
   _=sdl.SetRenderDrawColor(renderer,10,14,10,255);_=sdl.RenderClear(renderer)
   w.game_menu_draw(renderer,&menu,3,-1,-1)
   surface:=sdl.RenderReadPixels(renderer,nil);if surface==nil {os.exit(1)}
   path,_:=strings.clone_to_cstring(fmt.tprintf("analysis/menu-%s-%d.png","orc" if side==1 else "human",i));_=img.SavePNG(surface,path);delete(path);sdl.DestroySurface(surface)
  }
 }
 _=sdl.SetRenderLogicalPresentation(renderer,640,360,.LETTERBOX)
 background:=w.frontend_load_texture(renderer,os.args[2],"Backgrounds/main_background_characters.png");defer sdl.DestroyTexture(background)
 plain:=w.frontend_load_texture(renderer,os.args[2],"Backgrounds/main_background.png");defer sdl.DestroyTexture(plain)
 audio:=w.frontend_audio_create(os.args[2]);defer w.frontend_audio_destroy(&audio)
 for page,i in ([5]w.Game_Menu_Page{.OPTIONS,.SOUND,.SPEEDS,.PREFERENCES,.GAMEPLAY}) {_=w.run_frontend_options(renderer,window,background,plain,os.args[2],&audio,fmt.tprintf("analysis/menu-frontend-%d.png",i),page)}
 _,_=w.run_frontend_saved_games(renderer,window,plain,os.args[2],&audio,"analysis/menu-frontend-load.png",fixture)
 fmt.println("PASS 38 faction menu renders, five frontend settings pages and shared frontend Load browser")
}
