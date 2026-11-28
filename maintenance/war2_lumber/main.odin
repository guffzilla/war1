package main
import "core:crypto/sha2"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

main :: proc() {
 context.allocator=context.temp_allocator
 if len(os.args)!=3 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.allocator);if err!=nil {os.exit(1)}
 trace:struct{source_sha256,script_sha256:string,tables:[]struct{tree,wall:string},kind_flags:map[string]u32,search:[]struct{width,x,y:int,flags,regions:[]u16,found:bool,result:[2]int},cases:[]struct{era,row:int,kind:u8,modifier:i8,has_depot:bool,frames:[]struct{motion:[9]int,counter,cargo,order,queued:u8,goal:[2]int,rng:u32,claimed:u16},after_tiles,after_flags,after_regions:[]u16}}
 if json.unmarshal(raw,&trace)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.search)!=512 || len(trace.cases)!=48 {os.exit(1)}
 hash_hex :: proc(raw:[]u8) -> string {h:sha2.Context_256;sha2.init_256(&h);sha2.update(&h,raw);d:[32]u8;sha2.final(&h,d[:]);r:=make([]u8,64);a:="0123456789abcdef";for b,i in d {r[2*i]=a[b>>4];r[2*i+1]=a[b&15]};return string(r)}
 script,se:=os.read_entire_file(fmt.tprintf("%s/Rez/script.bin",os.args[2]),context.allocator);if se!=nil || hash_hex(script)!=trace.script_sha256 {os.exit(1)}
 folders:=[4]string{"Forest","Iceland","Swamp","XSwamp"};prefixes:=[4]string{"nf","ni","ns","nx"}
 for t,i in trace.tables {for kind in ([2]string{"tree","wall"}) {data,e:=os.read_entire_file(fmt.tprintf("%s/Art/bgs/%s/%s_%s.bin",os.args[2],folders[i],prefixes[i],kind),context.allocator);if e!=nil || hash_hex(data)!=(t.tree if kind=="tree" else t.wall) {os.exit(1)}}}
 for c,i in trace.search {world:=w.Pud{width=c.width,height=c.width,terrain_flags=c.flags,region_ids=c.regions};x,y,ok:=w.native_lumber_search(&world,c.x,c.y);if ok!=c.found || ([2]int{x,y})!=c.result {fmt.eprintln("Search differs",i,x,y,ok,c.result,c.found);os.exit(1)}}
 visits:=0
 for c,ci in trace.cases {
  table,ok:=w.load_native_tree_table(os.args[2],c.era);if !ok {os.exit(1)}
  ts,fs,rs:=make([]u16,256),make([]u16,256),make([]u16,256);for i in 0..<256 {ts[i]=w.NATIVE_TERRAIN_TILE_TAG;fs[i]=1;rs[i]=0x4000}
  for y in 7..<10 {for x in 8..<11 {i:=y*16+x;ts[i]=w.NATIVE_TERRAIN_TILE_TAG|u16(table.tile_base+c.row-1);fs[i]=0x81;rs[i]=0xfffe}}
  rules:=make([]w.Unit_Rule,128);rules[c.kind]={flags=trace.kind_flags[fmt.tprintf("%d",c.kind)],movement_class=0,footprint_w=1,footprint_h=1,max_hp=30};dk:=u8(76)+c.kind-2;rules[dk]={flags=trace.kind_flags[fmt.tprintf("%d",dk)],footprint_w=3,footprint_h=3,max_hp=600}
  units:=[2]w.Placed_Unit{{kind=c.kind,x=7,y=8},{kind=dk,x=12,y=2}};motions:=[2]w.Native_Motion{{x=7*32+16,y=8*32+16,direction=2,flags=0x20},{x=12*32+48,y=2*32+48}};alive:=[2]bool{true,c.has_depot};hp:=[2]int{30,600};orders:[2]w.Move_Order;attacks:[2]w.Attack_Order;builds:[2]w.Build_Order;construction:[2]w.Construction_State;tasks:=[2]w.Harvest_Order{{active=true,source=.Lumber,native_lumber=true,phase=.Mining,mine=8*16+8,cargo_flags=0x40},{}};masks:=[1]u16{0x9ce}
  m:=w.Match_State{world={width=16,height=16,tiles=ts,terrain_flags=fs,region_ids=rs,units=units[:]},assets={rules=rules,script=script,movement_masks=masks[:]},tree_table=table,tree_table_ok=true,motions=motions[:],alive=alive[:],hit_points=hp[:],orders=orders[:],attacks=attacks[:],build_orders=builds[:],construction=construction[:],harvest_orders=tasks[:],presentation_rng=1}
  _=w.native_motion_start(script,&motions[0],c.kind,4);motions[0].wait=3
  for expected,ti in c.frames {
   result:=w.native_motion_tick(script,&motions[0],c.modifier,false)
   if result.checkpoint {w.match_lumber_work_checkpoint(&m,0)}
   a:=motions[0];actual:=[9]int{int(a.x)-16,int(a.y)-16,int(a.pc),int(a.flags),int(a.wait),int(a.state),int(a.frame),int(a.direction),int(a.sound)}
   order:=u8(23 if tasks[0].phase==.Mining else 24 if tasks[0].active else 2)
   goal:=[2]int{8,8};if order==24 {goal={int(orders[0].native_goal_x),int(orders[0].native_goal_y)}}
   if expected.queued!=60 || goal!=expected.goal {fmt.eprintln("Committed goal differs",ci,ti,goal,expected.goal,expected.queued);os.exit(1)}
   if actual!=expected.motion || tasks[0].work_ticks!=int(expected.counter) || tasks[0].cargo_flags!=expected.cargo || order!=expected.order || m.presentation_rng!=expected.rng || rs[8*16+8]!=expected.claimed {fmt.eprintln("Chop differs",ci,ti,actual,expected,tasks[0],m.presentation_rng);os.exit(1)}
   visits+=1
  }
  sqm:=w.movement_live_sqm(&m.world,&m.assets,m.motions,m.alive)
  for v,i in ts {if v&0x7ff!=c.after_tiles[i]&0x7ff || sqm[i]!=c.after_flags[i] || rs[i]!=c.after_regions[i] {fmt.eprintln("Tree mutation differs",ci,i,v,c.after_tiles[i],sqm[i],c.after_flags[i],rs[i],c.after_regions[i]);os.exit(1)}}
 }
 fmt.printf("PASS 512 original ordered tree searches and 48 arrived chopping sequences / %d updater visits; supplied/captured boundaries recorded in trace.\n",visits)
}
