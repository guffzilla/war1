package warcraft2

import "core:fmt"
import "core:os"

// 004eb120/004ea900 load these installed tables. Tree ownership remains with
// the existing harvest table; this struct owns only rock and wall entries.
Native_Demolition_Tables :: struct {rock:Native_Tree_Table,wall:[]u16}
load_native_demolition_tables :: proc(data_dir:string,era:int,tree:Native_Tree_Table) -> (Native_Demolition_Tables,bool) {
 if era<0 || era>=len(TREE_TILESET_FOLDER) {return {},false}
 folder,prefix:=TREE_TILESET_FOLDER[era],TREE_TILESET_PREFIX[era]
 wall,we:=os.read_entire_file(fmt.tprintf("%s/Art/bgs/%s/%s_wall.bin",data_dir,folder,prefix),context.temp_allocator)
 rock,re:=os.read_entire_file(fmt.tprintf("%s/Art/bgs/%s/%s_rock.bin",data_dir,folder,prefix),context.temp_allocator)
 if we!=nil || re!=nil || len(wall)<4 || len(rock)<4 {return {},false}
 wc,wr,rc,rr:=int(u16le(wall,0)),int(u16le(wall,2)),int(u16le(rock,0)),int(u16le(rock,2))
 if wc!=2 || wr<87 || wr>4096 || len(wall)!=4+wc*wr*2 || rc!=10 || rr<2 || rr>4096 || len(rock)!=4+rc*rr*2 || tree.tile_base!=wr-1+16 || tree.rows<2 {return {},false}
 result:=Native_Demolition_Tables{rock=Native_Tree_Table{tile_base=tree.tile_base+tree.rows-1,columns=rc,rows=rr,entries=make([]u16,rc*rr)},wall=make([]u16,wc*wr)}
 for &entry,i in result.wall {entry=u16le(wall,4+i*2)}
 for &entry,i in result.rock.entries {entry=u16le(rock,4+i*2)}
 return result,true
}
destroy_native_demolition_tables :: proc(t:^Native_Demolition_Tables) {destroy_native_tree_table(&t.rock);delete(t.wall);t^={}}

// 004ea7b0. The forward 3x3 replacement of 0xfffa is intentional: it is
// distinct from the centered 3x3 neighborhood used to discover region labels.
native_terrain_merge_regions :: proc(world:^Pud,x,y:int,region:u16) {
 for dy in -1..=1 {for dx in -1..=1 {
  xx,yy:=x+dx,y+dy
  if xx<0 || yy<0 || xx>=world.width || yy>=world.height {continue}
  prior:=world.region_ids[yy*world.width+xx]
  if prior==0xfffa {
   for ry in yy..<yy+3 {for rx in xx..<xx+3 {
    if rx<world.width && ry<world.height && world.region_ids[ry*world.width+rx]==0xfffa {world.region_ids[ry*world.width+rx]=region}
   }}
  } else if prior&0x4000!=0 && prior!=region && prior<0xfffa {
   for &value in world.region_ids {if value==prior {value=region}}
  }
 }}
}

// 004eb2b0/004eb330 select a patch only while its center is still rock/tree.
// 004e9240 walks the clipped stencil with values 1..9, not offsets 0..8.
native_demolition_terrain_patch :: proc(world:^Pud,table:Native_Tree_Table,x,y:int,rock:bool,region:u16) -> int {
 if x<0 || y<0 || x>=world.width || y>=world.height {return 0}
 center:=world.region_ids[y*world.width+x]
 if rock && center!=0xfffd || !rock && center!=0xfffe && center!=0xfffc {return 0}
 changed:=0
 for dy in -1..=1 {for dx in -1..=1 {
  xx,yy:=x+dx,y+dy
  if xx<0 || yy<0 || xx>=world.width || yy>=world.height {continue}
  index:=yy*world.width+xx;prior:=world.region_ids[index]
  if rock && prior!=0xfffd || !rock && prior!=0xfffe && prior!=0xfffc {continue}
  tile,cleared,advanced:=native_tree_advance(table,world.tiles[index],1+(dy+1)*3+dx+1)
  if !advanced {continue}
  world.tiles[index]=tile;changed+=1
  if cleared {
   world.terrain_flags[index]&=0xff7f;world.region_ids[index]=region
   native_terrain_merge_regions(world,xx,yy,region)
  }
 }}
 return changed
}

