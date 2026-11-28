package warcraft2

import "core:fmt"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"
import ttf "vendor:sdl3/ttf"

GAME_SAVE_DIRECTORY :: "Saves/Warcraft II"
GAME_SAVE_BROWSER_ROWS :: 7
Save_Browser_Confirm :: enum { NONE, OVERWRITE, DELETE }
Save_Browser_Entry :: struct {name,path:string}
Save_Browser :: struct {
 entries:[dynamic]Save_Browser_Entry,
 directory,legacy_path:string, // Borrowed; tests may use an isolated directory.
 target:string, // Owned; remains stable until the next requested operation.
 name:[96]byte,
 selected,first:int,
 confirm:Save_Browser_Confirm,
 editing,replace_name,scroll_drag,loading:bool,
}

save_browser_clear_entries :: proc(browser:^Save_Browser) {
 for entry in browser.entries {delete(entry.name);delete(entry.path)}
 delete(browser.entries);browser.entries=nil
}
save_browser_destroy :: proc(browser:^Save_Browser) {save_browser_clear_entries(browser);delete(browser.target);browser^={}}
save_browser_name :: proc(browser:^Save_Browser) -> string {for b,i in browser.name {if b==0 {return string(browser.name[:i])}};return string(browser.name[:])}
save_browser_set_name :: proc(browser:^Save_Browser,name:string) {browser.name={};copy(browser.name[:len(browser.name)-1],transmute([]byte)name)}

// The entered label is a filename component, never a path. Use the same
// portable restrictions on every OS so shared installations remain usable.
save_browser_valid_name :: proc(name:string) -> bool {
 if len(name)==0 || len(name)>72 || strings.trim_space(name)!=name || strings.has_suffix(name,".") {return false}
 for c in name {if c<32 || c=='/' || c=='\\' || c==':' || c=='*' || c=='?' || c=='"' || c=='<' || c=='>' || c=='|' {return false}}
 stem:=strings.to_upper(strings.split(name,".",context.temp_allocator)[0],context.temp_allocator)
 if stem=="CON" || stem=="PRN" || stem=="AUX" || stem=="NUL" {return false}
 if len(stem)==4 && (strings.has_prefix(stem,"COM") || strings.has_prefix(stem,"LPT")) && stem[3]>='0' && stem[3]<='9' {return false}
 return name!="." && name!=".."
}

save_browser_refresh :: proc(browser:^Save_Browser) {
 save_browser_clear_entries(browser)
 if browser.directory=="" {browser.directory=GAME_SAVE_DIRECTORY;browser.legacy_path=GAME_SAVE_PATH}
 if files,err:=os.read_all_directory_by_path(browser.directory,context.temp_allocator);err==nil {
  for file in files {
   path:=fmt.tprintf("%s/%s",browser.directory,file.name)
   if !strings.has_suffix(strings.to_lower(file.name,context.temp_allocator),".w2save") || !os.is_file(path) {continue}
   append(&browser.entries,Save_Browser_Entry{strings.clone(file.name[:len(file.name)-7]),strings.clone(path)})
  }
 }
 // Keep the existing F11 save accessible without migrating or deleting it.
 if browser.legacy_path!="" && os.is_file(browser.legacy_path) {append(&browser.entries,Save_Browser_Entry{strings.clone("Quick Save"),strings.clone(browser.legacy_path)})}
 for i in 1..<len(browser.entries) {
  j:=i
  for j>0 && strings.compare(strings.to_lower(browser.entries[j].name,context.temp_allocator),strings.to_lower(browser.entries[j-1].name,context.temp_allocator))<0 {
   browser.entries[j],browser.entries[j-1]=browser.entries[j-1],browser.entries[j];j-=1
  }
 }
 browser.selected=clamp(browser.selected,0,max(0,len(browser.entries)-1));browser.first=clamp(browser.first,0,max(0,len(browser.entries)-GAME_SAVE_BROWSER_ROWS))
}

save_browser_select :: proc(browser:^Save_Browser,index:int) {
 if len(browser.entries)==0 {return}
 browser.selected=clamp(index,0,len(browser.entries)-1)
 browser.first=clamp(browser.first,browser.selected-GAME_SAVE_BROWSER_ROWS+1,browser.selected)
 save_browser_set_name(browser,browser.entries[browser.selected].name);browser.replace_name=true
}

