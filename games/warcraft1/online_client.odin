package warcraft1

import background "../../shared/process"

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:mem"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import maps "../../shared/maps"
import network "../../shared/network"
import arena_player "../../shared/player"
import sdl "vendor:sdl3"

// The desktop submits orders and renders server snapshots. It never advances
// the simulation while connected to this authoritative protocol.
online_enabled,online_joined: bool
online_observer,online_join_as_observer,online_observer_finished: bool
online_seat: int
online_replay: network.Replay_Status
online_replay_page,online_replay_count: int
online_replay_files: [128]struct {name: [128]u8,path: [1024]u8}
online_observers: [16]struct {seat: int,name: [32]u8}
online_observer_count,online_selected_observer: int
online_connecting,online_starting: bool
online_ranked_searching: bool
online_ranked_next_poll: u64
online_rating_animation: network.Ranked_Animation
online_ranked_mode: int
online_party_roster: [256]u8
online_party_code: [160]u8
ONLINE_RANKED_MODES := [5]string{"1v1","2v2","3v3","4v4","ffa"}
online_page: int // 0 choices, 2 Direct Connect, 3 Local LAN, 4 Server game browser
online_server: [256]u8
online_auth: [256]u8
// Regional service configuration is independent of LAN and direct-connect targets.
online_region_server: [256]u8
online_directory: [256]u8
online_profile_name: [32]u8
online_profile_required: bool
online_account_signed_in: bool
online_account_name: [32]u8
Online_Server :: struct {can_rejoin: bool,game_id,server,name,url,status: string,protocol,players,observers: int,accounts_required,can_join,can_observe: bool}
online_servers: [16]struct {name: [128]u8,url: [256]u8,running,rejoin,can_join,can_observe: bool}
online_server_count: int
online_selected_server: int = -1
online_browser_next_poll: u64
online_next_poll,online_chat_sequence,online_last_view: u64
online_host: int
online_loaded: bool
online_food_used,online_food_limit: int
online_sound_sequence,online_ack_sequence: u64
Online_Pose :: struct {id: u32,from_x,from_y,x,y: f32,time: u64}
online_poses: [200]Online_Pose
online_pose_count: int
online_render_position :: proc(id: u32,x,y: f32) -> (f32,f32) {
 for pose in online_poses[:online_pose_count] {if pose.id==id {blend:=clamp(f32(sdl.GetTicks()-pose.time)/50,0,1);return pose.from_x+(pose.x-pose.from_x)*blend,pose.from_y+(pose.y-pose.from_y)*blend}}
 return x,y
}
online_error: [256]u8
online_local_map_choice: int
online_map_index: u32
online_catalog: [dynamic]Server_Map
online_received: [dynamic]struct {id,path: string}
online_current_map_id: [65]u8
Online_Request :: struct {
 map_directory: string,
 map_ids: []string,
 op,game_id,server,auth,provider,name,role,mode,party_code,guest_token: string,
 guest_mode: bool,
 content_profile,simulation_id: string,
 race: u8,
}
Online_Lobby :: struct {
 game_id: string,
 protocol: int,
 content_profile,simulation_id: string,
 players: [8]Server_Player,
 maps: []Server_Map,
 settings: struct {map_index: u32,speed,resources,army: u8,seed: u32,shared_vision: bool},
 host: int,
 observers: []struct {seat: int,name: string},
 starting,running,finished: bool,
 error: string,
}
Online_State :: struct {
 replay: network.Replay_Status,
 lobby: Online_Lobby,
 seat: int,role: string,
 tick,view_tick: u64,
 winner_team: int,
 view: Server_View,
 has_view: bool,
 ranked_result: network.Ranked_Result,
 chat: []struct {sequence: u64,slot: int,name,text: string,allies,observers: bool},
 acks: []struct {sequence: u64,accepted: bool,tick: u64},
}
Online_Reply :: struct {maps_received: []struct {id,path,name,format: string},command_id: u64,queued: []u64,order_acks: []struct {sequence,tick: u64,accepted: bool},op: string,ok: bool,error,queue_status,party_code: string,party_members: []string,party_size: int,party_ready: bool,slot: int,replays: []struct {name,path,created: string},state: Online_State,servers: []Online_Server,profile_required: bool,username,user_id: string,signed_in,remembered: bool,warning: string}
online_process: os.Process
online_input,online_output: ^os.File
online_thread: ^thread.Thread
// Network buffers cross the UI/thread boundary. Keep them in the same
// allocator as the game, including the embedded launcher's tracking allocator.
online_allocator: mem.Allocator
online_mutex: sync.Mutex
Online_Queued_Request :: struct {bytes: []u8,poll: bool}
online_requests: [dynamic]Online_Queued_Request
online_replies: [dynamic][]u8
online_poll_active: bool
online_busy,online_stopping: bool

