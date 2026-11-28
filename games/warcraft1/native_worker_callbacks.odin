package warcraft1

// Native +0x4b bit 8 gates the remembered +0x40 coordinate/+0x44 primary.
Native_Worker_Memory :: struct {
	kind: u8, // 0 absent, 1 forest coordinate, 2 mine primary
	point: [2]int,
	mine: int,
}

Native_Worker_Return :: struct {
	active: bool,
	depot_id: u32,
	point: [2]int,
}

native_worker_memory_valid :: proc(memory: Native_Worker_Memory,mine_count: int) -> bool {
	if memory.kind==0 {return true}
	if memory.kind>2 || !native_inside(memory.point) {return false}
	return memory.kind==1 || memory.mine>=0 && memory.mine<mine_count
}

// 004ec5f0 initializes +0x4a/+0x4b, clearing old cargo and work progress.
native_set_worker_harvest :: proc(unit: ^Unit,forest,mine: int) {
	if mine>=0 && (mine>=len(mines) || !native_mine_alive(mines[mine])) {return}
	stop_unit(unit,true)
	unit.native_worker_memory={}
	unit.carried_gold,unit.carried_wood=0,0
	unit.harvest_ticks=0;unit.harvest_sound=0
	unit.mining,unit.gathering=mine>=0,forest>=0
	if mine>=0 {
		unit.mine_index=mine
		unit.target_x,unit.target_y=mines[mine].x,mines[mine].y
	} else {
		unit.gather_index=forest
		goal:=[2]int{forest%MAP_W,forest/MAP_W}
		point:=native_coordinate_destination(unit^,goal,10)
		// The clipped +0x52 coordinate is also the work callback's tree
		// target; there is no separate original click coordinate in the record.
		unit.gather_index=native_cell(point)
		unit.target_x,unit.target_y=f32(point.x),f32(point.y)
	}
	unit.native_callback_order,unit.native_callback_suborder=3,10
	native_invalidate_path(unit)
}

// 004ec790 queues movement/suborder 11. Cargo and the remembered work
// coordinate survive; replacement suppresses the old script's effects.
native_set_worker_return :: proc(unit: ^Unit) {
	if unit.carried_gold==0 && unit.carried_wood==0 {return}
	stop_unit(unit,true)
	unit.mining,unit.gathering=unit.carried_gold>0,unit.carried_wood>0
	unit.native_worker_return=Native_Worker_Return{active=true,depot_id=native_depot_ids[unit.team],point=native_depot_anchors[unit.team]}
	depot:=-1
	for b,index in buildings {if b.entity_id==unit.native_worker_return.depot_id {depot=index;break}}
	if depot>=0 {
		b:=buildings[depot];unit.native_worker_return.point={int(b.x),int(b.y)}
		point:=native_worker_site_destination(unit^,b.x,b.y,b.footprint,building_height(b))
		unit.target_x,unit.target_y=f32(point.x),f32(point.y)
	} else {
		point:=native_coordinate_destination(unit^,unit.native_worker_return.point,11)
		unit.native_worker_return.point=point
		unit.target_x,unit.target_y=f32(point.x),f32(point.y)
	}
	unit.native_callback_order,unit.native_callback_suborder=3,11
	native_invalidate_path(unit)
}

Native_Worker_Arrival :: struct {
	order: u8, // 10 mine harvest, 11 depot return
	target: int,
	script: Native_Motion,
	clock: f32,
}

// Player group orders pass through 0050a630 -> 004ee200 before 004f2ee0
// sets its delay flag. An in-range target consumes the pending suborder now;
// its animation is initialized only when the retained script reaches opcode 0.
native_worker_command_at_site :: proc(unit: Unit,x,y: f32,width,height: int) -> bool {
	// Setters use +0x0a/+0x0c, which already names the committed next
	// cell while the displayed sprite is still finishing its walking step.
	cell:=unit_ground_point(unit);point:=native_worker_site_destination(unit,x,y,width,height)
	return abs(cell.x-point.x)<=1 && abs(cell.y-point.y)<=1
}

native_queue_worker_harvest :: proc(unit: ^Unit,forest,mine: int) {
	if mine>=0 && (mine>=len(mines) || !native_mine_alive(mines[mine])) {return}
	native_set_worker_harvest(unit,forest,mine)
	reached:=false
	if mine>=0 && mine<len(mines) {
		m:=mines[mine];point:=native_worker_site_destination(unit^,m.x,m.y,3,3)
		unit.target_x,unit.target_y=f32(point.x),f32(point.y)
		reached=native_worker_command_at_site(unit^,m.x,m.y,3,3)
	} else if forest>=0 {
		point:=[2]int{unit.gather_index%MAP_W,unit.gather_index/MAP_W}
		reached=native_worker_command_at_site(unit^,f32(point.x),f32(point.y),1,1)
	}
	if reached {unit.native_callback_order,unit.native_callback_suborder=10,31}
	native_group_order_queued(unit)
}

