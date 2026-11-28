package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import w "../../games/warcraft2"
main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {source_sha256:string,flags:[]u32,wrapper:[]struct{destination:int,args:[]int},cards:[]struct{slot,icon,callback,label:int},contexts:[]struct{present:bool,relationship:u8,command:int},points:[]struct{sx,sy,x,y,w,h:int,result:[2]int},commands:[]struct{targeted:bool,region:i16,terrain:u16,order:int},blasts:[]struct{cells:[8]int,hp:[4]int,invulnerable:[4]bool,owners:[4]int,after_hp:[4]int,damage:[]struct{victim,amount:int},effects:[]int,self_removed:bool,terrain_calls:int,sound:[][2]int}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.contexts)!=8 || len(trace.points)!=1024 || len(trace.flags)!=110 || len(trace.commands)!=84 || len(trace.blasts)!=512 || len(trace.cards)!=2 || len(trace.wrapper)!=1 || trace.wrapper[0].args[0]!=19 {os.exit(1)}
 for flags,kind in trace.flags {if w.native_demolition_allowed(w.Unit_Rule{flags=flags})!=(kind==14 || kind==15) {os.exit(1)}}
 for card,i in trace.cards {if card.slot!=8 || card.icon!=142+i || card.label!=406 || card.callback!=0x4d8a50 {fmt.eprintln("Card differs",card);os.exit(1)}}
 for c in trace.contexts {if w.native_demolition_context_command(c.present,c.relationship)!=c.command {os.exit(1)}}
 for p in trace.points {x,y:=w.native_demolition_target_point(p.sx,p.sy,p.x,p.y,p.w,p.h);if x!=p.result[0] || y!=p.result[1] {os.exit(1)}}
 for c in trace.commands {if got:=w.native_demolition_order(c.targeted,c.region,c.terrain);got!=c.order {fmt.eprintln("Command differs",c,got);os.exit(1)}}
 for c in trace.blasts {
  victims,count:=w.native_demolition_unique_victims(c.cells)
  if !c.self_removed || c.terrain_calls!=1 || len(c.effects)!=count || len(c.sound)!=1 || c.sound[0]!=([2]int{12,12}) {os.exit(1)}
  hp:=c.hp;cursor:=0
  for id,i in victims[:count] {
   if c.effects[i]!=id {os.exit(1)}
   for _ in 0..<2 {
    if hp[id-1]==0 {break}
    if cursor>=len(c.damage) || c.damage[cursor].victim!=id || c.damage[cursor].amount!=200 {os.exit(1)}
    cursor+=1;hp[id-1]=w.native_demolition_after_hit(hp[id-1],1 if c.invulnerable[id-1] else 0)
   }
  }
  if cursor!=len(c.damage) || hp!=c.after_hp {fmt.eprintln("Blast differs",c,hp);os.exit(1)}
 }
 fmt.println("PASS original demolition wrapper/cards, 84 command choices and 512 deduplicated unit blasts, 8 context clicks and 1,024 building target points (terrain/effects/removal captured)")
}
