package warcraft2

// 004bd850 packs five-bit wall damage above the native 11-bit tile index.
// Advancing a wall resets the accumulator instead of carrying excess damage.
native_wall_damage_step :: proc(prior,damage:u8) -> (u8,bool) {
 total:=int(prior)+max(1,int(damage>>2))
 if total>19 {return 0,true}
 return u8(total),false
}

native_wall_hit :: proc(world:^Pud,tables:Native_Demolition_Tables,x,y:int,damage:u8) -> bool {
 if x<0 || y<0 || x>=world.width || y>=world.height {return false}
 index:=y*world.width+x
 if index>=len(world.terrain_flags) || index>=len(world.tiles) || world.terrain_flags[index]&0xc==0 {return false}
 tile:=world.tiles[index]
 next,advance:=native_wall_damage_step(u8(tile>>11),damage)
 if advance {_=native_demolition_wall_advance(world,tables,x,y)}
 else {world.tiles[index]=(tile&0x7ff)|(u16(next)<<11)}
 return true
}

// 004af9e0 applies full payload at the impact tile, then quarter payload east,
// west, south and north. 004bd850 applies its own quarter/minimum-one rule.
native_wall_splash :: proc(world:^Pud,tables:Native_Demolition_Tables,px,py:int,damage:u8) {
 x,y:=px>>5,py>>5
 _=native_wall_hit(world,tables,x,y,damage)
 dx:=[4]int{1,-1,0,0};dy:=[4]int{0,0,1,-1}
 for i in 0..<4 {_=native_wall_hit(world,tables,x+dx[i],y+dy[i],damage>>2)}
}

// Runtime map cells keep their visual index separate from wall damage so the
// native high bits cannot collide with Arena's internal native-index tag.
native_map_wall_damage :: proc(world:^Pud,tree:Native_Tree_Table,tables:Native_Demolition_Tables,x,y:int,damage:u8,splash:bool=false) -> bool {
 cells:=world.width*world.height
 if len(world.tiles)!=cells || len(world.terrain_flags)!=cells || len(world.region_ids)!=cells || len(tables.wall)==0 {return false}
 tx,ty:=x,y;if splash {tx,ty=x>>5,y>>5}
 found:=false
 dx:=[5]int{0,1,-1,0,0};dy:=[5]int{0,0,0,1,-1}
 for i in 0..<(5 if splash else 1) {
  xx,yy:=tx+dx[i],ty+dy[i]
  if xx>=0 && yy>=0 && xx<world.width && yy<world.height && world.terrain_flags[yy*world.width+xx]&0xc!=0 {found=true;break}
 }
 if !found {return false}
 if len(world.wall_damage)==0 {world.wall_damage=make([]u8,cells)}
 if len(world.wall_damage)!=cells {return false}
 runtime:=world^;runtime.tiles=make([]u16,cells,context.temp_allocator)
 for tile,i in world.tiles {runtime.tiles[i]=u16(native_tree_tile_index(tree,tile))|(u16(world.wall_damage[i])<<11)}
 if splash {native_wall_splash(&runtime,tables,x,y,damage)} else {_=native_wall_hit(&runtime,tables,x,y,damage)}
 for tile,i in runtime.tiles {
  if tile&0x7ff!=u16(native_tree_tile_index(tree,world.tiles[i])) {world.tiles[i]=NATIVE_TERRAIN_TILE_TAG|(tile&0x7ff)}
  world.wall_damage[i]=u8(tile>>11)
 }
 return true
}

native_wall_context_allowed :: proc(rule:Unit_Rule,terrain:u16) -> bool {return rule.context_action==1 && rule.flags&0x80000!=0 && terrain&0xc!=0}


Native_Wall_Contact :: struct {x,y:int,damage:u8}
native_projectile_wall_contacts :: proc(weapon:int,targeted:bool,px,py:int,damage:u8) -> ([5]Native_Wall_Contact,int) {
 hits:[5]Native_Wall_Contact;x,y:=px>>5,py>>5
 if weapon>=0 && weapon<len(PROJECTILE_CLASS_DAMAGE_MODE) && PROJECTILE_CLASS_DAMAGE_MODE[weapon]!=0 {
  hits[0]={x,y,damage};dx:=[4]int{1,-1,0,0};dy:=[4]int{0,0,1,-1}
  for i in 0..<4 {hits[i+1]={x+dx[i],y+dy[i],damage>>2}}
  return hits,5
 }
 if !targeted {hits[0]={x,y,damage};return hits,1}
 return hits,0
}
apply_projectile_wall_impact :: proc(m:^Match_State,shot:Projectile) {
 hits,count:=native_projectile_wall_contacts(shot.weapon_type,shot.target>=0,int(shot.x),int(shot.y),shot.damage)
 if count==5 {_=native_map_wall_damage(&m.world,m.tree_table,m.demolition_tables,int(shot.x),int(shot.y),shot.damage,true)}
 else if count==1 {_=native_map_wall_damage(&m.world,m.tree_table,m.demolition_tables,hits[0].x,hits[0].y,hits[0].damage)}
}
