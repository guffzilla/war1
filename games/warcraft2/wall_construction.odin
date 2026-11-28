package warcraft2

native_wall_kind :: proc(kind:u8) -> bool {return kind==103 || kind==104}

// 004eb6e0. Bits are south/east/north/west. Two unused visual slots are
// skipped. Connection is based on SQM 0xc, independently of ownership/faction.
native_wall_connection_tile :: proc(prior:u16,mask:u8) -> u16 {
 shape:=int(mask&15)
 if shape>=6 {shape+=1}
 if shape>=12 {shape+=1}
 tile:=int(prior&0x7ff)
 if tile>=16+18 && (tile<16+36 || tile>=16+54) {shape+=18}
 return u16(16+shape)
}

native_reconnect_wall :: proc(world:^Pud,x,y:int) {
 if x<0 || y<0 || x>=world.width || y>=world.height {return}
 index:=y*world.width+x
 if world.terrain_flags[index]&0xc==0 {return}
 dx:=[4]int{0,1,0,-1};dy:=[4]int{1,0,-1,0};mask:u8
 for i in 0..<4 {
  xx,yy:=x+dx[i],y+dy[i]
  if xx>=0 && yy>=0 && xx<world.width && yy<world.height && world.terrain_flags[yy*world.width+xx]&0xc!=0 {mask|=u8(1)<<u8(i)}
 }
 world.tiles[index]=native_wall_connection_tile(world.tiles[index],mask)
}

// 004eb9d0 uses the owner's side for artwork, but its human/nonhuman control
// status chooses wall flag 4 or 8. It leaves REGM untouched.
native_place_wall :: proc(world:^Pud,x,y:int,side,status:u8) -> bool {
 cells:=world.width*world.height
 if x<0 || y<0 || x>=world.width || y>=world.height || len(world.tiles)!=cells || len(world.terrain_flags)!=cells {return false}
 index:=y*world.width+x
 world.tiles[index]=34 if side==1 else 16
 world.terrain_flags[index]|=0x91|(4 if status==0 else 8)
 dx:=[5]int{0,-1,0,1,0};dy:=[5]int{-1,0,0,0,1}
 for i in 0..<5 {native_reconnect_wall(world,x+dx[i],y+dy[i])}
 return true
}

native_place_map_wall :: proc(world:^Pud,tree:Native_Tree_Table,x,y:int,side,status:u8) -> bool {
 cells:=world.width*world.height
 if x<0 || y<0 || x>=world.width || y>=world.height || len(world.tiles)!=cells || len(world.terrain_flags)!=cells {return false}
 runtime:=world^;runtime.tiles=make([]u16,cells,context.temp_allocator)
 for tile,i in world.tiles {runtime.tiles[i]=u16(native_tree_tile_index(tree,tile))}
 if !native_place_wall(&runtime,x,y,side,status) {return false}
 // Even a neighbor whose visual shape stays the same has its native packed
 // accumulator reset by 004eb6e0. Restrict copy-back to its exact five visits.
 dx:=[5]int{0,-1,0,1,0};dy:=[5]int{-1,0,0,0,1}
 for i in 0..<5 {
  xx,yy:=x+dx[i],y+dy[i]
  if xx<0 || yy<0 || xx>=world.width || yy>=world.height {continue}
  index:=yy*world.width+xx
  if world.terrain_flags[index]&0xc==0 {continue}
  world.tiles[index]=NATIVE_TERRAIN_TILE_TAG|(runtime.tiles[index]&0x7ff)
  if len(world.wall_damage)==cells {world.wall_damage[index]=0}
 }
 return true
}

match_complete_wall :: proc(m:^Match_State,index:int) -> bool {
 if index<0 || index>=len(m.world.units) || index>=len(m.alive) || !m.alive[index] || !native_wall_kind(m.world.units[index].kind) || index>=len(m.construction) || !m.construction[index].complete {return false}
 unit:=m.world.units[index]
 if unit.owner>=16 || int(unit.x)>=m.world.width || int(unit.y)>=m.world.height || len(m.world.tiles)!=m.world.width*m.world.height || len(m.world.terrain_flags)!=len(m.world.tiles) {return false}
 // The original releases builders before removing the temporary wall entity.
 match_release_completed_builders_at(m,index)
 remove_dead_unit(&m.world,&m.assets,index,m.alive,m.hit_points,m.motions,m.assets.script,m.death_effects,m.impact_effects,m.attacks,m.orders,m.projectiles,&m.selected)
 if index<len(m.selected_flags) {m.selected_flags[index]=false}
 return native_place_map_wall(&m.world,m.tree_table,int(unit.x),int(unit.y),m.world.player_side[unit.owner],m.offline_setup.statuses[unit.owner])
}
