package warcraft2

import "core:fmt"

// This is a conservative viewer-side economy loop for offline computer slots.
// The native profile scheduler and combat dispatch are reconstructed separately;
// exact strategic production/building policy has not yet been recovered.

AI_ECONOMY_INTERVAL :: 20
AI_ECONOMY_GOLD_TARGET :: 1000
AI_ECONOMY_LUMBER_TARGET :: 500
AI_ECONOMY_WORKER_TARGET :: 8
AI_ECONOMY_MIN_BUILDERS :: 2

native_ai_economy_resource_score :: proc(resources: Player_Resources, gold_workers, lumber_workers: int, gold_available, lumber_available: bool) -> Harvest_Source {
	gold_need := max(0, AI_ECONOMY_GOLD_TARGET-resources.gold)
	lumber_need := max(0, AI_ECONOMY_LUMBER_TARGET-resources.lumber)
	gold_score := 0
	lumber_score := 0
	if gold_available { gold_score = gold_need/(gold_workers+1) }
	if lumber_available { lumber_score = lumber_need/(lumber_workers+1) }
	if gold_score == 0 && lumber_score == 0 { return .Gold }
	if lumber_score > gold_score { return .Lumber }
	return .Gold
}

native_ai_player_has_depot :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, owner: u8, gold: bool) -> bool {
	for unit,index in world.units {
		if unit.owner != owner || index < len(alive) && !alive[index] || int(unit.kind) >= len(assets.rules) { continue }
		flags := assets.rules[unit.kind].flags
		if gold && flags&0x1000 != 0 || !gold && flags&0x41000 != 0 { return true }
	}
	return false
}

native_ai_assign_gold_to_worker :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, gold_mine_stock: []int, worker: int) -> bool {
	if worker < 0 || worker >= len(world.units) || worker >= len(motions) || worker >= len(alive) || worker >= len(orders) || worker >= len(attacks) || worker >= len(build_orders) || worker >= len(harvest_orders) { return false }
	if !alive[worker] || (world.units[worker].kind != 2 && world.units[worker].kind != 3) || build_orders[worker].active { return false }
	if int(world.units[worker].owner) >= len(world.player_resources) || !native_ai_player_has_depot(world,assets,alive,world.units[worker].owner,true) { return false }
	candidate_mines: [8]int
	candidate_distances: [8]int
	for &distance in candidate_distances { distance = int(0x7fffffff) }
	worker_x,worker_y := motion_tile_anchor(motions[worker],world.units[worker],assets)
	for mine,index in world.units {
		if mine.kind != 92 || index >= len(alive) || !alive[index] || index >= len(gold_mine_stock) || gold_mine_stock[index] <= 0 { continue }
		distance := abs(int(mine.x)-worker_x)+abs(int(mine.y)-worker_y)
		for slot in 0..<len(candidate_mines) {
			if distance >= candidate_distances[slot] { continue }
			for shift := len(candidate_mines)-1; shift > slot; shift -= 1 { candidate_mines[shift] = candidate_mines[shift-1]; candidate_distances[shift] = candidate_distances[shift-1] }
			candidate_mines[slot],candidate_distances[slot] = index,distance
			break
		}
	}
	for slot in 0..<len(candidate_mines) {
		if candidate_distances[slot] == int(0x7fffffff) { break }
		if start_gold_harvest_order(world,assets,motions,alive,gold_mine_stock,orders,attacks,build_orders,harvest_orders,worker,candidate_mines[slot]) { return true }
	}
	return false
}

native_ai_assign_lumber_to_worker :: proc(world: ^Pud, table: Native_Tree_Table, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, worker: int) -> bool {
	if worker < 0 || worker >= len(world.units) || worker >= len(motions) || worker >= len(alive) || worker >= len(orders) || worker >= len(attacks) || worker >= len(build_orders) || worker >= len(harvest_orders) { return false }
	if !alive[worker] || (world.units[worker].kind != 2 && world.units[worker].kind != 3) || build_orders[worker].active { return false }
	if int(world.units[worker].owner) >= len(world.player_resources) || !native_ai_player_has_depot(world,assets,alive,world.units[worker].owner,false) { return false }
	worker_x,worker_y := motion_tile_anchor(motions[worker],world.units[worker],assets)
	candidate_x,candidate_y: [8]int
	candidate_distances: [8]int
	for &distance in candidate_distances { distance = int(0x7fffffff) }
	for y in 0..<world.height {
		for x in 0..<world.width {
			if !native_forest_cell(world,table,x,y) { continue }
			distance := abs(x-worker_x)+abs(y-worker_y)
			for slot in 0..<len(candidate_x) {
				if distance >= candidate_distances[slot] { continue }
				for shift := len(candidate_x)-1; shift > slot; shift -= 1 { candidate_x[shift] = candidate_x[shift-1]; candidate_y[shift] = candidate_y[shift-1]; candidate_distances[shift] = candidate_distances[shift-1] }
				candidate_x[slot],candidate_y[slot],candidate_distances[slot] = x,y,distance
				break
			}
		}
	}
	for slot in 0..<len(candidate_x) {
		if candidate_distances[slot] == int(0x7fffffff) { break }
		if start_lumber_harvest_order(world,table,assets,motions,alive,orders,attacks,build_orders,harvest_orders,worker,candidate_x[slot],candidate_y[slot]) { return true }
	}
	return false
}

