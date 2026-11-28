package warcraft2

import "core:fmt"
import sdl "vendor:sdl3"
import network "../../shared/network"

online_project_match :: proc(m: ^Match_State) -> bool {
 v:=&online_state.view
 if !online_state.has_view || online_has_view && online_applied_tick==online_state.view_tick {return false}
 if v.has_food && (v.food.used<0 || v.food.used>10000 || v.food.capacity<0 || v.food.capacity>200) {online_set_error("Invalid food snapshot");return false}
 cells:=m.world.width*m.world.height
 if v.slot>=8 || v.slot!=(0 if online_seat>=8 else u8(online_seat)) {online_set_error("Invalid view recipient");return false}
 if v.width!=m.world.width || v.height!=m.world.height || v.era!=m.world.era || len(v.visible)!=cells || len(v.explored)!=cells || len(v.tiles)!=cells || len(v.terrain_flags)!=cells {online_set_error("Invalid map snapshot");return false}
 if len(v.visible_shade)!=0 && len(v.visible_shade)!=cells || len(v.explored_shade)!=0 && len(v.explored_shade)!=cells {online_set_error("Invalid fog snapshot");return false}
 for shade in v.visible_shade {if shade>16 {online_set_error("Invalid fog shade");return false}}
 for shade in v.explored_shade {if shade>16 {online_set_error("Invalid fog shade");return false}}
 maximum:=len(m.world.units)
 seen:=make([]bool,10001,context.temp_allocator)
 for e in v.entities {
  if e.id==0 || e.id>10000 || e.owner>=16 || e.kind>=127 || seen[e.id] {online_set_error("Invalid entity snapshot");return false}
  if e.motion.mine_entry_stage>2 || e.motion.mine_entry_stage!=0 && (!worker_kind(e.kind) && !oil_tanker_kind(e.kind) || e.motion.state!=3) || e.motion.mine_entry_stage==2 && (int(e.mine_entry_tile[0])>=v.width || int(e.mine_entry_tile[1])>=v.height) {online_set_error("Invalid mine-entry snapshot");return false}
  if !tanker_motion_valid(e.motion,e.kind,v.width,v.height,true) {online_set_error("Invalid tanker navigation snapshot");return false}
  if !ground_step_valid(e.motion,v.width,v.height) {online_set_error("Invalid ground movement snapshot");return false}
  if e.motion.lumber_claim>0 && (!worker_kind(e.kind) || int(e.motion.lumber_claim)>cells) {online_set_error("Invalid lumber claim snapshot");return false}
  seen[e.id]=true;maximum=max(maximum,int(e.id))
 }
 for e in v.entities {
  if len(e.passengers)!=0 && len(e.passengers)!=6 {online_set_error("Invalid cargo slot count");return false}
  for passenger in e.passengers {if passenger.id!=0 {
  if passenger.id>10000 || passenger.kind>=58 || passenger.hp<=0 || passenger.hp>passenger.max_hp || !transport_kind(e.kind) || online_seat<8 && e.owner!=v.slot || seen[passenger.id] {online_set_error("Invalid transport snapshot");return false}
  seen[passenger.id]=true;maximum=max(maximum,int(passenger.id))
 }}}
 if len(m.world.units)<maximum {
  grown:=make([]Placed_Unit,maximum);copy(grown,m.world.units);delete(m.world.units);m.world.units=grown
 }
 match_grow_entity_state(m)
 for &alive in m.alive {alive=false}
 for &ship in m.transport {ship={}}
 for &carrier in m.passenger_carriers {carrier=-1}
 for e in v.entities {
  i:=int(e.id)-1
  m.world.units[i].kind=e.kind;m.world.units[i].owner=e.owner
  // Depot arrival (004c9d30) drops selection before the visible entry walk.
  // Apply it once; a player may inspect the still-visible worker afterward.
  if e.motion.mine_entry_stage!=0 && (e.cargo&0x20!=0 || oil_tanker_kind(e.kind)) && m.motions[i].mine_entry_stage==0 {
   m.selected_flags[i]=false;if m.selected==i {m.selected=-1}
  }
  m.motions[i]=e.motion;m.alive[i]=true;m.hit_points[i]=e.hp;m.mana[i]=e.mana
  x,y:=motion_tile_anchor(e.motion,m.world.units[i],&m.assets)
  if e.motion.mine_entry_stage==2 {x,y=int(e.mine_entry_tile[0]),int(e.mine_entry_tile[1])}
  m.world.units[i].x=u16(max(0,x));m.world.units[i].y=u16(max(0,y))
  m.construction[i]=e.construction;m.training_orders[i]=e.training;m.research_orders[i]=e.research
  m.harvest_orders[i].cargo_flags=e.cargo
  m.transport[i].native_order=e.transport_order
  for passenger,slot in e.passengers {if passenger.id!=0 {
   index:=int(passenger.id)-1
   m.transport[i].cargo[slot]=passenger.id;m.passenger_carriers[index]=i
   m.world.units[index]={kind=passenger.kind,owner=e.owner};m.motions[index]=e.motion
   m.hit_points[index]=passenger.hp;m.transport[index].native_order=36
  }}
 }
 for alive,i in m.alive {if !alive {m.selected_flags[i]=false}}
 copy(m.world.tiles,v.tiles)
 if len(m.world.terrain_flags)!=cells {delete(m.world.terrain_flags);m.world.terrain_flags=make([]u16,cells)}
 copy(m.world.terrain_flags,v.terrain_flags)
 copy(m.fog.visible,v.visible);copy(m.fog.explored,v.explored)
 // Older replay snapshots have no shade arrays; retain their original
 // whole-tile appearance rather than inventing saved edge details.
 if len(v.visible_shade)==cells && len(v.explored_shade)==cells {
  copy(m.fog.visible_shade,v.visible_shade);copy(m.fog.explored_shade,v.explored_shade)
 } else {
  for &shade,i in m.fog.visible_shade {shade=0 if v.visible[i] else 16}
  for &shade,i in m.fog.explored_shade {shade=0 if v.explored[i] else 16}
 }
 m.world.player_resources={};m.world.player_resources[v.slot]=v.resources
 m.world.player_upgrade_levels[v.slot]=v.upgrades
 m.world.player_upgrade_flags[v.slot]=v.upgrade_flags;m.world.player_scenario_action_flags[v.slot]=v.scenario_actions
 m.world.player_upgrade_availability[v.slot]=v.upgrade_availability;m.world.player_upgrade_in_progress[v.slot]=v.upgrade_in_progress
 m.world.player_tech_availability[v.slot]=v.tech_availability;m.world.player_pending_upgrades[v.slot]=v.pending_upgrades
 m.world.player_native_variant[v.slot]=v.native_variant
 for &shot in m.projectiles {shot={}}
 copy(m.projectiles,v.projectiles[:])
 for &effect in m.death_effects {effect={}}
 for &effect in m.impact_effects {effect={}}
 copy(m.death_effects,v.effects[:min(len(v.effects),len(m.death_effects))])
 if len(v.effects)>len(m.death_effects) {copy(m.impact_effects,v.effects[len(m.death_effects):])}
 for len(m.render_order)<maximum {m.render_order=append_value(int,m.render_order,0)}
 m.render_order_count=initialize_native_draw_order(m.render_order,m.motions)
 m.render_order_count=compact_native_draw_order(m.render_order,m.render_order_count,m.alive)
 m.simulation_tick=int(online_state.tick)
 online_applied_tick=online_state.view_tick;online_has_view=true
 return true
}

