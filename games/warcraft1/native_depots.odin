package warcraft1

// 004de930 / 00735b74 / 0074436c: registration replaces the player's
// single receiving-building pointer. Removal clears it without choosing a
// surviving depot, and preserves the last registered anchor coordinates.
native_depot_ids: [OWNER_CAPACITY]u32
native_depot_anchors: [OWNER_CAPACITY][2]int
// 00506040 seeds the computer lumber search from qualifying completed
// buildings (classes 32..41 and 48..49), then 005055e0 expands these bounds.
native_ai_tree_search_start, native_ai_tree_search_end: [OWNER_CAPACITY][2]int
native_ai_base_anchor: [OWNER_CAPACITY][2]int

// Scenario header base 0070e7d8 + 0x88 = 0070e860.
// 0 is human, 1 computer, 2 neutral; network seats override campaign types.
native_player_control :: proc(team: u8) -> u8 {
	if int(team)>=native_owner_count() {return 2}
	if net_session_active {return 0 if team<NET_MAX_PLAYERS && net_lobby.players[team].occupied else 2}
	if network_active {return 0 if team<2 else 2}
	return current_scenario.control_types[team]
}

is_resource_depot :: proc(kind: int) -> bool {
	return kind==40 || kind==41 || kind==48 || kind==49
}

// Profiles 40/41 and 48/49 both expose worker, road, and wall orders.
is_townhall_command_building :: proc(kind: int,team: u8) -> bool {
	if int(team)>=native_owner_count() {return false}
	race:=team_race(team)
	return kind==40+race || kind==48+race
}

register_native_depot :: proc(building: Building) {
	if int(building.team)<native_owner_count() && !building.constructing && building.health>0 && (building.kind>=32 && building.kind<=41 || building.kind==48 || building.kind==49) {
		native_ai_tree_search_start[building.team]={int(building.x),int(building.y)}
		native_ai_tree_search_end[building.team]={int(building.x),int(building.y)}
		native_ai_base_anchor[building.team]={int(building.x),int(building.y)}
	}
	if int(building.team)>=native_owner_count() || !is_resource_depot(building.kind) || building.constructing || building.health<=0 {return}
	native_depot_ids[building.team]=building.entity_id
	native_depot_anchors[building.team]={int(building.x),int(building.y)}
}

reset_native_depots :: proc() {
	native_depot_ids={};native_depot_anchors={};native_ai_tree_search_start={};native_ai_tree_search_end={};native_ai_base_anchor={}
	for team in 0..<OWNER_CAPACITY {native_ai_tree_search_start[team]={-1,-1}}
	for b in buildings {register_native_depot(b)}
}

reset_native_ai_anchors :: proc() {
	native_ai_tree_search_start={};native_ai_tree_search_end={};native_ai_base_anchor={}
	for team in 0..<OWNER_CAPACITY {native_ai_tree_search_start[team]={-1,-1}}
	for b in buildings {
		if int(b.team)>=native_owner_count() || b.constructing || b.health<=0 || !(b.kind>=32 && b.kind<=41 || b.kind==48 || b.kind==49) {continue}
		anchor:=[2]int{int(b.x),int(b.y)}
		native_ai_tree_search_start[b.team]=anchor;native_ai_tree_search_end[b.team]=anchor;native_ai_base_anchor[b.team]=anchor
	}
}

native_receiving_building :: proc(team: u8) -> int {
	if int(team)>=native_owner_count() || native_depot_ids[team]==0 {return -1}
	for b,index in buildings {
		if b.entity_id==native_depot_ids[team] && b.team==team && b.health>0 && !b.constructing && is_resource_depot(b.kind) {return index}
	}
	return -1
}
