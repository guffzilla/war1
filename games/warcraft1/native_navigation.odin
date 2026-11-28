package warcraft1

// Direction and simplification tables recovered from 0070914c/00709154
// and 0070fc68. The native planner emits at most twenty directions.
NATIVE_DX := [8]int{0,1,1,1,0,-1,-1,-1}
NATIVE_DY := [8]int{-1,-1,0,1,1,1,0,-1}
NATIVE_SHORTCUT := [64]u8{
	255,255,1,2,253,6,7,255,255,255,255,254,2,253,0,254,
	1,255,255,255,3,4,253,0,2,254,255,255,255,254,4,253,
	253,2,3,255,255,255,5,6,6,253,4,254,255,255,255,254,
	7,0,253,4,5,255,255,255,255,254,0,253,6,254,255,255,
}

Native_Line :: struct {error,major,minor: int,x_major,positive_x,positive_y: bool}
native_line_begin :: proc(start,goal: [2]int) -> Native_Line {
	dx,dy:=abs(goal.x-start.x),abs(goal.y-start.y)
	major,minor:=dx,dy;horizontal:=true
	if dx<dy {major,minor=dy,dx;horizontal=false}
	return {max(1,major/2),major,minor,horizontal,goal.x>=start.x,goal.y>=start.y}
}

// FUN_004ea9c0 / FUN_004ea750: exact integer error/step convention.
native_line_step :: proc(line: ^Native_Line) -> int {
	dx,dy:=0,-1
	line.error-=line.minor
	if line.error<1 {dx=-1;line.error+=line.major}
	if line.x_major {dx,dy=dy,dx}
	if line.positive_x {dx=-dx};if line.positive_y {dy=-dy}
	for direction in 0..<8 {if NATIVE_DX[direction]==dx && NATIVE_DY[direction]==dy {return direction}}
	return 0
}

Native_Path_State :: struct {
	flags: [MAX_MAP_CELLS]u16,
	directions: [MAX_MAP_CELLS][2]u8,
	start,goal,last: [2]int,
	last_direction,distance: int,
	block_mask: u16,
}
native_path_scratch: Native_Path_State

native_inside :: proc(p: [2]int) -> bool {return p.x>=0 && p.y>=0 && p.x<MAP_W && p.y<MAP_H}
native_cell :: proc(p: [2]int) -> int {return p.y*MAP_W+p.x}
native_step_point :: proc(p: [2]int,direction: int) -> [2]int {return {p.x+NATIVE_DX[direction],p.y+NATIVE_DY[direction]}}

// FUN_005085d0: mark the target perimeter. Building targets use their
// full footprint; mines also use their native 3x3 footprint. A coordinate
// destination with no entity pointer uses a three-by-three region.
native_mark_target :: proc(s: ^Native_Path_State,mask: u16,target_building: int,target_mine: int=-1) {
	x,y:=s.goal.x-1,s.goal.y-1;w,h:=3,3
	if target_building>=0 && target_building<len(buildings) {
		b:=buildings[target_building];x,y=int(b.x)-1,int(b.y)-1;w,h=b.footprint+2,building_height(b)+2
	} else if target_mine>=0 && target_mine<len(mines) {
		m:=mines[target_mine];x,y=int(m.x)-1,int(m.y)-1;w,h=5,5
	}
	for yy in max(0,y)..<min(MAP_H,y+h) {for xx in max(0,x)..<min(MAP_W,x+w) {cell:=yy*MAP_W+xx;s.flags[cell]=(s.flags[cell]|0xc000)&mask}}
}

