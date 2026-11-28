package warcraft2

import "core:fmt"
import "core:os"

// Native_Harvest_Bonuses correspond to the per-player tables read by
// 004c96a0. Their underlying upgrade names are not recovered yet.
Native_Harvest_Bonuses :: struct {
	oil_bonus, gold_bonus, gold_secondary_bonus, lumber_bonus: bool,
	resource_callback_gate: bool,
}

Harvest_Phase :: enum u8 { To_Mine, Mining, To_Depot, Wait_Depot, Returning, Entering_Mine, Entering_Depot, Depositing, Exiting_Depot }
Harvest_Source :: enum u8 { Gold, Lumber, Oil }
Harvest_Order :: struct { mine,depot,work_ticks,wait_ticks: int, cargo_flags: u8, phase: Harvest_Phase, source: Harvest_Source, active,return_only,repair: bool, repair_target: int, route_blocked,inside_mine:bool, exit_wait:u8, oil_route_pending:bool,oil_goal_x,oil_goal_y:i16, native_lumber,native_repair,repair_stop:bool }
Native_Tree_Table :: struct { tile_base, columns, rows: int, entries: []u16, cv4:[]u8, era:int }
// 004c9820 enters order 0x1a with sequence timer 0x96; 004eea80
// advances the unit sequence once per simulation update.
GOLD_MINE_WORK_TICKS :: 150
TREE_CHOP_WORK_TICKS :: 50
OIL_PLATFORM_WORK_TICKS :: 150

TREE_TILESET_FOLDER := [4]string{"Forest", "Iceland", "Swamp", "XSwamp"}
TREE_TILESET_NAME := [4]string{"forest","iceland","swamp","xswamp"}
TREE_TILESET_PREFIX := [4]string{"nf", "ni", "ns", "nx"}

// The native tree table maps a forest MTXM tile through successive stump
// stages. Its base follows the wall tile range by sixteen entries.
load_native_tree_table :: proc(data_dir: string, era: int) -> (table: Native_Tree_Table, ok: bool) {
	if era < 0 || era >= len(TREE_TILESET_FOLDER) { return {}, false }
	folder, prefix := TREE_TILESET_FOLDER[era], TREE_TILESET_PREFIX[era]
	wall_path := fmt.tprintf("%s/Art/bgs/%s/%s_wall.bin", data_dir, folder, prefix)
	tree_path := fmt.tprintf("%s/Art/bgs/%s/%s_tree.bin", data_dir, folder, prefix)
	wall, wall_err := os.read_entire_file(wall_path, context.allocator)
	if wall_err != nil { fmt.eprintln("Cannot read tree wall table:", wall_path); return {}, false }
	defer delete(wall)
	tree, tree_err := os.read_entire_file(tree_path, context.allocator)
	if tree_err != nil { fmt.eprintln("Cannot read tree transition table:", tree_path); return {}, false }
	defer delete(tree)
	if len(wall) < 4 || len(tree) < 4 { fmt.eprintln("Tree transition data is truncated for era", era); return {}, false }
	columns, rows := int(u16le(tree, 0)), int(u16le(tree, 2))
	if columns != 10 || rows < 2 || len(tree) != 4+columns*rows*2 {
		fmt.eprintln("Tree transition table has an invalid layout for era", era)
		return {}, false
	}
	tile_base := int(u16le(wall, 2))-1+16
	entries := make([]u16, columns*rows, context.allocator)
	for &entry, index in entries { entry = u16le(tree, 4+index*2) }
	cv4,cv4_err:=os.read_entire_file(fmt.tprintf("%s/Art/bgs/%s/%s.cv4",data_dir,folder,TREE_TILESET_NAME[era]),context.allocator)
    if cv4_err!=nil || len(cv4)==0 || len(cv4)%42!=0 {delete(entries);delete(cv4);return {},false}
    return Native_Tree_Table{tile_base=tile_base,columns=columns,rows=rows,entries=entries,cv4=cv4,era=era}, true
}

destroy_native_tree_table :: proc(table: ^Native_Tree_Table) {
	delete(table.entries)
    delete(table.cv4)
	table^ = {}
}

native_tree_tile_index :: proc(table:Native_Tree_Table,tile:u16) -> int {
 if tile&NATIVE_TERRAIN_TILE_TAG!=0 {return int(tile&0x7ff)}
 if len(table.cv4)>0 {return native_terrain_tile_index(table.era,table.cv4,tile)}
 return int(tile&0x7ff)
}

native_forest_cell :: proc(world: ^Pud, table: Native_Tree_Table, x, y: int) -> bool {
	if x < 0 || y < 0 || x >= world.width || y >= world.height { return false }
	index := y*world.width+x
	if index >= len(world.tiles) || index >= len(world.terrain_flags) || world.terrain_flags[index]&0x80 == 0 { return false }
	tile := native_tree_tile_index(table,world.tiles[index])
	return tile >= table.tile_base && tile < table.tile_base+table.rows-1
}

