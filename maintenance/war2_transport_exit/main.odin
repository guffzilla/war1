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
  movement:[]struct{index:int,flags,mask:u16},
  searches:[]struct{movement_class,sx,sy,tx,ty,w,h,limit,region,x,y:int,restricted,found:bool,flags,regions:[]u16},
  exits:[]struct{sx,sy,x,y:int,flags:[]u16,found:bool,unit_flags:u16,events:[]int},
  unloads:[]struct{sx,sy,order,slot,x,y,passenger_order:int,present,found,hidden,slot_cleared:bool,flags,regions:[]u16,events:[]int},
  reservations:[]struct{order,mask:int,found:bool,slots:[6]int},
  dispatches:[]struct{shoreline,mask:int,events:[]int},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.searches)!=480 || len(trace.exits)!=160 || len(trace.unloads)!=480 || len(trace.reservations)!=384 || len(trace.dispatches)!=384 {os.exit(1)}
 masks,flags:[64]u16;rules:[110]w.Unit_Rule
 rules[2]={kind=2,footprint_w=1,footprint_h=1};rules[28]={kind=28,footprint_w=2,footprint_h=2}
 for c in trace.movement {masks[c.index]=c.mask;flags[c.index]=c.flags}
 assets:=w.Unit_Assets{rules=rules[:],movement_masks=masks[:],movement_flags=flags[:]}
 for c,i in trace.searches {
  world:=w.Pud{width=32,height=32,terrain_flags=c.flags,region_ids=c.regions}
  x,y,found:=w.native_builder_reposition_tile(&world,&assets,c.movement_class,c.sx,c.sy,c.tx,c.ty,c.w,c.h,-1,nil,nil,c.limit,c.region if c.restricted else -1)
  if found!=c.found || found && (x!=c.x || y!=c.y) {fmt.eprintln("Search differs",i,x,y,found,c.x,c.y,c.found);os.exit(1)}
 }
 for c,i in trace.exits {
  world:=w.Pud{width=32,height=32,terrain_flags=c.flags}
  x,y,found:=w.native_builder_reposition_tile(&world,&assets,0,c.sx,c.sy,c.sx,c.sy,2,2,-1,nil,nil)
  retired:=false
  for e in c.events {if e==0x4ee380 {retired=true}}
  if found!=c.found || found && (x!=c.x || y!=c.y) || retired==found || c.unit_flags!=(0 if found else 10) {fmt.eprintln("Builder exit differs",i,x,y,found,c);os.exit(1)}
 }
 for c,i in trace.unloads {
  units:=[2]w.Placed_Unit{{kind=28},{kind=2}}
  motions:=[2]w.Native_Motion{{x=i16(c.sx*32+32),y=i16(c.sy*32+32)},{x=i16(c.sx*32+16),y=i16(c.sy*32+16)}}
  // Static flags already include the original SQM occupancy state. Negative
  // moving index in the raw selector avoids adding fixture occupancy again.
  world:=w.Pud{width=32,height=32,units=units[:],terrain_flags=c.flags,region_ids=c.regions}
  x,y,found:=w.native_builder_reposition_tile(&world,&assets,0,c.sx,c.sy,c.sx,c.sy,1,1,-1,nil,nil,6,int(c.regions[c.sy*32+c.sx]))
  eligible:=c.present && (c.order==29 || c.order==32)
  found=found && eligible
  if found!=c.found || found && (x!=c.x || y!=c.y) || c.hidden==found || c.slot_cleared!=(found || !c.present) || c.passenger_order!=(2 if found else 0) {fmt.eprintln("Unload differs",i,x,y,found,c);os.exit(1)}
  // Check the production helper's motion-anchor conversion too, without
  // adding carrier occupancy (these isolated snapshots do not contain it).
  if eligible {
   x2,y2,f2:=w.native_transport_unload_tile(&world,&assets,motions[:],([]bool{false,false}),1,0)
   if f2!=found || f2 && (x2!=x || y2!=y) {fmt.eprintln("Unload wrapper differs",i);os.exit(1)}
  }
 }
 for c,i in trace.reservations {
  slots:[6]int;for j in 0..<6 {slots[j]=j+2 if c.mask&(1<<uint(j))!=0 else -1}
  found:=w.native_transport_reserve_slot(&slots,1,u8(c.order))
  if found!=c.found {fmt.eprintln("Reservation differs",i);os.exit(1)}
  for value,j in slots {if (65535 if value<0 else value)!=c.slots[j] {fmt.eprintln("Cargo slot differs",i,j);os.exit(1)}}
 }
 for c,i in trace.dispatches {
  slots:[6]int;for j in 0..<6 {slots[j]=j+1 if c.mask&(1<<uint(j))!=0 else -1}
  sequence,count:=w.native_transport_unload_sequence(slots)
  if !w.native_transport_unload_all_allowed(u16(c.shoreline)) {count=0}
  if len(c.events)!=count+1 || c.events[count]!=-32 {fmt.eprintln("Unload dispatch differs",i);os.exit(1)}
  for j in 0..<count {if c.events[j]!=sequence[j] {fmt.eprintln("Unload sequence differs",i,j);os.exit(1)}}
 }
 fmt.println("PASS 480 original exit searches, 160 construction exits, 480 passenger unloads, 384 slot reservations and 384 shoreline/reverse-slot dispatches (dependency captures documented)")
}

