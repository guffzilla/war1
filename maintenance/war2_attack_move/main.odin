package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import w "../../games/warcraft2"
main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {
  source_sha256:string,startup_mode,startup_pool_capacity,attack_callback:int,
  dispatch:[]struct {enhanced:int,targeted:bool,terrain:u16,order,remembered,goal_x,goal_y:int},
  resumes:[]struct {enhanced,dx,dy:int,cooldown:u8,calls:[]struct {destination:int,args:[]int},remembered:int,next_cooldown:u8,order:int},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || trace.startup_pool_capacity!=w.PROJECTILE_POOL_CAPACITY || trace.attack_callback!=0x4d8250 || len(trace.dispatch)!=32 || len(trace.resumes)!=486 || (trace.startup_mode!=0)!=w.NATIVE_ENHANCED_ORDERS {os.exit(1)}
 for c in trace.dispatch {
  order:=w.native_attack_coordinate_order(c.targeted,c.terrain)
  remembered:=60;gx,gy:=0,0
  if c.enhanced!=0 && order==10 {remembered=10;gx,gy=20,21}
  if order!=c.order || remembered!=c.remembered || gx!=c.goal_x || gy!=c.goal_y {fmt.eprintln("Attack dispatch differs",c,order);os.exit(1)}
 }
 for c in trace.resumes {
  got:=w.native_attack_move_resume(c.dx,c.dy,c.cooldown,c.enhanced!=0)
  remembered:=60 if got.clear else 10
  order:=60 if got.resume else 2
  if c.remembered!=remembered || c.next_cooldown!=got.cooldown || c.order!=order || len(c.calls)!=(2 if got.resume else 0) {fmt.eprintln("Resume differs",c,got);os.exit(1)}
  if got.resume {
   if c.calls[0].destination!=0x4dfee0 || len(c.calls[0].args)!=2 || c.calls[0].args[1]!=2 || c.calls[1].destination!=0x4ef210 || len(c.calls[1].args)!=5 || c.calls[1].args[1]!=20 || c.calls[1].args[2]!=20 || c.calls[1].args[3]!=0 || c.calls[1].args[4]!=0x4d82e0 {os.exit(1)}
  }
 }
 fmt.println("PASS original enhanced-mode startup / 400-slot pool, 32 Attack dispatches and 486 coordinate resume decisions (resume animation/path setup captured)")
}
