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
  tables:struct{kind_flags:[110]u32,footprints:[110][2]int,masks:[4]u16,order_flags:[60]u16,ranges:[60]u8},
  cases:[]struct{width:int,kind,victim,order,queued,cargo:u8,sx,sy,tx,ty:int,flags,regions,after:[]u16,command_goal,goal:[2]int,reached,found:bool,cache:[20]u8},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=1024 {os.exit(1)}
 for order in ([2]int{23,24}) {if trace.tables.order_flags[order]!=4 || trace.tables.ranges[order]!=1 {os.exit(1)}}
 arrived,planned,failed:=0,0,0
 for c,i in trace.cases {
  world:=w.Pud{width=c.width,height=c.width,terrain_flags=c.flags,region_ids=c.regions}
  flags:=trace.tables.kind_flags[c.kind];foot:=trace.tables.footprints[c.victim]
  target:=w.Native_Waypoint_Target{present=true,x=c.tx,y=c.ty,w=foot[0],h=foot[1],flags=trace.tables.kind_flags[c.victim]}
  cx,cy:=w.native_point_move_goal(&world,trace.tables.masks[0],flags,c.sx,c.sy,c.tx,c.ty)
  reached,gx,gy:=w.native_ground_harvest_arrival(&world,flags,c.sx,c.sy,target)
  expected_cargo:=u8(0x80) if c.order==23 else u8(0x60) if c.victim==76 || c.victim==77 else u8(0xa0)
  if c.command_goal!=([2]int{cx,cy}) || c.queued!=c.order || c.cargo!=expected_cargo || reached!=c.reached || c.goal!=([2]int{gx,gy}) {fmt.eprintln("Resource admission/arrival differs",i,c.command_goal,c.goal,cx,cy,gx,gy);os.exit(1)}
  rules:[110]w.Unit_Rule
  for &rule,k in rules {rule={kind=k,flags=trace.tables.kind_flags[k],footprint_w=trace.tables.footprints[k][0],footprint_h=trace.tables.footprints[k][1]}}
  units:=[2]w.Placed_Unit{{kind=c.kind,x=u16(c.sx),y=u16(c.sy)},{kind=c.victim,owner=15 if c.order==23 else 0,x=u16(c.tx),y=u16(c.ty)}}
  motions:=[2]w.Native_Motion{{x=i16(c.sx*32+16),y=i16(c.sy*32+16)},{x=i16(c.tx*32+foot[0]*16),y=i16(c.ty*32+foot[1]*16)}}
  alive:=[2]bool{true,true};masks:=trace.tables.masks
  assets:=w.Unit_Assets{rules=rules[:],movement_masks=masks[:]};runtime_world:=world;runtime_world.units=units[:]
  route,valid:=w.native_resource_harvest_route(&runtime_world,&assets,motions[:],alive[:],0,1,c.order)
  if !valid || reached && route.active || !reached && (!route.native_pending || route.native_target!=2 || route.native_order!=c.order || ([2]int{int(route.native_goal_x),int(route.native_goal_y)})!=c.command_goal || len(route.path)!=0) {fmt.eprintln("Connected resource admission differs",i,route,c.command_goal);os.exit(1)}
  w.move_order_clear(&route)
  request:=w.Native_Point_Waypoint_Request{sx=c.sx,sy=c.sy,tx=gx,ty=gy,kind_flags=flags,mask=trace.tables.masks[0],order_flags=4,computer_mode=true,cache_index=20,target=target}
  for &v in request.neutral_relationships {v=1};request.relationships[0]=1;request.relationships[15]=1
  for &v in request.cache {v=255}
  after:=make([]u16,len(c.flags));defer delete(after)
  result:=w.native_point_waypoint_cache(&world,nil,request,after)
  if result.found!=c.found || result.cache!=c.cache {fmt.eprintln("Resource cache differs",i,result.cache,c.cache);os.exit(1)}
  for value,j in after {if value!=c.after[j] {fmt.eprintln("Resource scratch cleanup differs",i,j);os.exit(1)}}
  if reached {arrived+=1};if result.found {planned+=1}else{failed+=1}
 }
 if arrived==0 || planned==0 || failed==0 {os.exit(1)}
 fmt.println("PASS 1024 original resource admissions/clips, arrivals, complete caches and SQM cleanup; no captured dependencies; not mine containment/dispatcher")
 fmt.println("PASS 1024 connected Odin resource admissions/initial clipped metadata; already-in-range requests return without a cache")
}
