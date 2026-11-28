package warcraft2

Ai_Condition_Context :: struct {
	player: u8,
	global_0091b60c: u16, // Native shipyard count for the current AI player.
	global_0091b54c: u16, // Native keep count for the current AI player.
	global_0091b56c: u16, // Native castle count for the current AI player.
	global_0091b66c: [8]u16, // AI callbacks index slots 0-7 of the native 16-slot count array.
	global_0091b9ec, global_0091ba0c, global_0091ba2c: u16,
	global_00919578_player_row: [8]u8,
}

Ai_Profile_State :: struct { bytes: [48]u8 }
Ai_Profile_Runtime :: struct {
	states: [8]Ai_Profile_State,
	active: [8]bool,
}

Ai_Spatial_Profile :: struct {
	territory_flags: [112]u8,
	kind_priorities: [112]u16,
	divisor: u16,
}

// Mirrors the scenario setup conversion in 004d6590 after the OWNR section
// has been loaded by 004d1b60. Owner statuses 6 and 7 become neutral and
// computer-controlled respectively; slot 15 is forced neutral by the loader.
native_ai_scenario_player_statuses :: proc(owner_types: [16]u8) -> [16]u8 {
	statuses := owner_types
	statuses[15] = 2
	for &status in statuses {
		if status == 6 { status = 2 }
		else if status == 7 { status = 1 }
	}
	return statuses
}

Ai_Offline_Scenario_Player_Setup :: struct {
	statuses: [16]u8,
	human_slot: u8,
}

Ai_Relationship_State :: struct {
	rows: [16][16]u8,
	shared_vision: [16]u8,
	changed_players: u8,
	local_player: u8,
	render_colors: [16]u8,
}

// The three arrays are per-player counters at 0091b9ec, 0091ba0c, and
// 0091ba2c. Their exact script-facing meanings are still being traced.
Ai_Condition_Unit_Counters :: struct { b9ec, ba0c, ba2c: u16 }
Ai_Condition_Unit_Entry :: struct { kind, owner: u8, value: u16, type_flags: u32 }
Ai_Native_Unit_Kind_Counts :: struct {
	peons, shipyards, keeps, castles: [16]u16,
}
Ai_Native_Unit_Kind_Count_Case :: struct {
	kind, owner: u8,
	native_active, expected_counted: bool,
	initial, expected_after_add, expected_after_remove: Ai_Native_Unit_Kind_Counts,
}

// The pointer table at 008c0b80 maps four unit-kind groups to per-player
// counters: peons at 0091b66c, shipyards at 0091b60c, keeps at 0091b54c,
// and castles at 0091b56c. Native add/remove callbacks adjust a selected
// value only while the unit's active bit (+0x1e bit 7) is set.
native_ai_unit_kind_count_delta :: proc(counts: ^Ai_Native_Unit_Kind_Counts, kind, owner: u8, native_active: bool, delta: i16) -> bool {
	if !native_active || owner >= 16 { return false }
	switch kind {
	case 2, 3, 16, 17:
		counts.peons[owner] = u16(i32(counts.peons[owner])+i32(delta))
	case 72, 73:
		counts.shipyards[owner] = u16(i32(counts.shipyards[owner])+i32(delta))
	case 88, 89:
		counts.keeps[owner] = u16(i32(counts.keeps[owner])+i32(delta))
	case 90, 91:
		counts.castles[owner] = u16(i32(counts.castles[owner])+i32(delta))
	case:
		return false
	}
	return true
}

native_ai_unit_kind_counts_for_world :: proc(world: ^Pud) -> Ai_Native_Unit_Kind_Counts {
	counts: Ai_Native_Unit_Kind_Counts
	for unit in world.units { _ = native_ai_unit_kind_count_delta(&counts,unit.kind,unit.owner,true,1) }
	return counts
}

native_ai_unit_kind_count_apply_unit :: proc(world: ^Pud, unit: Placed_Unit, delta: i16) -> bool {
	return native_ai_unit_kind_count_delta(&world.ai_unit_kind_counts,unit.kind,unit.owner,true,delta)
}

// Assembles the per-player values consumed by the native AI condition
// dispatcher from the viewer's live counter state and relationship row.
native_ai_condition_context_for_world :: proc(world: ^Pud, player: u8, relationship_row: [8]u8) -> Ai_Condition_Context {
	ctx := Ai_Condition_Context{player=player,global_00919578_player_row=relationship_row}
	if player >= 16 { return ctx }
	counts := world.ai_unit_kind_counts
	ctx.global_0091b60c = counts.shipyards[player]
	ctx.global_0091b54c = counts.keeps[player]
	ctx.global_0091b56c = counts.castles[player]
	condition_counts := world.ai_condition_counters[player]
	ctx.global_0091b9ec = condition_counts.b9ec
	ctx.global_0091ba0c = condition_counts.ba0c
	ctx.global_0091ba2c = condition_counts.ba2c
	for slot in 0..<8 { ctx.global_0091b66c[slot] = counts.peons[slot] }
	return ctx
}

// Mirrors the category selection in 004b5220. `tracked` is false for a unit
// whose native entity has bit 2 at +0x5f set.
native_ai_condition_counter_delta :: proc(counters: ^Ai_Condition_Unit_Counters, type_flags: u32, tracked: bool, delta: i16) -> bool {
	if !tracked || type_flags&0x1f == 0 || type_flags&0x80000 == 0 { return false }
	if type_flags&0x10a == 0 {
		counters.b9ec = u16(i32(counters.b9ec)+i32(delta))
		return true
	}
	if type_flags&0x8 != 0 {
		counters.ba0c = u16(i32(counters.ba0c)+i32(delta))
		return true
	}
	if type_flags&0x2 != 0 {
		counters.ba2c = u16(i32(counters.ba2c)+i32(delta))
		return true
	}
	return false
}

native_ai_condition_unit_tracked :: proc(unit: Placed_Unit, type_flags: u32) -> bool {
	has_native_value := u8(unit.value&0xff) != 0
	return !has_native_value || unit.kind == 0x5c || unit.kind == 0x5d || type_flags&0x800 != 0
}

