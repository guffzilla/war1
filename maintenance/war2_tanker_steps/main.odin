package main
import "core:crypto/sha2"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

Snapshot :: struct {motion:[9]int,logical,goal:[2]int,order,queued,cargo:u8,target:int,occupied:[]int,issued:bool}
main :: proc() {
 context.allocator=context.temp_allocator
 if len(os.args)!=4 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.allocator);if err!=nil {os.exit(1)}
 trace:struct{source_sha256,script_sha256:string,cases:[]struct{kind,order,parent_kind:u8,modifier:i8,direction:int,command:string,parent,block:[2]int,initial:Snapshot,frames:[]Snapshot}}
 if json.unmarshal(raw,&trace)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=480 {os.exit(1)}
 script,se:=os.read_entire_file(os.args[2],context.allocator);if se!=nil {os.exit(1)}
 hash:sha2.Context_256;sha2.init_256(&hash);sha2.update(&hash,script);digest:[32]u8;sha2.final(&hash,digest[:])
 encoded:[64]u8;alphabet:="0123456789abcdef";for b,i in digest {encoded[2*i]=alphabet[b>>4];encoded[2*i+1]=alphabet[b&15]}
 if string(encoded[:])!=trace.script_sha256 {os.exit(1)}
 visits:=0
 for c,ci in trace.cases {
  rules:=make([]w.Unit_Rule,128);rules[c.kind]={kind=int(c.kind),flags=0x208,movement_class=2,footprint_w=1,footprint_h=1,max_hp=150}
  rules[c.parent_kind]={kind=int(c.parent_kind),flags=0x820 if c.order==23 else 0x1010020,footprint_w=3,footprint_h=3,max_hp=1000}
  units:=[4]w.Placed_Unit{{kind=c.kind,owner=0,x=12,y=12},{kind=c.parent_kind,owner=0,x=u16(c.parent[0]),y=u16(c.parent[1])},{kind=c.parent_kind,owner=0,x=24,y=24},{}}
  motions:=[4]w.Native_Motion{{x=12*32+16,y=12*32+16,direction=4},{x=i16(c.parent[0]*32+48),y=i16(c.parent[1]*32+48)},{x=24*32+48,y=24*32+48},{}}
  alive:=[4]bool{true,true,true,false};hp:=[4]int{150,1000,1000,150};orders:[4]w.Move_Order;attacks:[4]w.Attack_Order;builds:[4]w.Build_Order;construction:[4]w.Construction_State;tasks:[4]w.Harvest_Order;speed:=[4]int{int(c.modifier),0,0,0};selected:[4]bool;transport:[4]w.Transport_State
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
  motions[0].tanker_active=true;motions[0].tanker_x=12;motions[0].tanker_y=12
  w.match_tanker_commit_order(&m,0,c.order)
  for expected,ti in c.frames {
   if expected.issued {
    if c.command=="stop" {w.move_order_clear(&orders[0]);w.worker_harvest_cancel(&tasks[0]);motions[0].tanker_stop=true}
    else if c.command=="move" {route,ok:=w.player_point_move_route(&m.world,&m.assets,m.motions,m.alive,0,24,6);if !ok {os.exit(1)};w.move_order_clear(&orders[0]);orders[0]=route;w.worker_harvest_cancel(&tasks[0])}
    else if c.command=="resource" {if !start_resource(&m,c.order,2) {os.exit(1)}}
    else {
     units[3]={kind=c.kind,owner=0,x=u16(c.block[0]),y=u16(c.block[1])};motions[3]={x=i16(c.block[0]*32+16),y=i16(c.block[1]*32+16),state=3};alive[3]=true
     orders[3]={active=true,path=make([]w.Move_Point,1)};orders[3].path[0]={i16(c.block[0]+2),i16(c.block[1])}
    }
   }
   if !w.match_tick_tanker_navigation(&m,0) {fmt.eprintln("Driver declined",ci,ti);os.exit(1)}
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
   if motion!=expected.motion || ([2]int{x,y})!=expected.logical || code!=expected.order || queued!=expected.queued || tasks[0].cargo_flags!=expected.cargo || target!=expected.target || code!=2 && goal!=expected.goal || different {
    fmt.eprintln("Tanker update differs",ci,ti,c.command,c.order,c.direction,c.modifier,motion,expected,([2]int{x,y}),code,queued,target,goal,tasks[0],orders[0]);os.exit(1)
   }
   delete(sqm);delete(occupied)
  }
  w.move_order_clear(&orders[0])
 }
 fmt.printf("PASS 480 connected tanker approach/interruption/blocked sequences / %d updater visits, including logical occupancy and raw animation. Captures/supplied inputs documented in trace.\n",visits)
 check_target_loss(os.args[3],script,trace.script_sha256)
}