game_menu_save_open :: proc(menu:^Game_Menu,page:Game_Menu_Page) {
 menu.page=page;menu.status="";menu.saves.confirm=.NONE;menu.saves.editing=page==.SAVE;menu.saves.replace_name=true
 menu.saves.scroll_drag=false;menu.saves.loading=page==.LOAD
 save_browser_refresh(&menu.saves)
 if page==.SAVE {save_browser_set_name(&menu.saves,"New Save")}
 else if len(menu.saves.entries)>0 {save_browser_select(&menu.saves,menu.saves.selected)}
}
save_browser_list_rect :: proc(loading:bool=false) -> sdl.FRect {p:=GAME_MENU_PANEL;return {p.x+50.667,p.y+80 if loading else p.y+130,424,330 if loading else 280}}
save_browser_input_rect :: proc() -> sdl.FRect {p:=GAME_MENU_PANEL;return {p.x+50.667,p.y+80,424,32}}
save_browser_action_rect :: proc(remove:bool=false,loading:bool=false) -> sdl.FRect {p:=GAME_MENU_PANEL;return {p.x+202.667 if remove else p.x+50.667,p.y+476,296 if loading else 144,32}}

save_browser_cancel_rect :: proc() -> sdl.FRect {p:=GAME_MENU_PANEL;return {p.x+354.667,p.y+476,144,32}}
save_browser_scroll_track :: proc(loading:bool=false) -> sdl.FRect {r:=save_browser_list_rect(loading);return {r.x+r.w+4,r.y+24,20,r.h-48}}
save_browser_scroll_thumb :: proc(browser:^Save_Browser) -> sdl.FRect {
 r:=save_browser_scroll_track(browser.loading);height:=max(f32(30),r.h*f32(GAME_SAVE_BROWSER_ROWS)/f32(max(GAME_SAVE_BROWSER_ROWS,len(browser.entries))))
 r.y+=(r.h-height)*f32(browser.first)/f32(max(1,len(browser.entries)-GAME_SAVE_BROWSER_ROWS));r.h=height;return r
}
save_browser_scroll_to :: proc(browser:^Save_Browser,y:f32) {
 r:=save_browser_scroll_track(browser.loading);thumb:=save_browser_scroll_thumb(browser)
 browser.first=clamp(int((y-r.y-thumb.h/2)/max(f32(1),r.h-thumb.h)*f32(max(0,len(browser.entries)-GAME_SAVE_BROWSER_ROWS))+0.5),0,max(0,len(browser.entries)-GAME_SAVE_BROWSER_ROWS))
}

save_browser_request :: proc(menu:^Game_Menu,confirmed:bool=false) -> Game_Menu_Action {
 b:=&menu.saves
 if menu.online {return .NONE}
 if menu.page==.LOAD {
  if len(b.entries)==0 {return .NONE}
  delete(b.target);b.target=strings.clone(b.entries[b.selected].path);return .LOAD
 }
 name:=save_browser_name(b)
 if !save_browser_valid_name(name) {menu.status="Enter a valid name (1-72 bytes).";return .NAVIGATE}
 path:=fmt.tprintf("%s/%s.w2save",b.directory,name)
 // Match existing labels case-insensitively, including the legacy quicksave.
 for entry in b.entries {if strings.equal_fold(entry.name,name) {path=entry.path;break}}
 delete(b.target);b.target=strings.clone(path)
 if os.exists(b.target) && !confirmed {b.confirm=.OVERWRITE;return .NAVIGATE}
 if os.make_directory_all(b.directory)!=nil {menu.status="Could not create the save folder.";return .NAVIGATE}
 b.confirm=.NONE;return .SAVE
}

