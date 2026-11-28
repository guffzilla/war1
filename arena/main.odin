package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"
import arena_player "../shared/player"
import transition "../shared/transition"

Game :: struct { executable, working_directory: string, arguments: []string }
Config :: struct { warcraft1, warcraft2: Game }
Color :: [3]u8
gold :: Color{208,177,112}
ivory :: Color{235,231,219}
muted :: Color{147,159,170}
renderer: ^sdl.Renderer
engine: ^ttf.TextEngine
fonts: [6]^ttf.Font
font_sizes := [6]f32{16,20,28,48,112,16}
root: string
games: [2]Game
selected: int
status: string
selection_made: bool
selection_editor: bool

box :: proc(rect: sdl.FRect,color: Color) {
 _=sdl.SetRenderDrawColor(renderer,color[0],color[1],color[2],255)
 bounds:=rect;_=sdl.RenderFillRect(renderer,&bounds)
}
border :: proc(rect: sdl.FRect,color: Color) {
 _=sdl.SetRenderDrawColor(renderer,color[0],color[1],color[2],255)
 bounds:=rect;_=sdl.RenderRect(renderer,&bounds)
}
label :: proc(value: string,x,y: f32,font: int,color: Color,center: bool=false) {
 c,_:=strings.clone_to_cstring(value,context.temp_allocator)
 text:=ttf.CreateText(engine,fonts[font],c,len(value));if text==nil {return}
 defer ttf.DestroyText(text)
 w,h:i32;_=ttf.GetTextSize(text,&w,&h)
 left:=x;if center {left-=f32(w)/2}
 _=ttf.SetTextColor(text,color[0],color[1],color[2],255)
 _=ttf.DrawRendererText(text,left,y)
}
card :: proc(index: int) -> sdl.FRect {return {112+f32(index)*548,245,520,376}}
contains :: proc(rect: sdl.FRect,x,y: f32) -> bool {return x>=rect.x && y>=rect.y && x<rect.x+rect.w && y<rect.y+rect.h}

resolve :: proc(value: string) -> string {
 if filepath.is_abs(value) {return strings.clone(value)}
 return filepath.join([]string{root,value}) or_else strings.clone(value)
}
load_games :: proc() {
 games[0].working_directory=root
 games[1].working_directory=resolve("runtime/warcraft2")
 if !os.is_directory(games[1].working_directory) && os.is_directory(resolve("../war2arena")) {games[1].working_directory=resolve("../war2arena")}
 war2_installation_load()
 bytes,err:=os.read_entire_file("arena.json",context.temp_allocator)
 if err==nil {
  config:Config
  if json.unmarshal(bytes,&config)==nil {
   configured:=[2]Game{config.warcraft1,config.warcraft2}
   for game,i in configured {
    if game.working_directory!="" {games[i].working_directory=resolve(game.working_directory)
    } else if game.executable!="" {games[i].working_directory=filepath.dir(resolve(game.executable))}
    games[i].arguments=game.arguments
   }
  } else {status="Could not read arena.json. Using default runtime folders."}
 }
}
launch :: proc(window: ^sdl.Window,editor: bool=false) {
 if selected==0 && !os.is_directory(games[selected].working_directory) {status="Runtime folder missing. Set its working_directory in arena.json.";return}
 _=sdl.GetWindowSize(window,&arena_window_width,&arena_window_height)
 _=sdl.SetRenderTarget(renderer,nil)
 _=sdl.SetRenderClipRect(renderer,nil)
 _=sdl.SetRenderDrawColor(renderer,12,18,29,255);_=sdl.RenderClear(renderer)
 title_h,subtitle_h:=f32(ttf.GetFontHeight(fonts[3])),f32(ttf.GetFontHeight(fonts[1]))
 top:=(800-title_h-subtitle_h-24)/2
 label("WARCRAFT ARENA",640,top,3,ivory,true)
 label("Loading Map Editor..." if editor else "Loading Warcraft I..." if selected==0 else "Loading Warcraft II...",640,top+title_h+24,1,gold,true)
 transition.Capture(renderer)
 _=sdl.RenderPresent(renderer)
 selection_made=true;selection_editor=editor;status=""
}

