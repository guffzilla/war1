package warcraft1

import "core:fmt"
import "core:os"

// Multiplayer uses the selected original terrain, with deterministic start
// placements for the occupied lobby seats. It does not use campaign armies.
make_lobby_scenario :: proc(path: string,number: int) -> (Scenario,string) {
 old_width,old_height:=MAP_W,MAP_H;MAP_W,MAP_H=64,64;defer {MAP_W,MAP_H=old_width,old_height}
 saved_counts:=custom_army_counts;custom_army_counts={}
 seed:=net_lobby.seed
 net_reading_legacy_map=true
 s,err:=make_custom_scenario(path,0,1,number,&seed)
 net_reading_legacy_map=false
 custom_army_counts=saved_counts
 if err!="" {return s,err}
 flags,read_err:=os.read_entire_file(fmt.tprintf("%sart/bgs/%s.vcm",DATA_DIR,s.layout),context.allocator)
 if read_err!=nil {release_scenario(&s);return {},"Cannot load multiplayer terrain flags"}
 defer delete(flags)
 // Preserve neutral resource placements and their seeded mine reserves.
 index:=0
 for index<len(s.entities) {if s.entities[index].kind!=50 {ordered_remove(&s.entities,index)} else {s.entities[index].owner=native_neutral_owner();index+=1}}
 clear(&s.roads);clear(&s.walls)
 s.control_types={2,2,2,2,2,2,2,2,2};s.allowed=0xffffffff;s.objective_flags=1;s.upgrades={}
 corners:=[NET_MAX_PLAYERS][2]int{{5,5},{49,49},{49,5},{5,49},{27,5},{27,49},{5,27},{49,27}}
 for p,slot in net_lobby.players {
  if !p.occupied {s.gold[slot],s.wood[slot]=0,0;continue}
  s.control_types[slot]=0
  resources:=[3][2]int{{500,250},{1000,500},{2500,1500}}
  s.gold[slot],s.wood[slot]=resources[net_lobby.resources].x,resources[net_lobby.resources].y
  // Scan in deterministic distance/map order. Check actual hall/farm/road
  // footprints and enough army cells, so scattered trees do not reject an
  // otherwise usable start area on the original two-player terrain.
  best:=[2]int{};distance:=100000;found:=false
  for y in 2..<53 {for x in 2..<52 {
   d:=abs(x-corners[slot].x)+abs(y-corners[slot].y)
   if d>=distance {continue}
   open:=true;army_cells:=0
   for yy in y..<y+9 {for xx in x..<x+11 {
    required:=xx<x+3 && yy<y+3 || yy==y+3 && xx<x+9
    for farm in 0..=int(net_lobby.army) {
     fx:=x+4+farm*2
     if xx>=fx && xx<fx+2 && yy<y+2 {required=true}
    }
    clear:=custom_entity_cell_open(s.entities[:],flags,s.walls[:],xx,yy,0)
    if required && !clear {open=false;break}
    if clear && !required && yy>=y+4 {army_cells+=1}
   };if !open {break}}
   if !open || army_cells<3+int(net_lobby.army)*4 {continue}
   for e in s.entities {if e.kind>=32 && e.kind<50 && abs(e.x-f32(x))+abs(e.y-f32(y))<18 {open=false;break}}
   if open {best={x,y};distance=d;found=true}
  }}
  if !found {release_scenario(&s);return {},"This map has no clear start area for every player; choose another map or seed"}
  hall:=Scenario_Entity{x=f32(best.x),y=f32(best.y),kind=40+int(p.race),owner=u8(slot)}
  custom_initialize_entity(&hall,0);append(&s.entities,hall)
  for farm in 0..=int(net_lobby.army) {
   e:=Scenario_Entity{x=f32(best.x+4+farm*2),y=f32(best.y),kind=32+int(p.race),owner=u8(slot)}
   custom_initialize_entity(&e,0);append(&s.entities,e)
  }
  append(&s.roads,Scenario_Line{x1=best.x,y1=best.y+3,x2=best.x+8,y2=best.y+3,owner=u8(slot)})
  for worker in 0..<3+int(net_lobby.army)*2 {
   x,y,ok:=custom_spawn_tile(s.entities[:],flags,s.walls[:],f32(best.x+2),f32(best.y+4))
   if !ok {release_scenario(&s);return {},"Cannot place the starting workers"}
   e:=Scenario_Entity{x=x,y=y,kind=2+int(p.race),owner=u8(slot)};custom_initialize_entity(&e,0);append(&s.entities,e)
  }
  for fighter in 0..<int(net_lobby.army)*2 {
   x,y,ok:=custom_spawn_tile(s.entities[:],flags,s.walls[:],f32(best.x+2),f32(best.y+4))
   if !ok {release_scenario(&s);return {},"Cannot place the starting army"}
   e:=Scenario_Entity{x=x,y=y,kind=int(p.race),owner=u8(slot)};custom_initialize_entity(&e,0);append(&s.entities,e)
  }
 }
 s.startup_random_state=custom_map_rng_state
 return s,""
}

