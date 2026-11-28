package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import w "../../games/warcraft2"
main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct{source_sha256:string,connections:[][4]int,maps:[]struct{era:int,tiles,flags,regions,after_tiles,after_flags,after_regions:[]u16,events:[]struct{x,y:int,side,status:u8}},completion:[]struct{kind,side,status:u8,succeeds,contained:bool,phase:int,events:[]int,retired,hidden,worker_target_cleared:bool,worker_order:int,tile,flags:u16}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.connections)!=24768 || len(trace.maps)!=128 || len(trace.completion)!=144 {os.exit(1)}
 for c in trace.connections {got:=u16(c[0]);if c[2]&12!=0 {got=w.native_wall_connection_tile(u16(c[0]),u8(c[1]))};if int(got)!=c[3] {fmt.eprintln("Connection differs",c,got);os.exit(1)}}
 for c,case_index in trace.maps {
  world:=w.Pud{width=8,height=8,tiles=c.tiles,terrain_flags=c.flags,region_ids=c.regions}
  for event in c.events {if !w.native_place_wall(&world,event.x,event.y,event.side,event.status) {os.exit(1)}}
  for i in 0..<64 {if world.tiles[i]!=c.after_tiles[i] || world.terrain_flags[i]!=c.after_flags[i] || world.region_ids[i]!=c.after_regions[i] {fmt.eprintln("Stamping map differs",case_index,i);os.exit(1)}}
 }
 for c in trace.completion {
  finished:=c.phase==1;wall:=w.native_wall_kind(c.kind) && finished
  expected:[4]int;count:=0
  if finished && c.contained {expected[0],expected[1]=0x4c77b0,0x4ee9f0;count=2}
  if wall {expected[count],expected[count+1]=0x4ee380,0x4eb9d0;count+=2}
  if len(c.events)!=count || c.retired!=(wall || c.phase==2) || c.hidden!=wall {fmt.eprintln("Completion differs",c);os.exit(1)}
  for e,i in c.events {if e!=expected[i] {fmt.eprintln("Event differs",c,expected);os.exit(1)}}
  released:=finished && c.contained && c.succeeds
  if c.worker_target_cleared!=released || c.worker_order!=(2 if released else 14) {fmt.eprintln("Builder completion differs",c);os.exit(1)}
  tiles,flags:[64]u16;for &t in tiles {t=356};for &f in flags {f=1};world:=w.Pud{width=8,height=8,tiles=tiles[:],terrain_flags=flags[:]}
  if wall {_=w.native_place_wall(&world,3,3,c.side,c.status)}
  if c.tile!=tiles[27] || c.flags!=flags[27] {fmt.eprintln("Completion stamp differs",c,tiles[27],flags[27]);os.exit(1)}
 }
 fmt.println("PASS 24,768 original wall connections, 128 full stamping maps and 144 construction-completion decisions/orderings (exit/retirement dependencies captured)")
}
