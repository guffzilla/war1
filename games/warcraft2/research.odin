package warcraft2

Research_Order :: struct {
	item: u8,
	progress, duration: int,
	active, scheduled: bool,
}

// These are category-2 order slots from the 004ac8c0 producer-kind string.
// 00918f30 is refreshed from AI build profiles; it is not PUD research state.
native_research_slots_for_building :: proc(kind: u8) -> ([6]u8, int) {
	switch kind {
	case 82: return [6]u8{0,1,8,9,22,23}, 6 // Human blacksmith
	case 83: return [6]u8{2,3,10,11,20,21}, 6 // Orc blacksmith
	case 76: return [6]u8{4,5,24,25,26,27}, 6 // Human lumber mill
	case 77: return [6]u8{6,7,28,29,30,31}, 6 // Orc lumber mill
	case 78: return [6]u8{12,13,16,17,0,0}, 4 // Human foundry
	case 79: return [6]u8{14,15,18,19,0,0}, 4 // Orc foundry
	}
	return [6]u8{}, 0
}

native_player_has_ranged_upgrade_prerequisite :: proc(world: ^Pud, owner: int) -> bool {
	// 004ad500 reads 0091b54c/0091b56c: native Keep/Stronghold and
	// Castle/Fortress counts, not the number of Archers/Axethrowers.
	if owner<0 || owner>=16 {return false}
	return world.ai_unit_kind_counts.keeps[owner]!=0 || world.ai_unit_kind_counts.castles[owner]!=0
}

native_convert_ranged_units :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, hit_points: []int, motions: []Native_Motion, owner: int) {
	// 004acca0 applies the shared 0x10000 effect by converting both races'
	// ranged units: Archer -> Ranger and Axethrower -> Berserker.
	for &unit,index in world.units {
		if int(unit.owner)!=owner || index<len(alive) && !alive[index] {continue}
		old_kind:=int(unit.kind)
		new_kind:=old_kind
		if old_kind==8 {new_kind=18} else if old_kind==9 {new_kind=19}
		if new_kind==old_kind {continue}
		if index<len(hit_points) {
			old_max:=1
			new_max:=1
			if old_kind<len(assets.rules) {old_max=max(1,assets.rules[old_kind].max_hp)}
			if new_kind<len(assets.rules) {new_max=max(1,assets.rules[new_kind].max_hp)}
			hit_points[index]+=new_max-old_max
		}
		unit.kind=u8(new_kind)
		if index<len(motions) {
			motion:=&motions[index]
			if !native_motion_start(assets.script,motion,unit.kind,motion.state) {motion.wait=0}
		}
	}
}