// Four independent owner fields are needed even when the lobby is a 2v2.
// Allies can share sight, but never gain control of each other's entities.
net_fog: [NET_MAX_PLAYERS][MAX_MAP_CELLS]u8
net_vision: [NET_MAX_PLAYERS][MAX_MAP_CELLS]bool
net_wall_owner,net_road_owner: [MAX_MAP_CELLS]u8
net_reset_fog :: proc() {for &owner in net_wall_owner {owner=255};for &owner in net_road_owner {owner=255};for &field in net_fog {for &state in field {state=10}};net_vision={}}
net_owner_sees :: proc(owner: u8,cell: int) -> bool {
 if owner>=NET_MAX_PLAYERS || cell<0 || cell>=MAP_W*MAP_H {return false}
 if net_vision[owner][cell] {return true}
 if net_lobby.shared_vision {for slot in 0..<NET_MAX_PLAYERS {if net_teams_allied(owner,u8(slot)) && net_vision[slot][cell] {return true}}}
 return false
}
net_stamp_vision :: proc(owner: u8,kind: int,center: [2]int) {
 if owner>=NET_MAX_PLAYERS || kind<0 || kind>=len(NATIVE_VISION_KIND_SIZE) {return}
 size:=int(NATIVE_VISION_KIND_SIZE[kind]);shape:=native_vision_shape_index(size)
 if shape<0 {return}
 for row in 0..<size {for col in 0..<size {
  state:=NATIVE_FOG_STENCILS[shape][row][col]
  x,y:=center.x-size/2+col,center.y-size/2+row
  if state==10 || x<0 || y<0 || x>=MAP_W || y>=MAP_H {continue}
  cell:=y*MAP_W+x
  for seat in 0..<NET_MAX_PLAYERS {
   if seat!=int(owner) && !(net_lobby.shared_vision && net_teams_allied(owner,u8(seat))) {continue}
   old:=net_fog[seat][cell]
   net_fog[seat][cell]=NATIVE_FOG_COMBINE[old][state]
   net_vision[seat][cell]=true
  }
 }}
}
net_update_visibility :: proc() {
 net_vision={}
 for u in units {if native_unit_alive(u) && !u.native_ai_reserved && u.team<NET_MAX_PLAYERS {
  net_stamp_vision(u.team,0 if u.native_callback_order==3 else u.kind,unit_ground_point(u))
 }}
 for b in buildings {if b.health>0 && !b.native_ai_reserved && b.team<NET_MAX_PLAYERS {net_stamp_vision(b.team,b.kind,{int(b.x)+b.footprint/2,int(b.y)+building_height(b)/2})}}
 visible={};explored={}
 for cell in 0..<MAP_W*MAP_H {
  explored[cell]=net_fog[local_player_team][cell]!=10
  visible[cell]=net_owner_sees(local_player_team,cell)
 }
}
net_setup_hash :: proc(s: Scenario) -> u32 {
 hash:u32=2166136261
 for value in s.layout {hash=(hash~u32(value))*16777619}
 hash=(hash~s.startup_random_state)*16777619
 for i in 0..<NET_MAX_PLAYERS {hash=(hash~u32(s.gold[i]))*16777619;hash=(hash~u32(s.wood[i]))*16777619}
 for e in s.entities {
  values:=[7]u32{u32(e.x),u32(e.y),u32(e.kind),u32(e.owner),u32(e.gold),u32(e.direction),u32(e.startup_delay)}
  for value in values {hash=(hash~value)*16777619}
 }
 for ext in ([2]string{"vcm","vmp"}) {
  bytes,err:=os.read_entire_file(fmt.tprintf("%sart/bgs/%s.%s",DATA_DIR,s.layout,ext),context.temp_allocator)
  if err!=nil {return 0}
  for b in bytes {hash=(hash~u32(b))*16777619}
 }
 return hash
}

net_enemy_wall :: proc(owner: u8,cell: int) -> bool {
 if cell<0 || cell>=MAP_W*MAP_H || wall_health[cell]<=0 {return false}
 other:=net_wall_owner[cell]
 return other>=NET_MAX_PLAYERS || !net_teams_allied(owner,other)
}
