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
  initialized_relationships:bool,initialization_rows:[][16]u8,
  tables:struct{masks:[4]u16,kind_flags:[110]u32,order_flags:[60]u16},
  cases:[]struct {
   width,sx,sy,tx,ty,kind,order,movement:int,
   coarse,computer_mode,aggressor,aggressor_dead,found,initialized,after_aggressor,relationship_row:bool,
   player_status:u8,invisibility_ticks:u16,relationships,neutral_relationships:[16]u8,
   cache,after_cache:[20]u8,cache_index,after_index:u8,after_mask:u16,
   flags,after:[]u16,
   occupants:[]struct{x,y:int,owner,animation_state:u8,navigation_flags,status_flags:u16},
  },
  gates:[]struct{active,present,ignore:bool,relation,neutral_relation,owner,animation_state:u8,navigation_flags,status_flags:u16},
  commands:[]struct{kind:u8,sx,sy,tx,ty,gx,gy:int,flags,regions:[]u16,queued,cache_index,wait:u8,navigation,status:u16},
  blocked:[]struct{kind,prior,failures,wait,queued:u8,mode:string,invalidated:bool},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=1536 || len(trace.gates)!=10240 || len(trace.commands)!=384 || len(trace.blocked)!=768 {os.exit(1)}
 initialized,rebuilt,warm,forest,rows,dead_cleared:=0,0,0,0,0,0
 for c,i in trace.cases {
  world:=w.Pud{width=c.width,height=c.width,terrain_flags=c.flags}
  occupants:=make([]w.Native_Waypoint_Occupant,len(c.flags));defer delete(occupants)
  after:=make([]u16,len(c.flags));defer delete(after)
  for u in c.occupants {occupants[u.y*c.width+u.x]={present=true,owner=u.owner,animation_state=u.animation_state,navigation_flags=u.navigation_flags,status_flags=u.status_flags}}
  request:=w.Native_Point_Waypoint_Request{sx=c.sx,sy=c.sy,tx=c.tx,ty=c.ty,mask=trace.tables.masks[c.movement],order_flags=trace.tables.order_flags[c.order],kind_flags=trace.tables.kind_flags[c.kind],player_status=c.player_status,invisibility_ticks=c.invisibility_ticks,coarse=c.coarse,computer_mode=c.computer_mode,aggressor=c.aggressor,aggressor_dead=c.aggressor_dead,relationships=c.relationships,neutral_relationships=c.neutral_relationships,cache=c.cache,cache_index=c.cache_index}
  result:=w.native_point_waypoint_cache(&world,occupants,request,after)
  if result.cache!=c.after_cache || result.cache_index!=c.after_index || result.found!=c.found || result.aggressor!=c.after_aggressor || result.initialized!=c.initialized || result.initialized && (result.mask!=c.after_mask || result.relationship_row!=c.relationship_row) {fmt.eprintln("Point planner entry differs",i,c.kind,c.order,c.movement,"got",result,"expected",c.after_cache,c.after_index,c.found,c.after_mask,c.relationship_row,c.after_aggressor);os.exit(1)}
  for flags,j in after {if flags!=c.after[j] {fmt.eprintln("Point planner scratch cleanup differs",i,j,flags,c.after[j]);os.exit(1)}}
  if result.initialized {initialized+=1} else {warm+=1}
  if result.rebuilt {rebuilt+=1}
  if result.mask!=request.mask {forest+=1}
  if result.relationship_row {rows+=1}
  if c.aggressor && !result.aggressor {dead_cleared+=1}
 }
 for c,i in trace.gates {
  row:[16]u8;for &value in row {value=c.relation}
  neutral:[16]u8;for &value in neutral {value=c.neutral_relation}
  unit:=w.Native_Waypoint_Occupant{present=c.present,owner=c.owner,animation_state=c.animation_state,navigation_flags=c.navigation_flags,status_flags=c.status_flags}
  if w.native_waypoint_ignore_occupant(unit,c.active,row,neutral)!=c.ignore {fmt.eprintln("Occupant predicate differs",i,c);os.exit(1)}
 }
 for c,i in trace.commands {
  world:=w.Pud{width=32,height=32,terrain_flags=c.flags,region_ids=c.regions}
  x,y:=w.native_point_move_goal(&world,trace.tables.masks[0],trace.tables.kind_flags[c.kind],c.sx,c.sy,c.tx,c.ty)
  if x!=c.gx || y!=c.gy || c.queued!=3 || c.cache_index!=20 || c.navigation!=0 || c.status!=0x4000 || c.wait!=10 {fmt.eprintln("Ground Move admission differs",i,c.kind,x,y,"expected",c.gx,c.gy,c.queued,c.cache_index,c.navigation,c.status,c.wait);os.exit(1)}
 }
 for c,i in trace.blocked {
  retry:=w.native_transport_blocked_retry(c.prior,c.mode=="moving_ally" || c.mode=="dead")
  if retry.failures!=c.failures || retry.wait!=c.wait || retry.invalidate!=c.invalidated || retry.stop!=(c.queued==2) {fmt.eprintln("Ground blocked retry differs",i,c,retry);os.exit(1)}
 }
 if warm==0 || initialized==0 || rebuilt==0 || forest==0 || rows==0 || dead_cleared==0 {fmt.eprintln("Missing entry branch coverage");os.exit(1)}
 fmt.println("PASS",len(trace.cases),"original point planner entries/caches/cleanup and",len(trace.gates),"occupant gates; no captured callees")
 fmt.println("Entries:",initialized,"rebuilds:",rebuilt,"cached:",warm,"forest exceptions:",forest,"relation rows:",rows,"stale aggressors cleared:",dead_cleared)
 fmt.println("PASS",len(trace.commands),"coordinate Move admissions/clipping (no captured callees) and",len(trace.blocked),"ground blocked retries (only script initialization captured)")
 if trace.initialized_relationships {
  if len(trace.initialization_rows)!=16 {os.exit(1)}
  for value in trace.initialization_rows[15] {if value!=1 {fmt.eprintln("Fallback row was not initialized to ones");os.exit(1)}}
  fmt.println("PASS original relationship initialization: fallback row 15 is ones (unrelated setup/query/vision captured)")
 }
}
