package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:sync"
import arena_player "../shared/player"
import sdl "vendor:sdl3"
import sdlimg "vendor:sdl3/image"

Social_Person :: struct {name: [25]u8,friend,guest,test,moderator: bool}
Social_Line :: struct {from,to: [25]u8,text: [257]u8,sequence: u64,guest,test: bool}
Social_Report :: struct {id,target_name,reporter,message,reason,created_at: [256]u8,target: [64]u8,message_sequence: u64}
Social_Record :: struct {game,mode,league: [32]u8,mmr,tier,wins,losses,draws,games,rank: int}
Social_Match :: struct {replay_available: bool,map_id: [65]u8,map_name: [241]u8,map_mmr_change: int,id: [129]u8,game,mode,date,result: [48]u8,mmr_change: int,opponents: [160]u8}
Social_Replay :: struct {name: [128]u8,path: [1024]u8,match_id: [129]u8}
Social_Tournament :: struct {id: [96]u8,name: [49]u8,game_id,mode,format,status,result,team_name: [32]u8,created_at: [48]u8,seed,wins,losses,placement: int}
social_open,social_profile_open,social_bio_edit: bool
social_message_pending: bool
social_cursor,social_next_poll: u64
social_players: [256]Social_Person
social_player_count: int
social_player_total: int
social_lists: [3][256][25]u8 // friends, incoming requests, ignored
social_list_counts: [3]int
social_tab,social_selected,social_page: int
social_channel: int // 0 general, 1 Warcraft I, 2 Warcraft II, 3 direct message
social_dm_peer: [25]u8
social_dms: [16][25]u8
social_dm_count: int
social_is_moderator,social_reports_open: bool
social_report_count: int
social_reports: [50]Social_Report
social_lines: [60]Social_Line
social_line_count: int
social_target,social_whisper,social_profile_name: [25]u8
social_profile_bio: [513]u8
social_profile_online,social_profile_friend,social_profile_request,social_profile_guest,social_profile_local,social_profile_test: bool
social_records: [10]Social_Record
social_record_count: int
social_matches: [20]Social_Match
social_match_count,social_match_page: int
social_replays: [128]Social_Replay
social_replay_count: int
social_profile_maps: bool
social_map_page: int
Social_Map_Record :: struct {game,mode,id,name,league: string,mmr,tier,wins,losses,draws,games,rank: int}
social_map_records: [dynamic]Social_Map_Record
social_profile_history: bool
social_profile_tournaments: bool
social_tournaments: [20]Social_Tournament
social_tournament_count,social_tournament_page,social_tournament_match_page,social_tournament_selected: int
social_tournament_detail: Tournament_View
social_tournament_detail_open: bool
social_context_open: bool
social_context_x,social_context_y: f32
social_context_tab: int
social_context_sequence: u64
social_input: [513]u8
social_input_len: int
social_queued_op,social_queued_target,social_queued_text,social_queued_action,social_queued_report: string
social_queued_tournament: string
social_queued_sequence: u64
social_rank_textures: [7]^sdl.Texture
social_tournament_medals: [3]^sdl.Texture
SOCIAL_RANK_NAMES :: [7]string{"bronze", "silver", "gold", "platinum", "diamond", "master", "grandmaster"}
SOCIAL_TOURNAMENT_MEDALS :: [3]string{"goldcup","silvercup","bronzecup"}

social_rank_assets_load :: proc() {
	for name, i in SOCIAL_RANK_NAMES {
		path, _ := filepath.join([]string{root, "assets", "ranks", fmt.tprintf("%s.png", name)}, context.temp_allocator)
		cpath, _ := strings.clone_to_cstring(path, context.temp_allocator)
		social_rank_textures[i] = sdlimg.LoadTexture(renderer, cpath)
	}
	for name, i in SOCIAL_TOURNAMENT_MEDALS {
		path, _ := filepath.join([]string{root, "assets", "tournaments", fmt.tprintf("%s.png", name)}, context.temp_allocator)
		cpath, _ := strings.clone_to_cstring(path, context.temp_allocator)
		social_tournament_medals[i] = sdlimg.LoadTexture(renderer, cpath)
	}
}

social_rank_assets_destroy :: proc() {
	for &texture in social_rank_textures {
		if texture != nil { sdl.DestroyTexture(texture); texture = nil }
	}
	for &texture in social_tournament_medals {if texture!=nil {sdl.DestroyTexture(texture);texture=nil}}
}

social_tournament_medal :: proc(placement:int,x,y,size:f32) {
	if placement<1 || placement>3 {return}
	texture:=social_tournament_medals[placement-1]
	if texture!=nil {rect:=sdl.FRect{x,y,size,size};_=sdl.RenderTexture(renderer,texture,nil,&rect)}
}

social_rank_badge :: proc(league: string, x, y, size: f32) {
	index := -1
	normalized, _ := strings.to_lower(league, context.temp_allocator)
	for name, i in SOCIAL_RANK_NAMES {
		if normalized == name { index = i; break }
	}
	if index >= 0 && social_rank_textures[index] != nil {
		rect := sdl.FRect{x, y, size, size}
		_ = sdl.RenderTexture(renderer, social_rank_textures[index], nil, &rect)
	}
}

social_tier_name :: proc(league: string, tier: int) -> string {
	if tier <= 0 { return league }
	roman := "III"
	if tier == 1 { roman = "I" } else if tier == 2 { roman = "II" }
	return fmt.tprintf("%s %s", league, roman)
}

social_match_record :: proc(game, mode: string) -> Social_Record {
	for &record in social_records[:social_record_count] {
		if ladder_text(record.game[:]) == game && ladder_text(record.mode[:]) == mode { return record }
	}
	return {}
}
social_tournament_team_name :: proc(t: ^Tournament_View,id: string) -> string {
	if id=="" {return "TBD"}
	for &team in t.entrants[:t.entrant_count] {if ladder_text(team.id[:])==id {return ladder_text(team.name[:])}}
	return "TBD"
}

