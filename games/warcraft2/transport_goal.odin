package warcraft2

// 004d9910 scans back from the requested destination, using the original
// vector tie-breaking. The accepted point is one previously consumed vector
// step toward the request. SQM unit occupancy 0x100 is excluded from the mask.
native_transport_clip_goal :: proc(world:^Pud,mask:u16,restrict_region:bool,sx,sy,tx,ty:int,force:bool) -> (int,int) {
 if sx==tx && sy==ty {return tx,ty}
 line:=projectile_line_init(sx,sy,tx,ty)
 x,y,dx,dy:=tx,ty,0,0
 region:=world.region_ids[sy*world.width+sx]
 for x!=sx || y!=sy {
  cell:=y*world.width+x
  if (!restrict_region || world.region_ids[cell]==region) && world.terrain_flags[cell]&(mask&0xfeff)==0 {return x+dx,y+dy}
  dx,dy=projectile_line_step(&line);x-=dx;y-=dy
 }
 if force {return x+dx,y+dy}
 return tx,ty
}

// 004d9a70: only a carrier currently in deep water clips its destination.
// A failed clip is followed by the original 1x1/limit-8 shore search around
// the requested point, constrained to that point's REGM, not the ship's REGM.
native_transport_coastal_goal :: proc(world:^Pud,assets:^Unit_Assets,kind_flags:u32,sx,sy,tx,ty:int) -> (int,int) {
 if world.terrain_flags[sy*world.width+sx]&0x40==0 {return tx,ty}
 gx,gy:=native_transport_clip_goal(world,assets.movement_masks[2],kind_flags&2==0,sx,sy,tx,ty,true)
 i:=gy*world.width+gx
 if world.terrain_flags[i]&2!=0 && world.terrain_flags[i]&assets.movement_masks[3]==0 && world.region_ids[i]==world.region_ids[ty*world.width+tx] {return gx,gy}
 x,y,found:=native_builder_reposition_tile(world,assets,3,tx,ty,tx,ty,1,1,-1,nil,nil,8,int(world.region_ids[ty*world.width+tx]),.TRANSPORT_COAST)
 if found {return x,y}
 return gx,gy
}

// Coordinate gate inside 004ef210. Whether a follow pointer is retained is
// returned separately; coordinate Move calls have no such pointer to retain.
native_transport_move_goal :: proc(world:^Pud,assets:^Unit_Assets,kind_flags:u32,sx,sy,tx,ty:int) -> (int,int,bool) {
 sqm:=world.terrain_flags[ty*world.width+tx]
 if sqm&1!=0 || sqm&2!=0 && sqm&assets.movement_masks[2]!=0 {
  x,y:=native_transport_coastal_goal(world,assets,kind_flags,sx,sy,tx,ty)
  return x,y,false
 }
 return tx,ty,true
}

// 004b4910 marks static footprints separately from 004b4a00 mobile occupancy.
native_transport_sqm_bit :: proc(kind:u8,air:bool) -> u16 {
 base:=unit_base_kind(kind)
 if base>=58 && base<=104 {
  if base==93 {return 0}
  return 0x10 if base==100 else 0x800
 }
 return 0x200 if air else 0x100
}

transport_unit_sqm_bit :: proc(m:^Match_State,index:int) -> u16 {
 return movement_unit_sqm_bit(&m.assets,m.world.units[index])
}

movement_unit_sqm_bit :: proc(assets:^Unit_Assets,unit:Placed_Unit) -> u16 {
 if int(unit.kind)>=len(assets.rules) {return 0}
 class:=assets.rules[unit.kind].movement_class
 air:=class>=0 && class<len(assets.movement_flags) && assets.movement_flags[class]&4!=0
 return native_transport_sqm_bit(unit.kind,air)
}

// Native selectors read the live SQM grid. Keep hard structure footprints
// separate from mobile occupancy: the passive planner may ignore the latter.
transport_live_sqm :: proc(m:^Match_State) -> []u16 {
 return movement_live_sqm(&m.world,&m.assets,m.motions,m.alive)
}

movement_live_sqm :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool) -> []u16 {
 result:=make([]u16,len(world.terrain_flags));copy(result,world.terrain_flags)
 if len(result)!=world.width*world.height {return result}
 for unit,index in world.units {
  if index>=len(alive) || !alive[index] || index>=len(motions) || motions[index].mine_entry_stage==2 || int(unit.kind)>=len(assets.rules) {continue}
  bit:=movement_unit_sqm_bit(assets,unit)
  x,y:=motion_tile_anchor(motions[index],unit,assets)
  width,height:=unit_footprint(assets,unit.kind)
  for yy in max(0,y)..<min(world.height,y+height) {for xx in max(0,x)..<min(world.width,x+width) {result[yy*world.width+xx]|=bit}}
 }
 return result
}