// Ports the table lookup in 004eb400. Grid position selects one of the nine
// neighbor-specific transitions, and the high nibble marks cleared forest.
native_tree_advance :: proc(table: Native_Tree_Table, tile: u16, grid_position: int) -> (next_tile: u16, cleared, advanced: bool) {
	next_tile = tile
	if grid_position < 0 || grid_position >= table.columns { return tile, false, false }
	row := int(tile&0x7ff)-table.tile_base+1
	if row < 1 || row >= table.rows { return tile, false, false }
	row_index := row*table.columns
	if table.entries[row_index]&0xf000 != 0 { return tile, false, false }
	transition := table.entries[row_index+grid_position]
	low := int(transition&0x0fff)
	if low == 0 { return tile, false, false }
	new_tile := table.tile_base+low-1
	if new_tile < 0 || new_tile > 0x7ff { return tile, false, false }
	return u16(new_tile), transition&0xf000 != 0, true
}

// 004eb040 uses the worker's ground region and the same 1..9 stencil.
// Older isolated fixtures without REGM retain their forest-flag predicate.
native_chop_tree_patch :: proc(world: ^Pud, table: Native_Tree_Table, center_x, center_y: int, worker_x:int=-1,worker_y:int=-1) -> int {
 changed:=0
 region:u16=0x4000
 has_regions:=len(world.region_ids)==world.width*world.height
 if has_regions && worker_x>=0 && worker_y>=0 && worker_x<world.width && worker_y<world.height {region=world.region_ids[worker_y*world.width+worker_x]}
 for dy in -1..=1 {for dx in -1..=1 {
  x,y:=center_x+dx,center_y+dy
  if x<0 || y<0 || x>=world.width || y>=world.height {continue}
  index:=y*world.width+x
  if has_regions {prior:=world.region_ids[index];if prior!=0xfffe && prior!=0xfffc {continue}}
  else if !native_forest_cell(world,table,x,y) {continue}
  tile,cleared,advanced:=native_tree_advance(table,u16(native_tree_tile_index(table,world.tiles[index])),1+(dy+1)*3+dx+1)
  if !advanced {continue}
  world.tiles[index]=NATIVE_TERRAIN_TILE_TAG|tile if len(table.cv4)>0 || world.tiles[index]&NATIVE_TERRAIN_TILE_TAG!=0 else tile
  if cleared {
   world.terrain_flags[index]&=0xff7f
   if has_regions {world.region_ids[index]=region;native_terrain_merge_regions(world,x,y,region)}
  }
  changed+=1
 }}
 return changed
}

// 004d1d60 stores the mine's PUD amount in +0x82 as amount*25, using 120
// when the low PUD byte is zero. Each successful worker action consumes one.
native_gold_mine_stock :: proc(pud_value: u16) -> int {
	amount := int(pud_value&0xff)
	if amount == 0 { amount = 120 }
	return amount*25
}

native_gold_mine_extract :: proc(stock: ^int) -> bool {
	if stock^ <= 0 { return false }
	stock^ -= 1
	return true
}

// 004ee6a0 clears an exhausted mine from each contained worker and sets its
// sequence timer to one, prompting existing workers to leave on their next
// update rather than waiting out the usual mining delay.
native_gold_release_depleted_workers :: proc(orders: []Harvest_Order, mine: int) {
	for &order in orders {
		if order.active && order.source==.Gold && order.phase==.Mining && order.mine==mine && order.cargo_flags&0xa0==0xa0 {order.work_ticks=0}
	}
}

native_oil_release_depleted_tankers :: proc(orders: []Harvest_Order, platform: int) {
	for &order in orders {
		if order.active && order.source==.Oil && order.phase==.Mining && order.mine==platform && order.cargo_flags&0x20!=0 {order.work_ticks=0}
	}
}

// The original stores both gold and oil-site stock in the same entity field
// (+0x82); the match's stock array mirrors that shared field.
native_oil_reserve :: proc(stock: ^[]int, alive: []bool, platform: int) -> bool {
	if stock==nil {return true} // Older isolated tests do not model site stock.
	if platform<0 || platform>=len(stock^) || platform>=len(alive) || stock^[platform]<=0 {return false}
	stock^[platform]-=1
	if stock^[platform]==0 {alive[platform]=false}
	return true
}

native_oil_transfer_patch :: proc(alive: []bool, stock: []int, patch, platform: int) -> bool {
	if patch<0 || platform<0 || patch>=len(alive) || patch>=len(stock) || platform>=len(stock) || !alive[patch] {return false}
	stock[platform]=stock[patch]
	stock[patch]=0
	alive[patch]=false
	return true
}