social_request :: proc(op: string,target: string="",text: string="",action: string="",sequence:u64=0,report_id:string="",tournament_id:string="") {
 if op=="social_message" && social_message_pending {return}
 if account_busy {
  if op!="social_poll" && social_queued_op=="" {social_queued_op=strings.clone(op);social_queued_target=strings.clone(target);social_queued_text=strings.clone(text);social_queued_action=strings.clone(action);social_queued_sequence=sequence;social_queued_report=strings.clone(report_id);social_queued_tournament=strings.clone(tournament_id);if op=="social_message" {social_message_pending=true}}
  return
 }
 if !account_start() {return}
 channel:="general";if social_channel==1 {channel="warcraft1"} else if social_channel==2 {channel="warcraft2"} else if social_channel==3 {channel="dm"}
 request_target:=target
 if op=="social_poll" {request_target="";if social_channel==3 {request_target=ladder_text(social_dm_peer[:])}}
 if op=="social_message" {request_target="";if social_channel==3 {request_target=ladder_text(social_dm_peer[:])}}
 request:=struct {op,auth,target,text,action,channel,report_id,tournament_id: string,cursor,sequence: u64}{op,account_auth,request_target,text,action,channel,report_id,tournament_id,social_cursor,sequence}
 bytes,err:=json.marshal(request);if err!=nil {status="Could not encode social request.";return}
 account_busy=true;sync.lock(&account_mutex);account_pending=bytes;sync.unlock(&account_mutex)
 if op=="social_message" {social_message_pending=true}
}

social_accept :: proc(reply: Account_Reply,window: ^sdl.Window) {
 if reply.op=="social_replay_download" {social_launch_replay(window,reply.replay_path,reply.replay_game);return}
 if reply.op=="social_poll" {
  social_player_count=min(len(social_players),len(reply.social.players));social_players={}
  social_player_total=reply.social.player_total
  social_is_moderator=reply.social.moderator
  social_report_count=reply.social.moderation_pending
  for entry,i in reply.social.players[:social_player_count] {ladder_copy(social_players[i].name[:],entry.name);social_players[i].friend=entry.friend;social_players[i].guest=entry.guest;social_players[i].test=entry.test;social_players[i].moderator=entry.moderator}
  for entry in reply.social.messages {
   if social_line_count==len(social_lines) {for i in 1..<len(social_lines) {social_lines[i-1]=social_lines[i]};social_line_count-=1}
   line:=&social_lines[social_line_count];line^={};ladder_copy(line.from[:],entry.from);ladder_copy(line.to[:],entry.to);ladder_copy(line.text[:],entry.text);line.sequence=entry.sequence;line.guest=entry.guest;line.test=entry.test;social_line_count+=1
  }
  social_cursor=reply.social.cursor
  for list in 0..<3 {social_list_counts[list]=0;social_lists[list]={}}
  for value in reply.social.friends[:min(256,len(reply.social.friends))] {ladder_copy(social_lists[0][social_list_counts[0]][:],value);social_list_counts[0]+=1}
  for value in reply.social.requests[:min(256,len(reply.social.requests))] {ladder_copy(social_lists[1][social_list_counts[1]][:],value);social_list_counts[1]+=1}
  for value in reply.social.ignored[:min(256,len(reply.social.ignored))] {ladder_copy(social_lists[2][social_list_counts[2]][:],value);social_list_counts[2]+=1}
  selected_name:=ladder_text(social_target[:]);social_selected=-1
  if selected_name!="" {
   count:=social_player_count if social_tab==0 else social_list_counts[social_tab-1]
   for i in 0..<count {name:=ladder_text(social_players[i].name[:]) if social_tab==0 else ladder_text(social_lists[social_tab-1][i][:]);if name==selected_name {social_selected=i;break}}
   if social_selected<0 {social_target={}}
  }
 } else if reply.op=="social_reports" {
  social_report_count=min(len(social_reports),len(reply.social.reports));social_reports={}
  for entry,i in reply.social.reports[:social_report_count] {r:=&social_reports[i];ladder_copy(r.id[:],entry.id);ladder_copy(r.reporter[:],entry.reporter);ladder_copy(r.target[:],entry.target);ladder_copy(r.target_name[:],entry.target_name);ladder_copy(r.message[:],entry.message);ladder_copy(r.reason[:],entry.reason);ladder_copy(r.created_at[:],entry.created_at);r.message_sequence=entry.message_sequence}
  social_reports_open=true
 } else if reply.op=="social_profile" {
  social_profile_open=true;social_bio_edit=false;social_profile_maps=false;social_map_page=0;social_profile_history=false;social_profile_tournaments=false;social_tournament_detail_open=false;social_tournament_selected=-1;social_tournament_page=0;social_tournament_match_page=0
  ladder_copy(social_profile_name[:],reply.social.username);ladder_copy(social_profile_bio[:],reply.social.bio)
  social_profile_online=reply.social.online;social_profile_friend=reply.social.friend;social_profile_request=reply.social.request;social_profile_guest=reply.social.guest;social_profile_local=reply.social.local;social_profile_test=reply.social.test;social_profile_history=false
  social_record_count=min(10,len(reply.social.records));social_records={}
  for &r in social_map_records {delete(r.game);delete(r.mode);delete(r.id);delete(r.name);delete(r.league)};clear(&social_map_records)
  for entry in reply.social.map_records {
   append(&social_map_records,Social_Map_Record{strings.clone(entry.game),strings.clone(entry.mode),strings.clone(entry.map_id),strings.clone(entry.map_name),strings.clone(entry.league),entry.mmr,entry.tier,entry.wins,entry.losses,entry.draws,entry.games,entry.rank})
  }
  for entry,i in reply.social.records[:social_record_count] {r:=&social_records[i];ladder_copy(r.game[:],entry.game);ladder_copy(r.mode[:],entry.mode);ladder_copy(r.league[:],entry.league);r.mmr=entry.mmr;r.tier=entry.tier;r.wins=entry.wins;r.losses=entry.losses;r.draws=entry.draws;r.games=entry.games;r.rank=entry.rank}
  social_match_count=min(len(social_matches),len(reply.social.matches));social_matches={}
  for entry,i in reply.social.matches[:social_match_count] {m:=&social_matches[i];m.replay_available=entry.replay_available;ladder_copy(m.map_id[:],entry.map_id);ladder_copy(m.map_name[:],entry.map_name);m.map_mmr_change=entry.map_mmr_change;ladder_copy(m.id[:],entry.id);ladder_copy(m.game[:],entry.game);ladder_copy(m.mode[:],entry.mode);ladder_copy(m.date[:],entry.date);ladder_copy(m.result[:],entry.result);m.mmr_change=entry.mmr_change;opponent_names:="";for opponent,j in entry.opponents {if j>0 {opponent_names=fmt.tprintf("%s, ",opponent_names)};opponent_names=fmt.tprintf("%s%s",opponent_names,opponent)};ladder_copy(m.opponents[:],opponent_names)}
  social_replay_count=min(len(social_replays),len(reply.social.replays));social_replays={}
  for entry,i in reply.social.replays[:social_replay_count] {ladder_copy(social_replays[i].name[:],entry.name);ladder_copy(social_replays[i].path[:],entry.path);ladder_copy(social_replays[i].match_id[:],entry.match_id)}
  social_tournament_count=min(len(social_tournaments),len(reply.social.tournaments));social_tournaments={}
  for entry,i in reply.social.tournaments[:social_tournament_count] {item:=&social_tournaments[i];ladder_copy(item.id[:],entry.id);ladder_copy(item.name[:],entry.name);ladder_copy(item.game_id[:],entry.game_id);ladder_copy(item.mode[:],entry.mode);ladder_copy(item.format[:],entry.format);ladder_copy(item.status[:],entry.status);ladder_copy(item.result[:],entry.result);ladder_copy(item.team_name[:],entry.team_name);ladder_copy(item.created_at[:],entry.created_at);item.seed=entry.seed;item.wins=entry.wins;item.losses=entry.losses;item.placement=entry.placement}
  social_match_page=0
 } else if reply.op=="social_tournament_detail" {
  if len(reply.tournaments)>0 {tournament_view_copy(&social_tournament_detail,reply.tournaments[0]);social_tournament_detail_open=true;social_tournament_match_page=0}
 } else if reply.op=="social_message" {
  social_message_pending=false;social_input={};social_input_len=0
 } else if reply.op=="social_relation" {
  // Re-fetch the filtered history immediately after an ignore change.
  social_cursor=0;social_line_count=0;social_lines={}
 } else if reply.op=="social_bio" {
  social_bio_edit=false;social_input={};social_input_len=0;social_request("social_profile",account_name)
 }
 if reply.op=="social_moderate" {status="Moderation action recorded.";social_cursor=0;social_line_count=0;social_next_poll=0;if social_is_moderator {social_request("social_reports")}}
 if reply.op=="social_reports" {social_is_moderator=reply.social.moderator}
 if reply.op!="social_poll" {social_next_poll=0}
 if reply.op=="social_relation" {status="Social settings updated."} else if reply.op=="social_bio" {status="Bio saved."} else if reply.op=="social_moderate" {status="Moderation action recorded."} else if reply.op!="social_poll" && reply.op!="social_reports" {status=""}
 if social_open {_=sdl.StartTextInput(window)}
}

