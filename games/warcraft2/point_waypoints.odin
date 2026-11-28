package warcraft2

// Inputs to 004ec6b0, including an optional live +88 target. These are
// original unit/order fields, not Arena's attack/harvest order abstractions.
Native_Point_Waypoint_Request :: struct {
 sx,sy,tx,ty:int,
 mask,order_flags,invisibility_ticks:u16,
 kind_flags:u32,
 player_status:u8,
 coarse,computer_mode,aggressor,aggressor_dead:bool,
 relationships:[16]u8,
 neutral_relationships:[16]u8,
 cache:[NATIVE_WAYPOINT_CAPACITY]u8,
 cache_index:u8,
 target:Native_Waypoint_Target,
}

Native_Point_Waypoint_Result :: struct {
 cache:[NATIVE_WAYPOINT_CAPACITY]u8,
 cache_index:u8,
 found,initialized,rebuilt,relationship_row,aggressor:bool,
 mask:u16,
}

Native_Waypoint_Occupant :: struct {
 present:bool,
 owner,animation_state:u8,
 navigation_flags,status_flags:u16,
}

// 004ec530 and the equivalent inline predicate in 004ebf50. An absent
// ground pointer never clears SQM 0x100, even when the neutral row is used.
native_waypoint_ignore_occupant :: proc(unit:Native_Waypoint_Occupant,relationship_row:bool,relationships:[16]u8,neutral_relationships:[16]u8={}) -> bool {
 if !unit.present || unit.owner>=16 {return false}
 primary:=neutral_relationships[unit.owner]
 if relationship_row {primary=relationships[unit.owner]}
 if primary==0 {return true}
 if unit.status_flags&0x1000!=0 || unit.navigation_flags&0xf000!=0 {return false}
 if relationships[unit.owner]==0 {return false}
 return unit.animation_state==3 || unit.status_flags&0x4000!=0
}

// Entry policy of 004ec6b0, including cache reuse, relationship-row selection,
// stale aggressor cleanup, the AI forest-mask exception and the computer-mode
// same-goal gate and target footprint/goal transformation.
native_point_waypoint_cache :: proc(world:^Pud,occupants:[]Native_Waypoint_Occupant,request:Native_Point_Waypoint_Request,after:[]u16=nil) -> Native_Point_Waypoint_Result {
 result:=Native_Point_Waypoint_Result{cache=request.cache,cache_index=request.cache_index,aggressor=request.aggressor,mask=request.mask}
 copy(after,world.terrain_flags)
 if request.cache_index<NATIVE_WAYPOINT_CAPACITY && request.cache[request.cache_index]!=255 {result.found=true;return result}
 result.initialized=true;result.cache_index=0
 result.relationship_row=!request.aggressor && request.kind_flags&0x6000300==0 && (request.order_flags&2!=0 || request.computer_mode && request.order_flags&0x2000!=0)
 tx,ty:=native_waypoint_target_goal(world,request.kind_flags,request.sx,request.sy,request.tx,request.ty,request.target)
 gx,gy:=tx,ty
 if request.coarse {gx&=~int(1);gy&=~int(1)}
 if request.computer_mode && request.sx==gx && request.sy==gy {return result}
 if request.aggressor_dead {result.aggressor=false}
 if !result.aggressor && request.player_status!=0 && request.invisibility_ticks==0 {result.mask&=0xfffb}
 ignored:=make([]bool,len(world.terrain_flags));defer delete(ignored)
 for unit,i in occupants {if i>=len(ignored) {break};ignored[i]=native_waypoint_ignore_occupant(unit,result.relationship_row,request.relationships,request.neutral_relationships)}
 result.cache,result.found=native_transport_waypoint_cache(world,ignored,request.sx,request.sy,tx,ty,result.mask,request.coarse,after,request.target)
 result.rebuilt=true
 return result
}