native_research_choices_for_building :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, construction: []Construction_State, producer: int) -> ([6]u8, int) {
	choices := [6]u8{}
	if producer < 0 || producer >= len(world.units) { return choices, 0 }
	if producer < len(alive) && !alive[producer] { return choices, 0 }
	if producer < len(construction) && construction[producer].active && !construction[producer].complete { return choices, 0 }
	owner := int(world.units[producer].owner)
	if owner < 0 || owner >= len(world.player_resources) { return choices, 0 }
	// Native category-1 research is produced by the Church/Altar, Mage Tower,
	// and Temple of the Damned. Spell upgrades use their original building.
	kind := world.units[producer].kind
	if kind == 62 || kind == 63 || kind == 80 || kind == 81 {
		count := 0
		items := [6]u8{}
		item_count := 0
		switch kind {
		case 62: items = [6]u8{33, 35, 36, 0, 0, 0}; item_count = 3 // Paladin Training, Learn Heal, Learn Exorcism
		case 63: items = [6]u8{32, 38, 44, 50, 0, 0}; item_count = 4 // Ogre-Mage Training, Eye of Kilrogg, Learn Bloodlust, Learn Runes
		case 80: items = [6]u8{37, 39, 40, 41, 42, 0}; item_count = 5 // Learn Flame Shield, Learn Slow, Learn Invisibility, Learn Polymorph, Learn Blizzard
		case 81: items = [6]u8{45, 46, 47, 48, 49, 51}; item_count = 6 // Learn Raise Dead, Learn Death Coil, Learn Whirlwind, Learn Haste, Learn Unholy Armor, Learn Death and Decay
		}
		for item_index in 0..<item_count {
			item := items[item_index]
			if native_spell_upgrade_researchable(world, assets, owner, item) {
				choices[count] = item
				count += 1
			}
		}
		return choices, count
	}
	slots, slot_count := native_research_slots_for_building(world.units[producer].kind)
	count := 0
	for i in 0..<slot_count {
		item := slots[i]
		if int(item) >= len(assets.upgrades) || item>=32 { continue }
		rule := assets.upgrades[item]
		if rule.effect_group < 0 || rule.effect_group >= len(world.player_upgrade_levels[owner]) || rule.completion_mask == 0 { continue }
		if world.player_tech_availability[owner]&rule.completion_mask == 0 { continue }
		if world.player_pending_upgrades[owner]&rule.completion_mask != 0 { continue }
		if item==24 || item==28 {
			if native_ranged_training_enabled(world,owner) || !native_player_has_ranged_upgrade_prerequisite(world,owner) {continue}
		} else if item>=25 && item<=31 && !native_ranged_training_enabled(world,owner) {continue}
		// The first 24 slots alternate levels. Ranged upgrades use four
		// faction-paired effect groups; native tech availability bytes are absent.
		expected_level:=int(item&1)
		if item>=24 {expected_level=0}
		if int(world.player_upgrade_levels[owner][rule.effect_group]) != expected_level { continue }
		choices[count] = item
		count += 1
	}
	return choices, count
}

native_spell_upgrade_researchable :: proc(world: ^Pud, assets: ^Unit_Assets, owner: int, item: u8) -> bool {
	if owner < 0 || owner >= len(world.player_resources) || int(item) >= len(assets.upgrades) || item < 32 { return false }
	rule := assets.upgrades[item]
	if rule.completion_mask == 0 || world.player_upgrade_flags[owner]&rule.completion_mask != 0 { return false }
	if rule.effect_group < 0 || rule.effect_group >= 32 { return false }
	group_mask := u32(1) << u32(rule.effect_group)
	if world.player_upgrade_availability[owner]&group_mask == 0 || world.player_upgrade_in_progress[owner]&rule.completion_mask != 0 { return false }
	if (item == 35 || item == 36) && world.player_upgrade_flags[owner]&0x100000 == 0 { return false }
	if item == BLOODLUST_UPGRADE_ID {
		if OGRE_MAGE_TRAINING_UPGRADE_ID >= len(assets.upgrades) { return false }
		training_mask := assets.upgrades[OGRE_MAGE_TRAINING_UPGRADE_ID].completion_mask
		if training_mask == 0 || world.player_upgrade_flags[owner]&training_mask == 0 { return false }
	}
	if item == EYE_OF_KILROGG_UPGRADE_ID {
		if OGRE_MAGE_TRAINING_UPGRADE_ID >= len(assets.upgrades) { return false }
		training_mask := assets.upgrades[OGRE_MAGE_TRAINING_UPGRADE_ID].completion_mask
		if training_mask == 0 || world.player_upgrade_flags[owner]&training_mask == 0 { return false }
	}
	return true
}

clear_research_pending :: proc(world: ^Pud, owner: int, item: int, mask: u32) {
	if owner < 0 || owner >= len(world.player_resources) { return }
	if item >= 32 { world.player_upgrade_in_progress[owner] &= ~mask }
	else { world.player_pending_upgrades[owner] &= ~mask }
}

native_research_can_afford :: proc(resources: Player_Resources, rule: Upgrade_Rule) -> bool {
	return resources.gold >= rule.gold_cost && resources.lumber >= rule.lumber_cost && resources.oil >= rule.oil_cost
}

