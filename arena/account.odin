package main

import background "../shared/process"

import "core:encoding/json"
import "core:os"
import "core:fmt"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import "core:path/filepath"
import arena_player "../shared/player"
import maps "../shared/maps"
import sdl "vendor:sdl3"

Account_Reply :: struct {
 op: string,ok,signed_in,remembered,profile_required,rating_available,guest: bool,
 error,username,user_id,warning,guest_token,replay_path,replay_game: string,
 ladder: struct {game_id,map_id: string,maps: []struct {id,name: string,max_players: int,preview: maps.Strategic_Preview},entries: []struct {rank,mmr,wins,losses,tier: int,username,league: string}},
 rating: struct {standing: struct {mmr,wins,losses,draws,games: int},league: string,tier,placement_remaining: int},
 social: struct {
  cursor: u64,player_total,moderation_pending: int,
  players: []struct {name: string,friend,guest,test,moderator: bool},
  messages: []struct {sequence: u64,from,to,text,channel: string,guest,test: bool},
  friends,requests,ignored: []string,
  username,bio: string,online,friend,request,guest,local,test,moderator: bool,
  records: []struct {game,mode,league: string,mmr,tier,wins,losses,draws,games,rank: int},
  map_records: []struct {game,mode,map_id,map_name,league: string,mmr,tier,wins,losses,draws,games,rank: int},
  matches: []struct {replay_available: bool,id,game,mode,date,result,map_id,map_name: string,map_mmr_change: int,mmr_change: int,opponents: []string},
  tournaments: []struct {id,name,game_id,mode,format,status,result,team_name,created_at: string,seed,wins,losses,placement: int},
  replays: []struct {name,path,created,match_id: string},
  reports: []struct {id,reporter,target,target_name,message,reason: string,message_sequence: u64,created_at: string},
 },
 tournaments: []Tournament_Reply,
}
account_auth: string
account_name: string
account_signed_in,account_profile,account_busy: bool
account_demo_edit: bool
account_name_input: [25]u8
account_name_length: int
account_process: os.Process
account_input,account_output: ^os.File
account_thread: ^thread.Thread
account_mutex: sync.Mutex
account_pending,account_result: []u8
account_stopping: bool
ladder_open,ladder_rating_available: bool
ladder_game,ladder_count,ladder_mmr,ladder_wins,ladder_losses,ladder_remaining,ladder_tier: int
ladder_mode: int
LADDER_MODES := [5]string{"1v1","2v2","3v3","4v4","ffa"}
ladder_league: [32]u8
ladder_entries: [10]struct {rank,mmr,wins,losses,tier: int,username: [32]u8,league: [32]u8}

demo_path :: proc() -> string {
 if arena_player.Local_Directory!="" {return filepath.join([]string{arena_player.Local_Directory,"demo-profile.json"},context.temp_allocator) or_else ""}
 pref:=sdl.GetPrefPath("wcarena","Warcraft Arena");if pref==nil {return ""};defer sdl.free(pref)
 return filepath.join([]string{string(cstring(pref)),"demo-profile.json"},context.temp_allocator) or_else ""
}
demo_load :: proc() {
 path:=demo_path();if path=="" {return}
 data,err:=os.read_entire_file(path,context.temp_allocator);if err!=nil {return}
 saved: struct {name: string};if json.unmarshal(data,&saved,allocator=context.temp_allocator)!=nil {return}
 if len(saved.name)<1 || len(saved.name)>24 || strings.trim_space(saved.name)=="" {return}
 for c in saved.name {if c<32 || c>126 {return}}
 account_name_input={};account_name_length=copy(account_name_input[:],transmute([]u8)saved.name)
}
demo_save :: proc(window: ^sdl.Window) {
 name:=strings.trim_space(string(account_name_input[:account_name_length]))
 if len(name)<1 || len(name)>24 {status="Choose a demo name of 1-24 printable characters.";return}
 delete(arena_player.Demo_Name);arena_player.Demo_Name=strings.clone(name);arena_player.Demo_Active=true
 delete(arena_player.Demo_Token);arena_player.Demo_Token="";account_signed_in=false
 account_demo_edit=false;_=sdl.StopTextInput(window);status="Connecting the demo profile for online play..."
 path:=demo_path();data,err:=json.marshal(struct {name: string}{name},allocator=context.temp_allocator)
 if path=="" || err!=nil || os.write_entire_file(path,data)!=nil {status="Demo profile selected for this session; the name could not be saved."}
 account_request("guest_login")
}

ladder_copy :: proc(dst: []u8,value: string) {for &b in dst {b=0};copy(dst[:max(0,len(dst)-1)],transmute([]u8)value)}
ladder_text :: proc(src: []u8) -> string {n:=0;for n<len(src) && src[n]!=0 {n+=1};return string(src[:n])}

