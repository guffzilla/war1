package warcraft2

Move_Order :: struct {
	path: []Move_Point,
	next: int,
	active: bool,
 custom_movement: bool,
 movement_class:u8,
 // Coordinate, combat-target and resource-building caches. Noncombat follow
 // and unsupported resource approaches retain their separate representations.
 native_point,native_pending:bool,
 native_order:u8,
 native_target:u32,
 native_goal_x,native_goal_y:i16,
 native_wait,native_failures:u8,
 native_stop:bool,
}
Attack_Order :: struct { target: int, active, approach_planned,ground,demolish,wall: bool, target_x,target_y: i16, tactical:Tactical_Order, origin_x,origin_y,goal_x,goal_y:i16, returning,automatic,resume_pending,point_idle,native_patrol:bool, resume_cooldown:u8, aggressor_id:u32 }
Projectile :: struct { x,y: i16, line: Projectile_Line, visual: Native_Motion, remaining_distance,animation_progress,animation_interval,tail_ticks,curve_frame,native_aux: int, animation_frame,update_class,handler_state,native_flags: u8, native_aux_word: u16, ground: bool, target,attacker,weapon_type: int, aim_x,aim_y: i16, damage: u8, active,class10_rng_pending: bool }
Death_Effect :: struct { motion: Native_Motion, kind: u8, active: bool }
Projectile_Line :: struct { major,minor,accumulator,remaining: int, major_x: bool, sign_x,sign_y: int }
Move_Point :: struct { x, y: i16 }
Path_Node :: struct { index, cost, distance: int }

// Move_Order owns its route allocation. Clear the whole value after freeing
// the path so later commands and shutdown cannot free a stale slice twice.
move_order_clear :: proc(order: ^Move_Order) {
	delete(order.path)
	order^ = {}
}

MOVE_DX := [8]int{1, 0, -1, 0, 1, -1, -1, 1}
MOVE_DY := [8]int{0, 1, 0, -1, 1, 1, -1, -1}
// Extracted from 008c0aec. Projectile updates use these per-class pixel steps;
// the viewer doubles the values to compensate for its slower inspection tick.
PROJECTILE_CLASS_STEP := [32]u8{16,12,12,12,12,12,12,12,12,12,12,12,12,8,8,12,12,16,16,0,0,0,0,0,16,0,0,12,0,0,0,0}
// Extracted from 008c08ec. Native launch distance is at least this value * 32.
PROJECTILE_CLASS_MIN_TRAVEL := [32]u8{0,0,0,0,0,0,0,2,0,0,0,0,0,3,3,0,0,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0}
// 004aedf0 caps long-range launch distance over flagged water tiles for the
// active human player. Player-slot status is approximated by the caller.
projectile_minimum_travel_pixels :: proc(weapon_type: int, sqm_flags: u16, player_controlled: bool) -> int {
	if weapon_type < 0 || weapon_type >= len(PROJECTILE_CLASS_MIN_TRAVEL) { return 0 }
	minimum := int(PROJECTILE_CLASS_MIN_TRAVEL[weapon_type]) * 32
	if minimum > 64 && player_controlled && (sqm_flags & 0x000c) != 0 { minimum = 64 }
	return minimum
}
projectile_goal_sqm_flags :: proc(world: ^Pud, goal_x, goal_y: int) -> u16 {
	if goal_x < 0 || goal_y < 0 || goal_x >= world.width || goal_y >= world.height || len(world.terrain_flags) != world.width*world.height { return 0 }
	return world.terrain_flags[goal_y*world.width+goal_x]
}
// Extracted from 008c0acc; indexes 008c08b0's projectile update dispatch.
PROJECTILE_CLASS_UPDATE_CLASS := [32]u8{1,7,7,8,9,10,11,1,1,1,1,5,12,2,1,1,1,1,1,5,5,5,5,5,2,5,5,1,13,0,0,0}
PROJECTILE_UPDATE_SCRIPT_STATE := [14]u8{0,1,1,1,1,1,2,1,1,1,1,1,1,1} // 008c5e68
PROJECTILE_TERMINAL_SCRIPT_STATE :: 2 // DAT_008c5e6e; terminal updater transitions
PROJECTILE_POOL_LEGACY_CAPACITY :: 200 // Arena save versions 1–4.
PROJECTILE_POOL_CAPACITY :: 400 // 004d1380 -> 004c4960(1), in all match modes.
PROJECTILE_GROUP_NAME := [29]string{"lightng","hammer","fireball","fireball","ltfire","blizzard","rot","hbattle","exorcism","heal","dkatak","rune","phoon","stone","bolt","arrow","axe","torpedo","torpedo","ltfire","hvfire","cathit","sparkle","boom","cannon","canfire","canboom","fire","blackx"} // 008c3978
PROJECTILE_UPDATE_CLASS2_FRAMES := [5]u8{0,5,10,5,0} // 0083833c
PROJECTILE_UPDATE_CLASS9_X := [51]int{1,4,7,10,13,16,19,22,25,28,30,31,32,32,32,31,30,28,25,22,19,16,13,10,7,4,1,-2,-5,-8,-11,-14,-17,-20,-23,-25,-27,-28,-28,-28,-27,-26,-24,-22,-19,-16,-13,-10,-7,-4,-1} // 008c0930
PROJECTILE_UPDATE_CLASS9_Y := [51]int{-34,-34,-34,-33,-32,-31,-30,-28,-26,-23,-20,-17,-14,-11,-8,-5,-2,1,4,6,8,9,10,11,12,12,12,12,11,11,10,8,7,5,2,-1,-4,-7,-10,-13,-16,-19,-22,-25,-27,-29,-31,-32,-33,-34,-34} // 008c0a00
// Recovered from 008c090c (area damage) and 008c0b0c (armor handling).
PROJECTILE_CLASS_DAMAGE_MODE := [32]u8{0,0,0,0,0,0,0,1,0,0,0,0,0,1,1,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0}
PROJECTILE_CLASS_ARMOR_MODE := [32]u8{255,1,1,255,1,1,1,0,255,255,255,255,1,0,0,255,255,255,255,255,255,255,255,255,0,255,255,255,255,255,255,0}

