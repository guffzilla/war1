package warcraft2

import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import network "../../shared/network"
import sdl "vendor:sdl3"
import arena_player "../../shared/player"
import ttf "vendor:sdl3/ttf"

online_local_map_choice: int
Online_Button :: struct {rect: sdl.FRect,label: string,action,value: int}
online_button :: proc(buttons: ^[dynamic]Online_Button,x,y,w,h: f32,label: string,action: int,value: int=0) {append(buttons,Online_Button{{x,y,w,h},label,action,value})}
online_text :: proc(renderer: ^sdl.Renderer,font: ^ttf.Font,x,y: f32,text: string) {
 label:=frontend_label_create(renderer,font,text);defer frontend_label_destroy(&label)
 frontend_draw_label(renderer,label,x,y)
}
online_contains :: proc(rect: sdl.FRect,x,y: f32) -> bool {return x>=rect.x && y>=rect.y && x<rect.x+rect.w && y<rect.y+rect.h}
online_default_name :: proc() -> string {return arena_player.Demo_Name if arena_player.Demo_Active else "Player"}

online_map_supports :: proc(index: int,army: u8) -> bool {
 catalog:=online_state.lobby.maps
 if len(catalog)==0 {catalog=online_metadata.catalog[:]}
 if index<0 || index>=len(catalog) {return false}
 scenario:=catalog[index]
 slots:=scenario.start_slots if army==1 else scenario.slots
 count:=0
 for enabled,slot in slots {
  if enabled {count+=1}
  if online_state.lobby.players[slot].occupied && !enabled {return false}
 }
 return count>=2
}

