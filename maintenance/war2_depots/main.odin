package main
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

Candidate :: struct {id:int,kind,owner:u8,x,y:int,ready:bool}
Case :: struct {kind,owner,cargo:u8,x,y:int,regions:[]u16,candidates:[]Candidate,order:[]int,found:bool,selected:int}
Tables :: struct {flags:[110]u32,footprints:[220]i16}

runtime_selection :: proc(c:Case,tables:Tables) -> bool {
 rules:[110]w.Unit_Rule
 for &rule,i in rules {rule={kind=i,flags=tables.flags[i],footprint_w=int(tables.footprints[i*2]),footprint_h=int(tables.footprints[i*2+1])}}
 units:[9]w.Placed_Unit;motions:[9]w.Native_Motion;alive:[9]bool;construction:[9]w.Construction_State
 units[0]={kind=c.kind,owner=c.owner,x=u16(c.x),y=u16(c.y)};alive[0]=true
 motions[0]={x=i16(c.x*32+rules[c.kind].footprint_w*16),y=i16(c.y*32+rules[c.kind].footprint_h*16)}
 for d in c.candidates {units[d.id]={kind=d.kind,owner=d.owner,x=u16(d.x),y=u16(d.y)};alive[d.id]=true;construction[d.id]={active=!d.ready};motions[d.id]={x=i16(d.x*32+rules[d.kind].footprint_w*16),y=i16(d.y*32+rules[d.kind].footprint_h*16)}}
 world:=w.Pud{width=64,height=64,units=units[:],region_ids=c.regions}
 assets:=w.Unit_Assets{rules=rules[:]}
 index,route,found,handled:=w.find_native_harvest_depot_route(&world,&assets,motions[:],alive[:],0,construction[:],c.cargo)
 defer w.move_order_clear(&route)
 // A route can fail independently after selection; it must not select another
 // depot. The native selector itself performs no path search.
 return handled && index==(c.selected if c.found else -1) && (!found || c.found)
}

main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {source_sha256:string,tables:Tables,cases:[]Case}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=2048 {os.exit(1)}
 runtime_count,found,naval,empty:=0,0,0,0
 for c,i in trace.cases {
  world:=w.Pud{width=64,height=64,region_ids=c.regions}
  candidates:[8]w.Native_Harvest_Depot
  if len(c.regions)!=4096 || len(c.candidates)!=8 || len(c.order)>8 {os.exit(1)}
  for id,j in c.order {
   d:=c.candidates[id-1]
   if d.id!=id {os.exit(1)}
   candidates[j]={id=id,owner=d.owner,x=d.x,y=d.y,width=int(trace.tables.footprints[d.kind*2]),height=int(trace.tables.footprints[d.kind*2+1]),flags=trace.tables.flags[d.kind],ready=d.ready}
  }
  selected:=w.native_harvest_depot_select(&world,c.x,c.y,c.owner,trace.tables.flags[c.kind],c.cargo,candidates[:len(c.order)])
  if selected!=c.selected || (selected!=0)!=c.found {fmt.eprintln("Original depot selection differs",i,c.selected,selected);os.exit(1)}
  if c.found {found+=1}else{empty+=1}
  if trace.tables.flags[c.kind]&8!=0 {naval+=1}
  if i%4==0 || i%4==3 {if !runtime_selection(c,trace.tables) {fmt.eprintln("Connected depot selection differs",i);os.exit(1)};runtime_count+=1}
 }
 if found==0 || empty==0 || naval==0 || runtime_count!=1024 {os.exit(1)}
 fmt.println("PASS 2048 original depot selections/owner-list creations; no captured dependencies; 1024 connected Odin selections (route success is separate)")
}