// Builds the three scenario-start counters from PUD placements. The UNIT
// loader creates each placement, then removes non-resource units whose value
// has a nonzero low byte from these counters and marks them untracked.
native_ai_initial_condition_counters :: proc(units: []Ai_Condition_Unit_Entry) -> [16]Ai_Condition_Unit_Counters {
	result: [16]Ai_Condition_Unit_Counters
	for unit in units {
		if unit.owner >= 16 { continue }
		tracked := native_ai_condition_unit_tracked(Placed_Unit{kind=unit.kind,value=unit.value},unit.type_flags)
		_ = native_ai_condition_counter_delta(&result[unit.owner],unit.type_flags,true,1)
		if !tracked { _ = native_ai_condition_counter_delta(&result[unit.owner],unit.type_flags,true,-1) }
	}
	return result
}

native_ai_condition_counters_for_world :: proc(world: ^Pud, assets: ^Unit_Assets) -> [16]Ai_Condition_Unit_Counters {
	result: [16]Ai_Condition_Unit_Counters
	for unit in world.units {
		if unit.owner >= 16 || int(unit.kind) >= len(assets.rules) { continue }
		flags:=assets.rules[unit.kind].flags
		tracked:=native_ai_condition_unit_tracked(unit,flags)
		_ = native_ai_condition_counter_delta(&result[unit.owner],flags,true,1)
		if !tracked { _ = native_ai_condition_counter_delta(&result[unit.owner],flags,true,-1) }
	}
	return result
}

native_ai_condition_counter_apply_unit :: proc(world: ^Pud, assets: ^Unit_Assets, unit: Placed_Unit, delta: i16) -> bool {
	if unit.owner >= 16 || int(unit.kind) >= len(assets.rules) { return false }
	return native_ai_condition_counter_delta(&world.ai_condition_counters[unit.owner],assets.rules[unit.kind].flags,native_ai_condition_unit_tracked(unit,assets.rules[unit.kind].flags),delta)
}

// Mirrors the offline, non-network matrix initialization in 004d6a60. A
// nonzero entry in 00919578 means the two slots are related/allied.
native_ai_offline_relationship_rows :: proc(statuses: [16]u8) -> [16][8]u8 {
	rows: [16][8]u8
	for player in 0..<16 {
		for other in 0..<8 {
			related:u8=1
			if player != 15 && player != other {
				left:=statuses[player]
				right:=statuses[other]
				if left!=6 && right!=6 && !(left==0 && right==7) && !(right==0 && left==7) {
					if left!=1 || right!=1 { related=0 }
				}
			}
			rows[player][other]=related
		}
	}
	return rows
}

// Mirrors the SIDE-based relationship branch used when native network-mode
// setup is active. Slot 15 is reserved and remains at the matrix default.
native_ai_side_relationship_rows :: proc(sides: [16]u8) -> [16][8]u8 {
	rows: [16][8]u8
	for player in 0..<16 {
		for other in 0..<8 {
			related:u8=1
			if player!=15 && player!=other && sides[player]!=sides[other] {related=0}
			rows[player][other]=related
		}
	}
	return rows
}

// Mirrors the two live relationship commands, 004d66b0 and 004d6740. The
// legacy command stores one bit per target; the extended command stores two.
native_ai_diplomacy_set_simple :: proc(state: ^Ai_Relationship_State, player: u8, packed: u8, control_changed: bool) -> bool {
	if player >= 16 { return false }
	for other in 0..<8 { state.rows[player][other] = (packed >> u32(other)) & 1 }
	native_ai_diplomacy_refresh_colors(state)
	native_ai_diplomacy_mark_changed(state,player,control_changed)
	return true
}

native_ai_diplomacy_set_extended :: proc(state: ^Ai_Relationship_State, player: u8, packed: u16, shared_vision: u8, control_changed: bool) -> bool {
	if player >= 16 { return false }
	for other in 0..<8 { state.rows[player][other] = u8((packed >> u32(other*2)) & 3) }
	state.shared_vision[player] = shared_vision
	native_ai_diplomacy_refresh_colors(state)
	native_ai_diplomacy_mark_changed(state,player,control_changed)
	return true
}

// Mirrors 004f0d10's derived per-slot render cache refresh.
native_ai_diplomacy_refresh_colors :: proc(state: ^Ai_Relationship_State) {
	if state.local_player >= 16 { return }
	for other in 0..<16 {
		if other == int(state.local_player) { state.render_colors[other] = 0xfa }
		else if state.rows[state.local_player][other] != 0 { state.render_colors[other] = 0xfb }
		else { state.render_colors[other] = 0xf9 }
	}
}

native_ai_diplomacy_mark_changed :: proc(state: ^Ai_Relationship_State, player: u8, control_changed: bool) {
	mask := u8(1 << (player & 0x1f))
	if control_changed { state.changed_players |= mask }
	else { state.changed_players &= ~mask }
}

// Mirrors the deterministic 004d6d30 path when no human slot has been
// explicitly chosen: the first open-human slot is local, owner type 4 is AI,
// and remaining open slots are closed by 004d61b0.
native_ai_offline_scenario_player_setup :: proc(initial_statuses: [16]u8) -> Ai_Offline_Scenario_Player_Setup {
	result := Ai_Offline_Scenario_Player_Setup{statuses=initial_statuses, human_slot=8}
	for slot in 0..<8 {
		if result.statuses[slot] == 5 {
			result.human_slot = u8(slot)
			break
		}
	}
	result.statuses[result.human_slot] = 0
	for slot in 0..<8 {
		if result.statuses[slot] == 4 { result.statuses[slot] = 1 }
	}
	for slot in 0..<8 {
		if result.statuses[slot] == 4 || result.statuses[slot] == 5 { result.statuses[slot] = 3 }
	}
	return result
}

Ai_Unit_Dispatch_Request :: struct { strategy_lane, unit_limit, repetitions: u8 }
Ai_Unit_Dispatch_Requests :: struct { entries: [3]Ai_Unit_Dispatch_Request, count: u8 }

// Mirrors 004cc3b0, which chooses an inactive player's positive priority.
// The native comparison treats each new score as unsigned but the current
// score as signed; preserve that detail for values above 0x7fff.
native_ai_select_opponent :: proc(active: [8]u8, priorities: [8]u16) -> int {
	selected_score: u16 = 0
	selected_player: u16 = 0
	for player in 0..<8 {
		if active[player] != 0 { continue }
		current_signed := int(selected_score)
		if selected_score >= 0x8000 { current_signed -= 0x10000 }
		if int(priorities[player]) > current_signed {
			selected_score = priorities[player]
			selected_player = u16(player)
		}
	}
	if selected_score == 0 || selected_score >= 0x8000 { return -1 }
	return int(selected_player)
}

