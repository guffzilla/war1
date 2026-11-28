package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import w "../../games/warcraft2"

main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct{source_sha256:string,cases:[]struct{fast,completed:bool,duration,progress,after,display:int}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=136 {os.exit(1)}
 for test in trace.cases {
  after,completed,display:=w.native_production_visit(test.progress,test.duration,test.fast)
  if after!=test.after || completed!=test.completed || int(display)!=test.display {fmt.eprintln("Production visit differs:",test,after,completed,display);os.exit(1)}
 }
 fmt.printf("PASS %d original production visits; completion callbacks stubbed\n",len(trace.cases))
}