path_heuristic :: proc(x, y, goal_x, goal_y: int) -> int {
	dx, dy := abs(goal_x-x), abs(goal_y-y)
	return 14*min(dx,dy) + 10*(max(dx,dy)-min(dx,dy))
}

path_heap_push :: proc(heap: ^[dynamic]Path_Node, node: Path_Node) {
	append(heap, node)
	i := len(heap^)-1
	for i > 0 {
		parent := (i-1)/2
		if heap^[parent].cost <= heap^[i].cost { break }
		heap^[parent], heap^[i] = heap^[i], heap^[parent]
		i = parent
	}
}

path_heap_pop :: proc(heap: ^[dynamic]Path_Node) -> Path_Node {
	result := heap^[0]
	last := pop(heap)
	if len(heap^) == 0 { return result }
	heap^[0] = last
	i := 0
	for {
		left, right := i*2+1, i*2+2
		best := i
		if left < len(heap^) && heap^[left].cost < heap^[best].cost { best = left }
		if right < len(heap^) && heap^[right].cost < heap^[best].cost { best = right }
		if best == i { break }
		heap^[best], heap^[i] = heap^[i], heap^[best]
		i = best
	}
	return result
}

unit_movement_mask :: proc(assets: ^Unit_Assets, unit: Placed_Unit,override_class:int=-1) -> u16 {
	if int(unit.kind) >= len(assets.rules) { return 0 }
	class := assets.rules[unit.kind].movement_class
 if override_class>=0 {class=override_class}
	if class < 0 || class >= len(assets.movement_masks) { return 0 }
	return assets.movement_masks[class]
}

motion_tile_anchor :: proc(motion: Native_Motion, unit: Placed_Unit, assets: ^Unit_Assets) -> (int, int) {
	if motion.ground_step {return int(motion.ground_x),int(motion.ground_y)}
	if motion.tanker_active {return int(motion.tanker_x),int(motion.tanker_y)}
	if motion.mine_entry_stage==2 {return int(unit.x),int(unit.y)}
	w, h := unit_footprint(assets, unit.kind)
	return (int(motion.x)-w*16)/32, (int(motion.y)-h*16)/32
}

// Tests a candidate anchor against SQM movement flags and other units' current
// footprints. Motion positions are pixel-space centers, as in native sprites.
move_point_clear :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, moving, x, y: int,movement_class:int=-1) -> bool {
	if moving < 0 || moving >= len(world.units) { return false }
	unit := world.units[moving]
	w, h := unit_footprint(assets, unit.kind)
	if x < 0 || y < 0 || x+w > world.width || y+h > world.height { return false }
	mask := unit_movement_mask(assets, unit,movement_class)
	if len(world.terrain_flags) == world.width*world.height && mask != 0 {
		for fy in 0..<h { for fx in 0..<w {
			if world.terrain_flags[(y+fy)*world.width+x+fx]&mask != 0 { return false }
		} }
	}
	for other, index in world.units {
		if index == moving { continue }
		if index < len(alive) && !alive[index] || index<len(motions) && motions[index].mine_entry_stage==2 { continue }
		ow, oh := unit_footprint(assets, other.kind)
		ox, oy := int(other.x), int(other.y)
		if index < len(motions) { ox, oy = motion_tile_anchor(motions[index], other, assets) }
		if x < ox+ow && x+w > ox && y < oy+oh && y+h > oy { return false }
	}
	return true
}

