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
  tables:struct{kind_flags:[110]u32,footprints:[110][2]int,masks:[4]u16,order_flags:[60]u16},
  goals:[]struct{moving,victim,sx,sy,tx,ty,rx,ry,attack_range:int,regions:[]u16,goal,arrival_goal:[2]int,reached:bool},
  cases:[]struct{width,moving,victim,movement,sx,sy,tx,ty,rx,ry,order:int,coarse,found:bool,flags,after,regions:[]u16,occupied:[]int,cache:[20]u8},
  warm:[]struct{moving,victim,tx,ty,index,after_index:int,before,cache:[20]u8,goal:[2]int,found:bool},
  validity:[]struct{moving:int,owner,visible:u8,enhanced,present,dead,valid,kept:bool},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.goals)!=2048 || len(trace.cases)!=1536 || len(trace.warm)!=192 || len(trace.validity)!=2048 {os.exit(1)}
 for c,i in trace.goals {
  world:=w.Pud{width=32,height=32,region_ids=c.regions}
  target:=w.Native_Waypoint_Target{present=true,x=c.tx,y=c.ty,w=trace.tables.footprints[c.victim][0],h=trace.tables.footprints[c.victim][1],flags=trace.tables.kind_flags[c.victim]}
  x,y:=w.native_waypoint_target_goal(&world,trace.tables.kind_flags[c.moving],c.sx,c.sy,c.rx,c.ry,target)
  reached,ax,ay:=w.native_ground_target_attack_arrival(&world,trace.tables.kind_flags[c.moving],c.sx,c.sy,c.attack_range,target)
  if c.goal!=([2]int{x,y}) || c.arrival_goal!=([2]int{ax,ay}) || c.reached!=reached {fmt.eprintln("Target geometry/range differs",i,c.moving,c.victim,x,y,ax,ay,reached,c.goal,c.arrival_goal,c.reached);os.exit(1)}
 }
 for c,i in trace.cases {
  world:=w.Pud{width=c.width,height=c.width,terrain_flags=c.flags,region_ids=c.regions}
  occupants:=make([]w.Native_Waypoint_Occupant,len(c.flags));defer delete(occupants)
  after:=make([]u16,len(c.flags));defer delete(after)
  for at in c.occupied {occupants[at]={present=true,owner=1,animation_state=2}}
  request:=w.Native_Point_Waypoint_Request{sx=c.sx,sy=c.sy,tx=c.rx,ty=c.ry,mask=trace.tables.masks[c.movement],kind_flags=trace.tables.kind_flags[c.moving],order_flags=trace.tables.order_flags[c.order],coarse=c.coarse,computer_mode=true,cache_index=20,target=w.Native_Waypoint_Target{present=true,x=c.tx,y=c.ty,w=trace.tables.footprints[c.victim][0],h=trace.tables.footprints[c.victim][1],flags=trace.tables.kind_flags[c.victim]}}
  request.relationships[0]=1;request.relationships[15]=1;for &v in request.neutral_relationships {v=1};for &d in request.cache {d=255}
  result:=w.native_point_waypoint_cache(&world,occupants,request,after)
  if result.found!=c.found || result.cache!=c.cache {fmt.eprintln("Target planner differs",i,c.moving,c.victim,c.sx,c.sy,c.tx,c.ty,c.rx,c.ry,result.cache,result.found,"expected",c.cache,c.found);os.exit(1)}
  for flags,j in after {if flags!=c.after[j] {fmt.eprintln("Target scratch cleanup differs",i,j,flags,c.after[j]);os.exit(1)}}
 }
 regs:=[1024]u16{};for &r in regs {r=0x4000}
 for c,i in trace.warm {
  world:=w.Pud{width=32,height=32,region_ids=regs[:]}
  target:=w.Native_Waypoint_Target{present=true,x=c.tx,y=c.ty,w=trace.tables.footprints[c.victim][0],h=trace.tables.footprints[c.victim][1],flags=trace.tables.kind_flags[c.victim]}
  x,y:=w.native_waypoint_target_goal(&world,trace.tables.kind_flags[c.moving],4,4,c.tx,c.ty,target)
  request:=w.Native_Point_Waypoint_Request{sx=4,sy=4,tx=x,ty=y,cache=c.before,cache_index=u8(c.index),target=target}
  result:=w.native_point_waypoint_cache(&world,nil,request)
  if c.goal!=([2]int{x,y}) || !c.found || !result.found || c.cache!=c.before || result.cache!=c.cache || int(result.cache_index)!=c.after_index || c.after_index!=c.index {fmt.eprintln("Moving target cache retention differs",i,c);os.exit(1)}
 }
 for c,i in trace.validity {
  flags:=trace.tables.kind_flags[c.moving]
  valid:=w.native_pursuit_target_valid(flags,c.present,c.dead,w.native_target_visible_to_owner(c.visible,c.owner,c.enhanced))
  kept:=c.present && (flags&0x1f==0 || valid)
  if valid!=c.valid || kept!=c.kept {fmt.eprintln("Target reference validity differs",i,c,valid,kept);os.exit(1)}
 }
 fmt.println("PASS 2048 original target goal/range pairs, 1536 full target-pointer caches/SQM grids, 192 cache retentions and 2048 target-reference gates; no captured callees; not dispatcher timing")
}
