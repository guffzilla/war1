package warcraft2

import "core:fmt"

Training_Order :: struct {
	item: u8,
	progress, duration: int,
	active, scheduled: bool,
}

// At a script checkpoint 004ed950 commits queued production order 37,
// initializes building animation state 5 and waits three updates. Further
// checkpoints dispatch 004ad250. The caller owns the script tick itself.
native_production_checkpoint :: proc(script: []u8, motion: ^Native_Motion, kind: u8, scheduled: ^bool) -> bool {
	if !scheduled^ {
		if !native_motion_start(script,motion,kind,5) {return false}
		motion.wait=3
		scheduled^=true
		return false
	}
	return true
}

// 004ad250 queues order 33; the dispatcher commits it in the same update.
native_production_return_to_idle :: proc(script: []u8, motion: ^Native_Motion, kind: u8) -> bool {
	if !native_motion_start(script,motion,kind,2) {return false}
	motion.wait=3
	return true
}

// These native producer IDs come from 004ac840's item-to-building table.
// The producer table covers all 58 product slots; null prerequisite callbacks
// remain unavailable, just as they are in the executable's 008c0428 table.
native_training_producer :: proc(item: u8) -> (u8, bool) {
	switch item {
	case 0: return 60, true
	case 1: return 61, true
	case 2: return 74, true
	case 3: return 75, true
	case 4: return 60, true
	case 5: return 61, true
	case 6: return 60, true
	case 7: return 61, true
	case 8: return 60, true
	case 9: return 61, true
	case 10: return 80, true
	case 11: return 81, true
	case 12: return 60, true
	case 13: return 61, true
	case 14: return 68, true
	case 15: return 69, true
	case 18: return 60, true
	case 19: return 61, true
	case 26: return 72, true
	case 27: return 73, true
	case 28: return 72, true
	case 29: return 73, true
	case 30: return 72, true
	case 31: return 73, true
	case 32: return 72, true
	case 33: return 73, true
	case 38: return 72, true
	case 39: return 73, true
	case 40: return 68, true
	case 41: return 69, true
	case 42: return 70, true
	case 43: return 71, true
	}
	return 0, false
}

// Native Town Hall/Keep/Castle cards share the same worker product.
native_training_producer_base :: proc(kind: u8) -> u8 {
    if kind==88 || kind==90 {return 74}
    if kind==89 || kind==91 {return 75}
    return kind
}

// 008c03f8 effect row 7 is 00918c6c, the same byte consulted by the
// Archer/Ranger predicates. Retain the earlier saved flag as an override.
native_ranged_training_enabled :: proc(world: ^Pud, owner: int) -> bool {
    if owner<0 || owner>=len(world.player_native_variant) {return false}
    return world.player_native_variant[owner] || world.player_upgrade_levels[owner][7]!=0
}

native_training_scenario_allowed :: proc(world: ^Pud, producer: int, item: u8) -> bool {
    if producer<0 || producer>=len(world.units) {return false}
    unit:=world.units[producer]
    if int(unit.owner)>=len(world.player_scenario_action_flags) {return false}
    descriptors:=NATIVE_BUILDING_COMMANDS
    for descriptor in descriptors {
        if descriptor.building==unit.kind && descriptor.action==.TRAIN && descriptor.item==item {
            return world.player_scenario_action_flags[unit.owner]&descriptor.scenario_mask!=0
        }
    }
    return false
}

native_training_choices :: proc(producer: u8) -> ([58]u8, int) {
    base:=native_training_producer_base(producer)
	items := [58]u8{}
	count := 0
	for raw_item in 0..<58 {
		item := u8(raw_item)
		producer_kind, supported := native_training_producer(item)
		if supported && producer_kind == base {
			items[count] = item
			count += 1
		}
	}
	return items, count
}