// native_harvest_deposit ports 004c96a0's resource-bank update and cargo-flag
// cleanup. Cargo bit 7 means gold, bit 6 means lumber, and bit 5 marks cargo
// produced by the harvest path. Unit rule bit 3 identifies the oil carrier.
native_harvest_deposit :: proc(resources: ^Player_Resources, cargo_flags: u8, worker_rule_flags: u32, depot_rule_flags: u32, bonuses: Native_Harvest_Bonuses) -> (u8, bool) {
	if worker_rule_flags&0x8 != 0 && depot_rule_flags&0x800 == 0 {
		amount := 100
		if bonuses.oil_bonus { amount = 125 }
		resources.oil += amount
		return cargo_flags & 0xdf, true
	}
	if depot_rule_flags&0x41000 == 0 { return cargo_flags, false }

	result_flags := cargo_flags
	gold_cargo := cargo_flags&0x80 != 0
	lumber_cargo := cargo_flags&0x40 != 0
	if bonuses.resource_callback_gate && cargo_flags&0x20 == 0 {
		gold_cargo = false
		lumber_cargo = false
	}
	if depot_rule_flags&0x1000 != 0 { result_flags |= 0x04 }
	if depot_rule_flags&0x1000 != 0 && gold_cargo {
		amount := 100
		if bonuses.gold_bonus { amount = 120 }
		else if bonuses.gold_secondary_bonus { amount = 110 }
		resources.gold += amount
	} else if lumber_cargo {
		amount := 100
		if bonuses.lumber_bonus { amount = 125 }
		resources.lumber += amount
	}
	return result_flags & 0xdf, true
}

// 004c96a0 checks the owning player's active structure counters. The native
// counter pointer table at 008c0b80 maps these four pairs to the respective
// Lumber Mill, Keep, Castle, and Oil Refinery counters.
native_harvest_structure_bonuses :: proc(world: ^Pud, alive: []bool, construction: []Construction_State, owner: u8) -> Native_Harvest_Bonuses {
	bonuses: Native_Harvest_Bonuses
	for unit,index in world.units {
		if unit.owner!=owner || index>=len(alive) || !alive[index] {continue}
		if index<len(construction) && construction[index].active && !construction[index].complete {continue}
		switch unit.kind {
		case 76,77: bonuses.lumber_bonus=true
		case 84,85: bonuses.oil_bonus=true
		case 88,89: bonuses.gold_secondary_bonus=true
		case 90,91: bonuses.gold_bonus=true
		}
	}
	return bonuses
}

// native_worker_cargo_sprite ports the carried-resource branch of 004c95d0.
native_worker_cargo_sprite :: proc(kind, visual_state: u8, unit_rule_flags: u32, cargo_flags: u8) -> (u8, bool) {
	if cargo_flags&0x20 == 0 || visual_state == 4 { return kind, false }
	if unit_rule_flags&0x100 != 0 {
		variant:=u8(0)
		if kind!=2 {variant=1}
		if cargo_flags&0x80 != 0 { return 112 + variant, true }
		return 110 + variant, true
	}
	if unit_rule_flags&0x200 != 0 {
		variant:=u8(0)
		if kind!=0x1a {variant=1}
		return 114 + variant, true
	}
	return kind, false
}

plan_gold_harvest_leg :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, worker,target: int,native_order:u8=0) -> (Move_Order,bool) {
	if target < 0 || target >= len(world.units) || !alive[target] { return {}, false }
    if (native_order==23 || native_order==24) && (native_ground_pursuit_supported(world,assets,motions,worker,target) || native_oil_harvest_route_supported(world,assets,motions,worker,target)) {return native_resource_harvest_route(world,assets,motions,alive,worker,target,native_order,oil_tanker_kind(world.units[worker].kind) || motions[worker].tanker_hold>0)}
	unit := world.units[target]
	return plan_build_approach(world,assets,motions,alive,worker,unit.kind,int(unit.x),int(unit.y))
}

start_gold_harvest_order :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, stock: []int, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, worker,mine: int) -> bool {
    if worker>=0 && worker<len(motions) && motions[worker].mine_entry_stage!=0 {return false}
	if worker < 0 || worker >= len(world.units) || worker >= len(harvest_orders) || worker >= len(orders) || worker >= len(attacks) || worker >= len(alive) || worker >= len(motions) || worker >= len(build_orders) || mine < 0 || mine >= len(world.units) || mine >= len(stock) { return false }
	if (world.units[worker].kind != 2 && world.units[worker].kind != 3) || world.units[mine].kind != 92 || !alive[worker] || !alive[mine] || stock[mine] <= 0 { return false }
	if int(world.units[worker].owner) >= len(world.player_resources) || build_orders[worker].active { return false }
	if harvest_orders[worker].cargo_flags&0x20 != 0 { return false }
	route,reachable := plan_gold_harvest_leg(world,assets,motions,alive,worker,mine,23)
	if !reachable { return false }
	delete(orders[worker].path)
	orders[worker] = route
	attacks[worker] = {}
	harvest_orders[worker] = Harvest_Order{mine=mine,depot=-1,phase=.To_Mine,source=.Gold,active=true}
	return true
}

native_harvest_depot_ready :: proc(construction: []Construction_State, index: int) -> bool {
    return index>=0 && (index>=len(construction) || !construction[index].active || construction[index].complete)
}

