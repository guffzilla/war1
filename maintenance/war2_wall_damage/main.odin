package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import w "../../games/warcraft2"
main :: proc() {
 if len(os.args)!=3 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct{source_sha256:string,points:[][5]int,maps:[]struct{era:int,tiles,flags,regions,after_tiles,after_flags,after_regions:[]u16,events:[]struct{x,y:int,damage:u8,splash:bool}},rolls:[]struct{kind:u8,levels:[11]u8,doubled:bool,seed,after_seed:u32,damage:u8},contexts:[]struct{flags:u32,terrain:u16,command:int},transitions:[]struct{weapon,remaining,x,y,after_remaining,progress,frame,state:int,seed,after_seed:u32},routes:[]struct{weapon:int,targeted:bool,damage:u8,hits:[][3]int}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.points)!=30720 || len(trace.maps)!=128 || len(trace.rolls)!=4620 || len(trace.routes)!=192 || len(trace.transitions)!=256 || len(trace.contexts)!=24 {os.exit(1)}
 for c in trace.points {
  prior,damage,terrain:=u8(c[0]),u8(c[1]),u16(c[2]);next,advance:=w.native_wall_damage_step(prior,damage)
  expected:=16|(int(prior)<<11)
  if terrain&12!=0 && !advance {expected=16|(int(next)<<11)}
  if (terrain&12!=0 && advance)!=(c[4]!=0) || expected!=c[3] {fmt.eprintln("Wall accumulation differs",c,next,advance);os.exit(1)}
 }
 for era in 0..<4 {
  tree,ok:=w.load_native_tree_table(os.args[2],era);if !ok {os.exit(1)}
  tables,good:=w.load_native_demolition_tables(os.args[2],era,tree);if !good {os.exit(1)}
  for c,case_index in trace.maps {
   if c.era!=era {continue}
   world:=w.Pud{width=8,height=8,tiles=c.tiles,terrain_flags=c.flags,region_ids=c.regions}
   for event in c.events {if event.splash {w.native_wall_splash(&world,tables,event.x*32+16,event.y*32+16,event.damage)} else {_=w.native_wall_hit(&world,tables,event.x,event.y,event.damage)}}
   for i in 0..<64 {if world.tiles[i]!=c.after_tiles[i] || world.terrain_flags[i]!=c.after_flags[i] || world.region_ids[i]!=c.after_regions[i] {fmt.eprintln("Wall map differs",case_index,i);os.exit(1)}}
  }
  w.destroy_native_demolition_tables(&tables);w.destroy_native_tree_table(&tree)
 }
 blob,be:=os.read_entire_file(fmt.tprintf("%s/Rez/unitdata.dat",os.args[2]),context.temp_allocator);if be!=nil || len(blob)!=5948 {os.exit(1)}
 rules:[110]w.Unit_Rule
 for &r,i in rules {r={kind=i,flags=w.u32le(blob,5254+i*4),basic_damage=int(blob[3986+i]),piercing_damage=int(blob[4096+i]),damage_upgrade_eligible=blob[4206+i]!=0}}
 assets:=w.Unit_Assets{rules=rules[:]}
 for c in trace.rolls {rng:=c.seed;got:=w.native_coordinate_attack_damage(&assets,c.kind,c.levels,c.doubled,&rng);if got!=c.damage || rng!=c.after_seed {fmt.eprintln("Null-target roll differs",c,got,rng);os.exit(1)}}
 for c in trace.routes {hits,count:=w.native_projectile_wall_contacts(c.weapon,c.targeted,4*32+16,3*32+16,c.damage);if count!=len(c.hits) {fmt.eprintln("Impact route differs",c,count);os.exit(1)};for hit,i in hits[:count] {if hit.x!=c.hits[i][0] || hit.y!=c.hits[i][1] || int(hit.damage)!=c.hits[i][2] {os.exit(1)}}}
 for c in trace.contexts {got:=11 if w.native_wall_context_allowed(w.Unit_Rule{flags=c.flags,context_action=1},c.terrain) else 3;if got!=c.command {os.exit(1)}}
 for c in trace.transitions {
  shot:=w.Projectile{x=100,y=100,line=w.projectile_line_init(100,100,240,120),remaining_distance=c.remaining,animation_progress=17,animation_interval=12,update_class=2}
  rng:=c.seed;impact:=w.projectile_update_class2_step(&shot,int(w.PROJECTILE_CLASS_STEP[c.weapon]),&rng)
  if int(shot.x)!=c.x || int(shot.y)!=c.y || shot.remaining_distance!=c.after_remaining || shot.animation_progress!=c.progress || int(shot.animation_frame)!=c.frame || int(shot.update_class)!=c.state || rng!=c.after_seed || impact!=(c.state==6) {fmt.eprintln("Flight/impact boundary differs",c,shot);os.exit(1)}
 }
 fmt.println("PASS 30,720 original wall accumulations, 128 full terrain cases, 4,620 coordinate damage/RNG rolls, 192 impact routes, 256 flight/impact boundaries and 24 context clicks")
}