// 008c0b80 maps each building kind to a per-player count array. The five
// native counters used by the category-0 prerequisite callbacks are:
// 0091b42c = kinds 76/77, 0091b44c = 82/83, 0091b46c = 66/67,
// 0091b5cc = 68/69, and 0091b5ac = 78/79.
native_player_has_building_group :: proc(world: ^Pud, alive: []bool, owner: int, group: int) -> bool {
	for unit, index in world.units {
		if int(unit.owner) != owner { continue }
		if index < len(alive) && !alive[index] { continue }
		matches := false
		switch group {
		case 0: matches = unit.kind == 76 || unit.kind == 77
		case 1: matches = unit.kind == 82 || unit.kind == 83
		case 2: matches = unit.kind == 66 || unit.kind == 67
		case 3: matches = unit.kind == 68 || unit.kind == 69
		case 4: matches = unit.kind == 78 || unit.kind == 79
		}
		if matches { return true }
	}
	return false
}

// These cases port the non-null callbacks in 008c0428. The native per-player
// variant byte at 00918c6c is effect row 7, independently of PUD SIDE.
// The legacy saved flag also remains supported. The upgrade word is
// initialized to native 0x4020; its 0x100000 prerequisite remains clear until
// a recovered scenario or research path sets it.
native_training_prerequisites_met :: proc(world: ^Pud, alive: []bool, producer: int, item: u8) -> bool {
	if producer < 0 || producer >= len(world.units) { return false }
	unit := world.units[producer]
	producer_kind, supported := native_training_producer(item)
	if !supported || native_training_producer_base(unit.kind) != producer_kind { return false }
	owner := int(unit.owner)
	if owner < 0 || owner >= len(world.player_resources) { return false }
	upgrade_on := (world.player_upgrade_flags[owner] & 0x100000) != 0
	native_variant := native_ranged_training_enabled(world,owner)
	switch item {
	case 0, 1, 2, 3, 10, 11, 26, 27, 30, 31, 42, 43:
		return true // 004a1f70
	case 4, 5:
		return native_player_has_building_group(world, alive, owner, 1) && native_player_has_building_group(world, alive, owner, 0) // 004ac6c0
	case 6, 7:
		return native_player_has_building_group(world, alive, owner, 1) && native_player_has_building_group(world, alive, owner, 2) && !upgrade_on // 004ac6f0
	case 8:
		return native_player_has_building_group(world, alive, owner, 0) && !native_variant // 004ac770
	case 9:
		return native_player_has_building_group(world, alive, owner, 0) && !native_variant // 004ac770
	case 12, 13:
		return native_player_has_building_group(world, alive, owner, 1) && native_player_has_building_group(world, alive, owner, 2) && upgrade_on // 004ac730
	case 14, 15, 38, 39:
		return native_player_has_building_group(world, alive, owner, 3) // 004ac7d0
	case 18:
		return native_player_has_building_group(world, alive, owner, 0) && native_variant // 004ac7a0
	case 19:
		return native_player_has_building_group(world, alive, owner, 0) && native_variant // 004ac7a0
	case 28, 29, 32, 33:
		return native_player_has_building_group(world, alive, owner, 4) // 004ac7f0
	case 40, 41:
		return native_player_has_building_group(world, alive, owner, 0) && native_player_has_building_group(world, alive, owner, 3) // 004ac810
	}
	return false
}

native_training_choices_for_producer :: proc(world: ^Pud, alive: []bool, construction: []Construction_State, producer: int) -> ([58]u8, int) {
	items := [58]u8{}
	if producer < 0 || producer >= len(world.units) { return items, 0 }
	if producer < len(alive) && !alive[producer] { return items, 0 }
	if producer < len(construction) && construction[producer].active && !construction[producer].complete { return items, 0 }
	candidates, candidate_count := native_training_choices(world.units[producer].kind)
	count := 0
	for raw_index in 0..<candidate_count {
		item := candidates[raw_index]
		if native_training_prerequisites_met(world, alive, producer, item) && native_training_scenario_allowed(world,producer,item) {
			items[count] = item
			count += 1
		}
	}
	return items, count
}

native_training_duration :: proc(assets: ^Unit_Assets, item: u8) -> int {
	if int(item) >= len(assets.rules) { return 0 }
	// 004ac610 loads the unitdata rate and 004ad250 uses twice that value as
	// the production progress limit.
	return max(1, assets.rules[item].construction_rate) * 2
}

