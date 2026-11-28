package warcraft1

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import network "../../shared/network"
import maps "../../shared/maps"

// Private JSONL subprocess interface. Only the gateway may reach this pipe.
// Clients submit intentions; this process owns all mutable simulation state.
server_active_map_id: string
server_worker_mode: bool
server_known_tiles: [8][MAX_MAP_CELLS]u16
server_known_walls: [8][MAX_MAP_CELLS]f32
server_known_wall_owners: [8][MAX_MAP_CELLS]u8
server_known_flags: [8][MAX_MAP_CELLS]u16
server_known_roads: [8][MAX_MAP_CELLS]bool
Server_Sound :: struct {sequence: u64,id: int,x,y: f32,recipient: int,tick: u32}
server_sounds: [dynamic]Server_Sound
server_sound_sequence: u64
server_record_sound :: proc(id: int,x,y: f32) {
 if !server_worker_mode || id==0 {return}
 server_sound_sequence+=1
 if len(server_sounds)>=256 {ordered_remove(&server_sounds,0)}
 append(&server_sounds,Server_Sound{server_sound_sequence,id,x,y,-1,net_runtime.simulation_tick})
}
server_record_player_sound :: proc(id: int,owner: u8,x,y: f32) {
 server_record_sound(1000+id,x,y)
 if len(server_sounds)>0 {server_sounds[len(server_sounds)-1].recipient=int(owner)}
}
Server_Player :: struct {occupied,ready: bool, name: string, race,team: u8}
Server_Order :: struct {slot: u8, command: u8, flags: u16, entity: u32, x,y: i32, argument: u32}
Server_Request :: struct {
 op: string,
 map_id,map_path: string,
 players: [8]Server_Player,
 map_index: u32,speed,resources,army: u8,
 seed: u32,
 shared_vision: bool,
 snapshot: bool,
 orders: []Server_Order,
 surrenders: []u8,
}
Server_Entity :: struct {
 id: u32,
 category: string,
 kind: int,
 owner: u8,
 x,y,hp,max_hp,mana: f32,
 direction: u8,
 constructing: bool,
 frame: int,
 profile,order,suborder: u8,
 carried_gold,carried_wood: int,
 queue: []int,
 queue_time,build_remaining,build_duration,research_time,research_duration: f32,
 research: string,
 gold,death_phase: int,
 native_slot: u16,
 training_counter,research_counter: Native_Production,
}
Server_Projectile :: struct {x,y: f32,kind,direction,frame,flags,effect_ticks: int,effect: bool}
Server_View :: struct {
 width,height: int,
 slot: u8,
 gold,wood: int,
 fog: []u8,
 visible: []bool,
 tiles: []u16,
 entities: [dynamic]Server_Entity,
 upgrades: [10]u8,
 walls: []f32,
 wall_owners: []u8,
 food_used,food_limit: int,
 projectiles: [dynamic]Server_Projectile,
 sounds: [dynamic]Server_Sound,
 flags: []u16,
 roads: []bool,
 elapsed: f32,
 score,gold_harvested,wood_harvested,units_lost,buildings_lost: int,
}
Server_Map :: struct {id,name,path,format: string,index: int,slots,start_slots: [8]bool,races: [8]u8,preview: maps.Strategic_Preview}
Server_Response :: struct {
 map_id: string,
 maps: [dynamic]Server_Map,
 ok: bool,
 error: string,
 protocol,tick,next_ms: int,
 layout: string,
 game_id,content_profile,simulation_id: string,
 finished: bool,
 winner_team: int,
 teams_alive: [8]bool,
 teams_status: bool,
 accepted: [dynamic]bool,
 views: [dynamic]Server_View,
 observer_view: ^Server_View `json:"-"`,
}