Ai_Target_Candidate :: struct { kind: u8, flags: u32, x, y, span_x, span_y: i16, region: u16 }
Ai_Target_Choice :: struct { found: bool, x, y: i16 }
Ai_Dispatch_Result :: struct { opponent: int, target: Ai_Target_Choice, processed: int }
Ai_Spatial_Unit :: struct { present: bool, owner, status, kind: u8, value: u16 }
Ai_Lane0_Unit :: struct { kind, status: u8, flags: u32, x, y, span_x, span_y: i16, region: u16 }
Ai_Territory_Sector :: struct { owner, contested: u8 }
Ai_Unit_Order_State :: struct { type_flags: u32, unit_status: u8, x, y, goal_x, goal_y: i16, pending_region: u16, order_status, order_flags: u8 }

ai_i16_from_bits :: proc(value: u16) -> i16 {
	if value >= 0x8000 { return i16(int(value)-0x10000) }
	return i16(value)
}

ai_spatial_unit_score :: proc(unit: Ai_Spatial_Unit, kind_flags: u32, territory_flags: u8, kind_priority, divisor: u16, territory_bit: u8) -> i16 {
	if unit.owner >= 16 || unit.status&0x7 != 0 { return 0 }
	if kind_flags&0x100 != 0 { return -2 }
	if kind_flags&0x1000 != 0 { return -1 }
	if kind_flags&0x400 != 0 { return -5 }
	if kind_flags&0x200 != 0 { return -2 }
	if kind_flags&0x1f == 0 { return -1 }
	if territory_flags&territory_bit == 0 || kind_priority == 0 { return 0 }
	denominator := divisor
	if denominator == 0 { denominator = 1 }
	product := u32(unit.value)*u32(kind_priority)
	signed_product := i64(product)
	if product >= 0x80000000 { signed_product -= 4294967296 }
	quotient := signed_product/i64(denominator)
	return ai_i16_from_bits(u16(quotient))
}

// Mirrors 004cc1d0 over one 8x8 map sector. The two signed scores per owner
// correspond to the native territory bits 1 and 2.
native_ai_spatial_scores :: proc(cells: [64]Ai_Spatial_Unit, type_flags: [112]u32, territory_flags: [112]u8, priorities: [112]u16, divisor: u16) -> [16][2]i16 {
	output: [16][2]i16
	for unit in cells {
		if !unit.present || unit.owner == 15 || unit.owner >= 16 || unit.kind >= 112 { continue }
		kind := int(unit.kind)
		owner := int(unit.owner)
		for lane in 0..<2 {
			territory_bit := u8(1)<<u8(lane)
				delta := ai_spatial_unit_score(unit,type_flags[kind],territory_flags[kind],priorities[kind],divisor,territory_bit)
			output[owner][lane] = ai_i16_from_bits(u16(output[owner][lane])+u16(delta))
		}
	}
	return output
}

// FUN_00484910 reads one script.bin value record. The record ends after two
// zero tokens; opcode 3 follows a relative 16-bit offset, while the listed
// scalar opcodes contribute their following byte to the value.
native_ai_script_setting_value :: proc(script: []u8, record_offset: int) -> (u8, bool) {
	if record_offset < 0 || record_offset >= len(script) { return 0, false }
	position, terminators, value := record_offset, 0, 0
	for _ in 0..<len(script)*2 {
		if position < 0 || position >= len(script) { return 0, false }
		opcode := script[position]
		switch opcode {
		case 0:
			value += 1
			terminators += 1
			position += 1
			if terminators == 2 { return u8(value&0xff), true }
		case 1, 7, 8, 9, 12:
			if position+1 >= len(script) { return 0, false }
			value += int(script[position+1])
			position += 2
		case 3:
			if position+2 >= len(script) { return 0, false }
			position = int(u16le(script,position+1))
		case 4, 5, 13:
			position += 2
		case 6, 14:
			position += 3
		case:
			position += 1
		}
	}
	return 0, false
}

// Rebuilds the influence weights initialized by 004dfe50/004dfd70 and
// 004cbca0 from unitdata.dat and script.bin. Those settings drive the lane-0
// territorial dispatch callback, so keep them tied to the installed data.
native_ai_spatial_profile_from_data :: proc(unitdata, script: []u8) -> (Ai_Spatial_Profile, bool) {
	profile: Ai_Spatial_Profile
	if len(unitdata) != 5694 || len(script) < 116 { return profile, false }
	for kind in 0..<110 { profile.territory_flags[kind] = unitdata[5144+kind] }
	raw: [58]u8
	for kind in 0..<58 {
		table_reference := int(u16le(script,kind*2))
		record_pointer := ((table_reference>>1)+4)*2
		if record_pointer+2 > len(script) { return {}, false }
		record_offset := int(u16le(script,record_pointer))
		setting,ok := native_ai_script_setting_value(script,record_offset)
		if !ok { return {}, false }
		raw[kind] = setting
	}
	first := int(raw[0])
	for kind in 0..<58 {
		value := raw[kind]
		if value != 0 { profile.kind_priorities[kind] = u16((first*10)/int(value)) }
	}
	profile.divisor = profile.kind_priorities[1]
	return profile, true
}

// Mirrors the owner choice at the end of 004cbba0. A sector with status 0
// uses support lane 0; status 1 uses lane 1; other terrain statuses stay
// unowned. Ties retain the first player slot, and zero scores are ignored.
native_ai_select_sector_owner :: proc(scores: [16][2]i16, terrain_status: u8) -> u8 {
	if terrain_status > 1 { return 0xff }
	best_score: i16 = -100
	best_owner: u8 = 0xff
	for owner in 0..<8 {
		score := scores[owner][terrain_status]
		if score != 0 && score > best_score {
			best_score = score
			best_owner = u8(owner)
		}
	}
	return best_owner
}

