package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {
  source_sha256:string,mask:u16,
  lines:[]struct{sx,sy,tx,ty:int,flags,regions:[]u16,blocked:bool},
  exits:[]struct{sx,sy,tx,ty,x,y:int,flags:[]u16,found:bool},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.lines)!=640 || len(trace.exits)!=384 {os.exit(1)}
 for c,i in trace.lines {
  world:=w.Pud{width=32,height=32,terrain_flags=c.flags,region_ids=c.regions}
  if w.native_transport_shore_line_blocked(&world,c.sx,c.sy,c.tx,c.ty)!=c.blocked {fmt.eprintln("Shore line differs",i,c.sx,c.sy,c.tx,c.ty,c.blocked);os.exit(1)}
 }
 masks:=[4]u16{0,0,trace.mask,0};flags:=[4]u16{0,0,10,0}
 assets:=w.Unit_Assets{movement_masks=masks[:],movement_flags=flags[:]}
 for c,i in trace.exits {
  world:=w.Pud{width=32,height=32,terrain_flags=c.flags}
  x,y,found:=w.native_transport_departure_tile(&world,&assets,c.sx,c.sy,c.tx,c.ty,-1,nil,nil)
  if found!=c.found || found && (x!=c.x || y!=c.y) {fmt.eprintln("Departure search differs",i,x,y,found,c.x,c.y,c.found);os.exit(1)}
 }
 fmt.println("PASS 640 original shoreline line gates and 384 original departure-anchor searches (not full native routing/dispatcher)")
}
