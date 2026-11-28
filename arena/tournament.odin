package main

import "core:fmt"
import "core:encoding/json"
import "core:strings"
import "core:sync"
import sdl "vendor:sdl3"

Tournament_Member_Reply :: struct {name: string,checked_in: bool}
Tournament_Entrant_Reply :: struct {id,name,captain,league: string,seed,mmr,tier,capacity: int,checked_in: bool,players: []Tournament_Member_Reply}
Tournament_Match_Reply :: struct {id,status,winner,moderated_by,moderation_reason: string,round,slot,report_count: int,players: [2]string,moderated: bool}
Tournament_Reply :: struct {id,name,game_id,mode,format,status,organizer,organizer_name,created_at: string,can_manage: bool,entrants: []Tournament_Entrant_Reply,matches: []Tournament_Match_Reply}
Tournament_Member_View :: struct {name: [25]u8,checked_in: bool}
Tournament_Entrant_View :: struct {id: [96]u8,name: [49]u8,captain: [25]u8,league: [32]u8,seed,mmr,tier,capacity,member_count: int,checked_in: bool,members: [4]Tournament_Member_View}
Tournament_Match_View :: struct {id,status,winner: [96]u8,moderated_by: [25]u8,moderation_reason: [241]u8,round,slot,report_count: int,players: [2][96]u8,moderated: bool}
Tournament_View :: struct {
	id: [96]u8,name: [49]u8,game_id,mode,format,status,organizer: [32]u8,
	can_manage: bool,
	entrants: [64]Tournament_Entrant_View,entrant_count: int,
	matches: [2016]Tournament_Match_View,match_count: int,
}

tournament_open: bool
tournament_items: [32]Tournament_View
tournament_count,tournament_selected,tournament_event_page,tournament_match_selected,tournament_match_page: int
tournament_game,tournament_format,tournament_mode,tournament_team_selected,tournament_team_page,tournament_member_selected: int
TOURNAMENT_MODES: [4]string = {"1v1","2v2","3v3","4v4"}
tournament_name: [49]u8
tournament_name_len: int
tournament_editing_name: bool
tournament_reason: [241]u8
tournament_reason_len: int
tournament_editing_reason: bool
tournament_next_poll: u64
tournament_dropdown,tournament_dropdown_row: int // 0 closed; 1 game, 2 mode, 3 format, 4 roster
tournament_focus: int // creation: 0 name, 1 game, 2 mode, 3 format, 4 create
TOURNAMENT_EVENT_ROWS :: 6
TOURNAMENT_TEAM_ROWS :: 5
TOURNAMENT_MATCH_ROWS :: 7
TOURNAMENT_BACK :: sdl.FRect{40,736,170,40}
TOURNAMENT_CLOSE :: sdl.FRect{1194,36,38,34}
TOURNAMENT_REFRESH :: sdl.FRect{1046,36,134,34}
TOURNAMENT_NAME :: sdl.FRect{58,582,276,40}
TOURNAMENT_GAME :: sdl.FRect{350,582,170,40}
TOURNAMENT_MODE :: sdl.FRect{536,582,112,40}
TOURNAMENT_FORMAT :: sdl.FRect{664,582,210,40}
TOURNAMENT_CREATE :: sdl.FRect{890,582,146,40}
TOURNAMENT_JOIN :: sdl.FRect{1052,582,168,40}
TOURNAMENT_MEMBER :: sdl.FRect{454,218,112,28}
TOURNAMENT_START :: sdl.FRect{1082,184,138,30}
TOURNAMENT_REASON :: sdl.FRect{58,690,914,24}
TOURNAMENT_WIN_A :: sdl.FRect{988,674,108,40}
TOURNAMENT_WIN_B :: sdl.FRect{1112,674,108,40}

tournament_view_copy :: proc(dest: ^Tournament_View, source: Tournament_Reply) {
	dest^={}
	ladder_copy(dest.id[:],source.id);ladder_copy(dest.name[:],source.name);ladder_copy(dest.game_id[:],source.game_id);ladder_copy(dest.mode[:],source.mode)
	ladder_copy(dest.format[:],source.format);ladder_copy(dest.status[:],source.status);ladder_copy(dest.organizer[:],source.organizer_name);dest.can_manage=source.can_manage
	dest.entrant_count=min(len(dest.entrants),len(source.entrants))
	for entrant,n in source.entrants[:dest.entrant_count] {entry:=&dest.entrants[n];ladder_copy(entry.id[:],entrant.id);ladder_copy(entry.name[:],entrant.name);ladder_copy(entry.captain[:],entrant.captain);ladder_copy(entry.league[:],entrant.league);entry.seed=entrant.seed;entry.mmr=entrant.mmr;entry.tier=entrant.tier;entry.capacity=entrant.capacity;entry.checked_in=entrant.checked_in;entry.member_count=min(len(entry.members),len(entrant.players));for player,p in entrant.players[:entry.member_count] {ladder_copy(entry.members[p].name[:],player.name);entry.members[p].checked_in=player.checked_in}}
	dest.match_count=min(len(dest.matches),len(source.matches))
	for match,n in source.matches[:dest.match_count] {item:=&dest.matches[n];ladder_copy(item.id[:],match.id);ladder_copy(item.status[:],match.status);ladder_copy(item.winner[:],match.winner);ladder_copy(item.moderated_by[:],match.moderated_by);ladder_copy(item.moderation_reason[:],match.moderation_reason);item.moderated=match.moderated;item.round=match.round;item.slot=match.slot;item.report_count=match.report_count;for side in 0..<2 {ladder_copy(item.players[side][:],match.players[side])}}
}