online_set_error :: proc(value: string) {net_buffer_set(online_error[:],value);net_lobby_error=net_buffer_string(online_error[:])}
online_io :: proc(raw: rawptr) {
 context.allocator=online_allocator
 line:=make([dynamic]u8);defer delete(line)
 last_was_poll:=false
 for {
  sync.lock(&online_mutex)
  stopping:=online_stopping
  request: []u8;poll_request:=false
  if len(online_requests)>0 {
   index:=online_next_request_index(last_was_poll)
   queued:=online_requests[index];request=queued.bytes;poll_request=queued.poll;last_was_poll=queued.poll
   online_poll_active=poll_request;ordered_remove(&online_requests,index);online_busy=true
  }
  sync.unlock(&online_mutex)
  if stopping {if len(request)>0 {for &b in request {b=0};delete(request)};return}
  if len(request)==0 {time.sleep(10*time.Millisecond);continue}
  at:=0;failed:=false
  for at<len(request) {n,err:=os.write(online_input,request[at:]);if err!=nil || n==0 {failed=true;break};at+=n}
  for &b in request {b=0};delete(request)
  if !failed {_,err:=os.write(online_input,[]u8{'\n'});failed=err!=nil}
  clear(&line)
  for !failed {
   buf: [8192]u8;n,err:=os.read(online_output,buf[:])
   if err!=nil || n==0 || len(line)+n>8*1024*1024 {failed=true;break}
   append(&line,..buf[:n]);if line[len(line)-1]=='\n' {break}
  }
  reply:=make([]u8,len(line));copy(reply,line[:])
  if failed {delete(reply);reply=transmute([]u8)strings.clone("{\"op\":\"connection\",\"ok\":false,\"error\":\"Network helper stopped\"}")}
  sync.lock(&online_mutex);append(&online_replies,reply);online_busy=false;if poll_request {online_poll_active=false};sync.unlock(&online_mutex)
  if failed {return}
 }
}
online_start_bridge :: proc() -> bool {
 if online_process.pid!=0 {return true}
 helper:="war1-network.exe"
 if !os.exists(helper) {online_set_error("Network helper missing. Run build-servers.ps1.");return false}
 child_in,parent_in,err:=os.pipe();if err!=nil {return false}
 parent_out,child_out,out_err:=os.pipe();if out_err!=nil {os.close(child_in);os.close(parent_in);return false}
 worker:=os.get_executable_path(context.temp_allocator) or_else os.args[0]
 process,start_err:=background.Start(os.Process_Desc{command=[]string{helper,"bridge","-worker",worker,"-data-dir",DATA_DIR},stdin=child_in,stdout=child_out})
 os.close(child_in);os.close(child_out)
 if start_err!=nil {os.close(parent_in);os.close(parent_out);online_set_error("Could not start network helper");return false}
 online_process=process;online_input,online_output=parent_in,parent_out;online_stopping=false
 online_requests=make([dynamic]Online_Queued_Request);online_replies=make([dynamic][]u8)
 online_allocator=context.allocator
 online_thread=thread.create_and_start_with_data(nil,online_io,name="authoritative client")
 if online_thread==nil {online_shutdown();return false};return true
}
online_send :: proc(request: Online_Request) -> bool {
 configured:=request;configured.game_id=network.WARCRAFT1;configured.content_profile=installation_profile_id;configured.simulation_id=installation_simulation_id
 directory:=maps.Custom_Directory(network.WARCRAFT1);defer delete(directory);configured.map_directory=directory
 configured.guest_mode=arena_player.Demo_Active;if configured.guest_mode {configured.guest_token=arena_player.Demo_Token}
 bytes,err:=json.marshal(configured);if err!=nil {return false}
 return online_enqueue(bytes,configured.op=="poll")
}
online_enqueue :: proc(bytes: []u8,poll: bool=false) -> bool {
 if !online_start_bridge() {delete(bytes);return false}
 sync.lock(&online_mutex)
 if poll {existing:=online_poll_active;for queued in online_requests {existing=existing || queued.poll};if existing {sync.unlock(&online_mutex);delete(bytes);return true}}
 if len(online_requests)>=128 && !poll {sync.unlock(&online_mutex);delete(bytes);online_set_error("Network command queue full");return false}
 append(&online_requests,Online_Queued_Request{bytes,poll});sync.unlock(&online_mutex);return true
}
online_send_data :: proc(op: string,value: $T) -> bool {
 if online_replay.active && op!="replay_control" {return false}
 bytes,err:=json.marshal(struct {op: string,data: T}{op,value})
 if err!=nil {online_set_error("Could not encode network request");return false}
 return online_enqueue(bytes)
}
online_shutdown :: proc() {
 if online_process.pid==0 {return}
 sync.lock(&online_mutex);online_stopping=true;sync.unlock(&online_mutex)
 _=os.process_kill(online_process)
 if online_thread!=nil {thread.join(online_thread);thread.destroy(online_thread);online_thread=nil}
 _,_=os.process_wait(online_process)
 os.close(online_input);os.close(online_output);online_process={}
 for queued in online_requests {for &b in queued.bytes {b=0};delete(queued.bytes)}
 for bytes in online_replies {delete(bytes)}
 delete(online_requests);delete(online_replies);online_requests=nil;online_replies=nil;online_poll_active=false
}
online_enter :: proc() {
 online_enabled=true;online_page=0;net_input_focus=0
 for item in online_received {delete(item.id);delete(item.path)};clear(&online_received)
 online_set_catalog(nil);online_map_index=5;online_current_map_id={}
 if arena_player.Demo_Active {net_buffer_set(net_player_name[:],arena_player.Demo_Name)}
 online_connecting=false;online_starting=false;online_profile_required=false;online_profile_name={}
 online_set_error("")
 if net_buffer_string(online_server[:])=="" {net_buffer_set(online_server[:],"http://127.0.0.1:4283")}
 net_buffer_set(online_region_server[:],"https://us-east.wcarena.com")
 net_buffer_set(online_auth[:],"https://auth.wcarena.com")
 for config,i in ([2]string{"WRA_SERVER_URL","WRA_AUTH_URL"}) {value:=os.get_env(config,context.temp_allocator);if value!="" {if i==0 {net_buffer_set(online_region_server[:],value)} else {net_buffer_set(online_auth[:],value)}}}
 net_buffer_set(online_directory[:],net_buffer_string(online_region_server[:]))
 online_account_signed_in=false
 if arena_player.Replay_Path!="" && arena_player.Replay_Game==network.WARCRAFT1 {
  replay_path:=strings.clone(arena_player.Replay_Path);delete(arena_player.Replay_Path);delete(arena_player.Replay_Game);arena_player.Replay_Path="";arena_player.Replay_Game=""
  online_page=5;online_enabled=true;online_connecting=true;online_loaded=false;online_replay={}
  _=online_send(Online_Request{op="replay_open",server=replay_path});delete(replay_path)
 }
}
online_connect :: proc(_provider: string="",host: bool=false) {
 if online_connecting {return}
 if online_page==4 {online_browser_join();return}
 online_set_error("Joining / downloading map if needed...")
 online_loaded=false;online_observer_finished=false;online_last_view=0;online_chat_sequence=0
 online_sound_sequence=0;online_ack_sequence=0;online_pose_count=0
 if online_send(Online_Request{op="host" if host else "join",server=net_buffer_string(online_server[:]),auth=net_buffer_string(online_auth[:]),name=net_buffer_string(net_player_name[:]),role="observer" if online_join_as_observer else "player"}) {online_connecting=true}
}

