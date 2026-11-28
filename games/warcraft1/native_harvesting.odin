package warcraft1

// 004e90b0 / 004df970 call 004daf60 before performing work. A completed
// work script must not be retained again when that response replaces the job.
native_work_checkpoint_retaliation :: proc(unit: ^Unit) -> bool {
	index:=-1
	for &candidate,candidate_index in units {if &candidate==unit {index=candidate_index;break}}
	if index<0 {return false}
	repair,harvest:=unit.repair_script,unit.harvest_script
	arrival:=unit.native_worker_arrival
	frame:=native_unit_animation_state(unit^).frame
	unit.repair_script.active=false;unit.harvest_script.active=false
	unit.native_worker_arrival.script.active=false
	if native_checkpoint_retaliation(index) {
		// 0050a2f0 dispatches the callback's replacement in the same visit.
		// Retain the displayed work frame when beginning the escape/work route.
		unit.order_transition={}
		if unit.native_callback_order==3 && !native_dispatch_repair_at_checkpoint(unit,frame) {
			unit.motion=native_animation_begin(unit.kind,3,frame);unit.motion_clock=0;unit.motion_checkpoint=false
		}
		return true
	}
	unit.repair_script,unit.harvest_script=repair,harvest
	unit.native_worker_arrival=arrival
	return false
}

native_work_stop_checkpoint :: proc(unit: ^Unit) {
	// 0050a5b0 changes scripts without resetting the displayed frame.
	// Capture it before clearing Odin's separate repair/harvest scripts.
	frame:=native_unit_animation_state(unit^).frame
	cursor:=unit.native_path_cursor
	unit.repair_script.active=false;unit.repair_clock=0
	unit.harvest_script.active=false;unit.harvest_clock=0;unit.harvest_sound=0
	unit.native_worker_arrival={}
	stop_unit(unit)
	// Internal Stop dispatch changes the callback/script, not native +0x50.
	unit.native_path_cursor=cursor
	if !unit.order_transition.active {native_enter_movement_idle(unit);unit.native_idle_script.frame=frame}
}

// 005078a0 scans complete square rings in E/S/W/N order, including the
// repeated corner checks. Eligibility comes only from the installed table.
native_find_next_tree :: proc(x,y: int) -> int {
	px,py:=x,y
	dx:=[4]int{1,0,-1,0};dy:=[4]int{0,1,0,-1}
	for width:=3;width<=9;width+=2 {
		px-=1;py-=1
		for edge in 0..<4 {
			for step in 0..<width {
				if native_inside({px,py}) && native_tree_harvestable(py*MAP_W+px) {return py*MAP_W+px}
				px+=dx[edge];py+=dy[edge]
			}
			px-=dx[edge];py-=dy[edge]
		}
	}
	return -1
}

// 004edf10 is the no-route fallback for worker kinds 2/3 on suborder 10.
// The callback keeps remembered harvest coordinates while resetting the
// current work counter, then 004ee200 clips the new tree coordinate.
native_forest_retarget :: proc(unit: ^Unit) -> bool {
	if (unit.kind!=2 && unit.kind!=3) || unit.native_callback_order!=3 || unit.native_callback_suborder!=10 {return false}
	cell:=unit_ground_point(unit^)
	next:=native_find_next_tree(cell.x,cell.y)
	if next<0 {return false}
	unit.gather_index=next
	unit.gathering=true;unit.mining=false
	unit.harvest_ticks=0
	unit.harvest_script.active=false;unit.harvest_clock=0
	point:=native_coordinate_destination(unit^,{next%MAP_W,next/MAP_W},10)
	unit.gather_index=native_cell(point)
	unit.target_x,unit.target_y=f32(point.x),f32(point.y)
	unit.path_wait=0
	native_invalidate_path(unit)
	return true
}

update_harvest_destination :: proc(unit: ^Unit) {
	unit.native_callback_order,unit.native_callback_suborder=3,10
	x,y:=unit.gather_index%MAP_W,unit.gather_index/MAP_W
	// Movement's 004edf70 range callback dispatches order 10 even when
	// the remembered tree has depleted. Eligibility/search belongs to the
	// following work-script checkpoint in 004e90b0.
	unit.target_x,unit.target_y=f32(x),f32(y)
}

