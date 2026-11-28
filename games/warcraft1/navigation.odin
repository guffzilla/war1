package warcraft1

import "core:math"

navigation_ground: [MAX_MAP_CELLS]bool
navigation_occupancy: [MAX_MAP_CELLS]int
navigation_reservations: [MAX_MAP_CELLS]int
native_unit_grid_flags: [MAX_MAP_CELLS]bool
native_unit_grid_owner: [MAX_MAP_CELLS]u16
// FUN_004de090 and FUN_004de150 share one pointer slot per map cell.
// The tag disambiguates the native entity kind represented by the stored slot.
native_occupancy_owner_kind: [MAX_MAP_CELLS]u8
native_unit_grid_initialized: bool

NATIVE_OCCUPANT_NONE :: u8(0)
NATIVE_OCCUPANT_UNIT :: u8(1)
NATIVE_OCCUPANT_BUILDING :: u8(2)
NATIVE_OCCUPANT_MINE :: u8(3)
// 004de440 reads DAT_00708234 for its cardinal road-connectivity check.
NATIVE_ROAD_OWNER_MASKS :: [5]u16{0x0001,0x0002,0x0002,0x0002,0x0000}
// Both 004de440 and 004de510 reject a cell when its fog-atlas word intersects
// DAT_0070824C[current player]. Odin indexes this table by the placing team.
NATIVE_CONNECTION_VISIBILITY_MASKS :: [5]u16{0x001f,0x1f00,0x0000,0x0008,0x2828}
// FUN_004de090 ORs DAT_00708240[team] | 0x200 into every footprint cell.
NATIVE_STRUCTURE_OWNER_MASKS :: [5]u16{0x1000,0x0800,0x0800,0x0800,0}

native_road_owner_mask :: proc(team: u8) -> u16 {
	if net_session_active {return 1 if team==0 else 2 if team<NET_MAX_PLAYERS else 0}
	if team>=len(NATIVE_ROAD_OWNER_MASKS) {return 0}
	masks:=NATIVE_ROAD_OWNER_MASKS
	return masks[team]
}

native_structure_owner_mask :: proc(team: u8) -> u16 {
	if net_session_active {return 0x1000 if team==0 else 0x0800 if team<NET_MAX_PLAYERS else 0}
	if team>=len(NATIVE_STRUCTURE_OWNER_MASKS) {return 0}
	masks:=NATIVE_STRUCTURE_OWNER_MASKS
	return masks[team]
}

native_occupancy_write_owner :: proc(cell: int,kind: u8,slot: u16) {
	if cell<0 || cell>=MAP_W*MAP_H {return}
	native_occupancy_owner_kind[cell]=kind
	native_unit_grid_owner[cell]=slot
}

// FUN_004de090 writes one shared pointer across the complete structure
// footprint; buildings and gold mines use this same native grid.
native_structure_grid_register :: proc(kind: u8,slot: u16,team: u8,x,y,width,height: int) {
	if !native_unit_grid_initialized || slot==0 || slot>200 || width<=0 || height<=0 {return}
	mask:=native_structure_owner_mask(team)|0x200
	for yy in max(0,y)..<min(MAP_H,y+height) {
		for xx in max(0,x)..<min(MAP_W,x+width) {
			cell:=yy*MAP_W+xx
			terrain_flags[cell]|=mask
			native_occupancy_write_owner(cell,kind,slot)
		}
	}
}

// FUN_004de6e0 clears footprint pointers unconditionally at the structure's
// death-animation checkpoint, matching the native routine even if a later
// registration has replaced one of those pointers.
native_structure_grid_clear :: proc(x,y,width,height: int,team: u8) {
	if !native_unit_grid_initialized || width<=0 || height<=0 {return}
	mask:=native_structure_owner_mask(team)|0x200
	for yy in max(0,y)..<min(MAP_H,y+height) {
		for xx in max(0,x)..<min(MAP_W,x+width) {
			cell:=yy*MAP_W+xx
			terrain_flags[cell]&=~mask
			native_occupancy_write_owner(cell,NATIVE_OCCUPANT_NONE,0)
		}
	}
}

