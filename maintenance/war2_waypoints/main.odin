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
  tables:struct{dx,dy:[8]int,simplify:[64]u8,masks:[4]u16},
  cases:[]struct{width,sx,sy,tx,ty,movement:int,coarse,found:bool,flags,after:[]u16,cache:[20]u8,occupants:[]struct{x,y,owner,state:int}},
  marks:[]struct{kind:u8,w,h:int,after:[]u16},
  arrivals:[]struct{order:u8,coarse:bool,dx,dy:int,reached:bool},
  admissions:[]struct{movement,direction,x,y,index,after_direction:int,flags:u16,coarse,clear:bool},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=768 || len(trace.marks)!=47 || len(trace.arrivals)!=294 || len(trace.admissions)!=384 || trace.tables.dx!=w.NATIVE_WAYPOINT_DX || trace.tables.dy!=w.NATIVE_WAYPOINT_DY || trace.tables.simplify!=w.NATIVE_WAYPOINT_SIMPLIFY {os.exit(1)}
 for c,i in trace.cases {
  world:=w.Pud{width=c.width,height=c.width,terrain_flags=c.flags}
  occupied:=make([]bool,len(c.flags));defer delete(occupied)
  after:=make([]u16,len(c.flags));defer delete(after)
  for unit in c.occupants {occupied[unit.y*c.width+unit.x]=true}
  cache,found:=w.native_transport_waypoint_cache(&world,occupied,c.sx,c.sy,c.tx,c.ty,trace.tables.masks[c.movement],c.coarse,after)
  if found!=c.found || cache!=c.cache {fmt.eprintln("Native waypoint differs",i,c.width,c.sx,c.sy,c.tx,c.ty,c.movement,c.coarse,"got",cache,found,"expected",c.cache,c.found);os.exit(1)}
  for flags,j in after {if flags!=c.after[j] {fmt.eprintln("Native scratch cleanup differs",i,j,flags,c.after[j]);os.exit(1)}}
 }
 for c,i in trace.marks {
  terrain:=[1024]u16{};for &f in terrain {f=0x40}
  units:=[1]w.Placed_Unit{{kind=c.kind,x=4,y=6}}
  motions:=[1]w.Native_Motion{{x=i16(4*32+c.w*16),y=i16(6*32+c.h*16)}}
  rules:[128]w.Unit_Rule;rules[c.kind]={footprint_w=c.w,footprint_h=c.h}
  alive:=[1]bool{true}
  m:=w.Match_State{world=w.Pud{width=32,height=32,terrain_flags=terrain[:],units=units[:]},assets=w.Unit_Assets{rules=rules[:]},motions=motions[:],alive=alive[:]}
  flags:=w.transport_live_sqm(&m)
  for f,j in flags {if f!=c.after[j] {fmt.eprintln("Structure footprint differs",i,c.kind,j,f,c.after[j]);os.exit(1)}}
  delete(flags)
 }
 for c,i in trace.arrivals {
  range:=w.native_transport_arrival_range(c.order)
  if (max(abs(c.dx),abs(c.dy))<=range)!=c.reached {fmt.eprintln("Arrival predicate differs",i,c,range);os.exit(1)}
 }
 for c,i in trace.admissions {
  step:=2 if c.coarse else 1
  clear:=w.native_transport_waypoint_admissible(c.flags,trace.tables.masks[c.movement])
  if clear!=c.clear || c.x!=10+trace.tables.dx[c.direction]*step || c.y!=10+trace.tables.dy[c.direction]*step || c.index!=(1 if clear else 0) || c.after_direction!=(c.direction if clear else 7) {fmt.eprintln("Step gate differs",i,c,clear);os.exit(1)}
 }
 fmt.println("PASS 768 original waypoint constructions/caches/cleanup, 47 structure grids, 294 arrivals and 384 step gates (no captured dependencies; not animation/dispatcher)")
}
