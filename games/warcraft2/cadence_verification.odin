package warcraft2

import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:crypto/sha2"

Dispatcher_Cadence_Case :: struct {
 category:string,kind,state,direction:u8,
 frames:[]struct {motion:Native_Motion,visits:int},
}

cadence_motion_equal :: proc(a,b:Native_Motion) -> bool {
 // Sound callbacks and renderer dirty flags are outside this fixture scope.
 return a.x==b.x && a.y==b.y && a.pc==b.pc && a.wait==b.wait && a.state==b.state && a.frame==b.frame && a.direction==b.direction
}

verify_dispatcher_cadence_case :: proc(assets:Unit_Assets,example:Dispatcher_Cadence_Case) -> bool {
 backing:=context.allocator;tracker:mem.Tracking_Allocator;mem.tracking_allocator_init(&tracker,backing)
 context.allocator=mem.tracking_allocator(&tracker)
 defer {context.allocator=backing;for address,_ in tracker.allocation_map {_=mem.free(address,backing)};mem.tracking_allocator_destroy(&tracker)}
 if example.category=="projectile" {
  motion:=Native_Motion{x=256,y=256,direction=example.direction,sound=7}
  if !native_effect_motion_start(assets.script,&motion,example.kind,example.state) {return false}
  for frame,tick in example.frames {
   result:=native_motion_tick(assets.script,&motion,0,false)
   if frame.visits!=1 || !result.valid || !cadence_motion_equal(motion,frame.motion) {fmt.println("FAIL projectile dispatcher cadence",example.kind,tick,motion,frame.motion);return false}
  }
  return true
 }
 m:=Match_State{assets=assets,campaign_kind=-1,campaign_mission=-1,campaign_local_player=-1,selected=-1}
 m.world=Pud{width=64,height=64,tiles=make([]u16,4096),terrain_flags=make([]u16,4096),units=make([]Placed_Unit,1)}
 m.world.units[0]={x=7,y=7,kind=example.kind,owner=0}
 match_grow_entity_state(&m);m.alive[0]=true;m.hit_points[0]=10000
 m.motions[0]={x=256,y=256,direction=example.direction,sound=7}
 if !native_motion_start(assets.script,&m.motions[0],example.kind,example.state) {return false}
 if example.state==3 {m.orders[0]={active=true,path=make([]Move_Point,1)};m.orders[0].path[0]={45,7}}
 if example.category=="loaded-unit" {m.harvest_orders[0].cargo_flags=0x20}
 for frame,tick in example.frames {
  match_step(&m)
  if frame.visits!=1 || !cadence_motion_equal(m.motions[0],frame.motion) {fmt.println("FAIL match dispatcher cadence",example.kind,example.state,tick,m.motions[0],frame.motion);return false}
 }
 return true
}

verify_native_dispatcher_cadence :: proc(data_dir,fixture_path:string) -> bool {
 raw,err:=os.read_entire_file(fixture_path,context.temp_allocator);if err!=nil {fmt.eprintln("Missing dispatcher cadence trace");return false}
 trace:struct {source_sha256,script_sha256,dispatcher:string,cases:[]Dispatcher_Cadence_Case}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || trace.dispatcher!="004eea80" || len(trace.cases)!=26 {return false}
 assets,ok:=load_unit_assets(nil,0,data_dir);if !ok {return false};defer destroy_unit_assets(&assets)
 hash:sha2.Context_256;sha2.init_256(&hash);sha2.update(&hash,assets.script);digest:[32]u8;sha2.final(&hash,digest[:])
 hex:[64]u8;alphabet:=string("0123456789abcdef")
 for byte,i in digest {hex[i*2]=alphabet[byte>>4];hex[i*2+1]=alphabet[byte&15]}
 if string(hex[:])!=trace.script_sha256 {fmt.eprintln("Dispatcher script identity mismatch");return false}
 ticks:=0
 for example in trace.cases {if !verify_dispatcher_cadence_case(assets,example) {return false};ticks+=len(example.frames)}
 fmt.printf("PASS original dispatcher animation cadence: %d cases, %d ticks (steady animation; order/effect callbacks excluded)\n",len(trace.cases),ticks)
 return true
}

verify_native_ranged_prerequisite :: proc(fixture_path:string) -> bool {
 raw,error:=os.read_entire_file(fixture_path,context.temp_allocator);if error!=nil {return false}
 trace:struct {source_sha256,function:string,cases:[]struct {owner:int,keep,castle:u16,expected:bool}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || trace.function!="004ad500" || len(trace.cases)!=96 {return false}
 for example in trace.cases {
  if example.owner<0 || example.owner>=16 {return false}
  world:Pud;world.ai_unit_kind_counts.keeps[example.owner]=example.keep;world.ai_unit_kind_counts.castles[example.owner]=example.castle
  if native_player_has_ranged_upgrade_prerequisite(&world,example.owner)!=example.expected {fmt.eprintln("FAIL original ranged research prerequisite",example);return false}
 }
 fmt.printf("PASS original ranged research prerequisite: %d cases\n",len(trace.cases));return true
}