tournament_request :: proc(op: string,id: string="",match_id: string="",winner: string="",team_id:string="",member_name:string="",reason:string="") {
	if account_busy { status="Wait for the current account request to finish."; return }
	if !account_start() { return }
	request := struct {op,auth,name,game_id,mode,tournament_id,tournament_format,match_id,winner,team_id,tournament_reason: string}{
		op,account_auth,member_name if member_name!="" else string(tournament_name[:tournament_name_len]),
		"warcraft1" if tournament_game==0 else "warcraft2",TOURNAMENT_MODES[tournament_mode],id,"round_robin" if tournament_format==1 else "single_elimination",match_id,winner,team_id,reason,
	}
	bytes,err:=json.marshal(request)
	if err!=nil {status="Could not encode tournament request.";return}
	account_busy=true
	tournament_next_poll=sdl.GetTicks()+4000
	sync.lock(&account_mutex);account_pending=bytes;sync.unlock(&account_mutex)
}

tournament_accept :: proc(reply: Account_Reply) {
	// Polling can reorder events and rosters. Keep selection attached to IDs.
	previous_event,previous_team,previous_match: string
	if tournament_selected>=0 && tournament_selected<tournament_count {
		previous:=&tournament_items[tournament_selected]
		previous_event=strings.clone(ladder_text(previous.id[:]),context.temp_allocator)
		if tournament_team_selected>=0 && tournament_team_selected<previous.entrant_count {previous_team=strings.clone(ladder_text(previous.entrants[tournament_team_selected].id[:]),context.temp_allocator)}
		if tournament_match_selected>=0 && tournament_match_selected<previous.match_count {previous_match=strings.clone(ladder_text(previous.matches[tournament_match_selected].id[:]),context.temp_allocator)}
	}
	tournament_count=min(len(tournament_items),len(reply.tournaments));tournament_items={}
	for source,i in reply.tournaments[:tournament_count] {
		dest:=&tournament_items[i]
		tournament_view_copy(dest,source)
	}
	if reply.op=="tournament_create" {tournament_selected=0;tournament_team_selected=-1;tournament_team_page=0;tournament_reason={};tournament_reason_len=0;tournament_dropdown=0}
	else if previous_event!="" {
		for &event,i in tournament_items[:tournament_count] {if ladder_text(event.id[:])==previous_event {
			tournament_selected=i;tournament_team_selected=-1;tournament_match_selected=0
			for &team,j in event.entrants[:event.entrant_count] {if ladder_text(team.id[:])==previous_team {tournament_team_selected=j;break}}
			for &match,j in event.matches[:event.match_count] {if ladder_text(match.id[:])==previous_match {tournament_match_selected=j;break}}
			break
		}}
	}
	tournament_selected=clamp(tournament_selected,0,max(0,tournament_count-1))
	tournament_event_page=tournament_selected/TOURNAMENT_EVENT_ROWS
	tournament_match_selected=clamp(tournament_match_selected,0,max(0,tournament_selected_match_count()-1))
	tournament_match_page=tournament_match_selected/TOURNAMENT_MATCH_ROWS
	tournament_team_selected=clamp(tournament_team_selected,-1,max(-1,tournament_selected_team_count()-1))
	tournament_team_page=max(0,tournament_team_selected)/TOURNAMENT_TEAM_ROWS
	if tournament_count==0 || previous_event!="" && ladder_text(tournament_items[tournament_selected].id[:])!=previous_event {
		tournament_team_selected=-1;tournament_team_page=0;tournament_match_selected=0;tournament_match_page=0;tournament_dropdown=0;tournament_reason={};tournament_reason_len=0;tournament_editing_reason=false
	} else if previous_match!="" && (tournament_selected_match_count()==0 || ladder_text(tournament_items[tournament_selected].matches[tournament_match_selected].id[:])!=previous_match) {
		tournament_reason={};tournament_reason_len=0;tournament_editing_reason=false
	}
	if tournament_dropdown==4 && tournament_dropdown_count(4)==0 {tournament_dropdown=0}
	tournament_next_poll=sdl.GetTicks()+4000
	status=""
}