social_open_room :: proc(window: ^sdl.Window) {
 if !account_signed_in || account_profile {status="Sign in and choose a player name to enter the shared chat.";return}
 social_open=true;social_profile_open=false;social_bio_edit=false;social_context_open=false;social_reports_open=false;social_cursor=0;social_line_count=0;social_selected=-1;social_tab=0;social_page=0;social_channel=0;social_dm_peer={};social_target={};social_whisper={};social_next_poll=0;status=""
 _=sdl.StartTextInput(window)
}
social_close_room :: proc(window: ^sdl.Window) {social_request("social_leave");social_open=false;social_profile_open=false;social_bio_edit=false;social_context_open=false;social_reports_open=false;social_input={};social_input_len=0;_=sdl.StopTextInput(window)}
social_tick :: proc() {
 if account_busy {return}
 if social_queued_op!="" {
  op,target,text,action,sequence,report,tournament_id:=social_queued_op,social_queued_target,social_queued_text,social_queued_action,social_queued_sequence,social_queued_report,social_queued_tournament
  social_queued_op,social_queued_target,social_queued_text,social_queued_action,social_queued_report,social_queued_tournament="","","","","",""
  social_queued_sequence=0
  if op=="social_message" {social_message_pending=false}
  social_request(op,target,text,action,sequence,report,tournament_id);delete(op);delete(target);delete(text);delete(action);delete(report);delete(tournament_id);return
 }
 if !social_open {return}
 if sdl.GetTicks()>=social_next_poll {social_next_poll=sdl.GetTicks()+1500;social_request("social_poll")}
}

social_trim :: proc(value: string,n: int) -> string {
 if len(value)<=n {return value};end:=n;for end>0 && value[end]&0xc0==0x80 {end-=1};return value[:end]
}

social_add_dm :: proc(name:string) {
	if name=="" {return}
	for &existing in social_dms[:social_dm_count] {if ladder_text(existing[:])==name {ladder_copy(social_dm_peer[:],name);return}}
	if social_dm_count<len(social_dms) {ladder_copy(social_dms[social_dm_count][:],name);social_dm_count+=1}
	ladder_copy(social_dm_peer[:],name)
}
social_select_channel :: proc(channel:int,peer:string="") {
	if channel==3 {social_add_dm(peer)} else {social_dm_peer={};social_whisper={}}
	social_channel=channel;social_cursor=0;social_line_count=0;social_lines={};social_next_poll=0
	social_request("social_poll")
}