game_menu_save_event :: proc(menu:^Game_Menu,e:sdl.Event,speed:int) -> (Game_Menu_Action,int) {
 b:=&menu.saves
 if menu.online {return .NONE,speed}
 if e.type==.MOUSE_BUTTON_UP {b.scroll_drag=false;return .NONE,speed}
 if e.type==.MOUSE_MOTION && b.scroll_drag {save_browser_scroll_to(b,e.motion.y);return .NONE,speed}
 if b.confirm!=.NONE {
  yes,no:=false,false
  if e.type==.KEY_DOWN && !e.key.repeat {yes=e.key.scancode==.RETURN;no=e.key.scancode==.ESCAPE}
  if e.type==.MOUSE_BUTTON_DOWN && e.button.button==sdl.BUTTON_LEFT {yes=game_menu_contains(game_menu_ok_rect(true),e.button.x,e.button.y);no=game_menu_contains(game_menu_ok_rect(false),e.button.x,e.button.y)}
  if no {b.confirm=.NONE;return .NAVIGATE,speed}
  if yes {
   if b.confirm==.OVERWRITE {return save_browser_request(menu,true),speed}
   if os.remove(b.target)!=nil {menu.status="Could not delete the saved game."} else {menu.status="Saved game deleted."}
   b.confirm=.NONE;save_browser_refresh(b)
   if len(b.entries)>0 {save_browser_select(b,b.selected)} else {save_browser_set_name(b,"")}
   return .NAVIGATE,speed
  }
  return .NONE,speed
 }
 if e.type==.TEXT_INPUT && menu.page==.SAVE && b.editing {
  text:=string(e.text.text)
  current:="" if b.replace_name else save_browser_name(b)
  if len(current)+len(text)<=72 {save_browser_set_name(b,fmt.tprintf("%s%s",current,text));b.replace_name=false}
  return .NONE,speed
 }
 if e.type==.KEY_DOWN {
  if e.key.repeat && (e.key.scancode==.RETURN || e.key.scancode==.ESCAPE || e.key.scancode==.F10 || e.key.scancode==.DELETE) {return .NONE,speed}
  if e.key.scancode==.A && e.key.mod&sdl.KMOD_CTRL!={} && menu.page==.SAVE {b.replace_name=true;return .NONE,speed}
  #partial switch e.key.scancode {
  case .ESCAPE:menu.page=.MAIN;menu.status="";return .NAVIGATE,speed
  case .F10:return .RESUME,speed
  case .RETURN:return save_browser_request(menu),speed
  case .UP:save_browser_select(b,b.selected-1);return .NAVIGATE,speed
  case .DOWN:save_browser_select(b,b.selected+1);return .NAVIGATE,speed
  case .PAGEUP:save_browser_select(b,b.selected-GAME_SAVE_BROWSER_ROWS);return .NAVIGATE,speed
  case .PAGEDOWN:save_browser_select(b,b.selected+GAME_SAVE_BROWSER_ROWS);return .NAVIGATE,speed
  case .HOME:save_browser_select(b,0);return .NAVIGATE,speed
  case .END:save_browser_select(b,len(b.entries)-1);return .NAVIGATE,speed
  case .BACKSPACE:
   if menu.page==.SAVE && b.editing {
    name:=save_browser_name(b);n:=len(name)
    if b.replace_name {b.name={}} else if n>0 {n-=1;for n>0 && b.name[n]&0xc0==0x80 {n-=1};b.name[n]=0}
    b.replace_name=false
   }
  case .DELETE:if menu.page==.SAVE && len(b.entries)>0 {delete(b.target);b.target=strings.clone(b.entries[b.selected].path);b.confirm=.DELETE;return .NAVIGATE,speed}
  }
 }
 if e.type==.MOUSE_WHEEL {b.first=clamp(b.first-int(e.wheel.y),0,max(0,len(b.entries)-GAME_SAVE_BROWSER_ROWS));return .NAVIGATE,speed}
 if e.type==.MOUSE_BUTTON_DOWN && e.button.button==sdl.BUTTON_LEFT {
  x,y:=e.button.x,e.button.y;list:=save_browser_list_rect(b.loading)
  if game_menu_contains(save_browser_cancel_rect(),x,y) {menu.page=.MAIN;menu.status="";return .NAVIGATE,speed}
  if game_menu_contains(list,x,y) {
   index:=b.first+int((y-list.y)/(list.h/GAME_SAVE_BROWSER_ROWS))
   if index<len(b.entries) {save_browser_select(b,index);b.editing=menu.page==.SAVE;if e.button.clicks>=2 && menu.page==.LOAD {return save_browser_request(menu),speed}}
   return .NAVIGATE,speed
  }
  if menu.page==.SAVE && game_menu_contains(save_browser_input_rect(),x,y) {b.editing=true;b.replace_name=true;return .NAVIGATE,speed}
  if game_menu_contains(save_browser_action_rect(false,b.loading),x,y) {return save_browser_request(menu),speed}
  if menu.page==.SAVE && game_menu_contains(save_browser_action_rect(true),x,y) && len(b.entries)>0 {delete(b.target);b.target=strings.clone(b.entries[b.selected].path);b.confirm=.DELETE;return .NAVIGATE,speed}
  if game_menu_contains({list.x+list.w+4,list.y,20,24},x,y) {b.first=max(0,b.first-1);return .NAVIGATE,speed}
  if game_menu_contains({list.x+list.w+4,list.y+list.h-24,20,24},x,y) {b.first=min(max(0,len(b.entries)-GAME_SAVE_BROWSER_ROWS),b.first+1);return .NAVIGATE,speed}
  if game_menu_contains(save_browser_scroll_track(b.loading),x,y) {b.scroll_drag=true;save_browser_scroll_to(b,y);return .NAVIGATE,speed}
 }
 return .NONE,speed
}