// 004eb4e0 selects a nearby ground region before joining a demolished wall.
native_demolition_wall_region :: proc(world:^Pud,x,y:int) -> u16 {
 region:u16=0x4000;found:=false
 for dy in -1..=1 {for dx in -1..=1 {
  xx,yy:=x+dx,y+dy
  if xx<0 || yy<0 || xx>=world.width || yy>=world.height {continue}
  value:=world.region_ids[yy*world.width+xx]
  if value&0x4000!=0 && value<0xfffa {region=value;found=true;break}
 };if found {break}}
 world.region_ids[y*world.width+x]=region
 native_terrain_merge_regions(world,x,y,region)
 return region
}

// 004eba80 advances the clicked wall. 004eb850 advances undamaged neighbors
// only, recursively east/west/south/north when the result becomes rubble.
// An explicit stack preserves that order without a map-sized call stack.
native_demolition_wall_advance :: proc(world:^Pud,tables:Native_Demolition_Tables,x,y:int) -> int {
 Entry :: struct {x,y:int,neighbor:bool}
 stack:=make([dynamic]Entry,0,16,context.temp_allocator);append(&stack,Entry{x,y,false})
 changed:=0
 for len(stack)>0 {
  e:=stack[len(stack)-1];pop(&stack)
  if e.x<0 || e.y<0 || e.x>=world.width || e.y>=world.height {continue}
  index:=e.y*world.width+e.x
  if world.terrain_flags[index]&0xc==0 {continue}
  tile:=int(world.tiles[index]&0x7ff)
  if tile<16 || tile>=16+72 || e.neighbor && tile>=16+36 {continue}
  offset:=3+(tile-16)*2
  if offset>=len(tables.wall) {continue}
  next:=int(tables.wall[offset])+15
  if next<16+36 || next>=16+86 {continue}
  world.tiles[index]=u16(next);changed+=1
  if next<16+72 {continue}
  world.terrain_flags[index]&=0xff63
  _=native_demolition_wall_region(world,e.x,e.y)
  append(&stack,Entry{e.x,e.y-1,true},Entry{e.x,e.y+1,true},Entry{e.x-1,e.y,true},Entry{e.x+1,e.y,true})
 }
 return changed
}

// Complete terrain mutation at 004eab10. The rock/tree order intentionally
// differs from the unit blast order; each patch can change later predicates.
native_demolish_terrain :: proc(world:^Pud,tree:Native_Tree_Table,tables:Native_Demolition_Tables,x,y:int) -> int {
 count:=world.width*world.height
 if x<0 || y<0 || x>=world.width || y>=world.height || len(world.tiles)!=count || len(world.terrain_flags)!=count || len(world.region_ids)!=count || len(tree.entries)==0 || len(tables.rock.entries)==0 || len(tables.wall)==0 {return 0}
 region:=world.region_ids[y*world.width+x]
 dx:=[12]int{1,1,-1,-1,0,0,1,-1,2,-2,0,0}
 dy:=[12]int{1,-1,1,-1,1,-1,0,0,0,0,2,-2}
 changed:=0
 for i in 0..<12 {changed+=native_demolition_terrain_patch(world,tables.rock,x+dx[i],y+dy[i],true,region)}
 for i in 0..<12 {changed+=native_demolition_terrain_patch(world,tree,x+dx[i],y+dy[i],false,region)}
 for i in 0..<8 {for _ in 0..<2 {changed+=native_demolition_wall_advance(world,tables,x+dx[i],y+dy[i])}}
 return changed
}


// Maps retain their authored CV4 references. The original converts these into
// megatile indices at 004c5da0; runtime mutations can produce indices that have
// no authored CV4 entry. Tag only changed cells for rendering/saves/snapshots.
native_demolish_map_terrain :: proc(world:^Pud,tree:Native_Tree_Table,tables:Native_Demolition_Tables,x,y:int) -> int {
 runtime:=world^;runtime.tiles=make([]u16,len(world.tiles),context.temp_allocator)
 for tile,i in world.tiles {runtime.tiles[i]=u16(native_tree_tile_index(tree,tile))}
 changed:=native_demolish_terrain(&runtime,tree,tables,x,y)
 for tile,i in runtime.tiles {if tile!=u16(native_tree_tile_index(tree,world.tiles[i])) {world.tiles[i]=NATIVE_TERRAIN_TILE_TAG|(tile&0x7ff);if len(world.wall_damage)==len(world.tiles) {world.wall_damage[i]=0}}}
 return changed
}