// Rebuilds 004cbca0's 8x8 sector owners from the viewer's live units, terrain,
// and the exact unitdata/script.bin influence tables. A footprint contributes
// once for each occupied map cell. 004edb10 initializes the scored +0x22
// strength field from max HP / 10, capped at 40, in the offline path.
native_ai_live_territory_sectors :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool) -> ([]Ai_Territory_Sector, int, int) {
	if world.width < 8 || world.height < 8 || len(world.terrain_flags) != world.width*world.height { return nil, 0, 0 }
	sector_width, sector_height := world.width>>3, world.height>>3
	sector_count := sector_width*sector_height
	spatial_cells := make([][64]Ai_Spatial_Unit,sector_count)
	defer delete(spatial_cells)
	for unit,index in world.units {
		if index >= len(alive) || index >= len(motions) || !alive[index] || unit.kind >= 112 || int(unit.kind) >= len(assets.rules) { continue }
		x,y := motion_tile_anchor(motions[index],unit,assets)
		span_x,span_y := unit_footprint(assets,unit.kind)
		if span_x <= 0 || span_y <= 0 { continue }
		for tile_y in max(0,y)..<min(world.height,y+span_y) {
			for tile_x in max(0,x)..<min(world.width,x+span_x) {
				sector_x,sector_y := tile_x>>3,tile_y>>3
				sector_index := sector_y*sector_width+sector_x
				cell_index := (tile_y&7)*8+(tile_x&7)
				value:=u16(min(40,max(0,assets.rules[unit.kind].max_hp)/10))
				spatial_cells[sector_index][cell_index] = Ai_Spatial_Unit{present=true,owner=unit.owner,kind=unit.kind,value=value}
			}
		}
	}
	type_flags: [112]u32
	for rule,index in assets.rules {
		if index >= len(type_flags) { break }
		type_flags[index] = rule.flags
	}
	sectors := make([]Ai_Territory_Sector,sector_count)
	for sector_index in 0..<sector_count {
		sector_x,sector_y := sector_index%sector_width,sector_index/sector_width
		cell_flags: [64]u16
		for local_y in 0..<8 {
			for local_x in 0..<8 {
				cell_flags[local_y*8+local_x] = world.terrain_flags[(sector_y*8+local_y)*world.width+sector_x*8+local_x]
			}
		}
		terrain_status := native_ai_sector_terrain_status(cell_flags)
		scores := native_ai_spatial_scores(spatial_cells[sector_index],type_flags,assets.ai_spatial_profile.territory_flags,assets.ai_spatial_profile.kind_priorities,assets.ai_spatial_profile.divisor)
		sectors[sector_index] = Ai_Territory_Sector{owner=native_ai_select_sector_owner(scores,terrain_status),contested=terrain_status}
	}
	return sectors,sector_width,sector_height
}

// Mirrors the terrain-majority classification performed by 004cbca0 for one
// 8x8 sector. Flag 0x40 cells count as water; otherwise flag 0x1 cells count
// as walkable land. Equal totals produce status 2, which has no owner lane.
native_ai_sector_terrain_status :: proc(cell_flags: [64]u16) -> u8 {
	water_count, land_count := 0, 0
	for flags in cell_flags {
		if flags&0x40 != 0 { water_count += 1 }
		else if flags&1 != 0 { land_count += 1 }
	}
	if water_count < land_count { return 0 }
	if land_count < water_count { return 1 }
	return 2
}

// Mirrors the destination-neighbor search used by 004ccec0 through
// 004b4800/004e2e40. It checks expanding square rings, starting west of the
// blocked destination and moving clockwise. The native 16-step limit checks
// all rings through radius 8 plus the first cell at radius 9.
native_ai_target_cell_valid :: proc(x,y,width:int,terrain_flags:[]u16,passable_flag,movement_mask:u16)->bool {
	if x<0 || y<0 || x>=width || y>=width {return false}
	flags:=terrain_flags[y*width+x]
	return flags&passable_flag!=0 && flags&movement_mask==0
}

native_ai_resolve_blocked_target :: proc(width: int, terrain_flags: []u16, target_x, target_y: i16, trigger_mask, passable_flag, movement_mask: u16) -> Ai_Target_Choice {
	choice:=Ai_Target_Choice{found=false,x=target_x,y=target_y}
	if width<=0 || len(terrain_flags)!=width*width {return choice}
	if target_x<0 || target_y<0 || int(target_x)>=width || int(target_y)>=width {return choice}
	if terrain_flags[int(target_y)*width+int(target_x)]&trigger_mask==0 {return choice}
	for radius in 1..=8 {
		for y in -radius+1..=radius {
			if native_ai_target_cell_valid(int(target_x)-radius,int(target_y)+y,width,terrain_flags,passable_flag,movement_mask) {
				return Ai_Target_Choice{found=true,x=target_x-i16(radius),y=target_y+i16(y)}
			}
		}
		for x in -radius+1..=radius {
			if native_ai_target_cell_valid(int(target_x)+x,int(target_y)+radius,width,terrain_flags,passable_flag,movement_mask) {
				return Ai_Target_Choice{found=true,x=target_x+i16(x),y=target_y+i16(radius)}
			}
		}
		for step in 0..<radius*2 {
			y:=radius-1-step
			if native_ai_target_cell_valid(int(target_x)+radius,int(target_y)+y,width,terrain_flags,passable_flag,movement_mask) {
				return Ai_Target_Choice{found=true,x=target_x+i16(radius),y=target_y+i16(y)}
			}
		}
		for step in 0..<radius*2 {
			x:=radius-1-step
			if native_ai_target_cell_valid(int(target_x)+x,int(target_y)-radius,width,terrain_flags,passable_flag,movement_mask) {
				return Ai_Target_Choice{found=true,x=target_x+i16(x),y=target_y-i16(radius)}
			}
		}
	}
	if native_ai_target_cell_valid(int(target_x)-9,int(target_y)-8,width,terrain_flags,passable_flag,movement_mask) {
		return Ai_Target_Choice{found=true,x=target_x-9,y=target_y-8}
	}
	return choice
}