server_respond :: proc(incoming: Server_Response) {
 response:=incoming
 response.map_id=server_active_map_id
 response.game_id=network.WARCRAFT1;response.protocol=network.PROTOCOL;response.content_profile=installation_profile_id;response.simulation_id=installation_simulation_id
 bytes,err:=json.marshal(response,allocator=context.temp_allocator)
 if err!=nil {fmt.eprintln("Worker response serialization failed:",err);fmt.println("@arena {\"ok\":false,\"error\":\"serialization failed\"}");return}
 if response.observer_view != nil {
  observer,observer_err:=json.marshal(response.observer_view^,allocator=context.temp_allocator)
  if observer_err!=nil {fmt.eprintln("Observer view serialization failed:",observer_err);fmt.println("@arena {\"ok\":false,\"error\":\"serialization failed\"}");return}
  fmt.printf("@arena %s,\"observer_view\":%s}\n",string(bytes[:len(bytes)-1]),string(observer))
 } else {fmt.printf("@arena %s\n",string(bytes))}
}

server_view :: proc(slot: u8,observer: bool=false) -> Server_View {
 v:=Server_View{slot=slot,gold=team_gold[slot],wood=team_wood[slot],width=MAP_W,height=MAP_H}
 cells:=MAP_W*MAP_H
 v.fog=make([]u8,cells,context.temp_allocator);copy(v.fog,net_fog[slot][:cells])
 v.visible=make([]bool,cells,context.temp_allocator);v.tiles=make([]u16,cells,context.temp_allocator)
 v.walls=make([]f32,cells,context.temp_allocator);v.wall_owners=make([]u8,cells,context.temp_allocator)
 v.flags=make([]u16,cells,context.temp_allocator);v.roads=make([]bool,cells,context.temp_allocator)
 v.elapsed=mission_elapsed
 v.score=team_score[slot];v.gold_harvested=team_gold_harvested[slot];v.wood_harvested=team_wood_harvested[slot];v.units_lost=native_score_units_lost[slot];v.buildings_lost=native_score_buildings_lost[slot]
 v.food_used=network_population_used(slot);v.food_limit=network_population_limit(slot)
 for i in 0..<10 {v.upgrades[i]=current_scenario.upgrades[i][slot]}
 v.entities=make([dynamic]Server_Entity,0,200,context.temp_allocator)
 for cell in 0..<MAP_W*MAP_H {
  v.visible[cell]=observer || net_owner_sees(slot,cell)
  if observer {
   v.fog[cell]=0;v.tiles[cell]=terrain_tiles[cell];v.walls[cell]=wall_health[cell]
   v.wall_owners[cell]=net_wall_owner[cell];v.flags[cell]=terrain_flags[cell];v.roads[cell]=road_cells[cell]
   continue
  }
  // Remember terrain as last observed, including walls and chopped trees.
  if v.visible[cell] {server_known_tiles[slot][cell]=terrain_tiles[cell];server_known_walls[slot][cell]=wall_health[cell];server_known_wall_owners[slot][cell]=net_wall_owner[cell];server_known_flags[slot][cell]=terrain_flags[cell];server_known_roads[slot][cell]=road_cells[cell]}
  v.tiles[cell]=server_known_tiles[slot][cell]
  v.walls[cell]=server_known_walls[slot][cell];v.wall_owners[cell]=server_known_wall_owners[slot][cell]
  v.flags[cell]=server_known_flags[slot][cell];v.roads[cell]=server_known_roads[slot][cell]
 }
 for u in units {
  if (!native_unit_alive(u) && (u.death_hidden || u.death_phase>=3)) || unit_is_contained(u) || u.native_ai_reserved {continue}
  cell:=clamp(int(u.y),0,MAP_H-1)*MAP_W+clamp(int(u.x),0,MAP_W-1)
  own:=u.team==slot
  if !observer && !own && (!v.visible[cell] || u.invisible_seconds>0) {continue}
  append(&v.entities,Server_Entity{id=u.entity_id,category="unit",kind=u.kind,owner=u.team,x=u.x,y=u.y,hp=u.health,max_hp=u.max_health,mana=u.mana if own else 0,direction=u.direction,frame=native_unit_animation_state(u).frame,profile=u.native_command_profile,order=u.native_callback_order,suborder=u.native_callback_suborder,carried_gold=u.carried_gold if own else 0,carried_wood=u.carried_wood if own else 0,death_phase=u.death_phase,native_slot=u.native_slot})
 }
 for b in buildings {
  if b.health<=0 && b.death.phase>=2 || b.native_ai_reserved {continue}
  seen:=observer || b.team==slot
  for y in int(b.y)..<min(MAP_H,int(b.y)+building_height(b)) {for x in int(b.x)..<min(MAP_W,int(b.x)+b.footprint) {if x>=0 && y>=0 && v.visible[y*MAP_W+x] {seen=true}}}
  if seen {
   entity:=Server_Entity{id=b.entity_id,category="building",kind=b.kind,owner=b.team,x=b.x,y=b.y,hp=b.health,max_hp=b.max_health,constructing=b.constructing,build_remaining=b.build_remaining,build_duration=b.build_duration,native_slot=b.native_slot}
   entity.death_phase=b.death.phase;entity.frame=b.death.script.frame
   if b.team==slot {entity.queue=b.queue[:];entity.queue_time=b.queue_time;entity.research=b.research;entity.research_time=b.research_time;entity.research_duration=b.research_duration;entity.training_counter=b.training_counter;entity.research_counter=b.research_counter}
   append(&v.entities,entity)
  }
 }
 for m in mines {
  if m.health<=0 {continue}
  seen:=false
  for y in int(m.y)..<min(MAP_H,int(m.y)+3) {for x in int(m.x)..<min(MAP_W,int(m.x)+3) {if x>=0 && y>=0 && v.visible[y*MAP_W+x] {seen=true}}}
  if seen {append(&v.entities,Server_Entity{id=m.entity_id,category="mine",kind=50,owner=m.team,x=m.x,y=m.y,hp=m.health,max_hp=m.max_health,gold=m.gold,native_slot=m.native_slot})}
 }
 v.projectiles=make([dynamic]Server_Projectile,0,100,context.temp_allocator)
 for p in projectiles {if p.active && (p.kind==5 || p.kind==6 || p.x>=0 && p.y>=0 && p.x<f32(MAP_W) && p.y<f32(MAP_H) && v.visible[int(p.y)*MAP_W+int(p.x)]) {
  frame:=p.effect_animation.frame if p.effect else p.native.animation.frame
  append(&v.projectiles,Server_Projectile{p.x,p.y,p.kind if p.effect else p.native.kind,p.direction,frame,p.native.flags,p.effect_ticks,p.effect})
 }}
 v.sounds=make([dynamic]Server_Sound,0,len(server_sounds),context.temp_allocator)
 for sound in server_sounds {if net_runtime.simulation_tick-sound.tick<=20 && (sound.recipient==int(slot) || sound.recipient<0 && sound.x>=0 && sound.y>=0 && sound.x<f32(MAP_W) && sound.y<f32(MAP_H) && v.visible[int(sound.y)*MAP_W+int(sound.x)]) {append(&v.sounds,sound)}}
 return v
}