// Builds a shortest-distance 8-neighbor route using native per-class SQM masks,
// static footprints, and current unit positions. Diagonals cost sqrt(2),
// represented by 14/10 integer weights; the native waypoint planner is richer.
find_move_route :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, moving: int, goal_x, goal_y: int, avoid_x:int = -1, avoid_y:int = -1, avoid_w:int = 0, avoid_h:int = 0,movement_class:int=-1) -> ([]Move_Point, bool) {
	w,h := world.width,world.height
	if moving<0 || moving>=len(world.units) || goal_x<0 || goal_y<0 || goal_x>=w || goal_y>=h { return nil,false }
	unit:=world.units[moving]
	unit_w,unit_h:=unit_footprint(assets,unit.kind)
	start_x,start_y:=int(unit.x),int(unit.y)
	if moving<len(motions) { start_x,start_y=motion_tile_anchor(motions[moving],unit,assets) }
	if start_x<0 || start_y<0 || start_x+unit_w>w || start_y+unit_h>h || goal_x+unit_w>w || goal_y+unit_h>h { return nil,false }
	count:=w*h
	blocked:=make([]bool,count);defer delete(blocked)
	// SQM stores the native per-cell movement flags. 004b4dd0 checks the
	// unit's movement-class mask against every cell under its footprint.
	terrain_mask := unit_movement_mask(assets, unit,movement_class)
	if len(world.terrain_flags)==count && terrain_mask!=0 {
		for y in 0..<h { for x in 0..<w {
			for fy in 0..<unit_h { for fx in 0..<unit_w {
				tx,ty:=x+fx,y+fy
				if tx>=w || ty>=h || world.terrain_flags[ty*w+tx]&terrain_mask!=0 {blocked[y*w+x]=true}
			} }
		} }
	}
	// Inflate every other footprint by the moving unit's dimensions. The
	// candidate coordinates represent this unit's top-left map tile.
	for other,index in world.units {
		if index==moving { continue }
		if index<len(alive) && !alive[index] || index<len(motions) && motions[index].mine_entry_stage==2 { continue }
		ow,oh:=unit_footprint(assets,other.kind)
		ox,oy:=int(other.x),int(other.y)
		if index<len(motions) {ox,oy=motion_tile_anchor(motions[index],other,assets)}
		left:=max(0,ox-unit_w+1);right:=min(w-1,ox+ow-1)
		top:=max(0,oy-unit_h+1);bottom:=min(h-1,oy+oh-1)
		for y in top..=bottom { for x in left..=right { blocked[y*w+x]=true } }
	}
	// Build routes know the future footprint before the entity is created. Block
	// every worker anchor whose footprint would overlap that reserved site.
	if avoid_w>0 && avoid_h>0 {
		left:=max(0,avoid_x-unit_w+1);right:=min(w-1,avoid_x+avoid_w-1)
		top:=max(0,avoid_y-unit_h+1);bottom:=min(h-1,avoid_y+avoid_h-1)
		for y in top..=bottom {for x in left..=right {blocked[y*w+x]=true}}
	}
	if blocked[goal_y*w+goal_x] { return nil,false }
	parents:=make([]i32,count);defer delete(parents)
	for i in 0..<count { parents[i]=-2 }
	infinity:=int(0x7fffffff)
	costs:=make([]int,count);defer delete(costs)
	for i in 0..<count { costs[i]=infinity }
	settled:=make([]bool,count);defer delete(settled)
	heap:=[dynamic]Path_Node{}
	defer delete(heap)
	start:=start_y*w+start_x;goal:=goal_y*w+goal_x
	parents[start]=-1;costs[start]=0
	path_heap_push(&heap,Path_Node{start,path_heuristic(start_x,start_y,goal_x,goal_y),0})
	for len(heap)>0 {
		current_node:=path_heap_pop(&heap)
		current:=current_node.index
		if current_node.distance!=costs[current] {continue}
		if current==goal {break}
		settled[current]=true
		cx,cy:=current%w,current/w
		for dir in 0..<8 {
			nx,ny:=cx+MOVE_DX[dir],cy+MOVE_DY[dir]
			if nx<0 || ny<0 || nx>=w || ny>=h { continue }
			next:=ny*w+nx
			if blocked[next] || settled[next] { continue }
			// Do not squeeze diagonally between two blocked footprints.
			if dir>=4 && (blocked[cy*w+nx] || blocked[ny*w+cx]) { continue }
			step_cost:=10
			if dir>=4 {step_cost=14}
			new_cost:=costs[current]+step_cost
			if new_cost>=costs[next] {continue}
			parents[next]=i32(current);costs[next]=new_cost
			path_heap_push(&heap,Path_Node{next,new_cost+path_heuristic(nx,ny,goal_x,goal_y),new_cost})
		}
	}
	if costs[goal]==infinity { return nil,false }
	length:=0
	for at:=goal;at!=start;at=int(parents[at]) { length+=1 }
	path:=make([]Move_Point,length)
	at:=goal
	for i:=length-1;i>=0;i-=1 {
		path[i]=Move_Point{x=i16(at%w),y=i16(at/w)}
		at=int(parents[at])
	}
	return path,true
}

// Rebuild the remaining route if another unit occupies the next waypoint.
// Keep the old route if no detour exists so the order can retry on a later tick.
reroute_move_order :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, moving: int, order: ^Move_Order) {
	if !order.active || order.next >= len(order.path) { return }
	goal := order.path[len(order.path)-1]
	path, reachable := find_move_route(world, assets, motions, alive, moving, int(goal.x), int(goal.y),-1,-1,0,0,int(order.movement_class) if order.custom_movement else -1)
	if !reachable { return }
	delete(order.path)
	order.path = path
	order.next = 0
	if len(path) == 0 { order.active = false }
}

move_order_target :: proc(order: Move_Order, unit: Placed_Unit, assets: ^Unit_Assets) -> (i16,i16) {
	point:=order.path[order.next]
	w,h:=unit_footprint(assets,unit.kind)
	return i16(int(point.x)*32+w*16),i16(int(point.y)*32+h*16)
}

// Chooses the nearest of the eight script facings from a pixel-space vector.
// The octant boundaries use tan(22.5 degrees), scaled by 1000.
motion_facing_toward :: proc(dx, dy: int) -> u8 {
	ax, ay := abs(dx), abs(dy)
	if ax*1000 < ay*414 {
		return 0 if dy < 0 else 4
	}
	if ay*1000 < ax*414 {
		return 6 if dx < 0 else 2
	}
	if dx < 0 { return 7 if dy < 0 else 5 }
	return 1 if dy < 0 else 3
}