// Mirrors 004ccec0, including destination normalization, map-region lookup,
// unit eligibility, pending cross-region handoff, and order-state writes.
native_ai_apply_order :: proc(state: ^Ai_Unit_Order_State, target_present: bool, target_x, target_y: i16, width: int, terrain_flags, region_ids: []u16, movement_masks: [3]u16, order_status: u8) -> bool {
	if state.type_flags&0x1f == 0 || state.unit_status&0x0f != 0 { return false }
	if !target_present {
		state.goal_x, state.goal_y = state.x, state.y
		state.order_status = order_status
		return true
	}
	resolved_x,resolved_y:=target_x,target_y
	if state.type_flags&0x2 == 0 {
		if width<=0 || len(terrain_flags)!=width*width || len(region_ids)!=width*width {return false}
		if state.x<0 || state.y<0 || int(state.x)>=width || int(state.y)>=width {return false}
		if state.type_flags&0x8 == 0 {
			resolved:=native_ai_resolve_blocked_target(width,terrain_flags,target_x,target_y,0x9ce,1,movement_masks[0])
			resolved_x,resolved_y=resolved.x,resolved.y
		} else {
			resolved:=native_ai_resolve_blocked_target(width,terrain_flags,target_x,target_y,3,0x40,movement_masks[2])
			resolved_x,resolved_y=resolved.x,resolved.y
		}
		if resolved_x<0 || resolved_y<0 || int(resolved_x)>=width || int(resolved_y)>=width {return false}
		unit_region:=region_ids[int(state.y)*width+int(state.x)]
		target_region:=region_ids[int(resolved_y)*width+int(resolved_x)]
		if unit_region!=target_region {
			if state.type_flags&0x8 != 0 {return false}
			state.order_flags|=1
			state.goal_x,state.goal_y=resolved_x,resolved_y
			state.pending_region=target_region
			state.order_status=order_status
			return false
		}
	}
	state.goal_x, state.goal_y = resolved_x, resolved_y
	state.order_status = order_status
	return true
}

// Mirrors the unit walk in 004cc120 after its strategy callback has selected a
// destination. The native limit counts units that pass the lane filter and
// order-state gates, even when 004ccec0 declines the individual order.
native_ai_dispatch_resolved_target :: proc(lane, unit_limit: u8, target_found: bool, target_x, target_y: i16, units: []Ai_Unit_Order_State, width: int, terrain_flags, region_ids: []u16, movement_masks: [3]u16) -> int {
	if lane>2 || unit_limit==0 || !target_found {return 0}
	processed:=0
	for &unit in units {
		if processed>=int(unit_limit) {break}
		if !native_ai_unit_matches_dispatch_lane(lane,unit.type_flags) || unit.order_flags&2!=0 || unit.order_status==2 {continue}
		_ = native_ai_apply_order(&unit,true,target_x,target_y,width,terrain_flags,region_ids,movement_masks,2)
		processed+=1
	}
	return processed
}

// Mirrors one lane pass through 004cc120: select an opponent, invoke that
// lane's target callback, then issue orders to eligible units up to the limit.
native_ai_dispatch_batch :: proc(lane, unit_limit: u8, active: [8]u8, priorities: [8]u16, target_units: []Ai_Target_Candidate, lane0_units: []Ai_Lane0_Unit, sectors: []Ai_Territory_Sector, sector_width, sector_height: int, units: []Ai_Unit_Order_State, width: int, terrain_flags, region_ids: []u16, movement_masks: [3]u16) -> Ai_Dispatch_Result {
	result:=Ai_Dispatch_Result{opponent=-1}
	if lane>2 {return result}
	result.opponent=native_ai_select_opponent(active,priorities)
	if result.opponent<0 || unit_limit==0 {return result}
	if lane==0 {
		result.target=native_ai_choose_unit_target_lane0(lane0_units,sectors,sector_width,sector_height,u8(result.opponent))
	} else if len(target_units)>0 {
		anchor:=target_units[0]
		anchor_index:=native_ai_find_contact_anchor(target_units,0)
		if anchor_index>=0 {anchor=target_units[anchor_index]}
		if lane==1 {result.target=native_ai_choose_unit_target(target_units,anchor.x,anchor.y)}
		else {result.target=native_ai_choose_unit_target_lane2(target_units,anchor.x,anchor.y)}
	}
	result.processed=native_ai_dispatch_resolved_target(lane,unit_limit,result.target.found,result.target.x,result.target.y,units,width,terrain_flags,region_ids,movement_masks)
	return result
}

native_ai_target_distance :: proc(unit: Ai_Target_Candidate, anchor_x, anchor_y: i16) -> int {
	unit_x, unit_y := int(unit.x), int(unit.y)
	if unit.flags&0x20 != 0 {
		span_x, span_y := int(unit.span_x), int(unit.span_y)
		half_x, half_y := span_x >> 1, span_y >> 1
		if int(anchor_x) > unit_x {
			unit_x += half_x
			if int(anchor_x) >= unit_x+half_x { unit_x += half_x-((~span_x)&1) }
		}
		if int(anchor_y) > unit_y {
			unit_y += half_y
			if int(anchor_y) >= unit_y+half_y { unit_y += half_y-((~span_y)&1) }
		}
	}
	return max(abs(int(anchor_x)-unit_x),abs(int(anchor_y)-unit_y))
}

// Mirrors 004dbc50 over one owner's unit list. When the target type lacks
// flags 0x2/0x8, only contacts in the same connected region qualify.
native_ai_find_contact_anchor :: proc(units: []Ai_Target_Candidate, target_index: int) -> int {
	if target_index < 0 || target_index >= len(units) { return -1 }
	target := units[target_index]
	best_index := -1
	best_distance := 0x10000
	for candidate,index in units {
		if candidate.flags&0x1000 == 0 { continue }
		if target.flags&0x0a == 0 && candidate.region != target.region { continue }
		distance := native_ai_target_distance(target,candidate.x,candidate.y)
		if distance < best_distance {
			best_index = index
			best_distance = distance
		}
	}
	return best_index
}