// The owner stores the shared entity-pool slot, matching the native pointer
// identity when a released slot is reused by a later entity.
native_unit_grid_register :: proc(unit: ^Unit) {
	if !native_unit_grid_initialized || unit==nil || !native_unit_alive(unit) || !unit_occupies_ground(unit^) {return}
	cell:=unit_ground_cell(unit^)
	if cell<0 || cell>=MAP_W*MAP_H {return}
	if unit.native_slot==0 || unit.native_slot>200 {return}
	native_unit_grid_flags[cell]=true
	terrain_flags[cell]|=0x100
	native_occupancy_write_owner(cell,NATIVE_OCCUPANT_UNIT,unit.native_slot)
}

native_unit_grid_clear :: proc(unit: ^Unit) {
	if !native_unit_grid_initialized || unit==nil {return}
	cell:=unit_ground_cell(unit^)
	if cell<0 || cell>=MAP_W*MAP_H {return}
	native_unit_grid_flags[cell]=false
	terrain_flags[cell]&=~u16(0x100)
	if native_occupancy_owner_kind[cell]==NATIVE_OCCUPANT_UNIT && native_unit_grid_owner[cell]==unit.native_slot {
		native_occupancy_write_owner(cell,NATIVE_OCCUPANT_NONE,0)
	}
}

native_unit_grid_rebuild :: proc() {
	for cell in 0..<MAP_W*MAP_H {
		terrain_flags[cell]&=~u16(0x100)
		native_unit_grid_flags[cell]=false
		native_unit_grid_owner[cell]=0
		native_occupancy_owner_kind[cell]=NATIVE_OCCUPANT_NONE
	}
	native_unit_grid_initialized=true
	// Scenario registration and later saves replay the shared 200-slot table
	// in native allocation order. Every entity type writes the same pointer map.
	for slot in 1..=200 {
		for unit in units {
			if unit.native_slot!=u16(slot) || !native_unit_alive(unit) || !unit_occupies_ground(unit) {continue}
			cell:=unit_ground_cell(unit)
			if cell<0 || cell>=MAP_W*MAP_H {continue}
			native_unit_grid_flags[cell]=true
			terrain_flags[cell]|=0x100
			native_occupancy_write_owner(cell,NATIVE_OCCUPANT_UNIT,unit.native_slot)
		}
		for building in buildings {
			if building.native_slot!=u16(slot) || building.native_ai_reserved || !(building.health>0 || building.death.phase<2) {continue}
			native_structure_grid_register(NATIVE_OCCUPANT_BUILDING,building.native_slot,building.team,int(building.x),int(building.y),building.footprint,building_height(building))
		}
		for mine in mines {
			if mine.native_slot!=u16(slot) || !native_mine_occupies(mine) {continue}
			native_structure_grid_register(NATIVE_OCCUPANT_MINE,mine.native_slot,mine.team,int(mine.x),int(mine.y),3,3)
		}
	}
}

// Older recreation saves kept the native 0x100 bit only in the separate
// occupancy grid. Restore its terrain-word projection without replacing
// saved pointer ownership (which can intentionally differ after overlap).
native_sync_unit_terrain_flags :: proc() {
	for occupied,cell in native_unit_grid_flags[:MAP_W*MAP_H] {
		if occupied {terrain_flags[cell]|=0x100
		} else {terrain_flags[cell]&=~u16(0x100)}
	}
}

native_unit_grid_owner_index :: proc(slot: u16) -> int {
	if slot==0 || slot>200 {return -1}
	owner:=-1
	for unit,index in units {if unit.native_slot==slot {owner=index}}
	return owner
}

// FUN_00508850 selects a team wall mask only for computer controlled,
// non-worker movers that have no secondary target. Native +0x36 is the
// attack cooldown; a nonzero value keeps the full collision mask active.
native_path_block_mask :: proc(unit_index: int) -> u16 {
	mask:=u16(0x3cc)
	if unit_index<0 || unit_index>=len(units) {return mask}
	unit:=units[unit_index]
	if native_player_control(unit.team)!=0 && (unit.kind<2 || unit.kind>3) && unit.native_secondary_target_id==0 {
		if current_scenario.terrain_resource_id==0xb7 {mask=0x3c0
		} else if unit.attack_wait<=0 {mask&=~native_collision_wall_mask(unit.team)}
	}
	return mask
}

navigation_cell :: proc(x,y: f32) -> int {
	return clamp(int(math.round(y)),0,MAP_H-1)*MAP_W+clamp(int(math.round(x)),0,MAP_W-1)
}

