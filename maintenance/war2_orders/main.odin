package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import w "../../games/warcraft2"
main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {source_sha256:string,wrappers:[]struct {name:string,calls:[]struct {destination:int,args:[]int}},cases:[]struct {kind:int,flags:u32,allowed:bool}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=110 || len(trace.wrappers)!=6 {os.exit(1)}
 rules:[110]w.Unit_Rule;assets:=w.Unit_Assets{rules=rules[:]}
 for c in trace.cases {rules[c.kind].flags=c.flags;if w.native_attack_ground_allowed(&assets,u8(c.kind))!=c.allowed {fmt.eprintln("Kind predicate differs",c);os.exit(1)}}
 ids:=[6]int{3,2,8,5,13,17}
 for wrapper,i in trace.wrappers {if len(wrapper.calls)!=1 {os.exit(1)};call:=wrapper.calls[0];if call.args[len(call.args)-1]!=ids[i] {os.exit(1)}}
 fmt.println("PASS 110 original Attack Ground kind predicates and 6 original command wrappers (downstream dispatch stubbed)")
}