// Registered-account credentials stay inside the Go helper. The temporary
// demo capability crosses only the private pipe and stays in process memory.
account_io :: proc(_: rawptr) {
 for {
  sync.lock(&account_mutex)
  stopping:=account_stopping
  request:=account_pending;account_pending=nil
  sync.unlock(&account_mutex)
  if stopping {delete(request);return}
  if len(request)==0 {time.sleep(10*time.Millisecond);continue}
  failed:=false;at:=0
  for at<len(request) {n,e:=os.write(account_input,request[at:]);if e!=nil || n==0 {failed=true;break};at+=n}
  delete(request)
  if !failed {_,e:=os.write(account_input,[]u8{'\n'});failed=e!=nil}
  line:=make([dynamic]u8)
  for !failed {
   buffer:[2048]u8;n,e:=os.read(account_output,buffer[:])
   if e!=nil || n==0 || len(line)+n>8*1024*1024 {failed=true;break}
   append(&line,..buffer[:n]);if line[len(line)-1]=='\n' {break}
  }
  result:=make([]u8,len(line));copy(result,line[:]);delete(line)
  if failed {delete(result);result=transmute([]u8)strings.clone("{\"ok\":false,\"error\":\"Account helper stopped. Try signing in again.\"}")}
  sync.lock(&account_mutex);account_result=result;sync.unlock(&account_mutex)
  if failed {return}
 }
}
account_start :: proc() -> bool {
 if account_process.pid!=0 {return true}
 helper:="war1-network.exe" when ODIN_OS==.Windows else "war1-network"
 if !os.is_file(helper) {status="Account helper missing. Build the server helper to enable sign-in.";return false}
 child_in,parent_in,e:=os.pipe();if e!=nil {return false}
 parent_out,child_out,e2:=os.pipe()
 if e2!=nil {os.close(child_in);os.close(parent_in);return false}
 process,err:=background.Start(os.Process_Desc{command=[]string{resolve(helper),"bridge"},stdin=child_in,stdout=child_out})
 os.close(child_in);os.close(child_out)
 if err!=nil {os.close(parent_in);os.close(parent_out);return false}
 account_process=process;account_input=parent_in;account_output=parent_out;account_stopping=false
 account_thread=thread.create_and_start_with_data(nil,account_io,name="Arena account")
 if account_thread==nil {account_shutdown();return false}
 return true
}
account_request :: proc(op: string,provider: string="") {
 if account_busy || !account_start() {return}
 bytes,err:=json.marshal(struct {op,auth,provider,name,game_id,mode,map_id: string}{op,account_auth,provider,string(account_name_input[:account_name_length]),"warcraft1" if ladder_game==0 else "warcraft2",LADDER_MODES[ladder_mode],ladder_map_id()})
 if err!=nil {return}
 account_busy=true
 sync.lock(&account_mutex);account_pending=bytes;sync.unlock(&account_mutex)
 if op=="account_login" {status="Complete sign-in in your browser. You can keep playing offline."}
}
account_update :: proc(window: ^sdl.Window) {
 sync.lock(&account_mutex);result:=account_result;account_result=nil;sync.unlock(&account_mutex)
 if len(result)==0 {return};defer delete(result)
 account_busy=false
 reply:Account_Reply
 if json.unmarshal(result,&reply,allocator=context.temp_allocator)!=nil {status="Invalid account response.";return}
 if !reply.ok {
  if reply.op=="social_message" {social_message_pending=false}
  // An absent remembered session is normal on a fresh installation.
  if reply.op=="account_restore" {account_signed_in=false;account_profile=false;_=sdl.StopTextInput(window)} else if reply.op=="guest_login" {account_signed_in=false;status=fmt.aprintf("Demo is available offline. Online demo unavailable: %s",reply.error)} else {status=strings.clone(reply.error)}
  if reply.op=="" {account_shutdown()}
  return
 }
 if strings.has_prefix(reply.op,"social_") {social_accept(reply,window);return}
 if strings.has_prefix(reply.op,"tournament_") {tournament_accept(reply);return}
 if reply.op=="ladder_info" {
  ladder_accept_maps(reply)
  ladder_count=min(10,len(reply.ladder.entries));ladder_entries={}
  for entry,i in reply.ladder.entries[:ladder_count] {ladder_entries[i].rank=entry.rank;ladder_entries[i].mmr=entry.mmr;ladder_entries[i].wins=entry.wins;ladder_entries[i].losses=entry.losses;ladder_entries[i].tier=entry.tier;ladder_copy(ladder_entries[i].username[:],entry.username);ladder_copy(ladder_entries[i].league[:],entry.league)}
  ladder_rating_available=reply.rating_available
  if reply.rating_available {ladder_mmr=reply.rating.standing.mmr;ladder_wins=reply.rating.standing.wins;ladder_losses=reply.rating.standing.losses;ladder_remaining=reply.rating.placement_remaining;ladder_tier=reply.rating.tier;ladder_copy(ladder_league[:],reply.rating.league)}
  status="";return
 }
 if reply.op=="guest_logout" {account_signed_in=false;account_profile=false;return}
 account_signed_in=reply.signed_in;account_profile=reply.profile_required
 if reply.guest && reply.guest_token!="" {delete(arena_player.Demo_Token);arena_player.Demo_Token=strings.clone(reply.guest_token)}
 if reply.signed_in && !reply.guest {arena_player.Demo_Active=false}
 delete(account_name);account_name=strings.clone(reply.username)
 if reply.warning!="" || reply.op!="account_restore" {status=strings.clone(reply.warning)}
 if account_profile {_=sdl.StartTextInput(window)} else {_=sdl.StopTextInput(window)}
 if reply.op=="account_logout" {status="Signed out."}
 if reply.op=="guest_login" {status=fmt.aprintf("Local test profile: %s" if os.get_env("WRA_LOCAL_TEST",context.temp_allocator)=="1" else "Online demo name: %s. Ranked play requires a registered account.",reply.username)}
}
account_shutdown :: proc() {
 if account_process.pid==0 {return}
 sync.lock(&account_mutex);account_stopping=true;sync.unlock(&account_mutex)
 _=os.process_kill(account_process)
 if account_thread!=nil {thread.join(account_thread);thread.destroy(account_thread);account_thread=nil}
 _,_=os.process_wait(account_process)
 os.close(account_input);os.close(account_output);account_process={}
 delete(account_pending);account_pending=nil;delete(account_result);account_result=nil;account_busy=false
}
account_draw :: proc() {
 box({112,639,1068,58},{18,26,36});border({112,639,1068,58},{49,59,68})
 if account_busy {label("Connecting to your Arena account...",132,657,0,muted);return}
 if account_demo_edit {
  label("Choose a demo name:",132,657,0,ivory)
  box({325,648,380,40},{9,16,24});border({325,648,380,40},gold)
  label(fmt.tprintf("%s_",string(account_name_input[:account_name_length])),338,657,0,ivory)
  box({750,648,190,40},{32,40,49});label("Cancel",845,656,0,ivory,true)
  box({968,648,192,40},{67,58,40});label("Use Demo Name",1064,656,0,ivory,true)
 } else if account_profile {
  label("Choose a player name:",132,657,0,ivory)
  box({325,648,380,40},{9,16,24});border({325,648,380,40},gold)
  label(fmt.tprintf("%s_",string(account_name_input[:account_name_length])),338,657,0,ivory)
  box({968,648,192,40},{67,58,40});label("Save player name",1064,656,0,ivory,true)
 } else if arena_player.Demo_Active {
  label(fmt.tprintf("Demo: %s%s",arena_player.Demo_Name," (online)" if account_signed_in else " (offline)"),132,657,0,ivory)
  box({750,648,190,40},{32,40,49});label("Change Name",845,656,0,ivory,true)
  box({968,648,192,40},{32,40,49});label("Exit Demo",1064,656,0,ivory,true)
 } else if account_signed_in {
  label(fmt.tprintf("Signed in as %s",account_name),132,657,0,ivory)
  box({968,648,192,40},{32,40,49});label("Sign out",1064,656,0,ivory,true)
 } else {
  label("One Arena account for both games",132,657,0,muted)
  box({500,648,210,40},{32,40,49});label("Play Demo",605,656,0,ivory,true)
  box({722,648,210,40},{32,40,49});label("Sign in with Google",827,656,0,ivory,true)
  box({944,648,216,40},{32,40,49});label("Sign in with Discord",1052,656,0,ivory,true)
 }
}
account_click :: proc(x,y: f32,window: ^sdl.Window) -> bool {
 if y<639 || y>=697 {return false}
 if account_busy {return true}
 if account_demo_edit {if x>=750 && x<940 {account_demo_edit=false;_=sdl.StopTextInput(window)} else if x>=968 && x<1160 {demo_save(window)}
 } else if account_profile {if x>=968 && x<1160 {account_request("account_profile")}
 } else if arena_player.Demo_Active {
  if x>=750 && x<940 {account_name_input={};account_name_length=copy(account_name_input[:],transmute([]u8)arena_player.Demo_Name);account_demo_edit=true;_=sdl.StartTextInput(window)}
  if x>=968 && x<1160 {if arena_player.Demo_Token!="" {account_request("guest_logout")};arena_player.Demo_Active=false;account_signed_in=false;delete(arena_player.Demo_Token);arena_player.Demo_Token="";status=""}
 } else if account_signed_in {if x>=968 && x<1160 {account_request("account_logout")}
 } else {
  if x>=500 && x<710 {account_demo_edit=true;demo_load();_=sdl.StartTextInput(window)}
  if x>=722 && x<932 {account_request("account_login","google")}
  if x>=944 && x<1160 {account_request("account_login","discord")}
 }
 return true
}
account_text :: proc(value: string) {
 if !account_profile && !account_demo_edit || account_busy {return}
 for b in transmute([]u8)value {
  if account_name_length>=24 {break}
  if account_demo_edit {if b>=32 && b<=126 {account_name_input[account_name_length]=b;account_name_length+=1};continue}
  c:=b;if c>='A' && c<='Z' {c+=32}
  if c>='a' && c<='z' || c>='0' && c<='9' || c=='_' {account_name_input[account_name_length]=c;account_name_length+=1}
 }
}