find_gold_depot_route :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, worker: int, construction: []Construction_State = nil, cargo:u8=0xa0) -> (int,Move_Order,bool) {
    if index,route,found,handled:=find_native_harvest_depot_route(world,assets,motions,alive,worker,construction,cargo);handled {return index,route,found}
	if worker < 0 || worker >= len(world.units) { return -1,{},false }
	owner := world.units[worker].owner
	best_index,best_cost := -1,int(0x7fffffff)
	best_route: Move_Order
	for unit,index in world.units {
		if index >= len(alive) || !alive[index] || unit.owner != owner || int(unit.kind) >= len(assets.rules) || assets.rules[unit.kind].flags&0x1000 == 0 { continue }
		if !native_harvest_depot_ready(construction,index) || !same_oil_region(world,assets,motions,worker,index) { continue }
		route,reachable := plan_gold_harvest_leg(world,assets,motions,alive,worker,index)
		if !reachable { continue }
		cost := len(route.path)
		if cost < best_cost {
			if best_index >= 0 { delete(best_route.path) }
			best_index,best_cost,best_route = index,cost,route
		} else { delete(route.path) }
	}
	return best_index,best_route,best_index >= 0
}

find_lumber_depot_route :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, worker: int, construction: []Construction_State = nil, cargo:u8=0x60) -> (int,Move_Order,bool) {
    if index,route,found,handled:=find_native_harvest_depot_route(world,assets,motions,alive,worker,construction,cargo);handled {return index,route,found}
	if worker < 0 || worker >= len(world.units) { return -1,{},false }
	owner := world.units[worker].owner
	best_index,best_cost := -1,int(0x7fffffff)
	best_route: Move_Order
	for unit,index in world.units {
		if index >= len(alive) || !alive[index] || unit.owner != owner || int(unit.kind) >= len(assets.rules) || assets.rules[unit.kind].flags&0x41000 == 0 { continue }
		if !native_harvest_depot_ready(construction,index) || !same_oil_region(world,assets,motions,worker,index) { continue }
		route,reachable := plan_gold_harvest_leg(world,assets,motions,alive,worker,index)
		if !reachable { continue }
		cost := len(route.path)
		if cost < best_cost {
			if best_index >= 0 { delete(best_route.path) }
			best_index,best_cost,best_route = index,cost,route
		} else { delete(route.path) }
	}
	return best_index,best_route,best_index >= 0
}

oil_platform_kind :: proc(kind: u8) -> bool { return kind == 86 || kind == 87 }
oil_tanker_kind :: proc(kind: u8) -> bool { return kind == 26 || kind == 27 }

// 004dab60 compares ground anchor regions. 004da700/004b4d50 accept a
// naval depot when any footprint cell shares the worker's native region.
same_oil_region :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, worker, refinery: int) -> bool {
	if len(world.region_ids) != world.width*world.height { return true }
	if worker < 0 || worker >= len(world.units) || worker >= len(motions) || refinery < 0 || refinery >= len(world.units) { return false }
	worker_x, worker_y := motion_tile_anchor(motions[worker], world.units[worker], assets)
	refinery_x, refinery_y := int(world.units[refinery].x), int(world.units[refinery].y)
	if worker_x < 0 || worker_y < 0 || worker_x >= world.width || worker_y >= world.height || refinery_x < 0 || refinery_y < 0 || refinery_x >= world.width || refinery_y >= world.height { return false }
    if int(world.units[worker].kind)>=len(assets.rules) || int(world.units[refinery].kind)>=len(assets.rules) {return false}
    rule:=assets.rules[world.units[refinery].kind]
    return native_harvest_depot_region(world,worker_x,worker_y,refinery_x,refinery_y,rule.footprint_w,rule.footprint_h,assets.rules[world.units[worker].kind].flags&8!=0)
}

find_oil_refinery_route :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, worker: int, construction: []Construction_State = nil) -> (int, Move_Order, bool) {
    if index,route,found,handled:=find_native_harvest_depot_route(world,assets,motions,alive,worker,construction,0x20);handled {return index,route,found}
	if worker < 0 || worker >= len(world.units) || worker >= len(motions) { return -1, {}, false }
	owner := world.units[worker].owner
	best_index, best_cost := -1, int(0x7fffffff)
	best_route: Move_Order
	for unit, index in world.units {
		if index >= len(alive) || !alive[index] || unit.owner != owner || int(unit.kind) >= len(assets.rules) || assets.rules[unit.kind].flags&0x1000000 == 0 { continue }
		if !native_harvest_depot_ready(construction,index) || !same_oil_region(world, assets, motions, worker, index) { continue }
		route, reachable := plan_gold_harvest_leg(world, assets, motions, alive, worker, index)
		if !reachable { continue }
		cost := len(route.path)
		if cost < best_cost {
			if best_index >= 0 { delete(best_route.path) }
			best_index, best_cost, best_route = index, cost, route
		} else { delete(route.path) }
	}
	return best_index, best_route, best_index >= 0
}

start_oil_harvest_order :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, worker, platform: int) -> bool {
 if worker>=0 && worker<len(motions) && motions[worker].mine_entry_stage!=0 {return false}
 if worker>=0 && worker<len(harvest_orders) && harvest_orders[worker].cargo_flags&0x20!=0 {return false}
	if worker < 0 || worker >= len(world.units) || worker >= len(harvest_orders) || worker >= len(orders) || worker >= len(attacks) || worker >= len(alive) || worker >= len(motions) || worker >= len(build_orders) || platform < 0 || platform >= len(world.units) { return false }
	if !oil_tanker_kind(world.units[worker].kind) || !oil_platform_kind(world.units[platform].kind) || !alive[worker] || !alive[platform] || world.units[worker].owner != world.units[platform].owner || build_orders[worker].active || int(world.units[worker].owner) >= len(world.player_resources) { return false }
	route, reachable := plan_gold_harvest_leg(world, assets, motions, alive, worker, platform,23)
	if !reachable { return false }
	delete(orders[worker].path)
	orders[worker] = route
	attacks[worker] = {}
	cargo:=harvest_orders[worker].cargo_flags
	harvest_orders[worker] = Harvest_Order{mine=platform, depot=-1, phase=.To_Mine, source=.Oil, active=true,cargo_flags=cargo}
 motions[worker].tanker_stop=false
	return true
}

