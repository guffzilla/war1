package warcraft2

transport_route_step :: proc(m:^Match_State,index:int,phase:u8,gx,gy:int) -> u8 {
 x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 if phase==30 {return 2 if ((x|y|gx|gy)&1)==0 else 1}
 if phase==3 || phase==6 || phase==31 {return 2 if ((x|y)&1)==0 else 1}
 return 0
}

native_transport_arrival_range :: proc(order:u8) -> int {
 if order==3 {return 1}
 if order==6 {return 2}
 return 0
}

transport_goal_reached :: proc(m:^Match_State,index:int) -> bool {
 state:=m.transport[index]
 x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 // 004d9420 adds the ship-type tolerance even on a fine-grid request.
 // Order 30's approach uses the order-32 range entry without that addition.
 range:=native_transport_arrival_range(state.native_order)
 return max(abs(x-int(state.goal_x)),abs(y-int(state.goal_y)))<=range
}

// Plan a native 20-direction cache. Runtime occupancy and rendered positions
// remain Arena's model; original destination reservation/checkpoint timing is
// not implemented by this coordinate conversion.
transport_native_route :: proc(m:^Match_State,index,gx,gy,class:int) -> Move_Order {
 x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 coarse:=((x|y)&1)==0 && (class==2 || ((gx|gy)&1)==0)
 range:=1 if class==2 else 0
 if max(abs(x-gx),abs(y-gy))<=range {return {custom_movement=class==3,movement_class=3 if class==3 else 0}}
 sqm:=transport_live_sqm(m);defer delete(sqm)
 navigation,status:=match_waypoint_flags(m);defer {delete(navigation);delete(status)}
 occupants:=live_waypoint_occupants(&m.world,&m.assets,m.motions,m.alive,navigation,status);defer delete(occupants)
 world:=m.world;world.terrain_flags=sqm
 request:=match_waypoint_policy(m,index,4)
 request.sx,request.sy,request.tx,request.ty=x,y,gx,gy
 request.mask=m.assets.movement_masks[class];request.kind_flags=m.assets.rules[m.world.units[index].kind].flags;request.coarse=coarse;request.cache_index=20
 for &d in request.cache {d=255}
 result:=native_point_waypoint_cache(&world,occupants,request)
 if !result.found {return {}}
 cache:=result.cache
 count:=0;for d in cache {if d>=8 {break};count+=1}
 points:=make([]Move_Point,count)
 dx,dy:=NATIVE_WAYPOINT_DX,NATIVE_WAYPOINT_DY
 step:=2 if coarse else 1
 for i in 0..<count {d:=int(cache[i]);x+=dx[d]*step;y+=dy[d]*step;points[i]={i16(x),i16(y)}}
 return {path=points,active=count>0,custom_movement=class==3,movement_class=3 if class==3 else 0}
}

// 004ec8d0 tests the destination anchor against its movement-class SQM mask.
native_transport_waypoint_admissible :: proc(sqm,mask:u16) -> bool {return sqm&mask==0}

transport_admission_mask :: proc(m:^Match_State,index:int) -> u16 {
 order:=m.orders[index]
 return unit_movement_mask(&m.assets,m.world.units[index],int(order.movement_class) if order.custom_movement else -1)
}

transport_cell_clear :: proc(m:^Match_State,index,x,y:int) -> bool {
 if x<0 || y<0 || x>=m.world.width || y>=m.world.height {return false}
 mask:=transport_admission_mask(m,index)
 sqm:=projectile_goal_sqm_flags(&m.world,x,y)
 for unit,i in m.world.units {
  if i==index || !m.alive[i] {continue}
  bit:=transport_unit_sqm_bit(m,i)
  if bit&mask==0 {continue}
  ux,uy:=motion_tile_anchor(m.motions[i],unit,&m.assets)
  w,h:=unit_footprint(&m.assets,unit.kind)
  if x>=ux && x<ux+w && y>=uy && y<uy+h {sqm|=bit}
 }
 return native_transport_waypoint_admissible(sqm,mask)
}

// Keep the existing physical-motion collision guard between coarse logical
// waypoints until native destination reservation timing is implemented.
transport_next_clear :: proc(m:^Match_State,index:int) -> (int,int,bool) {
 order:=m.orders[index]
 if !order.active || order.next>=len(order.path) {return 0,0,true}
 point:=order.path[order.next]
 x,y:=motion_tile_anchor(m.motions[index],m.world.units[index],&m.assets)
 line:=projectile_line_init(x,y,int(point.x),int(point.y))
 if line.remaining==0 {return int(point.x),int(point.y),transport_cell_clear(m,index,int(point.x),int(point.y))}
 for line.remaining>0 {
  dx,dy:=projectile_line_step(&line);x+=dx;y+=dy
  if !transport_cell_clear(m,index,x,y) {return x,y,false}
 }
 return int(point.x),int(point.y),true
}