refresh_navigation :: proc() {
	if !native_unit_grid_initialized {native_unit_grid_rebuild()}
	for i in 0..<len(navigation_ground) {
		// 00508b10 accepts a waypoint solely when the native terrain word
		// passes the 0x3cc mask. Structure and mine footprints are registered
		// into that same word by 004de090/004de150.
		navigation_ground[i]=terrain_flags[i]&0x3cc==0
		navigation_occupancy[i]=0
		navigation_reservations[i]=-1
	}
	for u in units {if native_unit_alive(u) && unit_occupies_ground(u) {navigation_occupancy[unit_ground_cell(u)]+=1}}
	for u,i in units {
		if native_unit_alive(u) && u.order_transition.active {
			cell:=navigation_cell(u.order_transition.goal.x,u.order_transition.goal.y)
			if navigation_reservations[cell]<0 {navigation_reservations[cell]=i}
			continue
		}
		if native_unit_alive(u) && unit_occupies_ground(u) && u.entry.phase==0 && abs(u.x-u.next_x)+abs(u.y-u.next_y)>0.02 {
			cell:=navigation_cell(u.next_x,u.next_y)
			if navigation_reservations[cell]<0 {navigation_reservations[cell]=i}
		}
	}
}

navigation_step_open :: proc(x,y,unit_index: int) -> bool {
	if x<0 || y<0 || x>=MAP_W || y>=MAP_H {return false}
	cell:=y*MAP_W+x
	// FUN_00508b10 checks the live grid word against 0x3cc. The route planner
	// may locally mask an eligible occupant's 0x100 bit, but this step check
	// does not. Unit registration mirrors the native 0x100 bit into the
	// terrain word; the separate grid also retains occupancy identity.
	// 004ee130 transfers the unit's occupancy bit as soon as 00508b10 accepts
	// a step, while its sprite interpolates toward that committed tile. Later
	// animation ticks continue that accepted step without revalidating it.
	if unit_index>=0 && unit_index<len(units) && unit_ground_cell(units[unit_index])==cell {return true}
	if terrain_flags[cell]&0x3cc!=0 {return false}
	return !native_unit_grid_flags[cell]
}

next_path_point :: proc(start_x,start_y,goal_x,goal_y: f32,unit_index: int=-1) -> [2]f32 {
 start:=[2]int{clamp(int(math.round(start_x)),0,MAP_W-1),clamp(int(math.round(start_y)),0,MAP_H-1)}
 goal:=[2]int{clamp(int(math.round(goal_x)),0,MAP_W-1),clamp(int(math.round(goal_y)),0,MAP_H-1)}
 if abs(start_x-f32(start.x))+abs(start_y-f32(start.y))>0.02 {return {f32(start.x),f32(start.y)}}
 if start==goal {return {f32(start.x),f32(start.y)}}
 if unit_index<0 || unit_index>=len(units) {
  path:=native_plan_path(start,goal)
  if path[0]>=8 {return {start_x,start_y}}
  point:=native_step_point(start,int(path[0]));return {f32(point.x),f32(point.y)}
 }
 u:=&units[unit_index]
 goal_cell:=native_cell(goal)
 // 00508850 trusts an existing route while its cursor is below 20 and the
 // current byte is not 0xfe. Native order callbacks invalidate it explicitly;
 // unrelated terrain changes and coordinate bookkeeping do not trigger a
 // global replan before the next raw step check.
 if !u.native_path_valid || u.native_path_cursor>=20 || u.native_path[u.native_path_cursor]>=8 {
  // 00508850 passes the current primary pointer to 005085d0. Worker
  // destinations are stored separately from attack targets in Odin.
  target_building:=u.building_target
  if u.repair_target>=0 {target_building=u.repair_target}
  if u.construction_target>=0 {target_building=u.construction_target}
  if u.native_worker_return.active && (u.mining || u.gathering) {
   for b,index in buildings {if b.entity_id==u.native_worker_return.depot_id {target_building=index;break}}
  }
  target_mine:=-1
  if u.mining && u.carried_gold==0 && !u.native_worker_return.active {target_mine=u.mine_index}
  u.native_path=native_plan_path(start,goal,unit_index,target_building,target_mine)
  u.native_path_cursor=0;u.native_path_valid=true;u.native_path_goal=goal_cell;u.path_revision=world_revision;u.native_path_expected=native_cell(start)
 }
 direction:=u.native_path[u.native_path_cursor]
 if direction>=8 {return {start_x,start_y}}
 next:=native_step_point(start,int(direction))
 // A blocked step is distinct from static path failure. 00508b10 does
 // not consume its direction until the caller's destination check succeeds.
 return {f32(next.x),f32(next.y)}
}
