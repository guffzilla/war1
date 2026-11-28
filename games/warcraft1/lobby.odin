package warcraft1

import "core:fmt"
import "core:sync"
import "core:thread"
import "core:net"
import sdl "vendor:sdl3"

NET_MAX_PLAYERS :: 8
OWNER_CAPACITY :: NET_MAX_PLAYERS+1
net_reading_legacy_map: bool
native_playable_owners :: proc() -> int {return NET_MAX_PLAYERS if net_session_active && !net_reading_legacy_map else 4}
native_owner_count :: proc() -> int {return OWNER_CAPACITY if net_session_active && !net_reading_legacy_map else 5}
native_neutral_owner :: proc() -> u8 {return u8(NET_MAX_PLAYERS) if net_session_active && !net_reading_legacy_map else 4}

Net_Lobby_Player :: struct {occupied,ready: bool, race,team: u8, name: [32]u8}
Net_Lobby :: struct {
 players: [NET_MAX_PLAYERS]Net_Lobby_Player,
 map_index,speed,resources,army: u8,
 seed: u32,
 shared_vision: bool,
 match_started,loading: bool,
}
NET_PLAYER_COLORS := PLAYER_TEAM_COLORS
net_lobby: Net_Lobby
net_session_active: bool
net_lobby_error: string
net_player_name: [32]u8
net_join_address: [128]u8
net_input: [160]u8
net_input_focus: int // 1 name, 2 address, 3 chat
net_chat_open,net_chat_allies: bool
Net_Chat_Line :: struct {text: [224]u8}
net_chat_lines: [64]Net_Chat_Line
net_chat_count: int
net_chat_scroll: int
net_chat_show_until: u64
net_chat_last_send: [NET_MAX_PLAYERS]u64
net_expected_setup_hash: u32
net_local_eliminated: bool

