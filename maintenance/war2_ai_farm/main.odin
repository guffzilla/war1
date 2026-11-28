package main

import "core:os"
import "core:fmt"
import "core:encoding/json"
import w "../../games/warcraft2"

main :: proc() {
    if len(os.args)!=2 {fmt.eprintln("Expected original trace JSON");os.exit(2)}
    raw,err:=os.read_entire_file(os.args[1],context.temp_allocator)
    if err!=nil {os.exit(1)}
    trace:struct {source_sha256:string,cases:[]struct{owner,race,capacity,used,pending:int,needed:bool}}
    if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=11088 {os.exit(1)}
    for test in trace.cases {
        actual:=w.native_ai_farm_food_needed({used=test.used,capacity=test.capacity},test.pending,false)
        if actual!=test.needed {fmt.eprintln("AI farm decision differs:",test);os.exit(1)}
    }
    fmt.printf("PASS %d original AI farm decisions; input counters supplied\n",len(trace.cases))
}
