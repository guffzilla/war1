package warcraft2

import "core:fmt"
import sdl "vendor:sdl3"

hud_transport_unload_visible :: proc(count,cargo_count:int) -> bool {return count==1 && cargo_count>0}

hud_transport_icon :: proc(kind:u8,slot:int,armor:u8) -> u16 {
 side:=u16(kind&1)
 if slot==0 {return 157-side}
 if slot==1 {return 153-side*3+u16(min(armor,2))}
 return 162+side
}
hud_transport_passenger_slot :: proc(x,y:f32) -> int {
 if x<113 || y<282 {return -1}
 column,row:=int((x-113)/56),int((y-282)/36)
 if column>=3 || row>=2 || x-(113+f32(column*56))>=48 || y-(282+f32(row*36))>=33 {return -1}
 return row*3+column
}
hud_transport_card_draw :: proc(renderer:^sdl.Renderer,hud:^Game_Hud,world:^Pud,unit:Placed_Unit,state:Transport_State,count:int,hd:bool) {
 hud_text_draw(renderer,hud.font,&hud.text[10],"COMMANDS",112,453)
 for slot in 0..<3 {
  if slot==2 && !hud_transport_unload_visible(count,transport_cargo_count(state)) {continue}
  x,y:=f32(20+slot*96),f32(478)
  hud_fill(renderer,x,y,90,52,22,22,21,232);hud_rect(renderer,x,y,90,52,177,143,91,255)
  icon:=hud_transport_icon(unit.kind,slot,world.player_upgrade_levels[unit.owner][4])
  _=hud_icon_draw(renderer,hud,icon,unit.owner,world.era,hd,x+16,y+1,58)
 }
 hud_text_draw(renderer,hud.font,&hud.text[23],hud.command_status if hud.command_status!="" else "Click passengers to unload",20,668)
}
hud_transport_cargo_draw :: proc(renderer:^sdl.Renderer,hud:^Game_Hud,world:^Pud,assets:^Unit_Assets,hp:[]int,state:Transport_State,hd:bool) {
 for id,slot in state.cargo {if id!=0 && id<=u32(len(world.units)) {
  index:=int(id)-1;unit:=world.units[index]
  if index>=len(hp) || int(unit.kind)>=len(assets.rules) {continue}
  x,y:=f32(113+(slot%3)*56),f32(282+(slot/3)*36)
  hud_fill(renderer,x,y,48,33,12,14,20,235);hud_rect(renderer,x,y,48,33,177,143,91,255)
  _=hud_unit_icon_draw(renderer,hud,unit.kind,unit.owner,world.era,hd,x+7,y+1,30)
  maximum:=max(1,assets.rules[unit.kind].max_hp);color:=hud_health_color(hp[index],maximum)
  hud_fill(renderer,x+1,y+29,46,3,39,34,30,255)
  hud_fill(renderer,x+1,y+29,46*f32(clamp(hp[index],0,maximum))/f32(maximum),3,color.r,color.g,color.b,255)
 }}
 hud_text_draw(renderer,hud.font,&hud.text[9],fmt.tprintf("Passengers %d / 6",transport_cargo_count(state)),32,421)
}

// Shared desktop intent handling. Connected sessions enqueue the same
// intentions separately; this helper never runs a client-side simulation.
transport_offline_input :: proc(m:^Match_State,event:sdl.Event,owner:int,cam_x,cam_y,zoom:f32,mode:^Hud_Order_Target,blocked:bool) -> (bool,int) {
 if blocked || event.type!=.MOUSE_BUTTON_DOWN || !hud_commands_owned(&m.world,m.alive,m.selected,owner) {return false,0}
 x,y:=event.button.x,event.button.y;left:=event.button.button==sdl.BUTTON_LEFT;right:=event.button.button==sdl.BUTTON_RIGHT
 selected:=m.selected;ship_selected:=transport_kind(m.world.units[selected].kind)
 count:=0;for yes in m.selected_flags {if yes {count+=1}}
 if x<HUD_WIDTH {
  if !left || !ship_selected {return false,0}
  slot:=hud_transport_passenger_slot(x,y)
  if slot>=0 && count==1 && selected<len(m.transport) {
   id:=m.transport[selected].cargo[slot]
   if id==0 {return true,-1}
   return true,1 if match_start_unload_current(m,selected,id) else 0
  }
  slot=hud_build_slot(x,y)
  if slot==0 {mode^=.MOVE;return true,0}
  if slot==1 {
   for yes,index in m.selected_flags {if yes && m.alive[index] && m.world.units[index].owner==u8(owner) && transport_kind(m.world.units[index].kind) {
    transport_clear_orders(m,index);match_transport_clear_intention(m,index)
    _=native_motion_start(m.assets.script,&m.motions[index],m.world.units[index].kind,2)
   }}
   mode^=.NONE;return true,1
  }
  if slot==2 && count==1 && transport_cargo_count(m.transport[selected])>0 {
   cx,cy:=motion_tile_anchor(m.motions[selected],m.world.units[selected],&m.assets)
   if !m.orders[selected].active && projectile_goal_sqm_flags(&m.world,cx,cy)&2!=0 {return true,1 if match_start_transport_move(m,selected,cx,cy,true) else 0}
   mode^=.UNLOAD;return true,0
  }
  return true,-1
 }
 tx,ty:=int((x-HUD_WIDTH)/zoom+cam_x),int(y/zoom+cam_y)
 if tx<0 || ty<0 || tx>=m.world.width || ty>=m.world.height {return false,0}
 if right && mode^!=.NONE {return false,0} // Existing right-click cancellation.
 target:=fog_unit_at_tile(&m.world,&m.assets,m.motions,m.alive,&m.fog,m.invisibility_ticks,owner,tx,ty)
 if (right || left && mode^==.MOVE) && target>=0 && transport_kind(m.world.units[target].kind) && m.world.units[target].owner==u8(owner) {
  applicable,issued:=false,0
  for yes,index in m.selected_flags {if yes && index!=target && m.alive[index] && m.world.units[index].owner==u8(owner) && int(m.world.units[index].kind)<len(m.assets.rules) && m.assets.rules[m.world.units[index].kind].movement_class==0 && m.assets.rules[m.world.units[index].kind].flags&0x20==0 {
   applicable=true;if match_start_board(m,index,target) {issued+=1}
  }}
  if applicable {mode^=.NONE;return true,issued}
 }
 if ship_selected && right && target>=0 && campaign_objective_is_human10_transport(m.campaign_kind,m.campaign_mission) {
  if campaign_human10_traitor_target(m.world.units[target]) {return transport_cargo_count(m.transport[selected])>0,0}
  if campaign_objective_escort_destination(m.campaign_kind,m.campaign_mission,m.world.units[target]) {
   if transport_cargo_count(m.transport[selected])==0 {return false,0}
   return true,1 if match_start_transport_move(m,selected,tx,ty,true) else 0
  }
 }
 if ship_selected && (left && (mode^==.UNLOAD || mode^==.MOVE) || right) {
  issued:=0;unload:=mode^==.UNLOAD
  for yes,index in m.selected_flags {if yes && m.alive[index] && m.world.units[index].owner==u8(owner) && transport_kind(m.world.units[index].kind) {
   if match_start_transport_move(m,index,tx,ty,unload) {issued+=1}
  }}
  mode^=.NONE;return true,issued
 }
 // A new ordinary map intention supersedes an earlier boarding attempt.
 if right || left && mode^!=.NONE {for yes,index in m.selected_flags {if yes {match_transport_clear_intention(m,index)}}}
 return false,0
}