unit_tile_gap :: proc(assets: ^Unit_Assets, a: Placed_Unit, am: Native_Motion, b: Placed_Unit, bm: Native_Motion) -> (int,int) {
	aw,ah:=unit_footprint(assets,a.kind);bw,bh:=unit_footprint(assets,b.kind)
	ax,ay:=motion_tile_anchor(am,a,assets);bx,by:=motion_tile_anchor(bm,b,assets)
	dx:=max(0,max(bx-(ax+aw),ax-(bx+bw)))
	dy:=max(0,max(by-(ay+ah),ay-(by+bh)))
	return dx,dy
}
unit_tiles_adjacent :: proc(assets: ^Unit_Assets, a: Placed_Unit, am: Native_Motion, b: Placed_Unit, bm: Native_Motion) -> bool {
	dx,dy:=unit_tile_gap(assets,a,am,b,bm)
	return dx==0 && dy==0
}
unit_attack_range_tiles :: proc(assets: ^Unit_Assets,kind: u8) -> int {
	if int(kind)>=len(assets.rules) {return 0}
	// Unit-data sight range at 00917e40 is the native Chebyshev attack-order
	// limit checked by 004d9420. The unit's weapon class alone does not define it.
	return max(0,assets.rules[kind].sight_range)
}
unit_in_weapon_range :: proc(assets: ^Unit_Assets, a: Placed_Unit, am: Native_Motion, b: Placed_Unit, bm: Native_Motion) -> bool {
	dx,dy:=unit_tile_gap(assets,a,am,b,bm)
	range:=unit_attack_range_tiles(assets,a.kind)
	return range>0 && max(dx,dy)<range
}

unit_player_attack_range :: proc(world:^Pud,assets:^Unit_Assets,unit:Placed_Unit) -> int {
 if int(unit.kind)>=len(assets.rules) {return 0}
 return native_target_weapon_range(assets.rules[unit.kind],unit.owner<16 && world.player_upgrade_levels[unit.owner][8]!=0)
}
unit_in_player_weapon_range :: proc(world:^Pud,assets:^Unit_Assets,a:Placed_Unit,am:Native_Motion,b:Placed_Unit,bm:Native_Motion) -> bool {
 dx,dy:=unit_tile_gap(assets,a,am,b,bm);range:=unit_player_attack_range(world,assets,a)
 return range>0 && max(dx,dy)<range
}

// Port of the vector setup/step pair at 004ce760/004ce500. Native projectile
// updates consume one pixel step at a time from this fixed-point line.
projectile_line_init :: proc(x0,y0,x1,y1: int) -> Projectile_Line {
	dx,dy:=x1-x0,y1-y0
	ax,ay:=abs(dx),abs(dy)
	major:=max(ax,ay)
	minor:=min(ax,ay)
	accumulator:=major>>1
	if accumulator==0 {accumulator=1}
	return Projectile_Line{major=major,minor=minor,accumulator=accumulator,remaining=major,major_x=ax>=ay,sign_x=1 if dx>=0 else -1,sign_y=1 if dy>=0 else -1}
}
projectile_vector_step :: proc(line: ^Projectile_Line) -> (int,int) {
	dx,dy:=0,0
	if line.major_x {dx=line.sign_x} else {dy=line.sign_y}
	line.accumulator-=line.minor
	if line.accumulator<1 {
		line.accumulator+=line.major
		if line.major_x {dy=line.sign_y} else {dx=line.sign_x}
	}
	return dx,dy
}
projectile_line_step :: proc(line: ^Projectile_Line) -> (int,int) {
	if line.remaining<=0 {return 0,0}
	dx,dy:=projectile_vector_step(line)
	line.remaining-=1
	return dx,dy
}

// Port of the movement and animation-RNG portion of 004ae620, used by weapon
// classes whose 008c0acc update class is 2 (13 and 24 in the installed table).
projectile_update_class2_step :: proc(shot: ^Projectile, speed: int, rng_state: ^u32) -> bool {
	dx,dy:=projectile_vector_step(&shot.line)
	shot.x+=i16(dx*speed);shot.y+=i16(dy*speed)
	shot.remaining_distance-=speed
	_=native_random(rng_state)
	shot.animation_progress=int(i16(i16(shot.animation_progress)+i16(speed)))
	accumulated:=0
	for i in 0..<5 {
		accumulated+=shot.animation_interval
		if shot.animation_progress<accumulated {
			shot.animation_frame=PROJECTILE_UPDATE_CLASS2_FRAMES[i]
			_=native_random(rng_state)
			break
		}
	}
	impacted:=shot.remaining_distance<0
	if impacted {shot.update_class=6}
	return impacted
}

// Port of the movement/tail-phase control in 004ae7c0, used by weapon classes
// 1 and 2. Each eighth tail update requests the native splash-effect path.
projectile_update_class7_step :: proc(shot: ^Projectile, speed: int, rng_state: ^u32) -> (bool,bool) {
	_=native_random(rng_state)
	step_speed:=max(1,speed/2)
	if shot.remaining_distance>49 {step_speed=speed}
	dx,dy:=projectile_vector_step(&shot.line)
	shot.x+=i16(dx*step_speed);shot.y+=i16(dy*step_speed)
	shot.remaining_distance-=step_speed
	if shot.remaining_distance<50 {
		limit:=25
		if shot.damage==40 {limit=40}
		if limit<shot.tail_ticks {shot.update_class=6;return true,false}
		shot.tail_ticks+=1
		return false,(shot.tail_ticks&7)==0
	}
	return false,false
}

