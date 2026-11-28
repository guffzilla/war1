package warcraft2

import background "../../shared/process"

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:mem"
import "core:path/filepath"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import virtual "core:mem/virtual"
import network "../../shared/network"
import maps "../../shared/maps"
import arena_player "../../shared/player"
import sdl "vendor:sdl3"

Online_Settings :: struct {map_index: u32,speed,resources,army: u8,seed: u32,shared_vision: bool}
Online_Request :: struct {map_ids: []string,map_directory,op,game_id,server,auth,provider,name,role,content_profile,simulation_id,mode,party_code,guest_token: string,guest_mode: bool,race: u8}
Online_Lobby :: struct {
 game_id,content_profile,simulation_id,error: string,
 protocol,host: int,
 players: [8]Worker_Player,
 observers: []struct {seat: int,name: string},
 settings: Online_Settings,
 maps: []Worker_Map,
 starting,running,finished: bool,
}
Online_State :: struct {
 replay: network.Replay_Status,
 lobby: Online_Lobby,
 seat: int,role: string,
 tick,view_tick: u64,
 winner_team: int,
 view: Worker_View,
 has_view: bool,
 ranked_result: network.Ranked_Result,
 chat: []struct {sequence: u64,slot: int,name,text: string,allies,observers: bool},
}
Online_Server :: struct {can_rejoin: bool,game_id,server,name,url,status: string,protocol,players,observers: int,accounts_required,can_join,can_observe: bool}
Online_Reply :: struct {maps_received: []struct {id,path,name,format: string},command_id: u64,queued: []u64,order_acks: []struct {sequence,tick: u64,accepted: bool},op: string,ok: bool,error: string,queue_status,party_code: string,party_members: []string,party_size: int,party_ready: bool,slot: int,replays: []struct {name,path,created: string},state: Online_State,servers: []Online_Server,profile_required: bool,username: string,signed_in: bool}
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
online_metadata: Worker_State
online_data_dir,online_error: string
online_joined,online_active,online_connecting: bool
online_ranked_searching: bool
online_ranked_next_poll: u64
online_rating_animation: network.Ranked_Animation
online_ranked_mode: int
online_party_roster: [256]u8
online_party_code: [160]u8
ONLINE_RANKED_MODES := [5]string{"1v1","2v2","3v3","4v4","ffa"}
online_seat: int
online_state: Online_State
online_state_arena: virtual.Arena
online_state_arena_ready: bool
online_next_poll,online_applied_tick,online_sound_sequence: u64
online_has_view: bool
online_servers: [16]struct {name: [128]u8,url: [256]u8,running,rejoin,can_join,can_observe: bool}
online_server_count: int
online_selected_server: int = -1
online_chat_input: [256]u8
online_chat_open,online_chat_allies: bool
online_replay: network.Replay_Status
online_replay_count,online_replay_page: int
online_replay_files: [128]struct {name: [128]u8,path: [1024]u8}