// Order 10 -> state 4 (0070bf90); 004e90b0 increments the worker's
// counter to 50 at animation checkpoints. 004e8290 arms axe IDs 28..31;
// opcode 8 plays the armed sound once and clears the sound byte.
update_unit_harvest :: proc(unit: ^Unit, dt: f32) -> bool {
	if !unit.gathering || unit.carried_wood>0 || unit.carried_gold>0 || unit.gather_index<0 {return false}
	x,y:=unit.gather_index%MAP_W,unit.gather_index/MAP_W
	if !unit.harvest_script.active && !native_worker_at_site(unit^,f32(x),f32(y),1,1,false) {return false}
	unit.motion.active=false;unit.motion_clock=0
	if !unit.harvest_script.active {
		native_invalidate_path(unit)
		unit.harvest_script=native_animation_begin(unit.kind,4);unit.harvest_clock=0
		unit.native_callback_order,unit.native_callback_suborder=10,31
		return true
	}
	unit.harvest_clock+=dt
	for unit.harvest_clock>=ANIMATION_TICK-0.00001 {
		unit.harvest_clock=max(0,unit.harvest_clock-ANIMATION_TICK)
		events:=native_animation_tick(&unit.harvest_script,0,false)
		if events.sounds>0 {play_native_sound_id(unit.harvest_sound,unit);unit.harvest_sound=0}
		if events.attacks>0 {unit.invisible_seconds=0}
		native_collision_status_checkpoint(unit,events.checkpoint)
		if unit.native_status_checkpoint_consumed {return true}
		if !events.checkpoint {continue}
		if native_work_checkpoint_retaliation(unit) {return true}
		if !is_tree_tile(x,y) {
			frame:=unit.harvest_script.frame
			cell:=unit_ground_point(unit^)
			next:=native_find_next_tree(cell.x,cell.y)
			if next<0 {native_work_stop_checkpoint(unit)
			} else {
				unit.harvest_script.active=false;unit.harvest_clock=0;unit.harvest_sound=0
				native_set_worker_harvest(unit,next,-1)
				// 004e924d queues the replacement through 0050a630. Its
				// 004ee200 range check can consume order 10 in this same visit.
				unit.order_transition={};unit.native_idle_script={}
				point:=[2]int{unit.gather_index%MAP_W,unit.gather_index/MAP_W}
				if native_worker_at_site(unit^,f32(point.x),f32(point.y),1,1,false) {
					unit.harvest_script=native_animation_begin(unit.kind,4,frame);unit.harvest_clock=0
					unit.native_callback_order,unit.native_callback_suborder=10,31
				} else {
					unit.motion=native_animation_begin(unit.kind,3,frame);unit.motion_clock=0;unit.motion_checkpoint=false
				}
			}
			return true
		}
		if !native_worker_at_site(unit^,f32(x),f32(y),1,1) {
			unit.harvest_script.active=false;unit.harvest_clock=0;unit.harvest_sound=0
			unit.native_callback_order,unit.native_callback_suborder=3,10
			return true
		}
		if unit.harvest_ticks<50 {
			if unit.harvest_ticks==0 {unit.direction=direction_for(f32(x)-unit.x,f32(y)-unit.y)}
			unit.harvest_ticks+=1
			unit.harvest_sound=u8(28+(native_sound_rand15()&3))
			continue
		}
		deplete_native_forest(x,y)
		unit.native_worker_memory=Native_Worker_Memory{kind=1,point={x,y}}
		unit.carried_wood=100;unit.harvest_ticks=51;unit.harvest_sound=0
		unit.harvest_script.active=false;unit.harvest_clock=0;unit.gather_wait=0
		if native_depot_ids[unit.team]!=0 {
			frame:=unit.harvest_script.frame
			native_set_worker_return(unit)
			// The resource callback queues its return order and the dispatcher
			// consumes it in the same visit, preserving the current frame byte.
			unit.order_transition={};unit.native_idle_script={}
			unit.motion=native_animation_begin(unit.kind,3,frame);unit.motion_clock=0;unit.motion_checkpoint=false
		} else {native_work_stop_checkpoint(unit)}
		break
	}
	return true
}
