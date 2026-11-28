package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import "core:crypto/sha2"
import "core:mem"
import w "../../games/warcraft2"

Sequence :: struct {race:int,mode:string,starts:[2]bool,paid:[2][3]int,pending,food_before,food_after,capacity_after,pending_after:int,spawns:[]struct{kind,owner:int,success:bool},bank_after:[3]int}
bank :: proc(m:^w.Match_State) -> [3]int {r:=m.world.player_resources[0];return {r.gold,r.lumber,r.oil}}
check_sequence :: proc(test:Sequence,assets:w.Unit_Assets) -> bool {
 backing:=context.allocator;tracker:mem.Tracking_Allocator;mem.tracking_allocator_init(&tracker,backing);context.allocator=mem.tracking_allocator(&tracker)
 defer {context.allocator=backing;for address,_ in tracker.allocation_map {_=mem.free(address,backing)};mem.tracking_allocator_destroy(&tracker)}
 count:=6 if test.mode=="full" else 5
 m:=w.Match_State{assets=assets,world=w.Pud{width=32,height=32,units=make([]w.Placed_Unit,count+3),tiles=make([]u16,1024),terrain_flags=make([]u16,1024)}}
 w.initialize_native_player_defaults(&m.world);m.world.player_scenario_action_flags[0]=0xffffffff
 m.world.player_resources[0]={gold=1000000,lumber=1000000,oil=1000000}
 m.world.units[0]={kind=u8(74+test.race),owner=0,x=4,y=4}
 m.world.units[1]={kind=u8(74+test.race),owner=0,x=16,y=4}
 m.world.units[2]={kind=u8(58+test.race),owner=0,x=24,y=4}
 for i in 0..<count {m.world.units[3+i]={kind=u8(test.race),owner=0,x=u16(3+i*2),y=24}}
 w.match_grow_entity_state(&m)
 for unit,i in m.world.units {m.alive[i]=true;m.hit_points[i]=assets.rules[unit.kind].max_hp;m.motions[i]=w.initialize_unit_motion(&m.assets,unit)}
 item:=u8(2+test.race)
 for i in 0..<2 {
  accepted:=w.start_training_order(&m.world,&m.assets,m.training_orders,m.alive,m.construction,i,item,m.research_orders,w.native_food_for_match(&m,0))
  if accepted!=test.starts[i] || bank(&m)!=test.paid[i] {fmt.eprintln("Original training admission/payment differs",test.mode,test.race,i,accepted,bank(&m),test.paid[i]);return false}
 }
 pending:=0;for job in m.training_orders {if job.active {pending+=1}}
 if pending!=test.pending || w.native_food_for_match(&m,0).used!=test.food_before {fmt.eprintln("Queued products reserved food",test.mode);return false}
 if test.mode=="capacity-loss" {m.alive[2]=false}
 if test.mode=="blocked-spawn" {for &flags in m.world.terrain_flags {flags=0xffff}}
 for &job in m.training_orders {if job.active {job.progress=job.duration}}
 // The original trace likewise supplies an arrived completion visit. Full
 // production cadence and map-search/raster/audio callbacks are outside it.
 w.advance_training_orders(&m.world,&m.assets,&m.motions,&m.alive,&m.hit_points,&m.orders,&m.attacks,&m.construction,&m.build_orders,&m.harvest_orders,&m.gold_mine_stock,&m.training_orders,&m.render_order,&m.render_order_count)
 food:=w.native_food_for_match(&m,0)
 pending=0;for job in m.training_orders {if job.active {pending+=1}}
 spawned:=0;for spawn in test.spawns {if spawn.success {spawned+=1}}
 if bank(&m)!=test.bank_after || food.used!=test.food_after || food.capacity!=test.capacity_after || pending!=test.pending_after || len(m.world.units)!=count+3+spawned {fmt.eprintln("Original completion/refund differs",test.mode,test.race,bank(&m),food,pending,len(m.world.units));return false}
 return true
}
main :: proc() {
 if len(os.args)!=4 {fmt.eprintln("trace-json runtime-dir data-dir");os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct{source_sha256,unitdata_sha256:string,gates:[]struct{owner,item,used,capacity:int,enhanced,allowed:bool},sequences:[]Sequence}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.gates)!=9680 || len(trace.sequences)!=8 {os.exit(1)}
 if os.change_directory(os.args[2])!=nil {os.exit(1)}
 data,e:=os.read_entire_file(fmt.tprintf("%s/Rez/unitdata.dat",os.args[3]),context.temp_allocator);if e!=nil {os.exit(1)}
 hash:sha2.Context_256;sha2.init_256(&hash);sha2.update(&hash,data);digest:[32]u8;sha2.final(&hash,digest[:]);hex:[64]u8;alphabet:=string("0123456789abcdef");for b,i in digest {hex[i*2]=alphabet[b>>4];hex[i*2+1]=alphabet[b&15]}
 if string(hex[:])!=trace.unitdata_sha256 {fmt.eprintln("Installed unit data identity differs");os.exit(1)}
 for test in trace.gates {if w.native_training_food_allowed(u8(test.item),{used=test.used,capacity=test.capacity},test.enhanced)!=test.allowed {fmt.eprintln("Original food gate differs",test);os.exit(1)}}
 assets,ok:=w.load_unit_assets(nil,0,os.args[3]);if !ok {os.exit(1)};defer w.destroy_unit_assets(&assets)
 for test in trace.sequences {if !check_sequence(test,assets) {os.exit(1)}}
 fmt.println("PASS 9,680 original food admission cases and eight both-faction payment/queued/completion/refund sequences; completion visit and original spawn outcome supplied")
}
