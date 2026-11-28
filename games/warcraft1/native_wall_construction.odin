package warcraft1

Native_Wall_Construction :: struct {
	cell: int,
	counter: Native_Production,
	clock: f32,
	cancel_requested: bool,
	active: bool,
}

// 004ee910 places the pending tile through 00507fa0 (column three,
// connection mask 0x10), then starts type-53 production on the worker.
begin_native_wall :: proc(worker: ^Unit,x,y: int) {
	stop_unit(worker,true)
	cell:=y*MAP_W+x
	terrain_flags[cell]=(terrain_flags[cell]&0xfff0)|0x10
	native_connection_cell(x,y,true,true)
	worker.wall_construction=Native_Wall_Construction{cell=cell,counter=native_production_begin(worker.kind,int(ORIGINAL_BUILD_TICKS[53])),active=true}
}

// 004ee910 starts type-53 production on the selected command entity after it
// places the pending wall. In the native HUD this entity is the Town Hall.
begin_native_wall_building :: proc(building: ^Building,x,y: int) {
	cell:=y*MAP_W+x
	terrain_flags[cell]=(terrain_flags[cell]&0xfff0)|0x10
	native_connection_cell(x,y,true,true)
	building.wall_construction=Native_Wall_Construction{cell=cell,active=true}
}

// 00708228: human walls use bit four, computer walls bit eight.
complete_native_wall :: proc(cell: int,team: u8) {
	if net_session_active {net_wall_owner[cell]=team}
	x,y:=cell%MAP_W,cell/MAP_W
	owner:u16=4;if team!=0 {owner=8}
	terrain_flags[cell]=(terrain_flags[cell]&0xfff0)|owner
	wall_health[cell]=20
	native_connection_cell(x,y,true)
	native_connection_cell(x-1,y,true);native_connection_cell(x+1,y,true)
	native_connection_cell(x,y-1,true);native_connection_cell(x,y+1,true)
	terrain_tiles[cell]=(terrain_tiles[cell]&0x7ff)|0xa000
	world_revision+=1
}

abandon_native_wall :: proc(worker: ^Unit) {
	if !worker.wall_construction.counter.active {return}
	cell:=worker.wall_construction.cell
	// 00509d10 clears pending production tiles in its structure branch only;
	// a killed worker leaves the pending wall marker and receives no refund.
	if native_unit_alive(worker) && cell>=0 && cell<MAP_W*MAP_H {terrain_flags[cell]&=~u16(0x10)}
	worker.wall_construction={}
}

update_native_wall :: proc(worker: ^Unit,dt: f32) -> bool {
	wall:=&worker.wall_construction
	if !wall.counter.active {return false}
	wall.clock+=dt
	for wall.clock>=ANIMATION_TICK-0.00001 {
		wall.clock=max(0,wall.clock-ANIMATION_TICK)
		if !native_production_tick(&wall.counter,wall.cancel_requested) {continue}
		cell:=wall.cell
		if wall.cancel_requested {
			// 004dfa90 refunds three quarters and clears only the pending bit.
			gold,wood:=original_cost(53);gold=gold*3/4;wood=wood*3/4
			if !network_active && friendly(worker.team) {player_gold+=gold;player_wood+=wood
			} else {team_gold[worker.team]+=gold;team_wood[worker.team]+=wood}
			terrain_flags[cell]&=~u16(0x10)
		} else {complete_native_wall(cell,worker.team)}
		worker.wall_construction={}
		stop_unit(worker)
		break
	}
	return true
}

// Production begins after the selected building reaches its idle-script
// checkpoint; cancellation stays armed through that transition.
update_native_building_wall :: proc(building: ^Building,dt: f32) -> bool {
	wall:=&building.wall_construction
	if !wall.active {return false}
	if !wall.counter.active {
		if native_building_pending_production(building,dt) {
			cancel:=wall.cancel_requested
			wall.counter=native_production_begin(building.kind,int(ORIGINAL_BUILD_TICKS[53]))
			wall.counter.cancel_requested=cancel
		}
		return true
	}
	wall.clock+=dt
	for wall.clock>=ANIMATION_TICK-0.00001 {
		wall.clock=max(0,wall.clock-ANIMATION_TICK)
		if !native_production_tick(&wall.counter,wall.cancel_requested) {continue}
		cell:=wall.cell
		if wall.cancel_requested {
			gold,wood:=original_cost(53);gold=gold*3/4;wood=wood*3/4
			native_production_refund(building.team,gold,wood)
			terrain_flags[cell]&=~u16(0x10)
		} else {complete_native_wall(cell,building.team)}
		wall^={}
		break
	}
	return true
}

// 00509d10 removes a still-pending wall when its production entity dies.
abandon_native_building_wall :: proc(building: ^Building) {
	wall:=&building.wall_construction
	if !wall.active {return}
	if wall.cell>=0 && wall.cell<MAP_W*MAP_H {terrain_flags[wall.cell]&=~u16(0x10)}
	wall^={}
}