advance_oil_harvest_orders :: proc(world: ^Pud, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, orders: ^[]Move_Order, build_orders: []Build_Order, harvest_orders: ^[]Harvest_Order, construction: []Construction_State = nil, resource_stock: ^[]int = nil) {
	for &order, worker in harvest_orders^ {
		if !order.active || order.return_only || order.repair || order.source != .Oil { continue }
		if worker >= len(world.units) || worker >= len(alive^) || !alive^[worker] || worker >= len(orders^) || worker >= len(motions^) || worker < len(build_orders) && build_orders[worker].active || int(world.units[worker].owner) >= len(world.player_resources) {
			order = {}
			continue
		}
		platform_alive := order.mine >= 0 && order.mine < len(world.units) && order.mine < len(alive^) && alive^[order.mine] && oil_platform_kind(world.units[order.mine].kind) && world.units[order.mine].owner == world.units[worker].owner
		carrying_reserved_oil:=order.phase==.Mining && order.cargo_flags&0x20!=0
		if !platform_alive && order.phase != .To_Depot && order.phase != .Wait_Depot && !carrying_reserved_oil {
			move_order_clear(&orders^[worker]); order = {}
			_=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 2)
			continue
		}
		if !platform_alive && carrying_reserved_oil {order.work_ticks=0}
		switch order.phase {
        case .Entering_Mine, .Entering_Depot, .Depositing, .Exiting_Depot: continue
		case .To_Mine:
			if orders^[worker].active { continue }
			if !native_oil_reserve(resource_stock,alive^,order.mine) {order={};continue}
			order.cargo_flags=0x20
			order.phase, order.work_ticks = .Mining, OIL_PLATFORM_WORK_TICKS
			if !alive^[order.mine] {native_oil_release_depleted_tankers(harvest_orders^,order.mine)}
			motions^[worker].direction = motion_facing_toward(int(motions^[order.mine].x)-int(motions^[worker].x), int(motions^[order.mine].y)-int(motions^[worker].y))
			_=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 4)
		case .Mining:
			if order.work_ticks > 0 {
				order.work_ticks -= 1
				if order.work_ticks > 0 {
					if motions^[worker].state != 4 { _=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 4) }
					continue
				}
			}
			order.cargo_flags = 0x20
			depot, route, found := find_oil_refinery_route(world, assets, motions^, alive^, worker, construction)
			if found {
				order.depot, order.phase = depot, .To_Depot
				move_order_clear(&orders^[worker]); orders^[worker] = route
			} else {
				order.phase, order.wait_ticks = .Wait_Depot, 10
				_=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 2)
			}
		case .To_Depot:
			if orders^[worker].active { continue }
			if order.depot < 0 || order.depot >= len(world.units) || order.depot >= len(alive^) || !alive^[order.depot] || !native_harvest_depot_ready(construction,order.depot) || !same_oil_region(world, assets, motions^, worker, order.depot) {
				order.phase, order.depot = .Wait_Depot, -1
				continue
			}
			worker_flags := assets.rules[unit_base_kind(world.units[worker].kind)].flags
			depot_flags := assets.rules[world.units[order.depot].kind].flags
			cargo, accepted := native_harvest_deposit(&world.player_resources[int(world.units[worker].owner)], order.cargo_flags, worker_flags, depot_flags, native_harvest_structure_bonuses(world,alive^,construction,world.units[worker].owner))
			if !accepted { order.phase, order.depot = .Wait_Depot, -1; continue }
			order.cargo_flags = cargo & 0x1f
			if platform_alive {
				route, reachable := plan_gold_harvest_leg(world, assets, motions^, alive^, worker, order.mine)
				if reachable {
					order.phase = .Returning
					move_order_clear(&orders^[worker]); orders^[worker] = route
					continue
				}
			}
			move_order_clear(&orders^[worker]); order = {}
			_=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 2)
		case .Wait_Depot:
			if order.wait_ticks > 0 { order.wait_ticks -= 1; continue }
			depot, route, found := find_oil_refinery_route(world, assets, motions^, alive^, worker, construction)
			if found { order.depot, order.phase = depot, .To_Depot; move_order_clear(&orders^[worker]); orders^[worker] = route }
			else { order.wait_ticks = 10 }
		case .Returning:
			if orders^[worker].active { continue }
			if !native_oil_reserve(resource_stock,alive^,order.mine) {order={};continue}
			order.cargo_flags=0x20
			order.phase, order.work_ticks = .Mining, OIL_PLATFORM_WORK_TICKS
			if !alive^[order.mine] {native_oil_release_depleted_tankers(harvest_orders^,order.mine)}
			motions^[worker].direction = motion_facing_toward(int(motions^[order.mine].x)-int(motions^[worker].x), int(motions^[order.mine].y)-int(motions^[worker].y))
			_=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 4)
		}
	}
}

