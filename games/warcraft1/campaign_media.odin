package warcraft1

import background "../../shared/process"

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"

campaign_media_cache: string
campaign_media_prepared: [4]bool
campaign_media_available: [4]bool

campaign_media_path :: proc(relative: string) -> string {
 names:=[4]string{"human_intro","orc_intro","logocentered_intro","opening_story"}
 for name,index in names {
  if relative!=fmt.tprintf("campaign_scenes/%s.webp",name) && relative!=fmt.tprintf("campaign_scenes/%s.opus",name) {continue}
  if !campaign_media_prepared[index] {
   campaign_media_prepared[index]=true
   campaign_media_available[index]=campaign_prepare_media(name)
  }
  if campaign_media_available[index] {return installation_join(campaign_media_cache,relative[len("campaign_scenes/"):])}
  // Compatibility with explicitly prepared development installations.
  return installation_join(DATA_DIR,relative)
 }
 return installation_join(DATA_DIR,relative)
}

campaign_prepare_media :: proc(name: string) -> bool {
 target:=sdl.GetRenderTarget(game_renderer)
 _=sdl.SetRenderTarget(game_renderer,nil)
 defer _=sdl.SetRenderTarget(game_renderer,target)
 if campaign_media_cache=="" {
  raw:=sdl.GetPrefPath("wcarena","War1Arena");if raw==nil {return false};defer sdl.free(raw)
  hash:[32]u8;state:sha2.Context_256;sha2.init_256(&state);sha2.update(&state,transmute([]u8)DATA_DIR);sha2.final(&state,hash[:])
  campaign_media_cache=strings.clone(installation_join(string(cstring(raw)),fmt.tprintf("campaign-media-v1/%s",installation_hex(hash))))
 }
 process,err:=background.Start(os.Process_Desc{command=[]string{"war1-network.exe","prepare-media","--data-dir",DATA_DIR,"--cache-dir",campaign_media_cache,"--clip",name}})
 if err!=nil {fmt.println("Could not start campaign media preparation:",err);return false}
 started:=sdl.GetTicks()
 // Keep the last presented frame visible during startup clips. In particular,
 // the cached-media helper can take a few frames to exit, and presenting a
 // preparation screen there makes the launcher and logo flash repeatedly.
 for {
  result,wait_error:=os.process_wait(process,0)
  if result.exited {if result.exit_code!=0 {fmt.println("Campaign media preparation failed:",name);return false};return true}
  if wait_error!=nil && wait_error!=.Timeout {_=os.process_kill(process);_,_=os.process_wait(process);return false}
  if sdl.GetTicks()-started>120000 {_=os.process_kill(process);_,_=os.process_wait(process);fmt.println("Campaign animation preparation timed out:",name);return false}
  event:sdl.Event
  for sdl.PollEvent(&event) {
   if event.type==.QUIT {app_quit_requested=true;_=os.process_kill(process);_,_=os.process_wait(process);return false}
   if event.type==.KEY_DOWN && event.key.scancode==.ESCAPE || event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
    startup_intro_after_logo=false;_=os.process_kill(process);_,_=os.process_wait(process);return false
   }
  }
  if game_renderer!=nil && name!="logocentered_intro" && name!="opening_story" && sdl.GetTicks()-started>=500 {
   set_color(game_renderer,12,18,29);_=sdl.RenderClear(game_renderer)
   draw_frontend_background(game_renderer,frontend_background)
   frontend_label(game_renderer,{80,290,1120,60},"Preparing campaign animation...",1)
   frontend_label(game_renderer,{80,355,1120,40},fmt.tprintf("First-time preparation: %d seconds",(sdl.GetTicks()-started)/1000),1,false,220,18)
   frontend_label(game_renderer,{80,410,1120,40},"Press Escape or click to skip this animation.",1,false,220,18)
   _=sdl.RenderPresent(game_renderer)
  }
  sdl.Delay(16)
 }
}