game_menu_save_draw :: proc(renderer:^sdl.Renderer,menu:^Game_Menu,mx,my:f32) {
 b:=&menu.saves;p:=GAME_MENU_PANEL
 if b.confirm!=.NONE {
  game_menu_text(renderer,menu,1,"Delete this saved game?" if b.confirm==.DELETE else "Replace this saved game?",{p.x+50.667,p.y+100,424,40},true)
  game_menu_text(renderer,menu,2,os.base(b.target),{p.x+50.667,p.y+150,424,36},true)
  game_menu_text(renderer,menu,3,"This cannot be undone.",{p.x+50.667,p.y+210,424,32},true)
  game_menu_draw_button(renderer,menu,20,"Cancel",game_menu_ok_rect(false),mx,my)
  game_menu_draw_button(renderer,menu,21,"Delete" if b.confirm==.DELETE else "Overwrite",game_menu_ok_rect(true),mx,my)
  return
 }
 list:=save_browser_list_rect(b.loading);game_menu_fill(renderer,menu,list.x,list.y,list.w,list.h,0,0,0,150)
 clip:=game_menu_transform_rect(menu,list);clip_rect:=sdl.Rect{i32(clip.x),i32(clip.y),i32(clip.w),i32(clip.h)};_=sdl.SetRenderClipRect(renderer,&clip_rect)
 for row in 0..<GAME_SAVE_BROWSER_ROWS {
  index:=b.first+row;if index>=len(b.entries) {break}
  r:=sdl.FRect{list.x,list.y+f32(row)*list.h/GAME_SAVE_BROWSER_ROWS,list.w,list.h/GAME_SAVE_BROWSER_ROWS}
  if index==b.selected {game_menu_fill(renderer,menu,r.x,r.y,r.w,r.h,105,70,26,180)}
  game_menu_text(renderer,menu,4+row,b.entries[index].name,{r.x+8,r.y,r.w-16,r.h},false,index==b.selected)
 }
 if len(b.entries)==0 {game_menu_text(renderer,menu,4,"No saved games",{list.x+8,list.y,list.w-16,32})}
 _=sdl.SetRenderClipRect(renderer,nil)
 game_menu_draw_sprite(renderer,menu,menu.widgets,"scroll_up",list.x+list.w+4,list.y,20,24)
 game_menu_draw_sprite(renderer,menu,menu.widgets,"scroll_down",list.x+list.w+4,list.y+list.h-24,20,24)
 track:=save_browser_scroll_track(b.loading);thumb:=save_browser_scroll_thumb(b)
 game_menu_draw_sprite(renderer,menu,menu.widgets,"scroll_v",track.x+3,track.y,track.w-6,track.h)
 game_menu_draw_sprite(renderer,menu,menu.widgets,"scrollbar_cursor",thumb.x,thumb.y,thumb.w,thumb.h)
 if menu.page==.SAVE {
 if !menu.frontend {game_menu_text(renderer,menu,12,"Game Name" if menu.page==.SAVE else "Selected Game",{list.x,p.y+60,424,20})}
 r:=save_browser_input_rect();game_menu_fill(renderer,menu,r.x,r.y,r.w,r.h,0,0,0,150)
 clip=game_menu_transform_rect(menu,r);clip_rect={i32(clip.x),i32(clip.y),i32(clip.w),i32(clip.h)};_=sdl.SetRenderClipRect(renderer,&clip_rect)
 if b.replace_name && menu.page==.SAVE {game_menu_fill(renderer,menu,r.x+4,r.y+2,r.w-8,r.h-4,80,65,30,190)}
 game_menu_text(renderer,menu,13,save_browser_name(b),{r.x+8,r.y,r.w-16,r.h})
 _=sdl.SetRenderClipRect(renderer,nil)
 }
 game_menu_draw_button(renderer,menu,14,"Save" if menu.page==.SAVE else "Load",save_browser_action_rect(false,b.loading),mx,my,menu.page==.SAVE || len(b.entries)>0)
 if menu.page==.SAVE {game_menu_draw_button(renderer,menu,15,"Delete",save_browser_action_rect(true),mx,my,len(b.entries)>0)}
 game_menu_draw_button(renderer,menu,20,"Cancel",save_browser_cancel_rect(),mx,my)
}

