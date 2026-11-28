package warcraft2

import "core:encoding/json"
import "core:fmt"
import "core:os"

verify_native_construction_cancel :: proc(fixture_path:string) -> bool {
 raw,err:=os.read_entire_file(fixture_path,context.temp_allocator);if err!=nil {return false}
 trace:struct {source_sha256,function:string,cases:[]struct {network,structure,removed,builder_unlinked,idle_requested:bool,flags:u16,owner,builder_wait:int,costs,resources:[3]int}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || trace.function!="004ee6a0" || len(trace.cases)!=96 {return false}
 for example,i in trace.cases {
  resources:=Player_Resources{1000,2000,3000}
  rule:=Unit_Rule{flags=0x20 if example.structure else 0,gold_cost=example.costs[0],lumber_cost=example.costs[1],oil_cost=example.costs[2]}
  cancelled:=native_construction_cancel_refund(&resources,rule,example.flags,example.network)
  if cancelled!=example.removed || resources!=(Player_Resources{example.resources[0],example.resources[1],example.resources[2]}) {fmt.eprintln("FAIL native construction cancel",i,resources,example);return false}
  if example.builder_unlinked!=cancelled || example.idle_requested!=cancelled || example.builder_wait!=(1 if cancelled else 23) {fmt.eprintln("Unexpected native builder unlink trace",i);return false}
 }
 fmt.printf("PASS original construction cancellation: %d eligibility/refund/builder-unlink cases (placement/destruction callbacks stubbed)\n",len(trace.cases));return true
}