online_buffer :: proc(bytes: []u8) -> string {n:=0;for n<len(bytes) && bytes[n]!=0 {n+=1};return string(bytes[:n])}
online_buffer_set :: proc(bytes: []u8,value: string) {for &b in bytes {b=0};copy(bytes[:max(0,len(bytes)-1)],transmute([]u8)value)}
online_set_error :: proc(value: string) {delete(online_error);online_error=strings.clone(value)}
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
 root:=os.get_executable_directory(context.temp_allocator) or_else "."
 helper:=fmt.tprintf("%s/war1-network.exe",root)
 child_in,parent_in,err:=os.pipe();if err!=nil {return false}
 parent_out,child_out,out_err:=os.pipe();if out_err!=nil {os.close(child_in);os.close(parent_in);return false}
 worker:=os.get_executable_path(context.temp_allocator) or_else os.args[0]
 process,start_err:=background.Start(os.Process_Desc{command=[]string{helper,"bridge","-worker",worker,"-data-dir",online_data_dir},stdin=child_in,stdout=child_out})
 os.close(child_in);os.close(child_out)
 if start_err!=nil {os.close(parent_in);os.close(parent_out);online_set_error("Could not start network helper");return false}
 online_process=process;online_input,online_output=parent_in,parent_out;online_stopping=false
 online_requests=make([dynamic]Online_Queued_Request);online_replies=make([dynamic][]u8)
 online_allocator=context.allocator
 online_thread=thread.create_and_start_with_data(nil,online_io,name="Warcraft II network")
 if online_thread==nil {online_shutdown();return false};return true
}
online_send :: proc(request: Online_Request) -> bool {
 configured:=request;configured.game_id=network.WARCRAFT2;configured.content_profile="warcraft2-remastered-pud-v1";configured.simulation_id=online_metadata.simulation_id
 if configured.op=="create" || configured.op=="ladder_queue" || configured.op=="join" || configured.op=="host" || configured.op=="login" || configured.op=="resume" || configured.op=="profile" {configured.map_ids=make([]string,len(online_metadata.catalog),context.temp_allocator);for item,i in online_metadata.catalog {configured.map_ids[i]=item.id}}
 directory:=maps.Custom_Directory(network.WARCRAFT2);defer delete(directory);configured.map_directory=directory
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

online_prepare :: proc(data_dir: string) -> bool {
 delete(online_data_dir)
 online_data_dir=filepath.abs(data_dir,context.allocator) or_else strings.clone(data_dir)
 worker_clear_metadata(&online_metadata)
 if err:=worker_prepare(&online_metadata,online_data_dir);err!="" {online_set_error(err);return false}
 if online_metadata.skipped_maps>0 {online_set_error(fmt.tprintf("Skipped %d maps: %s",online_metadata.skipped_maps,online_metadata.warnings[0]))}
 if !online_state_arena_ready {if virtual.arena_init_growing(&online_state_arena)!=nil {return false};online_state_arena_ready=true}
 return online_start_bridge()
}
online_pump :: proc() {
 if online_process.pid==0 {return}
 sync.lock(&online_mutex);replies:=online_replies;online_replies=make([dynamic][]u8);busy:=online_busy || len(online_requests)>0;sync.unlock(&online_mutex)
 defer delete(replies)
 for bytes in replies {
  defer delete(bytes)
  reply: Online_Reply
  if json.unmarshal(bytes,&reply,allocator=context.temp_allocator)!=nil {online_set_error("Invalid network response");continue}
  if reply.op=="create" || reply.op=="join" || reply.op=="host" || reply.op=="login" || reply.op=="resume" || reply.op=="profile" || reply.op=="replay_open" {online_connecting=false}
  for ack in reply.order_acks {if !ack.accepted {online_set_error("Order rejected: resources, prerequisites or target changed.")}}
  for item in reply.maps_received {
   found:=false;for local in online_metadata.catalog {if local.id==item.id {found=true;break}}
   if !found {local_name:=strings.clone(item.name);append(&online_metadata.catalog,Worker_Map{id=strings.clone(item.id),name=local_name,index=len(online_metadata.catalog)});append(&online_metadata.maps,Frontend_Scenario_Map{path=strings.clone(item.path),name=local_name})}
  }
  if !reply.ok {online_set_error(reply.error);continue}
  if reply.op=="host_map" {online_set_error("Map ready. Players download missing maps automatically.")}
  if reply.op=="ladder_party_create" && reply.party_code!="" {
   online_buffer_set(online_party_code[:],reply.party_code)
   value,_:=strings.clone_to_cstring(reply.party_code,context.temp_allocator);_=sdl.SetClipboardText(value)
   online_set_error("Party code copied. Send it to your teammates.")
  }
  if reply.op=="ladder_queue" || reply.op=="ladder_poll" || reply.op=="ladder_cancel" {
   if reply.queue_status=="searching" || reply.queue_status=="matched" {online_ranked_searching=true;online_set_error("Searching for ranked opponents...");if reply.party_size>0 {online_buffer_set(online_party_roster[:],fmt.tprintf("Teammates: %v",reply.party_members));online_set_error(fmt.tprintf("Party %d/%d - %s",len(reply.party_members),reply.party_size,"Searching for opponents" if reply.party_ready else "Waiting for teammates and leader"))}}
   else if reply.queue_status=="joined" {
    if reply.slot<0 || reply.slot>=8 {online_ranked_searching=false;online_set_error("Invalid ranked player seat");continue}
    online_ranked_searching=false;online_joined=true;online_seat=reply.slot;online_set_error("Match found. Preparing game...")
   } else if reply.queue_status=="idle" {online_ranked_searching=false;online_set_error("")}
  }
  if reply.op=="create" || reply.op=="join" || reply.op=="host" || reply.op=="login" || reply.op=="resume" || reply.op=="profile" || reply.op=="replay_open" {
   if reply.profile_required {online_set_error("Choose an Arena player name from the shared account screen first.");continue}
   if reply.slot<0 || reply.slot>=24 {online_set_error("Invalid participant seat");continue}
   online_joined=true;online_seat=reply.slot;online_set_error("")
  }
  if reply.op=="replay_list" {
   online_replay_count=min(128,len(reply.replays));online_replay_page=0
   for entry,i in reply.replays[:online_replay_count] {online_buffer_set(online_replay_files[i].name[:],entry.name);online_buffer_set(online_replay_files[i].path[:],entry.path)}
   if online_replay_count==0 {online_set_error("Open Folder to copy or share .wca2 files.")}
  }
  if reply.op=="discover" || reply.op=="browse" {
   previous:=""
   if online_selected_server>=0 && online_selected_server<online_server_count {previous=strings.clone(online_buffer(online_servers[online_selected_server].url[:]),context.temp_allocator)}
   online_server_count=min(16,len(reply.servers));online_selected_server=-1
   for entry,i in reply.servers[:online_server_count] {
    online_buffer_set(online_servers[i].name[:],fmt.tprintf("%s | %s | %d playing, %d watching",entry.name,"Rejoin" if entry.can_rejoin else "In Progress" if entry.status=="in_progress" else "Waiting for Players",entry.players,entry.observers))
    online_buffer_set(online_servers[i].url[:],entry.url);online_servers[i].running=entry.status=="in_progress";online_servers[i].rejoin=entry.can_rejoin
    online_servers[i].can_join=entry.can_join;online_servers[i].can_observe=entry.can_observe
    if entry.url==previous {online_selected_server=i}
   }
   if previous=="" && online_server_count>0 {online_selected_server=0}

  }
  if reply.op=="poll" || reply.op=="replay_open" {
   online_state={}
   virtual.arena_free_all(&online_state_arena)
   saved: Online_Reply
   if json.unmarshal(bytes,&saved,allocator=virtual.arena_allocator(&online_state_arena))!=nil {online_set_error("Invalid match state");continue}
   state:=&saved.state
   if state.lobby.game_id!=network.WARCRAFT2 || state.lobby.simulation_id!=online_metadata.simulation_id || state.lobby.protocol!=network.PROTOCOL || state.seat<0 || state.seat>=24 {online_set_error("Incompatible game state");continue}
   network.ranked_animation_update(&online_rating_animation,state.ranked_result,sdl.GetTicks())
   if state.replay.active && (state.replay.generation!=online_replay.generation || state.replay.position_ms<online_replay.position_ms) {
    online_sound_sequence=0
    if state.has_view {for sound in state.view.sounds {online_sound_sequence=max(online_sound_sequence,sound.sequence)}}
    online_has_view=false
   }
   online_replay=state.replay
   online_state=state^;online_seat=state.seat
   if state.lobby.error!="" {online_set_error(state.lobby.error)}
  }
 }
 if online_joined && len(online_orders)>0 {online_flush_orders()}
 if online_joined && sdl.GetTicks()>=online_next_poll {online_next_poll=sdl.GetTicks()+50;_=online_send(Online_Request{op="poll"})}
 else if online_ranked_searching && !busy && sdl.GetTicks()>=online_ranked_next_poll {online_ranked_next_poll=sdl.GetTicks()+1000;_=online_send(Online_Request{op="ladder_poll"})}
}
Online_Order :: struct {command: u8,flags: u16,entity: u32,x,y: i32,argument: u32}
online_orders: [dynamic]Online_Order
online_send_order :: proc(command: u8,entity,target: int,x,y: int,flags: u16=0) {
 if !online_active || online_seat>=8 {return}
 if len(online_orders)>=1536 {online_set_error("Too many pending orders; wait for the connection.");return}
 append(&online_orders,Online_Order{command,flags,u32(entity+1),i32(x),i32(y),u32(target)})
}
online_flush_orders :: proc() {
 if len(online_orders)==0 {return}
 count:=min(12,len(online_orders))
 if online_send_data("commands",struct {orders: []Online_Order}{online_orders[:count]}) {for i in count..<len(online_orders) {online_orders[i-count]=online_orders[i]};resize(&online_orders,len(online_orders)-count)}
}

online_leave :: proc() {
 if online_ranked_searching {_=online_send(Online_Request{op="ladder_cancel"})}
 if online_joined {_=online_send(Online_Request{op="leave"})}
 if online_joined || online_ranked_searching {
  // Give the helper a bounded opportunity to finish the Leave request before
  // terminating it; queued commands and authentication work cannot hang exit.
  for _ in 0..<50 {
   sync.lock(&online_mutex);pending:=online_busy || len(online_requests)>0;sync.unlock(&online_mutex)
   if !pending {break};time.sleep(10*time.Millisecond)
  }
 }
 online_selection_reset();online_chat_open=false;online_chat_allies=false;online_chat_input={}
 clear(&online_orders);online_shutdown();online_replay={};online_active=false;online_joined=false;online_connecting=false;online_ranked_searching=false;online_state={};online_has_view=false;online_applied_tick=0;online_rating_animation={}
 if online_state_arena_ready {virtual.arena_destroy(&online_state_arena);online_state_arena_ready=false}
}

// Alternate snapshots and commands when both are queued, so neither high input
// rates nor continuous polling can starve the other over a high-latency link.
online_next_request_index :: proc(last_was_poll: bool) -> int {
 for queued,i in online_requests {if queued.poll!=last_was_poll {return i}}
 return 0
}