// The frontend and campaign menu share the same catalog and confirmations.
run_frontend_saved_games :: proc(renderer:^sdl.Renderer,window:^sdl.Window,background:^sdl.Texture,data_dir:string,audio:^Frontend_Audio,screenshot:string="",save_directory:string="") -> (path:string,quit:bool) {
 menu,ok:=game_menu_create(renderer,data_dir,true);if !ok {return "",false};defer game_menu_destroy(&menu)
 ttf.CloseFont(menu.font);ttf.CloseFont(menu.render_font)
 font_path,_:=strings.clone_to_cstring(fmt.tprintf("%s/Font/BLQ55.ttf",data_dir),context.temp_allocator)
 menu.font=ttf.OpenFont(font_path,11);menu.render_font=ttf.OpenFont(font_path,44)
 if menu.font==nil || menu.render_font==nil {return "",false}
 menu.frontend=true;menu.saves.directory=save_directory;game_menu_save_open(&menu,.LOAD)
 _=sdl.StartTextInput(window);defer _=sdl.StopTextInput(window)
 mx,my:=f32(-1),f32(-1)
 for {
  e:sdl.Event
  for sdl.PollEvent(&e) {
   _=sdl.ConvertEventToRenderCoordinates(renderer,&e)
   if e.type==.QUIT || e.type==.WINDOW_CLOSE_REQUESTED {return "",true}
   if e.type==.MOUSE_MOTION {mx,my=e.motion.x,e.motion.y}
   if e.type==.MOUSE_BUTTON_DOWN || e.type==.MOUSE_BUTTON_UP {mx,my=e.button.x,e.button.y}
   if e.type==.MOUSE_BUTTON_DOWN || e.type==.MOUSE_BUTTON_UP {e.button.x=GAME_MENU_PANEL.x+50.667+(e.button.x-184)/0.66;e.button.y=GAME_MENU_PANEL.y+80+(e.button.y-60)/0.66}
   if e.type==.MOUSE_MOTION {e.motion.x=GAME_MENU_PANEL.x+50.667+(e.motion.x-184)/0.66;e.motion.y=GAME_MENU_PANEL.y+80+(e.motion.y-60)/0.66}
   action,_:=game_menu_save_event(&menu,e,0)
   if action!=.NONE {_=frontend_audio_click(audio)}
   if action==.RESUME || menu.page==.MAIN {return "",false}
   if action==.LOAD {
    save,valid:=game_save_load(menu.saves.target)
    if valid {game_save_destroy(&save);return strings.clone(menu.saves.target),false}
    menu.status="Invalid or unsupported saved game."
   }
  }
  _=sdl.SetRenderDrawColor(renderer,16,12,8,255);_=sdl.RenderClear(renderer)
  src:=sdl.FRect{640,0,3840,2160};dst:=sdl.FRect{0,0,640,360};_=sdl.RenderTexture(renderer,background,&src,&dst)
  frontend_draw_sprite(renderer,menu.graphics,"title_banner_blank",145,0,350,53)
  game_menu_text(renderer,&menu,0,"Load Game",{180,25,280,22},true)
  frontend_draw_nine_slice(renderer,menu.graphics,"frame_small02",{160,54,320,262},40,5)
  menu.transform_scroll=true;game_menu_save_draw(renderer,&menu,GAME_MENU_PANEL.x+50.667+(mx-184)/0.66,GAME_MENU_PANEL.y+80+(my-60)/0.66)
  if menu.status!="" {game_menu_text(renderer,&menu,30,menu.status,{GAME_MENU_PANEL.x+50.667,GAME_MENU_PANEL.y+440,424,28})}
  menu.transform_scroll=false
  if screenshot!="" {
   surface:=sdl.RenderReadPixels(renderer,nil);if surface!=nil {path,_:=strings.clone_to_cstring(screenshot,context.temp_allocator);_=img.SavePNG(surface,path);sdl.DestroySurface(surface)}
   return "",false
  }
  sdl.RenderPresent(renderer);sdl.Delay(16)
 }
}