server_handle_request :: proc(request: Server_Request,started: ^bool) -> Server_Response {
 response:=Server_Response{game_id=network.WARCRAFT1,protocol=network.PROTOCOL,ok=true,winner_team=-1}
 if request.op=="info" {response.maps=server_map_catalog();return response}
 if request.op=="map_info" {m,error:=server_custom_map_info(request.map_path,26);if error!="" {return {error=error}};append(&response.maps,m);return response}
 if request.op=="start" {
  if started^ {return {error="match already started"}}
  if request.map_index<5 || request.map_index>=4096 || request.speed>6 || request.resources>2 || request.army>2 {return {error="invalid settings"}}
  count:=0;teams: [8]bool
  net_lobby={map_index=u8(request.map_index) if request.map_index<26 else 5,speed=request.speed,resources=request.resources,army=request.army,seed=request.seed,shared_vision=request.shared_vision,match_started=true,loading=true}
  for p,i in request.players {
   if p.race>1 || p.team>=8 {return {error="invalid player"}}
   if p.occupied {count+=1;teams[p.team]=true}
   net_lobby.players[i]={occupied=p.occupied,ready=p.occupied,race=p.race,team=p.team}
   net_buffer_set(net_lobby.players[i].name[:],p.name)
  }
  opposing:=0;for team in teams {if team {opposing+=1}}
  if count<2 || opposing<2 {return {error="need at least two opposing players"}}
  net_session_active=true;net_reset_fog();game_speed=int(request.speed)
  net_runtime.pending=make([dynamic]Net_Packet)
  path:=custom_map_path_for_index(int(request.map_index))
  if request.map_index>=26 {
   path=request.map_path
   if path=="" {for m in server_custom_map_catalog() {if m.id==request.map_id {path=m.path;break}}}
   m,error:=server_custom_map_info(path,int(request.map_index));if error!="" || m.id!=request.map_id {return {error="Selected authored map is unavailable or changed."}}
   for p,slot in request.players {if p.occupied && !m.slots[slot] {return {error="Authored map does not support this player slot."}}}
   server_active_map_id=strings.clone(m.id)
  }
  if !open_mission(0,int(request.map_index)+1,path) {return {error=campaign_error}}
  net_lobby.loading=false;network_active=true
  for owner in 0..<NET_MAX_PLAYERS {team_score[owner]=300}
  update_visibility();started^=true
 } else if request.op=="tick" {
  if !started^ || mission_result!=0 {return {error="match is not running"}}
  for slot in request.surrenders {
   if slot>=8 || !net_lobby.players[slot].occupied {return {error="invalid surrendered player"}}
   for &u in units {if u.team==slot {u.health=0;u.native_zero_health_active=false}}
   for &b,index in buildings {if b.team==slot && b.health>0 {b.health=0;begin_native_building_death(index)}}
   world_revision+=1
  }
  if len(request.orders)>96 {return {error="too many orders"}}
  response.accepted=make([dynamic]bool,0,len(request.orders),context.temp_allocator)
  // Validate against server state in arrival order. Applying each order here
  // means later orders observe any resource debit from preceding orders.
  for order in request.orders {
   valid:=order.slot<8 && net_lobby.players[order.slot].occupied && order.command>=1 && order.command<=15 && order.flags&~NET_COMMAND_FLAGS_MASK==0
   packet:=Net_Packet{kind=.Command,player=order.slot,command=Net_Command_Kind(order.command),flags=order.flags,entity=order.entity,x=order.x,y=order.y,argument=order.argument}
   if valid {valid=net_command_valid(packet)}
   if valid {valid=net_apply_command(packet)}
   append(&response.accepted,valid)
  }
  game_tick_phase=1-game_tick_phase
  update_simulation(ANIMATION_TICK)
 } else {return {error="unknown operation"}}
 response.tick=int(net_runtime.simulation_tick)
 response.next_ms=ORIGINAL_SPEED_MS[game_speed][game_tick_phase&1]
 response.layout=current_scenario.layout
 response.finished=mission_result!=0
 response.teams_status=true
 for u in units {if u.team<8 && net_lobby.players[u.team].occupied && native_unit_alive(u) {response.teams_alive[net_lobby.players[u.team].team]=true}}
 for b in buildings {if b.team<8 && net_lobby.players[b.team].occupied && b.health>0 {response.teams_alive[net_lobby.players[b.team].team]=true}}
 if response.finished {
  for present,team in response.teams_alive {if present {response.winner_team=team}}
 }
 if request.op=="start" || request.snapshot || mission_result!=0 {
  response.views=make([dynamic]Server_View,0,8,context.temp_allocator)
  for p,slot in net_lobby.players {if p.occupied {append(&response.views,server_view(u8(slot)))}}
  response.observer_view=new(Server_View,context.temp_allocator)
  response.observer_view^=server_view(0,true)
 }
 return response
}

run_server_worker :: proc() {
 init_campaign_texts()
 load_animation_script()
 if len(animation_script)<112 {server_respond({error="animation script unavailable"});return}
 started:=false
 line:=make([dynamic]u8,0,65536)
 defer delete(line)
 for {
  buffer: [8192]u8
  n,err:=os.read(os.stdin,buffer[:])
  if n==0 || err!=nil {return}
  for ch in buffer[:n] {
   if ch!='\n' {
    if len(line)>=65536 {return}
    append(&line,ch);continue
   }
   request: Server_Request
   if json.unmarshal(line[:],&request,allocator=context.temp_allocator)!=nil {server_respond({error="invalid request"})
   } else {server_respond(server_handle_request(request,&started))}
   clear(&line);free_all(context.temp_allocator)
  }
 }
}
