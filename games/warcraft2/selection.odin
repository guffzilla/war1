package warcraft2

GAMEPLAY_CONTROL_GROUP_COUNT :: 10
Control_Groups :: [GAMEPLAY_CONTROL_GROUP_COUNT][dynamic]int

gameplay_control_group_assign :: proc(groups: ^Control_Groups, group_index: int, selected_flags, alive: []bool) -> int {
	if group_index < 0 || group_index >= GAMEPLAY_CONTROL_GROUP_COUNT { return 0 }
	group := &groups^[group_index]
	clear(&group^)
	for is_selected, index in selected_flags {
		if is_selected && index < len(alive) && alive[index] { append(group, index) }
	}
	return len(group^)
}

gameplay_control_group_collect :: proc(groups: ^Control_Groups, group_index: int, hits, alive: []bool) -> int {
	if group_index < 0 || group_index >= GAMEPLAY_CONTROL_GROUP_COUNT { return 0 }
	count := 0
	for index in groups^[group_index] {
		if index >= len(hits) || index >= len(alive) || !alive[index] { continue }
		hits[index] = true
		count += 1
	}
	return count
}
