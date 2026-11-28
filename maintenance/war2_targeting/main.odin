package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import w "../../games/warcraft2"

main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {
  source_sha256:string,rules:[]w.Unit_Rule,order_flags:[]u16,
  masks:[]struct {attacker,victim:int,runtime_flags:u8,terrain:u16,result:u32},
  distances:[]struct {x,y,target_x,target_y,kind,result:int},
  priorities:[]struct {attacker,x,y:int,target:w.Native_Target,weapon_range,minimum:int,terrain:u16,result:int},
  scans:[]struct {attacker,x,y,order,computer,upgrade,restricted,enhanced,prior:int,targets:[]w.Native_Target,result:int},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.rules)!=110 || len(trace.scans)!=1000 || len(trace.masks)!=48400 {os.exit(1)}
 assets:=w.Unit_Assets{rules=trace.rules}
 if len(trace.order_flags)!=len(w.NATIVE_TARGET_ORDER_FLAGS) {os.exit(1)}
 order_flags:=w.NATIVE_TARGET_ORDER_FLAGS
 for flags,i in trace.order_flags {if flags!=order_flags[i] {fmt.eprintln("Order flags differ",i);os.exit(1)}}
 for c in trace.masks {if got:=w.native_target_mask(trace.rules[c.attacker],trace.rules[c.victim],c.runtime_flags,c.terrain);got!=c.result {fmt.eprintln("Mask differs",c,got);os.exit(1)}}
 for c in trace.distances {if got:=w.native_target_distance(c.x,c.y,w.Native_Target{x=c.target_x,y=c.target_y},trace.rules[c.kind]);got!=c.result {fmt.eprintln("Distance differs",c,got);os.exit(1)}}
 for c in trace.priorities {if got:=w.native_target_priority(&assets,w.Native_Target{kind=u8(c.attacker),x=c.x,y=c.y},c.target,c.target.owner!=0,c.weapon_range,c.minimum,c.terrain,true);got!=c.result {fmt.eprintln("Priority differs",c,got);os.exit(1)}}
 for c in trace.scans {
  hostile:[16]bool;for &v,i in hostile {v=i!=0}
  got:=w.native_acquire_target(&assets,w.Native_Target{kind=u8(c.attacker),x=c.x,y=c.y},c.targets,hostile,nil,64,64,c.order,c.prior,c.computer!=0,c.upgrade!=0,c.restricted!=0,c.enhanced!=0)
  if got!=c.result {fmt.eprintln("Acquisition differs",c,got);os.exit(1)}
 }
 fmt.printf("PASS %d masks, %d distances, %d priorities and %d complete original scans (no native callees stubbed)\n",len(trace.masks),len(trace.distances),len(trace.priorities),len(trace.scans))
}