// One visit to 004ad250. Reaching the limit displays full progress; completion
// happens on the following visit. Fast mode is retained for native comparisons;
// the current game has no connected fast-production cheat.
native_production_visit :: proc(progress, duration: int, fast: bool = false) -> (int, bool, u8) {
	if progress >= duration { return 0, true, 0 }
	step := min(10, duration-progress) if fast else 1
	next := progress+step
	return next, false, u8(next*255/duration)
}

start_training_order :: proc(world: ^Pud, assets: ^Unit_Assets, orders: []Training_Order, alive: []bool, construction: []Construction_State, producer: int, item: u8, research: []Research_Order = nil,food:Native_Food_Count={used=-1}) -> bool {
    if producer>=0 && producer<len(research) && research[producer].active {return false}
	if producer < 0 || producer >= len(world.units) || producer >= len(orders) { return false }
	if producer < len(alive) && !alive[producer] { return false }
	if producer < len(construction) && construction[producer].active && !construction[producer].complete { return false }
	if int(item) >= len(assets.rules) || orders[producer].active { return false }
	if !native_training_prerequisites_met(world, alive, producer, item) || !native_training_scenario_allowed(world,producer,item) { return false }
	rule := assets.rules[item]
	owner := int(world.units[producer].owner)
	if owner < 0 || owner >= len(world.player_resources) {return false}
 available:=food
 if available.used<0 {available=native_food_for_units(world,assets,alive,construction,owner)}
 if !native_training_food_allowed(item,available) || !native_player_can_afford(world.player_resources[owner], rule) {return false}
	native_player_pay_building_cost(&world.player_resources[owner], rule)
	orders[producer] = Training_Order{item=item, duration=native_training_duration(assets, item), active=true}
	return true
}

training_spawn_tile_clear :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, item: u8, x, y: int) -> bool {
	if int(item) >= len(assets.rules) { return false }
	w, h := unit_footprint(assets, item)
	if x < 0 || y < 0 || x+w > world.width || y+h > world.height { return false }
	mask := unit_movement_mask(assets, Placed_Unit{kind=item})
	if len(world.terrain_flags) == world.width*world.height && mask != 0 {
		for fy in 0..<h { for fx in 0..<w {
			if world.terrain_flags[(y+fy)*world.width+x+fx]&mask != 0 { return false }
		} }
	}
	for unit, index in world.units {
		if index < len(alive) && !alive[index] { continue }
		ow, oh := unit_footprint(assets, unit.kind)
		ux, uy := int(unit.x), int(unit.y)
		if index < len(motions) { ux, uy = motion_tile_anchor(motions[index], unit, assets) }
		if x < ux+ow && x+w > ux && y < uy+oh && y+h > uy { return false }
	}
	return true
}

find_training_spawn_tile :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, producer: int, item: u8) -> (int, int, bool) {
	if producer < 0 || producer >= len(world.units) || int(item) >= len(assets.rules) { return 0, 0, false }
	unit := world.units[producer]
	// 004acb00 passes the building's tile and footprint to 004edfa0.
	// The spiral encloses that footprint and tests candidates using the product's class.
	x, y := int(unit.x), int(unit.y)
	w, h := unit_footprint(assets, unit.kind)
	return native_builder_reposition_tile(world, assets, assets.rules[item].movement_class,
		x, y, x, y, w, h, producer, motions, alive)
}

insert_training_draw_order :: proc(order: []int, count: ^int, motions: []Native_Motion, unit: int) {
	if unit < 0 || unit >= len(order) || unit >= len(motions) || count^ >= len(order) { return }
	insert_at := count^
	key := native_draw_y_key(motions[unit])
	for i in 0..<count^ {
		if key <= native_draw_y_key(motions[order[i]]) { insert_at = i; break }
	}
	for i := count^; i > insert_at; i -= 1 { order[i] = order[i-1] }
	order[insert_at] = unit
	count^ += 1
}