tournament_selected_match_count :: proc() -> int {
	if tournament_selected<0 || tournament_selected>=tournament_count {return 0}
	return tournament_items[tournament_selected].match_count
}
tournament_selected_team_count :: proc() -> int {if tournament_selected<0||tournament_selected>=tournament_count{return 0};return tournament_items[tournament_selected].entrant_count}
tournament_team_display :: proc(id: []u8) -> string {
	if ladder_text(id)=="" {return "TBD"};if tournament_selected>=0&&tournament_selected<tournament_count {t:=&tournament_items[tournament_selected];for &team in t.entrants[:t.entrant_count] {if ladder_text(team.id[:])==ladder_text(id) {return ladder_text(team.name[:])}}};return "TBD"
}
tournament_contains_player :: proc(t: ^Tournament_View,name: string) -> bool {
	for &team in t.entrants[:t.entrant_count] {for &member in team.members[:team.member_count] {if ladder_text(member.name[:])==name {return true}}}
	return false
}
tournament_player_checked_in :: proc(t: ^Tournament_View,name: string) -> bool {
	for &team in t.entrants[:t.entrant_count] {for &member in team.members[:team.member_count] {if ladder_text(member.name[:])==name {return member.checked_in}}}
	return false
}
tournament_player_is_captain :: proc(t: ^Tournament_View,name:string) -> bool {for &team in t.entrants[:t.entrant_count] {if ladder_text(team.captain[:])==name {return true}};return false}

