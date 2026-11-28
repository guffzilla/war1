package main
import "core:crypto/sha2"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

Snapshot :: struct {motion:w.Native_Motion,logical:[2]int,cargo:u8,status:u16,order,queued:u8,goal:[2]int,gold,lumber:int,source_bit:u16,events:[]u32}
main :: proc() {
 context.allocator=context.temp_allocator
 if len(os.args)!=3 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.allocator);if err!=nil {os.exit(1)}
 trace:struct{source_sha256,script_sha256:string,masks,movement:[4]u16,cases:[]struct{kind:u8,modifier:i8,variant:string,depot_kind:u8,depot_flags:u32,resume,blocked:bool,start,depot:[2]int,invalidation:string,initial:Snapshot,frames:[]Snapshot}}
 if json.unmarshal(raw,&trace)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=168 {os.exit(1)}
 script,script_err:=os.read_entire_file(os.args[2],context.allocator);if script_err!=nil {os.exit(1)}
 hash:sha2.Context_256;sha2.init_256(&hash);sha2.update(&hash,script);digest:[32]u8;sha2.final(&hash,digest[:])
 encoded:[64]u8;alphabet:="0123456789abcdef";for byte,i in digest {encoded[2*i]=alphabet[byte>>4];encoded[2*i+1]=alphabet[byte&15]}
 if string(encoded[:])!=trace.script_sha256 {os.exit(1)}
 visits:=0
 for c,case_index in trace.cases {
  lumber:=c.variant!="gold-town";mill:=c.variant=="lumber-mill";size:=3 if mill else 4
  rules:=make([]w.Unit_Rule,128)
  rules[c.kind]={kind=int(c.kind),flags=0x8080101,footprint_w=1,footprint_h=1,max_hp=30}
  rules[c.depot_kind]={kind=int(c.depot_kind),flags=c.depot_flags,footprint_w=size,footprint_h=size,max_hp=1000}
  rules[92]={kind=92,flags=0x400020,footprint_w=3,footprint_h=3,max_hp=1000}
  units:=[3]w.Placed_Unit{{kind=c.kind,owner=0,x=u16(c.start[0]),y=u16(c.start[1])},{kind=c.depot_kind,owner=0,x=u16(c.depot[0]),y=u16(c.depot[1])},{kind=92,owner=15,x=24,y=24}}
  motions:=[3]w.Native_Motion{{x=i16(c.start[0]*32+16),y=i16(c.start[1]*32+16),state=2,direction=2},{x=i16(c.depot[0]*32+size*16),y=i16(c.depot[1]*32+size*16)},{x=24*32+48,y=24*32+48}}
  alive:=[3]bool{true,true,!lumber};hp:=[3]int{30,1000,1000};orders:[3]w.Move_Order;attacks:[3]w.Attack_Order;builds:[3]w.Build_Order;construction:[3]w.Construction_State
  tasks:=[3]w.Harvest_Order{{active=true,source=.Lumber if lumber else .Gold,phase=.To_Depot,mine=24*32+24 if lumber else 2,depot=1,return_only=!c.resume,cargo_flags=0x60 if lumber else 0xa0},{},{}}
  stock:=[3]int{0,0,20};selected:=[3]bool{true,false,false};raised:[3]bool;speed:=[3]int{int(c.modifier),0,0}
  terrain,regions:=make([]u16,1024),make([]u16,1024);for &v in terrain {v=1};for &v in regions {v=0x4000}
  if lumber {terrain[24*32+24]=0x81}
  m:=w.Match_State{world={width=32,height=32,units=units[:],terrain_flags=terrain,region_ids=regions},assets={script=script,rules=rules,movement_masks=trace.masks[:],movement_flags=trace.movement[:]},motions=motions[:],alive=alive[:],hit_points=hp[:],orders=orders[:],attacks=attacks[:],build_orders=builds[:],construction=construction[:],harvest_orders=tasks[:],gold_mine_stock=stock[:],selected_flags=selected[:],selected=0,speed_modifiers=speed[:],raised_corpse_used=raised[:]}
  m.world.player_resources[0]={gold=1000,lumber=1000}
  w.match_commit_depot_entries(&m)
  initial:=motions[0];initial.x-=16;initial.y-=16;initial.mine_entry_stage=0
  if initial!=c.initial.motion || tasks[0].cargo_flags!=c.initial.cargo || m.selected!=-1 || selected[0] {fmt.eprintln("Depot admission differs",case_index,initial,c.initial,tasks[0]);os.exit(1)}
  if c.invalidation=="before" {tasks[0].depot=-1}
  invalidated,was_hidden:=false,false
  for expected,tick in c.frames {
   before:=tasks[0].phase
   if before==.Entering_Depot {w.match_tick_depot_entry(&m,0)} else {w.match_advance_depot_work(&m)}
   w.match_sync_mine_frames(&m);visits+=1
   actual:=motions[0];actual.x-=16;actual.y-=16;actual.mine_entry_stage=0
   hidden:=w.match_depot_contained(&m,0);dead:=hp[0]==0
   order:=u8(25 if tasks[0].phase==.Entering_Depot || dead && before==.Entering_Depot else 26 if hidden else 2)
   queued:=u8(23 if tasks[0].phase==.Exiting_Depot && !tasks[0].return_only else 60)
   sqm:=w.movement_live_sqm(&m.world,&m.assets,m.motions,m.alive)
   source_bit:=sqm[c.start[1]*32+c.start[0]]&0x100;delete(sqm)
   goal:=c.depot;if m.orders[0].native_point {goal={int(m.orders[0].native_goal_x),int(m.orders[0].native_goal_y)}}
   bank:=m.world.player_resources[0]
   if actual!=expected.motion || ([2]int{int(units[0].x),int(units[0].y)})!=expected.logical || !dead && hidden!=(expected.status&8!=0) || dead!=(expected.status&2!=0) || bank.gold!=expected.gold || bank.lumber!=expected.lumber || source_bit!=expected.source_bit || !dead && tasks[0].cargo_flags!=expected.cargo || order!=expected.order || !dead && queued!=expected.queued || !dead && goal!=expected.goal {
    fmt.eprintln("Depot updater differs",case_index,tick,c.variant,c.resume,c.blocked,c.invalidation,actual,expected,tasks[0],bank,goal);os.exit(1)
   }
   if hidden && !was_hidden && c.blocked {for &v in terrain {v=0x100}}
   was_hidden=was_hidden || hidden
   if motions[0].mine_entry_stage==2 && !invalidated {if c.invalidation=="after" {tasks[0].depot=-1};invalidated=true}
  }
 }
 fmt.printf("PASS 168 connected depot sequences / %d updater visits, including entry/deposit/wait/exit and captures documented in the trace\n",visits)
}