// Mirrors the unit-list selection portion of strategy callback 004cb8e0.
// anchor is the native nearest-contact position prepared by 004dbc50; callers
// can supply it independently while map/region target discovery is recovered.
native_ai_choose_unit_target :: proc(units: []Ai_Target_Candidate, anchor_x, anchor_y: i16) -> Ai_Target_Choice {
	if len(units) == 0 { return {} }
	special_index := -1
	farthest_index := -1
	farthest_distance := 0
	for unit,index in units {
		if unit.flags&0x800 != 0 { return Ai_Target_Choice{found=true,x=unit.x,y=unit.y} }
		if unit.kind == 0x48 || unit.kind == 0x49 { special_index = index }
		if unit.flags&0x8 != 0 {
			distance := native_ai_target_distance(unit,anchor_x,anchor_y)
			if distance > farthest_distance {
				farthest_index = index
				farthest_distance = distance
			}
		}
	}
	if special_index >= 0 {
		unit := units[special_index]
		return Ai_Target_Choice{found=true,x=unit.x,y=unit.y}
	}
	if farthest_index >= 0 {
		unit := units[farthest_index]
		return Ai_Target_Choice{found=true,x=unit.x,y=unit.y}
	}
	return {}
}

// Mirrors strategy callback 004cb9c0 after the native contact anchor is known.
native_ai_choose_unit_target_lane2 :: proc(units: []Ai_Target_Candidate, anchor_x, anchor_y: i16) -> Ai_Target_Choice {
	if len(units) == 0 { return {} }
	nearest_special_index := -1
	nearest_special_distance := 0x10000
	last_flagged_index := -1
	farthest_index := -1
	farthest_distance := 0
	for unit,index in units {
		distance := native_ai_target_distance(unit,anchor_x,anchor_y)
		if unit.kind == 0x5c && distance < nearest_special_distance {
			nearest_special_index = index
			nearest_special_distance = distance
		}
		if unit.flags&0x1000 != 0 { last_flagged_index = index }
		if distance > farthest_distance {
			farthest_index = index
			farthest_distance = distance
		}
	}
	if nearest_special_index >= 0 {
		unit := units[nearest_special_index]
		return Ai_Target_Choice{found=true,x=unit.x,y=unit.y}
	}
	if last_flagged_index >= 0 {
		unit := units[last_flagged_index]
		return Ai_Target_Choice{found=true,x=unit.x,y=unit.y}
	}
	if farthest_index >= 0 {
		unit := units[farthest_index]
		return Ai_Target_Choice{found=true,x=unit.x,y=unit.y}
	}
	return Ai_Target_Choice{found=true,x=anchor_x,y=anchor_y}
}

// Mirrors the destination selection in 004cb770 after the native region and
// unit tables have been decoded. It uses the nearest friendly contact as the
// distance anchor, falls back to the first large-footprint unit, selects the
// farthest uncontested owned sector, and then prefers the nearest eligible
// friendly unit to that sector center.
native_ai_choose_unit_target_lane0 :: proc(units: []Ai_Lane0_Unit, sectors: []Ai_Territory_Sector, sector_width, sector_height: int, player: u8) -> Ai_Target_Choice {
	if len(units) == 0 || sector_width <= 0 || sector_height <= 0 || len(sectors) < sector_width*sector_height { return {} }
	targets := make([]Ai_Target_Candidate, len(units))
	defer delete(targets)
	for unit,index in units {
		targets[index] = Ai_Target_Candidate{kind=unit.kind,flags=unit.flags,x=unit.x,y=unit.y,span_x=unit.span_x,span_y=unit.span_y,region=unit.region}
	}
	anchor_index := native_ai_find_contact_anchor(targets,0)
	if anchor_index < 0 {
		for unit,index in units {
			if unit.flags&0x20 != 0 { anchor_index = index; break }
		}
	}
	if anchor_index < 0 { return {} }
	anchor := targets[anchor_index]
	sector_x, sector_y := int(anchor.x)>>3, int(anchor.y)>>3
	best_distance := 0
	for sector,index in sectors[:sector_width*sector_height] {
		if sector.owner != player || sector.contested != 0 { continue }
		// The native grid walk scores coordinates from its outer index first,
		// then writes the selected inner/outer indices as destination x/y.
		query_x, query_y := index/sector_width*8+4, index%sector_width*8+4
		distance := native_ai_target_distance(anchor,i16(query_x),i16(query_y))
		if distance > best_distance {
			best_distance = distance
			sector_x, sector_y = index%sector_width, index/sector_width
		}
	}
	target_x, target_y := i16(sector_x*8+4), i16(sector_y*8+4)
	nearest_index, nearest_distance := -1, 0x10000
	for unit,index in units {
		if unit.status&0x0f != 0 || unit.flags&0x8 != 0 || unit.flags&0x800 != 0 { continue }
		if unit.flags&0x2 != 0 && (unit.flags&0x1f != 0 && unit.flags&0x80000 != 0) { continue }
		candidate := targets[index]
		distance := native_ai_target_distance(candidate,target_x,target_y)
		if distance < nearest_distance {
			nearest_index, nearest_distance = index, distance
		}
	}
	if nearest_index >= 0 {
		unit := units[nearest_index]
		return Ai_Target_Choice{found=true,x=unit.x,y=unit.y}
	}
	return Ai_Target_Choice{found=true,x=target_x,y=target_y}
}

Ai_Profile_Flag_Context :: struct {
	active: bool,
	threshold_80,threshold_86,threshold_88,threshold_8c,threshold_8e,threshold_8a: u8,
	enabled_82,enabled_83,enabled_84,enabled_85: bool,
	native_flags: u32,
}

ai_mark_profile_token :: proc(commands: [64]u8, token: u8, output: ^[64]u8) {
	for i in 0..<len(commands) {
		if commands[i] == 0xff { break }
		if commands[i] == token { output[i] = 1 }
	}
}

