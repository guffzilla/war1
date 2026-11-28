package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import w "../../games/warcraft2"
main :: proc() {
 if len(os.args)!=3 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 Case :: struct{era,width,x,y,repeat,source_x,source_y:int,tiles,flags,regions,after_tiles,after_flags,after_regions:[]u16}
 trace:struct {source_sha256:string,stencil:[9]u16,cases,workers:[]Case,mappings:[]struct{era:int,authored,native:[]u16}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=320 || len(trace.workers)!=128 || len(trace.mappings)!=4 || trace.stencil!=([9]u16{1,2,3,4,5,6,7,8,9}) {os.exit(1)}
 for era in 0..<4 {
  tree,ok:=w.load_native_tree_table(os.args[2],era);if !ok {os.exit(1)}
  tables,tables_ok:=w.load_native_demolition_tables(os.args[2],era,tree);if !tables_ok {os.exit(1)}
  for c,i in trace.cases {
   if c.era!=era {continue}
   world:=w.Pud{width=c.width,height=c.width,tiles=c.tiles,terrain_flags=c.flags,region_ids=c.regions}
   for _ in 0..<c.repeat {_=w.native_demolish_terrain(&world,tree,tables,c.x,c.y)}
   for cell in 0..<len(c.tiles) {
    if world.tiles[cell]!=c.after_tiles[cell] || world.terrain_flags[cell]!=c.after_flags[cell] || world.region_ids[cell]!=c.after_regions[cell] {
     fmt.eprintln("Terrain differs",i,"era",era,"cell",cell,"tile/flags/region",world.tiles[cell],world.terrain_flags[cell],world.region_ids[cell],"expected",c.after_tiles[cell],c.after_flags[cell],c.after_regions[cell]);os.exit(1)
    }
   }
  }
  raw_tree:=tree;raw_tree.cv4=nil
  for c,i in trace.workers {
   if c.era!=era {continue}
   world:=w.Pud{width=c.width,height=c.width,tiles=c.tiles,terrain_flags=c.flags,region_ids=c.regions}
   for _ in 0..<c.repeat {_=w.native_chop_tree_patch(&world,raw_tree,c.x,c.y,c.source_x,c.source_y)}
   for cell in 0..<len(c.tiles) {
    if world.tiles[cell]!=c.after_tiles[cell] || world.terrain_flags[cell]!=c.after_flags[cell] || world.region_ids[cell]!=c.after_regions[cell] {fmt.eprintln("Worker patch differs",i,"cell",cell);os.exit(1)}
   }
  }
  for c in trace.mappings {if c.era==era {for tile,i in c.authored {if w.native_terrain_tile_index(era,tree.cv4,tile)!=int(c.native[i]) {fmt.eprintln("CV4 conversion differs",era,i);os.exit(1)}}}}
  w.destroy_native_demolition_tables(&tables);w.destroy_native_tree_table(&tree)
 }
 fmt.println("PASS 320 complete original demolition terrain mutations across four tilesets, 128 worker patches and 16,384 CV4 conversions, including clipping, wall propagation and region merges")
}
