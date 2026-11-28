package main
import "core:crypto/sha2"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

main :: proc() {
 context.allocator=context.temp_allocator
 if len(os.args)!=3 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.allocator);if err!=nil {os.exit(1)}
 trace:struct{source_sha256,script_sha256,unitdata_sha256:string,kind_flags:map[string]u32,cases:[]struct{kind,target_kind,cargo:u8,maximum,initial_hp,initial_credit,gold,lumber:int,modifier:i8,mode:string,frames:[]struct{motion:[9]int,hp,credit,gold,lumber:int,order,queued,cargo:u8,event:string}}}
 if json.unmarshal(raw,&trace)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=864 {os.exit(1)}
 hash_hex :: proc(raw:[]u8) -> string {h:sha2.Context_256;sha2.init_256(&h);sha2.update(&h,raw);d:[32]u8;sha2.final(&h,d[:]);r:=make([]u8,64);a:="0123456789abcdef";for b,i in d {r[2*i]=a[b>>4];r[2*i+1]=a[b&15]};return string(r)}
 script,se:=os.read_entire_file(fmt.tprintf("%s/Rez/script.bin",os.args[2]),context.allocator);if se!=nil || hash_hex(script)!=trace.script_sha256 {os.exit(1)}
 units,ue:=os.read_entire_file(fmt.tprintf("%s/Rez/unitdata.dat",os.args[2]),context.allocator);if ue!=nil || hash_hex(units)!=trace.unitdata_sha256 {os.exit(1)}
 visits:=0
 for c,ci in trace.cases {
  rules:=make([]w.Unit_Rule,128);size:=4 if c.target_kind==74 || c.target_kind==75 else 3
  rules[c.kind]={flags=trace.kind_flags[fmt.tprintf("%d",c.kind)],footprint_w=1,footprint_h=1,max_hp=30};rules[c.target_kind]={flags=trace.kind_flags[fmt.tprintf("%d",c.target_kind)],footprint_w=size,footprint_h=size,max_hp=c.maximum}
  placed:=[2]w.Placed_Unit{{kind=c.kind,x=7,y=8},{kind=c.target_kind,x=8,y=8}};motions:=[2]w.Native_Motion{{x=7*32+16,y=8*32+16,direction=2,flags=32},{x=i16(8*32+size*16),y=i16(8*32+size*16)}};alive:=[2]bool{true,true};hp:=[2]int{30,c.initial_hp};orders:[2]w.Move_Order;construction:[2]w.Construction_State;construction[1].repair_credit=c.initial_credit
  tasks:=[2]w.Harvest_Order{{active=true,repair=true,native_repair=true,phase=.Mining,repair_target=1,cargo_flags=c.cargo},{}}
  m:=w.Match_State{world={width=32,height=32,units=placed[:]},assets={rules=rules,script=script},motions=motions[:],alive=alive[:],hit_points=hp[:],orders=orders[:],construction=construction[:],harvest_orders=tasks[:]};m.world.player_resources[0]={gold=c.gold,lumber=c.lumber}
  _=w.native_motion_start(script,&motions[0],c.kind,4);motions[0].wait=3
  for expected,ti in c.frames {
   switch expected.event {case "stop":_=w.native_repair_queue_stop(&tasks[0]);case "target_dead":alive[1]=false;case "target_full":hp[1]=c.maximum;case "bank_lost":m.world.player_resources[0].lumber=0}
   result:=w.native_unit_motion_tick(script,&motions[0],c.kind,c.modifier,c.cargo&0x20!=0)
   if result.checkpoint {w.match_repair_work_checkpoint(&m,0)}
   a:=motions[0];actual:=[9]int{int(a.x)-16,int(a.y)-16,int(a.pc),int(a.flags),int(a.wait),int(a.state),int(a.frame),int(a.direction),int(a.sound)}
   order:=u8(27 if tasks[0].active else 2);queued:=u8(2 if tasks[0].repair_stop else 60)
   if actual!=expected.motion || tasks[0].cargo_flags!=expected.cargo || hp[1]!=expected.hp || construction[1].repair_credit!=expected.credit || m.world.player_resources[0].gold!=expected.gold || m.world.player_resources[0].lumber!=expected.lumber || order!=expected.order || queued!=expected.queued {fmt.eprintln("Repair differs",ci,ti,actual,expected,hp[1],construction[1].repair_credit,m.world.player_resources[0],order,queued);os.exit(1)}
   visits+=1
  }
 }
 fmt.printf("PASS 864 arrived repair sequences / %d original updater visits; supplied arrival/sound and captured dependencies recorded in trace.\n",visits)
}