// Mirrors the profile-marker postprocessor at 004e8af0. It marks byte
// positions whose token is enabled by the player's native AI settings.
native_ai_profile_flags :: proc(commands: [64]u8, ctx: Ai_Profile_Flag_Context) -> [64]u8 {
	output: [64]u8
	if !ctx.active { return output }
	if ctx.threshold_80 != 0 { ai_mark_profile_token(commands,0x80,&output) }
	if ctx.threshold_80 > 1 { ai_mark_profile_token(commands,0x81,&output) }
	if ctx.threshold_86 != 0 { ai_mark_profile_token(commands,0x86,&output) }
	if ctx.threshold_86 > 1 { ai_mark_profile_token(commands,0x87,&output) }
	if ctx.threshold_88 != 0 { ai_mark_profile_token(commands,0x88,&output) }
	if ctx.threshold_88 > 1 { ai_mark_profile_token(commands,0x89,&output) }
	if ctx.threshold_8c != 0 { ai_mark_profile_token(commands,0x8c,&output) }
	if ctx.threshold_8c > 1 { ai_mark_profile_token(commands,0x8d,&output) }
	if ctx.threshold_8e != 0 { ai_mark_profile_token(commands,0x8e,&output) }
	if ctx.threshold_8e > 1 { ai_mark_profile_token(commands,0x8f,&output) }
	if ctx.threshold_8a != 0 { ai_mark_profile_token(commands,0x8a,&output) }
	if ctx.threshold_8a > 1 { ai_mark_profile_token(commands,0x8b,&output) }
	if ctx.enabled_82 { ai_mark_profile_token(commands,0x82,&output) }
	if ctx.enabled_83 { ai_mark_profile_token(commands,0x83,&output) }
	if ctx.enabled_84 { ai_mark_profile_token(commands,0x84,&output) }
	if ctx.enabled_85 { ai_mark_profile_token(commands,0x85,&output) }
	if ctx.native_flags&0x00100000 != 0 { ai_mark_profile_token(commands,0x90,&output) }
	if ctx.native_flags&0x00000802 != 0 { ai_mark_profile_token(commands,0x91,&output) }
	if ctx.native_flags&0x00040008 != 0 { ai_mark_profile_token(commands,0x92,&output) }
	if ctx.native_flags&0x00002010 != 0 { ai_mark_profile_token(commands,0x93,&output) }
	if ctx.native_flags&0x00010040 != 0 { ai_mark_profile_token(commands,0x94,&output) }
	if ctx.native_flags&0x00008080 != 0 { ai_mark_profile_token(commands,0x95,&output) }
	if ctx.native_flags&0x00020100 != 0 { ai_mark_profile_token(commands,0x96,&output) }
	if ctx.native_flags&0x00080200 != 0 { ai_mark_profile_token(commands,0x97,&output) }
	return output
}

native_ai_profile_initialize :: proc(profile_id: u8, ai_bin: []u8) -> (state: Ai_Profile_State, ok: bool) {
	table_offset := int(profile_id)*2
	if table_offset+2 > len(ai_bin) { return state, false }
	profile_offset := int(u16(ai_bin[table_offset]) | u16(ai_bin[table_offset+1])<<8)
	if profile_offset+4 > len(ai_bin) { return state, false }
	first := int(u16(ai_bin[profile_offset]) | u16(ai_bin[profile_offset+1])<<8)
	second := int(u16(ai_bin[profile_offset+2]) | u16(ai_bin[profile_offset+3])<<8)
	if first >= len(ai_bin) || second >= len(ai_bin) { return state, false }
	// The executable stores absolute pointers in these fields. This local VM
	// keeps them as ai.bin-relative offsets, like the command cursor at +4.
	ai_profile_set_u32(&state,4,u32(profile_offset+4))
	state.bytes[0x22] = 0xff
	ai_profile_set_u32(&state,0x23,u32(first))
	ai_profile_set_u32(&state,0x27,u32(second))
	return state, true
}

ai_profile_state_u32 :: proc(state: ^Ai_Profile_State, offset: int) -> u32 {
	return u32(state.bytes[offset]) | u32(state.bytes[offset+1])<<8 | u32(state.bytes[offset+2])<<16 | u32(state.bytes[offset+3])<<24
}

ai_profile_set_u32 :: proc(state: ^Ai_Profile_State, offset: int, value: u32) {
	state.bytes[offset] = u8(value)
	state.bytes[offset+1] = u8(value>>8)
	state.bytes[offset+2] = u8(value>>16)
	state.bytes[offset+3] = u8(value>>24)
}

// Executes the recovered AI command opcodes from the dispatch table at 008c3de8.
// The cursor in this local state is an ai.bin-relative offset; the native
// process stores the corresponding absolute address in the same field.
native_ai_command_step :: proc(state: ^Ai_Profile_State, ai_bin: []u8, ctx: Ai_Condition_Context) -> bool {
	opcode_offset := int(ai_profile_state_u32(state, 4))
	if opcode_offset < 0 || opcode_offset >= len(ai_bin) { return false }
	opcode := ai_bin[opcode_offset]
	operand_offset := opcode_offset+1
	ai_profile_set_u32(state, 4, u32(operand_offset))
	switch opcode {
	case 0: // 004ca140: state[offset] = value; consume two operand bytes
		if operand_offset+2 > len(ai_bin) { ai_profile_set_u32(state,4,u32(opcode_offset)); return false }
		target := int(ai_bin[operand_offset])
		// The native AI state stores an absolute code pointer at bytes 4-7.
		// Keep that control field outside byte-write fixtures until the VM
		// models partial writes to an absolute pointer.
		if target >= len(state.bytes) || (target >= 4 && target < 8) { ai_profile_set_u32(state,4,u32(opcode_offset)); return false }
		state.bytes[target] = ai_bin[operand_offset+1]
		ai_profile_set_u32(state,4,u32(operand_offset+2))
		return true
	case 1: // 004ca160: jump to the u16 offset in ai.bin
		if operand_offset+2 > len(ai_bin) { ai_profile_set_u32(state,4,u32(opcode_offset)); return false }
		target := int(u16(ai_bin[operand_offset]) | u16(ai_bin[operand_offset+1])<<8)
		if target >= len(ai_bin) { ai_profile_set_u32(state,4,u32(opcode_offset)); return false }
		ai_profile_set_u32(state,4,u32(target))
		return true
	case 2: // 004ca310: set wait ticks from a u32 and consume four bytes
		if operand_offset+4 > len(ai_bin) { ai_profile_set_u32(state,4,u32(opcode_offset)); return false }
		wait := u32(ai_bin[operand_offset]) | u32(ai_bin[operand_offset+1])<<8 | u32(ai_bin[operand_offset+2])<<16 | u32(ai_bin[operand_offset+3])<<24
		ai_profile_set_u32(state,0,wait)
		ai_profile_set_u32(state,4,u32(operand_offset+4))
		return true
	case 3: // 004ca2d0: condition true advances; false returns to this opcode; wait one tick
		if operand_offset >= len(ai_bin) || ai_bin[operand_offset] >= 8 {
			ai_profile_set_u32(state,4,u32(opcode_offset))
			return false
		}
		condition_state: [20]u8
		for i in 0..<len(condition_state) { condition_state[i] = state.bytes[i] }
		condition_true := native_ai_condition(ai_bin[operand_offset],condition_state,ctx)
		ai_profile_set_u32(state,0,1)
		if condition_true {
			ai_profile_set_u32(state,4,u32(operand_offset+1))
		} else {
			ai_profile_set_u32(state,4,u32(opcode_offset))
		}
		return true
	case 7, 8, 9: // 004cbae0/004cbb20/004cbb60 only return predicates; the scheduler discards EAX
		return true
	case 10, 17: // 004857c0 is a native no-op callback in both dispatch slots
		return true
	}
	ai_profile_set_u32(state,4,u32(opcode_offset))
	return false
}