native_queue_worker_return :: proc(unit: ^Unit) {
	if unit.carried_gold==0 && unit.carried_wood==0 {return}
	native_set_worker_return(unit)
	for b in buildings {
		if b.entity_id==unit.native_worker_return.depot_id && native_worker_command_at_site(unit^,b.x,b.y,b.footprint,building_height(b)) {
			unit.native_callback_order,unit.native_callback_suborder=11,31;break
		}
	}
	native_group_order_queued(unit)
}

native_queue_worker_repair :: proc(unit: ^Unit,target: int) {
	stop_unit(unit,true)
	unit.repair_target=target
	b:=buildings[target];point:=native_worker_site_destination(unit^,b.x,b.y,b.footprint,building_height(b))
	unit.target_x,unit.target_y=f32(point.x),f32(point.y)
	unit.native_callback_order,unit.native_callback_suborder=3,14
	if native_worker_command_at_site(unit^,b.x,b.y,b.footprint,building_height(b)) {unit.native_callback_order,unit.native_callback_suborder=14,31}
	native_group_order_queued(unit)
}

native_dispatch_worker_at_checkpoint :: proc(unit: ^Unit,frame: int) -> bool {
	order:=unit.native_callback_order
	if order!=10 && order!=11 {return false}
	if order==10 && unit.gathering {
		unit.harvest_script=native_animation_begin(unit.kind,4,frame);unit.harvest_clock=0
	} else {
		target:=unit.mine_index
		if order==11 {
			target=-1
			for b,index in buildings {if b.entity_id==unit.native_worker_return.depot_id {target=index;break}}
		}
		native_begin_worker_arrival(unit,order,target)
		unit.native_worker_arrival.script.frame=frame
	}
	unit.motion.active=false;unit.motion_clock=0
	return true
}

// 005093a0 consumes movement suborder 10/11 and initializes the script.
// 0050a2f0 visits that new callback later, rather than entering immediately.
native_begin_worker_arrival :: proc(unit: ^Unit,order: u8,target: int,invalid_primary: bool=false) {
	state:=4 if order==10 else 2
	// 004edf70 calls 00508be0 before consuming the arrival suborder.
	// 004ee130 skips the range callback when 004ee360 clears an invalid
	// primary. It still consumes the arrival suborder, retaining +0x50.
	if !invalid_primary {native_invalidate_path(unit)}
	unit.native_worker_arrival=Native_Worker_Arrival{order=order,target=target,script=native_animation_begin(unit.kind,state)}
	unit.native_callback_order,unit.native_callback_suborder=order,31
	unit.motion.active=false;unit.motion_clock=0
	unit.next_x,unit.next_y=unit.x,unit.y
}

update_native_worker_arrival :: proc(unit: ^Unit,dt: f32) -> bool {
	arrival:=&unit.native_worker_arrival
	if !arrival.script.active {return false}
	arrival.clock+=dt
	for arrival.clock>=ANIMATION_TICK-0.00001 {
		arrival.clock=max(0,arrival.clock-ANIMATION_TICK)
		events:=native_animation_tick(&arrival.script,0,unit.carried_gold>0 || unit.carried_wood>0)
		if events.attacks>0 {unit.invisible_seconds=0}
		native_collision_status_checkpoint(unit,events.checkpoint)
		if unit.native_status_checkpoint_consumed {return true}
		if !events.checkpoint {continue}
		if native_work_checkpoint_retaliation(unit) {return true}
		order,target:=arrival.order,arrival.target
		valid:=false
		x,y: f32
		width,height:=3,3
		if order==10 {
			if target>=0 && target<len(mines) {m:=mines[target];valid=native_mine_alive(m);x,y=m.x,m.y}
		} else if target>=0 && target<len(buildings) {
			b:=buildings[target];valid=b.health>0 && !b.constructing && b.team==unit.team && is_resource_depot(b.kind)
			x,y=b.x,b.y;width,height=b.footprint,building_height(b)
		}
		arrival^={}
		if !valid {native_work_stop_checkpoint(unit);return true}
		if !native_worker_at_site(unit^,x,y,width,height) {
			point:=native_worker_site_destination(unit^,x,y,width,height)
			unit.target_x,unit.target_y=f32(point.x),f32(point.y)
			unit.native_callback_order,unit.native_callback_suborder=3,order
			native_invalidate_path(unit)
			return true
		}
		begin_worker_entry(unit,2 if order==10 else 3,target,{int(x),int(y)})
		return true
	}
	return true
}

native_worker_arrival_valid :: proc(unit: Unit,building_count,mine_count: int) -> bool {
	a:=unit.native_worker_arrival
	if !(a.clock>=0 && a.clock<=ANIMATION_TICK) {return false}
	if !a.script.active {return a.order==0}
	if !is_worker(unit) || !native_unit_alive(unit) || unit_is_contained(unit) || unit.entry.phase!=0 || unit.order_transition.active {return false}
	if a.script.pc<0 || a.script.pc>=len(animation_script) || a.script.wait<0 || a.script.wait>255 || a.script.frame<0 || a.script.frame>255 {return false}
	if a.order==10 {return unit.mining && a.target>=-1 && a.target<mine_count && (a.target>=0 || unit.mine_index==-1) && unit.carried_gold==0 && unit.carried_wood==0}
	return a.order==11 && a.target>=-1 && a.target<building_count && (unit.carried_gold>0 || unit.carried_wood>0)
}
