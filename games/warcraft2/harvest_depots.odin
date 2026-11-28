package warcraft2

Native_Harvest_Depot :: struct {
 id:int,owner:u8,x,y,width,height:int,flags:u32,ready:bool,
}

// 004b4d50 scans all footprint cells for naval depots; 004dab60 compares
// only the anchor region for a ground worker. Bound malformed metadata here.
native_harvest_depot_region :: proc(world:^Pud,x,y,dx,dy,w,h:int,naval:bool) -> bool {
 if len(world.region_ids)!=world.width*world.height || x<0 || y<0 || x>=world.width || y>=world.height || dx<0 || dy<0 || dx>=world.width || dy>=world.height {return false}
 region:=world.region_ids[y*world.width+x]
 if !naval {return world.region_ids[dy*world.width+dx]==region}
 for yy in dy..<min(world.height,dy+max(0,h)) {for xx in dx..<min(world.width,dx+max(0,w)) {if world.region_ids[yy*world.width+xx]==region {return true}}}
 return false
}

// 004dab60/004da700. Inputs follow the owner's native +68 list order.
// Equal distances replace the current choice. No route search is performed.
native_harvest_depot_select :: proc(world:^Pud,x,y:int,owner:u8,worker_flags:u32,cargo:u8,candidates:[]Native_Harvest_Depot) -> int {
 selected:=0;best:=u16(65535);naval:=worker_flags&8!=0
 for c in candidates {
  if !c.ready || c.owner!=owner {continue}
  if naval {if c.flags&0x1000000==0 {continue}}
  else if c.flags&0x1000==0 && (cargo&0x40==0 || c.flags&0x40000==0) {continue}
  if !native_harvest_depot_region(world,x,y,c.x,c.y,c.width,c.height,naval) {continue}
  distance:=native_approach_distance(i16(x),i16(y),i16(c.x),i16(c.y),i16(c.width),i16(c.height),c.flags&0x20!=0)
  if selected==0 || distance<=best {selected=c.id;best=distance}
 }
 return selected
}

find_native_harvest_depot_route :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,worker:int,construction:[]Construction_State,cargo:u8) -> (int,Move_Order,bool,bool) {
 if len(world.region_ids)!=world.width*world.height || worker<0 || worker>=len(world.units) || worker>=len(motions) || int(world.units[worker].kind)>=len(assets.rules) {return -1,{},false,false}
 unit:=world.units[worker];x,y:=motion_tile_anchor(motions[worker],unit,assets)
 candidates:=make([]Native_Harvest_Depot,len(world.units));defer delete(candidates)
 count:=0
 // 004eccf0 prepends creations to +68. Array slots are stable creation IDs;
 // ownership-transfer list reordering is not yet represented in Arena.
 for i:=len(world.units)-1;i>=0;i-=1 {
  depot:=world.units[i]
  if i>=len(alive) || !alive[i] || int(depot.kind)>=len(assets.rules) {continue}
  rule:=assets.rules[depot.kind]
  candidates[count]={id=i+1,owner=depot.owner,x=int(depot.x),y=int(depot.y),width=rule.footprint_w,height=rule.footprint_h,flags=rule.flags,ready=native_harvest_depot_ready(construction,i)}
  count+=1
 }
 id:=native_harvest_depot_select(world,x,y,unit.owner,assets.rules[unit.kind].flags,cargo,candidates[:count])
 if id==0 {return -1,{},false,true}
 // Select once before routing. An A* failure must not silently choose a
 // different depot, nor permit depositing from an empty failed route.
 route,reachable:=plan_gold_harvest_leg(world,assets,motions,alive,worker,id-1,24)
 return id-1,route,reachable,true
}
