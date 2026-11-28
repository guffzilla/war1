package warcraft1

Native_Click_Target_Kind :: enum {None, Unit, Building, Mine}
Native_Click_Target :: struct {
	kind: Native_Click_Target_Kind,
	index: int,
}
Native_Selection_Ref :: struct {
	kind: Native_Click_Target_Kind,
	index: int,
}
Native_Box_Selection :: struct {
	entities: [12]Native_Selection_Ref,
	count: int,
}

// 0050a6a0 reads these inclusive x/y extents from the executable's table at
// 007085b8 (four bytes per entity kind). The coordinates use 1/16 tile units.
NATIVE_CLICK_EXTENT_X :: [51]u8{
	15, 15, 15, 15, 21, 21, 19, 19, 15, 15, 15, 15, 15, 15, 15, 15, 15,
	15, 15, 19, 15, 19, 19, 21, 19, 15, 15, 15, 22, 15, 15, 17, 31, 31,
	47, 47, 47, 47, 31, 31, 47, 47, 47, 47, 47, 47, 31, 31, 75, 75, 47,
}
NATIVE_CLICK_EXTENT_Y :: [51]u8{
	15, 15, 15, 15, 21, 21, 19, 19, 15, 15, 15, 15, 15, 15, 15, 15, 15,
	15, 15, 19, 15, 19, 19, 21, 19, 15, 15, 15, 22, 15, 15, 17, 31, 31,
	47, 47, 47, 47, 31, 31, 47, 47, 47, 47, 47, 31, 31, 31, 75, 75, 47,
}

// 005095a0 takes the first free entry of the original shared 200-slot pool.
// Stored values are slot+1; zero denotes an older save without slot metadata.
// Array indices remain stable for command/target references.
native_entity_slots_used :: proc() -> [200]bool {
	used: [200]bool
	unassigned:=0
	for unit in units {
		if !native_unit_alive(unit) && unit.death_phase>=3 && !unit.native_release_pending && !unit.native_ai_reserved {continue}
		if unit.native_slot>0 && unit.native_slot<=200 {used[int(unit.native_slot)-1]=true} else {unassigned+=1}
	}
	for building in buildings {
		if building.health<=0 && building.death.phase>=2 && !building.death.release_pending && !building.native_ai_reserved {continue}
		if building.native_slot>0 && building.native_slot<=200 {used[int(building.native_slot)-1]=true} else {unassigned+=1}
	}
	for mine in mines {
		if !native_mine_alive(mine) && mine.death.phase>=2 && !mine.death.release_pending {continue}
		if mine.native_slot>0 && mine.native_slot<=200 {used[int(mine.native_slot)-1]=true} else {unassigned+=1}
	}
	for occupied,index in used {
		if unassigned==0 {break}
		if !occupied {used[index]=true;unassigned-=1}
	}
	return used
}

native_allocate_entity_slot :: proc() -> u16 {
	used:=native_entity_slots_used()
	for occupied,index in used {if !occupied {return u16(index+1)}}
	return 0
}

native_unit_slot_order :: proc() -> []int {
	order:=make([]int,len(units),context.temp_allocator)
	for _,index in units {order[index]=index}
	for i in 1..<len(order) {
		value:=order[i];j:=i
		for j>0 && units[order[j-1]].native_slot>units[value].native_slot {order[j]=order[j-1];j-=1}
		order[j]=value
	}
	return order
}

// The native selection array contains pointers from the shared entity pool,
// so unit, structure, and mine entries keep one common order.
native_selected_entity_order :: proc() -> [dynamic]Native_Selection_Ref {
	order:=make([dynamic]Native_Selection_Ref,0,12,context.temp_allocator)
	for selection_rank in 1..=12 {
		for unit,index in units {if unit.selected && unit.native_selection_order==u8(selection_rank) {append(&order,Native_Selection_Ref{.Unit,index})}}
		for building,index in buildings {if building.selected && building.native_selection_order==u8(selection_rank) {append(&order,Native_Selection_Ref{.Building,index})}}
		for mine,index in mines {if mine.selected && mine.native_selection_order==u8(selection_rank) {append(&order,Native_Selection_Ref{.Mine,index})}}
	}
	// Old saves and entities selected before selection-order persistence used
	// zero ranks; the shared original pool supplies their stable fallback order.
	for slot in 1..=200 {
		if len(order)>=12 {break}
		for unit,index in units {if unit.selected && unit.native_selection_order==0 && unit.native_slot==u16(slot) {append(&order,Native_Selection_Ref{.Unit,index});break}}
		if len(order)>=12 {break}
		for building,index in buildings {if building.selected && building.native_selection_order==0 && building.native_slot==u16(slot) {append(&order,Native_Selection_Ref{.Building,index});break}}
		if len(order)>=12 {break}
		for mine,index in mines {if mine.selected && mine.native_selection_order==0 && mine.native_slot==u16(slot) {append(&order,Native_Selection_Ref{.Mine,index});break}}
	}
	return order
}

native_selected_unit_order :: proc() -> [dynamic]int {
	order:=make([dynamic]int,0,12,context.temp_allocator)
	for entity in native_selected_entity_order() {if entity.kind==.Unit {append(&order,entity.index)}}
	return order
}

