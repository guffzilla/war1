package main
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

main :: proc() {
 context.allocator=context.temp_allocator
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {
  source_sha256:string,
  tables:struct{kind_flags:[110]u32,footprints:[110][2]int,masks,movement_flags:[4]u16,order_flags:[60]u16,ranges:[60]u8},
  cases:[]struct{
   width:int,kind,victim,order,queued,cargo:u8,sx,sy,tx,ty:int,
   base,flags,regions,after:[]u16,command_goal,goal:[2]int,reached,found:bool,cache:[20]u8,
   chain:[]struct{x,y:int,goal,next:[2]int,arrived,found,admitted:bool,cache:[20]u8,index:u8},
  },
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=768 {os.exit(1)}
 for order in ([2]int{23,24}) {if trace.tables.order_flags[order]!=4 || trace.tables.ranges[order]!=1 {os.exit(1)}}
 if trace.tables.movement_flags[2]!=10 || trace.tables.masks[2]!=0x903 {os.exit(1)}
 arrived,planned,failed,visits,refills:=0,0,0,0,0
 for c,i in trace.cases {
  world:=w.Pud{width=c.width,height=c.width,terrain_flags=c.flags,region_ids=c.regions}
  flags:=trace.tables.kind_flags[c.kind];foot:=trace.tables.footprints[c.victim]
  target:=w.Native_Waypoint_Target{present=true,x=c.tx,y=c.ty,w=foot[0],h=foot[1],flags=trace.tables.kind_flags[c.victim]}
  cx,cy:=w.native_point_move_goal(&world,trace.tables.masks[2],flags,c.sx,c.sy,c.tx,c.ty)
  reached,gx,gy:=w.native_ground_target_attack_arrival(&world,flags,c.sx,c.sy,2,target)
  if c.command_goal!=([2]int{cx,cy}) || c.queued!=c.order || c.cargo!=(0 if c.order==23 else 0x20) || reached!=c.reached || c.goal!=([2]int{gx,gy}) {fmt.eprintln("Tanker admission/arrival differs",i,c.command_goal,c.goal,cx,cy,gx,gy);os.exit(1)}
  request:=w.Native_Point_Waypoint_Request{sx=c.sx,sy=c.sy,tx=gx,ty=gy,kind_flags=flags,mask=trace.tables.masks[2],coarse=true,order_flags=4,computer_mode=true,cache_index=20,target=target}
  for &v in request.neutral_relationships {v=1};request.relationships[0]=1;request.relationships[15]=1
  for &v in request.cache {v=255}
  after:=make([]u16,len(c.flags));defer delete(after)
  occupants:=make([]w.Native_Waypoint_Occupant,len(c.flags));defer delete(occupants)
  occupants[c.sy*c.width+c.sx]={present=true,owner=0,animation_state=4 if c.order==23 else 2}
  result:=w.native_point_waypoint_cache(&world,occupants,request,after)
  if result.found!=c.found || result.cache!=c.cache {fmt.eprintln("Tanker cache differs",i,result.cache,c.cache);os.exit(1)}
  for value,j in after {if value!=c.after[j] {fmt.eprintln("Tanker scratch cleanup differs",i,j,value,c.after[j]);os.exit(1)}}
  if reached {arrived+=1};if result.found {planned+=1}else{failed+=1}
  rules:[110]w.Unit_Rule
  for &rule,k in rules {rule={kind=k,flags=trace.tables.kind_flags[k],footprint_w=trace.tables.footprints[k][0],footprint_h=trace.tables.footprints[k][1]}}
  rules[c.kind].movement_class=2
  units:=[2]w.Placed_Unit{{kind=c.kind,owner=0,x=u16(c.sx),y=u16(c.sy)},{kind=c.victim,owner=0,x=u16(c.tx),y=u16(c.ty)}}
  motions:=[2]w.Native_Motion{{x=i16(c.sx*32+16),y=i16(c.sy*32+16),state=2},{x=i16(c.tx*32+foot[0]*16),y=i16(c.ty*32+foot[1]*16),state=2}}
  alive:=[2]bool{true,true};hp:=[2]int{150,1000};orders:[2]w.Move_Order;attacks:[2]w.Attack_Order;builds:[2]w.Build_Order;construction:[2]w.Construction_State;tasks:[2]w.Harvest_Order;transport:[2]w.Transport_State
  runtime_world:=world;runtime_world.units=units[:];runtime_world.terrain_flags=c.base
  m:=w.Match_State{world=runtime_world,assets={rules=rules[:],movement_masks=trace.tables.masks[:],movement_flags=trace.tables.movement_flags[:]},motions=motions[:],alive=alive[:],hit_points=hp[:],orders=orders[:],attacks=attacks[:],build_orders=builds[:],construction=construction[:],harvest_orders=tasks[:],transport=transport[:]}
  m.offline_relationships[0][0]=1
  accepted:=false
  if c.order==23 {accepted=w.start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,0,1)}
  else {tasks[0]={source=.Oil,cargo_flags=0x20};accepted=w.start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,0)}
  route:=orders[0]
  // Admission queues an order even when the separate arrival test succeeds.
  // Full-updater timing is checked by war2_oil_memory; this chain supplies visits.
  if !accepted || !route.active || !route.native_pending || route.native_target!=2 || route.native_order!=c.order || ([2]int{int(route.native_goal_x),int(route.native_goal_y)})!=c.command_goal || len(route.path)!=0 {fmt.eprintln("Connected tanker admission differs",i,route,c.command_goal);os.exit(1)}
  for expected,visit in c.chain {
   visits+=1
   x,y:=w.motion_tile_anchor(motions[0],units[0],&m.assets)
   if x!=expected.x || y!=expected.y {fmt.eprintln("Tanker chain anchor differs",i,visit,x,y,expected);os.exit(1)}
   cold:=len(orders[0].path)==0
   ready:=false
   if orders[0].active {ready=w.match_point_prepare_motion(&m,0)}
   if expected.arrived {
    if ready || orders[0].active || tasks[0].route_blocked {fmt.eprintln("Tanker arrival handoff differs",i,visit);os.exit(1)}
    continue
   }
   if !expected.found {
    if ready || orders[0].active || !tasks[0].route_blocked {fmt.eprintln("Tanker no-cache result differs",i,visit);os.exit(1)}
    continue
   }
   if !expected.admitted {
    if ready || !orders[0].active || orders[0].native_wait==0 {fmt.eprintln("Tanker blocked admission differs",i,visit);os.exit(1)}
    continue
   }
   if !ready || orders[0].next>=len(orders[0].path) {fmt.eprintln("Tanker cache consumption differs",i,visit,orders[0]);os.exit(1)}
   if cold {refills+=1}
   point:=orders[0].path[orders[0].next]
   if ([2]int{int(point.x),int(point.y)})!=expected.next {fmt.eprintln("Tanker next waypoint differs",i,visit,point,expected);os.exit(1)}
   motions[0].x,motions[0].y=point.x*32+16,point.y*32+16
   w.tick_move_order(nil,&motions[0],units[0],&m.assets,&orders[0])
  }
  w.move_order_clear(&orders[0])
 }
 if arrived==0 || planned==0 || failed==0 {os.exit(1)}
 fmt.println("PASS 768 original tanker admissions/arrivals/caches/SQM cleanup; no captured dependencies",arrived,planned,failed)
 fmt.println("PASS connected tanker admission and",visits,"supplied-anchor visits, including",refills,"cache chunks; pixel animation/reservation/dispatcher cadence excluded")
}
