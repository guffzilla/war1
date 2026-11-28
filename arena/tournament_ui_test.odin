package main

import "core:testing"
import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

// Local visual fixture: no network, authentication, or persistent tournament data.
@(test)
tournament_layout_preview :: proc(t:^testing.T) {
 when #config(WRA_TOURNAMENT_PREVIEW,false) {
  if !sdl.Init(sdl.INIT_VIDEO) {testing.fail_now(t,"SDL failed")};defer sdl.Quit()
  if !ttf.Init() {testing.fail_now(t,"TTF failed")};defer ttf.Quit()
  window:=sdl.CreateWindow("Tournament layout preview",1280,800,{.RESIZABLE});if window==nil {testing.fail_now(t,"Window failed")};defer sdl.DestroyWindow(window)
  renderer=sdl.CreateRenderer(window,nil);if renderer==nil {testing.fail_now(t,"Renderer failed")};defer sdl.DestroyRenderer(renderer)
  _=sdl.SetRenderLogicalPresentation(renderer,1280,800,.LETTERBOX);_=sdl.SetRenderVSync(renderer,1)
  for size,i in font_sizes {path:=account_font_path(i>=2);c,_:=strings.clone_to_cstring(path,context.temp_allocator);fonts[i]=ttf.OpenFont(c,size)}
  defer {for font in fonts {ttf.CloseFont(font)}}
  engine=ttf.CreateRendererTextEngine(renderer);defer ttf.DestroyRendererTextEngine(engine)
  account_busy=true;account_name="Fixture Host";tournament_open=true;tournament_count=8;tournament_team_selected=0;tournament_match_selected=0;tournament_name_len=0;tournament_focus=0
  for &event,i in tournament_items[:tournament_count] {
   ladder_copy(event.id[:],fmt.tprintf("event-%d",i));ladder_copy(event.name[:],"The Great Azeroth Championship - Team Division")
   ladder_copy(event.game_id[:],"warcraft1");ladder_copy(event.mode[:],"3v3");ladder_copy(event.format[:],"single_elimination");ladder_copy(event.status[:],"registration_open" if i==0 else "in_progress");ladder_copy(event.organizer[:],"Fixture Host");event.can_manage=true
   event.entrant_count=8;event.match_count=14
   for &team,j in event.entrants[:event.entrant_count] {
    ladder_copy(team.id[:],fmt.tprintf("team-%d",j));ladder_copy(team.name[:],"Guardians of the Stormwind Keep");ladder_copy(team.league[:],"gold");team.tier=2;team.seed=j+1;team.capacity=3;team.member_count=3;team.checked_in=true
    for &member,k in team.members[:team.member_count] {ladder_copy(member.name[:],fmt.tprintf("Player-%d-%d",j,k));member.checked_in=true}
   }
   for &match,j in event.matches[:event.match_count] {match.round=j/4+1;ladder_copy(match.id[:],fmt.tprintf("match-%d",j));ladder_copy(match.players[0][:],"team-0");ladder_copy(match.players[1][:],"team-1");ladder_copy(match.status[:],"awaiting_result")}
  }
  running:=true
  for running && tournament_open {
   event:sdl.Event
   for sdl.PollEvent(&event) {_=sdl.ConvertEventToRenderCoordinates(renderer,&event);#partial switch event.type {
    case .QUIT:running=false
    case .MOUSE_MOTION:tournament_motion(event.motion.x,event.motion.y)
    case .MOUSE_BUTTON_DOWN:if event.button.button==sdl.BUTTON_LEFT {tournament_click(event.button.x,event.button.y,window)}
    case .KEY_DOWN:tournament_key(event.key.scancode,window)
   }}
   tournament_draw();free_all(context.temp_allocator)
  }
 }
}

@(test)
tournament_poll_keeps_selected_event_team_and_match :: proc(t:^testing.T) {
 tournament_count=2;tournament_selected=1;tournament_team_selected=0;tournament_match_selected=0
 ladder_copy(tournament_items[1].id[:],"chosen-event");tournament_items[1].entrant_count=1;tournament_items[1].match_count=1
 ladder_copy(tournament_items[1].entrants[0].id[:],"chosen-team");ladder_copy(tournament_items[1].matches[0].id[:],"chosen-match")
 entrants:=[]Tournament_Entrant_Reply{{id="other-team"},{id="chosen-team"}}
 matches:=[]Tournament_Match_Reply{{id="other-match"},{id="chosen-match"}}
 events:=[]Tournament_Reply{{id="chosen-event",entrants=entrants,matches=matches},{id="other-event"}}
 tournament_accept(Account_Reply{op="tournament_list",tournaments=events})
 testing.expect(t,tournament_selected==0 && tournament_team_selected==1 && tournament_match_selected==1,"A refresh must preserve the selected IDs after server ordering changes")
 tournament_count=0;tournament_selected=0;tournament_team_selected=-1;tournament_match_selected=0;tournament_dropdown=0;tournament_open=false
}

@(test)
tournament_dropdown_keyboard_selection_and_escape :: proc(t:^testing.T) {
 tournament_mode=0;tournament_dropdown=2;tournament_dropdown_row=0;tournament_open=true
 tournament_key(.DOWN,nil)
 testing.expect(t,tournament_dropdown_row==1 && tournament_mode==0,"Arrow navigation previews a choice without applying it")
 tournament_key(.RETURN,nil)
 testing.expect(t,tournament_dropdown==0 && tournament_mode==1,"Enter applies the highlighted choice")
 tournament_dropdown=2;tournament_dropdown_row=3;tournament_key(.ESCAPE,nil)
 testing.expect(t,tournament_dropdown==0 && tournament_mode==1 && tournament_open,"Escape dismisses the menu without applying a choice or leaving tournaments")
 tournament_open=false;tournament_mode=0;tournament_dropdown=0;tournament_dropdown_row=0
}