social_draw :: proc(present: bool=true) {
 box({0,0,1280,800},{10,16,25});border({26,26,1228,748},{63,67,68})
 label("WARCRAFT ARENA",48,40,2,ivory)
 test_mode:=os.get_env("WRA_SOCIAL_TEST",context.temp_allocator)=="1"
 local_mode:=os.get_env("WRA_LOCAL_TEST",context.temp_allocator)=="1"
 label("LOCAL TEST ROOM - simulated players" if test_mode else "LOCAL TEST ROOM - persistent profiles" if local_mode else "Shared chat - Warcraft I & II",48,82,0,gold if test_mode || local_mode else muted)
 box({44,122,190,520},{15,23,33});border({44,122,190,520},{63,67,68})
 label("CHANNELS",58,136,0,gold)
 channels:=[3]string{"#  general","#  warcraft-i","#  warcraft-ii"}
 for name,i in channels {rect:=sdl.FRect{52,164+f32(i)*34,174,30};box(rect,{62,53,39} if social_channel==i else {24,33,43});label(name,64,rect.y+6,0,ivory)}
 label("DIRECT MESSAGES",58,278,0,muted)
 for i in 0..<min(10,social_dm_count) {name:=ladder_text(social_dms[i][:]);rect:=sdl.FRect{52,302+f32(i)*27,174,24};box(rect,{62,53,39} if social_channel==3 && ladder_text(social_dm_peer[:])==name else {24,33,43});label(fmt.tprintf("@ %s",social_trim(name,17)),62,rect.y+4,0,ivory)}
 box({246,122,626,464},{15,23,33});border({246,122,626,464},{63,67,68})
 channel_title:="# general";if social_channel==1 {channel_title="# warcraft-i"} else if social_channel==2 {channel_title="# warcraft-ii"} else if social_channel==3 {channel_title=fmt.tprintf("@ %s",ladder_text(social_dm_peer[:]))}
 label(channel_title,264,135,0,gold)
 if social_is_moderator {box({730,129,126,28},{35,44,54});border({730,129,126,28},gold);label(fmt.tprintf("Reports (%d)",social_report_count),793,134,0,ivory,true)}
 start:=max(0,social_line_count-15)
 for &line,i in social_lines[start:social_line_count] {
  prefix:=ladder_text(line.from[:]);to:=ladder_text(line.to[:])
  if line.guest {prefix=fmt.tprintf("[demo] %s",prefix)}
  if line.test {prefix=fmt.tprintf("[test] %s",prefix)}
  if to!="" {prefix=fmt.tprintf("[whisper] %s -> %s",prefix,to)}
  label(social_trim(fmt.tprintf("%s: %s",prefix,ladder_text(line.text[:])),78),264,166+f32(i)*26,0,ivory)
 }
 box({246,597,626,43},{8,14,22});border({246,597,626,43},gold)
 label(social_trim(fmt.tprintf("Message %s: %s_",channel_title,string(social_input[:social_input_len])),78),260,608,0,ivory)
 box({246,650,105,36},{32,40,49});border({246,650,105,36},gold);label("Send",298,658,0,ivory,true)
 box({363,650,125,36},{32,40,49});border({363,650,125,36},gold);label("# general",425,658,0,ivory,true)
 box({500,650,160,36},{32,40,49});border({500,650,160,36},gold);label("My Profile",580,658,0,ivory,true)
 box({742,650,130,36},{32,40,49});border({742,650,130,36},gold);label("Back",807,658,0,ivory,true)
 labels:=[4]string{"In Room","Friends","Requests","Ignored"}
 for name,i in labels {rect:=sdl.FRect{890+f32(i)*86,122,80,34};box(rect,{67,58,40} if social_tab==i else {32,40,49});border(rect,{83,88,92});label(name,rect.x+40,130,0,ivory,true)}
 box({890,166,334,318},{15,23,33});border({890,166,334,318},{63,67,68})
 count:=social_player_count if social_tab==0 else social_list_counts[social_tab-1]
 social_page=clamp(social_page,0,max(0,(count-1)/10))
 for i in 0..<min(10,max(0,count-social_page*10)) {
  index:=social_page*10+i
  name:=ladder_text(social_players[index].name[:]) if social_tab==0 else ladder_text(social_lists[social_tab-1][index][:])
  if social_selected==index {box({897,172+f32(i)*27,320,25},{55,53,45})}
  badge:=" [MOD]" if social_tab==0 && social_players[index].moderator else " [test]" if social_tab==0 && social_players[index].test else " [demo]" if social_tab==0 && social_players[index].guest else ""
  label(fmt.tprintf("%s%s",name,badge),909,175+f32(i)*27,0,ivory)
 }
 if count==0 {label("No players",912,178,0,muted)}
 if social_tab==0 && social_player_total>social_player_count {label(fmt.tprintf("Showing first %d of %d",social_player_count,social_player_total),904,630,0,muted)}
 box({897,452,88,25},{32,40,49});label("Previous",941,455,0,ivory,true)
 label(fmt.tprintf("%d / %d",social_page+1,max(1,(count+9)/10)),1057,455,0,muted,true)
 box({1128,452,88,25},{32,40,49});label("Next",1172,455,0,ivory,true)
 box({890,493,160,36},{32,40,49});border({890,493,160,36},gold);label("View Profile",970,501,0,ivory,true)
 box({1064,493,160,36},{32,40,49});border({1064,493,160,36},gold);label("Whisper",1144,501,0,ivory,true)
 box({890,537,160,36},{32,40,49});border({890,537,160,36},gold);label("Accept" if social_tab==2 else "Add Friend",970,545,0,ivory,true)
 box({1064,537,160,36},{32,40,49});border({1064,537,160,36},gold);label("Unignore" if social_tab==3 else "Ignore",1144,545,0,ivory,true)
 box({890,581,334,36},{32,40,49});border({890,581,334,36},gold);label("Remove Friend / Request",1057,589,0,ivory,true)
 if status!="" {label(social_trim(status,105),48,708,0,{228,173,129})}
 if social_profile_open {social_draw_profile()}
 if social_context_open {social_draw_context_menu()}
 if social_reports_open {social_draw_reports()}
 if present {_=sdl.RenderPresent(renderer)}
}