native_ai_building_exists :: proc(world: ^Pud, alive: []bool, owner: int, kind: u8) -> bool {
	for unit,index in world.units {
		if int(unit.owner) == owner && unit.kind == kind && (index >= len(alive) || alive[index]) { return true }
	}
	return false
}

native_ai_next_core_building :: proc(world: ^Pud, alive: []bool, owner: int, worker_kind: u8) -> u8 {
	if worker_kind == 2 {
		kinds := [3]u8{60,76,82}
		for kind in kinds { if !native_ai_building_exists(world,alive,owner,kind) { return kind } }
	} else if worker_kind == 3 {
		kinds := [3]u8{61,77,83}
		for kind in kinds { if !native_ai_building_exists(world,alive,owner,kind) { return kind } }
	}
	return 0
}

// 004daf3f: the original counts each pending farm as four future food,
// requests another at three or fewer free slots, and stops at capacity 200.
// Its counters and arithmetic are 16-bit. Enhanced capacity is capped first.
native_ai_farm_food_needed :: proc(food: Native_Food_Count, pending: int, enhanced: bool = true) -> bool {
    capacity := min(food.capacity, 200) if enhanced else food.capacity
    if capacity < 0 || capacity >= 200 || food.used < 0 || pending < 0 { return false }
    future := (capacity + (pending*4)) & 0xffff
    demand := (food.used + 3) & 0xffff
    return future <= demand
}

native_ai_pending_farms :: proc(world: ^Pud, alive: []bool, construction: []Construction_State, build_orders: []Build_Order, owner: int, kind: u8) -> int {
    pending := 0
    for unit, index in world.units {
        if int(unit.owner) != owner { continue }
        if unit.kind == kind && (index >= len(alive) || alive[index]) && index < len(construction) && construction[index].active && !construction[index].complete { pending += 1 }
        if index < len(build_orders) && build_orders[index].active && build_orders[index].kind == kind && build_orders[index].building < 0 { pending += 1 }
    }
    return pending
}

native_ai_try_build_core :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, worker: int, kind: u8) -> bool {
	if worker < 0 || worker >= len(world.units) || worker >= len(build_orders) || int(kind) >= len(assets.rules) { return false }
	owner := int(world.units[worker].owner)
	if owner < 0 || owner >= len(world.player_resources) || !native_player_can_afford(world.player_resources[owner],assets.rules[kind]) { return false }
	base_x,base_y,base_found := -1,-1,false
	for unit,index in world.units {
		if int(unit.owner) != owner || index < len(alive) && !alive[index] { continue }
		if unit.kind == 74 || unit.kind == 75 {
			base_x,base_y,base_found = int(unit.x),int(unit.y),true
			break
		}
	}
	if !base_found { return false }
	for radius in 2..=12 {
		for dy in -radius..=radius {
			for dx in -radius..=radius {
				if max(abs(dx),abs(dy)) != radius { continue }
				x,y := base_x+dx,base_y+dy
				if !building_placement_clear(world,assets,motions,alive,kind,x,y,world.units[worker].kind) || build_site_reserved(assets,build_orders,kind,x,y,worker) { continue }
				if start_build_order(world,assets,motions,alive,orders,attacks,build_orders,worker,kind,x,y) {
					fmt.printf("Offline AI player %d ordered worker #%d to build kind %d.\n",owner,worker,kind)
					return true
				}
			}
		}
	}
	return false
}