run_online_lobby :: proc(renderer: ^sdl.Renderer,window: ^sdl.Window,background: ^sdl.Texture,widgets: Frontend_Sprite_Atlas,font: ^ttf.Font,data_dir: string,menu_audio: ^Frontend_Audio=nil) -> (string,bool) {
 if !online_prepare(data_dir) {
  message,_:=strings.clone_to_cstring(online_error,context.temp_allocator)
  _=sdl.ShowSimpleMessageBox({.ERROR},"Warcraft II Multiplayer",message,window)
  online_leave();return "",false
 }
 if arena_player.Replay_Path!="" && arena_player.Replay_Game==network.WARCRAFT2 {
  replay_path:=strings.clone(arena_player.Replay_Path);delete(arena_player.Replay_Path);delete(arena_player.Replay_Game);arena_player.Replay_Path="";arena_player.Replay_Game=""
  _=online_send(Online_Request{op="replay_open",server=replay_path});delete(replay_path)
 }
 success:=false
 defer {if !success {online_leave()}}
 _=sdl.StartTextInput(window);defer { _=sdl.StopTextInput(window) }
 page,focus,selected_observer:=0,0,0
 browser_next_poll:u64
 name: [64]u8;address: [256]u8;chat: [256]u8
 online_buffer_set(name[:],online_default_name())
 online_buffer_set(address[:],"http://127.0.0.1:4283")
 directory:=string("https://us-east.wcarena.com");auth:=string("https://auth.wcarena.com")
 if value,ok:=os.lookup_env("WRA_SERVER_URL",context.temp_allocator);ok {directory=value}
 if value,ok:=os.lookup_env("WRA_AUTH_URL",context.temp_allocator);ok {auth=value}
 observe:=false
 buttons:=make([dynamic]Online_Button);defer delete(buttons)
 for {
  online_pump()
  if page==1 && !online_joined && !online_connecting && sdl.GetTicks()>=browser_next_poll {
   sync.lock(&online_mutex);busy:=online_busy || len(online_requests)>0;sync.unlock(&online_mutex)
   if !busy {browser_next_poll=sdl.GetTicks()+2000;_=online_send(Online_Request{op="browse",server=directory})}
  }
  if online_joined && online_state.has_view && (online_state.lobby.running || online_state.lobby.finished) {
   index:=online_local_map_index(int(online_state.lobby.settings.map_index))
   if index>=0 && index<len(online_metadata.maps) {
    online_active=true;online_has_view=false;online_sound_sequence=0
    success=true;return strings.clone(online_metadata.maps[index].path),true
   }
  }
  clear(&buttons)
  online_button(&buttons,20,328,100,24,"Leave" if online_joined else "Back",-1)
  if !online_joined {
   if page==0 {
    online_button(&buttons,180,80,280,36,"Local LAN",3)
    online_button(&buttons,180,130,280,36,"Direct Connect",2)
    online_button(&buttons,180,180,280,36,"Server",1)
    online_button(&buttons,180,230,280,36,"Replays (.wca2)",40)
    online_button(&buttons,180,280,280,36,"Ranked",50)
   } else if page==6 {
    if online_ranked_searching {online_text(renderer,font,20,210,online_buffer(online_party_roster[:]))} else {online_text(renderer,font,20,210,"Share party code; everyone selects the same mode and Find Match.")}
    for mode in 0..<5 {label:=ONLINE_RANKED_MODES[mode];if online_ranked_mode==mode {label=fmt.tprintf("[%s]",label)};online_button(&buttons,45+f32(mode)*110,70,100,32,label,60+mode)}
    online_button(&buttons,180,120,280,36,"Find Match - Human",51)
    online_button(&buttons,180,170,280,36,"Find Match - Orc",52)
    if online_ranked_searching {online_button(&buttons,180,230,280,36,"Cancel Search",53)}
    if online_ranked_mode>0 && online_ranked_mode<4 {
     online_button(&buttons,20,270,190,28,"Create Party",65)
     online_button(&buttons,225,270,190,28,"Paste Party Code",66)
     online_button(&buttons,430,270,190,28,"Clear Party",67)
    }
   } else if page==5 {
    online_button(&buttons,20,45,140,24,"Refresh Replays",40)
    online_button(&buttons,170,45,140,24,"Previous",41)
    online_button(&buttons,320,45,140,24,"Next",42)
    online_button(&buttons,470,45,140,24,"Open Folder",44)
    start:=online_replay_page*8
    for i in start..<min(start+8,online_replay_count) {online_button(&buttons,20,80+f32(i-start)*25,590,23,online_buffer(online_replay_files[i].name[:]),43,i)}
   } else if page==1 {
    online_button(&buttons,20,45,140,24,"Create Game",14)
    online_button(&buttons,170,45,140,24,"Join Game",15)
    online_button(&buttons,320,45,140,24,"Observe Game",16)
    online_button(&buttons,470,45,140,24,"Refresh",4)
    for i in 0..<min(8,online_server_count) {online_button(&buttons,20,80+f32(i)*25,590,23,fmt.tprintf("%s%s","> " if online_selected_server==i else "",online_buffer(online_servers[i].name[:])),6,i)}
   } else if page==3 {
    online_button(&buttons,20,45,280,24,"Refresh Games",4)
    online_button(&buttons,330,45,280,24,"Host LAN Game",5)
    for i in 0..<min(8,online_server_count) {online_button(&buttons,20,80+f32(i)*25,590,23,online_buffer(online_servers[i].name[:]),6,i)}
    online_button(&buttons,20,292,260,24,fmt.tprintf("Name: %s_",online_buffer(name[:])),7)
   } else if page==2 {
    online_button(&buttons,30,80,580,30,fmt.tprintf("Name: %s_",online_buffer(name[:])),7)
    online_button(&buttons,30,125,580,30,fmt.tprintf("Address: %s_",online_buffer(address[:])),8)
    online_button(&buttons,180,230,280,32,"Connect",9)
   }
   if page==2 || page==3 {online_button(&buttons,330,292,280,24,"Join as Observer" if observe else "Join as Player",13)}
  } else if len(online_state.lobby.maps)==0 {
  } else {
   lobby:=online_state.lobby
   map_name:="Map"
   if int(lobby.settings.map_index)<len(lobby.maps) {map_name=lobby.maps[lobby.settings.map_index].name}
   online_button(&buttons,20,40,175,26,map_name,20)
   if online_seat==lobby.host {online_button(&buttons,200,40,65,26,"My Maps",33)}
   online_button(&buttons,275,40,145,26,"One Worker" if lobby.settings.army==1 else "Map Default",32)
   online_button(&buttons,430,40,75,26,fmt.tprintf("Speed %d",lobby.settings.speed+1),21)
   online_button(&buttons,515,40,100,26,"Shared Vision" if lobby.settings.shared_vision else "Own Vision",22)
   resource_names:=[5]string{"Map Default","Random","Low","Medium","High"}
   online_button(&buttons,20,230,260,20,fmt.tprintf("Resources: %s",resource_names[min(int(lobby.settings.resources),4)]),34)
   scenario:=lobby.maps[lobby.settings.map_index]
   slots:=scenario.start_slots if lobby.settings.army==1 else scenario.slots
   for p,slot in lobby.players {
    y:=f32(76+slot*18)
    if p.occupied {
     online_button(&buttons,20,y,245,17,fmt.tprintf("%d. %s (%s)",slot+1,p.name,"Orc" if p.race==1 else "Human"),31,slot)
     online_button(&buttons,275,y,90,17,fmt.tprintf("Team %d",p.team+1),23,slot)
     online_button(&buttons,375,y,110,17,"Ready" if p.ready else "Not Ready",24,slot)
     if online_seat==lobby.host || online_seat==slot {online_button(&buttons,495,y,120,17,"Observer",25,slot)}
    } else {online_button(&buttons,20,y,595,17,fmt.tprintf("%d. %s",slot+1,"Open" if slots[slot] else "Unavailable on this map"),0)}
   }
   online_button(&buttons,290,230,110,20,"Play" if online_seat>=8 else "Observe",26)
   if len(lobby.observers)>0 {
    selected_observer=selected_observer%len(lobby.observers)
    online_button(&buttons,410,230,205,20,fmt.tprintf("Watching: %s",lobby.observers[selected_observer].name),27)
    if online_seat==lobby.host {online_button(&buttons,480,257,135,22,"Make Player",28)}
   }
   online_button(&buttons,20,290,470,24,fmt.tprintf("Chat: %s_",online_buffer(chat[:])),29)
   if online_seat==lobby.host {online_button(&buttons,500,290,115,24,"Start Game",30)}
  }
  event: sdl.Event
  for sdl.PollEvent(&event) {
   _=sdl.ConvertEventToRenderCoordinates(renderer,&event)
   if event.type==.QUIT || event.type==.WINDOW_CLOSE_REQUESTED {return "",false}
   if event.type==.KEY_DOWN {
    if event.key.scancode==.ESCAPE {return "",false}
    if event.key.scancode==.BACKSPACE && (online_joined || page==2 || page==3) {
     field:=chat[:] if online_joined else name[:] if focus==1 else address[:]
     n:=len(online_buffer(field));if n>0 {field[n-1]=0}
    }
    if event.key.scancode==.RETURN && online_joined && len(online_buffer(chat[:]))>0 {_=online_send_data("chat",struct {text: string,allies: bool}{online_buffer(chat[:]),false});chat={}}
   }
   if event.type==.TEXT_INPUT && (online_joined || page==2 || page==3) {
    field:=chat[:] if online_joined else name[:] if focus==1 else address[:]
    text:=string(event.text.text)
    online_buffer_set(field,fmt.tprintf("%s%s",online_buffer(field),text))
   }
   if event.type!=.MOUSE_BUTTON_DOWN || event.button.button!=sdl.BUTTON_LEFT {continue}
   for button in buttons {if online_contains(button.rect,event.button.x,event.button.y) {
     _=frontend_audio_click(menu_audio)
    action:=button.action
    if action==-1 {return "",false}
    if action==1 || action==2 || action==3 {page=action;online_server_count=0;online_selected_server=-1;browser_next_poll=sdl.GetTicks()+2000;focus=0;online_set_error("");if action!=2 {_=online_send(Online_Request{op="browse" if action==1 else "discover",server=directory})}}
    if action==4 {online_set_error("");_=online_send(Online_Request{op="browse" if page==1 else "discover",server=directory})}
    if action==40 {page=5;_=online_send(Online_Request{op="replay_list"})}
    if action==50 {page=6;online_set_error("Sign in to your Arena account on the launcher first.")}
    if action>=60 && action<65 && !online_ranked_searching {online_ranked_mode=action-60;online_party_code={};online_set_error(fmt.tprintf("Ranked %s selected",ONLINE_RANKED_MODES[online_ranked_mode]))}
    if action==65 && !online_ranked_searching {_=online_send(Online_Request{op="ladder_party_create",auth=auth,mode=ONLINE_RANKED_MODES[online_ranked_mode]})}
    if action==66 && !online_ranked_searching {value:=sdl.GetClipboardText();if value!=nil {online_buffer_set(online_party_code[:],string(cast(cstring)value));sdl.free(value);online_set_error("Party code pasted.")}}
    if action==67 && !online_ranked_searching {online_party_code={};online_set_error("Solo queue selected.")}
    if (action==51 || action==52) && !online_ranked_searching {online_set_error("Joining ranked queue...");_=online_send(Online_Request{op="ladder_queue",auth=auth,mode=ONLINE_RANKED_MODES[online_ranked_mode],party_code=online_buffer(online_party_code[:]),race=u8(action-51)})}
    if action==53 && online_ranked_searching {_=online_send(Online_Request{op="ladder_cancel"})}
    if action==44 {_=online_send(Online_Request{op="replay_folder"})}
    if action==41 {online_replay_page=max(0,online_replay_page-1)}
    if action==42 {online_replay_page=min(max(0,(online_replay_count-1)/8),online_replay_page+1)}
    if action==43 && !online_connecting {online_has_view=false;online_sound_sequence=0;online_connecting=online_send(Online_Request{op="replay_open",server=online_buffer(online_replay_files[button.value].path[:])})}
    if action==7 {focus=1};if action==8 {focus=2};if action==13 {observe=!observe}
    if action==6 {
     if page==1 {online_selected_server=button.value} else {
      online_buffer_set(address[:],online_buffer(online_servers[button.value].url[:]))
      observe=online_servers[button.value].running && !online_servers[button.value].rejoin;action=9
     }
    }
    if (action==14 || action==15 || action==16) && !online_connecting {
     if action!=14 && (online_selected_server<0 || online_selected_server>=online_server_count) {online_set_error("Select a game first, or choose Create Game.");continue}
     endpoint:=directory
     if action!=14 {
      row:=online_servers[online_selected_server]
      if action==16 && !row.can_observe || action==15 && !row.can_join && !row.rejoin {online_set_error("This game cannot accept that role. Choose Observe for a game in progress.");continue}
      endpoint=online_buffer(row.url[:])
     }
     online_set_error("Creating game..." if action==14 else "Joining game...")
     online_connecting=online_send(Online_Request{op="create" if action==14 else "resume",server=endpoint,auth=auth,role="observer" if action==16 else "player"})
    }
    if (action==5 || action==9) && !online_connecting {
     op:="host" if action==5 else "join"
     online_connecting=online_send(Online_Request{op=op,server=online_buffer(address[:]),auth=auth,name=online_buffer(name[:]),role="observer" if observe else "player"})
    }
    if online_joined {
     if action==33 && online_seat==online_state.lobby.host {
      local:=make([dynamic]int,0,0,context.temp_allocator)
      for item,i in online_metadata.maps {if !strings.has_prefix(item.path,online_data_dir) || strings.has_suffix(strings.to_lower(item.path,context.temp_allocator),".wcamap") {append(&local,i)}}
      if len(local)==0 {online_set_error("Save a map in My Maps first.")} else {
       index:=local[online_local_map_choice%len(local)];online_local_map_choice+=1
       item:=online_metadata.maps[index];online_set_error(fmt.tprintf("Hosting map: %s",item.name));_=online_send_data("host_map",struct {path,name: string}{item.path,item.name})
      }
     }
     lobby:=online_state.lobby
     if online_seat==lobby.host && (action==20 || action==21 || action==22 || action==32 || action==34) {
      settings:=lobby.settings
      if action==20 {
       for offset in 1..=len(lobby.maps) {
        candidate:=(int(settings.map_index)+offset)%len(lobby.maps)
        if online_map_supports(candidate,settings.army) {settings.map_index=u32(candidate);break}
        if online_map_supports(candidate,1-settings.army) {settings.map_index=u32(candidate);settings.army=1-settings.army;break}
       }
      }
      if action==32 {
       if !online_map_supports(int(settings.map_index),1-settings.army) {online_set_error("This army mode cannot support the occupied slots on this map.");continue}
       settings.army=1-settings.army
      }
      if action==34 {settings.resources=(settings.resources+1)%5}
      if action==21 {settings.speed=(settings.speed+1)%7};if action==22 {settings.shared_vision=!settings.shared_vision}
      _=online_send_data("settings",settings)
     }
     if (action==23 || action==24 || action==31) && button.value==online_seat && online_seat<8 {
      p:=lobby.players[online_seat]
      _=online_send_data("player",struct {race,team: u8,ready: bool,map_id: string}{1-p.race if action==31 else p.race,(p.team+1)%8 if action==23 else p.team,!p.ready if action==24 else false,online_ready_map_id()})
     }
     if action==25 || action==26 || action==28 {
      seat:=button.value if action==25 else lobby.observers[selected_observer].seat if action==28 else online_seat
      _=online_send_data("role",struct {seat: int,role: string}{seat,"player" if action==28 || action==26 && online_seat>=8 else "observer"})
     }
     if action==27 && len(lobby.observers)>0 {selected_observer=(selected_observer+1)%len(lobby.observers)}
     if action==30 {_=online_send(Online_Request{op="start"})}
    }
    break
   }}
  }
  _=sdl.SetRenderDrawColor(renderer,10,15,22,255);_=sdl.RenderClear(renderer)
  _=sdl.RenderTexture(renderer,background,nil,nil)
  panel:=sdl.FRect{10,8,620,350};_=sdl.SetRenderDrawColor(renderer,5,9,14,225);_=sdl.RenderFillRect(renderer,&panel)
  online_text(renderer,font,210,12,"Warcraft II Multiplayer")
  for button in buttons {
   label:=frontend_label_create(renderer,font,button.label)
   scale:=min(f32(1),min((button.rect.w-12)/max(f32(1),label.w),(button.rect.h-6)/max(f32(1),label.h)))
   fitted:=label;fitted.w*=scale;fitted.h*=scale
   frontend_draw_button_at(renderer,widgets,fitted,button.rect,false);frontend_label_destroy(&label)
  }
  if !online_joined && page==1 && online_server_count==0 {online_text(renderer,font,25,95,"No games are open. Choose Create Game to host one.")}
  if online_joined && len(online_state.lobby.maps)==0 {online_text(renderer,font,180,130,"Loading lobby...")}
  if online_joined {
   lines:=online_state.chat
   chat_clip:=sdl.Rect{20,251,450,36};_=sdl.SetRenderClipRect(renderer,&chat_clip)
   for line,i in lines[max(0,len(lines)-2):] {online_text(renderer,font,25,252+f32(i)*17,fmt.tprintf("%s: %s",line.name,line.text))}
   _=sdl.SetRenderClipRect(renderer,nil)
  }
  online_text(renderer,font,130,330,"Joining / downloading map..." if online_connecting else online_error)
  update_menu_cursor(window)
  _=sdl.RenderPresent(renderer);sdl.Delay(16)
 }
}

// Catalog order and filenames are local details. Resolve authoritative choices
// using the raw PUD content ID advertised in the lobby.
online_local_map_index :: proc(remote_index:int) -> int {
 if remote_index<0 || remote_index>=len(online_state.lobby.maps) {return -1}
 id:=online_state.lobby.maps[remote_index].id
 if id=="" {return remote_index if remote_index<len(online_metadata.maps) else -1}
 for item,i in online_metadata.catalog {if item.id==id {return i}}
 return -1
}
online_ready_map_id :: proc() -> string {
 index:=online_local_map_index(int(online_state.lobby.settings.map_index))
 if index<0 {online_set_error("The selected map is not installed. Choose a shared map before readying.");return ""}
 return online_metadata.catalog[index].id
}