// Gold harvesting reserves mine stock on entry as in 004c9820. Routing and
// the visible work duration are still viewer approximations.
advance_gold_harvest_orders :: proc(world: ^Pud, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, orders: ^[]Move_Order, build_orders: []Build_Order, harvest_orders: ^[]Harvest_Order, stock: ^[]int, construction: []Construction_State = nil) {
	for len(harvest_orders^) < len(world.units) { harvest_orders^ = append_value(Harvest_Order,harvest_orders^,Harvest_Order{}) }
	for len(stock^) < len(world.units) {
		index := len(stock^)
		initial := 0
		if world.units[index].kind == 92 { initial = native_gold_mine_stock(world.units[index].value) }
		stock^ = append_value(int,stock^,initial)
	}
	for &order,worker in harvest_orders^ {
		if !order.active || order.return_only || order.repair || order.source != .Gold || depot_work_phase(order.phase) { continue }
		if order.phase==.Entering_Mine {if !alive^[worker] {order={}};continue} // Entry is dispatched by script checkpoints.
		if worker >= len(world.units) || worker >= len(alive^) || !alive^[worker] || worker >= len(orders^) || worker >= len(motions^) || worker < len(build_orders) && build_orders[worker].active {
			order = {}
			continue
		}
		carrying_reserved_gold:=order.phase==.Mining && order.cargo_flags&0xa0==0xa0
		if order.mine < 0 || order.mine >= len(world.units) || order.mine >= len(stock^) || (!alive^[order.mine] && stock^[order.mine] > 0 && order.phase != .To_Depot && order.phase != .Wait_Depot && !carrying_reserved_gold) || (stock^[order.mine] <= 0 && order.phase != .To_Depot && order.phase != .Wait_Depot && !carrying_reserved_gold) {
			delete(orders^[worker].path);orders^[worker] = {};order = {}
			_=native_motion_start(assets.script,&motions^[worker],world.units[worker].kind,2)
			continue
		}
		if carrying_reserved_gold && !alive^[order.mine] {order.work_ticks=0}
		if order.exit_wait>0 {continue}
		switch order.phase {
        case .Entering_Mine, .Entering_Depot, .Depositing, .Exiting_Depot: continue
		case .To_Mine:
            if order.route_blocked {continue}
			if orders^[worker].active { continue }
			if !native_gold_mine_extract(&stock^[order.mine]) {order={};continue}
			order.cargo_flags=0xa0
			if stock^[order.mine]==0 {alive^[order.mine]=false}
			order.phase = .Mining
			order.work_ticks = GOLD_MINE_WORK_TICKS
			if stock^[order.mine]==0 {native_gold_release_depleted_workers(harvest_orders^,order.mine)}
			face := motion_facing_toward(int(motions^[order.mine].x)-int(motions^[worker].x),int(motions^[order.mine].y)-int(motions^[worker].y))
			motions^[worker].direction = face
			_=native_motion_start(assets.script,&motions^[worker],world.units[worker].kind,4)
		case .Mining:
			if order.work_ticks > 0 {
				order.work_ticks -= 1
				if order.work_ticks > 0 {
					if motions^[worker].state != 4 { _=native_motion_start(assets.script,&motions^[worker],world.units[worker].kind,4) }
					continue
				}
			}
			// Saves made before reservation moved to entry can still have an
			// in-progress work phase without a reserved load.
			if order.cargo_flags&0xa0!=0xa0 {
				if !native_gold_mine_extract(&stock^[order.mine]) {order={};continue}
				order.cargo_flags=0xa0
				if stock^[order.mine]==0 {alive^[order.mine]=false;native_gold_release_depleted_workers(harvest_orders^,order.mine)}
			}
			depot,route,found := find_gold_depot_route(world,assets,motions^,alive^,worker,construction)
			if found {
				order.depot = depot
				order.phase = .To_Depot
				delete(orders^[worker].path);orders^[worker] = route
			} else {
				order.phase = .Wait_Depot
				order.wait_ticks = 10
				_=native_motion_start(assets.script,&motions^[worker],world.units[worker].kind,2)
			}
		case .To_Depot:
			if orders^[worker].active { continue }
			if order.depot < 0 || order.depot >= len(world.units) || order.depot >= len(alive^) || !alive^[order.depot] || !native_harvest_depot_ready(construction,order.depot) || !same_oil_region(world,assets,motions^,worker,order.depot) {
				order.phase = .Wait_Depot
				order.depot = -1
                order.route_blocked=false
				continue
			}
			if order.route_blocked {continue}
			base_kind := unit_base_kind(world.units[worker].kind)
			cargo,accepted := native_harvest_deposit(&world.player_resources[int(world.units[worker].owner)],order.cargo_flags,assets.rules[base_kind].flags,assets.rules[world.units[order.depot].kind].flags,native_harvest_structure_bonuses(world,alive^,construction,world.units[worker].owner))
			if !accepted {
				order.phase = .Wait_Depot
				order.depot = -1
                order.route_blocked=false
				continue
			}
			order.cargo_flags = cargo & 0x1f
			if stock^[order.mine] > 0 && alive^[order.mine] {
				route,reachable := plan_gold_harvest_leg(world,assets,motions^,alive^,worker,order.mine,23)
				if reachable {
					order.phase = .Returning
					delete(orders^[worker].path);orders^[worker] = route
					continue
				}
			}
			delete(orders^[worker].path);orders^[worker] = {};order = {}
			_=native_motion_start(assets.script,&motions^[worker],world.units[worker].kind,2)
		case .Wait_Depot:
			if order.wait_ticks > 0 { order.wait_ticks -= 1;continue }
			depot,route,found := find_gold_depot_route(world,assets,motions^,alive^,worker,construction)
			if found {
				order.depot = depot
				order.phase = .To_Depot
				delete(orders^[worker].path);orders^[worker] = route
			} else { order.wait_ticks = 10 }
		case .Returning:
            if order.route_blocked {continue}
			if orders^[worker].active { continue }
			if !native_gold_mine_extract(&stock^[order.mine]) {order={};continue}
			order.cargo_flags=0xa0
			if stock^[order.mine]==0 {alive^[order.mine]=false}
			order.phase = .Mining
			order.work_ticks = GOLD_MINE_WORK_TICKS
			if stock^[order.mine]==0 {native_gold_release_depleted_workers(harvest_orders^,order.mine)}
			face := motion_facing_toward(int(motions^[order.mine].x)-int(motions^[worker].x),int(motions^[order.mine].y)-int(motions^[worker].y))
			motions^[worker].direction = face
			_=native_motion_start(assets.script,&motions^[worker],world.units[worker].kind,4)
		}
	}
}