online_browser_join :: proc(observe: bool=false,create: bool=false) {
 if online_connecting {return}
 endpoint:=net_buffer_string(online_directory[:])
 if !create {
  if online_selected_server<0 || online_selected_server>=online_server_count {online_set_error("Select a game first, or choose Create Game.");return}
  selected:=online_servers[online_selected_server]
  if observe && !selected.can_observe || !observe && !selected.can_join && !selected.rejoin {online_set_error("This game cannot accept that role. Choose Observe for a game in progress.");return}
  endpoint=net_buffer_string(selected.url[:])
 }
 online_set_error("Creating game..." if create else "Joining game...")
 online_loaded=false;online_observer_finished=false;online_last_view=0;online_chat_sequence=0
 online_sound_sequence=0;online_ack_sequence=0;online_pose_count=0
 online_join_as_observer=observe
 online_connecting=online_send(Online_Request{op="create" if create else "resume",server=endpoint,auth=net_buffer_string(online_auth[:]),role="observer" if observe else "player"})
}

online_leave :: proc() {
 if online_process.pid!=0 {_=online_send(Online_Request{op="leave"})}
 online_replay={};online_joined=false;online_loaded=false;online_observer=false;online_join_as_observer=false;online_enabled=false;online_page=0;online_profile_required=false
 online_connecting=false;online_starting=false
 online_ranked_searching=false
 online_rating_animation={}
}
online_submit :: proc(packets: []Net_Packet) -> bool {
 if !online_joined || online_observer || len(packets)<1 || len(packets)>12 {return false}
 orders:=make([]struct {command: u8,flags: u16,entity: u32,x,y: i32,argument: u32},len(packets),context.temp_allocator)
 for p,i in packets {orders[i]={u8(p.command),p.flags,p.entity,p.x,p.y,p.argument}}
 return online_send_data("commands",struct {orders: type_of(orders)}{orders})
}
online_publish_settings :: proc() {
 _=online_send_data("settings",struct {map_index: u32,speed,resources,army: u8,seed: u32,shared_vision: bool}{online_map_index,net_lobby.speed,net_lobby.resources,net_lobby.army,net_lobby.seed,net_lobby.shared_vision})
}
online_project_view :: proc(state: ^Online_State) {
 if !state.has_view {return};v:=&state.view
 team:=local_player_team
 if !online_loaded {
  net_lobby.match_started=true;net_lobby.loading=true
  path:=custom_map_path_for_index(int(net_lobby.map_index))
  if online_map_index>=26 {path="";for item in online_received {if item.id==net_buffer_string(online_current_map_id[:]) {path=item.path;break}};if path=="" {online_set_error("Downloading the selected map...");return}}
  if !open_mission(int(net_lobby.players[team].race),int(net_lobby.map_index)+1,path) {online_set_error(campaign_error);return}
  net_lobby.loading=false;local_player_team=team;network_active=true;game_started=true;online_loaded=true
  mission_title="Multiplayer"
 }
 width,height:=v.width,v.height
 if width==0 && height==0 {width,height=64,64}
 cells:=width*height
 if !valid_map_dimensions(width,height) || len(v.tiles)!=cells || len(v.flags)!=cells || len(v.roads)!=cells || len(v.visible)!=cells || len(v.walls)!=cells || len(v.wall_owners)!=cells || len(v.fog)!=cells {online_set_error("Invalid map dimensions or terrain snapshot");return}
 if MAP_W!=width || MAP_H!=height {online_set_error("Server map dimensions do not match the loaded map");return}
 selected:=make(map[u32]u8,context.temp_allocator)
 old_positions:=make(map[u32][2]f32,context.temp_allocator)
 profiles:=make(map[u32]u8,context.temp_allocator)
 for u in units {x,y:=online_render_position(u.entity_id,u.x,u.y);old_positions[u.entity_id]={x,y};if u.selected {selected[u.entity_id]=max(1,u.native_selection_order);if u.native_command_profile>=53 {profiles[u.entity_id]=u.native_command_profile}}}
 for b in buildings {if b.selected {selected[b.entity_id]=max(1,b.native_selection_order)};delete(b.queue);delete(b.research)}
 for m in mines {if m.selected {selected[m.entity_id]=max(1,m.native_selection_order)}}
 clear(&units);clear(&buildings);clear(&mines);clear(&projectiles)
 online_pose_count=0
 copy(terrain_tiles[:],v.tiles);copy(terrain_flags[:],v.flags);copy(road_cells[:],v.roads);copy(visible[:],v.visible);mission_elapsed=v.elapsed
 copy(wall_health[:],v.walls);copy(net_wall_owner[:],v.wall_owners);online_food_used,online_food_limit=v.food_used,v.food_limit
 copy(net_fog[team][:],v.fog);copy(net_vision[team][:],v.visible)
 team_gold[team],team_wood[team]=v.gold,v.wood;player_gold,player_wood=v.gold,v.wood
 team_score[team]=v.score;team_gold_harvested[team]=v.gold_harvested;team_wood_harvested[team]=v.wood_harvested;native_score_units_lost[team]=v.units_lost;native_score_buildings_lost[team]=v.buildings_lost
 for i in 0..<10 {current_scenario.upgrades[i][team]=v.upgrades[i]}
 for cell in 0..<MAP_W*MAP_H {explored[cell]=v.fog[cell]!=10}
 for e in v.entities {
  if e.kind<0 || e.kind>55 || e.owner>=OWNER_CAPACITY || e.x<0 || e.y<0 || e.x>=f32(MAP_W) || e.y>=f32(MAP_H) {continue}
  rank:=selected[e.id]
  if e.category=="unit" {
   u:=Unit{entity_id=e.id,native_slot=u16(len(units)+1),kind=e.kind,team=e.owner,x=e.x,y=e.y,target_x=e.x,target_y=e.y,sprite_name=sprite_for_kind(e.kind),health=e.hp,max_health=e.max_hp,order_target=-1,building_target=-1,gather_index=-1,mine_index=-1}
   configure_unit(&u)
   u.health,u.max_health,u.mana=e.hp,e.max_hp,e.mana;u.direction=e.direction
   u.native_command_profile=e.profile;u.native_callback_order,u.native_callback_suborder=e.order,e.suborder
   if profile,ok:=profiles[e.id];ok {u.native_command_profile=profile}
   u.carried_gold,u.carried_wood=e.carried_gold,e.carried_wood
   u.motion.active=true;u.motion.frame=e.frame
   u.death_phase=e.death_phase;u.death_script.frame=e.frame;u.native_slot=e.native_slot
   u.native_zero_health_active=e.hp==0 && e.death_phase==0
   u.selected=rank!=0;u.native_selection_order=rank
   append(&units,u)
   if online_pose_count<200 {point:=old_positions[e.id] or_else [2]f32{e.x,e.y};online_poses[online_pose_count]=Online_Pose{e.id,point.x,point.y,e.x,e.y,sdl.GetTicks()};online_pose_count+=1}
  } else if e.category=="building" {
   footprint,height:=original_building_size(e.kind)
   b:=Building{entity_id=e.id,native_slot=u16(len(units)+len(buildings)+1),kind=e.kind,team=e.owner,x=e.x,y=e.y,sprite_name=sprite_for_kind(e.kind),health=e.hp,max_health=e.max_hp,footprint=footprint,height=height,constructing=e.constructing,build_remaining=e.build_remaining,build_duration=e.build_duration,builder=-1,selected=rank!=0,native_selection_order=rank,queue_time=e.queue_time,research=strings.clone(e.research),research_time=e.research_time,research_duration=e.research_duration}
   b.native_slot=e.native_slot;b.death.phase=e.death_phase;b.death.script.frame=e.frame;b.training_counter=e.training_counter;b.research_counter=e.research_counter;b.queue=make([dynamic]int,len(e.queue));copy(b.queue[:],e.queue);append(&buildings,b)
  } else if e.category=="mine" {append(&mines,Mine{entity_id=e.id,native_slot=e.native_slot,team=e.owner,x=e.x,y=e.y,health=e.hp,max_health=e.max_hp,gold=e.gold,selected=rank!=0,native_selection_order=rank})}
 }
 for p in v.projectiles {projectile:=Projectile{x=p.x,y=p.y,kind=p.kind,direction=p.direction,effect=p.effect,active=true,effect_ticks=p.effect_ticks};projectile.native.kind=p.kind;projectile.native.flags=p.flags;projectile.native.animation.frame=p.frame;projectile.effect_animation.frame=p.frame;append(&projectiles,projectile)}
 for sound in v.sounds {if sound.sequence>online_sound_sequence {
  if sound.recipient==int(local_player_team) {native_scenario_message(sound.id-1000)
  } else if audio_position_visible(sound.x,sound.y) {if sound.id==11 {play_sound(sfx_explode)} else if sound.id==39 {play_sound(sfx_firehit)} else if sound.id==42 {play_sound(sfx_bowhit)} else {play_native_sound_id(u8(sound.id))}}
  online_sound_sequence=sound.sequence
 }}
 native_unit_grid_initialized=false;native_unit_grid_rebuild()
 if online_last_view==0 {
  for b in buildings {if b.team==team {camera_x=clamp(b.x*TILE-f32(WORLD_W)/2,0,f32(MAP_W*TILE-WORLD_W));camera_y=clamp(b.y*TILE-WINDOW_H/2,0,f32(MAP_H*TILE-WINDOW_H));break}}
 }
 online_last_view=state.view_tick
 if state.lobby.finished && online_observer && !online_observer_finished {
  message(fmt.tprintf("Match finished. Winning team: %d",state.winner_team+1));online_observer_finished=true
 }
 if state.lobby.finished && !online_observer && mission_result==0 {
  won:=state.winner_team==int(net_lobby.players[team].team)
  mission_result=1 if won else -1;set_native_result_music(won)
  enemy_race:=1-campaign_race
  for p in net_lobby.players {if p.occupied && p.team!=net_lobby.players[team].team {enemy_race=int(p.race);break}}
  native_play_result_voice(6 if won else 7,enemy_race)
 }
}
online_accept_state :: proc(state: ^Online_State) {
 if state.replay.active {
  seeked:=state.replay.generation!=online_replay.generation || state.replay.position_ms<online_replay.position_ms
  if seeked && state.has_view {online_sound_sequence=0;for sound in state.view.sounds {online_sound_sequence=max(online_sound_sequence,sound.sequence)}}
  net_chat_count=0;online_chat_sequence=0
  if !state.lobby.finished {online_observer_finished=false}
 }
 online_replay=state.replay
 if state.role=="" {state.seat=online_seat}
 if !online_state_valid(state) {online_set_error("Invalid server state");return}
 network.ranked_animation_update(&online_rating_animation,state.ranked_result,sdl.GetTicks())
 online_seat=state.seat;online_observer=state.role=="observer"
 if online_observer {net_chat_allies=false}
 local_player_team=0 if online_observer else u8(online_seat)
 online_observer_count=min(16,len(state.lobby.observers))
 for observer,i in state.lobby.observers[:online_observer_count] {online_observers[i].seat=observer.seat;net_buffer_set(online_observers[i].name[:],observer.name)}
 online_selected_observer=clamp(online_selected_observer,0,max(0,online_observer_count-1))
 lobby:=state.lobby;online_host=lobby.host;net_host_mode=online_seat==lobby.host
 online_map_index=lobby.settings.map_index
 online_set_catalog(lobby.maps)
 online_current_map_id={};for item in online_catalog {if item.index==int(online_map_index) {net_buffer_set(online_current_map_id[:],item.id);break}}
 net_lobby.map_index,net_lobby.speed,net_lobby.resources,net_lobby.army=u8(lobby.settings.map_index) if lobby.settings.map_index<26 else 5,lobby.settings.speed,lobby.settings.resources,lobby.settings.army
 net_lobby.seed,net_lobby.shared_vision=lobby.settings.seed,lobby.settings.shared_vision
 for p,i in lobby.players {net_lobby.players[i]={occupied=p.occupied,ready=p.ready,race=p.race,team=p.team};net_buffer_set(net_lobby.players[i].name[:],p.name)}
 for line in state.chat {if line.sequence>online_chat_sequence {net_chat_add(fmt.tprintf("%s%s: %s","[Observers] " if line.observers else "[Allies] " if line.allies else "",line.name,line.text));online_chat_sequence=line.sequence}}
 for ack in state.acks {if ack.sequence>online_ack_sequence {if !ack.accepted {message("The server rejected that order")};online_ack_sequence=ack.sequence}}
 if lobby.error!="" {online_set_error(lobby.error);if game_started {message(net_lobby_error)};return}
 if state.has_view && (!online_loaded || state.view_tick!=online_last_view) {online_project_view(state)}
 if lobby.running && game_started {net_input_focus=0 if !net_chat_open else 3}
}
online_pump :: proc() {
 if online_process.pid==0 {return}
 sync.lock(&online_mutex);replies:=online_replies;online_replies=make([dynamic][]u8);busy:=online_busy || len(online_requests)>0;sync.unlock(&online_mutex)
 defer delete(replies)
 for bytes in replies {
  defer delete(bytes)
  response: Online_Reply
  if json.unmarshal(bytes,&response,allocator=context.temp_allocator)!=nil {online_set_error("Invalid server response");continue}
  if response.op=="create" || response.op=="join" || response.op=="login" || response.op=="resume" || response.op=="profile" || response.op=="host" || response.op=="replay_open" {online_connecting=false}
  if response.op=="account_restore" {
   online_account_signed_in=response.ok && response.signed_in
   if online_account_signed_in {net_buffer_set(online_account_name[:],response.username);online_profile_required=response.profile_required}
   if !online_account_signed_in && arena_player.Demo_Active {online_set_error("Online demo unavailable. Return to the launcher and choose your demo name again.")}
   continue
  }
  if response.op=="host_map" && response.ok {online_set_error("Map ready. Players download missing maps automatically.")}
  if response.op=="start" {online_starting=false}
  for ack in response.order_acks {if !ack.accepted {online_set_error("Order rejected: resources, prerequisites or target changed.");if game_started {message(net_lobby_error)}}}
  for item in response.maps_received {
   found:=false;for local in online_received {if local.id==item.id {found=true;break}}
   if !found {append(&online_received,struct {id,path: string}{strings.clone(item.id),strings.clone(item.path)})}
  }
  if !response.ok {online_set_error(response.error);if game_started {message(net_lobby_error)};continue}
  if response.op=="ladder_party_create" && response.party_code!="" {
   net_buffer_set(online_party_code[:],response.party_code)
   value,_:=strings.clone_to_cstring(response.party_code,context.temp_allocator);_=sdl.SetClipboardText(value)
   online_set_error("Party code copied. Send it to your teammates.")
  }
  if response.op=="ladder_queue" || response.op=="ladder_poll" || response.op=="ladder_cancel" {
   if response.queue_status=="searching" || response.queue_status=="matched" {online_ranked_searching=true;online_set_error("Searching for ranked opponents...");if response.party_size>0 {net_buffer_set(online_party_roster[:],fmt.tprintf("Teammates: %v",response.party_members));online_set_error(fmt.tprintf("Party %d/%d - %s",len(response.party_members),response.party_size,"Searching for opponents" if response.party_ready else "Waiting for teammates and leader"))}}
   else if response.queue_status=="joined" {
    if response.slot<0 || response.slot>=8 {online_ranked_searching=false;online_set_error("Invalid ranked player seat");continue}
    online_ranked_searching=false;online_seat=response.slot;online_observer=false;local_player_team=u8(response.slot);online_joined=true;net_session_active=true;online_set_error("Match found. Preparing game...")
   } else if response.queue_status=="idle" {online_ranked_searching=false;online_set_error("")}
  }
  if response.op=="create" || response.op=="join" || response.op=="login" || response.op=="resume" || response.op=="profile" || response.op=="host" || response.op=="replay_open" {
   if !online_enabled {continue}
   if response.profile_required {online_set_error("Choose your player name on the Arena launcher first.");continue}
   online_profile_required=false
   if response.username!="" {net_buffer_set(net_player_name[:],response.username)}
   if response.slot<0 || response.slot>=24 {online_set_error("Invalid player slot");continue}
   online_seat=response.slot;online_observer=online_seat>=8;local_player_team=0 if online_observer else u8(response.slot);online_joined=true;net_session_active=true;online_set_error("");net_input_focus=3
   if response.op=="replay_open" {online_loaded=false;online_sound_sequence=0;online_last_view=0;online_poses={};online_pose_count=0;online_accept_state(&response.state)}
  } else if response.op=="replay_list" {
   online_replay_count=min(128,len(response.replays));online_replay_page=0
   for entry,i in response.replays[:online_replay_count] {net_buffer_set(online_replay_files[i].name[:],entry.name);net_buffer_set(online_replay_files[i].path[:],entry.path)}
   online_set_error("Open Folder to copy or share .wca1 files." if online_replay_count==0 else "")
  } else if response.op=="discover" || response.op=="browse" {
   previous:=""
   if online_selected_server>=0 && online_selected_server<online_server_count {previous=strings.clone(net_buffer_string(online_servers[online_selected_server].url[:]),context.temp_allocator)}
   online_server_count=min(16,len(response.servers));online_selected_server=-1
   for entry,i in response.servers[:online_server_count] {
    net_buffer_set(online_servers[i].name[:],fmt.tprintf("%s | %s | %d playing, %d watching",entry.name,"Rejoin" if entry.can_rejoin else "In Progress" if entry.status=="in_progress" else "Waiting for Players",entry.players,entry.observers))
    net_buffer_set(online_servers[i].url[:],entry.url)
    online_servers[i].running=entry.status=="in_progress";online_servers[i].rejoin=entry.can_rejoin
    online_servers[i].can_join=entry.can_join;online_servers[i].can_observe=entry.can_observe
    if entry.url==previous {online_selected_server=i}
   }
   if previous=="" && online_server_count>0 {online_selected_server=0}

  } else if response.op=="poll" && online_joined {online_accept_state(&response.state)}
 }
 if online_joined && sdl.GetTicks()>=online_next_poll {online_next_poll=sdl.GetTicks()+50;_=online_send(Online_Request{op="poll"})}
 else if online_page==4 && !online_joined && !online_connecting && !busy && sdl.GetTicks()>=online_browser_next_poll {online_browser_next_poll=sdl.GetTicks()+2000;_=online_send(Online_Request{op="browse",server=net_buffer_string(online_directory[:])})}
 else if online_ranked_searching && !busy && sdl.GetTicks()>=online_ranked_next_poll {online_ranked_next_poll=sdl.GetTicks()+1000;_=online_send(Online_Request{op="ladder_poll"})}
}