// Port of the common straight-flight updater 004ae5b0. It consumes one game
// RNG value every update, including the update that transitions to impact.
projectile_update_class1_step :: proc(shot: ^Projectile, speed: int, rng_state: ^u32) -> bool {
	dx,dy:=projectile_vector_step(&shot.line)
	shot.x+=i16(dx*speed);shot.y+=i16(dy*speed)
	shot.remaining_distance-=speed
	impacted:=shot.remaining_distance<0
	_=native_random(rng_state)
	if impacted {shot.update_class=6}
	return impacted
}

// Port of updater 8 (004aea40), used by weapon class 3. It has a short
// terminal-effect phase after its moving portion reaches zero travel.
projectile_update_class8_step :: proc(shot: ^Projectile, speed: int, rng_state: ^u32) -> bool {
	_=native_random(rng_state)
	if shot.tail_ticks==0 {
		dx,dy:=projectile_vector_step(&shot.line)
		shot.x+=i16(dx*speed);shot.y+=i16(dy*speed)
		shot.remaining_distance-=speed
		if shot.remaining_distance<1 {shot.tail_ticks=1}
		return false
	}
	shot.update_class=6
	return true
}

// Port of updater 9 (004ae8e0), used by weapon class 4. This projectile
// follows a fixed arc around its owner and occasionally refreshes its aim.
projectile_update_class9_step :: proc(shot: ^Projectile, owner_x,owner_y: int, owner_flags: u8) -> (bool,bool) {
	if owner_flags&7!=0 {shot.update_class=6;return true,false}
	shot.remaining_distance=int(i16(i16(shot.remaining_distance)-1))
	if shot.remaining_distance==0 {shot.update_class=6;return true,false}
	shot.curve_frame=int(i16(i16(shot.curve_frame)+1))
	if shot.curve_frame==51 {shot.curve_frame=0}
	frame:=shot.curve_frame
	shot.x=i16(owner_x+PROJECTILE_UPDATE_CLASS9_X[frame])
	shot.y=i16(owner_y+PROJECTILE_UPDATE_CLASS9_Y[frame])
	pulse:=((shot.remaining_distance&15)==1)
	return false,pulse
}

// Port of updater 10 (004ae990), weapon class 5. The caller handles the
// impact splash/optional child before advancing RNG, matching native order.
projectile_update_class10_step :: proc(shot: ^Projectile, speed: int) -> bool {
	dx,dy:=projectile_vector_step(&shot.line)
	shot.x+=i16(dx*speed);shot.y+=i16(dy*speed)
	shot.remaining_distance-=speed
	if shot.remaining_distance<0 {shot.update_class=6;return true}
	return false
}

projectile_update_class10_child :: proc(parent: Projectile, child: ^Projectile, rng_state: ^u32) {
	x:=int(parent.aim_x)-110+int(native_random(rng_state)%3)*11-11
	y:=int(parent.aim_y)-170+int(native_random(rng_state)%3)*11-11
	travel:=max(abs(int(parent.aim_x)-x),abs(int(parent.aim_y)-y))
	child^=Projectile{x=i16(x),y=i16(y),line=projectile_line_init(x,y,int(parent.aim_x),int(parent.aim_y)),remaining_distance=travel,animation_interval=(travel+4)/5,tail_ticks=parent.tail_ticks,handler_state=2,native_flags=0x20,target=parent.target,attacker=parent.attacker,weapon_type=5,aim_x=parent.aim_x,aim_y=parent.aim_y,damage=10,active=true}
}

// Port of updater 11 (004aeb30), weapon class 6: a stationary timed area
// effect that splashes on every live timer update before it disappears.
projectile_update_class11_step :: proc(shot: ^Projectile) -> (bool,bool) {
	if shot.tail_ticks==0 {shot.update_class=6;return true,false}
	shot.tail_ticks-=1
	return false,true
}

// Port of updater 12 (004aeb70), weapon class 12. Odd timer values splash
// before moving; reaching the current aim point consumes two RNG draws.
projectile_update_class12_step :: proc(shot: ^Projectile, rng_state: ^u32) -> (bool,bool) {
	pulse:=(shot.tail_ticks&1)!=0
	shot.tail_ticks=int(i16(i16(shot.tail_ticks)-1))
	if shot.tail_ticks==0 {shot.update_class=6;return true,pulse}
	dx,dy:=projectile_vector_step(&shot.line)
	shot.x+=i16(dx);shot.y+=i16(dy)
	if shot.x==shot.aim_x && shot.y==shot.aim_y {
		shot.aim_x=i16(int(shot.x)-64+int(native_random(rng_state)&127))
		shot.aim_y=i16(int(shot.y)-64+int(native_random(rng_state)&127))
		shot.line=projectile_line_init(int(shot.x),int(shot.y),int(shot.aim_x),int(shot.aim_y))
	}
	return false,pulse
}

// Updater 5 (004aec30) switches to a terminal visual state without moving.
projectile_update_class5_step :: proc(shot: ^Projectile) {
	shot.native_flags|=0x20
	shot.handler_state=1
	shot.native_aux=0
	shot.native_aux_word=0
}

// Updater 13 (004aec50) ensures state 2 without moving the projectile.
projectile_update_class13_step :: proc(shot: ^Projectile) {
	if shot.handler_state&2==0 {
		shot.native_flags|=0x20
		shot.handler_state=2
	}
}

// Updater 0 (004ae560) clears state bit 1 and restores its table state.
projectile_update_class0_step :: proc(shot: ^Projectile) {
	shot.handler_state&=0xfd
	shot.update_class=0
}