spawn_trained_unit :: proc(world: ^Pud, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, hit_points: ^[]int, move_orders: ^[]Move_Order, attacks: ^[]Attack_Order, construction: ^[]Construction_State, build_orders: ^[]Build_Order, harvest_orders: ^[]Harvest_Order, gold_mine_stock: ^[]int, training_orders: ^[]Training_Order, render_order: ^[]int, render_order_count: ^int, producer: int, item: u8) -> bool {
	x, y, found := find_training_spawn_tile(world, assets, motions^, alive^, producer, item)
	if !found { return false }
	owner := world.units[producer].owner
	created_unit := Placed_Unit{x=u16(x), y=u16(y), kind=item, owner=owner}
	world.units = append_value(Placed_Unit, world.units, created_unit)
	_ = native_ai_unit_kind_count_apply_unit(world,created_unit,1)
	_ = native_ai_condition_counter_apply_unit(world,assets,created_unit,1)
	motions^ = append_value(Native_Motion, motions^, initialize_unit_motion(assets, world.units[len(world.units)-1]))
	alive^ = append_value(bool, alive^, true)
	hit_points^ = append_value(int, hit_points^, max(1, assets.rules[item].max_hp))
	move_orders^ = append_value(Move_Order, move_orders^, Move_Order{})
	attacks^ = append_value(Attack_Order, attacks^, Attack_Order{})
	construction^ = append_value(Construction_State, construction^, Construction_State{})
	build_orders^ = append_value(Build_Order, build_orders^, Build_Order{})
	harvest_orders^ = append_value(Harvest_Order, harvest_orders^, Harvest_Order{})
	gold_mine_stock^ = append_value(int, gold_mine_stock^, 0)
	training_orders^ = append_value(Training_Order, training_orders^, Training_Order{})
	render_order^ = append_value(int, render_order^, 0)
	new_unit := len(world.units)-1
	insert_training_draw_order(render_order^, render_order_count, motions^, new_unit)
	return true
}

advance_training_orders :: proc(world: ^Pud, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, hit_points: ^[]int, move_orders: ^[]Move_Order, attacks: ^[]Attack_Order, construction: ^[]Construction_State, build_orders: ^[]Build_Order, harvest_orders: ^[]Harvest_Order, gold_mine_stock: ^[]int, training_orders: ^[]Training_Order, render_order: ^[]int, render_order_count: ^int, visits: []bool = nil) {
	for producer in 0..<len(training_orders^) {
		visited := visits == nil || producer < len(visits) && visits[producer]
		advance_training_order(world, assets, motions, alive, hit_points, move_orders, attacks, construction, build_orders, harvest_orders, gold_mine_stock, training_orders, render_order, render_order_count, producer, visited)
	}
}

advance_training_order :: proc(world: ^Pud, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, hit_points: ^[]int, move_orders: ^[]Move_Order, attacks: ^[]Attack_Order, construction: ^[]Construction_State, build_orders: ^[]Build_Order, harvest_orders: ^[]Harvest_Order, gold_mine_stock: ^[]int, training_orders: ^[]Training_Order, render_order: ^[]int, render_order_count: ^int, producer: int, visited: bool) {
	order := training_orders^[producer]
	if !order.active { return }
	if producer >= len(world.units) || producer >= len(alive^) || !alive^[producer] {
		if producer < len(world.units) {
			owner := int(world.units[producer].owner)
			if owner >= 0 && owner < len(world.player_resources) && int(order.item) < len(assets.rules) {
				rule := assets.rules[order.item]
				world.player_resources[owner].gold += rule.gold_cost
				world.player_resources[owner].lumber += rule.lumber_cost
				world.player_resources[owner].oil += rule.oil_cost
			}
		}
		training_orders^[producer] = {}
		return
	}
	if !visited {return}
	next, completed, _ := native_production_visit(order.progress, order.duration)
	order.progress = next
	training_orders^[producer] = order
	if !completed { return }
	item := order.item
	training_orders^[producer] = {}
	if spawn_trained_unit(world, assets, motions, alive, hit_points, move_orders, attacks, construction, build_orders, harvest_orders, gold_mine_stock, training_orders, render_order, render_order_count, producer, item) {
		fmt.printf("Building #%d completed unit #%d (kind %d).\n", producer, len(world.units)-1, item)
	} else {
		owner := int(world.units[producer].owner)
		rule := assets.rules[item]
		world.player_resources[owner].gold += rule.gold_cost
		world.player_resources[owner].lumber += rule.lumber_cost
		world.player_resources[owner].oil += rule.oil_cost
		fmt.printf("Training cancelled at building #%d: no legal tile for kind %d; cost refunded.\n", producer, item)
	}
}