net_buffer_string :: proc(bytes: []u8) -> string {
 end:=0;for end<len(bytes) && bytes[end]!=0 {end+=1};return string(bytes[:end])
}
net_buffer_set :: proc(bytes: []u8,value: string) {
 for &b in bytes {b=0}
 used:=0
 for i in 0..<len(value) {
  ch:=value[i]
  if used>=len(bytes)-1 {break}
  if ch<32 || ch==127 {continue}
  bytes[used]=ch;used+=1
 }
 // A fixed field must not end in a partial UTF-8 sequence.
 if used==len(bytes)-1 && used<len(value) {
  for used>0 && bytes[used-1]&0xc0==0x80 {used-=1;bytes[used]=0}
  if used>0 && bytes[used-1]>=0xc0 {used-=1;bytes[used]=0}
 }
}
net_teams_allied :: proc(a,b: u8) -> bool {
 if a==b {return true}
 if !net_session_active && custom_game_active && current_scenario.editor_teams_configured && a<4 && b<4 {return current_scenario.editor_teams[a]==current_scenario.editor_teams[b]}
 return net_session_active && net_lobby.match_started && a<NET_MAX_PLAYERS && b<NET_MAX_PLAYERS &&
  net_lobby.players[a].occupied && net_lobby.players[b].occupied && net_lobby.players[a].team==net_lobby.players[b].team
}
net_chat_add :: proc(value: string) {
 remaining:=value
 for len(remaining)>0 {
  end:=min(104,len(remaining))
  if end<len(remaining) {
   for end>0 && remaining[end]&0xc0==0x80 {end-=1}
   for i:=end-1;i>end/2;i-=1 {if remaining[i]==' ' {end=i;break}}
  }
  if end<=0 {break}
  if net_chat_count==len(net_chat_lines) {for i in 1..<len(net_chat_lines) {net_chat_lines[i-1]=net_chat_lines[i]};net_chat_count-=1}
  net_buffer_set(net_chat_lines[net_chat_count].text[:],remaining[:end]);net_chat_count+=1
  remaining=remaining[end:];for len(remaining)>0 && remaining[0]==' ' {remaining=remaining[1:]}
 }
 net_chat_show_until=sdl.GetTicks()+12000;net_chat_scroll=0
}
net_lobby_packet :: proc(kind: Net_Message_Kind) -> Net_Packet {
 p:=Net_Packet{kind=kind}
 p.payload[0],p.payload[1],p.payload[2],p.payload[3]=net_lobby.map_index,net_lobby.speed,net_lobby.resources,net_lobby.army
 net_put_u32(p.payload[:],4,net_lobby.seed);p.payload[8]=u8(1) if net_lobby.shared_vision else 0
 for &player,i in net_lobby.players {
  at:=16+i*40
  p.payload[at]=u8(1) if player.occupied else 0;p.payload[at+1]=u8(1) if player.ready else 0
  p.payload[at+2],p.payload[at+3]=player.race,player.team
  copy(p.payload[at+4:at+36],player.name[:])
 }
 return p
}
net_lobby_read :: proc(packet: Net_Packet) -> bool {
 b:=packet.payload
 if b[0]<5 || b[0]>=26 || b[1]>6 || b[2]>2 || b[3]>2 || b[8]>1 {return false}
 next:=net_lobby
 next.map_index,next.speed,next.resources,next.army=b[0],b[1],b[2],b[3]
 next.seed=net_get_u32(b[:],4);next.shared_vision=b[8]!=0
 for &player,i in next.players {
  at:=16+i*40
  if b[at]>1 || b[at+1]>1 || b[at+2]>1 || b[at+3]>=NET_MAX_PLAYERS {return false}
  player.occupied,player.ready=b[at]!=0,b[at+1]!=0;player.race,player.team=b[at+2],b[at+3]
  net_buffer_set(player.name[:],net_buffer_string(b[at+4:at+36]))
 }
 net_lobby=next;return true
}
net_lobby_invalidate_ready :: proc() {
 for &p in net_lobby.players {p.ready=false}
 net_lobby.players[0].ready=true
}
net_lobby_publish :: proc() {if net_host_mode {_=net_broadcast(net_lobby_packet(.Lobby_State))}}
net_lobby_enter :: proc() {
 if net_buffer_string(net_player_name[:])=="" {net_buffer_set(net_player_name[:],"Player")}
 if net_buffer_string(net_join_address[:])=="" {net_buffer_set(net_join_address[:],"127.0.0.1:4281")}
 stop_campaign_briefing_media();startup_splash_screen=false;briefing_screen=false;game_started=false
 menu_page=6;net_lobby_error="";net_input_focus=1
 online_enter()
 _=sdl.StartTextInput(game_window)
}
net_lobby_leave :: proc() {
 if online_enabled {online_leave()}
 net_shutdown();net_session_active=false;network_active=false;game_started=false;paused=false;mission_result=0
 net_lobby={};net_chat_count=0;net_chat_open=false;net_input_focus=0
 _=sdl.StopTextInput(game_window);menu_page=0
}
net_lobby_host :: proc() {
 if online_enabled {online_page=3;online_connect("",true);return}
 if net_buffer_string(net_player_name[:])=="" {net_lobby_error="Enter a player name";return}
 net_shutdown();net_lobby={map_index=5,speed=u8(game_speed),seed=1,shared_vision=true}
 net_lobby.players[0]={occupied=true,ready=true,team=0,name=net_player_name}
 local_player_team=0;net_chat_count=0;net_chat_scroll=0;net_chat_last_send={};net_session_active=true
 if !net_start_host(4281,0) {net_session_active=false;net_lobby_error="Could not listen on TCP port 4281";return}
 net_input_focus=3;net_chat_add("Game created. Other players can join your address on TCP port 4281.")
}
net_lobby_join :: proc() {
 if online_enabled {net_buffer_set(online_server[:],net_buffer_string(net_join_address[:]));online_page=2;online_connect();return}
 if net_buffer_string(net_player_name[:])=="" {net_lobby_error="Enter a player name";return}
 net_shutdown();net_lobby={};net_chat_count=0;net_chat_scroll=0;net_chat_last_send={};net_session_active=true
 if !net_start_client(net_buffer_string(net_join_address[:]),0) {net_session_active=false;net_lobby_error="Could not start connection";return}
 net_input_focus=3;net_lobby_error="Connecting..."
}
net_lobby_change_player :: proc(slot: int,race,team: u8,ready: bool) {
 if online_enabled {if !online_observer && slot==int(local_player_team) {_=online_send_data("player",struct {race,team: u8,ready: bool,map_id: string}{race,team,ready,net_buffer_string(online_current_map_id[:])})};return}
 if !net_lobby.players[slot].occupied || net_lobby.match_started {return}
 if net_host_mode {
  if net_lobby.players[slot].race!=race || net_lobby.players[slot].team!=team {net_lobby_invalidate_ready()}
  net_lobby.players[slot].race,net_lobby.players[slot].team=race,team
  net_lobby.players[slot].ready=ready;net_lobby_publish()
 } else if slot==int(local_player_team) {
  p:=Net_Packet{kind=.Lobby_Change,player=local_player_team}
  p.payload[0],p.payload[1],p.payload[2]=race,team,u8(1) if ready else 0
  copy(p.payload[4:36],net_player_name[:])
  if !net_send_packet(net_runtime.socket,p) {net_set_failure()}
 }
}
net_lobby_can_start :: proc() -> bool {
 if online_enabled {
  if !online_joined || online_seat!=online_host || online_loaded || online_starting {return false}
  count:=0;opposing:=false;first_team:=-1
  for p in net_lobby.players {if p.occupied {count+=1;if !p.ready {return false};if first_team<0 {first_team=int(p.team)} else if int(p.team)!=first_team {opposing=true}}}
  return count>=2 && opposing
 }
 if !net_host_mode || net_lobby.match_started || net_has_failed() {return false}
 count:=0;opponent:=false
 for p in net_lobby.players {if p.occupied {count+=1;if !p.ready {return false};if p.team!=net_lobby.players[0].team {opponent=true}}}
 return count>=2 && opponent
}
net_lobby_load_match :: proc() {
 net_lobby.match_started=true;net_lobby.loading=true;net_local_eliminated=false;net_reset_fog()
 team:=local_player_team;game_speed=int(net_lobby.speed)
 path:=custom_map_path_for_index(int(net_lobby.map_index))
 ok:=open_mission(int(net_lobby.players[0].race),int(net_lobby.map_index)+1,path)
 net_lobby.loading=false;local_player_team=team
 if ok && net_setup_hash(current_scenario)!=net_expected_setup_hash {campaign_error="Map/setup differs from the host; all players need matching game data";ok=false}
 if !ok {game_started=false;menu_page=6;net_lobby_error=campaign_error;net_set_failure()
 } else {
  network_active=true;for owner in 0..<NET_MAX_PLAYERS {team_score[owner]=300};_=set_local_player_team(team);update_visibility()
  mission_title="Multiplayer";net_input_focus=0;net_chat_open=false;_=sdl.StopTextInput(game_window)
  net_chat_add("Match loaded. Enter: chat. Tab while typing: Everyone / Allies.")
 }
 if net_host_mode {net_runtime.peers[0].loaded=ok
 } else {if !net_send_packet(net_runtime.socket,Net_Packet{kind=.Loaded,flags=0 if ok else 1}) {net_set_failure()}}
}
net_lobby_start :: proc() {
 if online_enabled {if net_lobby_can_start() {online_starting=online_send(Online_Request{op="start"})} else {online_set_error("Need opposing players and everyone ready")};return}
 if !net_lobby_can_start() {net_lobby_error="Need two opposing players and every player ready";return}
 path:=custom_map_path_for_index(int(net_lobby.map_index))
 scenario,err:=make_lobby_scenario(path,int(net_lobby.map_index)+1)
 if err!="" {net_lobby_error=err;return}
 net_expected_setup_hash=net_setup_hash(scenario);release_scenario(&scenario)
 if net_expected_setup_hash==0 {net_lobby_error="The selected map data is unavailable";return}
 packet:=net_lobby_packet(.Start_Game);packet.argument=net_expected_setup_hash
 if !net_broadcast(packet) {net_set_failure();return}
 net_lobby_load_match()
}
net_lobby_handle_packet :: proc(incoming: Net_Packet,source: u8) -> bool {
 packet:=incoming
 if net_host_mode {
  #partial switch packet.kind {
  case .Peer_Joined:
   if net_lobby.match_started {
    _=net_send_peer(int(source),Net_Packet{kind=.Reject})
    sync.lock(&net_runtime.mutex);socket:=net_runtime.peers[source].socket;sync.unlock(&net_runtime.mutex)
    if socket!=0 {_=net.shutdown(socket,.Both)}
    return true
   }
   net_lobby.players[source]=Net_Lobby_Player{occupied=true,race=source%2,team=source}
   net_buffer_set(net_lobby.players[source].name[:],net_buffer_string(packet.payload[:32]))
   if net_buffer_string(net_lobby.players[source].name[:])=="" {net_buffer_set(net_lobby.players[source].name[:],fmt.tprintf("Player %d",source+1))}
   net_lobby_invalidate_ready();net_lobby_publish()
   net_chat_add(fmt.tprintf("%s joined",net_buffer_string(net_lobby.players[source].name[:])))
   return true
  case .Peer_Left:
   was_member:=net_lobby.players[source].occupied
   sync.lock(&net_runtime.mutex);peer:=net_runtime.peers[source];net_runtime.peers[source].connected=false;sync.unlock(&net_runtime.mutex)
   if peer.socket!=0 {_=net.shutdown(peer.socket,.Both)}
   if peer.reader!=nil {thread.join(peer.reader);thread.destroy(peer.reader)}
   if peer.socket!=0 {net.close(peer.socket)}
   sync.lock(&net_runtime.mutex);net_runtime.peers[source]={};sync.unlock(&net_runtime.mutex)
   if !was_member {return true}
   if net_lobby.match_started {_=net_broadcast(Net_Packet{kind=.Peer_Left,player=source});net_set_failure()
   } else {net_chat_add(fmt.tprintf("%s left",net_buffer_string(net_lobby.players[source].name[:])));net_lobby.players[source]={};net_lobby_invalidate_ready();net_lobby_publish()}
   return true
  case .Lobby_Change:
   if net_lobby.match_started || !net_lobby.players[source].occupied {return true}
   if packet.payload[0]>1 || packet.payload[1]>=NET_MAX_PLAYERS || packet.payload[2]>1 {return true}
   p:=&net_lobby.players[source]
   if p.race!=packet.payload[0] || p.team!=packet.payload[1] {net_lobby_invalidate_ready()}
   p.race,p.team,p.ready=packet.payload[0],packet.payload[1],packet.payload[2]!=0
   net_buffer_set(p.name[:],net_buffer_string(packet.payload[4:36]));net_lobby_publish();return true
  case .Loaded:
   if net_lobby.match_started && net_lobby.players[source].occupied {if packet.flags!=0 {_=net_broadcast(Net_Packet{kind=.Peer_Left,player=source});net_set_failure()} else {net_runtime.peers[source].loaded=true}}
   return true
  case .Chat: net_chat_relay(packet,source);return true
  case: return false
  }
 } else {
  #partial switch packet.kind {
  case .Welcome: local_player_team=packet.player;net_lobby_error="";return true
  case .Lobby_State: if !net_lobby.match_started && !net_lobby_read(packet) {net_set_failure()};return true
  case .Start_Game:
   if net_lobby.match_started || !net_lobby_read(packet) {net_set_failure();return true}
   net_expected_setup_hash=packet.argument;net_lobby_load_match();return true
  case .Chat: net_chat_receive(packet);return true
  case .Peer_Left: net_set_failure();return true
  case: return false
  }
 }
}
net_chat_receive :: proc(incoming: Net_Packet) {
 packet:=incoming
 if packet.player>=NET_MAX_PLAYERS {return}
 name:=net_buffer_string(net_lobby.players[packet.player].name[:])
 value:=net_buffer_string(packet.payload[:160])
 net_chat_add(fmt.tprintf("%s%s: %s","[Allies] " if packet.flags==1 else "",name,value))
}
net_chat_relay :: proc(incoming: Net_Packet,source: u8) {
 packet:=incoming
 if source>=NET_MAX_PLAYERS || !net_lobby.players[source].occupied || packet.flags>1 {return}
 now:=sdl.GetTicks();if net_chat_last_send[source]!=0 && now-net_chat_last_send[source]<400 {return};net_chat_last_send[source]=now
 p:=packet;p.player=source;net_buffer_set(p.payload[:160],net_buffer_string(packet.payload[:160]))
 if net_buffer_string(p.payload[:160])=="" {return}
 for i in 1..<NET_MAX_PLAYERS {
  if !net_lobby.players[i].occupied {continue}
  if p.flags==1 && net_lobby.players[i].team!=net_lobby.players[source].team {continue}
  _=net_send_peer(i,p)
 }
 if p.flags==0 || net_lobby.players[0].team==net_lobby.players[source].team {net_chat_receive(p)}
}
net_chat_send :: proc() {
 if online_enabled {
  if online_joined && net_buffer_string(net_input[:])!="" {if online_send_data("chat",struct {text: string,allies: bool}{net_buffer_string(net_input[:]),net_chat_allies}) {net_input={}}}
  return
 }
 if !net_is_connected() || net_buffer_string(net_input[:])=="" {return}
 p:=Net_Packet{kind=.Chat,player=local_player_team,flags=1 if net_chat_allies else 0}
 copy(p.payload[:160],net_input[:])
 if net_host_mode {net_chat_relay(p,0)} else if !net_send_packet(net_runtime.socket,p) {net_set_failure()}
 net_input={}
}
net_text_input :: proc(value: string) {
 if online_enabled && !net_session_active {online_input_text(value);return}
 if net_input_focus==0 {return}
 bytes:=net_input[:]
 if net_input_focus==1 {bytes=net_player_name[:]} else if net_input_focus==2 {bytes=net_join_address[:]}
 old:=net_buffer_string(bytes)
 if len(old)+len(value)<len(bytes) {net_buffer_set(bytes,fmt.tprintf("%s%s",old,value))}
}
net_input_key :: proc(key: sdl.Scancode) -> bool {
 if online_enabled && menu_page==6 && !net_session_active {return online_input_key(key)}
 if !net_session_active && menu_page!=6 {return false}
 if key==.RETURN {
  if game_started && !net_chat_open {net_chat_open=true;net_input_focus=3;_=sdl.StartTextInput(game_window)
  } else if net_input_focus==3 {net_chat_send();if game_started {net_chat_open=false;net_input_focus=0;_=sdl.StopTextInput(game_window)}}
  return true
 }
 if (key==.PAGEUP || key==.PAGEDOWN) && net_input_focus==3 {net_chat_scroll=clamp(net_chat_scroll+(5 if key==.PAGEUP else -5),0,max(0,net_chat_count-5));return true}
 if key==.TAB && !net_session_active {net_input_focus=2 if net_input_focus==1 else 1;return true}
 if key==.TAB && net_input_focus==3 {net_chat_allies=!net_chat_allies;return true}
 if key==.ESCAPE {
  if game_started && mission_result!=0 {net_lobby_leave();return true}
  if net_chat_open {net_chat_open=false;net_input_focus=0;_=sdl.StopTextInput(game_window);return true}
  if !game_started {net_lobby_leave();return true}
 }
 if net_input_focus!=0 {
  if key==.BACKSPACE {
   bytes:=net_input[:];if net_input_focus==1 {bytes=net_player_name[:]} else if net_input_focus==2 {bytes=net_join_address[:]}
   n:=len(net_buffer_string(bytes));if n>0 {n-=1;for n>0 && bytes[n]&0xc0==0x80 {n-=1};for i in n..<len(bytes) {bytes[i]=0}}
  }
  return true
 }
 return false
}