tournament_open_screen :: proc(window: ^sdl.Window) {
	tournament_open=true;tournament_dropdown=0;tournament_focus=0;tournament_game=selected;tournament_count=0;tournament_selected=0;tournament_event_page=0;tournament_match_selected=0;tournament_match_page=0;tournament_editing_name=false;tournament_editing_reason=false;tournament_name_len=0;tournament_name={};tournament_reason_len=0;tournament_reason={};tournament_format=0
	tournament_mode=0;tournament_team_selected=-1;tournament_team_page=0;tournament_member_selected=0
	tournament_request("tournament_list")
	_=sdl.StopTextInput(window)
}
tournament_close_screen :: proc(window: ^sdl.Window) {
	tournament_open=false;tournament_dropdown=0;tournament_editing_name=false;tournament_editing_reason=false;_=sdl.StopTextInput(window);status=""
}
tournament_text :: proc(value: string) {
	if !tournament_open || (!tournament_editing_name && !tournament_editing_reason) || account_busy {return}
	if tournament_editing_reason {for c in transmute([]u8)value {if tournament_reason_len>=240 {break};if c>=32 && c<=126 {tournament_reason[tournament_reason_len]=c;tournament_reason_len+=1}};return}
	for c in transmute([]u8)value {if tournament_name_len>=48 {break};if c>=32 && c<=126 {tournament_name[tournament_name_len]=c;tournament_name_len+=1}}
}
tournament_dropdown_rect :: proc(which:int) -> sdl.FRect {
 switch which {case 1:return TOURNAMENT_GAME;case 2:return TOURNAMENT_MODE;case 3:return TOURNAMENT_FORMAT;case 4:return TOURNAMENT_MEMBER};return {}
}
tournament_dropdown_count :: proc(which:int) -> int {
 switch which {case 1:return 2;case 2:return len(TOURNAMENT_MODES);case 3:return 2
 case 4:if tournament_selected>=0 && tournament_selected<tournament_count {t:=&tournament_items[tournament_selected];if tournament_team_selected>=0 && tournament_team_selected<t.entrant_count {return t.entrants[tournament_team_selected].member_count}}
 };return 0
}
tournament_dropdown_value :: proc(which:int) -> int {
 switch which {case 1:return tournament_game;case 2:return tournament_mode;case 3:return tournament_format;case 4:return tournament_member_selected};return 0
}
tournament_dropdown_label :: proc(which,row:int) -> string {
 switch which {
 case 1:return "Warcraft I" if row==0 else "Warcraft II"
 case 2:if row>=0 && row<len(TOURNAMENT_MODES) {return TOURNAMENT_MODES[row]}
 case 3:return "Single Elimination" if row==0 else "Round Robin"
 case 4:if row>=0 && row<tournament_dropdown_count(4) {return ladder_text(tournament_items[tournament_selected].entrants[tournament_team_selected].members[row].name[:])}
 };return "Select player"
}
tournament_dropdown_menu :: proc(which:int) -> sdl.FRect {
 r:=tournament_dropdown_rect(which);height:=f32(tournament_dropdown_count(which)*34+8)
 return {r.x,r.y-height-3 if which!=4 else r.y+r.h+3,r.w,height}
}
tournament_dropdown_commit :: proc() {
 count:=tournament_dropdown_count(tournament_dropdown)
 if count>0 {row:=clamp(tournament_dropdown_row,0,count-1)
  switch tournament_dropdown {case 1:tournament_game=row;case 2:tournament_mode=row;case 3:tournament_format=row;case 4:tournament_member_selected=row}
 };tournament_dropdown=0
}
tournament_dropdown_open :: proc(which:int,window:^sdl.Window) {
 tournament_editing_name=false;tournament_editing_reason=false;_=sdl.StopTextInput(window)
 tournament_dropdown=which;tournament_dropdown_row=tournament_dropdown_value(which)
 if which<4 {tournament_focus=which}
}
tournament_motion :: proc(x,y:f32) {
 if tournament_dropdown==0 {return};menu:=tournament_dropdown_menu(tournament_dropdown)
 if contains({menu.x+4,menu.y+4,menu.w-8,menu.h-8},x,y) {tournament_dropdown_row=clamp(int((y-menu.y-4)/34),0,max(0,tournament_dropdown_count(tournament_dropdown)-1))}
}
tournament_key :: proc(key:sdl.Scancode,window:^sdl.Window) {
 if tournament_dropdown!=0 {
  count:=tournament_dropdown_count(tournament_dropdown)
  #partial switch key {
  case .ESCAPE:tournament_dropdown=0
  case .UP:tournament_dropdown_row=max(0,tournament_dropdown_row-1)
  case .DOWN:tournament_dropdown_row=min(max(0,count-1),tournament_dropdown_row+1)
  case .HOME:tournament_dropdown_row=0
  case .END:tournament_dropdown_row=max(0,count-1)
  case .RETURN,.KP_ENTER,.SPACE:tournament_dropdown_commit()
  case .TAB:tournament_dropdown=0;tournament_focus=(tournament_focus+1)%5;if tournament_focus==0 {tournament_editing_name=true;_=sdl.StartTextInput(window)}
  };return
 }
 if key==.ESCAPE {if tournament_editing_name || tournament_editing_reason {tournament_editing_name=false;tournament_editing_reason=false;_=sdl.StopTextInput(window)}else{tournament_close_screen(window)};return}
 if key==.TAB {
  tournament_editing_name=false;tournament_editing_reason=false;tournament_focus=(tournament_focus+1)%5
  if tournament_focus==0 {tournament_editing_name=true;_=sdl.StartTextInput(window)}else{_=sdl.StopTextInput(window)};return
 }
 if tournament_editing_name && key==.BACKSPACE && tournament_name_len>0 {tournament_name_len-=1;tournament_name[tournament_name_len]=0}
 if tournament_editing_reason && key==.BACKSPACE && tournament_reason_len>0 {tournament_reason_len-=1;tournament_reason[tournament_reason_len]=0}
 if (tournament_editing_name || tournament_editing_reason) && (key==.RETURN || key==.KP_ENTER) {tournament_editing_name=false;tournament_editing_reason=false;_=sdl.StopTextInput(window);return}
 if !tournament_editing_name && !tournament_editing_reason && (key==.RETURN || key==.KP_ENTER || key==.SPACE || key==.DOWN) {
  if tournament_focus>=1 && tournament_focus<=3 {tournament_dropdown_open(tournament_focus,window)}
  else if tournament_focus==0 {tournament_editing_name=true;_=sdl.StartTextInput(window)}
  else if tournament_focus==4 && key!=.DOWN {tournament_create()}
 }
}
tournament_create :: proc() {
 if len(strings.trim_space(string(tournament_name[:tournament_name_len])))<3 {status="Tournament names must be at least 3 characters.";return}
 tournament_request("tournament_create")
}
tournament_select_event :: proc(index:int) {
 tournament_selected=index;tournament_match_selected=0;tournament_match_page=0;tournament_team_selected=-1;tournament_team_page=0;tournament_member_selected=0;tournament_editing_reason=false;tournament_reason={};tournament_reason_len=0
}
tournament_can_manage :: proc(t:^Tournament_View) -> bool {return t.can_manage || ladder_text(t.organizer[:])==account_name || social_is_moderator}
tournament_result_allowed :: proc(t:^Tournament_View,m:^Tournament_Match_View) -> bool {
 state:=ladder_text(m.status[:]);return state=="awaiting_result" || state=="reported" || state=="disputed" || state=="completed" && tournament_can_manage(t)
}
tournament_draw_dropdown :: proc(which:int) {
 r:=tournament_dropdown_rect(which);value:=tournament_dropdown_label(which,tournament_dropdown_value(which))
 warcraft_frame(r,{40,35,46},tournament_dropdown==which || which<4 && tournament_focus==which)
 warcraft_fit(value,{r.x+10,r.y+3,r.w-39,r.h-6})
 x,y:=r.x+r.w-21,r.y+r.h/2
 for line in 0..<5 {box({x+f32(line),y-2+f32(line),f32(9-line*2),1},gold)}
}
tournament_draw_dropdown_menu :: proc() {
 if tournament_dropdown==0 {return}
 menu:=tournament_dropdown_menu(tournament_dropdown);warcraft_frame(menu,{24,23,28},true)
 for row in 0..<tournament_dropdown_count(tournament_dropdown) {
  rect:=sdl.FRect{menu.x+4,menu.y+4+f32(row)*34,menu.w-8,34}
  if row==tournament_dropdown_row {box(rect,{75,59,40});border(rect,{144,116,65})}
  warcraft_fit(tournament_dropdown_label(tournament_dropdown,row),{rect.x+8,rect.y,rect.w-16,rect.h},gold if row==tournament_dropdown_value(tournament_dropdown) else ivory)
 }
}
tournament_status_text :: proc(value:string) -> string {
 switch value {
 case "registration_open":return "Registration Open"
 case "in_progress":return "In Progress"
 case "awaiting_result":return "Awaiting Result"
 case "completed":return "Completed"
 case "reported":return "Reported"
 case "disputed":return "Disputed"
 case "pending":return "Pending"
 };return value
}
tournament_draw :: proc() {
 warcraft_backdrop()
 label("Tournaments",640,30,3,gold,true);warcraft_fit("Warcraft Arena  /  Compete for glory",{390,78,500,20},muted,center=true)
 warcraft_button(TOURNAMENT_REFRESH,"Refresh",enabled=!account_busy);warcraft_button(TOURNAMENT_CLOSE,"X")
 warcraft_panel({40,110,320,406});warcraft_text("EVENTS",60,128,gold)
 warcraft_panel({378,110,862,406})
 for row in 0..<min(TOURNAMENT_EVENT_ROWS,max(0,tournament_count-tournament_event_page*TOURNAMENT_EVENT_ROWS)) {
  i:=tournament_event_page*TOURNAMENT_EVENT_ROWS+row;t:=&tournament_items[i];y:=f32(158+row*50)
  warcraft_frame({54,y,292,44},{56,46,34} if i==tournament_selected else {30,28,30},i==tournament_selected)
  warcraft_fit(ladder_text(t.name[:]),{65,y+3,270,19})
  warcraft_fit(fmt.tprintf("%s  /  %s  /  %s","WC I" if ladder_text(t.game_id[:])=="warcraft1" else "WC II",ladder_text(t.mode[:]),"Open" if ladder_text(t.status[:])=="registration_open" else tournament_status_text(ladder_text(t.status[:]))),{65,y+22,270,17},muted)
 }
 if tournament_count==0 {warcraft_fit("No tournaments yet.",{60,190,280,26},muted,center=true);warcraft_fit("Create an event below.",{60,220,280,26},muted,center=true)}
 if tournament_count>TOURNAMENT_EVENT_ROWS {
  warcraft_button({54,474,70,26},"Prev");warcraft_button({276,474,70,26},"Next")
  warcraft_fit(fmt.tprintf("%d / %d",tournament_event_page+1,(tournament_count+TOURNAMENT_EVENT_ROWS-1)/TOURNAMENT_EVENT_ROWS),{128,474,144,26},muted,center=true)
 }
 if tournament_count>0 {
  t:=&tournament_items[tournament_selected];can_manage:=tournament_can_manage(t);is_open:=ladder_text(t.status[:])=="registration_open"
  warcraft_fit(ladder_text(t.name[:]),{398,125,822,34},gold,font=2)
  warcraft_fit(fmt.tprintf("%s  /  %s  /  %s  /  %s","Warcraft I" if ladder_text(t.game_id[:])=="warcraft1" else "Warcraft II",ladder_text(t.mode[:]),"Round Robin" if ladder_text(t.format[:])=="round_robin" else "Single Elimination",tournament_status_text(ladder_text(t.status[:]))),{398,164,822,23})
  warcraft_fit(fmt.tprintf("Organizer: %s    Teams: %d",ladder_text(t.organizer[:]),t.entrant_count),{398,190,660,22},muted)
  if can_manage && is_open {warcraft_button(TOURNAMENT_START,"Start Event",enabled=!account_busy)}
  box({398,214,822,1},{95,77,47});box({710,228,1,270},{58,51,39})
  warcraft_text("TEAMS",398,224,gold)
  if can_manage && tournament_team_selected>=0 && tournament_team_selected<t.entrant_count {
   entry:=&t.entrants[tournament_team_selected];tournament_member_selected=clamp(tournament_member_selected,0,max(0,entry.member_count-1))
   if is_open {tournament_draw_dropdown(4);warcraft_button({574,218,58,28},"Kick",enabled=entry.member_count>0 && !account_busy);warcraft_button({640,218,58,28},"Drop",enabled=!account_busy)}
   else if ladder_text(t.status[:])=="in_progress" {warcraft_button({600,218,98,28},"DQ Team",enabled=!account_busy)}
  }
  for row in 0..<min(TOURNAMENT_TEAM_ROWS,max(0,t.entrant_count-tournament_team_page*TOURNAMENT_TEAM_ROWS)) {
   i:=tournament_team_page*TOURNAMENT_TEAM_ROWS+row;e:=&t.entrants[i];y:=f32(254+row*42)
   warcraft_frame({398,y,300,38},{53,45,32} if i==tournament_team_selected else {28,27,29},i==tournament_team_selected)
   warcraft_fit(fmt.tprintf("%02d  %s",e.seed,ladder_text(e.name[:])),{406,y+2,220,17})
   warcraft_fit(fmt.tprintf("%d/%d",e.member_count,e.capacity),{630,y+2,28,17},gold if e.checked_in else muted)
   roster:="";for j in 0..<e.member_count {roster=fmt.tprintf("%s%s%s",roster," / " if j>0 else "",ladder_text(e.members[j].name[:]))}
   warcraft_fit(roster,{406,y+19,246,16},muted);social_rank_badge(ladder_text(e.league[:]),660,y+7,22)
   if e.tier>=1 && e.tier<=3 {warcraft_fit("I" if e.tier==1 else "II" if e.tier==2 else "III",{683,y+10,12,18},gold)}
  }
  if t.entrant_count==0 {warcraft_fit("Registration is open.",{398,286,300,24},muted,center=true);warcraft_fit("Join to claim your place.",{398,316,300,24},muted,center=true)}
  if t.entrant_count>TOURNAMENT_TEAM_ROWS {
   warcraft_button({398,474,70,26},"Prev");warcraft_button({628,474,70,26},"Next")
   warcraft_fit(fmt.tprintf("%d / %d",tournament_team_page+1,(t.entrant_count+TOURNAMENT_TEAM_ROWS-1)/TOURNAMENT_TEAM_ROWS),{472,474,152,26},muted,center=true)
  }
  warcraft_text("MATCH SCHEDULE" if ladder_text(t.format[:])=="round_robin" else "BRACKET",728,224,gold)
  for row in 0..<min(TOURNAMENT_MATCH_ROWS,max(0,t.match_count-tournament_match_page*TOURNAMENT_MATCH_ROWS)) {
   i:=tournament_match_page*TOURNAMENT_MATCH_ROWS+row;m:=&t.matches[i];y:=f32(254+row*30)
   warcraft_frame({726,y,494,28},{53,45,32} if i==tournament_match_selected else {28,27,29},i==tournament_match_selected)
   warcraft_fit(fmt.tprintf("R%d",m.round),{735,y+2,28,24},gold)
   warcraft_fit(tournament_team_display(m.players[0][:]),{767,y+2,140,24})
   warcraft_fit("vs",{911,y+2,22,24},muted)
   warcraft_fit(tournament_team_display(m.players[1][:]),{939,y+2,132,24})
   warcraft_fit(fmt.tprintf("%s%s",tournament_status_text(ladder_text(m.status[:]))," [MOD]" if m.moderated else ""),{1080,y+2,130,24},muted)
  }
  if t.match_count==0 {warcraft_fit("The bracket appears when the event starts.",{736,310,474,30},muted,center=true)}
  if t.match_count>TOURNAMENT_MATCH_ROWS {
   warcraft_button({726,474,70,26},"Prev");warcraft_button({1150,474,70,26},"Next")
   warcraft_fit(fmt.tprintf("%d / %d",tournament_match_page+1,(t.match_count+TOURNAMENT_MATCH_ROWS-1)/TOURNAMENT_MATCH_ROWS),{804,474,338,26},muted,center=true)
  }
 }else{warcraft_fit("Select or create a tournament",{428,262,762,40},gold,font=2,center=true);warcraft_fit("Browse events, assemble your team, and follow the bracket.",{428,312,762,30},muted,center=true)}
 warcraft_panel({40,530,1200,110});warcraft_text("CREATE A TOURNAMENT",58,542,gold)
 warcraft_text("Event name",58,562,muted);warcraft_text("Game",350,562,muted);warcraft_text("Team size",536,562,muted);warcraft_text("Format",664,562,muted)
 warcraft_frame(TOURNAMENT_NAME,{13,14,18},tournament_editing_name || tournament_focus==0)
 name:=string(tournament_name[:tournament_name_len]);if name=="" && !tournament_editing_name {name="Name your tournament"}
 warcraft_fit(fmt.tprintf("%s%s",name,"_" if tournament_editing_name else ""),{68,586,256,32},muted if tournament_name_len==0 && !tournament_editing_name else ivory)
 for which in 1..<4 {tournament_draw_dropdown(which)}
 warcraft_button(TOURNAMENT_CREATE,"Create Event",tournament_focus==4,enabled=!account_busy)
 if tournament_count>0 {
  t:=&tournament_items[tournament_selected];my_entry:=tournament_contains_player(t,account_name);checked:=tournament_player_checked_in(t,account_name);is_open:=ladder_text(t.status[:])=="registration_open"
  join_label:="Join Event";if ladder_text(t.mode[:])!="1v1" {join_label="Create Team";if tournament_team_selected>=0 && tournament_team_selected<t.entrant_count && t.entrants[tournament_team_selected].member_count<t.entrants[tournament_team_selected].capacity {join_label="Join Team"}}
  if my_entry {join_label="Leave Team" if checked else "Check In"};if !is_open {join_label="Registration Closed"}
  warcraft_text("Selected event",1052,562,muted);warcraft_button(TOURNAMENT_JOIN,join_label,enabled=is_open && !account_busy)
 }
 warcraft_panel({40,652,1200,72})
 if tournament_count>0 && tournament_items[tournament_selected].match_count>0 {
  t:=&tournament_items[tournament_selected];m:=&t.matches[tournament_match_selected];can_manage:=tournament_can_manage(t)
  outcome:="";if ladder_text(m.winner[:])!="" {outcome=fmt.tprintf("  /  Winner: %s",tournament_team_display(m.winner[:]))}
  warcraft_fit(fmt.tprintf("Selected: %s vs %s%s",tournament_team_display(m.players[0][:]),tournament_team_display(m.players[1][:]),outcome),{58,660,914,25},gold)
  if can_manage {
   warcraft_frame(TOURNAMENT_REASON,{13,14,18},tournament_editing_reason)
   hint:="Moderation reason (optional)";if tournament_reason_len>0 {hint=string(tournament_reason[:tournament_reason_len])}
   warcraft_fit(fmt.tprintf("%s%s",hint,"_" if tournament_editing_reason else ""),{66,691,898,22},ivory if tournament_reason_len>0 else muted)
  }else{warcraft_fit("Team captains can report a result for their match.",{58,690,914,24},muted)}
  allowed:=tournament_result_allowed(t,m) && !account_busy
  warcraft_button(TOURNAMENT_WIN_A,"A Wins",enabled=allowed);warcraft_button(TOURNAMENT_WIN_B,"B Wins",enabled=allowed)
 }else{warcraft_fit("Select a match to view or report its result.",{58,668,1164,38},muted,center=true)}
 // Navigation is drawn after all content, in its own reserved footer.
 warcraft_button(TOURNAMENT_BACK,"Back to Arena")
 warcraft_fit("Players check in individually. Incomplete teams are removed when the event starts.",{230,737,1000,22},muted)
 warcraft_fit(status if status!="" else "Esc to go back  /  Tab to move between settings  /  Arrow keys to choose",{230,760,1000,22},{228,173,129} if status!="" else muted)
 tournament_draw_dropdown_menu()
 _=sdl.RenderPresent(renderer)
}