draw :: proc(mouse_x,mouse_y: f32) {
 // Original launcher artwork is drawn in code; no installed game art is
 // required just to choose a title or redistributable assets are copied.
 for y in 0..<800 {
  shade:=u8(8+(800-y)/80)
  box({0,f32(y),1280,1},{shade,shade+5,shade+12})
 }
 border({26,26,1228,748},{63,67,68});border({32,32,1216,736},{35,43,51})
 label("W A R C R A F T",640,69,3,ivory,true)
 label("A R E N A",640,130,2,gold,true)
 box({490,186,300,1},{101,87,61})
 label("Choose your game",640,203,1,muted,true)
 if os.get_env("WRA_LOCAL_TEST",context.temp_allocator)=="1" {label("LOCAL TEST SERVER",640,228,0,gold,true)}
 box({730,187,140,35},{32,40,49});border({730,187,140,35},gold);label("Shared Chat",800,195,0,ivory,true)
 box({885,187,140,35},{32,40,49});border({885,187,140,35},gold);label("Leaderboard",955,195,0,ivory,true)
 box({1040,187,140,35},{32,40,49});border({1040,187,140,35},gold);label("Tournaments",1110,195,0,ivory,true)
 for game,i in games {
  rect:=card(i);active:=selected==i;hover:=contains(rect,mouse_x,mouse_y)
  box({rect.x+5,rect.y+7,rect.w,rect.h},{5,9,15})
  box(rect,{21,32,45} if i==0 else {28,29,38})
  border(rect,gold if active else {65,70,77})
  border({rect.x+7,rect.y+7,rect.w-14,rect.h-14},{61,65,67} if hover || active else {37,45,55})
  center:=rect.x+rect.w/2
  label("I" if i==0 else "II",center,rect.y+17,4,{125,151,174} if i==0 else {183,146,97},true)
  label("WARCRAFT I" if i==0 else "WARCRAFT II",center,rect.y+153,2,ivory,true)
  label("Orcs & Humans" if i==0 else "Tides of Darkness & Beyond the Dark Portal",center,rect.y+202,0,muted,true)
  ready:=os.is_directory(game.working_directory)
  button:=sdl.FRect{rect.x+40,rect.y+244,rect.w-80,54}
  box(button,{67,58,40} if active && ready else {32,40,49})
  border(button,gold if active else {83,88,92})
  label("Enter Warcraft I" if i==0 else "Enter Warcraft II",center,button.y+14,1,ivory,true)
  edit:=sdl.FRect{rect.x+40,rect.y+308,rect.w-80,48}
  box(edit,{54,48,39});border(edit,gold)
  label("Open Warcraft I Map Editor" if i==0 else "Open Warcraft II Map Editor",center,edit.y+12,0,ivory,true)
  if !ready {label("Installation setup on first use" if i==1 else "Runtime folder missing",center,rect.y+360,0,{211,145,116},true)}
 }
 account_draw()
 if status!="" {label(status,640,699,0,{228,173,129},true)}
 label("Arrow keys to choose   /   Enter to play   /   M for Map Editor   /   Esc to quit",640,730,0,muted,true)
 label("Uses your own installed game content",640,753,0,{103,115,126},true)
 _=sdl.RenderPresent(renderer)
}
draw_ladder :: proc() {
 box({0,0,1280,800},{10,16,25});border({26,26,1228,748},{63,67,68})
 label("RANKED LADDER",640,55,3,ivory,true)
 label("Separate Warcraft I and Warcraft II ladders",640,120,0,muted,true)
 for game in 0..<2 {
  rect:=sdl.FRect{310+f32(game)*340,170,320,48};box(rect,{67,58,40} if ladder_game==game else {32,40,49});border(rect,gold)
  label("Warcraft I" if game==0 else "Warcraft II",rect.x+rect.w/2,rect.y+11,1,ivory,true)
 }
 for mode in 0..<5 {
  rect:=sdl.FRect{250+f32(mode)*158,228,148,38};box(rect,{67,58,40} if ladder_mode==mode else {32,40,49});border(rect,gold);label(LADDER_MODES[mode],rect.x+rect.w/2,rect.y+7,0,ivory,true)
 }
 ladder_draw_maps()
 box({65,337,710,305},{18,26,36});border({65,337,710,305},{63,67,68})
 label("RANK",82,348,0,muted);label("PLAYER",158,348,0,muted);label("LEAGUE",430,348,0,muted);label("MMR",673,348,0,muted)
 for &entry,i in ladder_entries[:ladder_count] {
  y:=f32(378+i*25)
  label(fmt.tprintf("%d",entry.rank),95,y,0,ivory);label(ladder_text(entry.username[:]),158,y,0,ivory)
  league:=ladder_text(entry.league[:]);social_rank_badge(league,399,y-3,22);label(social_tier_name(league,entry.tier),430,y,0,ivory);label(fmt.tprintf("%d",entry.mmr),673,y,0,ivory)
 }
 if ladder_count==0 {label("No placed players for this selection yet.",420,420,0,muted,true)}
 if ladder_rating_available {
  personal:=fmt.tprintf("Your MMR: %d | %s",ladder_mmr,ladder_text(ladder_league[:]))
  if ladder_remaining>0 {personal=fmt.tprintf("Your MMR: %d | Placements remaining: %d",ladder_mmr,ladder_remaining)}
  label(personal,420,652,0,gold,true)
 } else {label("Sign in to see your rating.",420,652,0,muted,true)}
 box({250,683,180,42},{32,40,49});border({250,683,180,42},gold);label("Back",340,692,0,ivory,true)
 box({850,683,180,42},{32,40,49});border({850,683,180,42},gold);label("Refresh",940,692,0,ivory,true)
 if status!="" {label(status,640,735,0,{228,173,129},true)}
 if ladder_map_picker {ladder_draw_picker()}
 _=sdl.RenderPresent(renderer)
}
select_game :: proc() -> int {
 selection_made=false
 if !ttf.Init() {return -1};defer ttf.Quit()
 window:=arena_window
 if window==nil {return -1}
 _=sdl.SetWindowFullscreen(window,false)
 _=sdl.SetWindowAspectRatio(window,0,0)
 _=sdl.SetWindowSize(window,arena_window_width,arena_window_height)
 _=sdl.SetWindowMouseGrab(window,false);_=sdl.SetWindowKeyboardGrab(window,false)
 _=sdl.SetWindowRelativeMouseMode(window,false);_=sdl.ShowCursor()
 _=sdl.SetWindowTitle(window,arena_player.Window_Title("Warcraft Arena"))
 _=sdl.ShowWindow(window)
	renderer=sdl.CreateRenderer(window,nil);if renderer==nil {return -1};defer sdl.DestroyRenderer(renderer)
	social_rank_assets_load();defer social_rank_assets_destroy()
 _=sdl.SetRenderLogicalPresentation(renderer,1280,800,.LETTERBOX)
 _=sdl.SetRenderVSync(renderer,1)
 for size,i in font_sizes {
  path:=account_font_path(i>=2)
  c,_:=strings.clone_to_cstring(path,context.temp_allocator)
  fonts[i]=ttf.OpenFont(c,size)
  if fonts[i]==nil {_=sdl.ShowSimpleMessageBox({.ERROR},"Warcraft Arena","Could not load interface fonts. Install system fonts or set WRA_ARENA_FONT.",window);return -1}
 }
 defer {for font in fonts {ttf.CloseFont(font)}}
 engine=ttf.CreateRendererTextEngine(renderer);if engine==nil {return -1};defer ttf.DestroyRendererTextEngine(engine)
 account_auth=strings.clone(os.lookup_env("WRA_AUTH_URL",context.temp_allocator) or_else "https://auth.wcarena.com")
 if !account_local_start(window) && !arena_player.Demo_Active {account_request("account_restore")}
 mouse_x,mouse_y:f32=-1,-1
 running:=true
 for running && !selection_made {
  account_update(window)
  social_tick()
  if tournament_open && !account_busy && sdl.GetTicks()>=tournament_next_poll {tournament_request("tournament_list")}
  event:sdl.Event
  for sdl.PollEvent(&event) {
   _=sdl.ConvertEventToRenderCoordinates(renderer,&event)
   #partial switch event.type {
   case .QUIT: running=false
   case .MOUSE_MOTION: mouse_x,mouse_y=event.motion.x,event.motion.y;if tournament_open {tournament_motion(mouse_x,mouse_y)}
   case .MOUSE_BUTTON_DOWN:
    if event.button.button==sdl.BUTTON_RIGHT && social_open {social_right_click(event.button.x,event.button.y);continue}
    if event.button.button==sdl.BUTTON_LEFT {
     if tournament_open {tournament_click(event.button.x,event.button.y,window);continue}
     if social_open {social_click(event.button.x,event.button.y,window);continue}
     if ladder_open {
      x,y:=event.button.x,event.button.y
      if ladder_map_picker {ladder_picker_click(x,y,window);continue}
      if contains({250,683,180,42},x,y) {ladder_open=false;status="";continue}
      if contains({850,683,180,42},x,y) {account_request("ladder_info");continue}
      if ladder_map_click(x,y,window) {continue}
      for mode in 0..<5 {if contains({250+f32(mode)*158,228,148,38},x,y) && !account_busy {ladder_mode=mode;if ladder_map_selected>=0 && ladder_map_selected<len(ladder_maps) && ladder_maps[ladder_map_selected].max_players<LADDER_PLAYER_COUNTS[mode] {ladder_map_selected=-1};ladder_count=0;ladder_rating_available=false;account_request("ladder_info")}}
      for game in 0..<2 {if contains({310+f32(game)*340,170,320,48},x,y) && !account_busy {ladder_clear_maps();ladder_game=game;ladder_count=0;ladder_rating_available=false;account_request("ladder_info")}}
      continue
     }
     if contains({885,187,140,35},event.button.x,event.button.y) {ladder_clear_maps();ladder_open=true;ladder_game=selected;ladder_count=0;ladder_rating_available=false;account_request("ladder_info");continue}
     if contains({730,187,140,35},event.button.x,event.button.y) {social_open_room(window);continue}
     if contains({1040,187,140,35},event.button.x,event.button.y) {tournament_open_screen(window);continue}
     if account_click(event.button.x,event.button.y,window) {continue}
     for i in 0..<2 {
      if contains({card(i).x+40,card(i).y+308,card(i).w-80,48},event.button.x,event.button.y) {selected=i;launch(window,true);break}
      if contains(card(i),event.button.x,event.button.y) {selected=i;launch(window);break}
     }
    }
   case .TEXT_INPUT: if ladder_open && ladder_map_picker {ladder_picker_text(string(event.text.text))} else if tournament_open {tournament_text(string(event.text.text))} else if social_open {social_text(string(event.text.text))} else {account_text(string(event.text.text))}
   case .KEY_DOWN:
    if tournament_open {tournament_key(event.key.scancode,window);continue}
    if social_open {social_key(event.key.scancode,window);continue}
    if ladder_open {if ladder_map_picker {ladder_picker_key(event.key.scancode,window)} else if event.key.scancode==.ESCAPE {ladder_open=false;status=""};continue}
    if account_profile || account_demo_edit {
     if account_demo_edit && event.key.scancode==.ESCAPE {account_demo_edit=false;_=sdl.StopTextInput(window);continue}
     if event.key.scancode==.BACKSPACE && account_name_length>0 {account_name_length-=1}
     if event.key.scancode==.RETURN {if account_demo_edit {demo_save(window)} else {account_request("account_profile")}}
     if event.key.scancode!=.ESCAPE {continue}
    }
    if event.key.repeat {continue}
    #partial switch event.key.scancode {
    case .LEFT,.RIGHT,.TAB: selected=1-selected;status=""
    case ._1: selected=0
    case ._2: selected=1
    case .RETURN,.KP_ENTER: launch(window)
    case .M: launch(window,true)
    case .ESCAPE: running=false
    }
   }
  }
  if !selection_made {if tournament_open {tournament_draw()} else if social_open {social_draw()} else if ladder_open {draw_ladder()} else {draw(mouse_x,mouse_y)}}
  free_all(context.temp_allocator)
 }
 return selected+(2 if selection_editor else 0) if selection_made else -1
}