// Connected sessions bypass the offline input switch completely. The camera,
// selection and chat stay local; gameplay intentions go through the gateway.
online_match_input :: proc(m: ^Match_State,input_event: sdl.Event,cam_x,cam_y,zoom: ^f32,build_choice: ^int,build_mode: ^bool,build_page: ^int,spell_mode: ^Spell_Target_Mode,order_mode: ^Hud_Order_Target,warcraft1_mouse:bool=false) -> bool {
 event:=input_event
 if event.type==.QUIT || event.type==.WINDOW_CLOSE_REQUESTED {return true}
 if online_replay.active {
  if event.type==.MOUSE_MOTION {
   control,handled:=network.replay_drag(online_replay,event,HUD_WIDTH+12,704,1280-HUD_WIDTH-24)
   if handled {if sdl.GetTicks()-online_replay_scrub_time>=80 {online_replay_scrub_time=sdl.GetTicks();_=online_send_data("replay_control",control)};return false}
  }
  if event.type==.KEY_DOWN {
   if event.key.scancode==.RETURN {return false}
   control,handled:=network.replay_key(online_replay,event.key.scancode)
   if handled {_=online_send_data("replay_control",control);return false}
  }
  if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
   control,handled:=network.replay_click(online_replay,event.button.x,event.button.y,HUD_WIDTH+12,704,1280-HUD_WIDTH-24)
   if handled {_=online_send_data("replay_control",control);return false}
   if event.button.y>=698 && event.button.x>=HUD_WIDTH {return false}
  }
 }
 if event.type==.KEY_DOWN {
  key:=event.key.scancode
  if key==.RETURN {
   if online_chat_open && len(online_buffer(online_chat_input[:]))>0 {_=online_send_data("chat",struct {text: string,allies: bool}{online_buffer(online_chat_input[:]),online_chat_allies && online_seat<8});online_chat_input={}}
   online_chat_open=!online_chat_open
   if arena_host_window!=nil {if online_chat_open {_=sdl.StartTextInput(arena_host_window)} else {_=sdl.StopTextInput(arena_host_window)}}
   return false
  }
  if online_chat_open && key==.TAB {if online_seat<8 {online_chat_allies=!online_chat_allies};return false}
  if online_chat_open {if key==.BACKSPACE {n:=len(online_buffer(online_chat_input[:]));if n>0 {online_chat_input[n-1]=0}};if key==.ESCAPE {online_chat_open=false;if arena_host_window!=nil {_=sdl.StopTextInput(arena_host_window)}};return false}
  if online_selection_group_key(m,event) {return false}
  if hotkey_matches("cancel",event) && (spell_mode^!=.NONE || order_mode^!=.NONE) {spell_mode^=.NONE;order_mode^=.NONE;return false}
  if !online_replay.active && online_seat<8 {
   command:=hotkey_command(event,&m.world,&m.assets,m.alive,m.construction,m.training_orders,m.research_orders,m.selected,online_seat,build_page^,build_mode^)
   if command.found {
    if command.return_cargo {for selected,i in m.selected_flags {if selected && m.alive[i] && m.world.units[i].owner==u8(online_seat) {online_send_order(10,i,0,0,0)}};order_mode^=.NONE;spell_mode^=.NONE;return false}
    if command.stop {for selected,i in m.selected_flags {if selected {online_send_order(3,i,0,0,0)}};order_mode^=.NONE;spell_mode^=.NONE;return false}
    if command.order!=.NONE {order_mode^=command.order;spell_mode^=.NONE;return false}
    click:sdl.Event;click.button.type=.MOUSE_BUTTON_DOWN;click.button.button=sdl.BUTTON_LEFT;click.button.x=command.x;click.button.y=command.y
    return online_match_input(m,click,cam_x,cam_y,zoom,build_choice,build_mode,build_page,spell_mode,order_mode,warcraft1_mouse)
   }
  }
  if key==.ESCAPE {
   if build_page^>0 || build_mode^ || spell_mode^!=.NONE || order_mode^!=.NONE {build_page^=0;build_mode^=false;spell_mode^=.NONE;order_mode^=.NONE;return false}
   return true
  }
  if key==.F10 {return true}
  #partial switch key {
  case .LEFT: cam_x^-=4
  case .RIGHT: cam_x^+=4
  case .UP: cam_y^-=4
  case .DOWN: cam_y^+=4
  }
 }
 if event.type==.TEXT_INPUT && online_chat_open {online_buffer_set(online_chat_input[:],fmt.tprintf("%s%s",online_buffer(online_chat_input[:]),string(event.text.text)));return false}
 if online_chat_open {return false}
 if event.type==.MOUSE_WHEEL {zoom^=max(8,min(64,zoom^+event.wheel.y*2))}
 if online_selection_event(m,event,cam_x^,cam_y^,zoom^,build_mode^ || build_page^>0 || spell_mode^!=.NONE || order_mode^!=.NONE) {return false}
 if event.type!=.MOUSE_BUTTON_DOWN {return false}
 x,y:=event.button.x,event.button.y
 if x<HUD_WIDTH {
  // Clicking the minimap moves only this viewer's camera.
  if x>=HUD_MAP_BOX.x && x<HUD_MAP_BOX.x+HUD_MAP_BOX.w && y>=HUD_MAP_BOX.y && y<HUD_MAP_BOX.y+HUD_MAP_BOX.h {cam_x^=max(0,f32(m.world.width)*(x-HUD_MAP_BOX.x)/HUD_MAP_BOX.w-10);cam_y^=max(0,f32(m.world.height)*(y-HUD_MAP_BOX.y)/HUD_MAP_BOX.h-10);return false}
  if online_seat>=8 || !hud_commands_owned(&m.world,m.alive,m.selected,online_seat) || event.button.button!=sdl.BUTTON_LEFT {return false}
  kind:=m.world.units[m.selected].kind
  if build_page^==0 && hotkey_spell_card(kind)>=0 {
   slot:=hud_command_index(x,y)
   for spell in SPELL_HOTKEYS {if spell.card==hotkey_spell_card(kind) && spell.slot==slot {
    if native_spell_available(&m.world,&m.assets,m.world.units[m.selected],spell.spell) {spell_mode^=spell.spell;order_mode^=.NONE;build_mode^=false}
    return false
   }}
  }
  if transport_kind(kind) && m.selected<len(m.transport) {
   count:=0;for yes in m.selected_flags {if yes {count+=1}}
   slot:=hud_transport_passenger_slot(x,y)
   cx,cy:=motion_tile_anchor(m.motions[m.selected],m.world.units[m.selected],&m.assets)
   if slot>=0 && count==1 {
    id:=m.transport[m.selected].cargo[slot];if id!=0 {online_send_order(19,m.selected,int(id),cx,cy)}
    return false
   }
   slot=hud_build_slot(x,y)
   if slot==0 {order_mode^=.MOVE}
   else if slot==1 {for yes,index in m.selected_flags {if yes {online_send_order(3,index,0,0,0)}};order_mode^=.NONE}
   else if slot==2 && count==1 && transport_cargo_count(m.transport[m.selected])>0 {
    if m.transport[m.selected].native_order==32 {online_send_order(19,m.selected,0,cx,cy)} else {order_mode^=.UNLOAD}
   }
   return false
  }
  if hud_combat_card_kind(kind) {
   slot:=hud_combat_slot(x,y,kind)
   if slot==0 {order_mode^=.MOVE;return false}
   if slot==1 {for selected,i in m.selected_flags {if selected {online_send_order(3,i,0,0,0)}};order_mode^=.NONE;return false}
   if slot==2 {order_mode^=.ATTACK;return false}
   if slot==3 {order_mode^=.PATROL;return false}
   if slot==8 && hud_demolition_card_kind(kind) {order_mode^=.DEMOLISH;return false}
   if slot==4 && !hud_demolition_card_kind(kind) {for selected,i in m.selected_flags {if selected {online_send_order(16,i,0,0,0)}};order_mode^=.NONE;return false}
   if slot==5 && native_attack_ground_allowed(&m.assets,kind) {order_mode^=.ATTACK_GROUND;return false}
  }
  slot:=hud_build_slot(x,y)
  if slot>=0 {
   if build_page^>0 && worker_kind(kind) {
    if slot==8 {build_page^=0;build_mode^=false;return false}
    item,_,valid:=hud_build_item(kind,build_page^,slot)
    _,enabled:=hud_build_state(hud_build_context(&m.world,m.alive,m.construction,online_seat,true),build_page^,slot)
    if valid && enabled && native_player_can_afford(m.world.player_resources[online_seat],m.assets.rules[item]) {
     choice,ok:=hud_build_choice(kind,item);if ok {build_choice^=choice;build_mode^=true}
    }
   } else if worker_kind(kind) {
    gather,cargo:=hud_worker_cargo_state(&m.world,m.alive,m.selected_flags,m.harvest_orders,online_seat)
    count:=0;for selected in m.selected_flags {if selected {count+=1}}
    if !hud_worker_slot_state(slot,count,gather,cargo,m.world.player_scenario_action_flags[online_seat],true) {return false}
    spell_mode^=.NONE;order_mode^=.NONE
    switch slot {
    case 0:order_mode^=.MOVE
    case 1:for selected,i in m.selected_flags {if selected {online_send_order(3,i,0,0,0)}}
    case 2:order_mode^=.ATTACK
    case 3:order_mode^=.REPAIR
    case 4:order_mode^=.HARVEST
    case 5:for selected,i in m.selected_flags {if selected {online_send_order(10,i,0,0,0)}}
    case 6,7:build_page^=slot-5
    }
   } else if hud_combat_card_kind(kind) {
    if slot==0 {order_mode^=.MOVE} else if slot==2 {order_mode^=.ATTACK}
    else if slot==1 {for selected,i in m.selected_flags {if selected {online_send_order(3,i,0,0,0)}}}
   } else {
    card:=hud_building_card(&m.world,&m.assets,m.alive,m.construction,m.training_orders,m.research_orders,m.selected)
    if card.present[slot] {
     command:=card.commands[slot]
     food:=native_food_for_match(m,online_seat)
     if online_state.has_view && online_state.view.has_food && int(online_state.view.slot)==online_seat {food=online_state.view.food}
     if command.action==.TRAIN && !native_training_food_allowed(command.item,food) {online_set_error("Not enough food...build more farms.");return false}
     online_send_order(7 if command.action==.TRAIN else 8,m.selected,int(command.item),0,0)
    }
    if slot==8 {
     if m.construction[m.selected].active && !m.construction[m.selected].complete {online_send_order(11,m.selected,0,0,0)}
     else if m.training_orders[m.selected].active || m.research_orders[m.selected].active {online_send_order(12 if m.training_orders[m.selected].active else 13,m.selected,0,0,0)}
    }
   }
  }
  return false
 }
 tx,ty:=int((x-HUD_WIDTH)/zoom^+cam_x^),int(y/zoom^+cam_y^)
 target:=fog_unit_at_tile(&m.world,&m.assets,m.motions,m.alive,&m.fog,m.invisibility_ticks,online_seat if online_seat<8 else 0,tx,ty)
 if event.button.button==sdl.BUTTON_RIGHT && (build_page^>0 || build_mode^ || spell_mode^!=.NONE || order_mode^!=.NONE) {build_page^=0;build_mode^=false;spell_mode^=.NONE;order_mode^=.NONE;return false}
 if game_warcraft1_mouse_event(warcraft1_mouse,event,&m.world,zoom^,cam_x,cam_y,false) {return false}
 if event.button.button==sdl.BUTTON_LEFT {
  if online_seat<8 && hud_commands_owned(&m.world,m.alive,m.selected,online_seat) && spell_mode^!=.NONE {
   online_send_order(9,m.selected,target+1,tx,ty,u16(spell_mode^));spell_mode^=.NONE;return false
  }
  if online_seat<8 && order_mode^!=.NONE {
   command:u8=1
   switch order_mode^ {case .MOVE:command=1;case .ATTACK:command=2;case .HARVEST:command=4;case .REPAIR:command=5;case .ATTACK_GROUND:command=14;case .PATROL:command=15;case .DEMOLISH:command=17;case .UNLOAD:command=19;case .NONE:}
   moved:=false
   for selected,i in m.selected_flags {if selected && m.alive[i] && m.world.units[i].owner==u8(online_seat) {
    if command==1 && target>=0 && transport_kind(m.world.units[target].kind) && m.world.units[target].owner==u8(online_seat) && int(m.world.units[i].kind)<len(m.assets.rules) && m.assets.rules[m.world.units[i].kind].movement_class==0 && m.assets.rules[m.world.units[i].kind].flags&0x20==0 {online_send_order(18,i,target+1,tx,ty)}
    else {online_send_order(command,i,0 if command==1 || command==14 || command==15 || command==19 else target+1,tx,ty);if command==1 {moved=true}}
   }}
   if moved {move_feedback_start(m.assets.script,((x-HUD_WIDTH)/zoom^+cam_x^)*32,(y/zoom^+cam_y^)*32,sdl.GetTicks())}
   order_mode^=.NONE;return false
  }
  if build_mode^ && m.selected>=0 && online_seat<8 {
   kind,ok:=builder_building_kind(m.world.units[m.selected].kind,build_choice^)
   if ok {online_send_order(6,m.selected,int(kind),tx,ty)}
   build_mode^=false;build_page^=0;return false
  }
  // Targeting/placement was handled above; ordinary clicks are consumed by
  // online_selection_event and commit on release, supporting Shift and boxes.
 }
 if event.button.button==sdl.BUTTON_RIGHT && online_seat<8 {
  moved:=false
  for selected,i in m.selected_flags {
   if !selected || !m.alive[i] || int(m.world.units[i].owner)!=online_seat {continue}
   if target>=0 && transport_kind(m.world.units[target].kind) && m.world.units[target].owner==u8(online_seat) && int(m.world.units[i].kind)<len(m.assets.rules) && m.assets.rules[m.world.units[i].kind].movement_class==0 && m.assets.rules[m.world.units[i].kind].flags&0x20==0 {
    online_send_order(18,i,target+1,tx,ty)
   } else if hud_demolition_card_kind(m.world.units[i].kind) {
    relationship:u8=1
    if target>=0 {owner:=m.world.units[target].owner;relationship=0 if owner!=u8(online_seat) else 1;if owner<8 && m.world.arena_teams_configured && m.world.arena_teams[owner]==m.world.arena_teams[online_seat] {relationship=1}}
    hostile:=native_demolition_context_command(target>=0,relationship)==19
    online_send_order(17 if hostile else 1,i,target+1 if hostile else 0,tx,ty);if !hostile {moved=true}
   } else if target<0 && int(m.world.units[i].kind)<len(m.assets.rules) && native_wall_context_allowed(m.assets.rules[m.world.units[i].kind],projectile_goal_sqm_flags(&m.world,tx,ty)) {online_send_order(2,i,0,tx,ty)
   } else if target>=0 && (worker_kind(m.world.units[i].kind) && m.world.units[target].kind==92 || oil_tanker_kind(m.world.units[i].kind) && oil_platform_kind(m.world.units[target].kind)) {online_send_order(4,i,target+1,tx,ty)
   } else if target>=0 && m.world.units[target].owner!=u8(online_seat) {online_send_order(2,i,target+1,tx,ty)
   } else if m.tree_table_ok && worker_kind(m.world.units[i].kind) && native_forest_cell(&m.world,m.tree_table,tx,ty) {online_send_order(4,i,0,tx,ty)
   } else {online_send_order(1,i,0,tx,ty);moved=true}
  }
  if moved {move_feedback_start(m.assets.script,((x-HUD_WIDTH)/zoom^+cam_x^)*32,(y/zoom^+cam_y^)*32,sdl.GetTicks())}
 }
 return false
}
