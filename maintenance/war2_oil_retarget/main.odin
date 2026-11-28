package main
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

Snapshot :: struct {logical,pixels,goal:[2]int,order,queued,target,cargo:u8,oil:int,motion:[7]int}
main :: proc() {
 context.allocator=context.temp_allocator
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.allocator);if err!=nil {os.exit(1)}
 trace:struct {source_sha256:string,cases:[]struct {kind,old_kind,new_kind:u8,manual:bool,availability,moment:string,loss:Snapshot,before,frames:[]Snapshot}}
 if json.unmarshal(raw,&trace)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=96 {os.exit(1)}
 visits,reserved,odd:=0,0,0
 for c,i in trace.cases {
  visits+=len(c.before)+len(c.frames)
  expected:=c.frames[len(c.frames)-1]
  if c.moment!="before" {if c.loss.logical==([2]int{c.loss.pixels[0]/32,c.loss.pixels[1]/32}) || ((c.loss.logical[0]|c.loss.logical[1])&1)!=0 {os.exit(1)};reserved+=1}
  if c.moment=="odd-pixels" {if ((c.loss.pixels[0]/32|c.loss.pixels[1]/32)&1)==0 {os.exit(1)};odd+=1}
  rules:=make([]w.Unit_Rule,128)
  rules[c.kind]={kind=int(c.kind),flags=0x208,movement_class=2,footprint_w=1,footprint_h=1,max_hp=150}
  rules[c.old_kind]={kind=int(c.old_kind),flags=0x1010020,footprint_w=3,footprint_h=3,max_hp=1000}
  rules[c.new_kind]={kind=int(c.new_kind),flags=0x1010020,footprint_w=3,footprint_h=3,max_hp=1000}
  rules[86]={kind=86,flags=0x820,footprint_w=3,footprint_h=3,max_hp=1000}
  units:=[4]w.Placed_Unit{{kind=c.kind,owner=0},{kind=c.old_kind,owner=0,x=14,y=12},{kind=c.new_kind,owner=0,x=24,y=24},{kind=86,owner=0,x=8,y=24}}
  // Supply the original decision's logical anchor. Arena's per-update pixel
  // and destination-reservation timing is deliberately NOT compared here.
  units[0].x,units[0].y=u16(expected.logical[0]),u16(expected.logical[1])
  motions:=[4]w.Native_Motion{{x=i16(expected.logical[0]*32+16),y=i16(expected.logical[1]*32+16),state=2},{x=14*32+48,y=12*32+48},{x=24*32+48,y=24*32+48},{x=8*32+48,y=24*32+48}}
  alive:=[4]bool{true,false,c.availability!="absent",true};hp:=[4]int{150,0,1000,1000};orders:[4]w.Move_Order;attacks:[4]w.Attack_Order;builds:[4]w.Build_Order;construction:[4]w.Construction_State
  tasks:=[4]w.Harvest_Order{{active=true,source=.Oil,phase=.To_Depot,depot=1,mine=-1 if c.manual else 3,return_only=c.manual,cargo_flags=c.loss.cargo},{},{},{}}
  if c.availability=="unfinished" {construction[2]={active=true,complete=false}}
  terrain,regions:=make([]u16,1024),make([]u16,1024);for &v in terrain {v=0x40};for &v in regions {v=0x4000}
  if c.availability=="other-region" {for y in 24..<27 {for x in 24..<27 {regions[y*32+x]=0x4001}}}
  masks:=[4]u16{0x9ce,0x200,0x903,0x901};flags:=[4]u16{0,6,10,10}
  script:=[1]u8{0} // No script is executed by this decision/cache comparison.
  m:=w.Match_State{world={width=32,height=32,units=units[:],terrain_flags=terrain,region_ids=regions},assets={script=script[:],rules=rules,movement_masks=masks[:],movement_flags=flags[:]},motions=motions[:],alive=alive[:],hit_points=hp[:],orders=orders[:],attacks=attacks[:],build_orders=builds[:],construction=construction[:],harvest_orders=tasks[:]}
  m.world.player_resources[0].oil=1000
  orders[0]={active=true,native_point=true,native_order=24,native_target=2,native_goal_x=14,native_goal_y=12}
  if w.match_harvest_update_goal(&m,0) {os.exit(1)}
  w.match_advance_oil_work(&m)
  chosen:=2 if tasks[0].active else 0
  if chosen!=int(expected.target) || tasks[0].cargo_flags!=expected.cargo || tasks[0].return_only!=c.manual || tasks[0].mine!=(-1 if c.manual else 3) || m.world.player_resources[0].oil!=expected.oil || tasks[0].route_blocked {fmt.eprintln("Tanker replacement/idle decision differs",i,tasks[0],expected);os.exit(1)}
  if chosen==2 {
   if tasks[0].depot!=2 || orders[0].native_target!=3 || orders[0].native_order!=24 || ([2]int{int(orders[0].native_goal_x),int(orders[0].native_goal_y)})!=expected.goal {fmt.eprintln("Replacement admission differs",i,orders[0],expected);os.exit(1)}
  } else if orders[0].active || tasks[0].phase!=.Wait_Depot || tasks[0].depot!=-1 {os.exit(1)}
 }
 fmt.printf("PASS 96 connected replacement/idle decisions from %d native updater visits; %d reserved and %d odd-pixel loss inputs. Per-update Arena motion timing is not compared.\n",visits,reserved,odd)
}