social_draw_context_menu :: proc() {
	w:f32=190;y:=social_context_y;height:=f32(30+social_context_count()*25+6)
	if y+height>780 {y=780-height};if y<20 {y=20}
	x:=social_context_x;if x+w>1260 {x=1260-w};if x<20 {x=20}
	box({x,y,w,height},{11,17,25});border({x,y,w,height},gold)
	label(ladder_text(social_target[:]),x+10,y+6,0,gold)
	labels:=[8]string{"View Profile","Whisper","Accept Request" if social_context_tab==2 else "Add Friend","Unignore Player" if social_context_tab==3 else "Ignore Player","Report Player","Timeout 10 Minutes","Suspend Chat 24 Hours","Delete Message"}
	for i in 0..<social_context_count() {
		name:=labels[i]
		r:=sdl.FRect{x+6,y+30+f32(i)*25,w-12,23};box(r,{35,44,54});label(name,r.x+8,r.y+3,0,ivory)
	}
}
social_context_count :: proc() -> int {if !social_is_moderator {return 5};return 7 if social_context_sequence==0 else 8}

social_draw_reports :: proc() {
	box({220,115,840,575},{11,17,25});border({220,115,840,575},gold)
	label(fmt.tprintf("MODERATION REPORTS (%d)",social_report_count),250,135,1,ivory)
	for i in 0..<min(6,social_report_count) {
		r:=&social_reports[i];y:=f32(180+i*66);box({245,y,790,60},{20,29,39});border({245,y,790,60},{63,67,68})
		label(fmt.tprintf("%s reported %s",ladder_text(r.reporter[:]),ladder_text(r.target_name[:])),258,y+4,0,gold)
		label(social_trim(ladder_text(r.message[:]),80),258,y+26,0,ivory)
		box({900,y+8,60,38},{67,58,40});label("Timeout",930,y+18,0,ivory,true)
		box({970,y+8,56,38},{32,40,49});label("Dismiss",998,y+18,0,ivory,true)
	}
	if social_report_count==0 {label("No open reports.",640,220,0,muted,true)}
	box({900,617,120,36},{32,40,49});border({900,617,120,36},gold);label("Close",960,625,0,ivory,true)
}

social_right_click :: proc(x,y:f32) {
	if social_profile_open {social_context_open=false;return}
	if x>=264 && x<490 && y>=166 && y<556 {
		row:=int((y-166)/26);start:=max(0,social_line_count-15);index:=start+row
		if row>=0 && row<15 && index<social_line_count {name:=ladder_text(social_lines[index].from[:]);if name!="" {ladder_copy(social_target[:],name);social_context_open=true;social_context_x=x;social_context_y=y;social_context_tab=0;social_context_sequence=social_lines[index].sequence;return}}
	}
	if y<172 || y>=442 || x<897 || x>=1217 {social_context_open=false;return}
	count:=social_player_count if social_tab==0 else social_list_counts[social_tab-1]
	row:=int((y-172)/27);if row<0 || row>=10 || social_page*10+row>=count {social_context_open=false;return}
	index:=social_page*10+row
	name:=ladder_text(social_players[index].name[:]) if social_tab==0 else ladder_text(social_lists[social_tab-1][index][:])
	if name=="" {social_context_open=false;return}
	ladder_copy(social_target[:],name);social_selected=index;social_context_open=true;social_context_x=x;social_context_y=y;social_context_tab=social_tab;social_context_sequence=0
}