native_research_pay_cost :: proc(resources: ^Player_Resources, rule: Upgrade_Rule) {
	resources.gold -= rule.gold_cost
	resources.lumber -= rule.lumber_cost
	resources.oil -= rule.oil_cost
}

native_research_refund_cost :: proc(resources: ^Player_Resources, rule: Upgrade_Rule) {
	resources.gold += rule.gold_cost
	resources.lumber += rule.lumber_cost
	resources.oil += rule.oil_cost
}

native_research_duration :: proc(rule: Upgrade_Rule) -> int {
	// 004ac9d0 doubles the native upgrades.dat duration before 004ad250 ticks it.
	return max(1, rule.duration) * 2
}

start_research_order :: proc(world: ^Pud, assets: ^Unit_Assets, orders: []Research_Order, training_orders: []Training_Order, alive: []bool, construction: []Construction_State, producer: int, item: u8) -> bool {
	if producer < 0 || producer >= len(world.units) || producer >= len(orders) || int(item) >= len(assets.upgrades) { return false }
	if producer < len(alive) && !alive[producer] { return false }
	if producer < len(construction) && construction[producer].active && !construction[producer].complete { return false }
	if orders[producer].active || producer < len(training_orders) && training_orders[producer].active { return false }
	owner := int(world.units[producer].owner)
	if owner < 0 || owner >= len(world.player_resources) { return false }
	choices, count := native_research_choices_for_building(world, assets, alive, construction, producer)
	eligible := false
	for i in 0..<count { if choices[i] == item { eligible = true; break } }
	if !eligible { return false }
	rule := assets.upgrades[item]
	if !native_research_can_afford(world.player_resources[owner], rule) { return false }
	native_research_pay_cost(&world.player_resources[owner], rule)
	if item >= 32 { world.player_upgrade_in_progress[owner] |= rule.completion_mask }
	else { world.player_pending_upgrades[owner] |= rule.completion_mask }
	orders[producer] = Research_Order{item=item, duration=native_research_duration(rule), active=true}
	return true
}

advance_research_orders :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, hit_points: []int, motions: []Native_Motion, orders: []Research_Order, visits: []bool = nil) {
	for producer in 0..<len(orders) {
		visited := visits == nil || producer < len(visits) && visits[producer]
		advance_research_order(world, assets, alive, hit_points, motions, orders, producer, visited)
	}
}

advance_research_order :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, hit_points: []int, motions: []Native_Motion, orders: []Research_Order, producer: int, visited: bool) {
	order := orders[producer]
	if !order.active { return }
	item := int(order.item)
	if producer >= len(world.units) || item >= len(assets.upgrades) {
		orders[producer] = {}
		return
	}
	owner := int(world.units[producer].owner)
	owner_valid := owner >= 0 && owner < len(world.player_resources)
	rule := assets.upgrades[item]
	unit_alive := producer >= len(alive) || alive[producer]
	if !unit_alive {
		if owner_valid {
			clear_research_pending(world, owner, item, rule.completion_mask)
			native_research_refund_cost(&world.player_resources[owner], rule)
		}
		orders[producer] = {}
		return
	}
	if !visited {return}
	next, completed, _ := native_production_visit(order.progress, order.duration)
	order.progress = next
	if !completed {
		orders[producer] = order
		return
	}
	if owner_valid {
		if item >= 32 {
			clear_research_pending(world, owner, item, rule.completion_mask)
			world.player_upgrade_flags[owner] |= rule.completion_mask
		} else {
			world.player_pending_upgrades[owner] &= ~rule.completion_mask
		}
		if item < 32 && rule.effect_group >= 0 && rule.effect_group < len(world.player_upgrade_levels[owner]) {
			world.player_upgrade_levels[owner][rule.effect_group] += 1
		}
		if rule.completion_mask==0x10000 {native_convert_ranged_units(world,assets,alive,hit_points,motions,owner)}
	}
	orders[producer] = {}
}
