package warcraft2

import sdl "vendor:sdl3"

// abrtmenu.bin: restart/chatroom at y=40, surrender at 74, quit at
// 108 and exit at 142. Arena's online browser replaces the old chatroom.
game_menu_end_button :: proc(index:int) -> sdl.FRect {return game_menu_rect(16,40+f32(index)*34,224,28)}
game_menu_can_surrender :: proc(menu:^Game_Menu) -> bool {return !menu.replay && !menu.observer && !menu.finished}
game_menu_end_caption :: proc(menu:^Game_Menu,index:int) -> string {
 switch index {
 case 0:return "Return to Lobby" if menu.online else "Restart Scenario"
 case 1:return "Surrender"
 case 2:return "Quit to Menu"
 case:return "Exit Program"
 }
}
game_menu_end_enabled :: proc(menu:^Game_Menu,index:int) -> bool {return index!=1 || game_menu_can_surrender(menu)}
game_menu_end_choose :: proc(menu:^Game_Menu,index:int) -> Game_Menu_Action {
 if !game_menu_end_enabled(menu,index) {return .NONE}
 switch index {
 case 0:menu.page=.CONFIRM_LOBBY if menu.online else .CONFIRM_RESTART
 case 1:menu.page=.CONFIRM_SURRENDER
 case 2:menu.page=.CONFIRM_QUIT;menu.confirm_return=true
 case 3:menu.page=.CONFIRM_EXIT
 case:return .NONE
 }
 return .NAVIGATE
}
game_menu_end_confirmation :: proc(page:Game_Menu_Page) -> bool {return page==.CONFIRM_QUIT || page==.CONFIRM_RESTART || page==.CONFIRM_SURRENDER || page==.CONFIRM_EXIT || page==.CONFIRM_LOBBY}
game_menu_end_confirm_action :: proc(menu:^Game_Menu) -> Game_Menu_Action {
 #partial switch menu.page {
 case .CONFIRM_QUIT:return .RETURN_TO_MENU
 case .CONFIRM_RESTART:if !menu.online {return .RESTART}
 case .CONFIRM_SURRENDER:if game_menu_can_surrender(menu) {return .SURRENDER}
 case .CONFIRM_EXIT:return .EXIT_PROGRAM
 case .CONFIRM_LOBBY:if menu.online {return .RETURN_TO_LOBBY}
 }
 return .NONE
}
game_menu_end_confirmation_text :: proc(menu:^Game_Menu) -> ([3]string,string) {
 #partial switch menu.page {
 case .CONFIRM_RESTART:return {"Are you sure you","want to restart","the scenario?"},"Restart Scenario"
 case .CONFIRM_SURRENDER:return {"Are you sure you","want to surrender","to your enemies?"},"Surrender"
 case .CONFIRM_EXIT:
  if menu.online && game_menu_can_surrender(menu) {return {"Exit Warcraft Arena?","Leaving this match","surrenders your forces."},"Exit Program"}
  return {"Are you sure you","want to exit","Warcraft Arena?"},"Exit Program"
 case .CONFIRM_LOBBY:
  if game_menu_can_surrender(menu) {return {"Return to the lobby?","Leaving this match","surrenders your forces."},"Return to Lobby"}
  return {"Are you sure you","want to return","to the lobby?"},"Return to Lobby"
 case:
  if menu.online && game_menu_can_surrender(menu) {return {"Quit to the main menu?","Leaving this match","surrenders your forces."},"Quit to Menu"}
  return {"Are you sure you","want to quit to","the main menu?"},"Quit to Menu"
 }
}
game_menu_end_draw :: proc(renderer:^sdl.Renderer,menu:^Game_Menu,mx,my:f32) {
 if menu.page==.END_SCENARIO {
  for i in 0..<4 {game_menu_draw_button(renderer,menu,1+i,game_menu_end_caption(menu,i),game_menu_end_button(i),mx,my,game_menu_end_enabled(menu,i))}
 } else {
  lines,caption:=game_menu_end_confirmation_text(menu)
  for line,i in lines {game_menu_text(renderer,menu,1+i,line,game_menu_rect(12,40+f32(i)*20,232,18),true)}
  game_menu_draw_button(renderer,menu,4,caption,game_menu_rect(16,108,224,28),mx,my)
 }
}
