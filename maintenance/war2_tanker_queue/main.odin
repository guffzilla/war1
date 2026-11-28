package main
import "core:crypto/sha2"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

Snapshot :: struct {motion:[9]int,logical,goal:[2]int,order,queued,cargo:u8,target:int,occupied:[]int,issued:bool}
main :: proc() {
 context.allocator=context.temp_allocator
 if len(os.args)!=3 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.allocator);if err!=nil {os.exit(1)}
 trace:struct{source_sha256,script_sha256:string,cases:[]struct{kind,order,parent_kind:u8,modifier:i8,wait:u8,first,second:string,gap:int,initial:Snapshot,frames:[]Snapshot}}
 if json.unmarshal(raw,&trace)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=1728 {os.exit(1)}
 script,se:=os.read_entire_file(os.args[2],context.allocator);if se!=nil {os.exit(1)}
 hash:sha2.Context_256;sha2.init_256(&hash);sha2.update(&hash,script);digest:[32]u8;sha2.final(&hash,digest[:])
 encoded:[64]u8;alphabet:="0123456789abcdef";for b,i in digest {encoded[2*i]=alphabet[b>>4];encoded[2*i+1]=alphabet[b&15]}
 if string(encoded[:])!=trace.script_sha256 {os.exit(1)}
 visits:=0
 for c,ci in trace.cases {
  rules:=make([]w.Unit_Rule,128);rules[c.kind]={kind=int(c.kind),flags=0x208,movement_class=2,footprint_w=1,footprint_h=1,max_hp=150}
  rules[c.parent_kind]={kind=int(c.parent_kind),flags=0x820 if c.order==23 else 0x1010020,footprint_w=3,footprint_h=3,max_hp=1000}
  units:=[4]w.Placed_Unit{{kind=c.kind,owner=0,x=12,y=12},{kind=c.parent_kind,owner=0,x=20,y=12},{kind=c.parent_kind,owner=0,x=24,y=24},{}}
  motions:=[4]w.Native_Motion{{x=12*32+16,y=12*32+16,direction=4},{x=20*32+48,y=12*32+48},{x=24*32+48,y=24*32+48},{}}
  alive:=[4]bool{true,true,true,false};hp:=[4]int{150,1000,1000,150};orders:[4]w.Move_Order;attacks:[4]w.Attack_Order;builds:[4]w.Build_Order;construction:[4]w.Construction_State;tasks:[4]w.Harvest_Order;speed:=[4]int{int(c.modifier),0,0,0};captures:[4]int;selected:=[4]bool{true,false,false,false};transport:[4]w.Transport_State
  terrain,regions:=make([]u16,1024),make([]u16,1024);for &v in terrain {v=0x40};for &v in regions {v=0x4000}
  masks:=[4]u16{0x9ce,0x200,0x903,0x901};movement:=[4]u16{0,6,10,10}
  m:=w.Match_State{world={width=32,height=32,units=units[:],terrain_flags=terrain,region_ids=regions},assets={rules=rules,script=script,movement_masks=masks[:],movement_flags=movement[:]},motions=motions[:],alive=alive[:],hit_points=hp[:],orders=orders[:],attacks=attacks[:],build_orders=builds[:],construction=construction[:],harvest_orders=tasks[:],speed_modifiers=speed[:],selected_flags=selected[:],selected=-1,transport=transport[:]}
  m.offline_relationships[0][0]=1
  start_resource :: proc(m:^w.Match_State,order:u8,target:int) -> bool {
   if order==23 {return w.start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,0,target)}
   return w.start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,0)
  }
  if c.order==24 {tasks[0]={source=.Oil,cargo_flags=0x30}}
  if !start_resource(&m,c.order,1) {os.exit(1)}
  _=w.native_motion_start(script,&motions[0],c.kind,2);motions[0].wait=c.wait
  issue :: proc(m:^w.Match_State,code:u8,command:string) {
   if command=="stop" {flags:=[4]bool{true,false,false,false};capture:[4]int;_=w.hud_stop_selection(&m.world,&m.assets,m.alive,flags[:],m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,capture[:],0,m.transport)}
   else if command=="move" {route,ok:=w.player_point_move_route(&m.world,&m.assets,m.motions,m.alive,0,24,6);if !ok {os.exit(1)};w.move_order_clear(&m.orders[0]);m.orders[0]=route;w.worker_harvest_cancel(&m.harvest_orders[0])}
   else if command=="resource" {if !start_resource(m,code,2) {os.exit(1)}}
  }
  for expected,ti in c.frames {
   if ti==0 {issue(&m,c.order,c.first)}
   if ti==c.gap {issue(&m,c.order,c.second)}
   if !w.match_tick_tanker_navigation(&m,0) {_=w.match_navigation_script_tick(&m,0)}
   visits+=1
   a:=motions[0]
   motion:=[9]int{int(a.x)-16,int(a.y)-16,int(a.pc),int(a.flags),int(a.wait),int(a.state),int(a.frame),int(a.direction),int(a.sound)}
   x,y:=w.motion_tile_anchor(a,units[0],&m.assets)
   code:=u8(25 if a.mine_entry_stage!=0 else a.tanker_order if a.tanker_active else 2)
   queued:=u8(2 if a.tanker_stop else orders[0].native_order if orders[0].native_pending else 60)
   target:=int(a.tanker_target)-1
   if code==25 {target=tasks[0].mine if c.order==23 else tasks[0].depot}
   target=target if target>=0 else 0
   goal:=[2]int{int(a.tanker_goal_x),int(a.tanker_goal_y)}
   if code==25 {goal={int(tasks[0].oil_goal_x),int(tasks[0].oil_goal_y)}}
   sqm:=w.movement_live_sqm(&m.world,&m.assets,m.motions,m.alive);occupied:=make([dynamic]int)
   for v,i in sqm {if v&0x100!=0 {append(&occupied,i)}}
   different:=len(occupied)!=len(expected.occupied);if !different {for v,i in occupied {if v!=expected.occupied[i] {different=true;break}}}
   if motion!=expected.motion || ([2]int{x,y})!=expected.logical || code!=expected.order || queued!=expected.queued || tasks[0].cargo_flags!=expected.cargo || target!=expected.target || (code!=2 || queued==3 || queued==23 || queued==24) && goal!=expected.goal || different {
    fmt.eprintln("Tanker update differs",ci,ti,c.first,c.second,c.gap,c.wait,c.order,c.modifier,motion,expected,([2]int{x,y}),code,queued,target,goal,tasks[0],orders[0]);os.exit(1)
   }
   delete(sqm);delete(occupied)
  }
  w.move_order_clear(&orders[0])
 }
 fmt.printf("PASS 1728 initial/repeated queue sequences / %d original updater visits; captures and supplied idle waits documented in trace.\n",visits)
}