draw_lobby :: proc(r: ^sdl.Renderer) {
 set_color(r,12,18,29);_=sdl.RenderClear(r);draw_frontend_background(r,frontend_background)
 draw_ui_frame(r,frontend_sprites,"frame_paper01",40,28,1200,660,100,FRONTEND_SCALE)
 set_color(r,245,225,180);draw_font_object(r,menu_text,475,42,"Multiplayer Lobby")
 if !net_session_active {
  if online_enabled {draw_online_connection(r)} else {
  text_at(r,95,155,"Player name");ui_button(r,310,140,620,42,fmt.tprintf("%s%s",net_buffer_string(net_player_name[:]),"_" if net_input_focus==1 else ""))
  text_at(r,95,220,"Host address");ui_button(r,310,205,620,42,fmt.tprintf("%s%s",net_buffer_string(net_join_address[:]),"_" if net_input_focus==2 else ""))
  text_at(r,310,265,"Use host IP:4281. Up to eight players; no account required.")
  ui_button(r,310,340,280,52,"Create Game");ui_button(r,650,340,280,52,"Join Game")
  }
 } else {
  ui_button(r,70,105,350 if online_enabled else 500,40,fmt.tprintf("Map: %s",online_map_name() if online_enabled else custom_map_label(int(net_lobby.map_index))))
  if online_enabled && net_host_mode {ui_button(r,430,105,140,40,"My Maps")}
  ui_button(r,590,105,190,40,fmt.tprintf("Speed: %d / 7",net_lobby.speed+1))
  resources:=[3]string{"Low","Medium","High"};armies:=[3]string{"Small","Medium","Large"}
  ui_button(r,800,105,190,40,fmt.tprintf("Resources: %s","Map Default" if online_enabled && online_map_index>=26 else resources[net_lobby.resources]))
  ui_button(r,1010,105,190,40,fmt.tprintf("Army: %s","Map Default" if online_enabled && online_map_index>=26 else armies[net_lobby.army]))
  ui_button(r,70,155,300,36,fmt.tprintf("Seed: %d",net_lobby.seed))
  ui_button(r,390,155,390,36,"Shared allied vision: On" if net_lobby.shared_vision else "Shared allied vision: Off")
  text_at(r,800,163,"Host chooses game settings")
  text_at(r,80,193,"Click settings to cycle; choose your faction and team, then mark Ready.")
  for &p,i in net_lobby.players {
   y:=f32(211+i*31)
   color:=NET_PLAYER_COLORS[i];set_color(r,color[0],color[1],color[2]);fill(r,78,y+4,10,20)
   set_color(r,245,225,180);text_at(r,95,y+5,fmt.tprintf("%d",i+1))
   text_at(r,125,y+5,net_buffer_string(p.name[:]) if p.occupied else "Open slot")
   if p.occupied {
    ui_button(r,580,y,160,28,"Orc" if p.race==1 else "Human")
    ui_button(r,770,y,160,28,fmt.tprintf("Team %d",p.team+1))
    ui_button(r,960,y,135 if online_enabled else 220,28,"Ready" if p.ready else "Not ready",p.ready)
    if online_enabled && (online_seat==online_host || online_seat==i) {ui_button(r,1104,y,76,28,"Watch")}
   }
  }
  text_at(r,80,466,"Chat: Enter to send; Tab switches Everyone / Allies")
  clip:=sdl.Rect{78,488,1110,96};_=sdl.SetRenderClipRect(r,&clip)
  first:=max(0,net_chat_count-4-net_chat_scroll)
  for i in first..<min(first+4,net_chat_count) {text_at(r,85,490+f32(i-first)*23,net_buffer_string(net_chat_lines[i].text[:]))}
  _=sdl.SetRenderClipRect(r,nil)
  ui_button(r,80,592,890,35,fmt.tprintf("%s: %s_","Allies" if net_chat_allies else "Everyone",net_buffer_string(net_input[:])))
  if net_host_mode {ui_button(r,995,592,190,35,"Start Game",!net_lobby_can_start())}
 }
 ui_button(r,80,640,200,35,"Leave" if net_session_active else "Back")
 if online_enabled && online_joined {
  ui_button(r,300,640,180,35,"Play" if online_observer else "Observe")
  title:=fmt.tprintf("Observers: %d",online_observer_count)
  if online_observer_count>0 {title=fmt.tprintf("Watching: %s",net_buffer_string(online_observers[online_selected_observer].name[:]))}
  ui_button(r,495,640,335,35,title)
  if net_host_mode && online_observer_count>0 {ui_button(r,845,640,200,35,"Make Player")}
  if net_lobby_error!="" {text_at(r,305,627,net_lobby_error)}
 } else if net_lobby_error!="" {text_at(r,305,645,net_lobby_error)}
}
net_lobby_click :: proc(x,y: f32) {
 if x>=80 && x<280 && y>=640 && y<675 {if online_enabled && !net_session_active && online_page!=0 {if online_connecting {online_shutdown();online_connecting=false};online_page=0;net_input_focus=0} else {net_lobby_leave()};return}
 if !net_session_active {
  if online_enabled {online_connection_click(x,y);return}
  if y>=140 && y<182 {net_input_focus=1}
  if y>=205 && y<247 {net_input_focus=2}
  if y>=340 && y<392 {if x>=310 && x<590 {net_lobby_host()} else if x>=650 && x<930 {net_lobby_join()}}
  return
 }
 if online_enabled && y>=640 && y<675 {
  if x>=300 && x<480 {_=online_send_data("role",struct {seat: int,role: string}{online_seat,"player" if online_observer else "observer"});return}
  if x>=495 && x<830 && online_observer_count>0 {online_selected_observer=(online_selected_observer+1)%online_observer_count;return}
  if x>=845 && x<1045 && net_host_mode && online_observer_count>0 {_=online_send_data("role",struct {seat: int,role: string}{online_observers[online_selected_observer].seat,"player"});return}
 }
 if y>=592 && y<627 {
  if x<970 {net_input_focus=3;_=sdl.StartTextInput(game_window)} else if net_host_mode {net_lobby_start()}
  return
 }
 for &p,i in net_lobby.players {
  row:=f32(211+i*31)
  if y<row || y>=row+28 || !p.occupied {continue}
  if online_enabled && x>=1104 && x<1180 && (online_seat==online_host || online_seat==i) {_=online_send_data("role",struct {seat: int,role: string}{i,"observer"});return}
  if online_enabled && online_observer {return}
  if (!net_host_mode || online_enabled) && i!=int(local_player_team) {return}
  if x>=580 && x<740 {net_lobby_change_player(i,1-p.race,p.team,false)}
  if x>=770 && x<930 {net_lobby_change_player(i,p.race,(p.team+1)%NET_MAX_PLAYERS,false)}
  if x>=960 && x<(1095 if online_enabled else 1180) && i==int(local_player_team) {net_lobby_change_player(i,p.race,p.team,!p.ready)}
  return
 }
 if !net_host_mode {return}
 changed:=false
 if y>=105 && y<145 {
  if online_enabled && x>=430 && x<570 {online_host_local_map();return}
  if x>=70 && x<(420 if online_enabled else 570) {if online_enabled {online_cycle_map()} else {net_lobby.map_index=5+(net_lobby.map_index-5+1)%21};changed=true}
  if x>=590 && x<780 {net_lobby.speed=(net_lobby.speed+1)%7;changed=true}
  if x>=800 && x<990 {if !online_enabled || online_map_index<26 {net_lobby.resources=(net_lobby.resources+1)%3;changed=true}}
  if x>=1010 && x<1200 {if !online_enabled || online_map_index<26 {net_lobby.army=(net_lobby.army+1)%3;changed=true}}
 }
 if y>=155 && y<191 {
  if x>=70 && x<370 {net_lobby.seed+=1;changed=true}
  if x>=390 && x<780 {net_lobby.shared_vision=!net_lobby.shared_vision;changed=true}
 }
 if changed {if online_enabled {online_publish_settings()} else {net_lobby_invalidate_ready();net_lobby_publish()}}
}
draw_network_chat :: proc(r: ^sdl.Renderer) {
 if online_replay.active {return}
 if !net_session_active || !game_started {return}
 if net_has_failed() || net_runtime.released_tick==0 {
  set_color(r,15,20,30);fill(r,f32(HUD_W+12),605,f32(WORLD_W-24),36)
  text_at(r,f32(HUD_W+20),614,"Connection lost. Esc / F10: menu, then Leave." if net_has_failed() else "Waiting for every player to finish loading...")
 }
 if !net_chat_open && sdl.GetTicks()>net_chat_show_until {return}
 clip:=sdl.Rect{i32(HUD_W+10),8,i32(WORLD_W-20),180};_=sdl.SetRenderClipRect(r,&clip)
 first:=max(0,net_chat_count-5-net_chat_scroll)
 for i in first..<min(first+5,net_chat_count) {set_color(r,245,225,180);text_at(r,f32(HUD_W+18),12+f32(i-first)*25,net_buffer_string(net_chat_lines[i].text[:]))}
 _=sdl.SetRenderClipRect(r,nil)
 if net_chat_open {
  set_color(r,15,20,30);fill(r,f32(HUD_W+12),650,f32(WORLD_W-24),45)
  text_at(r,f32(HUD_W+20),661,fmt.tprintf("%s: %s_","Allies" if net_chat_allies else "Everyone",net_buffer_string(net_input[:])))
 }
}