online_state_valid :: proc(state: ^Online_State) -> bool {
 if state.lobby.game_id!="" && state.lobby.game_id!=network.WARCRAFT1 {return false}
 if state.seat<0 || state.seat>=24 || state.role!="player" && state.role!="observer" && state.role!="" {return false}
 if state.lobby.protocol!=network.PROTOCOL || state.lobby.content_profile!=installation_profile_id || state.lobby.simulation_id!=installation_simulation_id {return false}
 s:=state.lobby.settings
 if s.map_index<5 || s.map_index>=4096 || s.speed>6 || s.resources>2 || s.army>2 || state.lobby.host<0 || state.lobby.host>=24 {return false}
 for p in state.lobby.players {if p.team>=8 || p.race>1 {return false}}
 if state.has_view {
  v:=&state.view
  if v.slot!=(0 if state.role=="observer" else u8(state.seat)) || len(v.entities)>200 || len(v.projectiles)>100 || len(v.sounds)>256 {return false}
  for fog in v.fog {if fog>10 {return false}}
  for e in v.entities {if e.kind<0 || e.kind>55 || e.owner>=OWNER_CAPACITY || len(e.queue)>32 || len(e.research)>32 {return false}}
 }
 return true
}

online_input_bytes :: proc() -> []u8 {
 if online_connecting || online_page==0 || online_page==4 || online_page==5 {return nil}
 switch net_input_focus {
 case 1:return net_player_name[:]
 case 4:return online_server[:]
 case 6:return online_profile_name[:]
 }
 return nil
}
online_input_text :: proc(value: string) {
 bytes:=online_input_bytes();if len(bytes)==0 {return}
 previous:=net_buffer_string(bytes)
 if len(previous)+len(value)<len(bytes) {net_buffer_set(bytes,fmt.tprintf("%s%s",previous,value))}
}
online_input_key :: proc(key: sdl.Scancode) -> bool {
 if key==.ESCAPE {if online_ranked_searching {_=online_send(Online_Request{op="ladder_cancel"});online_ranked_searching=false};if online_connecting {online_shutdown();online_connecting=false} else if online_profile_required {_=online_send(Online_Request{op="leave"})};online_profile_required=false;online_set_error("");if online_page!=0 {online_page=0;net_input_focus=0} else {net_lobby_leave()};return true}
 if online_connecting || online_page==5 {return true}
 if online_page==4 {if key==.RETURN {online_browser_join()};return true}
 if key==.TAB {
  net_input_focus=4 if net_input_focus==1 else 1
  return true
 }
 if key==.RETURN {if online_page==2 {online_connect()};return true}
 if key==.BACKSPACE {bytes:=online_input_bytes();n:=len(net_buffer_string(bytes));if n>0 {n-=1;for n>0 && bytes[n]&0xc0==0x80 {n-=1};for i in n..<len(bytes) {bytes[i]=0}}}
 return true
}
online_panel :: proc(r: ^sdl.Renderer,x,y,w,h: f32) {
 _=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_BLEND)
 _=sdl.SetRenderDrawColor(r,7,12,19,230);fill(r,x,y,w,h)
 _=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_NONE)
 edge:=sdl.FRect{x,y,w,h};set_color(r,112,94,62);_=sdl.RenderRect(r,&edge)
 inset:=sdl.FRect{x+3,y+3,w-6,h-6};set_color(r,42,48,55);_=sdl.RenderRect(r,&inset)
}

