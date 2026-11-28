package warcraft1

// 004e93b0 sets order 12/state 3 and chooses direction via 004ea8c0.
// 004e8ef0's first checkpoint clears occupancy and steps the logical cell;
// its second checkpoint sets containment and transfers to the site anchor.
Native_Worker_Entry :: struct {
	phase,kind,target: int, // phase 1 waiting, 2 vacated; kind 1 build, 2 mine, 3 depot
	origin: [2]f32,
	goal: [2]int,
	script: Native_Motion,
	clock: f32,
}

unit_occupies_ground :: proc(unit: Unit) -> bool {
	return !unit_is_contained(unit) && !unit.native_ground_detached && unit.entry.phase!=2
}

// 0050a600 and 0050a630 reject replacement orders during order 12.
unit_accepts_orders :: proc(unit: Unit) -> bool {
	return native_unit_alive(unit) && unit.entry.phase==0 && !unit_is_contained(unit) && !unit.wall_construction.counter.active
}

// 004edf70 projects each target axis from its native footprint and compares
// both deltas against the order range. Worker entry orders use range one.
native_worker_site_destination :: proc(unit: Unit,x,y: f32,width,height: int) -> [2]int {
	cell:=unit_ground_point(unit)
	anchor:=[2]int{int(x),int(y)}
	projected:=anchor;size:=[2]int{width,height}
	for axis in 0..<2 {
		half:=size[axis]/2
		if cell[axis]>anchor[axis] {
			projected[axis]=anchor[axis]+half
			if cell[axis]>=anchor[axis]+half*2 {projected[axis]=anchor[axis]+size[axis]-1}
		}
	}
	return projected
}

native_worker_at_site :: proc(unit: Unit,x,y: f32,width,height: int,outside: bool=true) -> bool {
	if unit.motion.active && (!unit.motion_checkpoint || abs(unit.x-unit.next_x)+abs(unit.y-unit.next_y)>=0.02) {return false}
	cell:=[2]int{int(unit.x+0.5),int(unit.y+0.5)}
	if abs(unit.x-f32(cell.x))+abs(unit.y-f32(cell.y))>=0.02 {return false}
	anchor:=[2]int{int(x),int(y)}
	projected:=native_worker_site_destination(unit,x,y,width,height)
	return abs(cell.x-projected.x)<=1 && abs(cell.y-projected.y)<=1 &&
		(!outside || cell.x<anchor.x || cell.y<anchor.y || cell.x>=anchor.x+width || cell.y>=anchor.y+height)
}

native_worker_entry_valid :: proc(unit: Unit,sites: []Building,resources: []Mine) -> bool {
	e:=unit.entry
	if e.phase<0 || e.phase>2 || !(e.clock>=0 && e.clock<=ANIMATION_TICK) {return false}
	if e.phase==0 {return !e.script.active}
	if !is_worker(unit) || !native_unit_alive(unit) || unit_is_contained(unit) || e.kind<1 || e.kind>3 || !e.script.active {return false}
	if e.script.pc<0 || e.script.pc>=len(animation_script) || e.script.wait<0 || e.script.wait>255 || e.script.frame<0 || e.script.frame>255 {return false}
	if !native_inside(e.goal) || !(e.origin.x>=0 && e.origin.x<f32(MAP_W) && e.origin.y>=0 && e.origin.y<f32(MAP_H)) {return false}
	if e.kind==2 {
		return unit.mining && unit.mine_index==e.target && e.target>=0 && e.target<len(resources) && unit.carried_gold==0 && unit.carried_wood==0
	}
	if e.target<0 || e.target>=len(sites) {return false}
	b:=sites[e.target]
	// Site life/ownership are checked by the callback, so a save may capture
	// an entry whose site has died since the previous checkpoint.
	if e.kind==1 {return unit.construction_target==e.target}
	return is_resource_depot(b.kind) && (unit.mining || unit.gathering) && (unit.carried_gold>0 || unit.carried_wood>0)
}

native_entry_direction :: proc(start,anchor: [2]int) -> u8 {
	dx,dy:=anchor.x-start.x,anchor.y-start.y
	ix,iy:=2,2
	if dx<0 {ix=0};if dy<0 {iy=0}
	dx,dy=abs(dx),abs(dy)
	if dx<dy {if dx<max(1,dy/2) {ix=1}
	} else {if dy<max(1,dx/2) {iy=1}}
	directions:=[9]u8{7,0,1,6,0,2,5,4,3}
	return directions[iy*3+ix]
}