tournament_click :: proc(x,y:f32,window:^sdl.Window) {
 // Closing is always available, even during requests or with a dropdown open.
 if contains(TOURNAMENT_BACK,x,y) || contains(TOURNAMENT_CLOSE,x,y) {tournament_close_screen(window);return}
 if tournament_dropdown!=0 {
  menu:=tournament_dropdown_menu(tournament_dropdown)
  if contains({menu.x+4,menu.y+4,menu.w-8,menu.h-8},x,y) {tournament_dropdown_row=int((y-menu.y-4)/34);tournament_dropdown_commit()}
  else {tournament_dropdown=0};return
 }
 if !contains(TOURNAMENT_NAME,x,y) && !contains(TOURNAMENT_REASON,x,y) {tournament_editing_name=false;tournament_editing_reason=false;_=sdl.StopTextInput(window)}
 if contains(TOURNAMENT_REFRESH,x,y) {tournament_request("tournament_list");return}
 for row in 0..<TOURNAMENT_EVENT_ROWS {
  index:=tournament_event_page*TOURNAMENT_EVENT_ROWS+row
  if index<tournament_count && contains({54,f32(158+row*50),292,44},x,y) {tournament_select_event(index);tournament_editing_name=false;_=sdl.StopTextInput(window);return}
 }
 if tournament_count>TOURNAMENT_EVENT_ROWS && (contains({54,474,70,26},x,y)||contains({276,474,70,26},x,y)) {
  tournament_event_page=clamp(tournament_event_page+(-1 if x<124 else 1),0,(tournament_count-1)/TOURNAMENT_EVENT_ROWS)
  tournament_select_event(tournament_event_page*TOURNAMENT_EVENT_ROWS);return
 }
 if contains(TOURNAMENT_NAME,x,y) {tournament_focus=0;tournament_editing_reason=false;tournament_editing_name=true;_=sdl.StartTextInput(window);return}
 for which in 1..<4 {if contains(tournament_dropdown_rect(which),x,y) {tournament_dropdown_open(which,window);return}}
 if contains(TOURNAMENT_CREATE,x,y) {tournament_focus=4;tournament_editing_name=false;_=sdl.StopTextInput(window);tournament_create();return}
 if tournament_count==0 {return}
 t:=&tournament_items[tournament_selected];can_manage:=tournament_can_manage(t)
 if can_manage && t.match_count>0 && contains(TOURNAMENT_REASON,x,y) {tournament_editing_name=false;tournament_editing_reason=true;_=sdl.StartTextInput(window);return}
 for row in 0..<TOURNAMENT_TEAM_ROWS {
  index:=tournament_team_page*TOURNAMENT_TEAM_ROWS+row
  if index<t.entrant_count && contains({398,f32(254+row*42),300,38},x,y) {tournament_team_selected=index;tournament_member_selected=0;return}
 }
 if t.entrant_count>TOURNAMENT_TEAM_ROWS && (contains({398,474,70,26},x,y)||contains({628,474,70,26},x,y)) {
  tournament_team_page=clamp(tournament_team_page+(-1 if x<468 else 1),0,(t.entrant_count-1)/TOURNAMENT_TEAM_ROWS);tournament_team_selected=tournament_team_page*TOURNAMENT_TEAM_ROWS;tournament_member_selected=0;return
 }
 if can_manage && ladder_text(t.status[:])=="registration_open" && tournament_team_selected>=0 && tournament_team_selected<t.entrant_count {
  entry:=&t.entrants[tournament_team_selected]
  if contains(TOURNAMENT_MEMBER,x,y) {tournament_dropdown_open(4,window);return}
  if contains({574,218,58,28},x,y) {if entry.member_count>0 {tournament_request("tournament_remove_player",ladder_text(t.id[:]),team_id=ladder_text(entry.id[:]),member_name=ladder_text(entry.members[tournament_member_selected].name[:]),reason="Organizer roster adjustment.")};return}
  if contains({640,218,58,28},x,y) {tournament_request("tournament_remove_team",ladder_text(t.id[:]),team_id=ladder_text(entry.id[:]),reason="Organizer removed this team.");return}
 }
 if can_manage && ladder_text(t.status[:])=="in_progress" && tournament_team_selected>=0 && tournament_team_selected<t.entrant_count && contains({600,218,98,28},x,y) {entry:=&t.entrants[tournament_team_selected];tournament_request("tournament_disqualify_team",ladder_text(t.id[:]),team_id=ladder_text(entry.id[:]),reason="Team disqualified by tournament staff.");return}
 if contains(TOURNAMENT_JOIN,x,y) {
  if ladder_text(t.status[:])!="registration_open" {status="Registration is closed."}
  else if tournament_contains_player(t,account_name) {if !tournament_player_checked_in(t,account_name) {tournament_request("tournament_checkin",ladder_text(t.id[:]))}else if ladder_text(t.organizer[:])!=account_name {tournament_request("tournament_leave",ladder_text(t.id[:]))}else{status="The organizer is checked in."}}
  else if ladder_text(t.mode[:])!="1v1" && tournament_team_selected>=0 && tournament_team_selected<t.entrant_count && t.entrants[tournament_team_selected].member_count<t.entrants[tournament_team_selected].capacity {tournament_request("tournament_team_join",ladder_text(t.id[:]),team_id=ladder_text(t.entrants[tournament_team_selected].id[:]))}
  else {tournament_request("tournament_join",ladder_text(t.id[:]))};return
 }
 if can_manage && ladder_text(t.status[:])=="registration_open" && contains(TOURNAMENT_START,x,y) {tournament_request("tournament_start",ladder_text(t.id[:]));return}
 if t.match_count>TOURNAMENT_MATCH_ROWS && (contains({726,474,70,26},x,y)||contains({1150,474,70,26},x,y)) {
  tournament_match_page=clamp(tournament_match_page+(-1 if x<796 else 1),0,(t.match_count-1)/TOURNAMENT_MATCH_ROWS);tournament_match_selected=tournament_match_page*TOURNAMENT_MATCH_ROWS;return
 }
 for row in 0..<TOURNAMENT_MATCH_ROWS {
  index:=tournament_match_page*TOURNAMENT_MATCH_ROWS+row
  if index<t.match_count && contains({726,f32(254+row*30),494,28},x,y) {tournament_match_selected=index;return}
 }
 if t.match_count>0 && (contains(TOURNAMENT_WIN_A,x,y)||contains(TOURNAMENT_WIN_B,x,y)) {
  m:=&t.matches[tournament_match_selected]
  if !tournament_result_allowed(t,m) {status="This match is not eligible for a result decision.";return}
  side:=0;if contains(TOURNAMENT_WIN_B,x,y) {side=1}
  if can_manage {reason:=string(tournament_reason[:tournament_reason_len]);if reason=="" {reason="Tournament staff reviewed match evidence."};tournament_request("tournament_moderate_result",ladder_text(t.id[:]),ladder_text(m.id[:]),ladder_text(m.players[side][:]),reason=reason)}
  else if tournament_player_is_captain(t,account_name) {tournament_request("tournament_report",ladder_text(t.id[:]),ladder_text(m.id[:]),ladder_text(m.players[side][:]))}
  else{status="Only team captains or tournament staff can report match results."};return
 }
}
