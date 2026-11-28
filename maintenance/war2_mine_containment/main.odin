package main
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {
  source_sha256:string,tables:struct{masks,movement:[4]u16,mine_rect:[2]int},
  entries:[]struct{kind:u8,x,y,stock:int,count,cargo,timer,order,next_count,mine_frame:u8,next_stock:int,logical,pixels:[2]int,hidden:bool,result:int},
  exits:[]struct{kind:u8,x,y:int,have_depot:bool,flags:[]u16,goal,result:[2]int,found,hidden:bool,timer,queued,next_count,mine_frame:u8},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.entries)!=256 || len(trace.exits)!=512 || trace.tables.mine_rect!=([2]int{3,3}) {os.exit(1)}
 for c,i in trace.entries {
  entry:=w.native_mine_entry(c.stock,c.count,0x90,1 if c.count>0 else 0)
  if entry.stock!=c.next_stock || entry.count!=c.next_count || entry.cargo!=c.cargo || entry.hidden!=c.hidden || entry.timer!=c.timer || entry.order!=c.order || entry.frame!=c.mine_frame || c.logical!=([2]int{c.x,c.y}) || c.pixels!=([2]int{c.x*32,c.y*32}) || c.result!=0 {fmt.eprintln("Contained-entry transition differs",i,entry);os.exit(1)}
 }
 masks,movement:=trace.tables.masks,trace.tables.movement
 assets:=w.Unit_Assets{movement_masks=masks[:],movement_flags=movement[:]}
 found,failed:=0,0
 for c,i in trace.exits {
  world:=w.Pud{width=32,height=32,terrain_flags=c.flags}
  x,y,ok:=w.native_mine_exit_tile(&world,&assets,c.x,c.y,c.goal[0],c.goal[1],-1)
  if ok!=c.found || ok && c.result!=([2]int{x,y}) || c.hidden==ok || c.next_count!=0 || c.mine_frame!=0 || c.queued!=(24 if c.have_depot else 2) || c.timer!=w.NATIVE_MINE_EXIT_WAIT {fmt.eprintln("Mine exit transition differs",i,x,y,ok,c.result);os.exit(1)}
  if ok {found+=1}else{failed+=1}
 }
 if found==0 || failed==0 {os.exit(1)}
 fmt.println("PASS 256 supplied contained-entry transitions and 512 native exit selections/failures; visibility/selection/depletion/retirement captured; not first-entry/dispatcher timing")
}