// Mirrors one active player's pass through 004ca440. A nonzero wait is
// decremented and the player returns immediately; otherwise commands run
// back-to-back until one establishes a wait. max_commands bounds malformed
// or unsupported local streams without changing valid profile behavior.
native_ai_scheduler_step :: proc(state: ^Ai_Profile_State, ai_bin: []u8, ctx: Ai_Condition_Context, active: bool, max_commands: int) -> bool {
	if !active { return true }
	if max_commands < 1 { return false }
	wait := ai_profile_state_u32(state,0)
	if wait != 0 {
		ai_profile_set_u32(state,0,wait-1)
		return true
	}
	for _ in 0..<max_commands {
		if !native_ai_command_step(state,ai_bin,ctx) { return false }
		if ai_profile_state_u32(state,0) != 0 { return true }
	}
	return false
}

// Initializes profiles for offline computer players, matching the startup
// pass in 004ca390 through the first wait command.
native_ai_profile_runtime_initialize :: proc(world: ^Pud, selectors, statuses: [16]u8, relationships: [16][8]u8, ai_bin: []u8, max_commands: int) -> (runtime: Ai_Profile_Runtime, failed_players: u8) {
	for player in 0..<8 {
		if statuses[player] != 1 { continue }
		if selectors[player] == 0xff { continue }
		state,ok := native_ai_profile_initialize(selectors[player],ai_bin)
		if !ok {
			failed_players |= u8(1)<<u8(player)
			continue
		}
		ctx := native_ai_condition_context_for_world(world,u8(player),relationships[player])
		if !native_ai_scheduler_step(&state,ai_bin,ctx,true,max_commands) {
			failed_players |= u8(1)<<u8(player)
			continue
		}
		runtime.states[player] = state
		runtime.active[player] = true
	}
	return
}

// Advances each active computer player's bytecode profile once per viewer
// simulation tick. A malformed or unsupported stream is disabled after its
// first failure so it cannot stall the rest of the game.
native_ai_profile_runtime_step :: proc(runtime: ^Ai_Profile_Runtime, world: ^Pud, relationships: [16][8]u8, ai_bin: []u8, max_commands: int) -> (failed_players: u8) {
	for player in 0..<8 {
		if !runtime.active[player] { continue }
		ctx := native_ai_condition_context_for_world(world,u8(player),relationships[player])
		if !native_ai_scheduler_step(&runtime.states[player],ai_bin,ctx,true,max_commands) {
			runtime.active[player] = false
			failed_players |= u8(1)<<u8(player)
		}
	}
	return
}

// Extracts the three unit-dispatch lanes consumed by 004cc020. Native target
// selection and unit-order callbacks are intentionally left to the game layer.
native_ai_take_unit_dispatch_requests :: proc(state: ^Ai_Profile_State, active, has_units: bool) -> Ai_Unit_Dispatch_Requests {
	requests: Ai_Unit_Dispatch_Requests
	if !active || !has_units { return requests }
	trigger_offsets := [3]int{9, 10, 11}
	value_offsets := [3]int{13, 15, 17}
	repetition_offsets := [3]int{14, 16, 18}
	for lane in 0..<3 {
		trigger_offset := trigger_offsets[lane]
		if state.bytes[trigger_offset] == 0 { continue }
		requests.entries[int(requests.count)] = Ai_Unit_Dispatch_Request{
			strategy_lane=u8(lane),
			unit_limit=state.bytes[value_offsets[lane]],
			repetitions=state.bytes[repetition_offsets[lane]],
		}
		requests.count += 1
		state.bytes[trigger_offset] = 0
	}
	return requests
}

// Unit eligibility callbacks at 004cbae0, 004cbb20, and 004cbb60.
native_ai_unit_matches_dispatch_lane :: proc(lane: u8, unit_flags: u32) -> bool {
	if unit_flags&0x00080000 == 0 || unit_flags&0x0000001f == 0 { return false }
	switch lane {
	case 0:
		return unit_flags&0x0600030a == 0
	case 1:
		return unit_flags&0x00000008 != 0 && unit_flags&0x06000300 == 0
	case 2:
		return unit_flags&0x00000002 != 0 && unit_flags&0x06000300 == 0
	}
	return false
}

// AI condition dispatch at 008c3dc8. These predicates use the current AI
// player's state block and native per-player counters. The first three
// predicates check for a shipyard, keep, or castle; peon counts feed the
// threshold and ally-presence checks.
native_ai_condition :: proc(condition: u8, state: [20]u8, ctx: Ai_Condition_Context) -> bool {
	if ctx.player >= 8 { return false }
	switch condition {
	case 0: return ctx.global_0091b60c != 0 // Has a shipyard; 004ca180.
	case 1: return ctx.global_0091b54c != 0 // Has a keep; 004ca1a0.
	case 2: return ctx.global_0091b56c != 0 // Has a castle; 004ca1c0.
	case 3: return u16(state[0x13]) <= ctx.global_0091b66c[ctx.player] // 004ca1e0
	case 4: return u16(state[0x0d])*u16(state[0x0e]) <= ctx.global_0091b9ec // 004ca240
	case 5: return u16(state[0x0f])*u16(state[0x10]) <= ctx.global_0091ba0c // 004ca270
	case 6: return u16(state[0x11])*u16(state[0x12]) <= ctx.global_0091ba2c // 004ca2a0
	case 7:
		for slot in 0..<8 {
			if ctx.global_00919578_player_row[slot] != 0 && ctx.global_0091b66c[slot] != 0 { return true }
		}
		return false
	}
	return false
}