social_draw_profile :: proc() {
 box({180,105,920,590},{13,21,30});border({180,105,920,590},gold)
 label(fmt.tprintf("%s%s  |  %s",ladder_text(social_profile_name[:])," [test]" if social_profile_test else " [local]" if social_profile_local else " [demo]" if social_profile_guest else "","In room" if social_profile_online else "Away"),215,132,2,ivory)
	best_rank: Social_Record
	for &record in social_records[:social_record_count] {
		league := ladder_text(record.league[:])
		if league != "" && league != "Placement" && (best_rank.league[0] == 0 || record.mmr > best_rank.mmr) { best_rank = record }
	}
	if best_rank.league[0] != 0 {
		league := ladder_text(best_rank.league[:])
		social_rank_badge(league,1052,112,42)
		label(fmt.tprintf("Best Rank: %s",social_tier_name(league,best_rank.tier)),850,139,0,gold)
	}
 label("BIO",215,186,0,gold)
 bio:=ladder_text(social_profile_bio[:]);first:=social_trim(bio,92)
 label(first,215,211,0,ivory)
 if len(first)<len(bio) {label(social_trim(bio[len(first):],92),215,232,0,ivory)}
 box({215,252,125,32},{67,58,40} if !social_profile_history && !social_profile_tournaments && !social_profile_maps else {32,40,49});border({215,252,125,32},gold);label("Records",277,259,0,ivory,true)
 box({345,252,195,32},{67,58,40} if social_profile_history else {32,40,49});border({345,252,195,32},gold);label(fmt.tprintf("Match History (%d)",social_match_count),442,259,0,ivory,true)
 box({545,252,190,32},{67,58,40} if social_profile_tournaments else {32,40,49});border({545,252,190,32},gold);label(fmt.tprintf("Tournaments (%d)",social_tournament_count),640,259,0,ivory,true)
 box({740,252,170,32},{67,58,40} if social_profile_maps else {32,40,49});border({740,252,170,32},gold);label("Map Rankings",825,259,0,ivory,true)
 if social_profile_guest && !social_profile_local {label("Demo sessions do not have ranked records.",215,290,0,muted)}
	if !social_profile_history && !social_profile_tournaments && !social_profile_maps {
		for game in 0..<2 {
			x:=f32(215+game*430);label("WARCRAFT I" if game==0 else "WARCRAFT II",x,293,0,gold)
			box({x,315,405,26},{35,43,51});label("MODE",x+8,319,0,muted);label("MMR",x+100,319,0,muted);label("W / L / D",x+180,319,0,muted);label("LEAGUE",x+290,319,0,muted)
			row:=0
			for &r in social_records[:social_record_count] {
				if (game==0 && ladder_text(r.game[:])!="warcraft1") || (game==1 && ladder_text(r.game[:])!="warcraft2") {continue}
				y:=f32(343+row*32);box({x,y,405,29},{17,25,34} if row%2==0 else {21,29,37});label(ladder_text(r.mode[:]),x+8,y+5,0,ivory);label(fmt.tprintf("%d",r.mmr),x+100,y+5,0,ivory);label(fmt.tprintf("%d/%d/%d",r.wins,r.losses,r.draws),x+180,y+5,0,ivory);league:=ladder_text(r.league[:]);social_rank_badge(league,x+262,y+2,25);label(social_trim(social_tier_name(league,r.tier),14),x+290,y+5,0,ivory);row+=1
			}
		}
		label("Records are shown separately for each game and ranked mode.",215,535,0,muted)
 } else if social_profile_maps {
  label("GAME / MAP",215,293,0,muted);label("MODE",595,293,0,muted);label("MMR",678,293,0,muted);label("W / L / D",755,293,0,muted);label("LEAGUE",905,293,0,muted)
  social_map_page=clamp(social_map_page,0,max(0,(len(social_map_records)-1)/10))
  for row in 0..<min(10,max(0,len(social_map_records)-social_map_page*10)) {
   r:=&social_map_records[social_map_page*10+row];y:=316+f32(row*27);box({210,y,855,25},{17,25,34} if row%2==0 else {21,29,37})
   label(fmt.tprintf("W%d: %s",1 if r.game=="warcraft1" else 2,social_trim(r.name,35)),215,y+3,0,ivory);label(r.mode,595,y+3,0,ivory);label(fmt.tprintf("%d",r.mmr),678,y+3,0,ivory);label(fmt.tprintf("%d/%d/%d",r.wins,r.losses,r.draws),755,y+3,0,ivory);social_rank_badge(r.league,874,y+1,22);label(social_tier_name(r.league,r.tier),905,y+3,0,ivory)
  }
  if len(social_map_records)==0 {label("No ranked map results yet.",640,370,0,muted,true)}
  box({215,593,100,28},{32,40,49});label("Previous",265,599,0,ivory,true);box({965,593,100,28},{32,40,49});label("Next",1015,599,0,ivory,true)
  label(fmt.tprintf("Page %d / %d",social_map_page+1,max(1,(len(social_map_records)+9)/10)),640,599,0,muted,true)
	} else if social_profile_history {
		label("DATE",215,293,0,muted);label("GAME / MODE",335,293,0,muted);label("LEAGUE",475,293,0,muted);label("RESULT",580,293,0,muted);label("OPPONENTS",670,293,0,muted);label("MMR",900,293,0,muted)
		for n in 0..<min(10,max(0,social_match_count-social_match_page*10)) {
			i:=social_match_page*10+n;m:=&social_matches[i];y:=f32(316+n*27);box({210,y,855,25},{17,25,34} if n%2==0 else {21,29,37})
			game,mode:=ladder_text(m.game[:]),ladder_text(m.mode[:]);rank_record:=social_match_record(game,mode)
            if ladder_text(m.map_id[:])!="" {for &record in social_map_records {if record.id==ladder_text(m.map_id[:]) && record.game==game && record.mode==mode {ladder_copy(rank_record.league[:],record.league);rank_record.tier=record.tier;break}}}
            league:=ladder_text(rank_record.league[:])
			label(social_trim(ladder_text(m.date[:]),10),215,y+3,0,ivory);label(fmt.tprintf("%s %s", "Warcraft I" if game=="warcraft1" else "Warcraft II",mode),335,y+3,0,ivory);social_rank_badge(league,475,y+1,22);label(social_tier_name(league,rank_record.tier),501,y+3,0,ivory);label(ladder_text(m.result[:]),580,y+3,0,gold if ladder_text(m.result[:])=="Win" else ivory);label(social_trim(ladder_text(m.opponents[:]),32),670,y+3,0,ivory);label(fmt.tprintf("%+d",m.map_mmr_change if ladder_text(m.map_id[:])!="" else m.mmr_change),900,y+3,0,ivory)
            mx,my:f32;_=sdl.GetMouseState(&mx,&my);_=sdl.RenderCoordinatesFromWindow(renderer,mx,my,&mx,&my)
            if ladder_text(m.map_id[:])!="" && contains({210,y,855,25},mx,my) {box({215,614,850,24},{8,14,22});label(fmt.tprintf("%s | Map MMR %+d | Overall %+d",social_trim(ladder_text(m.map_name[:]),60),m.map_mmr_change,m.mmr_change),220,617,0,gold)}
			if m.replay_available || social_local_replay_path(ladder_text(m.id[:]))!="" {box({985,y+1,72,22},{67,58,40});label("Replay",1021,y+3,0,ivory,true)}
		}
		if social_match_count==0 {label("No ranked match history yet.",215,335,0,muted)}
		box({215,588,88,25},{32,40,49});label("Previous",259,591,0,ivory,true);label(fmt.tprintf("%d / %d",social_match_page+1,max(1,(social_match_count+9)/10)),640,591,0,muted,true);box({980,588,88,25},{32,40,49});label("Next",1024,591,0,ivory,true)
	} else {
		label(fmt.tprintf("Tournament history: %d events",social_tournament_count),215,291,0,gold)
		for row in 0..<min(7,max(0,social_tournament_count-social_tournament_page*7)) {
			i:=social_tournament_page*7+row;e:=&social_tournaments[i];y:=f32(318+row*38)
			box({210,y,330,34},{59,51,39} if i==social_tournament_selected else {17,25,34});border({210,y,330,34},{83,88,92})
			label(social_trim(ladder_text(e.name[:]),24),220,y+3,0,ivory);label(fmt.tprintf("%s  |  %d-%d  |  %s",ladder_text(e.mode[:]),e.wins,e.losses,social_trim(ladder_text(e.result[:]),13)),220,y+19,0,muted);social_tournament_medal(e.placement,508,y+5,25)
		}
		if social_tournament_count>7 {box({215,588,82,25},{32,40,49});label("Previous",256,591,0,ivory,true);label(fmt.tprintf("%d / %d",social_tournament_page+1,(social_tournament_count+6)/7),374,591,0,muted,true);box({458,588,82,25},{32,40,49});label("Next",499,591,0,ivory,true)}
		box({555,294,510,318},{13,21,30});border({555,294,510,318},{63,67,68})
		if social_tournament_detail_open {
			t:=&social_tournament_detail
			label(social_trim(ladder_text(t.name[:]),42),572,306,1,ivory)
			if social_tournament_selected>=0 && social_tournament_selected<social_tournament_count {social_tournament_medal(social_tournaments[social_tournament_selected].placement,1018,300,38)}
			label(fmt.tprintf("%s  |  %s  |  %s  |  %s",ladder_text(t.mode[:]),"Round robin" if ladder_text(t.format[:])=="round_robin" else "Single elimination",ladder_text(t.status[:]),"Warcraft I" if ladder_text(t.game_id[:])=="warcraft1" else "Warcraft II"),572,330,0,gold)
			if social_tournament_selected>=0 && social_tournament_selected<social_tournament_count {event:=&social_tournaments[social_tournament_selected];label(fmt.tprintf("Your team: %s  |  Seed %d  |  %s  |  Record %d-%d",ladder_text(event.team_name[:]),event.seed,ladder_text(event.result[:]),event.wins,event.losses),572,346,0,muted)}
			for row in 0..<min(8,max(0,t.match_count-social_tournament_match_page*8)) {
				i:=social_tournament_match_page*8+row;m:=&t.matches[i];y:=f32(378+row*25);box({570,y,480,23},{20,29,38} if row%2==0 else {16,24,33})
				winner:="";if ladder_text(m.winner[:])!="" {winner=fmt.tprintf("  [%s]",social_tournament_team_name(t,ladder_text(m.winner[:])))}
				label(social_trim(fmt.tprintf("R%d  %s vs %s%s",m.round,social_tournament_team_name(t,ladder_text(m.players[0][:])),social_tournament_team_name(t,ladder_text(m.players[1][:])),winner),72),578,y+2,0,ivory)
			}
			if t.match_count==0 {label("Bracket has not started yet.",572,388,0,muted)}
			if t.match_count>8 {box({570,590,76,20},{32,40,49});label("Prev",608,590,0,ivory,true);label(fmt.tprintf("%d / %d",social_tournament_match_page+1,(t.match_count+7)/8),803,590,0,muted,true);box({974,590,76,20},{32,40,49});label("Next",1012,590,0,ivory,true)}
		} else {label("Select an event to view its bracket.",810,430,0,muted,true)}
 }
 if social_bio_edit {box({215,583,850,38},{8,14,22});border({215,583,850,38},gold);label(social_trim(fmt.tprintf("%s_",string(social_input[:social_input_len])),100),225,592,0,ivory)}
 box({215,639,180,36},{32,40,49});border({215,639,180,36},gold);label("Close",305,647,0,ivory,true)
 if ladder_text(social_profile_name[:])==account_name {box({855,639,210,36},{32,40,49});border({855,639,210,36},gold);label("Save Bio" if social_bio_edit else "Edit Bio",960,647,0,ivory,true)}
}