native_selection_assign_order :: proc(entities: []Native_Selection_Ref) {
	for &unit in units {unit.native_selection_order=0}
	for &building in buildings {building.native_selection_order=0}
	for &mine in mines {mine.native_selection_order=0}
	rank:u8=1
	for entity in entities {
		if rank>12 {break}
		switch entity.kind {
		case .Unit:
			if entity.index>=0 && entity.index<len(units) && units[entity.index].selected {units[entity.index].native_selection_order=rank;rank+=1}
		case .Building:
			if entity.index>=0 && entity.index<len(buildings) && buildings[entity.index].selected {buildings[entity.index].native_selection_order=rank;rank+=1}
		case .Mine:
			if entity.index>=0 && entity.index<len(mines) && mines[entity.index].selected {mines[entity.index].native_selection_order=rank;rank+=1}
		case .None:
		}
	}
}

// FUN_0050a6a0 scans the shared native entity table in slot order and returns
// the first active object whose original kind-sized box contains the cursor.
native_click_hit_test :: proc(wx, wy: f32) -> Native_Click_Target {
	click_x, click_y := int(wx*16), int(wy*16)
	extent_x, extent_y := NATIVE_CLICK_EXTENT_X, NATIVE_CLICK_EXTENT_Y
	for slot in 0..<200 {
		native_slot := slot+1
		for unit, index in units {
			if int(unit.native_slot) != native_slot || unit.native_ai_reserved || unit.death_hidden {continue}
			// FUN_0050a6a0 rejects native +0x10 bits 0..2. Unit death phases
			// 1..3 carry those nonselectable states; phase 0 with zero HP can
			// still be hit during the native callback gap before death begins.
			if unit.death_phase>0 {continue}
			if unit_is_contained(unit) || unit.kind < 0 || unit.kind >= len(NATIVE_CLICK_EXTENT_X) {continue}
			x, y := int(unit.x*16), int(unit.y*16)
			if click_x >= x && click_y >= y && click_x-x <= int(extent_x[unit.kind]) && click_y-y <= int(extent_y[unit.kind]) {
				return {kind=.Unit, index=index}
			}
		}
		for building, index in buildings {
			if int(building.native_slot) != native_slot || building.native_ai_reserved {continue}
			// Structure death sets a rejected native status before its first
			// death animation checkpoint and keeps it through slot release.
			if building.death.phase>0 {continue}
			if building.kind < 0 || building.kind >= len(NATIVE_CLICK_EXTENT_X) {continue}
			x, y := int(building.x*16), int(building.y*16)
			if click_x >= x && click_y >= y && click_x-x <= int(extent_x[building.kind]) && click_y-y <= int(extent_y[building.kind]) {
				return {kind=.Building, index=index}
			}
		}
		for mine, index in mines {
			if int(mine.native_slot) != native_slot || !native_mine_alive(mine) {continue}
			kind := 50
			x, y := int(mine.x*16), int(mine.y*16)
			if click_x >= x && click_y >= y && click_x-x <= int(extent_x[kind]) && click_y-y <= int(extent_y[kind]) {
				return {kind=.Mine, index=index}
			}
		}
	}
	return {kind=.None, index=-1}
}

// FUN_004ecd60 falls back to the map occupancy pointer when its sprite hit
// test produced no entity. The first worker callback only accepts kind 50
// (gold mine), and only uses this cell lookup for a human-controlled worker.
// Mine occupancy lasts through the native death script's occupancy-clear
// checkpoint, so this intentionally uses native_mine_occupies rather than
// native_mine_alive.
native_ground_mine_at :: proc(x, y: int) -> int {
	if x<0 || y<0 || x>=MAP_W || y>=MAP_H {return -1}
	if !native_unit_grid_initialized {native_unit_grid_rebuild()}
	cell:=y*MAP_W+x
	if native_occupancy_owner_kind[cell]!=NATIVE_OCCUPANT_MINE {return -1}
	for mine,index in mines {if mine.native_slot==native_unit_grid_owner[cell] && native_mine_occupies(mine) {return index}}
	return -1
}