plan_attack_approach :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, moving,target: int,native_order:u8=9) -> (Move_Order,bool) {
	if moving<0 || target<0 || moving>=len(world.units) || target>=len(world.units) { return {},false }
    if native_ground_pursuit_supported(world,assets,motions,moving,target) {return native_ground_pursuit_route(world,assets,motions,alive,moving,target,native_order)}
	attacker,victim:=world.units[moving],world.units[target]
	aw,ah:=unit_footprint(assets,attacker.kind);tw,th:=unit_footprint(assets,victim.kind)
	tx,ty:=motion_tile_anchor(motions[target],victim,assets)
 range:=unit_player_attack_range(world,assets,attacker)
 if assets.rules[attacker.kind].weapon_type==0x1d {range=1}
 return plan_attack_region_approach(world,assets,motions,alive,moving,tx,ty,tw,th,range)
}

plan_attack_region_approach :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,moving,tx,ty,tw,th,attack_range:int) -> (Move_Order,bool) {
 aw,ah:=unit_footprint(assets,world.units[moving].kind)
 range:=attack_range
 best:Move_Order
	best_cost:=int(0x7fffffff)
	found:=false
	// Search every legal anchor from which this unit can attack. Ranged
	// attackers need not reach an adjacent tile when terrain blocks the edge.
	for y in ty-ah-range+1..=ty+th+range-1 { for x in tx-aw-range+1..=tx+tw+range-1 {
		if x<0 || y<0 || x+aw>world.width || y+ah>world.height { continue }
		if x<tx+tw && x+aw>tx && y<ty+th && y+ah>ty { continue }
		dx:=max(0,max(tx-(x+aw),x-(tx+tw)))
		dy:=max(0,max(ty-(y+ah),y-(ty+th)))
		if max(dx,dy)>=range {continue}
		path,reachable:=find_move_route(world,assets,motions,alive,moving,x,y)
		if !reachable { continue }
		cost:=len(path)
		if cost<best_cost { if found { delete(best.path) };best=Move_Order{path=path,active=len(path)>0};best_cost=cost;found=true }
		else { delete(path) }
	} }
	return best,found
}

native_build_goal_snap :: proc(worker_x,worker_y,target_x,target_y,w,h:int) -> (int,int) {
	goal_x,goal_y:=target_x,target_y
	if goal_x<worker_x {
		if worker_x<goal_x+w-1 { goal_x+=(w>>1) }
		else { goal_x+=w-1 }
	}
	if goal_y<worker_y {
		if goal_y+h-1<=worker_y { goal_y+=h-1 }
		else { goal_y+=(h>>1) }
	}
	return goal_x,goal_y
}

// The native coastal path uses connected-region IDs; ordinary and oil-patch
// sites use the coordinate adjustments below before pathing begins.
native_build_goal_adjust :: proc(world: ^Pud, assets: ^Unit_Assets, worker: Placed_Unit, worker_motion: Native_Motion, building_kind: u8, target_x,target_y: int) -> (int,int) {
	if int(building_kind)>=len(assets.rules) { return target_x,target_y }
	flags:=assets.rules[building_kind].flags
	if flags&0x10000 != 0 {
		if len(world.region_ids)!=world.width*world.height { return target_x,target_y }
		worker_x,worker_y:=motion_tile_anchor(worker_motion,worker,assets)
		if worker_x<0 || worker_y<0 || worker_x>=world.width || worker_y>=world.height { return target_x,target_y }
		worker_region:=world.region_ids[worker_y*world.width+worker_x]
		if target_x>=0 && target_y>=0 && target_x<world.width && target_y<world.height && world.region_ids[target_y*world.width+target_x]==worker_region { return target_x,target_y }
		w,h:=unit_footprint(assets,building_kind)
		corner_x:=[4]int{target_x+w-1,target_x+w-1,target_x,target_x}
		corner_y:=[4]int{target_y+h-1,target_y,target_y+h-1,target_y}
		for i in 0..<4 {
			x,y:=corner_x[i],corner_y[i]
			if x>=0 && y>=0 && x<world.width && y<world.height && world.region_ids[y*world.width+x]==worker_region { return x,y }
		}
		return target_x,target_y
	}
	if flags&0x800 != 0 { return target_x+1,target_y+1 }
	worker_x,worker_y:=motion_tile_anchor(worker_motion,worker,assets)
	w,h:=unit_footprint(assets,building_kind)
	return native_build_goal_snap(worker_x,worker_y,target_x,target_y,w,h)
}

Native_Exit_Predicate :: enum { UNIT_EXIT, TRANSPORT_DEPARTURE, TRANSPORT_COAST }