begin_worker_entry :: proc(unit: ^Unit,kind,target: int,anchor: [2]int) {
	start:=[2]int{int(unit.x+0.5),int(unit.y+0.5)}
	unit.direction=native_entry_direction(start,anchor)
	goal:=native_step_point(start,int(unit.direction))
	if !native_inside(goal) {stop_unit(unit);return}
	unit.entry=Native_Worker_Entry{phase=1,kind=kind,target=target,origin={unit.x,unit.y},goal=goal,script=native_animation_begin(unit.kind,3)}
	unit.native_callback_order,unit.native_callback_suborder=12,31
	unit.motion.active=false;unit.motion_clock=0;native_invalidate_path(unit)
	unit.next_x,unit.next_y=f32(goal.x),f32(goal.y)
	// Entry steps the logical cell without replacing native +0x52/+0x54.
	// Mine containment remembers that projected work coordinate for exit.
}

cancel_worker_entry :: proc(unit: ^Unit) {
	if unit.entry.phase==0 {return}
	unit.entry={}
	// 004e8ef0 -> 0050a5b0 does not relocate or register the vacated worker.
	// Its logical coordinate and detached ownership survive idle entry.
}

update_worker_entry :: proc(unit: ^Unit,dt: f32) -> bool {
	if unit.entry.phase==0 {return false}
	kind,target:=unit.entry.kind,unit.entry.target
	unit.entry.clock+=dt
	for unit.entry.clock>=ANIMATION_TICK-0.00001 {
		unit.entry.clock=max(0,unit.entry.clock-ANIMATION_TICK)
		events:=native_animation_tick(&unit.entry.script,0,unit.carried_gold>0 || unit.carried_wood>0)
		if unit.entry.phase==2 && events.pixels>0 {
			travel:=f32(events.pixels)/16
			unit.x+=clamp(f32(unit.entry.goal.x)-unit.x,-travel,travel)
			unit.y+=clamp(f32(unit.entry.goal.y)-unit.y,-travel,travel)
		}
		native_collision_status_checkpoint(unit,events.checkpoint)
		if unit.native_status_checkpoint_consumed {return true}
		if !events.checkpoint {continue}
		valid:=false
		if kind==2 {valid=target>=0 && target<len(mines) && native_mine_alive(mines[target])
		} else if target>=0 && target<len(buildings) {
			b:=buildings[target]
			valid=b.health>0 && b.team==unit.team && (kind==1 || !b.constructing && is_resource_depot(b.kind))
		}
		if !valid {stop_unit(unit);native_enter_movement_idle(unit);break}
		if unit.entry.phase==1 && !unit.native_ground_detached {
			if unit_occupies_ground(unit^) {navigation_occupancy[unit_ground_cell(unit^)]-=1;native_unit_grid_clear(unit)}
			unit.native_ground_detached=true
			cell:=navigation_cell(unit.next_x,unit.next_y)
			if navigation_reservations[cell]>=0 && &units[navigation_reservations[cell]]==unit {navigation_reservations[cell]=-1}
			unit.ground_cell=native_cell(unit.entry.goal)
			unit.entry.phase=2
			continue
		}
		if kind==1 {
			b:=&buildings[target]
			if !b.constructing && is_resource_depot(b.kind) {
				unit.construction_target=-1
				enter_resource_site(unit,target,true)
				unit.entry={}
				break
			}
			unit.construction_inside=true;unit.selected=false;unit.native_selection_order=0
			unit.construction_waiting=!b.constructing
			for other,other_index in units {
				if native_unit_alive(other) && other.construction_inside && !other.construction_waiting && other.construction_target==target && &units[other_index]!=unit {unit.construction_waiting=true;break}
			}
			unit.resource_script=native_animation_begin(unit.kind,2);unit.resource_script.wait=80;unit.resource_clock=0
			unit.native_callback_order,unit.native_callback_suborder=13,31

			unit.x,unit.y=b.x,b.y;unit.target_x,unit.target_y=b.x,b.y;unit.next_x,unit.next_y=b.x,b.y
			set_unit_ground_from_position(unit)
		} else {enter_resource_site(unit,target,kind==3)}
		unit.entry={}
		break
	}
	return true
}

