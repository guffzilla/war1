package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {
  source_sha256:string,
  retries:[]struct{kind,order,prior,retry_word,wait,queued:int,mode:string,path_invalid:bool},
  no_routes:[]struct{order,dx,dy,terrain,after_order,queued,movement:int,unload,found_exit:bool,events:[][]json.Value},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.retries)!=576 || len(trace.no_routes)!=96 {os.exit(1)}
 for c,i in trace.retries {
  got:=w.native_transport_blocked_retry(u8(c.prior),c.mode=="moving_ally" || c.mode=="dead")
  if int(got.failures)<<12|2!=c.retry_word || int(got.wait)!=c.wait || got.invalidate!=c.path_invalid || c.queued!=(2 if got.stop else 60) {fmt.eprintln("Blocked retry differs",i,c,got);os.exit(1)}
 }
 for c,i in trace.no_routes {
  got:=w.native_transport_no_route(u8(c.order),u16(c.terrain),10+c.dx,10+c.dy,c.unload,c.found_exit)
  if c.after_order!=(c.order if got.queued else int(got.order)) || c.queued!=(int(got.order) if got.queued else 60) || c.movement!=int(got.movement) || len(c.events)!=(2 if got.reissue else 1) {fmt.eprintln("No-route decision differs",i,c,got);os.exit(1)}
 }
 fmt.println("PASS 576 original blocked-step mutations and 96 supplied-no-route handler decisions (captured dependencies; not full native path/dispatcher)")
}
