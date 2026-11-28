package main
import "core:crypto/sha2"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

Snapshot :: struct {motion:w.Native_Motion,logical:[2]int,cargo:u8,status:u16,order,queued:u8,goal:[2]int,oil,stock:int,count,parent_frame:u8,source_bit:u16,events:[]u32,remembered:[2]int,source_target,target:int}
main :: proc() {
 context.allocator=context.temp_allocator
 if len(os.args)!=3 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.allocator);if err!=nil {os.exit(1)}
 trace:struct{source_sha256,script_sha256:string,masks,movement:[4]u16,cases:[]struct{kind:u8,modifier:i8,role:string,parent_kind:u8,parent_flags:u32,resume,invalid,source_lost:bool,exit_terrain:string,start,parent:[2]int,initial:Snapshot,frames:[]Snapshot,command:string,gap:int}}
 if json.unmarshal(raw,&trace)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=96 {os.exit(1)}
 script,script_err:=os.read_entire_file(os.args[2],context.allocator);if script_err!=nil {os.exit(1)}
 hash:sha2.Context_256;sha2.init_256(&hash);sha2.update(&hash,script);digest:[32]u8;sha2.final(&hash,digest[:])
 encoded:[64]u8;alphabet:="0123456789abcdef";for byte,i in digest {encoded[2*i]=alphabet[byte>>4];encoded[2*i+1]=alphabet[byte&15]}
 if string(encoded[:])!=trace.script_sha256 {os.exit(1)}
 visits:=0
 for c,case_index in trace.cases {
  extracting:=c.role=="platform";other_kind:=u8(84 if extracting else 86)+c.kind-26
  rules:=make([]w.Unit_Rule,128)
  rules[c.kind]={kind=int(c.kind),flags=0x208,movement_class=2,footprint_w=1,footprint_h=1,max_hp=150}
  rules[c.parent_kind]={kind=int(c.parent_kind),flags=c.parent_flags,footprint_w=3,footprint_h=3,max_hp=1000}
  rules[other_kind]={kind=int(other_kind),flags=0x1010020 if extracting else 0x820,footprint_w=3,footprint_h=3,max_hp=1000}
  units:=[3]w.Placed_Unit{{kind=c.kind,owner=0,x=u16(c.start[0]),y=u16(c.start[1])},{kind=c.parent_kind,owner=0,x=u16(c.parent[0]),y=u16(c.parent[1])},{kind=other_kind,owner=0,x=24,y=24}}
  motions:=[3]w.Native_Motion{{x=i16(c.start[0]*32+16),y=i16(c.start[1]*32+16),state=2,direction=2},{x=i16(c.parent[0]*32+48),y=i16(c.parent[1]*32+48)},{x=24*32+48,y=24*32+48}}
  alive:=[3]bool{true,true,!extracting || c.resume};hp:=[3]int{150,1000,1000};orders:[3]w.Move_Order;attacks:[3]w.Attack_Order;builds:[3]w.Build_Order;construction:[3]w.Construction_State
  tasks:=[3]w.Harvest_Order{{active=true,source=.Oil,phase=.To_Mine if extracting else .To_Depot,mine=1 if extracting else 2,depot=-1 if extracting else 1,return_only=!extracting && !c.resume,cargo_flags=0 if extracting else 0x20|u8(8 if c.resume else 0)},{},{}}
  stock:=[3]int{0,20 if extracting else 0,0 if extracting else 20};captures:[3]int;selected:=[3]bool{true,false,false};raised:[3]bool;speed:=[3]int{int(c.modifier),0,0}
  terrain,regions:=make([]u16,1024),make([]u16,1024);for &v in terrain {v=0x40};for &v in regions {v=0x4000}
  m:=w.Match_State{world={width=32,height=32,units=units[:],terrain_flags=terrain,region_ids=regions},assets={script=script,rules=rules,movement_masks=trace.masks[:],movement_flags=trace.movement[:]},motions=motions[:],alive=alive[:],hit_points=hp[:],orders=orders[:],attacks=attacks[:],build_orders=builds[:],construction=construction[:],harvest_orders=tasks[:],gold_mine_stock=stock[:],capture_targets=captures[:],selected_flags=selected[:],selected=0,speed_modifiers=speed[:],raised_corpse_used=raised[:]}
  m.world.player_resources[0]={oil=1000}
  if c.source_lost {alive[2]=false;hp[2]=0}

  tasks[0]={source=.Oil,mine=2 if c.resume else -1,cargo_flags=0x38 if c.resume else 0x30}
  _=w.native_motion_start(script,&motions[0],c.kind,2)
  if c.command=="stop" {w.hud_stop_selection(&m.world,&m.assets,m.alive,selected[:],m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,captures[:],0)}
  else {route,ok:=w.player_point_move_route(&m.world,&m.assets,m.motions,m.alive,0,24,6);if !ok {os.exit(1)};orders[0]=route;w.worker_harvest_cancel(&tasks[0])}
  for expected,tick in c.frames {
   if tick==c.gap {if !w.start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,0) {fmt.eprintln("Return rejected",case_index);os.exit(1)}}
   w.match_advance_tanker_holds(&m);w.match_advance_oil_work(&m)
   if alive[0] && motions[0].tanker_hold==0 {
    if motions[0].mine_entry_stage!=0 {w.match_tick_oil_entry(&m,0)}
    else if !w.match_tick_tanker_navigation(&m,0) {_=w.match_navigation_script_tick(&m,0)}
   }
   w.match_sync_oil_platform_frames(&m);visits+=1
   actual:=motions[0];actual.x-=16;actual.y-=16;actual.mine_entry_stage=0;w.tanker_motion_clear(&actual)
   hidden:=w.match_oil_contained(&m,0)
   order:=u8(26 if hidden else 25 if motions[0].mine_entry_stage!=0 else motions[0].tanker_order if motions[0].tanker_active else 2)
   queued:=u8(2 if motions[0].tanker_stop else orders[0].native_order if orders[0].native_pending else 24 if tasks[0].oil_route_pending && tasks[0].phase==.To_Depot else 23 if tasks[0].oil_route_pending else 60)
   source:=tasks[0].mine if tasks[0].source==.Oil && tasks[0].mine>=0 else 0
   goal:=[2]int{int(motions[0].tanker_goal_x),int(motions[0].tanker_goal_y)}
   target:=int(motions[0].tanker_target)-1
   if orders[0].native_pending {goal={int(orders[0].native_goal_x),int(orders[0].native_goal_y)};target=int(orders[0].native_target)-1}
   if hidden || motions[0].mine_entry_stage!=0 || tasks[0].oil_route_pending {goal={int(tasks[0].oil_goal_x),int(tasks[0].oil_goal_y)};target=tasks[0].depot if tasks[0].phase==.To_Depot || tasks[0].phase==.Entering_Depot || tasks[0].phase==.Depositing else tasks[0].mine}
   if target<0 {target=0}
   compare_goal:=order!=2 || queued==23 || queued==24 || queued==3
   if actual!=expected.motion || ([2]int{int(units[0].x),int(units[0].y)})!=expected.logical || hidden!=(expected.status&8!=0) || tasks[0].cargo_flags!=expected.cargo || order!=expected.order || queued!=expected.queued || source!=expected.source_target || compare_goal && goal!=expected.goal || target!=expected.target || m.world.player_resources[0].oil!=expected.oil {
    fmt.eprintln("Oil memory differs",case_index,tick,c.role,c.resume,c.command,c.gap,actual,expected,tasks[0],motions[0],orders[0],source);os.exit(1)
   }
  }

 }
 fmt.printf("PASS 96 source-memory delivery/exit sequences / %d updater visits; captured callbacks and supplied arrival scope recorded in the trace\n",visits)
}