plan_lumber_harvest_leg :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, worker, tree_x, tree_y: int) -> (Move_Order, bool) {
	if worker < 0 || worker >= len(world.units) { return {}, false }
	worker_w, worker_h := unit_footprint(assets, world.units[worker].kind)
	best: Move_Order
	best_cost := int(0x7fffffff)
	found := false
	for y in max(0, tree_y-worker_h)..=min(world.height-worker_h, tree_y+1) {
		for x in max(0, tree_x-worker_w)..=min(world.width-worker_w, tree_x+1) {
			if x < tree_x+1 && x+worker_w > tree_x && y < tree_y+1 && y+worker_h > tree_y { continue }
			path, reachable := find_move_route(world, assets, motions, alive, worker, x, y, tree_x, tree_y, 1, 1)
			if !reachable { continue }
			if len(path) < best_cost {
				if found { delete(best.path) }
				best = Move_Order{path=path,active=len(path)>0}
				best_cost = len(path)
				found = true
			} else { delete(path) }
		}
	}
	return best, found
}

find_lumber_patch_route :: proc(world: ^Pud, table: Native_Tree_Table, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, worker, center_x, center_y: int, native:bool=false) -> (target: int, route: Move_Order, found: bool) {
 if native && native_lumber_supported(world,assets) {
  sx,sy:=motion_tile_anchor(motions[worker],world.units[worker],assets)
  sqm:=movement_live_sqm(world,assets,motions,alive);defer delete(sqm);view:=world^;view.terrain_flags=sqm
  x,y,ok:=native_lumber_search(&view,sx,sy);if !ok {return 0,{},false}
  leg,ready:=native_lumber_route(world,assets,motions,alive,worker,x,y);return y*world.width+x,leg,ready
 }
	best_cost := int(0x7fffffff)
	for dy in -1..=1 { for dx in -1..=1 {
		x, y := center_x+dx, center_y+dy
		if !native_forest_cell(world, table, x, y) { continue }
		candidate_route, reachable := plan_lumber_harvest_leg(world, assets, motions, alive, worker, x, y)
		if !reachable { continue }
		if len(candidate_route.path) < best_cost {
			if found { delete(route.path) }
			target, route, best_cost, found = y*world.width+x, candidate_route, len(candidate_route.path), true
		} else { delete(candidate_route.path) }
	} }
	return
}

start_lumber_harvest_order :: proc(world: ^Pud, table: Native_Tree_Table, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, worker, tree_x, tree_y: int) -> bool {
    if worker>=0 && worker<len(motions) && motions[worker].mine_entry_stage!=0 {return false}
	if worker < 0 || worker >= len(world.units) || worker >= len(harvest_orders) || worker >= len(orders) || worker >= len(attacks) || worker >= len(alive) || worker >= len(motions) || worker >= len(build_orders) { return false }
	if (world.units[worker].kind != 2 && world.units[worker].kind != 3) || build_orders[worker].active || !alive[worker] || int(world.units[worker].owner) >= len(world.player_resources) || !native_forest_cell(world, table, tree_x, tree_y) { return false }
	if harvest_orders[worker].cargo_flags&0x20 != 0 { return false }
	route:Move_Order;reachable:bool
 if native_lumber_supported(world,assets) {route,reachable=native_lumber_route(world,assets,motions,alive,worker,tree_x,tree_y)}else{route,reachable=plan_lumber_harvest_leg(world,assets,motions,alive,worker,tree_x,tree_y)}
	if !reachable { return false }
	delete(orders[worker].path)
	orders[worker] = route
	attacks[worker] = {}
	harvest_orders[worker] = Harvest_Order{mine=tree_y*world.width+tree_x,depot=-1,phase=.To_Mine,source=.Lumber,active=true,cargo_flags=0x40,native_lumber=native_lumber_supported(world,assets)}
	return true
}

