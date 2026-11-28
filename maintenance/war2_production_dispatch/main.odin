package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import "core:crypto/sha2"
import "core:strings"
import "core:mem"
import w "../../games/warcraft2"

hex_hash :: proc(data: []u8) -> string {
 hash:sha2.Context_256;sha2.init_256(&hash);sha2.update(&hash,data);digest:[32]u8;sha2.final(&hash,digest[:]);hex:=[64]u8{};alphabet:="0123456789abcdef"
 for b,i in digest {hex[i*2]=alphabet[b>>4];hex[i*2+1]=alphabet[b&15]}
 return strings.clone(string(hex[:]),context.temp_allocator)
}
main :: proc() {
 if len(os.args)!=6 {fmt.eprintln("trace script unitdata runtime data-dir");os.exit(2)}
 raw,e:=os.read_entire_file(os.args[1],context.temp_allocator);if e!=nil {os.exit(1)}
 script,es:=os.read_entire_file(os.args[2],context.temp_allocator);if es!=nil {os.exit(1)}
 units,eu:=os.read_entire_file(os.args[3],context.temp_allocator);if eu!=nil {os.exit(1)}
 trace:struct{source_sha256,unitdata_sha256,script_sha256:string,shortened_completion:bool,cases:[]struct{kind,item,category,owner,idle_phase,duration:int,start:w.Native_Motion,frames:[]struct{motion:w.Native_Motion,visited,active:bool,progress:int}}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || trace.script_sha256!=hex_hash(script) || trace.unitdata_sha256!=hex_hash(units) || (len(trace.cases)!=80 && len(trace.cases)!=200) {fmt.eprintln("Invalid trace or installed data");os.exit(1)}
 for test in trace.cases {
  motion:=test.start;scheduled:=false;progress:=0;active:=true
  for tick,frame in test.frames {
   result:=w.native_unit_motion_tick(script,&motion,u8(test.kind),0,false)
   if !result.valid {fmt.eprintln("Invalid script",test.kind,tick);os.exit(1)}
   visit:=false
   if result.checkpoint && active {visit=w.native_production_checkpoint(script,&motion,u8(test.kind),&scheduled)}
   if visit {next,completed,_:=w.native_production_visit(progress,test.duration);progress=next;if completed {active=false;_=w.native_production_return_to_idle(script,&motion,u8(test.kind))}}
   expected:=tick.motion
   if visit!=tick.visited || progress!=tick.progress || trace.shortened_completion && active!=tick.active || motion.pc!=expected.pc || motion.wait!=expected.wait || motion.state!=expected.state || motion.frame!=expected.frame {
    fmt.eprintln("Dispatcher mismatch",test.kind,test.owner,test.idle_phase,frame,"actual",motion,visit,progress,"expected",expected,tick.visited,tick.progress);os.exit(1)
   }
  }
 }
 fmt.printf("PASS %d original production starts and %d dispatcher updates; supplied idle phases, callbacks stubbed\n",len(trace.cases),len(trace.cases)*64)
 if os.change_directory(os.args[4])!=nil {os.exit(1)}
 assets,ok:=w.load_unit_assets(nil,0,os.args[5]);if !ok {fmt.eprintln("Could not load installed W2 assets");os.exit(1)}
 defer w.destroy_unit_assets(&assets)
 for test in trace.cases {
  backing:=context.allocator;tracker:mem.Tracking_Allocator;mem.tracking_allocator_init(&tracker,backing);context.allocator=mem.tracking_allocator(&tracker)
  m:=w.Match_State{assets=assets,world=w.Pud{width=32,height=32,units=make([]w.Placed_Unit,1),tiles=make([]u16,1024),terrain_flags=make([]u16,1024),region_ids=make([]u16,1024)}}
  m.world.units[0]={kind=u8(test.kind),owner=u8(test.owner),x=8,y=8}
  w.match_grow_entity_state(&m);m.alive[0]=true;m.hit_points[0]=5000;m.motions[0]=test.start
  if test.category==0 {m.training_orders[0]={item=u8(test.item),duration=test.duration,active=true}}
  else {m.research_orders[0]={item=u8(test.item),duration=test.duration,active=true}}
  for tick,frame in test.frames {
   w.match_step(&m)
   motion:=m.motions[0];expected:=tick.motion
   progress:=m.training_orders[0].progress if test.category==0 else m.research_orders[0].progress
   active:=m.training_orders[0].active if test.category==0 else m.research_orders[0].active
   if progress!=tick.progress || trace.shortened_completion && active!=tick.active || motion.pc!=expected.pc || motion.wait!=expected.wait || motion.state!=expected.state || motion.frame!=expected.frame {
    fmt.eprintln("Live match dispatcher mismatch",test.kind,test.owner,test.idle_phase,frame,"actual",motion,progress,"expected",expected,tick.progress);os.exit(1)
   }
  }
  context.allocator=backing;for address,_ in tracker.allocation_map {_=mem.free(address,backing)};mem.tracking_allocator_destroy(&tracker)
 }
 fmt.printf("PASS %d actual Match_State production timelines / %d updates\n",len(trace.cases),len(trace.cases)*64)
}