native_ai_start_cheapest_research :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, construction: []Construction_State, training_orders: []Training_Order, research_orders: []Research_Order, player: int) -> bool {
	if player < 0 || player >= len(world.player_resources) { return false }
	best_producer,best_item,best_cost := -1,u8(0),int(0x7fffffff)
	for unit,producer in world.units {
		if int(unit.owner) != player || producer >= len(research_orders) || research_orders[producer].active || producer < len(training_orders) && training_orders[producer].active { continue }
		choices,count := native_research_choices_for_building(world,assets,alive,construction,producer)
		for choice_index in 0..<count {
			item := choices[choice_index]
			if int(item) >= len(assets.upgrades) { continue }
			rule := assets.upgrades[item]
			if !native_research_can_afford(world.player_resources[player],rule) { continue }
			cost := rule.gold_cost+rule.lumber_cost+rule.oil_cost
			if cost < best_cost { best_producer,best_item,best_cost = producer,item,cost }
		}
	}
	if best_producer < 0 { return false }
	started := start_research_order(world,assets,research_orders,training_orders,alive,construction,best_producer,best_item)
	if started { fmt.printf("Offline AI player %d started research %d at building #%d.\n",player,best_item,best_producer) }
	return started
}

native_ai_economy_step :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, construction: []Construction_State, build_orders: []Build_Order, harvest_orders: []Harvest_Order, training_orders: []Training_Order, research_orders: []Research_Order, gold_mine_stock: []int, tree_table: Native_Tree_Table, tree_table_ok: bool, statuses: [16]u8,food_context:^Match_State=nil) -> int {
	issued := 0
	for player in 0..<8 {
		if statuses[player] != 1 { continue }
        food:=native_food_for_units(world,assets,alive,construction,player,food_context)
		worker_count,gold_workers,lumber_workers,queued_workers := 0,0,0,0
		for unit,index in world.units {
			if int(unit.owner) != player || index >= len(alive) || !alive[index] { continue }
			if unit.kind == 2 || unit.kind == 3 { worker_count += 1 }
			if index < len(harvest_orders) && harvest_orders[index].active {
				if harvest_orders[index].source == .Gold { gold_workers += 1 }
				else if harvest_orders[index].source == .Lumber { lumber_workers += 1 }
			}
			if index < len(training_orders) && training_orders[index].active && (training_orders[index].item == 2 || training_orders[index].item == 3) { queued_workers += 1 }
		}
		build_in_progress,build_payment_pending := false,false
		for unit,index in world.units {
			if int(unit.owner) != player || index >= len(build_orders) || !build_orders[index].active { continue }
			build_in_progress = true
			if build_orders[index].building < 0 { build_payment_pending = true }
		}
		worker_kind := u8(0)
		for unit,index in world.units {
			if int(unit.owner) == player && index < len(alive) && alive[index] && (unit.kind == 2 || unit.kind == 3) { worker_kind = unit.kind; break }
		}
		core_goal := native_ai_next_core_building(world,alive,player,worker_kind)
		if worker_kind == 2 || worker_kind == 3 {
			farm_kind := u8(58) if worker_kind == 2 else u8(59)
			pending := native_ai_pending_farms(world,alive,construction,build_orders,player,farm_kind)
			if native_ai_farm_food_needed(food,pending) { core_goal = farm_kind }
		}

		// Keep a small worker force available before selecting other products.
		worker_target := AI_ECONOMY_WORKER_TARGET
		if core_goal != 0 { worker_target = AI_ECONOMY_MIN_BUILDERS }
		if !build_payment_pending && worker_count+queued_workers < worker_target {
			for unit,index in world.units {
				if int(unit.owner) != player || (unit.kind != 74 && unit.kind != 75) || index >= len(alive) || !alive[index] || index >= len(training_orders) || training_orders[index].active { continue }
				item := u8(2)
				if unit.kind == 75 { item = 3 }
				if int(item) >= len(assets.rules) || !native_player_can_afford(world.player_resources[player],assets.rules[item]) { continue }
				if _,_,spawn_ok := find_training_spawn_tile(world,assets,motions,alive,index,item); !spawn_ok { continue }
				if start_training_order(world,assets,training_orders,alive,construction,index,item,research_orders,food) { issued += 1; break }
			}
		}

		// Existing production buildings train their cheapest currently eligible
		// affordable unit while idle, allowing profile-dispatched forces to grow.
		trained := false
		for unit,index in world.units {
			if core_goal != 0 || build_payment_pending || worker_count < AI_ECONOMY_MIN_BUILDERS || trained || int(unit.owner) != player || unit.kind == 74 || unit.kind == 75 || index >= len(alive) || !alive[index] || index >= len(training_orders) || training_orders[index].active { continue }
			choices,count := native_training_choices_for_producer(world,alive,construction,index)
			best_item,best_cost := u8(0),int(0x7fffffff)
			for choice_index in 0..<count {
				item := choices[choice_index]
				if item == 2 || item == 3 || int(item) >= len(assets.rules) { continue }
				rule := assets.rules[item]
				if !native_player_can_afford(world.player_resources[player],rule) { continue }
				cost := rule.gold_cost+rule.lumber_cost+rule.oil_cost
				if cost < best_cost { best_item,best_cost = item,cost }
			}
			if best_cost == int(0x7fffffff) { continue }
			if _,_,spawn_ok := find_training_spawn_tile(world,assets,motions,alive,index,best_item); !spawn_ok { continue }
			if start_training_order(world,assets,training_orders,alive,construction,index,best_item,research_orders,food) { issued += 1; trained = true }
		}

		// Add basic production and resource infrastructure one building at a time.
		// The missing-building order follows the viewer's native placement, routing,
		// cost, and construction code; its strategic priority is still provisional.
		if core_goal != 0 && !build_in_progress && worker_count >= AI_ECONOMY_MIN_BUILDERS {
			for unit,index in world.units {
				if int(unit.owner) != player || (unit.kind != 2 && unit.kind != 3) || index >= len(alive) || !alive[index] || index >= len(orders) || index >= len(attacks) || index >= len(build_orders) || index >= len(harvest_orders) { continue }
				if orders[index].active || attacks[index].active || build_orders[index].active || harvest_orders[index].active { continue }
				if native_ai_try_build_core(world,assets,motions,alive,orders,attacks,build_orders,index,core_goal) { issued += 1; break }
			}
		} else if core_goal == 0 && !build_payment_pending && native_ai_start_cheapest_research(world,assets,alive,construction,training_orders,research_orders,player) {
			issued += 1
		}

		// Assign at most one idle worker per player per economy pass. Route and
		// harvesting execution remain shared with the manual order implementation.
		gold_available := native_ai_player_has_depot(world,assets,alive,u8(player),true)
		lumber_available := tree_table_ok && native_ai_player_has_depot(world,assets,alive,u8(player),false)
		if gold_available {
			gold_available = false
			for mine,index in world.units { if mine.kind == 92 && index < len(alive) && alive[index] && index < len(gold_mine_stock) && gold_mine_stock[index] > 0 { gold_available = true; break }; gold_available = false }
		}
		if lumber_available {
			lumber_available = false
			for y in 0..<world.height { for x in 0..<world.width { if native_forest_cell(world,tree_table,x,y) { lumber_available = true; break } }; if lumber_available { break } }
		}
		if (world.player_resources[player].gold >= AI_ECONOMY_GOLD_TARGET || !gold_available) && (world.player_resources[player].lumber >= AI_ECONOMY_LUMBER_TARGET || !lumber_available) { continue }
		source := native_ai_economy_resource_score(world.player_resources[player],gold_workers,lumber_workers,gold_available,lumber_available)
		worker_ordered := false
		for unit,index in world.units {
			if int(unit.owner) != player || (unit.kind != 2 && unit.kind != 3) || index >= len(alive) || !alive[index] || index >= len(orders) || index >= len(attacks) || index >= len(build_orders) || index >= len(harvest_orders) { continue }
			if orders[index].active || attacks[index].active || build_orders[index].active || harvest_orders[index].active { continue }
			if source == .Gold {
				worker_ordered = native_ai_assign_gold_to_worker(world,assets,motions,alive,orders,attacks,build_orders,harvest_orders,gold_mine_stock,index)
				if !worker_ordered && lumber_available { worker_ordered = native_ai_assign_lumber_to_worker(world,tree_table,assets,motions,alive,orders,attacks,build_orders,harvest_orders,index) }
			} else {
				worker_ordered = native_ai_assign_lumber_to_worker(world,tree_table,assets,motions,alive,orders,attacks,build_orders,harvest_orders,index)
				if !worker_ordered && gold_available { worker_ordered = native_ai_assign_gold_to_worker(world,assets,motions,alive,orders,attacks,build_orders,harvest_orders,gold_mine_stock,index) }
			}
			if worker_ordered { issued += 1; break }
		}
	}
	return issued
}