advance_lumber_harvest_orders :: proc(world: ^Pud, table: Native_Tree_Table, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, orders: ^[]Move_Order, build_orders: []Build_Order, harvest_orders: ^[]Harvest_Order, construction: []Construction_State = nil) {
	for &order, worker in harvest_orders^ {
		if !order.active || order.return_only || order.repair || order.source != .Lumber || depot_work_phase(order.phase) { continue }
		if worker >= len(world.units) || worker >= len(alive^) || !alive^[worker] || worker >= len(orders^) || worker >= len(motions^) || worker < len(build_orders) && build_orders[worker].active || int(world.units[worker].owner) >= len(world.player_resources) {
			order = {}
			continue
		}
		if order.mine < 0 || order.mine >= world.width*world.height {
			delete(orders^[worker].path); orders^[worker] = {}; order = {}
			_=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 2)
			continue
		}
		tree_x, tree_y := order.mine%world.width, order.mine/world.width
		switch order.phase {
        case .Entering_Mine, .Entering_Depot, .Depositing, .Exiting_Depot: continue
		case .To_Mine:
			if orders^[worker].active { continue }
			if !native_forest_cell(world, table, tree_x, tree_y) {
				next, route, found := find_lumber_patch_route(world, table, assets, motions^, alive^, worker, tree_x, tree_y,order.native_lumber)
				if !found { order = {}; _=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 2); continue }
				order.mine = next; orders^[worker] = route; continue
			}
			order.phase, order.work_ticks = .Mining, 0 if order.native_lumber else TREE_CHOP_WORK_TICKS
			motions^[worker].direction = motion_facing_toward(tree_x-int(motions^[worker].x)/32, tree_y-int(motions^[worker].y)/32)
			_=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 4)
		case .Mining:
   if order.native_lumber {continue}
			if order.work_ticks > 0 {
				order.work_ticks -= 1
				if motions^[worker].state != 4 { _=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 4) }
				continue
			}
			worker_x,worker_y:=motion_tile_anchor(motions^[worker],world.units[worker],assets)
            if native_chop_tree_patch(world, table, tree_x, tree_y,worker_x,worker_y) == 0 {
				order = {}; _=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 2); continue
			}
			order.cargo_flags = 0x60
			depot, route, found := find_lumber_depot_route(world, assets, motions^, alive^, worker, construction)
			if found {
				order.depot, order.phase = depot, .To_Depot
				delete(orders^[worker].path); orders^[worker] = route
			} else {
				order.phase, order.wait_ticks = .Wait_Depot, 10
				_=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 2)
			}
		case .To_Depot:
			if orders^[worker].active { continue }
			if order.depot < 0 || order.depot >= len(world.units) || order.depot >= len(alive^) || !alive^[order.depot] || !native_harvest_depot_ready(construction,order.depot) || !same_oil_region(world,assets,motions^,worker,order.depot) {
				order.phase, order.depot = .Wait_Depot, -1
                order.route_blocked=false
				continue
			}
			if order.route_blocked {continue}
			worker_flags := assets.rules[unit_base_kind(world.units[worker].kind)].flags
			depot_flags := assets.rules[world.units[order.depot].kind].flags
			cargo, accepted := native_harvest_deposit(&world.player_resources[int(world.units[worker].owner)], order.cargo_flags, worker_flags, depot_flags, native_harvest_structure_bonuses(world,alive^,construction,world.units[worker].owner))
			if !accepted { order.phase, order.depot = .Wait_Depot, -1; continue }
			order.cargo_flags = cargo&0x1f
			next, route, found := find_lumber_patch_route(world, table, assets, motions^, alive^, worker, tree_x, tree_y,order.native_lumber)
			if found {
				order.mine, order.phase = next, .Returning
				delete(orders^[worker].path); orders^[worker] = route
			} else {
				delete(orders^[worker].path); orders^[worker] = {}; order = {}
				_=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 2)
			}
		case .Wait_Depot:
			if order.wait_ticks > 0 { order.wait_ticks -= 1; continue }
			depot, route, found := find_lumber_depot_route(world, assets, motions^, alive^, worker, construction)
			if found { order.depot, order.phase = depot, .To_Depot; delete(orders^[worker].path); orders^[worker] = route }
			else { order.wait_ticks = 10 }
		case .Returning:
			if orders^[worker].active { continue }
			order.phase, order.work_ticks = .Mining, 0 if order.native_lumber else TREE_CHOP_WORK_TICKS
			motions^[worker].direction = motion_facing_toward(tree_x-int(motions^[worker].x)/32, tree_y-int(motions^[worker].y)/32)
			_=native_motion_start(assets.script, &motions^[worker], world.units[worker].kind, 4)
		}
	}
}
