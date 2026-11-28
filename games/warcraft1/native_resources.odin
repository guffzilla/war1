package warcraft1

unit_is_contained :: proc(unit: Unit) -> bool {
	return unit.construction_inside || unit.resource_inside
}

// 004e8ef0 and 004e8e60 record cargo as a fixed 100 units and award one
// score point per delivered load, regardless of the remaining mine reserve.
native_record_worker_delivery :: proc(unit: Unit,gold,wood: int) {
	if unit.team>=len(team_score) {return}
	if gold>0 {
		team_gold_harvested[unit.team]+=100
		team_score[unit.team]+=1
	} else if wood>0 {
		team_wood_harvested[unit.team]+=100
		team_score[unit.team]+=1
	}
}

// 004e8ef0: enter at the entity anchor, transfer cargo immediately, then
// order 13 (state 2) with animation wait byte 0x50. 004e9280 exits at
// the next script checkpoint and restores the harvesting destination.
enter_resource_site :: proc(unit: ^Unit,target: int,deposit: bool) {
	work_point:=[2]int{int(unit.target_x),int(unit.target_y)}
	x,y: f32
	if deposit {x,y=buildings[target].x,buildings[target].y} else {x,y=mines[target].x,mines[target].y}
	if unit_occupies_ground(unit^) {navigation_occupancy[unit_ground_cell(unit^)]-=1;native_unit_grid_clear(unit)}
	cell:=navigation_cell(unit.next_x,unit.next_y)
	if navigation_reservations[cell]>=0 && &units[navigation_reservations[cell]]==unit {navigation_reservations[cell]=-1}
	unit.resource_inside=true;unit.resource_deposit=deposit;unit.resource_target=target
	unit.selected=false;unit.native_selection_order=0;unit.motion.active=false;unit.motion_clock=0;native_invalidate_path(unit)
	unit.x,unit.y=x,y;unit.next_x,unit.next_y=x,y;unit.target_x,unit.target_y=x,y
	set_unit_ground_from_position(unit)
	unit.resource_script=native_animation_begin(unit.kind,2);unit.resource_script.wait=80
	unit.resource_clock=0
	unit.native_callback_order,unit.native_callback_suborder=13,31
	if deposit {
		native_record_worker_delivery(unit^,unit.carried_gold,unit.carried_wood)
		if !network_active && friendly(unit.team) {player_gold+=unit.carried_gold;player_wood+=unit.carried_wood
		} else {team_gold[unit.team]+=unit.carried_gold;team_wood[unit.team]+=unit.carried_wood}
		unit.carried_gold,unit.carried_wood=0,0
		unit.native_worker_return={}
	} else {
		// Original cargo is a flag, always worth 100 even for the final
		// partially depleted load; only the mine decrement is clamped.
		decrement:=100
		// 004e8ef0 charges computer workers only five reserve points while
		// their mine's entire footprint remains unexplored by the human.
		if native_player_control(unit.team)==1 {
			unexplored:=true
			for yy in int(y)..<int(y)+3 {for xx in int(x)..<int(x)+3 {
				if native_inside({xx,yy}) && explored[yy*MAP_W+xx] {unexplored=false}
			}}
			if unexplored {decrement=5}
		}
		mines[target].gold=max(0,mines[target].gold-decrement)
		unit.carried_gold=100
		if native_mine_alive(mines[target]) {
			unit.native_worker_memory=Native_Worker_Memory{kind=2,point=work_point,mine=target}
		} else {unit.native_worker_memory={}}
		if mines[target].gold==0 {update_native_mine_death(target,0)}
	}
}

release_resource_worker :: proc(unit: ^Unit) {
	if !unit.resource_inside {return}
	unit.resource_inside=false;unit.resource_script.active=false;unit.resource_clock=0
	if !native_unit_alive(unit) {return}
	x,y:=int(unit.x),int(unit.y)
	width,height:=3,3
	if unit.resource_deposit && unit.resource_target>=0 && unit.resource_target<len(buildings) {
		b:=buildings[unit.resource_target];width,height=b.footprint,building_height(b)
	}
	point,ok:=native_spawn_location(x,y,width,height,worker_exit_reference(unit^))
	if !ok {unit.health=0;unit.death_hidden=true;begin_native_unit_death(unit);return}
	unit.x,unit.y=point.x,point.y;unit.next_x,unit.next_y=point.x,point.y
	unit.target_x,unit.target_y=point.x,point.y
	set_unit_ground_from_position(unit)
	unit.native_ground_detached=false
	navigation_occupancy[unit_ground_cell(unit^)]+=1
	native_unit_grid_register(unit)
	unit.path_wait=0;native_invalidate_path(unit)
}

// 004e9280 shares its post-release routing with waiting construction workers.
native_worker_exit_orders :: proc(unit: ^Unit) {
	if !native_unit_alive(unit) {return}
	unit.mining,unit.gathering=false,false
	native_enter_movement_idle(unit)
	defer {
		if unit.native_callback_order==3 {
			// 004e9280 queues the next resource command inside its callback;
			// 0050a2f0 consumes it via 005093a0 in this same visit. The fresh
			// exit-idle script is replaced immediately, without another tick.
			unit.order_transition={};unit.native_idle_script={};unit.native_idle_clock=0
			unit.motion=native_motion_begin(unit.kind);unit.motion_clock=0;unit.motion_checkpoint=false
		}
	}
	if unit.carried_gold>0 || unit.carried_wood>0 {native_set_worker_return(unit);return}
	if native_player_control(unit.team)==1 {
		for &other,index in units {if &other==unit {if native_computer_worker_allocate(index) {return};break}}
	}
	memory:=unit.native_worker_memory
	unit.native_worker_memory={}
	if memory.kind==1 {native_set_worker_harvest(unit,memory.point.y*MAP_W+memory.point.x,-1)
	} else if memory.kind==2 && memory.mine>=0 && memory.mine<len(mines) && native_mine_alive(mines[memory.mine]) {native_set_worker_harvest(unit,-1,memory.mine)}
}

update_resource_containment :: proc(unit: ^Unit,dt: f32) -> bool {
	if !unit.resource_inside {return false}
	if unit.resource_deposit {
		if unit.resource_target<0 || unit.resource_target>=len(buildings) || buildings[unit.resource_target].health<=0 {
			unit.health=0;unit.death_hidden=true;begin_native_unit_death(unit);return true
		}
	} else if unit.resource_target<0 || unit.resource_target>=len(mines) {
		release_resource_worker(unit);return true
	}
	unit.resource_clock+=dt
	for unit.resource_clock>=ANIMATION_TICK-0.00001 {
		unit.resource_clock=max(0,unit.resource_clock-ANIMATION_TICK)
		events:=native_animation_tick(&unit.resource_script,0,unit.carried_gold>0 || unit.carried_wood>0)
		native_collision_status_checkpoint(unit,events.checkpoint)
		if unit.native_status_checkpoint_consumed {return true}
		if events.checkpoint {
			release_resource_worker(unit)
			native_worker_exit_orders(unit)
			break
		}
	}
	return true
}

// 0050a230 prioritizes carried goods, then a remembered harvest target,
// then the current anchor when choosing the perimeter search reference.
worker_exit_reference :: proc(unit: Unit) -> [2]int {
	if unit.carried_gold>0 || unit.carried_wood>0 {
		return native_depot_anchors[unit.team]
	}
	if unit.native_worker_memory.kind!=0 {return unit.native_worker_memory.point}
	return {int(unit.x),int(unit.y)}
}