// FUN_00508410: trace the reference line and mark its reachable prefix.
native_trace_line :: proc(s: ^Native_Path_State,mask: u16) -> (bool,int) {
	line:=native_line_begin(s.start,s.goal);point:=s.start
	s.last=s.start;s.last_direction=-1
	s.flags[native_cell(point)]=(s.flags[native_cell(point)]|0x2000)&mask
	reachable,count:=true,0
	for budget in 0..<MAP_W+MAP_H {
		if point==s.goal {return reachable,count}
		direction:=native_line_step(&line)
		if s.last_direction<0 {s.last_direction=direction}
		s.directions[native_cell(point)]={u8(direction),u8(direction)}
		point=native_step_point(point,direction)
		if !native_inside(point) {return false,count}
		cell:=native_cell(point)
		if reachable {
			if s.flags[cell]&s.block_mask==0 {
				s.last=point;s.last_direction=direction;count+=1
				if count>=20 {return true,count}
			} else if point!=s.goal {reachable=false}
		}
		if !reachable {s.flags[cell]=(s.flags[cell]|0x8000)&mask}
	}
	return false,count
}

// FUN_00508bf0: follow an obstacle boundary in either direction.
native_follow_wall :: proc(s: ^Native_Path_State,turn: int) -> (bool,[2]int) {
	point:=s.last;direction:=s.last_direction;end:=s.goal
	step_budget:=max(100,100*MAP_W*MAP_H/(64*64))
 for steps in 1..=step_budget {
		direction=(direction+turn+8)%8;first:=direction
		next: [2]int;cell:=0
		for attempts in 0..<8 {
			next=native_step_point(point,direction)
			if !native_inside(next) {return false,end}
			cell=native_cell(next)
			if s.flags[cell]&s.block_mask==0 {break}
			direction=(direction+turn+8)%8
			if direction==first {return false,end}
		}
		if s.flags[cell]&0x2000!=0 {return false,end}
		s.directions[native_cell(point)][0]=u8(direction)
		if s.flags[cell]&0x8000!=0 {
			if s.flags[cell]&0x4000!=0 {end=next}
			return true,end
		}
		adjacent:=native_step_point(point,(direction+turn+8)%8)
		if native_inside(adjacent) && s.flags[native_cell(adjacent)]&0x8000!=0 {return true,next}
		direction=(direction-turn*3+24)%8;point=next
		if steps==100 {return true,point}
	}
	return false,end
}

// FUN_005086c0: collapse adjacent directions using the native lookup.
native_compact_path :: proc(s: ^Native_Path_State,end: [2]int) -> (int,bool) {
	for passes in 0..<128 {
		point:=s.start;changed:=false;count:=0
		for budget in 0..<MAP_W*MAP_H {
			if point==end {if !changed {return count,true};break}
			if !native_inside(point) {return 0,false}
			d:=int(s.directions[native_cell(point)][0]);if d>=8 {return 0,false}
			previous:=point;point=native_step_point(point,d);count+=1
			if point==end {continue}
			if !native_inside(point) {return 0,false}
			next:=int(s.directions[native_cell(point)][0]);if next>=8 {return 0,false}
			shortcut:=NATIVE_SHORTCUT[d*8+next]
			if shortcut<8 {s.directions[native_cell(previous)][0]=shortcut;point=native_step_point(point,next);changed=true}
		}
	}
	return 0,false
}

native_copy_path :: proc(s: ^Native_Path_State,count: int,end: [2]int,column: int) -> [20]u8 {
	result: [20]u8;for &d in result {d=254}
	point:=s.start
	for i in 0..<min(20,count) {
		if !native_inside(point) || point==end {break}
		d:=s.directions[native_cell(point)][column];if d>=8 {break}
		result[i]=d;point=native_step_point(point,int(d))
	}
	return result
}

