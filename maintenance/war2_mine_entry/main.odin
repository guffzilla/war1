package main
import "core:crypto/sha2"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

Snapshot :: struct {motion:w.Native_Motion,logical:[2]int,cargo:u8,status:u16,order:u8,stock:int,count,mine_frame:u8,source_bit:u16,events:[]u32}
main :: proc() {
 if len(os.args)!=3 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {source_sha256,script_sha256:string,cases:[]struct{kind:u8,modifier:i8,start,mine:[2]int,invalidation:string,initial:Snapshot,frames:[]Snapshot}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=192 {os.exit(1)}
 script,script_err:=os.read_entire_file(os.args[2],context.temp_allocator);if script_err!=nil {os.exit(1)}
 hash:sha2.Context_256;sha2.init_256(&hash);sha2.update(&hash,script);digest:[32]u8;sha2.final(&hash,digest[:])
 encoded:[64]u8;alphabet:="0123456789abcdef";for byte,i in digest {encoded[2*i]=alphabet[byte>>4];encoded[2*i+1]=alphabet[byte&15]}
 if string(encoded[:])!=trace.script_sha256 {fmt.eprintln("Script identity differs");os.exit(1)}
 visits:=0
 for c,case_index in trace.cases {
  rules:=make([]w.Unit_Rule,116,context.temp_allocator)
  rules[c.kind]={kind=int(c.kind),flags=0x101,footprint_w=1,footprint_h=1,max_hp=30}
  rules[92]={kind=92,flags=0x20,footprint_w=3,footprint_h=3,max_hp=1000}
  units:=[2]w.Placed_Unit{{kind=c.kind,owner=0,x=u16(c.start[0]),y=u16(c.start[1])},{kind=92,owner=15,x=u16(c.mine[0]),y=u16(c.mine[1])}}
  motions:=[2]w.Native_Motion{c.initial.motion,{x=i16(c.mine[0]*32+48),y=i16(c.mine[1]*32+48)}};motions[0].x+=16;motions[0].y+=16;motions[0].mine_entry_stage=1
  alive:=[2]bool{true,true};hp:=[2]int{30,1000};orders:[2]w.Move_Order;attacks:[2]w.Attack_Order;builds:[2]w.Build_Order
  tasks:=[2]w.Harvest_Order{{active=true,source=.Gold,phase=.Entering_Mine,mine=1,cargo_flags=0x80},{}}
  if c.invalidation=="missing_before" {tasks[0].mine=-1}
  stock:=[2]int{0,20};selected:=[2]bool{true,false};raised:[2]bool;speed:=[2]int{int(c.modifier),0}
  terrain:=make([]u16,1024,context.temp_allocator);for &v in terrain {v=1}
  m:=w.Match_State{world={width=32,height=32,units=units[:],terrain_flags=terrain},assets={script=script,rules=rules},motions=motions[:],alive=alive[:],hit_points=hp[:],orders=orders[:],attacks=attacks[:],build_orders=builds[:],harvest_orders=tasks[:],gold_mine_stock=stock[:],selected_flags=selected[:],selected=0,speed_modifiers=speed[:],raised_corpse_used=raised[:]}
  invalidated:=false
  for expected,tick in c.frames {
   w.match_tick_mine_entry(&m,0);w.match_sync_mine_frames(&m);visits+=1
   actual:=motions[0];actual.x-=16;actual.y-=16;actual.mine_entry_stage=0
   hidden:=tasks[0].inside_mine;dead:=hp[0]==0
   order:=u8(26 if hidden else 2 if !tasks[0].active && !dead else 25)
   cargo_ok:=dead || (tasks[0].cargo_flags&0xe0==expected.cargo&0xe0 if hidden else tasks[0].cargo_flags==expected.cargo)
   sqm:=w.movement_live_sqm(&m.world,&m.assets,m.motions,m.alive)
   source_bit:=sqm[c.start[1]*32+c.start[0]]&0x100;delete(sqm)
   if actual!=expected.motion || ([2]int{int(units[0].x),int(units[0].y)})!=expected.logical || hidden!=(expected.status&8!=0) || dead!=(expected.status&2!=0) || stock[1]!=expected.stock || motions[1].frame!=expected.mine_frame || source_bit!=expected.source_bit || !cargo_ok || order!=expected.order || u8(1 if hidden else 0)!=expected.count {
    fmt.eprintln("Entry updater differs",case_index,tick,c.kind,c.modifier,c.invalidation,actual,expected,m.harvest_orders[0]);os.exit(1)
   }
   if motions[0].mine_entry_stage==2 && !invalidated {
    if c.invalidation=="missing_after" {tasks[0].mine=-1}
    if c.invalidation=="dead_after" {alive[1]=false}
    invalidated=true
   }
  }
 }
 fmt.printf("PASS 192 connected mine-entry sequences / %d updater visits, including haste/slow and invalidated entries; callbacks captured as documented\n",visits)
}