native_builder_reposition_candidate_clear :: proc(world: ^Pud, assets: ^Unit_Assets, movement_class,x,y,moving: int, motions: []Native_Motion,alive: []bool, required_region:int=-1,predicate:Native_Exit_Predicate=.UNIT_EXIT) -> bool {
	if x<0 || y<0 || x>=world.width || y>=world.height || len(world.terrain_flags)!=world.width*world.height {return false}
	if movement_class<0 || movement_class>=len(assets.movement_flags) || movement_class>=len(assets.movement_masks) {return false}
	flags:=assets.movement_flags[movement_class]
	sqm:=world.terrain_flags[y*world.width+x]
	if required_region>=0 && (len(world.region_ids)!=world.width*world.height || world.region_ids[y*world.width+x]!=u16(required_region)) {return false}
	// 004d93e0 shares the spiral but checks even anchors and class-2 mask
 // only; unlike 004ee080 it does not require SQM water flag 0x40.
 // 004b4880 instead selects shore cells without imposing either unit flag.
 switch predicate {
 case .UNIT_EXIT:
  if flags&2!=0 && ((x|y)&1)!=0 {return false}
  if flags&8!=0 && sqm&0x40==0 {return false}
 case .TRANSPORT_DEPARTURE:
  if ((x|y)&1)!=0 {return false}
 case .TRANSPORT_COAST:
  if sqm&2==0 {return false}
 }
	mask:=assets.movement_masks[movement_class]
	if sqm&mask!=0 {return false}
	// 004b4a00 adds a live-unit occupancy bit to the native SQM grid: 0x100
	// normally, 0x200 for movement classes carrying native flag 0x04. PUD
	// terrain is static here, so mirror those bits against active footprints.
	if moving>=0 {
		for unit,index in world.units {
			if index==moving || index<len(alive) && !alive[index] {continue}
			occupancy_bit:=u16(0x100)
			base:=unit_base_kind(unit.kind)
			if int(base)<len(assets.rules) {
				other_class:=assets.rules[base].movement_class
				if other_class>=0 && other_class<len(assets.movement_flags) && assets.movement_flags[other_class]&4!=0 {occupancy_bit=0x200}
			}
			if mask&occupancy_bit==0 {continue}
			ow,oh:=unit_footprint(assets,unit.kind)
			ux,uy:=int(unit.x),int(unit.y)
			if index<len(motions) {ux,uy=motion_tile_anchor(motions[index],unit,assets)}
			if x>=ux && x<ux+ow && y>=uy && y<uy+oh {return false}
		}
	}
	return true
}

native_builder_reposition_edge :: proc(world: ^Pud, assets: ^Unit_Assets, movement_class,direction,count,moving: int, motions: []Native_Motion,alive: []bool, x,y: ^int, required_region:int=-1,predicate:Native_Exit_Predicate=.UNIT_EXIT) -> bool {
	dx:=[4]int{1,0,-1,0}
	dy:=[4]int{0,1,0,-1}
	for _ in 0..<max(0,count-1) {
		x^+=dx[direction&3]
		y^+=dy[direction&3]
		if native_builder_reposition_candidate_clear(world,assets,movement_class,x^,y^,moving,motions,alive,required_region,predicate) {return true}
	}
	return false
}

// Port of 004e2e40/004e2dc0 as called by 004ee9f0. It searches an expanding
// cardinal spiral around the worker, with its first edge oriented away from
// the completed building. The native callback checks movement-class terrain
// rules and dynamic SQM occupancy. 004ee9f0 clears the region restriction;
// transport unloading (004ee820) keeps the carrier anchor region and uses
// a 1x1 origin rectangle with limit 6, independently of sprite footprint.
native_builder_reposition_tile :: proc(world: ^Pud, assets: ^Unit_Assets, movement_class,sx,sy,target_x,target_y,building_w,building_h,moving: int, motions: []Native_Motion,alive: []bool, limit:int=12,required_region:int=-1,predicate:Native_Exit_Predicate=.UNIT_EXIT) -> (int,int,bool) {
	if world.width<=0 || world.height<=0 || len(world.terrain_flags)!=world.width*world.height || movement_class<0 || movement_class>=len(assets.movement_flags) || movement_class>=len(assets.movement_masks) {return sx,sy,false}
	dx:=[4]int{1,0,-1,0}
	dy:=[4]int{0,1,0,-1}
	direction,rotation,offset_x:=0,0,-1
	if sx<target_x {
		if sx+building_w<=target_x {direction=1;rotation=1;offset_x=building_w}
		else {direction=0;rotation=1}
	} else {direction=1;rotation=-1}
	x,y:=sx+offset_x,sy-1
	if sy<target_y && sy+building_h<=target_y {
		y=sy+building_h
		if direction==1 {direction=3}
		rotation=-rotation
	}
	first_size,second_size:=building_w,building_h
	if direction&1!=0 {first_size,second_size=building_h,building_w}
	current_size:=first_size
	for current_size<limit {
		current_size=first_size+2
		second_size+=2
		if native_builder_reposition_edge(world,assets,movement_class,direction,current_size,moving,motions,alive,&x,&y,required_region,predicate) {return x,y,true}
		next_direction:=(direction+rotation)&3
		if native_builder_reposition_edge(world,assets,movement_class,next_direction,second_size,moving,motions,alive,&x,&y,required_region,predicate) {return x,y,true}
		next_direction=(rotation+(next_direction&3))&3
		if native_builder_reposition_edge(world,assets,movement_class,next_direction,current_size,moving,motions,alive,&x,&y,required_region,predicate) {return x,y,true}
		next_direction=(rotation+(next_direction&3))&3
		if native_builder_reposition_edge(world,assets,movement_class,next_direction,second_size+1,moving,motions,alive,&x,&y,required_region,predicate) {return x,y,true}
		next_direction=(rotation+(next_direction&3))&3
		x-=dx[next_direction]
		y-=dy[next_direction]
		direction=next_direction
		first_size=current_size
	}
	return sx,sy,false
}

// 004ce700/004ce630 selects the builder's final facing toward its linked
// structure. The native octant boundary uses half the dominant-axis delta.
native_facing_to_tile :: proc(x,y,target_x,target_y: int) -> u8 {
	dx,dy:=target_x-x,target_y-y
	ax,ay:=abs(dx),abs(dy)
	xdir,ydir:=2,2
	if dx<0 {xdir=0}
	if dy<0 {ydir=0}
	if ax<ay {
		half:=max(1,ay>>1)
		if ax<half {xdir=1}
	} else {
		half:=max(1,ax>>1)
		if ay<half {ydir=1}
	}
	table:=[9]u8{7,0,1,6,0,2,5,4,3}
	return table[ydir*3+xdir]
}