// FUN_0050b3b0 intersects native per-kind boxes with the drag rectangle and
// keeps at most twelve candidates nearest the mouse-down point. Ties keep the
// earlier native entity slot because replacement requires a strictly smaller
// squared distance.
native_box_select_units :: proc(left, top, right, bottom, anchor_x, anchor_y: int, additive: bool) -> Native_Box_Selection {
	result: Native_Box_Selection
	distances: [12]int
	order:=native_unit_slot_order()
	extent_x,extent_y:=NATIVE_CLICK_EXTENT_X,NATIVE_CLICK_EXTENT_Y
	selection_capacity:=12
	preserved_count:=0
	if additive {
		selected_order:=native_selected_entity_order()
		if len(selected_order)==0 {return result}
		for entity in selected_order {
			if result.count<12 {result.entities[result.count]=entity;distances[result.count]=0;result.count+=1}
		}
		preserved_count=result.count
	}
	for index in order {
		u:=units[index]
		if u.native_slot==0 || !friendly(u.team) || !native_unit_alive(u) || unit_is_contained(u) || u.native_ai_reserved || u.death_hidden || u.kind<0 || u.kind>31 {continue}
			if additive && u.selected {continue}
		x,y:=int(u.x*16),int(u.y*16)
		width,height:=int(extent_x[u.kind]),int(extent_y[u.kind])
		if x>right || x+width<left || y>bottom || y+height<top {continue}
		dx,dy:=anchor_x-(width>>1)-x,anchor_y-(height>>1)-y
		distance:=dx*dx+dy*dy
		if result.count<selection_capacity {
			result.entities[result.count]=Native_Selection_Ref{.Unit,index};distances[result.count]=distance;result.count+=1
			continue
		}
		if result.count==preserved_count {continue}
		farthest:=preserved_count
		for candidate in preserved_count+1..<result.count {if distances[candidate]<=distances[farthest] {farthest=candidate}}
		if distance<distances[farthest] {result.entities[farthest]=Native_Selection_Ref{.Unit,index};distances[farthest]=distance}
	}
	return result
}

// FUN_0050b6f0 + FUN_0050b3b0 selects visible units of the hovered unit's
// kind, capped at twelve nearest the target center. Shift preserves the
// current selection before adding same-kind units. Coordinates use the
// native 1/16-tile selection space used by click and drag picking.
native_double_click_select_units :: proc(target_index: int, additive: bool) -> Native_Box_Selection {
	result: Native_Box_Selection
	if target_index < 0 || target_index >= len(units) {return result}
	target:=units[target_index]
	if target.kind < 0 || target.kind > 31 || target.native_slot==0 || !friendly(target.team) || !native_unit_alive(target) || unit_is_contained(target) || target.native_ai_reserved || target.death_hidden {return result}

	distances: [12]int
	selection_capacity:=12
	preserved_count:=0
	if additive {
		selected_order:=native_selected_entity_order()
		if len(selected_order)==0 {return result}
		for entity in selected_order {
			if result.count<12 {result.entities[result.count]=entity;distances[result.count]=0;result.count+=1}
		}
		preserved_count=result.count
	}

	selection_scale:=16.0/f32(TILE)
	left,top:=int(camera_x*selection_scale),int(camera_y*selection_scale)
	right:=int((camera_x+f32(WORLD_W))*selection_scale)
	bottom:=int((camera_y+f32(WINDOW_H-HUD_H))*selection_scale)
	extent_x,extent_y:=NATIVE_CLICK_EXTENT_X,NATIVE_CLICK_EXTENT_Y
	target_x,target_y:=int(target.x*16),int(target.y*16)
	target_x+=int(extent_x[target.kind])>>1
	target_y+=int(extent_y[target.kind])>>1
	for index in native_unit_slot_order() {
		unit:=units[index]
		if unit.native_slot==0 || unit.kind!=target.kind || !friendly(unit.team) || !native_unit_alive(unit) || unit_is_contained(unit) || unit.native_ai_reserved || unit.death_hidden {continue}
		if additive && unit.selected {continue}
		x,y:=int(unit.x*16),int(unit.y*16)
		width,height:=int(extent_x[unit.kind]),int(extent_y[unit.kind])
		if x>right || x+width<left || y>bottom || y+height<top {continue}
		dx,dy:=target_x-(x+(width>>1)),target_y-(y+(height>>1))
		distance:=dx*dx+dy*dy
		if result.count<selection_capacity {
			result.entities[result.count]=Native_Selection_Ref{.Unit,index};distances[result.count]=distance;result.count+=1
			continue
		}
		if result.count==preserved_count {continue}
		farthest:=preserved_count
		for candidate in preserved_count+1..<result.count {if distances[candidate]<=distances[farthest] {farthest=candidate}}
		if distance<distances[farthest] {result.entities[farthest]=Native_Selection_Ref{.Unit,index};distances[farthest]=distance}
	}
	return result
}

// Older saves did not retain original slot reuse. This restores a usable
// pool in allocation-ID order, followed by mines; historical order is lost.
native_migrate_entity_slots :: proc() {
	for &unit in units {unit.native_slot=0}
	for &building in buildings {building.native_slot=0}
	for &mine in mines {mine.native_slot=0}
	next:u16=1;last:u32=0
	for {
		best:u32=0xffffffff;unit_index,building_index:=-1,-1
		for unit,index in units {if (native_unit_alive(unit) || unit.death_phase<3) && unit.entity_id>last && unit.entity_id<best {best=unit.entity_id;unit_index=index;building_index=-1}}
		for building,index in buildings {if (building.health>0 || building.death.phase<2) && building.entity_id>last && building.entity_id<best {best=building.entity_id;building_index=index;unit_index=-1}}
		if unit_index<0 && building_index<0 || next>200 {break}
		if unit_index>=0 {units[unit_index].native_slot=next} else {buildings[building_index].native_slot=next}
		next+=1;last=best
	}
	for &mine in mines {if next<=200 && (native_mine_alive(mine) || mine.death.phase<2 || mine.death.release_pending) {mine.native_slot=next;next+=1}}
}