draw_online_connection :: proc(r: ^sdl.Renderer) {
 if online_page==5 {
  text_at(r,110,120,"Warcraft I Replays (.wca1)")
  ui_button(r,110,165,260,36,"Refresh Replays");ui_button(r,450,165,200,36,"Previous");ui_button(r,680,165,200,36,"Next");ui_button(r,900,165,260,36,"Open Folder")
  start:=online_replay_page*8
  for i in start..<min(start+8,online_replay_count) {ui_button(r,110,225+f32(i-start)*42,1050,38,net_buffer_string(online_replay_files[i].name[:]))}
  return
 }
 if online_page==4 {
  text_at(r,110,120,"Server Games")
  ui_button(r,110,165,240,40,"Create Game",online_connecting)
  ui_button(r,380,165,240,40,"Join Game",online_connecting)
  ui_button(r,650,165,240,40,"Observe Game",online_connecting)
  ui_button(r,920,165,240,40,"Refresh")
  for i in 0..<min(8,online_server_count) {ui_button(r,110,235+f32(i)*42,1050,38,net_buffer_string(online_servers[i].name[:]),online_selected_server==i)}
  if online_server_count==0 {text_at(r,110,245,"No games are open. Choose Create Game to host one.")}
  return
 }
 if online_page==6 {
  text_at(r,390,110,"Ranked - sign in from the Arena launcher")
  for mode in 0..<5 {ui_button(r,260+f32(mode)*155,165,145,42,ONLINE_RANKED_MODES[mode],online_ranked_mode==mode)}
  ui_button(r,390,220,500,66,"Find Match - Human",online_ranked_searching)
  ui_button(r,390,315,500,66,"Find Match - Orc",online_ranked_searching)
  if online_ranked_searching {ui_button(r,390,410,500,52,"Cancel Search")}
  if online_ranked_mode>0 && online_ranked_mode<4 {
   ui_button(r,245,485,240,48,"Create Party")
   ui_button(r,520,485,240,48,"Paste Party Code")
   ui_button(r,795,485,240,48,"Clear Party")
   text_at(r,245,550,"Share code, then everyone chooses the same mode and Find Match." if len(net_buffer_string(online_party_code[:]))>0 else "Solo queue - or create a party for a full team.")
   if online_ranked_searching {text_at(r,245,580,net_buffer_string(online_party_roster[:]))}
  }
  return
 }
 if online_page==0 {
  ui_button(r,390,180,500,66,"Local LAN")
  ui_button(r,390,285,500,66,"Direct Connect")
  ui_button(r,390,390,500,66,"Server")
  ui_button(r,390,495,500,52,"Replays")
  ui_button(r,390,560,500,52,"Ranked")
 } else {
  labels:=[4]string{"","Server","Direct Connect","Local LAN"}
  draw_font_object(r,menu_text,490,90,labels[online_page])
  {
   text_at(r,100,157,"Player name");ui_button(r,340,140,820,44,fmt.tprintf("%s%s",net_buffer_string(net_player_name[:]),"_" if net_input_focus==1 else ""))
   if online_page==2 {
    text_at(r,100,232,"Server address");ui_button(r,340,215,820,44,fmt.tprintf("%s%s",net_buffer_string(online_server[:]),"_" if net_input_focus==4 else ""))
    text_at(r,340,283,"Example: http://192.168.1.50:4283")
    ui_button(r,450,355,500,52,"Connect")
    ui_button(r,450,415,500,36,"Join as Observer" if online_join_as_observer else "Join as Player")
   } else {
    ui_button(r,110,215,420,46,"Host LAN Game");ui_button(r,690,215,470,46,"Refresh LAN Games")
    ui_button(r,110,265,420,24,"Join as Observer" if online_join_as_observer else "Join as Player")
    for i in 0..<min(8,online_server_count) {ui_button(r,110,295+f32(i)*36,1050,32,fmt.tprintf("%s    %s",net_buffer_string(online_servers[i].name[:]),net_buffer_string(online_servers[i].url[:]))) }
   }
  }
 }
}
online_connection_click :: proc(x,y: f32) {
 if online_connecting {return}
 if online_page==5 {
  if y>=165 && y<201 {
   if x>=110 && x<370 {_=online_send(Online_Request{op="replay_list"})}
   if x>=450 && x<650 {online_replay_page=max(0,online_replay_page-1)}
   if x>=680 && x<880 {online_replay_page=min(max(0,(online_replay_count-1)/8),online_replay_page+1)}
   if x>=900 && x<1160 {_=online_send(Online_Request{op="replay_folder"})}
  }
  start:=online_replay_page*8
  for i in start..<min(start+8,online_replay_count) {row:=225+f32(i-start)*42;if x>=110 && x<1160 && y>=row && y<row+38 {online_connecting=online_send(Online_Request{op="replay_open",server=net_buffer_string(online_replay_files[i].path[:])});return}}
  return
 }
 if online_page==4 {
  if y>=165 && y<205 {
   if x>=110 && x<350 {online_browser_join(false,true)}
   if x>=380 && x<620 {online_browser_join()}
   if x>=650 && x<890 {online_browser_join(true)}
   if x>=920 && x<1160 {online_set_error("");_=online_send(Online_Request{op="browse",server=net_buffer_string(online_directory[:])})}
   return
  }
  for i in 0..<min(8,online_server_count) {row:=235+f32(i)*42;if x>=110 && x<1160 && y>=row && y<row+38 {online_selected_server=i;return}}
  return
 }
 if online_page==6 {
  if y>=165 && y<207 && !online_ranked_searching {for mode in 0..<5 {left:=260+f32(mode)*155;if x>=left && x<left+145 {online_ranked_mode=mode;online_party_code={};return}}}
  if x>=390 && x<890 && !online_ranked_searching {
   if y>=220 && y<286 {_=online_send(Online_Request{op="ladder_queue",auth=net_buffer_string(online_auth[:]),mode=ONLINE_RANKED_MODES[online_ranked_mode],party_code=net_buffer_string(online_party_code[:]),race=0})}
   if y>=315 && y<381 {_=online_send(Online_Request{op="ladder_queue",auth=net_buffer_string(online_auth[:]),mode=ONLINE_RANKED_MODES[online_ranked_mode],party_code=net_buffer_string(online_party_code[:]),race=1})}
  }
  if x>=390 && x<890 && y>=410 && y<462 && online_ranked_searching {_=online_send(Online_Request{op="ladder_cancel"})}
  if online_ranked_mode>0 && online_ranked_mode<4 && !online_ranked_searching && y>=485 && y<533 {
   if x>=245 && x<485 {_=online_send(Online_Request{op="ladder_party_create",auth=net_buffer_string(online_auth[:]),mode=ONLINE_RANKED_MODES[online_ranked_mode]})}
   if x>=520 && x<760 {value:=sdl.GetClipboardText();if value!=nil {net_buffer_set(online_party_code[:],string(cast(cstring)value));sdl.free(value);online_set_error("Party code pasted.")}}
   if x>=795 && x<1035 {online_party_code={};online_set_error("Solo queue selected.")}
  }
  return
 }
 if online_page==0 {
  if x>=390 && x<890 && y>=560 && y<612 {online_page=6;online_set_error("");return}
  if x>=390 && x<890 && y>=495 && y<547 {online_page=5;online_replay_count=0;_=online_send(Online_Request{op="replay_list"});return}
  if x>=390 && x<890 {
   if y>=390 && y<456 {online_page=4;online_server_count=0;online_selected_server=-1;online_browser_next_poll=sdl.GetTicks()+2000;net_input_focus=0;online_set_error("");_=online_send(Online_Request{op="browse",server=net_buffer_string(online_directory[:])})}
   if y>=285 && y<351 {online_page=2;net_input_focus=4}
   if y>=180 && y<246 {online_page=3;net_input_focus=1;_=online_send(Online_Request{op="discover"})}
  }
 } else {
  if y>=140 && y<184 && x>=340 {net_input_focus=1}
  if online_page==2 {
   if y>=215 && y<259 && x>=340 {net_input_focus=4}
   if y>=355 && y<407 && x>=450 && x<950 {online_connect()}
   if y>=415 && y<451 && x>=450 && x<950 {online_join_as_observer=!online_join_as_observer}
  } else {
   if y>=265 && y<289 && x>=110 && x<530 {online_join_as_observer=!online_join_as_observer;return}
   if y>=215 && y<261 {if x>=110 && x<530 {online_connect("",true)};if x>=690 && x<1160 {_=online_send(Online_Request{op="discover"})}}
   for i in 0..<min(8,online_server_count) {row:=295+f32(i)*36;if y>=row && y<row+32 && x>=110 && x<1160 {net_buffer_set(online_server[:],net_buffer_string(online_servers[i].url[:]));online_join_as_observer=online_servers[i].running && !online_servers[i].rejoin;online_connect()}}
  }
 }
 _=sdl.StartTextInput(game_window)
}