native_builder_reposition :: proc(world: ^Pud, assets: ^Unit_Assets, worker: Placed_Unit, worker_motion: ^Native_Motion, building: Placed_Unit, moving: int, motions: []Native_Motion,alive: []bool) -> bool {
	if int(worker.kind)>=len(assets.rules) || int(building.kind)>=len(assets.rules) {return false}
	movement_class:=assets.rules[unit_base_kind(worker.kind)].movement_class
	sx,sy:=motion_tile_anchor(worker_motion^,worker,assets)
	building_w,building_h:=unit_footprint(assets,building.kind)
	x,y,found:=native_builder_reposition_tile(world,assets,movement_class,sx,sy,int(building.x),int(building.y),building_w,building_h,moving,motions,alive)
	if !found {return false}
	worker_w,worker_h:=unit_footprint(assets,worker.kind)
	worker_motion.x=i16(x*32+worker_w*16)
	worker_motion.y=i16(y*32+worker_h*16)
	goal_x,goal_y:=int(building.x),int(building.y)
	if assets.rules[building.kind].flags&0x20!=0 {goal_x+=1;goal_y+=1}
	worker_motion.direction=native_facing_to_tile(x,y,goal_x,goal_y)
	return true
}

// Finds a reachable worker anchor touching any side of the requested building
// footprint. The native order snaps its goal near the site before pathing.
plan_build_approach :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, moving: int, building_kind: u8, target_x,target_y: int) -> (Move_Order,bool) {
	if moving<0 || moving>=len(world.units) || int(building_kind)>=len(assets.rules) {return {},false}
	worker:=world.units[moving]
	ww,wh:=unit_footprint(assets,worker.kind)
	bw,bh:=unit_footprint(assets,building_kind)
	worker_motion:=Native_Motion{}
	if moving<len(motions) {worker_motion=motions[moving]}
	goal_x,goal_y:=native_build_goal_adjust(world,assets,worker,worker_motion,building_kind,target_x,target_y)
	best:Move_Order
	best_cost:=int(0x7fffffff)
	best_goal_distance:=int(0x7fffffff)
	found:=false
	for y in target_y-wh..=target_y+bh {for x in target_x-ww..=target_x+bw {
		if x<0 || y<0 || x+ww>world.width || y+wh>world.height {continue}
		if x<target_x+bw && x+ww>target_x && y<target_y+bh && y+wh>target_y {continue}
		dx:=max(0,max(target_x-(x+ww),x-(target_x+bw)))
		dy:=max(0,max(target_y-(y+wh),y-(target_y+bh)))
		if dx!=0 || dy!=0 {continue}
		path,reachable:=find_move_route(world,assets,motions,alive,moving,x,y,target_x,target_y,bw,bh)
		if !reachable {continue}
		cost:=len(path)
		goal_distance:=max(abs(goal_x-x),abs(goal_y-y))
		if cost<best_cost || cost==best_cost && goal_distance<best_goal_distance {if found {delete(best.path)};best=Move_Order{path=path,active=len(path)>0};best_cost=cost;best_goal_distance=goal_distance;found=true}
		else {delete(path)}
	} }
	return best,found
}

// Uses the native walk animation's own pixel displacements to follow route
// waypoints. Terrain and live-occupancy checks happen in the route layer.
tick_move_order :: proc(script: []u8, motion: ^Native_Motion, unit: Placed_Unit, assets: ^Unit_Assets, order: ^Move_Order) {
	if !order.active || order.next>=len(order.path) { return }
	target_x,target_y:=move_order_target(order^,unit,assets)
	dx, dy := int(target_x-motion.x), int(target_y-motion.y)
	// Pixel proximity alone can finish an east/south waypoint while the
	// footprint is still on the preceding logical tile. Construction then
	// replans the same route forever. Require the requested tile as well.
	ax,ay:=motion_tile_anchor(motion^,unit,assets)
	point:=order.path[order.next]
	if ax==int(point.x) && ay==int(point.y) && abs(dx) <= 8 && abs(dy) <= 8 {
		order.next+=1
		if order.next>=len(order.path) {
            if order.native_point {
                delete(order.path);order.path=nil;order.next=0
            } else {move_order_clear(order)}
			_ = native_motion_start(script,motion,unit.kind,2)
			return
		}
		target_x,target_y=move_order_target(order^,unit,assets)
		dx,dy=int(target_x-motion.x),int(target_y-motion.y)
	}
	// Once one axis has reached the waypoint's logical tile, a tiny pixel
	// correction on that axis must not pull it back out while the other axis
	// crosses its boundary. Otherwise diagonal script steps can oscillate
	// forever between, e.g., (146,686) and (142,690) around (144,688).
	ax,ay=motion_tile_anchor(motion^,unit,assets)
	point=order.path[order.next]
	if ax==int(point.x) && ay!=int(point.y) && abs(dx)<=8 {dx=0}
	if ay==int(point.y) && ax!=int(point.x) && abs(dy)<=8 {dy=0}
	facing := motion_facing_toward(dx, dy)
	if motion.state != 3 || motion.direction != facing {
		motion.direction = facing
		_ = native_motion_start(script, motion, unit.kind, 3)
	}
}
