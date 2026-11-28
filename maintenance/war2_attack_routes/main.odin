package main
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {
  source_sha256:string,tables:struct{masks:[4]u16,kind_flags:[110]u32},flags,regions:[]u16,
  admissions:[]struct{kind:u8,enhanced:bool,sx,sy,tx,ty:int,flags,regions:[]u16,goal,memory:[2]int,remembered,queued,cache_index:u8},
  finishes:[]struct{kind:u8,enhanced:bool,cooldown:u8,dx,dy:int,goal:[2]int,queued,remembered,next_cooldown,cache_index:u8,aggressor,result:u32},
  idle:[]struct{cooldown,order,queued,remembered,next_cooldown:u8},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.admissions)!=576 || len(trace.finishes)!=2916 || len(trace.idle)!=3 {os.exit(1)}
 clipped:=0
 for c,i in trace.admissions {
  world:=w.Pud{width=32,height=32,terrain_flags=c.flags,region_ids=c.regions}
  x,y:=w.native_point_move_goal(&world,trace.tables.masks[0],trace.tables.kind_flags[c.kind],c.sx,c.sy,c.tx,c.ty)
  expected_memory:=[2]int{};if c.enhanced {expected_memory={c.tx,c.ty}}
  if c.goal!=([2]int{x,y}) || c.memory!=expected_memory || c.remembered!=(10 if c.enhanced else 60) || c.queued!=10 || c.cache_index!=20 {fmt.eprintln("Attack-move admission differs",i,c.kind,x,y,c.goal,c.memory);os.exit(1)}
  if x!=c.tx || y!=c.ty {clipped+=1}
 }
 world:=w.Pud{width=32,height=32,terrain_flags=trace.flags,region_ids=trace.regions}
 for c,i in trace.finishes {
  resume:=w.native_attack_move_resume(c.dx,c.dy,c.cooldown,c.enhanced)
  goal:=[2]int{16,16}
  if resume.resume {goal[0],goal[1]=w.native_point_move_goal(&world,trace.tables.masks[0],trace.tables.kind_flags[c.kind],20+c.dx,20+c.dy,20,20)}
  if c.goal!=goal || c.queued!=(10 if resume.resume else 2) || c.remembered!=(60 if resume.clear else 10) || c.next_cooldown!=resume.cooldown || c.cache_index!=(20 if resume.resume else 7) || c.aggressor!=0 || c.result!=1 {fmt.eprintln("Attack-move finish differs",i,c,resume,goal);os.exit(1)}
 }
 for c in trace.idle {if c.order!=2 || c.queued!=60 || c.remembered!=10 || c.next_cooldown!=c.cooldown {fmt.eprintln("Immediate idle changed remembered attack-move",c);os.exit(1)}}
 if clipped==0 {os.exit(1)}
 fmt.println("PASS 576 full attack-move admissions/clips (no captures), 2916 finish/reissue paths (script init captured), 3 supplied immediate-idle transitions; not full dispatcher")
}