check_target_loss :: proc(path:string,script:[]u8,script_sha:string) {
 raw,err:=os.read_entire_file(path,context.allocator);if err!=nil {os.exit(1)}
 Loss_Frame :: struct {motion:[7]int,logical,pixels,goal:[2]int,order,queued,target,cargo:u8,oil:int}
 trace:struct{source_sha256,script_sha256:string,cases:[]struct{kind,old_kind,new_kind:u8,manual:bool,availability,moment:string,before,frames:[]Loss_Frame}}
 if json.unmarshal(raw,&trace)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || trace.script_sha256!=script_sha || len(trace.cases)!=96 {os.exit(1)}
 visits:=0
 for c,ci in trace.cases {
  rules:=make([]w.Unit_Rule,128);rules[c.kind]={kind=int(c.kind),flags=0x208,movement_class=2,footprint_w=1,footprint_h=1,max_hp=150}
  for kind in ([2]u8{c.old_kind,c.new_kind}) {rules[kind]={kind=int(kind),flags=0x1010020,footprint_w=3,footprint_h=3,max_hp=1000}}
  rules[86]={kind=86,flags=0x820,footprint_w=3,footprint_h=3,max_hp=1000}
  units:=[4]w.Placed_Unit{{kind=c.kind,owner=0,x=4,y=12},{kind=c.old_kind,owner=0,x=14,y=12},{kind=c.new_kind,owner=0,x=24,y=24},{kind=86,owner=0,x=8,y=24}}
  motions:=[4]w.Native_Motion{{x=4*32+16,y=12*32+16},{x=14*32+48,y=12*32+48},{x=24*32+48,y=24*32+48},{x=8*32+48,y=24*32+48}}
  alive:=[4]bool{true,true,c.availability!="absent",true};hp:=[4]int{150,1000,1000,1000};orders:[4]w.Move_Order;attacks:[4]w.Attack_Order;builds:[4]w.Build_Order;construction:[4]w.Construction_State;tasks:[4]w.Harvest_Order;speed:[4]int;selected:[4]bool;transport:[4]w.Transport_State
  if c.availability=="unfinished" {construction[2]={active=true,complete=false}}
  terrain,regions:=make([]u16,1024),make([]u16,1024);for &v in terrain {v=0x40};for &v in regions {v=0x4000}
  if c.availability=="other-region" {for y in 24..<27 {for x in 24..<27 {regions[y*32+x]=0x4001}}}
  masks:=[4]u16{0x9ce,0x200,0x903,0x901};movement:=[4]u16{0,6,10,10}
  m:=w.Match_State{world={width=32,height=32,units=units[:],terrain_flags=terrain,region_ids=regions},assets={rules=rules,script=script,movement_masks=masks[:],movement_flags=movement[:]},motions=motions[:],alive=alive[:],hit_points=hp[:],orders=orders[:],attacks=attacks[:],build_orders=builds[:],construction=construction[:],harvest_orders=tasks[:],speed_modifiers=speed[:],selected_flags=selected[:],selected=-1,transport=transport[:]}
  m.offline_relationships[0][0]=1;m.world.player_resources[0].oil=1000
  tasks[0]={source=.Oil,active=!c.manual,mine=-1 if c.manual else 3,cargo_flags=0x30 if c.manual else 0x38}
  if !w.start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,0) {os.exit(1)}
  motions[0].tanker_active=true;motions[0].tanker_x=4;motions[0].tanker_y=12;w.match_tanker_commit_order(&m,0,24)
  for group in 0..<2 {
   if group==1 {alive[1]=false;hp[1]=0}
   frames:=c.before if group==0 else c.frames
   for expected,ti in frames {
    if !w.match_tick_tanker_navigation(&m,0) {os.exit(1)};visits+=1
    a:=motions[0];motion:=[7]int{int(a.pc),int(a.flags),int(a.wait),int(a.state),int(a.frame),int(a.direction),int(a.sound)}
    x,y:=w.motion_tile_anchor(a,units[0],&m.assets);code:=a.tanker_order if a.tanker_active else 2
    target:=int(a.tanker_target)-1;target=max(0,target)
    if motion!=expected.motion || ([2]int{x,y})!=expected.logical || ([2]int{int(a.x)-16,int(a.y)-16})!=expected.pixels || code!=expected.order || target!=int(expected.target) || tasks[0].cargo_flags!=expected.cargo || m.world.player_resources[0].oil!=expected.oil || code!=2 && ([2]int{int(a.tanker_goal_x),int(a.tanker_goal_y)})!=expected.goal {
     fmt.eprintln("Target-loss update differs",ci,group,ti,motion,expected,a,tasks[0]);os.exit(1)
    }
   }
  }
  w.move_order_clear(&orders[0])
 }
 fmt.printf("PASS 96 connected target-loss sequences / %d updater visits with raw motion and logical reservation timing. Supplied removal/captures documented in trace.\n",visits)
}
