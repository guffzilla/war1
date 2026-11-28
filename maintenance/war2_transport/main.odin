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
  gates:[]struct{kind,movement:int,owner,target_owner:u8,target_flags:u32,board:bool},
  boarding:[]struct{dx,dy,order,hp,x,y,slot,passenger_order:int,full,hidden,linked:bool},
  destinations:[]struct{current,order:u8,shore,same_region,blocked,same_goal,goal_shore,guard:bool},
  timers:[]struct{flags:u16,mana,regen,after_mana,after_regen:int,timers:[6]int},
  cards:[]struct{slot:int,icon:u16,predicate,callback,label:int},
  visibility:[]struct{count,mask:int,visible:bool},
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.gates)!=72 || len(trace.boarding)!=486 || len(trace.destinations)!=384 || len(trace.timers)!=36 || len(trace.cards)!=2 || len(trace.visibility)!=256 {os.exit(1)}
 for c,i in trace.gates {if w.native_transport_board_allowed(c.movement,c.owner,c.target_owner,c.target_flags)!=c.board {fmt.eprintln("Board gate differs",i,c);os.exit(1)}}
 for c,i in trace.destinations {if w.native_transport_destination_order(c.current,c.shore,c.same_region,c.blocked,c.same_goal,c.goal_shore,c.guard)!=c.order {fmt.eprintln("Destination order differs",i,c);os.exit(1)}}
 for c,i in trace.boarding {
  units:=[2]w.Placed_Unit{{kind=2},{kind=28}}
  rules:[110]w.Unit_Rule;rules[2]={footprint_w=1,footprint_h=1};rules[28]={footprint_w=1,footprint_h=1}
  alive:=[2]bool{true,true};hp:=[2]int{23,150};selected:=[2]bool{true,false};carriers:=[2]int{-1,-1}
  motions:=[2]w.Native_Motion{{x=i16((12+c.dx)*32+16),y=i16((12+c.dy)*32+16)},{x=400,y=400}}
  states:[2]w.Transport_State;states[1].native_order=u8(c.order)
  if c.full {for &id in states[1].cargo {id=3}}
  moves:[2]w.Move_Order;attacks:[2]w.Attack_Order;build:[2]w.Build_Order;harvest:[2]w.Harvest_Order
  m:=w.Match_State{world=w.Pud{units=units[:]},assets=w.Unit_Assets{rules=rules[:]},alive=alive[:],hit_points=hp[:],selected_flags=selected[:],selected=0,motions=motions[:],transport=states[:],orders=moves[:],attacks=attacks[:],build_orders=build[:],harvest_orders=harvest[:],passenger_carriers=carriers[:]}
  near:=w.native_transport_board_in_range(12+c.dx,12+c.dy,12,12)
  loaded:=false;if near {loaded=w.match_board_passenger(&m,0,1)}
  expected:=near && c.order==32 && !c.full
  if loaded!=expected || c.hidden!=loaded || c.linked!=loaded || c.hp!=hp[0] || c.passenger_order!=(36 if loaded else 34) || c.slot!=(0 if loaded else (2 if c.full else 65535)) {fmt.eprintln("Board mutation differs",i,c,loaded);os.exit(1)}
  x,y:=w.motion_tile_anchor(m.motions[0],units[0],&m.assets)
  if x!=c.x || y!=c.y || alive[0]==loaded || selected[0]==loaded || m.selected!=(-1 if loaded else 0) {fmt.eprintln("Board placement/selection differs",i,c,x,y);os.exit(1)}
 }
 for c,i in trace.timers {
  units:=[1]w.Placed_Unit{{kind=10}};rules:[110]w.Unit_Rule;rules[10].flags=0x20000
  live:=[1]bool{c.flags&7==0};mana:=[1]int{c.mana};regen:=[1]int{c.regen}
  invis:=[1]int{9};armor:=[1]int{8};blood:=[1]int{7};speed:=[1]int{-6};shield:=[1]int{4}
  assets:=w.Unit_Assets{rules=rules[:]}
  w.advance_spell_mana(&assets,units[:],live[:],mana[:],regen[:]);w.advance_spell_invisibility(invis[:],live[:]);w.advance_spell_unholy_armor(armor[:],live[:]);w.advance_spell_bloodlust(blood[:],live[:]);w.advance_spell_speed_modifiers(speed[:],live[:]);w.advance_spell_flame_shield(shield[:],live[:])
  got:=[6]int{invis[0],armor[0],blood[0],speed[0],0 if live[0] else 5,shield[0]}
  if c.after_mana!=mana[0] || c.after_regen!=regen[0] || c.timers!=got {fmt.eprintln("Hidden timer differs",i,c,got,mana,regen);os.exit(1)}
 }
 for c,i in trace.cards {if c.slot!=2 || c.icon!=w.hud_transport_icon(u8(28+i),2,0) || c.predicate!=0x4e4850 || c.callback!=0x4d8b90 || c.label!=405 {fmt.eprintln("Native transport card differs",i,c);os.exit(1)}}
 for c,i in trace.visibility {if w.hud_transport_unload_visible(c.count,1 if c.mask!=0 else 0)!=c.visible {fmt.eprintln("Cargo card visibility differs",i,c);os.exit(1)}}
 fmt.println("PASS 72 original boarding gates, 486 boarding mutations, 384 destination orders, 36 live/hidden/dead timers, 256 cargo-card predicates and 2 installed-icon descriptors (captured dependencies documented)")
}
