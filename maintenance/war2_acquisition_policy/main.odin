package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import w "../../games/warcraft2"

main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 Call :: struct {destination:int,args:[]int}
 trace:struct {source_sha256:string,flags:[]u32,
  cases:[]struct {kind,victim:int,invisible,computer,remembered,enhanced,present,same,invalid:bool,calls:[]Call},
  workers:[]struct {kind,threat:int,present,attack:bool,callback:int},
  remembered:[]struct {attacker,status:int,hostile,active:bool,previous,result:int},
  flee:[]struct {kind,status,order,width,x,y:int,runtime_flags:u16,facing:u8,seed:u32,targeted,fled:bool,goal_x,goal_y:int,after_seed:u32,threat_cleared:bool},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.flags)!=110 || len(trace.cases)!=17380 || len(trace.workers)!=440 || len(trace.remembered)!=5280 || len(trace.flee)!=2048 {os.exit(1)}
 for c in trace.cases {
  rule:=w.Unit_Rule{kind=c.kind,flags=trace.flags[c.kind]}
  branch:=w.native_acquisition_branch(rule,c.invisible,c.computer,c.enhanced,c.remembered,c.invalid,!c.invalid)
  expected:[4]int;count:=0;callback:=0x4d84b0
  #partial switch branch {
  case .NONE:
  case .INVALID_AGGRESSOR:expected[0]=0x4a9090;count=1
  case .RETALIATE:expected[0]=0x4a8bb0;count=1
  case .WORKER_AI:expected[0]=0x4dad80;expected[1]=0x4a8bb0;count=2
  case .TANKER_AI:expected[0]=0x4db3b0;expected[1]=0x4a8bb0;count=2
  case .CASTER,.DEMOLITION,.ORDINARY:
   expected[0]=0x4a8e00;count=1
   if c.present && !c.same && w.native_acquisition_accepts_candidate(branch,w.Unit_Rule{flags=trace.flags[c.victim]}) {expected[count]=0x4ef210;count+=1}
   if branch==.CASTER {expected[count]=0x4a8bb0;count+=1}
   if branch==.DEMOLITION {callback=0x4d8510}
  }
  if len(c.calls)!=count {fmt.eprintln("Policy call count differs",c,branch,count);os.exit(1)}
  for call,i in c.calls {if call.destination!=expected[i] || call.destination==0x4ef210 && (len(call.args)!=5 || call.args[4]!=callback) {fmt.eprintln("Policy differs",c,branch);os.exit(1)}}
 }
 for c in trace.workers {
  got:=w.native_worker_attack_move_retaliates(w.Unit_Rule{flags=trace.flags[c.kind]},w.Unit_Rule{flags=trace.flags[c.threat]},c.present)
  if got!=c.attack || c.attack && c.callback!=0x4d8250 {fmt.eprintln("Worker retaliation differs",c,got);os.exit(1)}
 }
 for c in trace.remembered {
  got:=0
  if c.previous==1 {got=2}
  if w.native_can_remember_aggressor(c.previous==1,c.hostile,c.active,c.status!=0,trace.flags[c.attacker]) {got=1}
  if got!=c.result {fmt.eprintln("First aggressor differs",c,got);os.exit(1)}
 }
 for c in trace.flee {
  fled:=w.native_retaliation_flee_allowed(c.status,c.order,c.targeted)
  seed:=c.seed;x,y:=0,0
  if fled {x,y=w.native_retaliation_flee_destination(c.x,c.y,c.width,c.runtime_flags,c.facing,&seed)}
  if fled!=c.fled || x!=c.goal_x || y!=c.goal_y || seed!=c.after_seed || c.threat_cleared!=(fled || c.status==3) {fmt.eprintln("Flee decision differs",c,fled,x,y,seed);os.exit(1)}
 }
 fmt.println("PASS 17380 native acquisition policies, 440 worker retaliations, 5280 first-aggressor assignments and 2048 flee decisions / RNG states (scanner/AI/neighbor assist/setup captured)")
}
