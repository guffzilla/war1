package warcraft2

// Opcode 15 dispatches 004ecdb0(entity, 15), transferring ownership to the
// neutral player slot. Keep the AI counters aligned with normal entity create
// and remove callbacks when this happens during an animation script.
native_apply_neutralize_callback :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, entity_index: int) -> bool {
	if entity_index < 0 || entity_index >= len(world.units) || entity_index >= len(alive) || !alive[entity_index] { return false }
	unit := world.units[entity_index]
	if unit.owner >= 16 || unit.owner == 15 { return false }
	_ = native_ai_unit_kind_count_apply_unit(world, unit, -1)
	_ = native_ai_condition_counter_apply_unit(world, assets, unit, -1)
	world.units[entity_index].owner = 15
	neutral_unit := world.units[entity_index]
	_ = native_ai_unit_kind_count_apply_unit(world, neutral_unit, 1)
	_ = native_ai_condition_counter_apply_unit(world, assets, neutral_unit, 1)
	return true
}
