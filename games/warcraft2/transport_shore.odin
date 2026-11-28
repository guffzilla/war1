package warcraft2

// 004d9f80 walks from the carrier back toward the requested anchor. A land
// cell in the destination's REGM ends the scan before that cell's water test.
// The requested endpoint is not visited; a zero-length line is never blocked.
native_transport_shore_line_blocked :: proc(world:^Pud,sx,sy,tx,ty:int) -> bool {
 if world.width<=0 || world.height<=0 || len(world.terrain_flags)!=world.width*world.height || len(world.region_ids)!=world.width*world.height {return true}
 if sx<0 || sy<0 || tx<0 || ty<0 || sx>=world.width || tx>=world.width || sy>=world.height || ty>=world.height {return true}
 line:=projectile_line_init(tx,ty,sx,sy)
 region:=world.region_ids[ty*world.width+tx]
 x,y:=sx,sy
 for x!=tx || y!=ty {
  sqm:=world.terrain_flags[y*world.width+x]
  if sqm&1!=0 && world.region_ids[y*world.width+x]==region {return false}
  if sqm&0x40!=0 {return true}
  dx,dy:=projectile_line_step(&line);x-=dx;y-=dy
 }
 return false
}

// 004d9ec0's coordinate selection: original 1x1, limit-10 spiral and
// 004d93e0 callback. This is an anchor search, not a replacement path planner.
native_transport_departure_tile :: proc(world:^Pud,assets:^Unit_Assets,sx,sy,tx,ty,moving:int,motions:[]Native_Motion,alive:[]bool) -> (int,int,bool) {
 return native_builder_reposition_tile(world,assets,2,sx,sy,tx,ty,1,1,moving,motions,alive,10,-1,.TRANSPORT_DEPARTURE)
}

transport_destination_order :: proc(m:^Match_State,index,gx,gy:int,current:u8) -> u8 {
 x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 same_region:=len(m.world.region_ids)==m.world.width*m.world.height && m.world.region_ids[y*m.world.width+x]==m.world.region_ids[gy*m.world.width+gx]
 return native_transport_destination_order(current,projectile_goal_sqm_flags(&m.world,x,y)&2!=0,same_region,
  native_transport_shore_line_blocked(&m.world,x,y,gx,gy),x==gx && y==gy,projectile_goal_sqm_flags(&m.world,gx,gy)&2!=0,false)
}

// 004ef210/004d9a70 select the coordinate before path construction. Do not
// replace an unreachable original destination with a cheaper nearby coast.
// Passive transport waypoint generation uses the native 20-entry planner.
transport_plan_destination :: proc(m:^Match_State,index,x,y:int) -> (Move_Order,u8,bool,int,int,bool) {
 cells:=m.world.width*m.world.height
 if len(m.world.terrain_flags)!=cells || len(m.world.region_ids)!=cells || len(m.assets.movement_masks)<4 || len(m.assets.movement_flags)<4 {return {},0,false,0,0,false}
 if x<0 || y<0 || x>=m.world.width || y>=m.world.height {return {},0,false,0,0,false}
 cx,cy:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 if cx<0 || cy<0 || cx>=m.world.width || cy>=m.world.height {return {},0,false,0,0,false}
 live_sqm:=transport_live_sqm(m);defer delete(live_sqm)
 live_world:=m.world;live_world.terrain_flags=live_sqm
 kind_flags:=m.assets.rules[m.world.units[index].kind].flags
 gx,gy,_:=native_transport_move_goal(&live_world,&m.assets,kind_flags,cx,cy,x,y)
 if gx<0 || gy<0 || gx>=m.world.width || gy>=m.world.height {return {},0,false,0,0,false}
 route:Move_Order
 order:=transport_destination_order(m,index,gx,gy,m.transport[index].native_order)
 if order==31 {
  if ((cx|cy)&1)==0 && projectile_goal_sqm_flags(&m.world,cx,cy)&0x40!=0 {
   // Native order 31 immediately reissues once normal sailing can resume.
   order=transport_destination_order(m,index,gx,gy,2)
  } else {
   ex,ey,found:=native_transport_departure_tile(&m.world,&m.assets,cx,cy,gx,gy,index,m.motions,m.alive)
   if !found {return {},31,true,gx,gy,true}
   exit_route:=transport_native_route(m,index,ex,ey,3)
   return exit_route,31,true,gx,gy,true
  }
 }
 if order==32 {
  // A clear shoreline in the same land region is already a boarding platform.
  return {},32,false,cx,cy,true
 }
 class:=3 if order==30 else 2
 route=transport_native_route(m,index,gx,gy,class)
 return route,order,false,gx,gy,true
}