// FUN_00508850 route selection, retaining its twenty-step limit and
// counterclockwise/clockwise comparison.
native_plan_path :: proc(start,goal: [2]int,unit_index: int=-1,target_building: int=-1,target_mine: int=-1) -> [20]u8 {
	if !native_unit_grid_initialized {native_unit_grid_rebuild()}
	s:=&native_path_scratch;s.start,s.goal=start,goal
	s.distance=max(abs(start.x-goal.x),abs(start.y-goal.y))
	s.block_mask=native_path_block_mask(unit_index)
	for cell in 0..<MAP_W*MAP_H {
		s.flags[cell]=terrain_flags[cell]
		s.directions[cell]={254,254}
	}
	// The native grid has one occupant pointer per cell. Preserve its event
	// writes so overlapping units do not become a synthetic multi-occupancy.
	for occupied,cell in native_unit_grid_flags[:MAP_W*MAP_H] {
		if !occupied {continue}
		s.flags[cell]|=0x100
		if native_occupancy_owner_kind[cell]!=NATIVE_OCCUPANT_UNIT {continue}
		owner:=native_unit_grid_owner_index(native_unit_grid_owner[cell])
		if owner<0 || unit_index<0 || unit_index>=len(units) {continue}
		mover,occupant:=units[unit_index],units[owner]
		relation_pass:=mover.native_callback_suborder==6 && mover.native_secondary_target_id==0 && int(mover.team)<native_owner_count() && int(occupant.team)<native_owner_count() && native_team_relation(mover.team,occupant.team)!=0
		occupant_pass:=native_path_occupant_passable(occupant)
		if relation_pass || occupant_pass {s.flags[cell]&=~u16(0x100)}
	}
	native_mark_target(s,0xffff,target_building,target_mine)
	straight,count:=native_trace_line(s,0xffff)
	if straight || count>=20 {return native_copy_path(s,count,goal,1)}
	left_count:=32767;left_path: [20]u8;left_valid:=false
	left_ok,left_end:=native_follow_wall(s,-1)
	if left_ok && max(abs(left_end.x-goal.x),abs(left_end.y-goal.y))<=s.distance+8 {
		length,ok:=native_compact_path(s,left_end)
		if ok {left_count=length;left_path=native_copy_path(s,length,left_end,0);left_valid=true;if length<=4 {return left_path}}
	}
	_,count=native_trace_line(s,0xffff)
	right_ok,right_end:=native_follow_wall(s,1)
	if right_ok && max(abs(right_end.x-goal.x),abs(right_end.y-goal.y))<=s.distance+8 {
		length,ok:=native_compact_path(s,right_end)
		if ok && length<left_count {return native_copy_path(s,length,right_end,0)}
	}
	if left_valid {return left_path}
	_,count=native_trace_line(s,0xffff)
	return native_copy_path(s,count,goal,1)
}

Native_Group_Move_Target :: struct {
	unit_index: int,
	point: [2]int,
}

// FUN_004f2ee0 spreads a command over the selected group around its
// floor-divided source centroid while either group axis spans at most four
// tiles. A wider axis sends every unit to the clicked coordinate on that axis.
native_group_coordinate_targets :: proc(indices: []int, target: [2]int) -> [dynamic]Native_Group_Move_Target {
	result := make([dynamic]Native_Group_Move_Target, 0, len(indices), context.temp_allocator)
	if len(indices) == 0 {return result}
	min_x, min_y := 0x7fff, 0x7fff
	max_x, max_y := -1, -1
	sum_x, sum_y, count := 0, 0, 0
	for index in indices {
		if index < 0 || index >= len(units) {continue}
		point:=unit_ground_point(units[index])
		x, y := point.x, point.y
		min_x, min_y = min(min_x, x), min(min_y, y)
		max_x, max_y = max(max_x, x), max(max_y, y)
		sum_x, sum_y = sum_x+x, sum_y+y
		count += 1
	}
	if count == 0 {return result}
	spread_x, spread_y := max_x-min_x <= 4, max_y-min_y <= 4
	center_x, center_y := sum_x/count, sum_y/count
	for index in indices {
		if index < 0 || index >= len(units) {continue}
		point:=unit_ground_point(units[index])
		x, y := point.x, point.y
		if spread_x {x += target.x-center_x} else {x = target.x}
		if spread_y {y += target.y-center_y} else {y = target.y}
		append(&result, Native_Group_Move_Target{
			unit_index=index,
			point=[2]int{clamp(x, 0, MAP_W-1), clamp(y, 0, MAP_H-1)},
		})
	}
	return result
}

native_group_coordinate_target :: proc(targets: []Native_Group_Move_Target, unit_index: int, fallback: [2]int) -> [2]int {
	for target in targets {if target.unit_index == unit_index {return target.point}}
	return fallback
}