// Alternate snapshots and commands when both are queued, so neither high input
// rates nor continuous polling can starve the other over a high-latency link.
online_next_request_index :: proc(last_was_poll: bool) -> int {
 for queued,i in online_requests {if queued.poll!=last_was_poll {return i}}
 return 0
}

online_set_catalog :: proc(catalog: []Server_Map) {
 for item in online_catalog {delete(item.name);delete(item.id);delete(item.format)};clear(&online_catalog)
 for item in catalog {local:=item;local.name=strings.clone(item.name);local.id=strings.clone(item.id);local.format=strings.clone(item.format);local.path="";local.preview={};append(&online_catalog,local)}
}
online_map_name :: proc() -> string {
 for item in online_catalog {if item.index==int(online_map_index) {return item.name}}
 return custom_map_label(int(net_lobby.map_index))
}
online_cycle_map :: proc() {
 if len(online_catalog)==0 {return}
 at:=0;for item,i in online_catalog {if item.index==int(online_map_index) {at=i;break}}
 for offset in 1..=len(online_catalog) {
  item:=online_catalog[(at+offset)%len(online_catalog)];supported:=true
  for p,slot in net_lobby.players {if p.occupied && !item.slots[slot] {supported=false;break}}
  if !supported {continue}
  online_map_index=u32(item.index);net_lobby.map_index=u8(item.index) if item.index<26 else 5
  if item.index>=26 {net_lobby.resources=0;net_lobby.army=0};return
 }
}

online_host_local_map :: proc() {
 backing:=context.allocator;context.allocator=context.temp_allocator;defer {context.allocator=backing}
 catalog:=server_custom_map_catalog()
 if len(catalog)==0 {online_set_error("Save a map in My Maps first.");return}
 item:=catalog[online_local_map_choice%len(catalog)];online_local_map_choice+=1
 online_set_error(fmt.tprintf("Hosting map: %s",item.name))
 _=online_send_data("host_map",struct {path,name: string}{item.path,item.name})
}
