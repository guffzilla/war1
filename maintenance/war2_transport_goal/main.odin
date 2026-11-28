package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {
  source_sha256:string,masks:[4]u16,
  clips:[]struct{sx,sy,tx,ty,x,y,movement:int,flags,regions:[]u16,restrict,force:bool},
  coastal:[]struct{sx,sy,tx,ty,x,y,movement,unit_flags:int,flags,regions:[]u16},
  commands:[]struct{sx,sy,tx,ty,x,y,gx,gy:int,flags,regions:[]u16,follow,linked:bool},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.clips)!=2560 || len(trace.coastal)!=320 || len(trace.commands)!=640 {os.exit(1)}
 flags:=[4]u16{0,0,10,10}
 assets:=w.Unit_Assets{movement_masks=trace.masks[:],movement_flags=flags[:]}
 for c,i in trace.clips {
  world:=w.Pud{width=32,height=32,terrain_flags=c.flags,region_ids=c.regions}
  x,y:=w.native_transport_clip_goal(&world,trace.masks[c.movement],c.restrict,c.sx,c.sy,c.tx,c.ty,c.force)
  if x!=c.x || y!=c.y {fmt.eprintln("Goal clip differs",i,x,y,c.x,c.y);os.exit(1)}
 }
 for c,i in trace.coastal {
  world:=w.Pud{width=32,height=32,terrain_flags=c.flags,region_ids=c.regions}
  x,y:=w.native_transport_coastal_goal(&world,&assets,0x408,c.sx,c.sy,c.tx,c.ty)
  if x!=c.x || y!=c.y || c.movement!=3 || c.unit_flags!=0x42 {fmt.eprintln("Coastal goal differs",i,x,y,c.x,c.y);os.exit(1)}
 }
 for c,i in trace.commands {
  world:=w.Pud{width=32,height=32,terrain_flags=c.flags,region_ids=c.regions}
  x,y,linked:=w.native_transport_move_goal(&world,&assets,0x408,c.sx,c.sy,c.tx,c.ty)
  if x!=c.x || y!=c.y || x!=c.gx || y!=c.gy || c.linked!=(c.follow && linked) {fmt.eprintln("Move goal differs",i,x,y,linked,c.x,c.y,c.gx,c.gy,c.linked);os.exit(1)}
 }
 fmt.println("PASS 2560 original destination clips, 320 coastal normalizations and 640 Move/follow coordinate gates (not full native routing/dispatcher)")
}