social_click :: proc(x,y: f32,window: ^sdl.Window) {
 if social_message_pending {if contains({742,650,130,36},x,y) {social_close_room(window)};return}
 if social_context_open {
		cx:=social_context_x;if cx+190>1260 {cx=1070};cy:=social_context_y;height:=f32(30+social_context_count()*25+6);if cy+height>780 {cy=780-height};if cy<20 {cy=20}
		if contains({cx,cy,190,height},x,y) {
			if y<cy+30 {social_context_open=false;return}
			action:=int((y-cy-30)/25)
			social_context_open=false
			if action<0 || action>=social_context_count() {return}
			target:=ladder_text(social_target[:]);if target=="" {return}
			switch action {
			case 0: social_request("social_profile",target)
			case 1: social_select_channel(3,target)
			case 2: social_request("social_relation",target,action="accept" if social_context_tab==2 else "friend")
			case 3: social_request("social_relation",target,action="unignore" if social_context_tab==3 else "ignore")
			case 4: social_request("social_moderate",target,action="report",sequence=social_context_sequence)
			case 5: social_request("social_moderate",target,action="timeout")
			case 6: social_request("social_moderate",target,action="ban")
			case 7: social_request("social_moderate",target,action="delete",sequence=social_context_sequence)
			}
			return
		}
		social_context_open=false
	}
 if social_profile_open {
  if contains({215,639,180,36},x,y) {social_profile_open=false;social_bio_edit=false;social_input={};social_input_len=0;return}
  if contains({215,252,125,32},x,y) {social_profile_maps=false;social_profile_history=false;social_profile_tournaments=false;return}
  if contains({345,252,195,32},x,y) {social_profile_maps=false;social_profile_history=true;social_profile_tournaments=false;social_match_page=0;return}
  if contains({545,252,190,32},x,y) {social_profile_maps=false;social_profile_history=false;social_profile_tournaments=true;social_tournament_page=0;social_tournament_match_page=0;return}
  if contains({740,252,170,32},x,y) {social_profile_maps=true;social_profile_history=false;social_profile_tournaments=false;social_map_page=0;return}
  if social_profile_maps {if contains({215,593,100,28},x,y) {social_map_page=max(0,social_map_page-1);return};if contains({965,593,100,28},x,y) {social_map_page=min(max(0,(len(social_map_records)-1)/10),social_map_page+1);return}}
  if social_profile_history {
   if contains({215,588,88,25},x,y) {social_match_page=max(0,social_match_page-1);return}
   if contains({980,588,88,25},x,y) {social_match_page=min(max(0,(social_match_count-1)/10),social_match_page+1);return}
   index:=social_history_replay_index(x,y)
   if index>=0 && !account_busy {
    m:=&social_matches[index];path:=social_local_replay_path(ladder_text(m.id[:]))
    if path!="" {social_launch_replay(window,path,ladder_text(m.game[:]))} else {status="Downloading replay...";social_request("social_replay_download",ladder_text(m.id[:]))}
    return
   }
  } else if social_profile_tournaments {
	if social_tournament_count>7 && contains({215,588,82,25},x,y) {social_tournament_page=max(0,social_tournament_page-1);return}
	if social_tournament_count>7 && contains({458,588,82,25},x,y) {social_tournament_page=min((social_tournament_count-1)/7,social_tournament_page+1);return}
	if social_tournament_detail_open && social_tournament_detail.match_count>8 && contains({570,590,76,20},x,y) {social_tournament_match_page=max(0,social_tournament_match_page-1);return}
	if social_tournament_detail_open && social_tournament_detail.match_count>8 && contains({974,590,76,20},x,y) {social_tournament_match_page=min((social_tournament_detail.match_count-1)/8,social_tournament_match_page+1);return}
	for row in 0..<min(7,max(0,social_tournament_count-social_tournament_page*7)) {i:=social_tournament_page*7+row;y:=318+f32(row*38);if contains({210,y,330,34},x,y) {social_tournament_selected=i;social_tournament_detail_open=false;social_tournament_match_page=0;social_request("social_tournament_detail",tournament_id=ladder_text(social_tournaments[i].id[:]));return}}
  }
  if contains({855,639,210,36},x,y) && ladder_text(social_profile_name[:])==account_name {
   if social_bio_edit {social_request("social_bio",text=string(social_input[:social_input_len]))} else {social_bio_edit=true;social_input={};social_input_len=copy(social_input[:],transmute([]u8)ladder_text(social_profile_bio[:]));_=sdl.StartTextInput(window)};return
  };return
 }
 if social_reports_open {
		if contains({900,617,120,36},x,y) {social_reports_open=false;return}
		for i in 0..<min(6,social_report_count) {ry:=180+f32(i*66);if contains({900,ry+8,60,38},x,y) {social_request("social_moderate",ladder_text(social_reports[i].target_name[:]),action="timeout");return};if contains({970,ry+8,56,38},x,y) {social_request("social_moderate",action="resolve",report_id=ladder_text(social_reports[i].id[:]));social_reports_open=false;return}}
		return
	}
 if contains({730,129,126,28},x,y) && social_is_moderator {social_request("social_reports");return}
 for i in 0..<3 {if contains({52,164+f32(i)*34,174,30},x,y) {social_select_channel(i);return}}
 for i in 0..<min(10,social_dm_count) {if contains({52,302+f32(i)*27,174,24},x,y) {social_select_channel(3,ladder_text(social_dms[i][:]));return}}
 for i in 0..<4 {if contains({890+f32(i)*86,122,80,34},x,y) {social_tab=i;social_selected=-1;social_page=0;social_target={};return}}
 count:=social_player_count if social_tab==0 else social_list_counts[social_tab-1]
 if contains({897,452,88,25},x,y) {social_page=max(0,social_page-1);social_selected=-1;social_target={};return}
 if contains({1128,452,88,25},x,y) {social_page=min(max(0,(count-1)/10),social_page+1);social_selected=-1;social_target={};return}
 for i in 0..<min(10,max(0,count-social_page*10)) {if contains({897,172+f32(i)*27,320,25},x,y) {index:=social_page*10+i;social_selected=index;name:=ladder_text(social_players[index].name[:]) if social_tab==0 else ladder_text(social_lists[social_tab-1][index][:]);ladder_copy(social_target[:],name);return}}
 target:=ladder_text(social_target[:])
 if contains({246,650,105,36},x,y) && social_input_len>0 {social_request("social_message",target=ladder_text(social_whisper[:]),text=string(social_input[:social_input_len]));return}
 if contains({363,650,125,36},x,y) {social_select_channel(0);return}
 if contains({500,650,160,36},x,y) {social_request("social_profile",account_name);return}
 if contains({742,650,130,36},x,y) {social_close_room(window);return}
 if target=="" {return}
 if contains({890,493,160,36},x,y) {social_request("social_profile",target);return}
 if contains({1064,493,160,36},x,y) {social_select_channel(3,target);return}
 if contains({890,537,160,36},x,y) {social_request("social_relation",target,action="accept" if social_tab==2 else "friend");return}
 if contains({1064,537,160,36},x,y) {social_request("social_relation",target,action="unignore" if social_tab==3 else "ignore");return}
 if contains({890,581,334,36},x,y) {social_request("social_relation",target,action="remove");return}
}
social_text :: proc(value: string) {
 if social_profile_open && !social_bio_edit {return}
 if social_message_pending && !social_bio_edit {return}
 limit:=184 if social_bio_edit else 256
 bytes:=transmute([]u8)value
 if social_input_len+len(bytes)>limit {return}
 for b in bytes {social_input[social_input_len]=b;social_input_len+=1}
}
social_key :: proc(key: sdl.Scancode,window: ^sdl.Window) {
	if key==.ESCAPE && social_context_open {social_context_open=false;return}
 if key==.ESCAPE {if social_profile_open {social_profile_open=false;social_bio_edit=false;social_input={};social_input_len=0} else {social_close_room(window)};return}
 if key==.BACKSPACE && social_input_len>0 && (!social_message_pending || social_bio_edit) {social_input_len-=1;for social_input_len>0 && social_input[social_input_len]&0xc0==0x80 {social_input_len-=1};return}
 if key==.RETURN || key==.KP_ENTER {if social_bio_edit {social_request("social_bio",text=string(social_input[:social_input_len]))} else if !social_profile_open && social_input_len>0 {social_request("social_message",target=ladder_text(social_whisper[:]),text=string(social_input[:social_input_len]))}}
}

// Hit testing always uses the actual mouse position, independent of row layout.
social_history_replay_index :: proc(x,y: f32) -> int {
 for n in 0..<min(10,max(0,social_match_count-social_match_page*10)) {
  i:=social_match_page*10+n;row_y:=316+f32(n*27)
  if contains({985,row_y+1,72,22},x,y) && (social_matches[i].replay_available || social_local_replay_path(ladder_text(social_matches[i].id[:]))!="") {return i}
 }
 return -1
}
social_local_replay_path :: proc(id: string) -> string {
 for &replay in social_replays[:social_replay_count] {if ladder_text(replay.match_id[:])==id {return ladder_text(replay.path[:])}}
 return ""
}
social_launch_replay :: proc(window: ^sdl.Window,path,game: string) {
 if path=="" || (game!="warcraft1" && game!="warcraft2") {status="Replay is unavailable.";return}
 arena_player.Replay_Path=strings.clone(path);arena_player.Replay_Game=strings.clone(game)
 selected=0 if game=="warcraft1" else 1;social_open=false;social_profile_open=false;social_request("social_leave");launch(window)
}
