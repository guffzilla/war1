package warcraft2

import "core:fmt"
import "core:os"
import "core:strings"
import "core:math"
import "core:strconv"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"
import ttf "vendor:sdl3/ttf"
import transition "../../shared/transition"
import arena_player "../../shared/player"
import cursors "../../shared/cursors"

HUMAN_BUILDING_CHOICES :: [14]u8{58,60,62,64,66,68,70,74,76,78,80,82,88,90}
ORC_BUILDING_CHOICES   :: [14]u8{59,61,63,65,67,69,71,75,77,79,81,83,89,91}
BUILDING_CHOICE_COUNT :: 18
Ai_Strategic_Resume_State :: struct { goal_x,goal_y: i16, has_goal,suspended: bool }

append_value :: proc($T: typeid, values: []T, value: T) -> []T {
	result := make([]T, len(values)+1)
	copy(result, values)
	result[len(values)] = value
	delete(values)
	return result
}

builder_building_kind :: proc(builder_kind: u8, choice: int) -> (u8, bool) {
	if choice < 0 || choice >= BUILDING_CHOICE_COUNT { return 0, false }
	if choice >= 14 {
        extra := [4]u8{86,72,84,103}
        if builder_kind == 2 || builder_kind == 3 {return extra[choice-14]+(builder_kind-2),true}
        return 0,false
    }

	switch builder_kind {
	case 2: choices:=HUMAN_BUILDING_CHOICES;return choices[choice], true
	case 3: choices:=ORC_BUILDING_CHOICES;return choices[choice], true
	}
	return 0, false
}

native_building_sqm_mask :: proc(flags: u32) -> u16 {
	if flags&0x1000 != 0 { return 0x09de }
	if flags&0x10000 != 0 { return 0x0911 }
	if flags&0x800 != 0 { return 0x0913 }
	return 0x09de
}

native_building_special_overlap :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, kind: u8, builder_kind: u8, x, y, w, h: int) -> bool {
	flags := assets.rules[kind].flags
	search_flags:u32 = 0
	gap := 0
	if flags&0x1000 != 0 || flags&0x40000 != 0 {
		search_flags = 0x400000
		gap = 3
	} else if flags&0x10000 != 0 {
		search_flags = 0x200800
		gap = 4
		if kind == (builder_kind&1 | 0x4e) { gap = 1 }
	}
	if search_flags == 0 { return false }
	for unit,index in world.units {
		if index < len(alive) && !alive[index] { continue }
		if int(unit.kind) >= len(assets.rules) || assets.rules[unit.kind].flags&search_flags == 0 { continue }
		ow,oh := unit_footprint(assets,unit.kind)
		ux,uy := int(unit.x),int(unit.y)
		if index < len(motions) { ux,uy = motion_tile_anchor(motions[index],unit,assets) }
		separated_x := ux < x && ux+ow+gap <= x || x < ux && x+w+gap <= ux
		separated_y := uy < y && uy+oh+gap <= y || y < uy && y+h+gap <= uy
		if !separated_x && !separated_y { return true }
	}
	return false
}

building_placement_clear :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, kind: u8, x, y: int, builder_kind: u8 = 2) -> bool {
	if int(kind) >= len(assets.rules) || len(world.terrain_flags) != world.width*world.height { return false }
	w,h := unit_footprint(assets,kind)
	if x < 0 || y < 0 || x+w > world.width || y+h > world.height { return false }
	flags := assets.rules[kind].flags
	mask := native_building_sqm_mask(flags)
	if mask == 0 { return false }
	sqm_union:u16 = 0
	for fy in 0..<h { for fx in 0..<w {
		sqm := world.terrain_flags[(y+fy)*world.width+x+fx]
		sqm_union |= sqm
		if sqm&mask != 0 { return false }
	} }
	if flags&0x10000 != 0 && sqm_union&0x0002 == 0 { return false }
	if flags&0x800 != 0 {
		resource_found := false
		for unit,index in world.units {
			if index < len(alive) && !alive[index] { continue }
			if unit.kind == 93 && int(unit.x) == x && int(unit.y) == y { resource_found = true; break }
		}
		if !resource_found { return false }
	}
	if native_building_special_overlap(world,assets,motions,alive,kind,builder_kind,x,y,w,h) { return false }
	for unit,index in world.units {
		if index < len(alive) && !alive[index] { continue }
		if flags&0x800 != 0 && unit.kind == 93 { continue }
		ow,oh := unit_footprint(assets,unit.kind)
		ux,uy := int(unit.x),int(unit.y)
		if index < len(motions) { ux,uy = motion_tile_anchor(motions[index],unit,assets) }
		if x < ux+ow && x+w > ux && y < uy+oh && y+h > uy { return false }
	}
	return true
}

build_site_reserved :: proc(assets: ^Unit_Assets, build_orders: []Build_Order, kind: u8, x,y,ignore_worker: int) -> bool {
	w,h:=unit_footprint(assets,kind)
	for order,index in build_orders {
		if index==ignore_worker || !order.active || order.building>=0 {continue}
		ow,oh:=unit_footprint(assets,order.kind)
		if x<int(order.x)+ow && x+w>int(order.x) && y<int(order.y)+oh && y+h>int(order.y) {return true}
	}
	return false
}

start_build_order :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, worker: int, kind: u8, x,y: int) -> bool {
    if worker>=0 && worker<len(motions) && motions[worker].mine_entry_stage!=0 {return false}
	if worker<0 || worker>=len(world.units) || worker>=len(build_orders) {return false}
	if int(kind)>=len(assets.rules) || !building_placement_clear(world,assets,motions,alive,kind,x,y,world.units[worker].kind) || build_site_reserved(assets,build_orders,kind,x,y,worker) {return false}
	approach,reachable:=plan_build_approach(world,assets,motions,alive,worker,kind,x,y)
	if !reachable {return false}
	delete(orders[worker].path)
	orders[worker]={}
	attacks[worker]={}
	build_orders[worker]={}
	orders[worker]=approach
	build_orders[worker]=Build_Order{kind=kind,x=i16(x),y=i16(y),building=-1,active=true}
	return true
}

start_objective_capture_order :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, capture_targets: []int, moving, target_index, campaign, mission: int) -> bool {
	if moving < 0 || moving >= len(world.units) || moving >= len(capture_targets) || target_index < 0 || target_index >= len(world.units) || target_index >= len(alive) || !alive[target_index] { return false }
	unit := world.units[moving]
	target := world.units[target_index]
	if !campaign_objective_capture_target(campaign, mission, target) || target.owner == unit.owner || moving >= len(orders) || moving >= len(attacks) || moving >= len(build_orders) || moving >= len(harvest_orders) { return false }
	if int(unit.kind) >= len(assets.rules) || assets.rules[unit.kind].flags&0x20 != 0 { return false }
	move_order_clear(&orders[moving])
	attacks[moving] = {}
	build_orders[moving] = {}
	worker_harvest_cancel(&harvest_orders[moving])
	capture_targets[moving] = target_index
	if unit_tiles_adjacent(assets, unit, motions[moving], target, motions[target_index]) { return true }
	target_x, target_y := motion_tile_anchor(motions[target_index], target, assets)
	approach, reachable := plan_build_approach(world, assets, motions, alive, moving, target.kind, target_x, target_y)
	if !reachable {
		capture_targets[moving] = -1
		return false
	}
	orders[moving] = approach
	return true
}

advance_objective_capture_orders :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, capture_targets: []int, local_player, campaign, mission: int) -> int {
	captured := 0
	for target_index, moving in capture_targets {
		if target_index < 0 { continue }
		if moving >= len(world.units) || moving >= len(alive) || moving >= len(motions) || !alive[moving] || target_index >= len(world.units) || target_index >= len(alive) || target_index >= len(motions) || !alive[target_index] {
			capture_targets[moving] = -1
			continue
		}
		target := world.units[target_index]
		unit := world.units[moving]
		if !campaign_objective_capture_target(campaign, mission, target) || int(unit.owner) != local_player || target.owner == unit.owner {
			capture_targets[moving] = -1
			continue
		}
		if !unit_tiles_adjacent(assets, unit, motions[moving], target, motions[target_index]) { continue }
		if campaign_objective_is_xorc2(campaign, mission) {
			clan_owner := target.owner
			for &clan_unit in world.units {
				if clan_unit.owner != clan_owner { continue }
				_ = native_ai_unit_kind_count_apply_unit(world, clan_unit, -1)
				_ = native_ai_condition_counter_apply_unit(world, assets, clan_unit, -1)
				clan_unit.owner = unit.owner
				_ = native_ai_unit_kind_count_apply_unit(world, clan_unit, 1)
				_ = native_ai_condition_counter_apply_unit(world, assets, clan_unit, 1)
			}
		} else {
			_ = native_ai_unit_kind_count_apply_unit(world, unit, -1)
			_ = native_ai_condition_counter_apply_unit(world, assets, unit, -1)
			world.units[target_index].owner = unit.owner
			_ = native_ai_unit_kind_count_apply_unit(world, world.units[target_index], 1)
			_ = native_ai_condition_counter_apply_unit(world, assets, world.units[target_index], 1)
		}
		if moving < len(orders) { move_order_clear(&orders[moving]); orders[moving] = {} }
		if moving < len(attacks) { attacks[moving] = {} }
		for &candidate in capture_targets { if candidate == target_index { candidate = -1 } }
		fmt.printf("Unit #%d secured %s.\n", moving, campaign_objective_capture_target_name(campaign, mission))
		captured += 1
	}
	return captured
}

start_objective_destination_order :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, moving, target_index, campaign, mission: int) -> bool {
	if moving < 0 || moving >= len(world.units) || moving >= len(orders) || moving >= len(attacks) || moving >= len(build_orders) || moving >= len(harvest_orders) || target_index < 0 || target_index >= len(world.units) || target_index >= len(alive) || target_index >= len(motions) || !alive[target_index] { return false }
	target := world.units[target_index]
	if !campaign_objective_escort_destination(campaign, mission, target) || !campaign_objective_escort_unit(campaign, mission, world.units[moving]) { return false }
	move_order_clear(&orders[moving])
	attacks[moving] = {}
	build_orders[moving] = {}
	worker_harvest_cancel(&harvest_orders[moving])
	target_x, target_y := motion_tile_anchor(motions[target_index], target, assets)
	approach, reachable := plan_build_approach(world, assets, motions, alive, moving, target.kind, target_x, target_y)
	if !reachable { return false }
	orders[moving] = approach
	return true
}

CAMPAIGN_TRANSPORT_TASK_IDLE :: -1
CAMPAIGN_TRANSPORT_TASK_UNLOAD :: -2
CAMPAIGN_TRANSPORT_CAPACITY :: 6

start_human10_transport_load_order :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, transport_tasks, passenger_carriers: []int, passenger_delivered: []bool, moving, passenger, local_player: int) -> bool {
	if moving < 0 || moving >= len(world.units) || moving >= len(transport_tasks) || moving >= len(alive) || !alive[moving] || passenger < 0 || passenger >= len(world.units) || passenger >= len(alive) || !alive[passenger] || passenger >= len(passenger_carriers) || passenger >= len(passenger_delivered) { return false }
	if world.units[moving].kind != 28 || int(world.units[moving].owner) != local_player || !campaign_human10_traitor_target(world.units[passenger]) || passenger_carriers[passenger] >= 0 || passenger_delivered[passenger] { return false }
	cargo_count := 0
	for carrier in passenger_carriers { if carrier == moving { cargo_count += 1 } }
	if cargo_count >= CAMPAIGN_TRANSPORT_CAPACITY { return false }
	move_order_clear(&orders[moving])
	attacks[moving] = {}
	build_orders[moving] = {}
	worker_harvest_cancel(&harvest_orders[moving])
	transport_tasks[moving] = passenger
	if unit_tiles_adjacent(assets, world.units[moving], motions[moving], world.units[passenger], motions[passenger]) { return true }
	target_x, target_y := motion_tile_anchor(motions[passenger], world.units[passenger], assets)
	approach, reachable := plan_build_approach(world, assets, motions, alive, moving, world.units[passenger].kind, target_x, target_y)
	if !reachable { transport_tasks[moving] = CAMPAIGN_TRANSPORT_TASK_IDLE; return false }
	orders[moving] = approach
	return true
}

human10_unload_tile :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, passenger, carrier: int) -> (x, y: int, ok: bool) {
 return native_transport_unload_tile(world,assets,motions,alive,passenger,carrier)
}

advance_human10_transport_tasks :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, transport_tasks, passenger_carriers: []int, passenger_delivered: []bool, local_player: int) -> int {
	processed := 0
	circle := -1
	for unit, index in world.units { if unit.kind == 100 && unit.owner == 15 && index < len(alive) && alive[index] { circle = index; break } }
	for task, moving in transport_tasks {
		if task == CAMPAIGN_TRANSPORT_TASK_IDLE { continue }
		if moving >= len(world.units) || moving >= len(alive) || moving >= len(motions) || !alive[moving] || world.units[moving].kind != 28 || int(world.units[moving].owner) != local_player {
			transport_tasks[moving] = CAMPAIGN_TRANSPORT_TASK_IDLE
			continue
		}
		if task == CAMPAIGN_TRANSPORT_TASK_UNLOAD {
			if circle < 0 || !unit_tiles_adjacent(assets, world.units[moving], motions[moving], world.units[circle], motions[circle]) { continue }
            cx,cy:=motion_tile_anchor(motions[moving],world.units[moving],assets)
            if !native_transport_unload_all_allowed(projectile_goal_sqm_flags(world,cx,cy)) {transport_tasks[moving]=CAMPAIGN_TRANSPORT_TASK_IDLE;continue}
			for carrier, passenger in passenger_carriers {
				if carrier != moving || passenger >= len(world.units) || passenger >= len(passenger_delivered) { continue }
				x, y, ok := human10_unload_tile(world, assets, motions, alive, passenger, moving)
				if !ok { continue }
				world.units[passenger].owner = u8(local_player)
				world.units[passenger].x, world.units[passenger].y = u16(x), u16(y)
				_ = native_ai_unit_kind_count_apply_unit(world, world.units[passenger], 1)
				_ = native_ai_condition_counter_apply_unit(world, assets, world.units[passenger], 1)
				w, h := unit_footprint(assets, world.units[passenger].kind)
				motions[passenger] = Native_Motion{x=i16(x*32+w*16),y=i16(y*32+h*16),direction=4}
				_=native_motion_start(assets.script,&motions[passenger],world.units[passenger].kind,2)
				alive[passenger] = true
				passenger_carriers[passenger] = CAMPAIGN_TRANSPORT_TASK_IDLE
				passenger_delivered[passenger] = true
				fmt.printf("Transport #%d delivered an Alterac traitor to Stratholme.\n", moving)
				processed += 1
			}
			transport_tasks[moving] = CAMPAIGN_TRANSPORT_TASK_IDLE
			move_order_clear(&orders[moving])
			attacks[moving] = {}
			continue
		}
		passenger := task
		if passenger < 0 || passenger >= len(world.units) || passenger >= len(alive) || passenger >= len(passenger_carriers) || !alive[passenger] || !campaign_human10_traitor_target(world.units[passenger]) || passenger_carriers[passenger] >= 0 || !unit_tiles_adjacent(assets, world.units[moving], motions[moving], world.units[passenger], motions[passenger]) { continue }
		cargo_count := 0
		for carrier in passenger_carriers { if carrier == moving { cargo_count += 1 } }
		if cargo_count >= CAMPAIGN_TRANSPORT_CAPACITY { transport_tasks[moving] = CAMPAIGN_TRANSPORT_TASK_IDLE; continue }
		_ = native_ai_unit_kind_count_apply_unit(world, world.units[passenger], -1)
		_ = native_ai_condition_counter_apply_unit(world, assets, world.units[passenger], -1)
		passenger_carriers[passenger] = moving
		alive[passenger] = false
		transport_tasks[moving] = CAMPAIGN_TRANSPORT_TASK_IDLE
		move_order_clear(&orders[moving])
		attacks[moving] = {}
		fmt.printf("Transport #%d loaded an Alterac traitor.\n", moving)
		processed += 1
	}
	return processed
}

place_building :: proc(world: ^Pud, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, orders: ^[]Move_Order, attacks: ^[]Attack_Order, hit_points: ^[]int, construction: ^[]Construction_State, build_orders: ^[]Build_Order, render_order: ^[]int, render_order_count: ^int, kind, owner: u8, x, y: int, builder_kind: u8 = 2) -> bool {
	if int(kind) >= len(assets.rules) || !building_placement_clear(world,assets,motions^,alive^,kind,x,y,builder_kind) { return false }
	rule := assets.rules[kind]
	if rule.max_hp <= 0 || rule.construction_rate <= 0 { return false }
	unit := Placed_Unit{x=u16(x),y=u16(y),kind=kind,owner=owner}
	state := native_construction_initialize(rule.max_hp,rule.construction_rate)
	world.units = append_value(Placed_Unit,world.units,unit)
	_ = native_ai_unit_kind_count_apply_unit(world,unit,1)
	_ = native_ai_condition_counter_apply_unit(world,assets,unit,1)
	new_motion:=initialize_unit_motion(assets,unit)
	motions^ = append_value(Native_Motion,motions^,new_motion)
	alive^ = append_value(bool,alive^,true)
	orders^ = append_value(Move_Order,orders^,Move_Order{})
	attacks^ = append_value(Attack_Order,attacks^,Attack_Order{})
	hit_points^ = append_value(int,hit_points^,int(state.hp))
	construction^ = append_value(Construction_State,construction^,state)
	build_orders^ = append_value(Build_Order,build_orders^,Build_Order{})
	render_order^ = append_value(int,render_order^,0)
	render_order_count^=initialize_native_draw_order(render_order^,motions^)
	return true
}

advance_build_orders :: proc(world: ^Pud, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, orders: ^[]Move_Order, attacks: ^[]Attack_Order, hit_points: ^[]int, construction: ^[]Construction_State, build_orders: ^[]Build_Order, render_order: ^[]int, render_order_count: ^int, resource_stock: ^[]int = nil) {
	worker_count:=len(build_orders^)
	for worker in 0..<worker_count {
		order:=build_orders^[worker]
		if !order.active {continue}
		if !alive^[worker] {build_orders^[worker]={};continue}
		if order.building>=0 {
			if order.building>=len(world.units) || !alive^[order.building] {
				build_orders^[worker]={}
				_=native_motion_start(assets.script,&motions^[worker],world.units[worker].kind,2)
			} else if construction^[order.building].complete {
				// A completed building's native callback already tried to relocate
				// this worker. Keep its link if no legal destination was found.
				continue
			} else if motions^[worker].state!=4 {
				facing:=motion_facing_toward(int(motions^[order.building].x)-int(motions^[worker].x),int(motions^[order.building].y)-int(motions^[worker].y))
				motions^[worker].direction=facing
				_=native_motion_start(assets.script,&motions^[worker],world.units[worker].kind,4)
			}
			continue
		}
		if orders^[worker].active {continue}
		building_site:=Placed_Unit{x=u16(order.x),y=u16(order.y),kind=order.kind}
		if !unit_tiles_adjacent(assets,world.units[worker],motions^[worker],building_site,initialize_unit_motion(assets,building_site)) {
			approach,reachable:=plan_build_approach(world,assets,motions^,alive^,worker,order.kind,int(order.x),int(order.y))
			if reachable {delete(orders^[worker].path);orders^[worker]=approach}
			else {build_orders^[worker]={};fmt.printf("Build cancelled: worker #%d cannot reach kind %d site.\n",worker,order.kind)}
			continue
		}
		if build_site_reserved(assets,build_orders^,order.kind,int(order.x),int(order.y),worker) || !building_placement_clear(world,assets,motions^,alive^,order.kind,int(order.x),int(order.y),world.units[worker].kind) {
			build_orders^[worker]={}
			fmt.printf("Build cancelled: kind %d site became blocked.\n",order.kind)
			continue
		}
		player:=int(world.units[worker].owner)
		rule:=assets.rules[order.kind]
		if player>=len(world.player_resources) || !native_player_can_afford(world.player_resources[player],rule) {
			build_orders^[worker]={}
			attacks^[worker]={}
			_=native_motion_start(assets.script,&motions^[worker],world.units[worker].kind,2)
			fmt.printf("Build cancelled: player %d needs %d gold, %d lumber, and %d oil for kind %d.\n",player,rule.gold_cost,rule.lumber_cost,rule.oil_cost,order.kind)
			continue
		}
		oil_patch:=-1
		if oil_platform_kind(order.kind) {
			for unit,index in world.units {if unit.kind==93 && index<len(alive^) && alive^[index] && int(unit.x)==int(order.x) && int(unit.y)==int(order.y) {oil_patch=index;break}}
		}
		if !place_building(world,assets,motions,alive,orders,attacks,hit_points,construction,build_orders,render_order,render_order_count,order.kind,world.units[worker].owner,int(order.x),int(order.y),world.units[worker].kind) {
			build_orders^[worker]={}
			fmt.printf("Build cancelled: kind %d site became blocked.\n",order.kind)
			continue
		}
		native_player_pay_building_cost(&world.player_resources[player],rule)
		building_index:=len(world.units)-1
		if oil_patch>=0 && resource_stock!=nil {
			for len(resource_stock^)<len(world.units) {resource_stock^=append_value(int,resource_stock^,0)}
			_ = native_oil_transfer_patch(alive^,resource_stock^,oil_patch,building_index)
		}
		build_orders^[worker]=Build_Order{kind=order.kind,x=order.x,y=order.y,building=building_index,active=true}
		delete(orders^[worker].path)
		orders^[worker]={}
		attacks^[worker]={}
		facing:=motion_facing_toward(int(motions^[building_index].x)-int(motions^[worker].x),int(motions^[building_index].y)-int(motions^[worker].y))
		motions^[worker].direction=facing
		_=native_motion_start(assets.script,&motions^[worker],world.units[worker].kind,4)
		fmt.printf("Worker #%d started building #%d kind %d.\n",worker,building_index,order.kind)
	}
}

release_completed_builders_at :: proc(assets: ^Unit_Assets, world: ^Pud, alive: []bool, motions: []Native_Motion, orders: []Move_Order, attacks: []Attack_Order, construction: []Construction_State, build_orders: []Build_Order,building_index:int,failed:^[dynamic]int=nil) {
 if building_index<0 || building_index>=len(construction) || building_index>=len(world.units) {return}
 state:=&construction[building_index]
 if !state.complete {return}
 // Older Arena saves could mark callbacks done while retaining an attached
 // worker after a failed exit. Cleared build links make this idempotent and
 // let those legacy attachments finish without repeating building callbacks.
 state.completion_callbacks_done=true
 for &order,worker in build_orders {
  if !order.active || order.building!=building_index || worker>=len(world.units) || worker>=len(motions) || worker>=len(orders) || worker>=len(attacks) || worker>=len(alive) || !alive[worker] {continue}
  if !native_builder_reposition(world,assets,world.units[worker],&motions[worker],world.units[building_index],worker,motions,alive) {
   build_orders[worker]={};move_order_clear(&orders[worker]);attacks[worker]={}
   if failed!=nil {append(failed,worker)}
   continue
  }
  build_orders[worker]={};move_order_clear(&orders[worker]);attacks[worker]={}
  _=native_motion_start(assets.script,&motions[worker],world.units[worker].kind,2)
 }
}

release_completed_builders :: proc(assets: ^Unit_Assets, world: ^Pud, alive: []bool, motions: []Native_Motion, orders: []Move_Order, attacks: []Attack_Order, construction: []Construction_State, build_orders: []Build_Order) {
 for _,building_index in construction {release_completed_builders_at(assets,world,alive,motions,orders,attacks,construction,build_orders,building_index)}
}

trace_motion_events :: proc(index: int, kind, state: u8, result: Motion_Result) {
	if result.events&MOTION_EVENT_SOUND != 0 {fmt.printf("Script event: unit #%d kind %d state %d sound callback id %d\n",index,kind,state,result.sound_id)}
	if result.events&MOTION_EVENT_ORDER_ACTION != 0 {fmt.printf("Script event: unit #%d kind %d state %d order action callback\n",index,kind,state)}
	if result.events&MOTION_EVENT_NEUTRALIZE != 0 {fmt.printf("Script event: unit #%d kind %d state %d owner becomes neutral\n",index,kind,state)}
}

start_native_effect :: proc(script: []u8,anchor: Native_Motion,kind: u8,offset_y: i16=0) -> Death_Effect {
    effect:=Death_Effect{motion=Native_Motion{x=anchor.x,y=anchor.y+offset_y},kind=kind}
    effect.active=native_effect_motion_start(script,&effect.motion,kind,0)
    return effect
}

start_death_effect :: proc(script: []u8,anchor: Native_Motion) -> Death_Effect {
    // 004aed70 creates type 0x217 at the unit anchor, eight pixels upward.
    return start_native_effect(script,anchor,0x17,-8)
}

tick_native_effect :: proc(script: []u8,effect: ^Death_Effect) {
    if !effect.active {return}
    result:=native_motion_tick(script,&effect.motion,0,false)
    if !result.valid {effect.active=false;return}
    if result.checkpoint {
        if effect.motion.state==0 {
            kind:=int(effect.kind)
            if kind>=len(PROJECTILE_CLASS_UPDATE_CLASS) {effect.active=false;return}
            update_class:=int(PROJECTILE_CLASS_UPDATE_CLASS[kind])
            if update_class>=len(PROJECTILE_UPDATE_SCRIPT_STATE) || !native_effect_motion_start(script,&effect.motion,effect.kind,PROJECTILE_UPDATE_SCRIPT_STATE[update_class]) {effect.active=false}
        } else {
            effect.active=false
        }
    }
}

native_pool_first_free_slot :: proc(projectiles: []Projectile,death_effects,impact_effects: []Death_Effect) -> int {
	for slot in 0..<PROJECTILE_POOL_CAPACITY {
		if slot>=len(projectiles) || slot>=len(death_effects) || slot>=len(impact_effects) {return -1}
		if !projectiles[slot].active && !death_effects[slot].active && !impact_effects[slot].active {return slot}
	}
	return -1
}

native_pool_has_capacity :: proc(projectiles: []Projectile,death_effects,impact_effects: []Death_Effect) -> bool {
	return native_pool_first_free_slot(projectiles,death_effects,impact_effects)>=0
}

spawn_native_effect :: proc(script: []u8,effects,other_effects: []Death_Effect,projectiles: []Projectile,anchor: Native_Motion,kind: u8) {
	slot:=native_pool_first_free_slot(projectiles,effects,other_effects)
	if slot>=0 {effects[slot]=start_native_effect(script,anchor,kind)}
}

tick_projectile_visual :: proc(script: []u8,shot: ^Projectile) -> Motion_Result {
    if shot.visual.pc==0 {
        if shot.weapon_type<0 || shot.weapon_type>=len(PROJECTILE_GROUP_NAME) {return {valid=false}}
        dx:=int(shot.aim_x)-int(shot.x);dy:=int(shot.aim_y)-int(shot.y)
        shot.visual.direction=motion_facing_toward(dx,dy)
        if !native_effect_motion_start(script,&shot.visual,u8(shot.weapon_type),0) {return {valid=false}}
    }
    result:=native_motion_tick(script,&shot.visual,0,false)
    if result.valid && result.checkpoint && shot.visual.state==0 && shot.weapon_type>=0 && shot.weapon_type<len(PROJECTILE_CLASS_UPDATE_CLASS) {
        update_class:=int(PROJECTILE_CLASS_UPDATE_CLASS[shot.weapon_type])
        if update_class<len(PROJECTILE_UPDATE_SCRIPT_STATE) {
            shot.handler_state&=0xfd
            shot.update_class=u8(update_class)
            _=native_effect_motion_start(script,&shot.visual,u8(shot.weapon_type),PROJECTILE_UPDATE_SCRIPT_STATE[update_class])
        }
    }
    return result
}

start_projectile_visual_terminal :: proc(script: []u8,shot: ^Projectile,state: u8) {
    if shot.weapon_type<0 || shot.weapon_type>=len(PROJECTILE_GROUP_NAME) ||
       !native_effect_motion_start(script,&shot.visual,u8(shot.weapon_type),state) {
        shot.active=false
        return
    }
}

unit_at_tile :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, x,y: int) -> int {
	for unit,index in world.units {
		if index>=len(alive) || index>=len(motions) || !alive[index] || unit_is_start_location_marker(unit.kind) { continue }
		w,h:=unit_footprint(assets,unit.kind);ux,uy:=motion_tile_anchor(motions[index],unit,assets)
		if x>=ux && y>=uy && x<ux+w && y<uy+h { return index }
	}
	return -1
}

fog_unit_at_tile :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, fog: ^Fog_Of_War, invisibility_ticks: []int, local_player, x, y: int) -> int {
	for unit,index in world.units {
		if index >= len(alive) || !alive[index] || index >= len(motions) || unit_is_start_location_marker(unit.kind) { continue }
		if !fog_entity_visible_with_invisibility(fog, unit, motions[index], assets, invisibility_ticks, index, local_player) { continue }
		w,h:=unit_footprint(assets,unit.kind);ux,uy:=motion_tile_anchor(motions[index],unit,assets)
		if x>=ux && y>=uy && x<ux+w && y<uy+h { return index }
	}
	return -1
}

gameplay_selectable_entity :: proc(assets: ^Unit_Assets, campaign, mission: int, unit: Placed_Unit, local_player: int, include_buildings: bool) -> bool {
	if unit_is_start_location_marker(unit.kind) || !campaign_objective_selectable_unit(campaign, mission, unit, local_player) {return false}
	base_kind := unit_base_kind(unit.kind)
	if !include_buildings && int(base_kind) < len(assets.rules) && assets.rules[base_kind].flags&0x20 != 0 {return false}
	return true
}

gameplay_selectable_entity_visible :: proc(assets: ^Unit_Assets, fog: ^Fog_Of_War, invisibility_ticks: []int, entity_index, campaign, mission: int, unit: Placed_Unit, motion: Native_Motion, local_player: int, include_buildings: bool) -> bool {
	if !gameplay_selectable_entity(assets, campaign, mission, unit, local_player, include_buildings) {return false}
	if entity_index < 0 {return false}
	return fog_entity_visible_with_invisibility(fog, unit, motion, assets, invisibility_ticks, entity_index, local_player)
}

gameplay_selection_combine :: proc(selected_flags, hits: []bool, additive, toggle_hits: bool) -> (primary, count: int) {
	if !additive { for &selected in selected_flags { selected = false } }
	for hit, index in hits {
		if !hit || index >= len(selected_flags) { continue }
		if additive && toggle_hits { selected_flags[index] = !selected_flags[index] }
		else { selected_flags[index] = true }
	}
	primary = -1
	for selected, index in selected_flags {
		if !selected { continue }
		if primary < 0 { primary = index }
		count += 1
	}
	return
}

remove_dead_unit :: proc(world: ^Pud, assets: ^Unit_Assets, index: int, alive: []bool, hit_points: []int, motions: []Native_Motion, script: []u8, death_effects,impact_effects: []Death_Effect, attacks: []Attack_Order, orders: []Move_Order, projectiles: []Projectile, selected: ^int,emit_effect:bool=true) {
	if index<0 || index>=len(alive) || !alive[index] {return}
	if index<len(world.units) {
		_ = native_ai_unit_kind_count_apply_unit(world,world.units[index],-1)
		_ = native_ai_condition_counter_apply_unit(world,assets,world.units[index],-1)
	}
	if emit_effect && index<len(motions) && (index>=len(world.units) || world.units[index].kind!=103 && world.units[index].kind!=104) {
        // 004aed70 places this effect at the unit anchor minus eight pixels vertically.
		slot:=native_pool_first_free_slot(projectiles,death_effects,impact_effects)
		if slot>=0 {death_effects[slot]=start_death_effect(script,motions[index])}
    }
    if index<len(motions) {native_lumber_release_claim(world,&motions[index])}
    alive[index]=false;hit_points[index]=0
    if index<len(motions) {motions[index].mine_entry_stage=0;tanker_motion_clear(&motions[index]);if motions[index].ground_step {finish_ground_step(&motions[index])}}
	for &candidate,attacker in attacks {
		if attacker==index || candidate.target==index {candidate.active=false;delete(orders[attacker].path);orders[attacker]={}}
	}
	for &pending in projectiles {if pending.target==index && pending.weapon_type!=1 && pending.weapon_type!=2 {pending.active=false}}
	if selected^==index {selected^=-1}
}

apply_projectile_splash :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, hit_points, unholy_armor_ticks: []int, death_effects,impact_effects: []Death_Effect, attacks: []Attack_Order, orders: []Move_Order, projectiles: []Projectile, selected: ^int, shot: Projectile, rng_state: ^u32, statuses:[16]u8={}, relationships:[16][8]u8={},tree:Native_Tree_Table={},tables:Native_Demolition_Tables={}) {
    _=native_map_wall_damage(world,tree,tables,int(shot.x),int(shot.y),shot.damage,true)
	if shot.attacker<0 || shot.attacker>=len(world.units) {return}
	for victim,victim_index in world.units {
		// Native 004afb50 excludes the projectile's owner pointer, but it does
		// not filter by player ownership; allied units can take splash damage.
		if !alive[victim_index] || victim_index==shot.attacker {continue}
		vx,vy:=int(motions[victim_index].x-shot.x),int(motions[victim_index].y-shot.y)
		distance_sq:=max(vx*vx,vy*vy)
		if distance_sq>=0x700 {continue}
		armor:=0
		if int(victim.kind)<len(assets.rules) {armor=assets.rules[victim.kind].armor}
		armor_mode:=u8(255)
		if shot.weapon_type>=0 && shot.weapon_type<len(PROJECTILE_CLASS_ARMOR_MODE) {armor_mode=PROJECTILE_CLASS_ARMOR_MODE[shot.weapon_type]}
		damage:=native_splash_damage(int(shot.damage),armor,distance_sq,armor_mode,rng_state)
		record_combat_aggressor(world,assets,alive,attacks,statuses,relationships,victim_index,shot.attacker)
		if !native_unit_damage_eligible(int(world.units[shot.attacker].owner),int(victim.owner),0,native_spell_invulnerability_gate(unholy_armor_ticks,victim_index),damage,false,false,0) {continue}
		hit_points[victim_index]=max(0,hit_points[victim_index]-int(damage))
		fmt.printf("Explosion hit: #%d -> #%d for %d damage (%d HP left)\n",shot.attacker,victim_index,damage,hit_points[victim_index])
		if hit_points[victim_index]==0 {remove_dead_unit(world,assets,victim_index,alive,hit_points,motions,assets.script,death_effects,impact_effects,attacks,orders,projectiles,selected)}
	}
}

native_ai_plan_dispatch_move :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, moving, goal_x, goal_y: int) -> (Move_Order, bool) {
	path,reachable:=find_move_route(world,assets,motions,alive,moving,goal_x,goal_y)
	if reachable { return Move_Order{path=path,active=len(path)>0},true }
	if moving<0 || moving>=len(world.units) { return {},false }
	// PUD terrain omits runtime object occupancy. Search nearby open cells when
	// the native order points directly at a unit occupying its goal tile.
	for radius in 1..=8 {
		for y in -radius+1..=radius {
			x,y2:=goal_x-radius,goal_y+y
			if move_point_clear(world,assets,motions,alive,moving,x,y2) {
				path,reachable=find_move_route(world,assets,motions,alive,moving,x,y2)
				if reachable { return Move_Order{path=path,active=len(path)>0},true }
				delete(path)
			}
		}
		for x in -radius+1..=radius {
			x2,y:=goal_x+x,goal_y+radius
			if move_point_clear(world,assets,motions,alive,moving,x2,y) {
				path,reachable=find_move_route(world,assets,motions,alive,moving,x2,y)
				if reachable { return Move_Order{path=path,active=len(path)>0},true }
				delete(path)
			}
		}
		for step in 0..<radius*2 {
			x2,y:=goal_x+radius,goal_y+radius-1-step
			if move_point_clear(world,assets,motions,alive,moving,x2,y) {
				path,reachable=find_move_route(world,assets,motions,alive,moving,x2,y)
				if reachable { return Move_Order{path=path,active=len(path)>0},true }
				delete(path)
			}
		}
		for step in 0..<radius*2 {
			x2,y:=goal_x+radius-1-step,goal_y-radius
			if move_point_clear(world,assets,motions,alive,moving,x2,y) {
				path,reachable=find_move_route(world,assets,motions,alive,moving,x2,y)
				if reachable { return Move_Order{path=path,active=len(path)>0},true }
				delete(path)
			}
		}
	}
	return {},false
}

// Dispatch recovered computer profile waypoints. Combat acquisition and
// interruption/resumption are handled by the shared match order layer.
native_ai_dispatch_profile_tick :: proc(runtime: ^Ai_Profile_Runtime, world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, order_states: ^[]Ai_Unit_Order_State, resume_states: ^[]Ai_Strategic_Resume_State, statuses: [16]u8) -> int {
	if world.width!=world.height || world.width<8 || len(world.terrain_flags)!=world.width*world.height || len(world.region_ids)!=world.width*world.height || len(assets.movement_masks)<3 { return 0 }
	for len(order_states^) < len(world.units) { order_states^=append_value(Ai_Unit_Order_State,order_states^,Ai_Unit_Order_State{}) }
	for len(resume_states^) < len(world.units) { resume_states^=append_value(Ai_Strategic_Resume_State,resume_states^,Ai_Strategic_Resume_State{}) }
	active: [8]u8
	priorities: [8]u16
	has_units: [8]bool
	for player in 0..<8 { active[player]=statuses[player] }
	for unit,index in world.units {
		if index>=len(alive) || !alive[index] || unit.owner>=8 || int(unit.kind)>=len(assets.rules) { continue }
		type_flags:=assets.rules[unit.kind].flags
		if type_flags&0x20==0 { priorities[unit.owner]+=1 }
		has_units[unit.owner]=true
	}
	for unit,index in world.units {
		if index>=len(motions) || index>=len(order_states^) || int(unit.kind)>=len(assets.rules) { continue }
		state:=&order_states^[index]
		state.type_flags=assets.rules[unit.kind].flags
		x,y:=motion_tile_anchor(motions[index],unit,assets)
		state.x,state.y=i16(x),i16(y)
		state.unit_status=0
		if index>=len(alive) || !alive[index] { state.unit_status=1 }
		if index<len(orders) && orders[index].active || index<len(attacks) && attacks[index].active { state.order_status=2 }
		else if state.order_status==2 { state.order_status=0 }
	}
	sectors: []Ai_Territory_Sector
	sector_width,sector_height:=0,0
	sectors_ready:=false
	defer delete(sectors)
	dispatched:=0
	for player in 0..<8 {
		if !runtime.active[player] || statuses[player]!=1 || !has_units[player] { continue }
		requests:=native_ai_take_unit_dispatch_requests(&runtime.states[player],true,true)
		if requests.count==0 { continue }
		opponent:=native_ai_select_opponent(active,priorities)
		if opponent<0 { continue }
		target_candidates:=make([]Ai_Target_Candidate,len(world.units));target_count:=0
		lane0_units:=make([]Ai_Lane0_Unit,len(world.units));lane0_count:=0
		for unit,index in world.units {
			if index>=len(alive) || index>=len(motions) || !alive[index] || int(unit.owner)!=opponent || int(unit.kind)>=len(assets.rules) { continue }
			x,y:=motion_tile_anchor(motions[index],unit,assets)
			span_x,span_y:=unit_footprint(assets,unit.kind)
			region:u16=0
			if x>=0 && y>=0 && x<world.width && y<world.height { region=world.region_ids[y*world.width+x] }
			flags:=assets.rules[unit.kind].flags
			target_candidates[target_count]=Ai_Target_Candidate{kind=unit.kind,flags=flags,x=i16(x),y=i16(y),span_x=i16(span_x),span_y=i16(span_y),region=region}
			target_count+=1
			lane0_units[lane0_count]=Ai_Lane0_Unit{kind=unit.kind,flags=flags,x=i16(x),y=i16(y),span_x=i16(span_x),span_y=i16(span_y),region=region}
			lane0_count+=1
		}
		own_indices:=make([]int,len(world.units));own_count:=0
		for unit,index in world.units {
			if index<len(alive) && index<len(motions) && alive[index] && unit.owner==u8(player) && int(unit.kind)<len(assets.rules) { own_indices[own_count]=index;own_count+=1 }
		}
		own_states:=make([]Ai_Unit_Order_State,own_count)
		for request_index in 0..<int(requests.count) {
			request:=requests.entries[request_index]
			if request.strategy_lane==0 && !sectors_ready {
				sectors,sector_width,sector_height=native_ai_live_territory_sectors(world,assets,motions,alive)
				sectors_ready=true
			}
			for _ in 0..<int(request.repetitions) {
				for local_index in 0..<own_count {
					global_index:=own_indices[local_index]
					own_states[local_index]=order_states^[global_index]
				}
				result:=native_ai_dispatch_batch(request.strategy_lane,request.unit_limit,active,priorities,target_candidates[:target_count],lane0_units[:lane0_count],sectors,sector_width,sector_height,own_states,world.width,world.terrain_flags,world.region_ids,[3]u16{assets.movement_masks[0],assets.movement_masks[1],assets.movement_masks[2]})
				dispatched+=result.processed
				for local_index in 0..<own_count {
					global_index:=own_indices[local_index]
					previous_status:=order_states^[global_index].order_status
					state:=own_states[local_index]
					order_states^[global_index]=state
					if state.order_status!=2 || previous_status==2 || global_index>=len(orders) || global_index>=len(attacks) { continue }
					move_order_clear(&orders[global_index])
					attacks[global_index].active=false
					goal,reachable:=native_ai_plan_dispatch_move(world,assets,motions,alive,global_index,int(state.goal_x),int(state.goal_y))
					resume_states^[global_index]=Ai_Strategic_Resume_State{goal_x=state.goal_x,goal_y=state.goal_y,has_goal=reachable}
					if reachable { orders[global_index]=goal }
					else { delete(goal.path) }
				}
			}
		}
		delete(target_candidates);delete(lane0_units);delete(own_indices);delete(own_states)
	}
	return dispatched
}

native_ai_resume_strategic_orders :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, resume_states: []Ai_Strategic_Resume_State, statuses: [16]u8) -> int {
	resumed := 0
	for &state,index in resume_states {
		if !state.suspended { continue }
		if index>=len(world.units) || index>=len(alive) || !alive[index] || int(world.units[index].owner)>=8 || statuses[world.units[index].owner]!=1 {
			state.suspended=false
			continue
		}
		if index>=len(motions) || index>=len(orders) || index>=len(attacks) || index>=len(build_orders) || index>=len(harvest_orders) || attacks[index].active || orders[index].active || build_orders[index].active || harvest_orders[index].active { continue }
		goal,reachable:=native_ai_plan_dispatch_move(world,assets,motions,alive,index,int(state.goal_x),int(state.goal_y))
		state.suspended=false
		if reachable && goal.active {
			move_order_clear(&orders[index])
			orders[index]=goal
			resumed+=1
		} else { delete(goal.path) }
	}
	return resumed
}

run_session :: proc() {
    defer {if online_active || online_joined {online_leave()}}
    data_dir:="Warcraft II Remastered/x86/Data"
    if env,ok:=os.lookup_env("WAR2ARENA_DATA",context.temp_allocator);ok {data_dir=env}
    map_path:=""
    inspect_only,render_check,frontend_check,frontend_campaign_check,frontend_mission_check,frontend_briefing_check,frontend_scenario_check,frontend_load_check,frontend_options_check,campaign_result_check,intro_check,return_to_menu,verify_campaign_requested,verify_requested,verify_combat_requested,trace_script_events: bool
    hd:=true
    selected:=-1
    preview_state:=2
    preview_ticks:=0
    screenshot:="analysis/render-check.png"
    game_menu_check := false
    end_scenario_check:=0
    hud_group_check := false
    hud_transport_check:=false
    hud_build_check := 0
    worker_command_check := 0
    building_command_check := 0
    performance_check:=false
    performance_stall:=false
    performance_speed:=GAME_SPEED_COUNT-1
    performance_move:=false
    return_to_menu=arena_skip_intro
    args:=os.args[1:]
    i:=0
    for i<len(args) {
        switch args[i] {
        case "--data-dir","--map","--screenshot","--select","--preview-state","--preview-ticks","--performance-speed":
            if i+1>=len(args) {fmt.eprintln("Missing value for",args[i]);arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
            switch args[i] {
            case "--data-dir":data_dir=args[i+1]
            case "--map":map_path=args[i+1]
            case "--screenshot":screenshot=args[i+1]
            case:
                value,valid:=strconv.parse_int(args[i+1]);if !valid {fmt.eprintln("Invalid integer for",args[i]);arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
                switch args[i] {case "--select":selected=value;case "--preview-state":preview_state=value;case "--preview-ticks":preview_ticks=value;case "--performance-speed":if value<1 || value>GAME_SPEED_COUNT {return};performance_check=true;performance_speed=value-1}
            }
            i+=1
        case "--inspect":inspect_only=true
        case "--performance-check":performance_check=true
        case "--performance-stall":performance_check=true;performance_stall=true
        case "--performance-move":performance_check=true;performance_move=true
        case "--frontend-check":frontend_check=true
        case "--frontend-campaign-check":frontend_campaign_check=true
        case "--frontend-mission-check":frontend_mission_check=true
        case "--frontend-briefing-check":frontend_briefing_check=true
        case "--frontend-scenario-check":frontend_scenario_check=true
        case "--frontend-load-check":frontend_load_check=true
        case "--frontend-options-check":frontend_options_check=true
        case "--campaign-result-check":campaign_result_check=true
        case "--return-to-menu":return_to_menu=true
        case "--verify-campaign":verify_campaign_requested=true
        case "--intro-check":intro_check=true
        case "--trace-script-events":trace_script_events=true
        case "--render-check":render_check=true
        case "--game-menu-check":game_menu_check=true;render_check=true;screenshot="analysis/game-menu-check.png"
        case "--surrender-check":end_scenario_check=1;render_check=true;screenshot="analysis/surrender-check.png"
        case "--exit-program-check":end_scenario_check=2;render_check=true;screenshot="analysis/exit-program-check.png"
        case "--hud-production-check":building_command_check=1;render_check=true;screenshot="analysis/hud/production-click-check.png"
        case "--hud-research-check":building_command_check=2;render_check=true;screenshot="analysis/hud/research-click-check.png"
        case "--hud-production-cancel-check":building_command_check=3;render_check=true;screenshot="analysis/hud/production-cancel-check.png"
        case "--hud-research-cancel-check":building_command_check=4;render_check=true;screenshot="analysis/hud/research-cancel-check.png"
        case "--hud-research-card-check":building_command_check=5;render_check=true;screenshot="analysis/hud/research-card-check.png"
        case "--hud-construction-cancel-card-check":building_command_check=6;render_check=true;screenshot="analysis/hud/construction-cancel-card-check.png"
        case "--hud-construction-cancel-check":building_command_check=7;render_check=true;screenshot="analysis/hud/construction-cancel-check.png"
        case "--hud-construction-cancel-key-check":building_command_check=8;render_check=true;screenshot="analysis/hud/construction-cancel-key-check.png"
        case "--hud-worker-repair-check":worker_command_check=1;render_check=true;screenshot="analysis/hud/worker-repair-check.png"
        case "--hud-worker-return-check":worker_command_check=2;render_check=true;screenshot="analysis/hud/worker-return-check.png"
        case "--hud-worker-harvest-check":worker_command_check=3;render_check=true;screenshot="analysis/hud/worker-harvest-check.png"
        case "--hud-build-cancel-check":hud_build_check=4;render_check=true;screenshot="analysis/hud/build-cancel-check.png"
        case "--hud-build-placement-check":hud_build_check=3;render_check=true;screenshot="analysis/hud/build-placement-check.png"
        case "--hud-build-check":hud_build_check=1;render_check=true;screenshot="analysis/hud/build-menu-check.png"
        case "--hud-advanced-build-check":hud_build_check=2;render_check=true;screenshot="analysis/hud/advanced-build-menu-check.png"
        case "--hud-transport-check":hud_transport_check=true;render_check=true;screenshot="analysis/hud-transport-check.png"
        case "--hud-group-check":hud_group_check=true;render_check=true;screenshot="analysis/hud-group-check.png"
        case "--verify-native":verify_requested=true
        case "--verify-combat":verify_combat_requested=true
        case "--classic":hd=false
        case "--help":fmt.println("war2arena [--data-dir PATH] [--map PATH] [--inspect] [--render-check] [--game-menu-check] [--hud-group-check] [--hud-build-check] [--hud-advanced-build-check] [--hud-build-placement-check] [--hud-build-cancel-check] [--hud-worker-repair-check] [--hud-worker-return-check] [--hud-worker-harvest-check] [--hud-production-check] [--hud-research-check] [--hud-production-cancel-check] [--hud-research-cancel-check] [--hud-research-card-check] [--frontend-check] [--frontend-campaign-check] [--frontend-mission-check] [--frontend-briefing-check] [--frontend-scenario-check] [--frontend-load-check] [--frontend-options-check] [--campaign-result-check] [--verify-campaign] [--intro-check] [--trace-script-events] [--screenshot PATH] [--verify-native] [--verify-combat] [--classic] [--select INDEX] [--preview-state 1..5] [--preview-ticks COUNT]\nLaunch without --map to play the 11-second logo and roughly 110-second intro before the title menu. Escape skips a movie. --frontend-check captures the Remastered six-choice title menu; --frontend-campaign-check captures the four campaign choices; --frontend-mission-check captures the mission picker; --frontend-briefing-check captures an expansion mission briefing; --frontend-scenario-check captures the custom map picker; --frontend-load-check captures the Load Game page; --frontend-options-check captures gameplay-speed choices. Human and Orc missions 1 track Farm/Barracks objectives; Tides of Darkness Human mission 2 tracks the captured Archer rescue and Circle escort, mission 3 tracks one Shipyard and four Oil Platforms, mission 5 tracks Tol Barad and Dun Modr elimination, mission 8 tracks Castle construction and hostile-force elimination, and mission 9 tracks Uther's Circle escort, and mission 10 tracks Transport passenger delivery, and mission 11 tracks Mage and Peasant rescue and Alterac's defeat; Human missions 4, 6, and 13, Orc mission 4, and Beyond the Dark Portal Human mission 1 tracks the Turalyon and Danath rescues and Alleria's Circle return; mission 3 tracks enemy Strongholds and Fortresses plus Turalyon reaching the Dark Portal; mission 6 tracks Bleeding Hollow and Turalyon and Danath returning to the Circle; mission 7 tracks Deathwing, his lair, and the survival of Khadgar, Alleria, and Kurdran; mission 8 tracks hostile-force elimination; mission 9 tracks the Shadowmoon Fortress and Mystic Sanctum; mission 10 tracks the Orc siege and all five heroes; mission 11 tracks enemy elimination and all three heroes; mission 12 requires Khadgar to destroy the Dark Portal and survive. Supported missions save results and return to the menu on Enter. Winning a mission unlocks the next mission in that campaign; completed missions remain replayable. --campaign-result-check renders a mission-result screen; --verify-campaign checks implemented objective and saved-progress rules. --return-to-menu opens the menu without replaying the intro. --intro-check tests five seconds of intro playback. Arrows: pan; wheel: zoom; click: select; left-drag: box-select; right-click: move or attack; rescue campaign targets, including Mages and Peasants in Human mission 11 and Turalyon and Danath in Beyond the Dark Portal Human mission 1; escort Turalyon to the Dark Portal in Beyond the Dark Portal Human mission 3, and order Turalyon and Danath to the Circle in mission 6; attack the Dark Portal with Khadgar in Beyond the Dark Portal Human mission 12; rescue the Alterac Mage in Beyond the Dark Portal Orc mission 10 and return him to the Circle; capture Dragons and the Dragon Roost in Beyond the Dark Portal Orc mission 5; recruit Thunderlords at their village and rescue Shattered Hand in Beyond the Dark Portal Orc mission 2; or load/unload Alterac Peasants in Tides of Darkness Human mission 10. Click-drag the minimap to recenter; the left HUD shows resources, map, unit health/stats, and available commands. Worker icons issue movement, combat, repair, harvesting, return-cargo and build commands. Caster and production controls start available spells, training and research. Command hotkeys are editable under Options > Edit Hotkeys, with Original and QWERTY Grid presets. Default B opens basic buildings and V opens advanced buildings. Escape returns to the worker card. Click an icon, then left-click a clear footprint. Escape or right-click cancels. Right-click a gold mine or forest tile with a peasant/peon to gather and deliver resources. Production, research and spells have individual editable hotkeys shown on their cards. P trains a Peasant or Peon at a selected Town Hall. F5/F9: classic/HD. F8: footprints. Preview controls require --render-check. Space: pause. F11: quick-save. F12: load. Esc/F10: game menu (Escape first cancels targeting). +/-: game speed.");return
        case:fmt.eprintln("Unknown option:",args[i]);arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return
        }
        i+=1
    }
    if verify_requested {if !verify_native(data_dir) {arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return};return}
    if verify_combat_requested {if !verify_native_combat() {arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return};return}
    if verify_campaign_requested {fmt.println("Verifying campaign objective logic...");if !verify_campaign_logic() {fmt.eprintln("Campaign objective verification failed.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return};fmt.println("Campaign objective and saved-progress checks passed.");return}
    if frontend_check {
        _,_ = run_frontend(data_dir,"analysis/frontend-check.png")
        return
    }
    if frontend_campaign_check {
        _,_ = run_frontend(data_dir,"analysis/frontend-campaign-check.png",false,0,true)
        return
    }
    if frontend_mission_check {
        _,_ = run_frontend(data_dir,"analysis/frontend-mission-check.png",false,0,false,true)
        return
    }
    if frontend_briefing_check {
        _,_ = run_frontend(data_dir,"analysis/frontend-briefing-check.png",false,0,false,false,true)
        return
    }
    if frontend_scenario_check {
        _,_ = run_frontend(data_dir,"analysis/frontend-scenario-check.png",false,0,false,false,false,true)
        return
    }
    if frontend_load_check {
        _,_ = run_frontend(data_dir,"analysis/frontend-load-check.png",false,0,false,false,false,false,true)
        return
    }
    if frontend_options_check {
        _,_ = run_frontend(data_dir,"analysis/frontend-options-check.png",false,0,false,false,false,false,false,true)
        return
    }
    if intro_check {
        _,_ = run_frontend(data_dir,"",false,5)
        return
    }
    if campaign_result_check {
		map_path=fmt.tprintf("%s/Campaign/Human/HUMAN01.PUD",data_dir)
		render_check=true
		screenshot="analysis/campaign-result-check.png"
	}
    queued_map:=arena_next_map;arena_next_map="";defer delete(queued_map)
    if queued_map!="" {map_path=queued_map}
    else if arena_skip_intro {map_path=""} // Returning to a menu must not replay a CLI/editor --map.
    if map_path=="" && !inspect_only && !render_check {
        selected_map,launch:=run_frontend(data_dir,"",!return_to_menu)
        if !launch {return}
        map_path=selected_map
    }
    if map_path=="" {map_path=fmt.tprintf("%s/Maps/Cramped BNE.pud",data_dir)}
    game_settings:=game_settings_load(game_settings_path())
    if performance_check {game_settings.game_speed=performance_speed}
    hd=hd && !game_settings.classic_graphics
	mine_order_flash={}
    move_feedback={}
	hotkeys_ensure(data_dir)
    loaded_save:=Game_Save{}
	save_loaded:=false
	if strings.has_suffix(strings.to_lower(map_path,context.temp_allocator),".w2save") {
		loaded_save,save_loaded=game_save_load(map_path)
		if !save_loaded {fmt.eprintln("Invalid or incomplete saved game:",map_path);arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
		map_path=loaded_save.map_path
		selected=loaded_save.selected
	}
	world,ok:=Pud{},false
	if save_loaded {world=loaded_save.world;loaded_save.world={}}
	else {world,ok=load_pud(map_path)}
	if save_loaded {ok=true}
    if !ok {fmt.eprintln("Invalid or missing PUD:",map_path,"\nSupply your Warcraft II x86/Data directory using --data-dir or WAR2ARENA_DATA.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
    defer destroy_pud(&world)
	defer game_save_destroy(&loaded_save)
    if custom_setup_pending && !save_loaded && !online_active {
        if error:=custom_scenario_apply_tileset(&world,custom_setup_tileset);error!="" {
            fmt.eprintln("Cannot change the custom scenario tileset:",error)
            custom_setup_pending=false
            arena_last_error="The selected map could not use that tileset. Choose a different tileset or map."
            return
        }
    }
    if !online_active && strings.has_suffix(strings.to_lower(map_path,context.temp_allocator),".wcamap") && !(custom_setup_pending && custom_setup_units==1) {prepare_arena_singleplayer_starts(&world)}
    if online_active {worker_prepare_starting_units(&world,online_state.lobby.players,online_state.lobby.settings.army)}
    scenario_statuses:=native_ai_scenario_player_statuses(world.player_owner_type)
    offline_setup:=native_ai_offline_scenario_player_setup(scenario_statuses)
    setup_rng:=u32(sdl.GetTicks())
    if custom_setup_pending && !save_loaded && !online_active {
        custom_setup,setup_ok:=native_custom_player_setup(scenario_statuses,custom_setup_opponents,custom_setup_location==1,&setup_rng)
        if !setup_ok {custom_setup_pending=false;arena_last_error="The selected map has no available player slot.";return}
        offline_setup=custom_setup
    }
    offline_relationships:=native_ai_offline_relationship_rows(offline_setup.statuses)
    if world.arena_teams_configured {for a in 0..<8 {for b in 0..<8 {
        if offline_setup.statuses[a]<=1 && offline_setup.statuses[b]<=1 {offline_relationships[a][b]=1 if world.arena_teams[a]==world.arena_teams[b] else 0}
    }}}
	campaign_kind,campaign_mission:=campaign_identity_from_map_path(map_path)
	if !save_loaded {_ = native_campaign_apply_scenario_masks(&world,campaign_kind,campaign_mission)}
	campaign_objective_active:=campaign_objectives_supported(campaign_kind,campaign_mission)
	campaign_local_player:=int(offline_setup.human_slot)
    if custom_setup_pending && !save_loaded && !online_active {
        race:=custom_scenario_resolve_race(custom_setup_race,&setup_rng)
        custom_scenario_apply_resources(&world,custom_setup_resources,custom_setup_units==1,&setup_rng)
        if campaign_local_player < 8 {
            world.player_side[campaign_local_player] = race
        }
        custom_scenario_prepare_units(&world,offline_setup.statuses,custom_setup_units==1)
    }
    custom_setup_pending = false
    if !save_loaded {world.ai_unit_kind_counts=native_ai_unit_kind_counts_for_world(&world)}
    if online_active {campaign_local_player=online_seat if online_seat<8 else 0;campaign_kind=-1;campaign_mission=-1}
	if save_loaded {campaign_kind,campaign_mission=loaded_save.campaign_kind,loaded_save.campaign_mission;campaign_local_player=loaded_save.campaign_local_player}
	campaign_hostiles:=campaign_hostile_players(&world,offline_setup.statuses,campaign_local_player)
    fmt.printf("%s: %dx%d, era %d, %d placed units\n",world.description,world.width,world.height,world.era,len(world.units))
    if inspect_only {
        resource_totals:=Player_Resources{}
        for resources in world.player_resources {
            resource_totals.gold+=resources.gold
            resource_totals.lumber+=resources.lumber
            resource_totals.oil+=resources.oil
        }
        fmt.printf("PUD starting resource totals: %d gold, %d lumber, %d oil across 16 slots\n",resource_totals.gold,resource_totals.lumber,resource_totals.oil)
        player_unit_counts: [16]int
        for unit in world.units {
            if int(unit.owner)<len(player_unit_counts) {player_unit_counts[unit.owner]+=1}
        }
		fmt.println("Native AI unit-kind counts per player [peon, shipyard, keep, castle]:")
		kind_counts := world.ai_unit_kind_counts
		for player in 0..<16 {
			if kind_counts.peons[player]!=0 || kind_counts.shipyards[player]!=0 || kind_counts.keeps[player]!=0 || kind_counts.castles[player]!=0 || player_unit_counts[player]>0 {
				fmt.printf("  %d: peons=%d shipyards=%d keeps=%d castles=%d\n",player,kind_counts.peons[player],kind_counts.shipyards[player],kind_counts.keeps[player],kind_counts.castles[player])
			}
		}
        fmt.printf("Native default offline assignment: local slot %d\n",offline_setup.human_slot)
        unit_rules: []Unit_Rule
        counters_available:=read_json("analysis/units/rules.json",&unit_rules)
        if counters_available {
            defer delete(unit_rules)
            counter_units:=make([]Ai_Condition_Unit_Entry,len(world.units))
            defer delete(counter_units)
            for source,index in world.units {
                type_flags:u32=0
                if int(source.kind)<len(unit_rules) {type_flags=unit_rules[source.kind].flags}
                if len(world.unit_data_overrides)==5694 && int(source.kind)<110 {
                    type_flags=u32le(world.unit_data_overrides,5254+int(source.kind)*4)
                }
                counter_units[index]=Ai_Condition_Unit_Entry{kind=source.kind,owner=source.owner,value=source.value,type_flags=type_flags}
            }
            initial_counters:=native_ai_initial_condition_counters(counter_units)
            fmt.println("Native AI condition-counter tuple per player [0091b9ec, 0091ba0c, 0091ba2c] at scenario start:")
            for player in 0..<8 {
                counters:=initial_counters[player]
				if counters.b9ec!=0 || counters.ba0c!=0 || counters.ba2c!=0 || player_unit_counts[player]>0 || offline_setup.statuses[player]==0 || offline_setup.statuses[player]==1 {
                    fmt.printf("  %d: [%d, %d, %d]\n",player,counters.b9ec,counters.ba0c,counters.ba2c)
                }
            }
        }
        fmt.println("Native default-offline relationship rows [1=allied, 0=hostile], first eight slots:")
        for player in 0..<8 {
            if offline_setup.statuses[player]!=0 && offline_setup.statuses[player]!=1 {continue}
            fmt.printf("  %d:",player)
            for other in 0..<8 {fmt.printf(" %d",offline_relationships[player][other])}
            fmt.println()
        }
        fmt.println("PUD player slots (raw OWNR/SIDE/AIPL plus native scenario/offline statuses):")
        for player in 0..<16 {
            if world.player_owner_type[player]!=0xff || world.player_ai_profile[player]!=0xff || player_unit_counts[player]>0 {
                fmt.printf("  %d: owner=%d scenario_status=%d offline_status=%d side=%d ai=%d units=%d\n",player,world.player_owner_type[player],scenario_statuses[player],offline_setup.statuses[player],world.player_side[player],world.player_ai_profile[player],player_unit_counts[player])
            }
        }
        if len(world.terrain_flags)>0 {
            frequency:=make(map[u16]int);defer delete(frequency)
            for flag in world.terrain_flags {frequency[flag]+=1}
            fmt.printf("SQM occupancy layer: %d cells, %d distinct raw flag values\n",len(world.terrain_flags),len(frequency))
            for rank in 0..<min(8,len(frequency)) {
                value:u16;count:=0
                for flag,n in frequency {if n>count {value=flag;count=n}}
                fmt.printf("  0x%04x: %d cells\n",value,count)
                frequency[value]=0
            }
        } else {fmt.println("SQM occupancy layer: absent")}
		if len(world.region_ids)>0 {
			region_count:=make(map[u16]bool);defer delete(region_count)
			for region in world.region_ids {region_count[region]=true}
			fmt.printf("REGM connected-region layer: %d cells, %d distinct region IDs\n",len(world.region_ids),len(region_count))
		} else {fmt.println("REGM connected-region layer: absent")}
        fmt.printf("Map unit-data overrides: %s (%d bytes); upgrade overrides: %s (%d bytes)\n", "active" if len(world.unit_data_overrides)>0 else "none", len(world.unit_data_overrides), "active" if len(world.upgrade_data_overrides)>0 else "none", len(world.upgrade_data_overrides))
        return
    }
    if !save_loaded && campaign_objective_is_xorc2(campaign_kind, campaign_mission) {
        // The installed scenario stores Dentarg in neutral slot 1, separate
        // from the player's opening Grunt in the local human slot.
        for &unit in world.units {
            if unit.kind == 23 && unit.owner == 1 { unit.owner = u8(campaign_local_player) }
        }
    } else if !save_loaded && campaign_objective_is_xhuman10(campaign_kind, campaign_mission) {
        // 2XHUM10.PUD stores its five protected Alliance heroes in neutral
        // slot 0. Put them under the local player's control for the siege.
        for &unit in world.units {
            hero := unit.kind == 20 || unit.kind == 22 || unit.kind == 24 || unit.kind == 44 || unit.kind == 46
            if hero && unit.owner == 0 { unit.owner = u8(campaign_local_player) }
        }
    }
    if !save_loaded && (campaign_objective_is_xorc2(campaign_kind, campaign_mission) || campaign_objective_is_xhuman10(campaign_kind, campaign_mission)) { world.ai_unit_kind_counts = native_ai_unit_kind_counts_for_world(&world) }
    if selected < -1 || selected>=len(world.units) || preview_state<1 || preview_state>5 || preview_ticks<0 || preview_ticks>10000 {fmt.eprintln("Invalid preview selection, state, or tick count");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
    cv4,cv_err:=os.read_entire_file(fmt.tprintf("analysis/terrain/%d.cv4",world.era),context.allocator)
    if cv_err!=nil || len(cv4)%42!=0 {fmt.eprintln("Run python tools/prepare_terrain.py first.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
    defer delete(cv4)
    for tile in world.tiles {if !(save_loaded && tile&NATIVE_TERRAIN_TILE_TAG!=0) && int(tile>>4)*42+int(tile&15)*2+2>len(cv4) {fmt.eprintln("Terrain group out of bounds:",tile);arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}}
	tree_table,tree_table_ok:=load_native_tree_table(data_dir,world.era)
	defer destroy_native_tree_table(&tree_table)
	if !tree_table_ok {fmt.eprintln("Tree harvesting is unavailable for this tileset.")}
    demolition_tables,demolition_tables_ok:=load_native_demolition_tables(data_dir,world.era,tree_table)
    defer destroy_native_demolition_tables(&demolition_tables)
    if !demolition_tables_ok {arena_last_error="Warcraft II terrain transition tables could not be loaded. Check the selected installation.";return}
    if !sdl.Init({.VIDEO}) {fmt.eprintln(sdl.GetError());arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return};defer {if arena_host_window==nil {sdl.Quit()} else {sdl.QuitSubSystem({.VIDEO})}}
    if !ttf.Init() {fmt.eprintln(sdl.GetError());arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return};defer ttf.Quit()
    window:=arena_host_window
 if window==nil {window=sdl.CreateWindow("War2Arena - Warcraft II data viewer",1280,800,{.HIDDEN,.RESIZABLE})}
    if window==nil {fmt.eprintln(sdl.GetError());arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return};defer {if arena_host_window==nil {sdl.DestroyWindow(window)}}
 _=sdl.SetWindowTitle(window,arena_player.Window_Title("Warcraft Arena - Warcraft II"))
 init_game_cursors(window,data_dir,!hd);defer destroy_game_cursors()
    renderer:=sdl.CreateRenderer(window,nil)
    if renderer==nil {fmt.eprintln(sdl.GetError());arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return};defer sdl.DestroyRenderer(renderer)
    paused_scene:Pause_Scene;defer pause_scene_destroy(&paused_scene)
    _=sdl.SetRenderLogicalPresentation(renderer,1280,800,.LETTERBOX)
	transition.Present(renderer,1280,800)
    _=sdl.SetRenderVSync(renderer,1)
    path,_:=strings.clone_to_cstring(fmt.tprintf("analysis/terrain/%d.png",world.era));defer delete(path)
    terrain:=img.LoadTexture(renderer,path)
    if terrain==nil {fmt.eprintln(sdl.GetError());arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return};defer sdl.DestroyTexture(terrain)
    _=sdl.SetTextureScaleMode(terrain,.NEAREST)
	// The installed classic terrain atlas contains the original 16 fog masks.
	// Magenta is its transparent color; no game artwork is redistributed.
	fog_path,_:=strings.clone_to_cstring(fmt.tprintf("%s/Art/hd/classic/classic_forest.png",data_dir),context.temp_allocator)
	fog_surface:=img.Load(fog_path)
	fog_masks: ^sdl.Texture
	if fog_surface!=nil {
		_=sdl.SetSurfaceColorKey(fog_surface,true,sdl.MapSurfaceRGB(fog_surface,255,0,255))
		fog_masks=sdl.CreateTextureFromSurface(renderer,fog_surface)
		sdl.DestroySurface(fog_surface)
		if fog_masks!=nil {_=sdl.SetTextureScaleMode(fog_masks,.NEAREST)}
	}
	defer {if fog_masks!=nil {sdl.DestroyTexture(fog_masks)}}
    _=sdl.SetRenderDrawBlendMode(renderer,sdl.BLENDMODE_BLEND)
    hud,hud_ok:=game_hud_create(renderer,data_dir,&world,terrain,cv4)
    defer game_hud_destroy(&hud)
    if !hud_ok {arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
	game_menu, game_menu_ok := game_menu_create(renderer,data_dir,world.player_side[campaign_local_player]==1,campaign_kind,campaign_mission)
	defer game_menu_destroy(&game_menu)
	if !game_menu_ok {fmt.eprintln("Could not load the game menu font.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
	game_menu.open = false
	campaign_result_labels: [3]Frontend_Label
	defer { for &label in campaign_result_labels { frontend_label_destroy(&label) } }
    assets,assets_ok:=load_unit_assets(renderer,world.era,data_dir)
    defer destroy_unit_assets(&assets)
    if !assets_ok {fmt.eprintln("Run python tools/prepare_units.py first.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
    if !apply_map_unit_overrides(&assets,world.unit_data_overrides) {fmt.eprintln("Invalid PUD unit-data override.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
	if len(world.unit_data_overrides)==5694 {
		for kind in 0..<110 { assets.ai_spatial_profile.territory_flags[kind]=world.unit_data_overrides[5144+kind] }
	}
    if !apply_map_upgrade_overrides(&assets,world.upgrade_data_overrides) {fmt.eprintln("Invalid PUD upgrade-data override.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
	if !save_loaded {world.ai_condition_counters=native_ai_condition_counters_for_world(&world,&assets)}
	ai_path:=fmt.tprintf("%s/Rez/ai.bin",data_dir)
	ai_bin,ai_bin_err:=os.read_entire_file(ai_path,context.allocator)
	defer delete(ai_bin)
	ai_runtime:=Ai_Profile_Runtime{}
	ai_bin_available:=ai_bin_err==nil && !online_active
	if ai_bin_available {
		failed_players: u8
		ai_runtime,failed_players=native_ai_profile_runtime_initialize(&world,world.player_ai_profile,offline_setup.statuses,offline_relationships,ai_bin,128)
		active_profile_count:=0
		for active in ai_runtime.active {if active {active_profile_count+=1}}
		fmt.printf("Initialized %d offline AI profile scheduler(s).\n",active_profile_count)
		if failed_players!=0 {
			for player in 0..<8 {if (failed_players&(u8(1)<<u8(player)))!=0 {fmt.printf("AI profile for player %d could not reach a supported wait command and was disabled.\n",player)}}
		}
	} else {
		fmt.printf("AI profiles unavailable: could not read %s.\n",ai_path)
	}
    motions:=make([]Native_Motion,len(world.units));defer {delete(motions)}
	speed_modifiers:=make([]int,len(world.units));defer {delete(speed_modifiers)}
	bloodlust_ticks:=make([]int,len(world.units));defer {delete(bloodlust_ticks)}
	invisibility_ticks:=make([]int,len(world.units));defer {delete(invisibility_ticks)}
	flame_shield_ticks:=make([]int,len(world.units));defer {delete(flame_shield_ticks)}
	flame_shield_pending:=make([dynamic]Flame_Shield_Pending,0);defer {delete(flame_shield_pending)}
	unholy_armor_ticks:=make([]int,len(world.units));defer {delete(unholy_armor_ticks)}
    orders:=make([]Move_Order,len(world.units));defer {for &order in orders {delete(order.path)};delete(orders)}
    attacks:=make([]Attack_Order,len(world.units));defer {delete(attacks)}
	ai_dispatch_states:=make([]Ai_Unit_Order_State,len(world.units));defer {delete(ai_dispatch_states)}
	ai_resume_states:=make([]Ai_Strategic_Resume_State,len(world.units));defer {delete(ai_resume_states)}
    alive:=make([]bool,len(world.units));defer {delete(alive)}
    hit_points:=make([]int,len(world.units));defer {delete(hit_points)}
	mana:=make([]int,len(world.units));defer {delete(mana)}
	mana_regen_timer:=make([]int,len(world.units));defer {delete(mana_regen_timer)}
	selected_flags:=make([]bool,len(world.units));defer {delete(selected_flags)}
	control_groups: Control_Groups
	defer { for &group in control_groups { delete(group) } }
	construction:=make([]Construction_State,len(world.units));defer {delete(construction)}
	build_orders:=make([]Build_Order,len(world.units));defer {delete(build_orders)}
	harvest_orders:=make([]Harvest_Order,len(world.units));defer {delete(harvest_orders)}
	capture_targets:=make([]int,len(world.units));defer {delete(capture_targets)}
	for &target in capture_targets { target = -1 }
	transport:=make([]Transport_State,len(world.units));defer delete(transport)
	transport_tasks:=make([]int,len(world.units));defer {delete(transport_tasks)}
	passenger_carriers:=make([]int,len(world.units));defer {delete(passenger_carriers)}
	passenger_delivered:=make([]bool,len(world.units));defer {delete(passenger_delivered)}
	for &task in transport_tasks { task = CAMPAIGN_TRANSPORT_TASK_IDLE }
	for &carrier in passenger_carriers { carrier = CAMPAIGN_TRANSPORT_TASK_IDLE }
	training_orders:=make([]Training_Order,len(world.units));defer {delete(training_orders)}
	research_orders:=make([]Research_Order,len(world.units));defer {delete(research_orders)}
	raised_corpse_used:=make([]bool,len(world.units));defer {delete(raised_corpse_used)}
	gold_mine_stock:=make([]int,len(world.units));defer {delete(gold_mine_stock)}
	projectiles:=make([]Projectile,PROJECTILE_POOL_CAPACITY);defer delete(projectiles)
	death_effects:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(death_effects)
	impact_effects:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(impact_effects)
	rune_traps:=make([]Rune_Trap,RUNE_TRAP_CAPACITY);defer delete(rune_traps)
    combat_rng:=u32(1)
    presentation_rng:=u32(1)
    for unit,index in world.units {
        motions[index]=initialize_unit_motion(&assets,unit);alive[index]=!unit_is_start_location_marker(unit.kind)
        if int(unit.kind)<len(assets.rules) {hit_points[index]=assets.rules[unit.kind].max_hp}
		if unit.kind==92 || unit.kind==93 || oil_platform_kind(unit.kind) {gold_mine_stock[index]=native_gold_mine_stock(unit.value)}
    }
	initialize_spell_mana(&assets,world.units,mana,mana_regen_timer)
	if save_loaded {
		delete(motions);motions=loaded_save.motions;loaded_save.motions=nil
		delete(speed_modifiers);speed_modifiers=loaded_save.speed_modifiers;loaded_save.speed_modifiers=nil
		delete(bloodlust_ticks);bloodlust_ticks=loaded_save.bloodlust_ticks;loaded_save.bloodlust_ticks=nil
		delete(invisibility_ticks);invisibility_ticks=loaded_save.invisibility_ticks;loaded_save.invisibility_ticks=nil
		delete(flame_shield_ticks);flame_shield_ticks=loaded_save.flame_shield_ticks;loaded_save.flame_shield_ticks=nil
		delete(flame_shield_pending);for pending in loaded_save.flame_shield_pending {append(&flame_shield_pending,pending)};delete(loaded_save.flame_shield_pending);loaded_save.flame_shield_pending=nil
		delete(unholy_armor_ticks);unholy_armor_ticks=loaded_save.unholy_armor_ticks;loaded_save.unholy_armor_ticks=nil
		for &order in orders {delete(order.path)};delete(orders);orders=loaded_save.orders;loaded_save.orders=nil
		delete(attacks);attacks=loaded_save.attacks;loaded_save.attacks=nil
		ai_runtime=loaded_save.ai_runtime
		delete(ai_dispatch_states);ai_dispatch_states=loaded_save.ai_dispatch_states;loaded_save.ai_dispatch_states=nil
		delete(ai_resume_states);ai_resume_states=loaded_save.ai_resume_states;loaded_save.ai_resume_states=nil
		delete(alive);alive=loaded_save.alive;loaded_save.alive=nil
		delete(hit_points);hit_points=loaded_save.hit_points;loaded_save.hit_points=nil
		delete(mana);mana=loaded_save.mana;loaded_save.mana=nil
		delete(mana_regen_timer);mana_regen_timer=loaded_save.mana_regen_timer;loaded_save.mana_regen_timer=nil
		delete(selected_flags);selected_flags=loaded_save.selected_flags;loaded_save.selected_flags=nil
		delete(construction);construction=loaded_save.construction;loaded_save.construction=nil
		delete(build_orders);build_orders=loaded_save.build_orders;loaded_save.build_orders=nil
		delete(harvest_orders);harvest_orders=loaded_save.harvest_orders;loaded_save.harvest_orders=nil
		delete(capture_targets);capture_targets=loaded_save.capture_targets;loaded_save.capture_targets=nil
		delete(transport);transport=loaded_save.transport;loaded_save.transport=nil
		delete(transport_tasks);transport_tasks=loaded_save.transport_tasks;loaded_save.transport_tasks=nil
		delete(passenger_carriers);passenger_carriers=loaded_save.passenger_carriers;loaded_save.passenger_carriers=nil
		delete(passenger_delivered);passenger_delivered=loaded_save.passenger_delivered;loaded_save.passenger_delivered=nil
		delete(training_orders);training_orders=loaded_save.training_orders;loaded_save.training_orders=nil
		delete(research_orders);research_orders=loaded_save.research_orders;loaded_save.research_orders=nil
		delete(raised_corpse_used);raised_corpse_used=loaded_save.raised_corpse_used;loaded_save.raised_corpse_used=nil
		delete(gold_mine_stock);gold_mine_stock=loaded_save.gold_mine_stock;loaded_save.gold_mine_stock=nil
		delete(projectiles);projectiles=loaded_save.projectiles;loaded_save.projectiles=nil
		delete(death_effects);death_effects=loaded_save.death_effects;loaded_save.death_effects=nil
		delete(impact_effects);impact_effects=loaded_save.impact_effects;loaded_save.impact_effects=nil
		delete(rune_traps);rune_traps=loaded_save.rune_traps;loaded_save.rune_traps=nil
		combat_rng=loaded_save.combat_rng;presentation_rng=loaded_save.presentation_rng
	}
	fog := fog_of_war_create(world.width, world.height)
	defer fog_of_war_destroy(&fog)
	if save_loaded {fog_of_war_destroy(&fog);fog=loaded_save.fog;loaded_save.fog={}}
	else {fog_of_war_update(&fog, &world, &assets, motions, alive, campaign_local_player, construction,harvest_orders)}
	game_hud_refresh_minimap(renderer, &hud, &world, terrain, cv4, &fog)
	campaign_status:=campaign_objective_status_with_transport_cargo(&world,&assets,alive,construction,motions,campaign_hostiles,passenger_carriers,passenger_delivered,campaign_kind,campaign_mission,campaign_local_player,harvest_orders)
	campaign_result:=Campaign_Mission_Result.NONE
	campaign_progress_saved:=false
	menu_relaunch_started:=false
	if campaign_result_check {
		campaign_result=.VICTORY
		campaign_progress_saved=true
		campaign_result_labels[0]=frontend_label_create(renderer,hud.font,"Mission Complete")
		campaign_result_labels[1]=frontend_label_create(renderer,hud.font,"Objectives met: 4/4 Farms and 1/1 Barracks.")
		campaign_result_labels[2]=frontend_label_create(renderer,hud.font,"Progress saved. Press Enter for the campaign menu.")
	}
	selection_count:=0
	if selected>=0 && !unit_is_start_location_marker(world.units[selected].kind) && (render_check || selected < len(world.units) && selected < len(motions) && gameplay_selectable_entity_visible(&assets,&fog,invisibility_ticks,selected,campaign_kind,campaign_mission,world.units[selected],motions[selected],campaign_local_player,true)) {selected_flags[selected]=true;selection_count=1}
	else {selected=-1}
	if hud_group_check {
		for &flag in selected_flags { flag = false }
		selected, selection_count = -1, 0
		for unit, index in world.units {
			if selection_count >= 3 { break }
			if !alive[index] || int(unit.owner) != campaign_local_player || int(unit.kind) >= len(assets.rules) || unit_is_start_location_marker(unit.kind) || assets.rules[unit.kind].flags&0x20 != 0 { continue }
			selected_flags[index] = true
			if selected < 0 { selected = index }
			percentages := [3]int{49,50,75}
			rounding := 0 if selection_count == 0 else 99
			hit_points[index] = (max(assets.rules[unit.kind].max_hp,1)*percentages[selection_count]+rounding)/100
			selection_count += 1
		}
	}
 if hud_transport_check {
  for unit,index in world.units {if transport_kind(unit.kind) && int(unit.owner)==campaign_local_player {selected=index;break}}
  if selected>=0 && transport_kind(world.units[selected].kind) {
   for &flag in selected_flags {flag=false};selected_flags[selected]=true;selection_count=1
   preview:=Match_State{world=world,assets=assets,motions=motions,alive=alive,hit_points=hit_points,selected_flags=selected_flags,selected=selected,orders=orders,attacks=attacks,construction=construction,build_orders=build_orders,harvest_orders=harvest_orders,capture_targets=capture_targets,transport=transport,transport_tasks=transport_tasks,passenger_carriers=passenger_carriers}
   transport[selected].native_order=32
   for unit,index in world.units {if transport_cargo_count(transport[selected])>=6 {break};if index!=selected && int(unit.owner)==campaign_local_player && assets.rules[unit.kind].movement_class==0 && assets.rules[unit.kind].flags&0x20==0 {_=match_board_passenger(&preview,index,selected)}}
  }
 }
	render_order:=make([]int,len(world.units));defer {delete(render_order)}
	render_order_count:=initialize_native_draw_order(render_order,motions)
    if selected>=0 && !save_loaded {_=native_motion_start(assets.script,&motions[selected],world.units[selected].kind,u8(preview_state))}
    for _ in 0..<preview_ticks {
		for &m,index in motions {
			state:=m.state
			result:=native_unit_motion_tick(assets.script,&m,world.units[index].kind,0,false)
			if trace_script_events {trace_motion_events(index,world.units[index].kind,state,result)}
		}
		resort_native_draw_order(render_order,render_order_count,motions)
	}
    zoom:=f32(24)
	if save_loaded {zoom=loaded_save.zoom;hd=loaded_save.hd}
	start_center_x,start_center_y:=f32(world.width)/2,f32(world.height)/2
	local_unit_count:=0
	local_x_total,local_y_total:=f32(0),f32(0)
	for unit,index in world.units {
		if !alive[index] || int(unit.owner)!=campaign_local_player {continue}
		ax,ay:=motion_tile_anchor(motions[index],unit,&assets)
		w,h:=unit_footprint(&assets,unit.kind)
		local_x_total+=f32(ax)+f32(w)*0.5
		local_y_total+=f32(ay)+f32(h)*0.5
		local_unit_count+=1
	}
	if local_unit_count>0 {start_center_x=local_x_total/f32(local_unit_count);start_center_y=local_y_total/f32(local_unit_count)}
	cam_x:=start_center_x-f32(1280-HUD_WIDTH)/(zoom*2)
	cam_y:=start_center_y-800/(zoom*2)
	if save_loaded {cam_x,cam_y=loaded_save.cam_x,loaded_save.cam_y}
	audio_bank:=0
	if campaign_local_player>=0 && campaign_local_player<len(world.player_side) && world.player_side[campaign_local_player]!=0 {audio_bank=1}
	game_audio:=game_audio_create(data_dir)
	defer game_audio_destroy(&game_audio)
    game_audio_apply_settings(&game_audio,game_settings)
    _=sdl.SetWindowMouseGrab(window,game_settings.trap_mouse)
    defer { _=sdl.SetWindowMouseGrab(window,false) }
    hud.preferences=game_settings;hud.online=online_active
    _=game_settings_apply_window(window,&game_settings,game_settings,true)
    hud.hide_minimap_terrain=game_settings.hide_minimap_terrain;hud.minimap_tile_hash=0
    game_menu.online=online_active
    if game_settings.show_tips && !arena_tips_shown && !online_active && !render_check && !performance_check {game_menu_open(&game_menu,game_settings);game_menu.page=.HELP;arena_tips_shown=true}
    running:=true
    markers:=false
    paused:=false
	build_mode:=false
    worker_build_page,worker_menu_unit := 0,-1
	spell_target_mode:=Spell_Target_Mode.NONE
	order_target_mode:=Hud_Order_Target.NONE
	build_choice:=0
    if hud_build_check>0 {worker_build_page=2 if hud_build_check==2 else 1;worker_menu_unit=selected}
	training_choice_cursor:=0
	research_choice_cursor:=0
	if save_loaded {
		markers,paused,build_mode=loaded_save.markers,loaded_save.paused,loaded_save.build_mode
		spell_target_mode=loaded_save.spell_target_mode
		build_choice,training_choice_cursor,research_choice_cursor=loaded_save.build_choice,loaded_save.training_choice_cursor,loaded_save.research_choice_cursor
	}
    if hud_build_check==3 {
        if !hud_commands_owned(&world,alive,selected,campaign_local_player) || world.units[selected].kind!=2 {fmt.eprintln("Build placement check requires a selected local Peasant.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
        found:=false
        for y in 0..<world.height {for x in 0..<world.width {
            if found {continue}
            sx:=f32(HUD_WIDTH)+(f32(x)+0.25-cam_x)*zoom;sy:=(f32(y)+0.25-cam_y)*zoom
            if sx<HUD_WIDTH || sx>=1280 || sy<0 || sy>=800 || !building_placement_clear(&world,&assets,motions,alive,58,x,y,2) {continue}
            route,reachable:=plan_build_approach(&world,&assets,motions,alive,selected,58,x,y)
            move_order_clear(&route)
            if !reachable {continue}
            event:sdl.Event
            event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT
            event.button.x,event.button.y=30,490
            _=sdl.PushEvent(&event)
            event.button.x,event.button.y=sx,sy
            _=sdl.PushEvent(&event)
            found=true
        }}
        if !found {fmt.eprintln("No reachable building footprint for input check.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
    }
    if hud_build_check==4 {
        if !hud_commands_owned(&world,alive,selected,campaign_local_player) || world.units[selected].kind!=2 {fmt.eprintln("Build cancellation check requires a selected local Peasant.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
        event:sdl.Event
        event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT
        event.button.x,event.button.y=30,490;_=sdl.PushEvent(&event)
        event.button.button=sdl.BUTTON_RIGHT;event.button.x,event.button.y=640,400;_=sdl.PushEvent(&event)
        event={};event.key.type=.KEY_DOWN;event.key.scancode=.B;_=sdl.PushEvent(&event)
        event={};event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT
        event.button.x,event.button.y=220,600;_=sdl.PushEvent(&event)
        event={};event.key.type=.KEY_DOWN;event.key.scancode=.B;_=sdl.PushEvent(&event)
        event.key.scancode=.ESCAPE;_=sdl.PushEvent(&event)
    }
    worker_check_target := -1
    if worker_command_check>0 {
        if !hud_commands_owned(&world,alive,selected,campaign_local_player) || !worker_kind(world.units[selected].kind) {fmt.eprintln("Worker input check requires a selected owned worker.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
        event:sdl.Event
        event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT
        if worker_command_check==2 {
            harvest_orders[selected]={cargo_flags=0xa0}
            event.button.x,event.button.y=220,540;_=sdl.PushEvent(&event)
        } else {
            for unit,index in world.units {
                if !alive[index] {continue}
                if (worker_command_check==1 && int(unit.owner)==campaign_local_player && unit.kind==58) || (worker_command_check==3 && unit.kind==92) {worker_check_target=index;break}
            }
            if worker_check_target<0 {fmt.eprintln("Worker check needs a friendly Farm or Gold Mine.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
            if worker_command_check==1 {hit_points[worker_check_target]=assets.rules[world.units[worker_check_target].kind].max_hp-8}
            for &visible in fog.visible {visible=true}
            event.button.x,event.button.y=30 if worker_command_check==1 else 125,540;_=sdl.PushEvent(&event)
            target_x,target_y:=motion_tile_anchor(motions[worker_check_target],world.units[worker_check_target],&assets)
            event.button.x=f32(HUD_WIDTH)+(f32(target_x)+0.25-cam_x)*zoom
            event.button.y=(f32(target_y)+0.25-cam_y)*zoom
            _=sdl.PushEvent(&event)
        }
    }
    building_check_bank: Player_Resources
    building_check_target: int = -1
    if building_command_check>0 {
        if !hud_commands_owned(&world,alive,selected,campaign_local_player) || assets.rules[world.units[selected].kind].flags&0x20==0 {fmt.eprintln("Building input check requires a selected owned building.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
        if building_command_check==2 || building_command_check==4 || building_command_check==5 {
            world.units[selected].kind=82
            hit_points[selected]=assets.rules[82].max_hp
            motions[selected]=initialize_unit_motion(&assets,world.units[selected])
            world.player_tech_availability[campaign_local_player]=0xffffffff
            world.player_pending_upgrades[campaign_local_player]=0
            world.player_upgrade_levels[campaign_local_player]={}
            world.player_resources[campaign_local_player]={gold=10000,lumber=10000,oil=10000}
        }
        building_check_bank=world.player_resources[campaign_local_player]
        if building_command_check>=6 {
            building_check_target=selected
            construction[selected]=native_construction_initialize(assets.rules[world.units[selected].kind].max_hp,assets.rules[world.units[selected].kind].construction_rate)
            hit_points[selected]=int(construction[selected].hp)
        }
        if building_command_check>=7 {
            rule:=assets.rules[world.units[selected].kind]
            building_check_bank.gold+=(rule.gold_cost*3)/4;building_check_bank.lumber+=(rule.lumber_cost*3)/4
            event:sdl.Event
            if building_command_check==8 {event.key.type=.KEY_DOWN;event.key.scancode=.ESCAPE}
            else {event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT;event.button.x,event.button.y=220,600}
            _=sdl.PushEvent(&event)
        } else if building_command_check!=5 && building_command_check!=6 {
            event:sdl.Event
            event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT
            event.button.x,event.button.y=30,490;_=sdl.PushEvent(&event)
            if building_command_check==3 || building_command_check==4 {event.button.x,event.button.y=220,600;_=sdl.PushEvent(&event)}
        }
    }
    if game_menu_check || end_scenario_check>0 {
        click:sdl.Event;click.button.type=.MOUSE_BUTTON_DOWN;click.button.button=sdl.BUTTON_LEFT
        click.button.x=GAME_MENU_HUD_BUTTON.x+GAME_MENU_HUD_BUTTON.w/2;click.button.y=GAME_MENU_HUD_BUTTON.y+GAME_MENU_HUD_BUTTON.h/2
        _=sdl.PushEvent(&click)
        if end_scenario_check>0 {
            key:sdl.Event;key.key.type=.KEY_DOWN
            key.key.scancode=.E;_=sdl.PushEvent(&key)
            key.key.scancode=.S if end_scenario_check==1 else .X;_=sdl.PushEvent(&key)
            key.key.scancode=.RETURN;_=sdl.PushEvent(&key)
        }
    }
	mouse_x,mouse_y:=f32(-1),f32(-1)
 cursor_previous_tick:=sdl.GetTicks()
	selection_dragging,selection_drag_moved:=false,false
	selection_additive:=false
	minimap_dragging:=false
	drag_start_x,drag_start_y:=f32(0),f32(0)
    // The original 004c5120 scheduler cycles a 3-tick interval row from 0083a460.
    simulation_tick_phase:=0
    last_tick:=sdl.GetTicks()
    next_tick_interval_ms:=u64(0) // The original scheduler runs its first game tick immediately.
    single_tick:bool
    save_requested := false
    save_requested_path:string
    defer delete(save_requested_path)
    save_text_input_active:=false
    defer {if save_text_input_active {_=sdl.StopTextInput(window)}}
    simulation_tick:=0
	if save_loaded {simulation_tick=loaded_save.simulation_tick}
    performance_started,performance_frames:=sdl.GetTicks(),0
    performance_sim_ms,performance_render_ms:=u64(0),u64(0)
    skipped_presentations:=0
    performance_actor:=-1;performance_origin:i16
    if performance_move {
        for unit,index in world.units {if alive[index] && int(unit.owner)==campaign_local_player && assets.rules[unit.kind].flags&0x20==0 {
            x,y:=motion_tile_anchor(motions[index],unit,&assets)
            route,ok:=player_point_move_route(&world,&assets,motions,alive,index,min(world.width-2,x+12),y)
            if ok {move_order_clear(&orders[index]);orders[index]=route;performance_actor=index;performance_origin=motions[index].x;break}
        }}
    }
    for running {
        frame_started:=sdl.GetTicks()
        if online_active {
            online_pump()
			match := Match_State{
                raised_corpse_used=raised_corpse_used,
				campaign_kind=campaign_kind,
				campaign_mission=campaign_mission,
				campaign_local_player=campaign_local_player,
				world=world,
				motions=motions,
				speed_modifiers=speed_modifiers,
				bloodlust_ticks=bloodlust_ticks,
				invisibility_ticks=invisibility_ticks,
				flame_shield_ticks=flame_shield_ticks,
				unholy_armor_ticks=unholy_armor_ticks,
				flame_shield_pending=flame_shield_pending,
				orders=orders,
				attacks=attacks,
				ai_runtime=ai_runtime,
				ai_dispatch_states=ai_dispatch_states,
				ai_resume_states=ai_resume_states,
				alive=alive,
				hit_points=hit_points,
				mana=mana,
				mana_regen_timer=mana_regen_timer,
				selected_flags=selected_flags,
				construction=construction,
				build_orders=build_orders,
				harvest_orders=harvest_orders,
				capture_targets=capture_targets,
				transport=transport,transport_tasks=transport_tasks,
				passenger_carriers=passenger_carriers,
				passenger_delivered=passenger_delivered,
				training_orders=training_orders,
				research_orders=research_orders,
				gold_mine_stock=gold_mine_stock,
				projectiles=projectiles,
				death_effects=death_effects,
				impact_effects=impact_effects,
				rune_traps=rune_traps,
				combat_rng=combat_rng,presentation_rng=presentation_rng,
				fog=fog,
				selected=selected,
				simulation_tick=simulation_tick,
				assets=assets,
				tree_table=tree_table,
                demolition_tables=demolition_tables,
				tree_table_ok=tree_table_ok,
				offline_setup=offline_setup,
				offline_relationships=offline_relationships,
				ai_bin=ai_bin,
				ai_bin_available=ai_bin_available,
				render_order=render_order,
				render_order_count=render_order_count,
				trace_script_events=trace_script_events,
			}

            if online_project_match(&match) {game_hud_refresh_minimap(renderer,&hud,&match.world,terrain,cv4,&match.fog)}

            raised_corpse_used=match.raised_corpse_used
			campaign_kind=match.campaign_kind
			campaign_mission=match.campaign_mission
			campaign_local_player=match.campaign_local_player
			world=match.world
			motions=match.motions
			speed_modifiers=match.speed_modifiers
			bloodlust_ticks=match.bloodlust_ticks
			invisibility_ticks=match.invisibility_ticks
			flame_shield_ticks=match.flame_shield_ticks
			unholy_armor_ticks=match.unholy_armor_ticks
			flame_shield_pending=match.flame_shield_pending
			orders=match.orders
			attacks=match.attacks
			ai_runtime=match.ai_runtime
			ai_dispatch_states=match.ai_dispatch_states
			ai_resume_states=match.ai_resume_states
			alive=match.alive
			hit_points=match.hit_points
			mana=match.mana
			mana_regen_timer=match.mana_regen_timer
			selected_flags=match.selected_flags
			construction=match.construction
			build_orders=match.build_orders
			harvest_orders=match.harvest_orders
			capture_targets=match.capture_targets
			transport=match.transport
			transport_tasks=match.transport_tasks
			passenger_carriers=match.passenger_carriers
			passenger_delivered=match.passenger_delivered
			training_orders=match.training_orders
			research_orders=match.research_orders
			gold_mine_stock=match.gold_mine_stock
			projectiles=match.projectiles
			death_effects=match.death_effects
			impact_effects=match.impact_effects
			rune_traps=match.rune_traps
			combat_rng=match.combat_rng;presentation_rng=match.presentation_rng
			fog=match.fog
			selected=match.selected
			simulation_tick=match.simulation_tick
			assets=match.assets
			tree_table=match.tree_table
			tree_table_ok=match.tree_table_ok
			offline_setup=match.offline_setup
			offline_relationships=match.offline_relationships
			ai_bin=match.ai_bin
			ai_bin_available=match.ai_bin_available
			render_order=match.render_order
			render_order_count=match.render_order_count
			trace_script_events=match.trace_script_events

            if online_state.has_view {for sound in online_state.view.sounds {if sound.sequence>online_sound_sequence {game_audio_play_unit_sound(&game_audio,audio_bank,sound.id);online_sound_sequence=sound.sequence}}}
        }

		for len(transport)<len(world.units) {transport=append_value(Transport_State,transport,Transport_State{})}
		for i:=len(selected_flags); i<len(world.units); i+=1 {selected_flags=append_value(bool,selected_flags,false)}
		for i:=len(speed_modifiers); i<len(world.units); i+=1 {speed_modifiers=append_value(int,speed_modifiers,0)}
		for i:=len(bloodlust_ticks); i<len(world.units); i+=1 {bloodlust_ticks=append_value(int,bloodlust_ticks,0)}
		for i:=len(invisibility_ticks); i<len(world.units); i+=1 {invisibility_ticks=append_value(int,invisibility_ticks,0)}
		for i:=len(flame_shield_ticks); i<len(world.units); i+=1 {flame_shield_ticks=append_value(int,flame_shield_ticks,0)}
		for i:=len(unholy_armor_ticks); i<len(world.units); i+=1 {unholy_armor_ticks=append_value(int,unholy_armor_ticks,0)}
		for i:=len(raised_corpse_used); i<len(world.units); i+=1 {raised_corpse_used=append_value(bool,raised_corpse_used,false)}
		for i:=len(capture_targets); i<len(world.units); i+=1 {capture_targets=append_value(int,capture_targets,-1)}
        if worker_build_page>0 && (selection_count!=1 || selected!=worker_menu_unit || !hud_commands_owned(&world,alive,selected,campaign_local_player)) {worker_build_page=0;build_mode=false}
        wants_save_input:=game_menu.open && game_menu.page==.SAVE && game_menu.saves.confirm==.NONE
        if wants_save_input!=save_text_input_active {if wants_save_input {_=sdl.StartTextInput(window)} else {_=sdl.StopTextInput(window)};save_text_input_active=wants_save_input}
        event:sdl.Event
        game_menu.observer=online_active && online_seat>=8;game_menu.replay=online_replay.active;game_menu.finished=online_active && online_state.lobby.finished
        for sdl.PollEvent(&event) {
            _=sdl.ConvertEventToRenderCoordinates(renderer,&event)
            pause_scene_event(&paused_scene,event,game_menu.open)
            if event.type==.MOUSE_MOTION {mouse_x,mouse_y=event.motion.x,event.motion.y}
            if event.type==.MOUSE_BUTTON_DOWN || event.type==.MOUSE_BUTTON_UP {mouse_x,mouse_y=event.button.x,event.button.y}
			if !game_settings.warcraft1_mouse && !game_menu.open && !online_chat_open && !build_mode && worker_build_page==0 && spell_target_mode==.NONE && order_target_mode==.NONE && (!online_active || online_seat<8) {
				_=mine_order_feedback(event,&world,&assets,motions,alive,selected_flags,&fog,invisibility_ticks,campaign_local_player,cam_x,cam_y,zoom,&game_audio,audio_bank)
			}
			if event.type==.QUIT || event.type==.WINDOW_CLOSE_REQUESTED {running=false;continue}
			if hotkeys_event(renderer,event) {continue}
			keyboard_command:=false
			previous_mouse_x,previous_mouse_y:=mouse_x,mouse_y
			defer {if keyboard_command {mouse_x,mouse_y=previous_mouse_x,previous_mouse_y}}
            if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
                top_action:=game_hud_top_action(event.button.x,event.button.y)
                if top_action!=.NONE {
                    if top_action==.PAUSE && online_active && !game_menu.open {continue}
                    #partial switch top_action {
                    case .GRAPHICS:
                        hd=!hd;game_settings.classic_graphics=!hd;game_menu.settings.classic_graphics=!hd;game_menu.draft.classic_graphics=!hd;_=game_settings_save(game_settings_path(),game_settings)
                    case .MENU:
                        game_settings.classic_graphics=!hd;game_menu_open(&game_menu,game_settings)
                        selection_dragging=false;selection_drag_moved=false;minimap_dragging=false
                    case .PAUSE:
                        if game_menu.open {game_menu.open=false;paused=false}
                        else if !online_active {paused=!paused}
                        last_tick=sdl.GetTicks();next_tick_interval_ms=game_speed_interval_ms(game_settings.game_speed,simulation_tick_phase)
                    }
                    _=game_audio_play_unit_sound(&game_audio,audio_bank,38)
                    continue
                }
            }
            if online_active {
				if game_menu.open {
					was_confirming:=game_menu.confirm_return
                    action,_:=game_menu_event(&game_menu,event,game_settings.game_speed)
                    if action!=.NONE || was_confirming!=game_menu.confirm_return {_=game_audio_play_unit_sound(&game_audio,audio_bank,38)}
					if action==.RESUME {game_menu.open=false}
					else if action==.HOTKEYS {hotkeys_open()}
                    else if action==.TEST_SFX {_=game_audio_play_unit_sound(&game_audio,audio_bank,39)}
                    else if action==.SETTINGS {game_menu_apply_preferences(&game_menu,&game_settings,&game_audio,window,&hd,&hud)}
					else if action==.RETURN_TO_MENU {arena_return_menu=true;running=false}
                    else if action==.RETURN_TO_LOBBY || action==.SURRENDER {arena_open_lobby=true;arena_return_menu=true;running=false}
                    else if action==.EXIT_PROGRAM {arena_exit_program=true;running=false}
					else if action==.SPEED {game_menu.status="The host controls online game speed."}
					else if action==.SAVE {game_menu.status="Online matches are recorded as replays."}
					continue
				}
				if !online_chat_open && event.type==.KEY_DOWN && (event.key.scancode==.F10 || event.key.scancode==.ESCAPE && worker_build_page==0 && !build_mode && spell_target_mode==.NONE && order_target_mode==.NONE) {
					command:=hotkey_command(event,&world,&assets,alive,construction,training_orders,research_orders,selected,campaign_local_player,worker_build_page,build_mode)
					if event.key.scancode==.F10 || !command.found {_=game_audio_play_unit_sound(&game_audio,audio_bank,38);game_settings.classic_graphics=!hd;game_menu_open(&game_menu,game_settings);continue}
				}
			match := Match_State{
                raised_corpse_used=raised_corpse_used,
				campaign_kind=campaign_kind,
				campaign_mission=campaign_mission,
				campaign_local_player=campaign_local_player,
				world=world,
				motions=motions,
				speed_modifiers=speed_modifiers,
				bloodlust_ticks=bloodlust_ticks,
				invisibility_ticks=invisibility_ticks,
				flame_shield_ticks=flame_shield_ticks,
				unholy_armor_ticks=unholy_armor_ticks,
				flame_shield_pending=flame_shield_pending,
				orders=orders,
				attacks=attacks,
				ai_runtime=ai_runtime,
				ai_dispatch_states=ai_dispatch_states,
				ai_resume_states=ai_resume_states,
				alive=alive,
				hit_points=hit_points,
				mana=mana,
				mana_regen_timer=mana_regen_timer,
				selected_flags=selected_flags,
				construction=construction,
				build_orders=build_orders,
				harvest_orders=harvest_orders,
				capture_targets=capture_targets,
				transport=transport,transport_tasks=transport_tasks,
				passenger_carriers=passenger_carriers,
				passenger_delivered=passenger_delivered,
				training_orders=training_orders,
				research_orders=research_orders,
				gold_mine_stock=gold_mine_stock,
				projectiles=projectiles,
				death_effects=death_effects,
				impact_effects=impact_effects,
				rune_traps=rune_traps,
				combat_rng=combat_rng,presentation_rng=presentation_rng,
				fog=fog,
				selected=selected,
				simulation_tick=simulation_tick,
				assets=assets,
				tree_table=tree_table,
                demolition_tables=demolition_tables,
				tree_table_ok=tree_table_ok,
				offline_setup=offline_setup,
				offline_relationships=offline_relationships,
				ai_bin=ai_bin,
				ai_bin_available=ai_bin_available,
				render_order=render_order,
				render_order_count=render_order_count,
				trace_script_events=trace_script_events,
			}

                leave:=online_match_input(&match,event,&cam_x,&cam_y,&zoom,&build_choice,&build_mode,&worker_build_page,&spell_target_mode,&order_target_mode,game_settings.warcraft1_mouse)
                if online_selection.voice_pending {
                    voice_unit:=online_selection.voice_unit;online_selection.voice_pending=false
                    if voice_unit>=0 && voice_unit<len(match.world.units) && voice_unit<len(match.alive) && match.alive[voice_unit] {_=game_audio_play_selection(&game_audio,audio_bank,match.world.units[voice_unit],online_seat,!match.construction[voice_unit].active || match.construction[voice_unit].complete)}
                }
				if worker_build_page>0 {worker_menu_unit=match.selected}

            raised_corpse_used=match.raised_corpse_used
			campaign_kind=match.campaign_kind
			campaign_mission=match.campaign_mission
			campaign_local_player=match.campaign_local_player
			world=match.world
			motions=match.motions
			speed_modifiers=match.speed_modifiers
			bloodlust_ticks=match.bloodlust_ticks
			invisibility_ticks=match.invisibility_ticks
			flame_shield_ticks=match.flame_shield_ticks
			unholy_armor_ticks=match.unholy_armor_ticks
			flame_shield_pending=match.flame_shield_pending
			orders=match.orders
			attacks=match.attacks
			ai_runtime=match.ai_runtime
			ai_dispatch_states=match.ai_dispatch_states
			ai_resume_states=match.ai_resume_states
			alive=match.alive
			hit_points=match.hit_points
			mana=match.mana
			mana_regen_timer=match.mana_regen_timer
			selected_flags=match.selected_flags
			construction=match.construction
			build_orders=match.build_orders
			harvest_orders=match.harvest_orders
			capture_targets=match.capture_targets
			transport=match.transport
			transport_tasks=match.transport_tasks
			passenger_carriers=match.passenger_carriers
			passenger_delivered=match.passenger_delivered
			training_orders=match.training_orders
			research_orders=match.research_orders
			gold_mine_stock=match.gold_mine_stock
			projectiles=match.projectiles
			death_effects=match.death_effects
			impact_effects=match.impact_effects
			rune_traps=match.rune_traps
			combat_rng=match.combat_rng;presentation_rng=match.presentation_rng
			fog=match.fog
			selected=match.selected
			simulation_tick=match.simulation_tick
			assets=match.assets
			tree_table=match.tree_table
			tree_table_ok=match.tree_table_ok
			offline_setup=match.offline_setup
			offline_relationships=match.offline_relationships
			ai_bin=match.ai_bin
			ai_bin_available=match.ai_bin_available
			render_order=match.render_order
			render_order_count=match.render_order_count
			trace_script_events=match.trace_script_events

                selection_count=0;for chosen in selected_flags {if chosen {selection_count+=1}}
                if leave {arena_return_menu=true;running=false}
                continue
            }

			if campaign_result != .NONE {
				if event.type == .QUIT || event.type == .WINDOW_CLOSE_REQUESTED { running = false }
				else if event.type == .KEY_DOWN && !event.key.repeat {
					if event.key.scancode == .RETURN && !menu_relaunch_started {
						if campaign_return_to_menu(data_dir) { menu_relaunch_started=true;running = false }
					} else if event.key.scancode == .ESCAPE { running = false }
				}
				continue
			}
            if event.type != .QUIT && event.type != .WINDOW_CLOSE_REQUESTED {
                if game_menu.open {
                    was_confirming:=game_menu.confirm_return
                    action, requested_speed := game_menu_event(&game_menu, event, game_settings.game_speed)
                    if action!=.NONE || was_confirming!=game_menu.confirm_return {_=game_audio_play_unit_sound(&game_audio,audio_bank,38)}
                    if event.type == .MOUSE_MOTION { mouse_x, mouse_y = event.motion.x, event.motion.y }
                    switch action {
                    case .RESUME:
                        game_menu.open = false
                        last_tick = sdl.GetTicks()
                        next_tick_interval_ms = game_speed_interval_ms(game_settings.game_speed, simulation_tick_phase)
                    case .SAVE: save_requested = true;delete(save_requested_path);save_requested_path=strings.clone(game_menu.saves.target)
                    case .LOAD:
                        loaded,valid:=game_save_load(game_menu.saves.target)
                        if valid {game_save_destroy(&loaded);arena_queue_map(game_menu.saves.target);running=false} else {game_menu.status="Invalid or unsupported saved game."}
                    case .RESTART:
                        arena_queue_map(map_path);running=false
                    case .SURRENDER:
                        game_menu.open=false;paused=true;campaign_result=.DEFEAT
                        for &label in campaign_result_labels {frontend_label_destroy(&label)}
                        campaign_result_labels[0]=frontend_label_create(renderer,hud.font,"Defeat")
                        campaign_result_labels[1]=frontend_label_create(renderer,hud.font,"You surrendered to your enemies.")
                        campaign_result_labels[2]=frontend_label_create(renderer,hud.font,"Press Enter to return to the main menu.")
                    case .EXIT_PROGRAM:arena_exit_program=true;running=false
                    case .RETURN_TO_LOBBY:
                    case .SETTINGS:
                        game_menu_apply_preferences(&game_menu,&game_settings,&game_audio,window,&hd,&hud)
                    case .TEST_SFX: _=game_audio_play_unit_sound(&game_audio,audio_bank,39)
                    case .NAVIGATE:
					case .HOTKEYS: hotkeys_open()
                    case .RETURN_TO_MENU:
                        if !menu_relaunch_started && campaign_return_to_menu(data_dir) {menu_relaunch_started=true;running=false}
                        else {game_menu.status="Could not open the main menu."}
                    case .SPEED:
                        if requested_speed != game_settings.game_speed {
                            game_settings.game_speed = requested_speed
                            game_menu.settings.game_speed=requested_speed;game_menu.draft.game_speed=requested_speed
                            if !game_settings_save(game_settings_path(), game_settings) {game_menu.status="Speed changed; could not save settings."}
                        }
                    case .NONE:
                    }
                    continue
                }
                open_menu := false
                if event.type == .KEY_DOWN && !event.key.repeat {
                    open_menu = event.key.scancode == .F10 || (event.key.scancode == .ESCAPE && !build_mode && worker_build_page == 0 && spell_target_mode == .NONE && order_target_mode == .NONE)
					if event.key.scancode==.ESCAPE && hotkey_command(event,&world,&assets,alive,construction,training_orders,research_orders,selected,campaign_local_player,worker_build_page,build_mode).found {open_menu=false}
                } else if event.type == .MOUSE_BUTTON_DOWN && event.button.button == sdl.BUTTON_LEFT {
                    open_menu = game_menu_contains(GAME_MENU_HUD_BUTTON, event.button.x, event.button.y)
                }
                if open_menu {
                    _=game_audio_play_unit_sound(&game_audio,audio_bank,38)
                    game_settings.classic_graphics=!hd
                    game_menu_open(&game_menu,game_settings)
                    game_menu.status = ""
                    selection_dragging, selection_drag_moved, minimap_dragging = false, false, false
                    single_tick = false
                    continue
                }
            }
			if event.type==.KEY_DOWN && !game_menu.open && campaign_result==.NONE {
				if hotkey_matches("cancel",event) && (spell_target_mode!=.NONE || order_target_mode!=.NONE) {spell_target_mode=.NONE;order_target_mode=.NONE;continue}
				command:=hotkey_command(event,&world,&assets,alive,construction,training_orders,research_orders,selected,campaign_local_player,worker_build_page,build_mode)
				if command.found {
                    if command.return_cargo {
                        _=hud_return_selection(&world,&assets,motions,alive,construction,orders,attacks,build_orders,harvest_orders,selected_flags,capture_targets,campaign_local_player)
                        order_target_mode=.NONE;spell_target_mode=.NONE;continue
                    }
					if command.stop {
						_=hud_stop_selection(&world,&assets,alive,selected_flags,motions,orders,attacks,build_orders,harvest_orders,capture_targets,campaign_local_player,transport)
						order_target_mode=.NONE;spell_target_mode=.NONE;continue
					}
					if command.order!=.NONE {order_target_mode=command.order;spell_target_mode=.NONE;build_mode=false;continue}
					keyboard_command=true
					event={};event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT;event.button.x=command.x;event.button.y=command.y
				}
			}
            input_match:=Match_State{campaign_kind=campaign_kind,campaign_mission=campaign_mission,campaign_local_player=campaign_local_player,world=world,assets=assets,motions=motions,alive=alive,hit_points=hit_points,selected_flags=selected_flags,selected=selected,orders=orders,attacks=attacks,construction=construction,build_orders=build_orders,harvest_orders=harvest_orders,capture_targets=capture_targets,transport=transport,transport_tasks=transport_tasks,passenger_carriers=passenger_carriers,passenger_delivered=passenger_delivered,fog=fog,invisibility_ticks=invisibility_ticks}
            handled_transport,transport_issued:=transport_offline_input(&input_match,event,campaign_local_player,cam_x,cam_y,zoom,&order_target_mode,build_mode || worker_build_page>0 || spell_target_mode!=.NONE)
            if handled_transport {
             selected=input_match.selected
             if transport_issued>0 {hud.command_status="";if selected>=0 {game_audio_play_unit_response(&game_audio,audio_bank,world.units[selected],campaign_local_player)}}
             else if transport_issued==0 && order_target_mode==.NONE {hud.command_status="Cannot board or unload here."}
             continue
            }
            #partial switch event.type {
            case .QUIT, .WINDOW_CLOSE_REQUESTED:running=false
			case .MOUSE_MOTION:
				mouse_x=event.motion.x;mouse_y=event.motion.y
				if minimap_dragging {
					map_x:=math.clamp((mouse_x-hud.map_bounds.x)/hud.map_bounds.w,0,1)*f32(world.width)
					map_y:=math.clamp((mouse_y-hud.map_bounds.y)/hud.map_bounds.h,0,1)*f32(world.height)
					cam_x=map_x-f32(1280-HUD_WIDTH)/(zoom*2)
					cam_y=map_y-800/(zoom*2)
				}
				if selection_dragging {
					dx,dy:=mouse_x-drag_start_x,mouse_y-drag_start_y
					selection_drag_moved=dx*dx+dy*dy>=25
				}
            case .KEY_DOWN:
                if direction := game_speed_key_delta(event.key.key); direction != 0 {
                    next_settings := game_settings
                    next_settings.game_speed = game_speed_step(game_settings.game_speed, direction)
                    if next_settings.game_speed != game_settings.game_speed {
                        game_settings = next_settings
                        _ = game_settings_save(game_settings_path(), game_settings)
                        last_tick = sdl.GetTicks()
                        next_tick_interval_ms = 0
                        fmt.println("Game speed:", game_speed_name(game_settings.game_speed))
                    }
                    continue
                }
                group_index := -1
				hotkey_scancode:=event.key.scancode
				#partial switch hotkey_scancode {
                case ._1, .KP_1: group_index = 0
                case ._2, .KP_2: group_index = 1
                case ._3, .KP_3: group_index = 2
                case ._4, .KP_4: group_index = 3
                case ._5, .KP_5: group_index = 4
                case ._6, .KP_6: group_index = 5
                case ._7, .KP_7: group_index = 6
                case ._8, .KP_8: group_index = 7
                case ._9, .KP_9: group_index = 8
                case ._0, .KP_0: group_index = 9
                case:
                }
                if group_index >= 0 {
                    keys := sdl.GetKeyboardState(nil)
                    group_number := (group_index+1)%10
                    if keys[int(sdl.Scancode.LCTRL)] || keys[int(sdl.Scancode.RCTRL)] {
                        saved_count := gameplay_control_group_assign(&control_groups,group_index,selected_flags,alive)
                        fmt.printf("Control group %d saved with %d entity(s).\n",group_number,saved_count)
                    } else {
                        group_hits := make([]bool,len(selected_flags),context.temp_allocator)
                        _ = gameplay_control_group_collect(&control_groups,group_index,group_hits,alive)
                        active_count := 0
                        for &hit,index in group_hits {
                            if hit && (index>=len(world.units) || index>=len(motions) || !gameplay_selectable_entity_visible(&assets,&fog,invisibility_ticks,index,campaign_kind,campaign_mission,world.units[index],motions[index],campaign_local_player,true)) {hit=false}
                            if hit {active_count+=1}
                        }
                        if active_count > 0 {
                            additive := keys[int(sdl.Scancode.LSHIFT)] || keys[int(sdl.Scancode.RSHIFT)]
                            previous_selected := selected
                            selected,selection_count = gameplay_selection_combine(selected_flags,group_hits,additive,false)
                            if additive && previous_selected>=0 && previous_selected<len(selected_flags) && selected_flags[previous_selected] {selected=previous_selected}
                            if selected>=0 {_=game_audio_play_selection(&game_audio,audio_bank,world.units[selected],campaign_local_player,!construction[selected].active || construction[selected].complete)}
                            fmt.printf("Control group %d selected (%d entity(s)).\n",group_number,selection_count)
                        } else {
                            fmt.printf("Control group %d has no active visible entities.\n",group_number)
                        }
                    }
                    continue
                }
				#partial switch hotkey_scancode {
                case .ESCAPE:if worker_build_page>0 {worker_build_page=0;build_mode=false} else if order_target_mode != .NONE {order_target_mode=.NONE} else if build_mode {build_mode=false} else if spell_target_mode != .NONE {spell_target_mode=.NONE}
                case .LEFT:cam_x-=f32(game_settings.key_scroll+1)/2
                case .RIGHT:cam_x+=f32(game_settings.key_scroll+1)/2
                case .UP:cam_y-=f32(game_settings.key_scroll+1)/2
                case .DOWN:cam_y+=f32(game_settings.key_scroll+1)/2
                case .F8:markers=!markers
                case .F12:game_menu_open(&game_menu,game_settings);game_menu_save_open(&game_menu,.LOAD)
                case .F5,.F9:hd=!hd;game_settings.classic_graphics=!hd;_=game_settings_save(game_settings_path(),game_settings)
                case .SPACE:paused=!paused
                case .N:if render_check {single_tick=true}
				case .F11:
					save_requested = true
                case .TAB:
                    if render_check && selected>=0 && (int(world.units[selected].kind)>=len(assets.rules) || assets.rules[world.units[selected].kind].flags&0x20==0) {motions[selected].direction=(motions[selected].direction+1)%8}
                case .I,.W,.A,.D:
                    if render_check && selected>=0 {
                        delete(orders[selected].path)
                        orders[selected]={}
                        attacks[selected]={}
						build_orders[selected]={}
						worker_harvest_cancel(&harvest_orders[selected])
                        state:u8=2
                        #partial switch event.key.scancode {case .W:state=3;case .A:state=4;case .D:state=1}
                        facing:=motions[selected].direction
                        motions[selected]=initialize_unit_motion(&assets,world.units[selected])
                        motions[selected].direction=facing
                        _=native_motion_start(assets.script,&motions[selected],world.units[selected].kind,state)
                    }
				case .E:
					if render_check && selected>=0 && alive[selected] {
						slot:=native_pool_first_free_slot(projectiles,death_effects,impact_effects)
						if slot>=0 {death_effects[slot]=start_death_effect(assets.script,motions[selected])}
					}
                }
            case .MOUSE_BUTTON_DOWN:
				mouse_x=event.button.x;mouse_y=event.button.y
                if worker_build_page>0 && (selection_count!=1 || selected!=worker_menu_unit || !hud_commands_owned(&world,alive,selected,campaign_local_player)) {worker_build_page=0;build_mode=false}
                if game_warcraft1_mouse_event(game_settings.warcraft1_mouse,event,&world,zoom,&cam_x,&cam_y,worker_build_page>0 || build_mode || order_target_mode!=.NONE || spell_target_mode!=.NONE) {continue}
                if event.button.button==sdl.BUTTON_RIGHT && worker_build_page>0 {worker_build_page=0;build_mode=false;continue}
				if event.button.button==sdl.BUTTON_RIGHT && order_target_mode != .NONE {order_target_mode=.NONE;continue}
				if event.button.button==sdl.BUTTON_RIGHT && spell_target_mode != .NONE { spell_target_mode=.NONE }
                if event.button.button==sdl.BUTTON_LEFT {
                    owned_commands:=hud_commands_owned(&world,alive,selected,campaign_local_player) && motions[selected].mine_entry_stage==0
                    if !owned_commands {order_target_mode=.NONE}
                    if owned_commands && worker_build_page>0 {
                        c:=hud_build_context(&world,alive,construction,campaign_local_player,campaign_kind>=2)
                        if mouse_x<HUD_WIDTH {
                            slot:=hud_build_slot(mouse_x,mouse_y)
                            if slot==8 {worker_build_page=0;build_mode=false}
                            else if slot>=0 && !build_mode {
                                _,enabled:=hud_build_state(c,worker_build_page,slot)
                                kind,_,valid:=hud_build_item(world.units[selected].kind,worker_build_page,slot)
                                if enabled && valid {
                                    choice,ok:=hud_build_choice(world.units[selected].kind,kind)
                                    if ok && native_player_can_afford(world.player_resources[campaign_local_player],assets.rules[kind]) {build_choice=choice;build_mode=true;hud.command_status=""}
                                    else {hud.command_status="Not enough resources."}
                                }
                            }
                            if slot>=0 {continue}
                        } else if build_mode {
                            kind,valid:=builder_building_kind(world.units[selected].kind,build_choice)
                            enabled:=false
                            for slot in 0..<8 {
                                item,_,ok:=hud_build_item(world.units[selected].kind,worker_build_page,slot)
                                if ok && item==kind {_,enabled=hud_build_state(c,worker_build_page,slot)}
                            }
                            tile_x:=int((mouse_x-HUD_WIDTH)/zoom+cam_x);tile_y:=int(mouse_y/zoom+cam_y)
                            if valid && enabled && native_player_can_afford(world.player_resources[campaign_local_player],assets.rules[kind]) && start_build_order(&world,&assets,motions,alive,orders,attacks,build_orders,selected,kind,tile_x,tile_y) {
                                capture_targets[selected]=-1;worker_harvest_cancel(&harvest_orders[selected])
                                worker_build_page=0;build_mode=false;hud.command_status=""
                                game_audio_play_unit_response(&game_audio,audio_bank,world.units[selected],campaign_local_player)
                            } else {hud.command_status="Blocked, unreachable, or unaffordable."}
                            continue
                        } else {continue}
                    }
                    building_card:=owned_commands && int(world.units[selected].kind)<len(assets.rules) && assets.rules[world.units[selected].kind].flags&0x20!=0
                    if mouse_x<HUD_WIDTH && building_card {
                        slot:=hud_build_slot(mouse_x,mouse_y)
                        if slot>=0 {
                            hud.command_status=""
                              if construction[selected].active && !construction[selected].complete {
                                  if slot==8 {
                                      cancellation:=Match_State{world=world,assets=assets,alive=alive,hit_points=hit_points,motions=motions,construction=construction,orders=orders,attacks=attacks,build_orders=build_orders,harvest_orders=harvest_orders,projectiles=projectiles,death_effects=death_effects,impact_effects=impact_effects,selected=selected,selected_flags=selected_flags}
                                      _=match_cancel_construction(&cancellation,selected,campaign_local_player,false)
                                      world=cancellation.world;selected=cancellation.selected
                                  }
                              } else if training_orders[selected].active || research_orders[selected].active {
                                if slot==8 {_=building_command_cancel(&world,&assets,alive,training_orders,research_orders,selected,campaign_local_player)}
                            } else {
                                card:=hud_building_card(&world,&assets,alive,construction,training_orders,research_orders,selected)
                                food:=native_food_for_match(&input_match,campaign_local_player)
                                if card.present[slot] && !building_command_start(&world,&assets,alive,construction,training_orders,research_orders,selected,campaign_local_player,slot,food) {
                                 hud.command_status=frontend_locale_text(hud.locale,"stat_txt_438","Not enough food...build more farms.") if card.commands[slot].action==.TRAIN && !native_training_food_allowed(card.commands[slot].item,food) else "Not enough resources or unavailable."
                                }
                            }
                            continue
                        }
                    }
                    worker_card:=owned_commands && worker_kind(world.units[selected].kind)
                    if mouse_x<HUD_WIDTH && worker_card {
                        slot:=hud_build_slot(mouse_x,mouse_y)
                        if slot>=0 {
                            gather,cargo:=hud_worker_cargo_state(&world,alive,selected_flags,harvest_orders,campaign_local_player)
                            enabled:=hud_worker_slot_state(slot,selection_count,gather,cargo,world.player_scenario_action_flags[campaign_local_player],campaign_kind>=2)
                            if enabled {
                                hud.command_status="";spell_target_mode=.NONE;order_target_mode=.NONE;build_mode=false
                                switch slot {
                                case 0: order_target_mode=.MOVE
                                case 1: _=hud_stop_selection(&world,&assets,alive,selected_flags,motions,orders,attacks,build_orders,harvest_orders,capture_targets,campaign_local_player,transport)
                                case 2: order_target_mode=.ATTACK
                                case 3: order_target_mode=.REPAIR
                                case 4: order_target_mode=.HARVEST
                                case 5:
                                    issued:=0
                                    for unit,index in world.units {
                                        if !selected_flags[index] || !alive[index] || motions[index].mine_entry_stage!=0 || int(unit.owner)!=campaign_local_player || !worker_kind(unit.kind) {continue}
                                        if start_worker_return_cargo(&world,&assets,motions,alive,construction,orders,attacks,build_orders,harvest_orders,index) {capture_targets[index]=-1;issued+=1}
                                    }
                                    if issued==0 {hud.command_status="No reachable resource depot."}
                                    else {game_audio_play_unit_response(&game_audio,audio_bank,world.units[selected],campaign_local_player)}
                                case 6,7: worker_build_page=slot-5;worker_menu_unit=selected
                                }
                            }
                            continue
                        }
                    }
                    combat_card:=owned_commands && hud_combat_card_kind(world.units[selected].kind)
                    if mouse_x < HUD_WIDTH && combat_card {
                        slot:=hud_combat_slot(mouse_x,mouse_y,world.units[selected].kind)
                        if slot>=0 {
                            if slot==3 {order_target_mode=.PATROL;spell_target_mode=.NONE;build_mode=false
                            } else if slot==8 && hud_demolition_card_kind(world.units[selected].kind) {order_target_mode=.DEMOLISH;spell_target_mode=.NONE;build_mode=false
                            } else if slot==4 && !hud_demolition_card_kind(world.units[selected].kind) {
                                order_target_mode=.NONE;spell_target_mode=.NONE;build_mode=false
                                _=hud_stand_ground_selection(&world,&assets,alive,selected_flags,motions,orders,attacks,build_orders,harvest_orders,capture_targets,campaign_local_player)
                            } else if slot==5 && native_attack_ground_allowed(&assets,world.units[selected].kind) {order_target_mode=.ATTACK_GROUND;spell_target_mode=.NONE;build_mode=false
                            } else if slot==0 || slot==2 {
                                order_target_mode=.MOVE if slot==0 else .ATTACK
                                spell_target_mode=.NONE;build_mode=false
                            } else if slot==1 {
                                order_target_mode=.NONE
                                _=hud_stop_selection(&world,&assets,alive,selected_flags,motions,orders,attacks,build_orders,harvest_orders,capture_targets,campaign_local_player,transport)
                            }
                            continue
                        }
                    }
                    if mouse_x>=HUD_WIDTH && order_target_mode!=.NONE {
                        tile_x:=int((mouse_x-HUD_WIDTH)/zoom+cam_x)
                        tile_y:=int(mouse_y/zoom+cam_y)
                        target:=fog_unit_at_tile(&world,&assets,motions,alive,&fog,invisibility_ticks,campaign_local_player,tile_x,tile_y)
                        issued:=0
                        if order_target_mode==.HARVEST || order_target_mode==.REPAIR {
                            for unit,index in world.units {
                                if !selected_flags[index] || !alive[index] || motions[index].mine_entry_stage!=0 || int(unit.owner)!=campaign_local_player || !worker_kind(unit.kind) && !oil_tanker_kind(unit.kind) {continue}
                                accepted:=false
                                if order_target_mode==.REPAIR {accepted=start_worker_repair(&world,&assets,motions,alive,hit_points,construction,orders,attacks,build_orders,harvest_orders,index,target)}
                                else if harvest_orders[index].cargo_flags&0x20==0 {
                                    if target>=0 && oil_platform_kind(world.units[target].kind) && oil_tanker_kind(unit.kind) {accepted=start_oil_harvest_order(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,index,target)}
                                    else if target>=0 && world.units[target].kind==92 {accepted=start_gold_harvest_order(&world,&assets,motions,alive,gold_mine_stock,orders,attacks,build_orders,harvest_orders,index,target)}
                                    else if native_forest_cell(&world,tree_table,tile_x,tile_y) {accepted=start_lumber_harvest_order(&world,tree_table,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,index,tile_x,tile_y)}
                                }
                                if accepted {capture_targets[index]=-1;issued+=1}
                            }
                        } else {issued=hud_target_selection(&world,&assets,alive,selected_flags,motions,orders,attacks,build_orders,harvest_orders,capture_targets,campaign_local_player,tile_x,tile_y,target,order_target_mode,campaign_kind,campaign_mission)}
                        if issued>0 {
                            if order_target_mode==.MOVE {move_feedback_start(assets.script,((event.button.x-HUD_WIDTH)/zoom+cam_x)*32,(event.button.y/zoom+cam_y)*32,sdl.GetTicks())}
                            order_target_mode=.NONE
                            if owned_commands {game_audio_play_unit_response(&game_audio,audio_bank,world.units[selected],campaign_local_player)}
                        }
                        continue
                    }
                    command_index:=hud_command_index(mouse_x,mouse_y) if owned_commands && !combat_card && !worker_card && !building_card else -1
					if command_index==2 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_spell_available(&world,&assets,world.units[selected],.INVISIBILITY) {
						spell_target_mode=.INVISIBILITY
						fmt.println("Invisibility selected: click a living non-building unit to hide it for 2,000 ticks. Attacking or casting another spell reveals it. Escape cancels.")
					} else if command_index==2 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_raise_dead_caster_kind(world.units[selected].kind) {
						if native_spell_available(&world,&assets,world.units[selected],.WHIRLWIND) {
							spell_target_mode=.WHIRLWIND
							fmt.println("Whirlwind selected: click an area to send a roaming storm that damages nearby units for 800 updates. Escape cancels.")
						} else {fmt.println("Whirlwind is locked. Research Learn Whirlwind at the Temple of the Damned.")}
					} else if command_index==2 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_runes_caster_kind(world.units[selected].kind) {
						if native_spell_available(&world,&assets,world.units[selected],.RUNES) {
							spell_target_mode=.RUNES
							fmt.println("Runes selected: click a tile to lay up to five armed traps in a cross. Each trap deals 50 damage to the first unit that steps on it. Escape cancels.")
						} else {fmt.println("Runes is locked. Research Learn Runes at the Altar of Storms.")}
					} else if command_index==0 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_death_coil_caster_kind(world.units[selected].kind) {
						if native_spell_available(&world,&assets,world.units[selected],.DEATH_COIL) {
							spell_target_mode=.DEATH_COIL
							fmt.println("Death Coil selected: click an area to split up to 50 damage among nearby enemy organic units and heal the Death Knight. Escape cancels.")
						} else {fmt.println("Death Coil is locked. Research Learn Death Coil at the Temple of the Damned.")}
					} else if command_index==2 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_polymorph_caster_kind(world.units[selected].kind) {
						fmt.println("Invisibility is locked. Research Learn Invisibility at a Mage Tower.")
					} else if command_index==0 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_flame_shield_spell_available(&world,&assets,world.units[selected]) {
						spell_target_mode=.FLAME_SHIELD
									fmt.println("Flame Shield selected: click any living non-building unit. Five flame rings damage nearby units. Escape cancels.")
					} else if command_index==0 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_polymorph_caster_kind(world.units[selected].kind) {
						fmt.println("Flame Shield is locked. Research Learn Flame Shield at a Mage Tower.")
					} else if command_index==1 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_heal_caster_kind(world.units[selected].kind) {
						if native_spell_available(&world,&assets,world.units[selected],.EXORCISM) {
							spell_target_mode=.EXORCISM
							fmt.println("Exorcism selected: click an area to damage nearby Undead. Escape cancels.")
						} else {fmt.println("Exorcism is locked. Research Paladin Training and Learn Exorcism at a Church.")}
					} else if command_index==1 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_raise_dead_caster_kind(world.units[selected].kind) {
						if native_spell_available(&world,&assets,world.units[selected],.UNHOLY_ARMOR) {
							spell_target_mode=.UNHOLY_ARMOR
							fmt.println("Unholy Armor selected: click a visible unit to halve its current HP and protect it for 500 ticks. Escape cancels.")
						} else {fmt.println("Unholy Armor is locked. Research Learn Unholy Armor at the Temple of the Damned.")}
					} else if command_index==1 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_polymorph_caster_kind(world.units[selected].kind) {
						if native_spell_available(&world,&assets,world.units[selected],.POLYMORPH) {
							spell_target_mode=.POLYMORPH
							fmt.println("Polymorph selected: click a visible enemy unit to turn it into a critter. Escape cancels.")
						} else {fmt.println("Polymorph is locked. Research Learn Polymorph at a Mage Tower.")}
					} else if command_index==3 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_raise_dead_caster_kind(world.units[selected].kind) {
						if native_spell_available(&world,&assets,world.units[selected],.DEATH_AND_DECAY) {
							spell_target_mode=.DEATH_AND_DECAY
							fmt.println("Death and Decay selected: click an area for five ten-update rot fields. Nearby allies can be hit. Escape cancels.")
						} else {fmt.println("Death and Decay is locked. Research it at the Temple of the Damned.")}
					} else if command_index==3 {
						paused=!paused
					} else if command_index==4 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_spell_for_caster(world.units[selected].kind)!=.NONE {
						build_mode=false
						spell:=native_spell_for_caster(world.units[selected].kind)
						if native_spell_available(&world,&assets,world.units[selected],spell) {
							spell_target_mode=spell
							if spell==.HEAL {fmt.println("Heal selected: click a friendly organic unit. Escape cancels.")}
							else if spell==.SLOW {fmt.println("Slow selected: click a visible unit. Escape cancels.")}
							else if spell==.BLOODLUST {fmt.println("Bloodlust selected: click a friendly unit to double its damage for 750 ticks. Escape cancels.")}
							else {fmt.println("Haste selected: click a visible unit. Escape cancels.")}
						} else if spell==.HEAL {fmt.println("Heal is locked. Research Paladin Training and Learn Heal at a Church.")}
						else if spell==.SLOW {fmt.println("Slow is locked. Research Learn Slow at a Mage Tower.")}
						else if spell==.BLOODLUST {fmt.println("Bloodlust is locked. Research Ogre-Mage Training and Learn Bloodlust at the Altar of Storms.")}
						else {fmt.println("Haste is locked. Research Learn Haste at a Temple of the Damned.")}
					} else if command_index==4 && selected>=0 && selected<len(world.units) && alive[selected] {
						if _,valid:=builder_building_kind(world.units[selected].kind,0);valid {
							worker_build_page=1;worker_menu_unit=selected;hud.command_status="";build_mode=false;order_target_mode=.NONE;spell_target_mode=.NONE
						}
					} else if command_index==4 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].kind)<len(assets.rules) && assets.rules[world.units[selected].kind].flags&0x20!=0 {
						choices,choice_count:=native_training_choices_for_producer(&world,alive,construction,selected)
						if choice_count>0 {
							training_choice_cursor%=choice_count
							item:=choices[training_choice_cursor]
                            if start_training_order(&world,&assets,training_orders,alive,construction,selected,item,research_orders,native_food_for_match(&input_match,campaign_local_player)) {fmt.printf("Building #%d started training kind %d (%d ticks).\n",selected,item,training_orders[selected].duration)}
						}
                    } else if command_index==5 && owned_commands && (world.units[selected].kind==2 || world.units[selected].kind==3) {
                        worker_build_page=2;worker_menu_unit=selected;hud.command_status="";build_mode=false;order_target_mode=.NONE;spell_target_mode=.NONE
					} else if command_index==5 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_polymorph_caster_kind(world.units[selected].kind) {
						if native_spell_available(&world,&assets,world.units[selected],.BLIZZARD) {
							spell_target_mode=.BLIZZARD
							fmt.println("Blizzard selected: click an area to launch five storms with ten follow-up impacts each. Nearby allies can be hit. Escape cancels.")
						} else {fmt.println("Blizzard is locked. Research Learn Blizzard at a Mage Tower.")}
					} else if command_index==5 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && (world.units[selected].kind==13 || world.units[selected].kind==23) {
						if native_spell_available(&world,&assets,world.units[selected],.EYE_OF_KILROGG) {
							spell_target_mode=.EYE_OF_KILROGG
							fmt.println("Eye of Kilrogg selected: click a map tile to summon a scouting eye. Escape cancels.")
						} else {fmt.println("Eye of Kilrogg is locked. Research Ogre-Mage Training, then Eye of Kilrogg at the Altar of Storms.")}
					} else if command_index==5 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_raise_dead_caster_kind(world.units[selected].kind) {
						if native_spell_available(&world,&assets,world.units[selected],.RAISE_DEAD) {
							spell_target_mode=.RAISE_DEAD
							fmt.println("Raise Dead selected: click near corpses to raise Skeletons. Escape cancels.")
						} else {fmt.println("Raise Dead is locked. Research Learn Raise Dead at the Temple of the Damned.")}
					} else if command_index==5 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].owner)==campaign_local_player && native_heal_caster_kind(world.units[selected].kind) {
						if native_spell_available(&world,&assets,world.units[selected],.HOLY_VISION) {
							spell_target_mode=.HOLY_VISION
							fmt.println("Holy Vision selected: click an area to reveal for 1.5 seconds. Escape cancels.")
						} else {fmt.println("Holy Vision is locked. Research Paladin Training at a Church.")}
					} else if command_index==5 && selected>=0 && selected<len(world.units) && alive[selected] && int(world.units[selected].kind)<len(assets.rules) && assets.rules[world.units[selected].kind].flags&0x20!=0 {
						if !training_orders[selected].active && !research_orders[selected].active {
							choices,choice_count:=native_research_choices_for_building(&world,&assets,alive,construction,selected)
							if choice_count>0 {
								research_choice_cursor%=choice_count
								item:=choices[research_choice_cursor]
								if start_research_order(&world,&assets,research_orders,training_orders,alive,construction,selected,item) {fmt.printf("Building #%d started researching upgrade %d (%d ticks).\n",selected,item,research_orders[selected].duration)}
							}
						}
					} else if command_index<0 && mouse_x>=HUD_WIDTH && spell_target_mode!=.NONE {
						tile_x:=int((mouse_x-HUD_WIDTH)/zoom+cam_x)
						tile_y:=int(mouse_y/zoom+cam_y)
						if spell_target_mode==.BLIZZARD {
							if cast_native_blizzard(&world,&assets,alive,mana,projectiles,death_effects,impact_effects,selected,tile_x,tile_y,&combat_rng) {
								native_spell_break_invisibility(invisibility_ticks,selected)
								spell_target_mode=.NONE
								fmt.printf("Blizzard: Mage #%d launched five area storms with ten follow-up impacts each; %d mana remaining. The Mage is excluded from its splash damage.\n",selected,mana[selected])
							} else {fmt.println("Blizzard failed: click a map tile, ensure the Mage has 25 mana, and free projectile slots.")}
						} else if spell_target_mode==.EYE_OF_KILROGG {
							cast_ok,spawned:=cast_native_eye_of_kilrogg(&world,&assets,&motions,&alive,&hit_points,mana,&orders,&attacks,&construction,&build_orders,&harvest_orders,&gold_mine_stock,&training_orders,&render_order,&render_order_count,selected,tile_x,tile_y)
							if cast_ok {
								native_spell_break_invisibility(invisibility_ticks,selected)
								spell_target_mode=.NONE
								if spawned {fmt.printf("Eye of Kilrogg: summoned scout at %d,%d; Ogre-Mage #%d has %d mana remaining.\n",world.units[len(world.units)-1].x,world.units[len(world.units)-1].y,selected,mana[selected])}
								else {fmt.printf("Eye of Kilrogg: no free spawn tile within 12 tiles; Ogre-Mage #%d spent %d mana.\n",selected,EYE_OF_KILROGG_MANA_COST)}
							} else {fmt.println("Eye of Kilrogg failed: research the spell and ensure the Ogre-Mage has 70 mana.")}
						} else if spell_target_mode==.DEATH_COIL {
							cast_ok,shot_count,healed:=cast_native_death_coil(&world,&assets,motions,alive,hit_points,mana,projectiles,death_effects,impact_effects,selected,tile_x,tile_y,&combat_rng)
							if cast_ok {
								native_spell_break_invisibility(invisibility_ticks,selected)
								spell_target_mode=.NONE
								if shot_count>0 {fmt.printf("Death Coil: launched %d class-10 bolts, assigned up to 50 damage, and healed the Death Knight by %d HP; %d mana remains.\n",shot_count,healed,mana[selected])}
								else {fmt.printf("Death Coil: no eligible units in the area; %d mana remains.\n",mana[selected])}
							} else {fmt.println("Death Coil failed: research Learn Death Coil and ensure the Death Knight has 100 mana.")}
						} else if spell_target_mode==.DEATH_AND_DECAY {
							cast_ok,field_count:=cast_native_death_and_decay(&world,&assets,alive,mana,projectiles,death_effects,impact_effects,selected,tile_x,tile_y,&combat_rng)
							if cast_ok {
								native_spell_break_invisibility(invisibility_ticks,selected)
								spell_target_mode=.NONE
								fmt.printf("Death and Decay: Death Knight #%d placed %d rot fields around (%d,%d); %d mana remains. Nearby allies can be hit.\n",selected,field_count,tile_x,tile_y,mana[selected])
							} else {fmt.println("Death and Decay failed: research it at the Temple and ensure the Death Knight has 30 mana.")}
						} else if spell_target_mode==.WHIRLWIND {
							cast_ok,spawned:=cast_native_whirlwind(&world,&assets,alive,mana,projectiles,death_effects,impact_effects,selected,tile_x,tile_y,&combat_rng)
							if cast_ok {
								native_spell_break_invisibility(invisibility_ticks,selected)
								spell_target_mode=.NONE
								if spawned {fmt.printf("Whirlwind: Death Knight #%d sent a roaming class-12 storm over (%d,%d) for 800 updates; %d mana remains.\n",selected,tile_x,tile_y,mana[selected])}
								else {fmt.printf("Whirlwind: no free projectile slot; Death Knight #%d spent %d mana.\n",selected,WHIRLWIND_MANA_COST)}
							} else {fmt.println("Whirlwind failed: research Learn Whirlwind and ensure the Death Knight has 100 mana.")}
						} else if spell_target_mode==.RUNES {
							cast_ok,placed:=cast_native_runes(&world,&assets,motions,alive,mana,rune_traps,assets.script,projectiles,death_effects,impact_effects,selected,tile_x,tile_y)
							if cast_ok {
								native_spell_break_invisibility(invisibility_ticks,selected)
								spell_target_mode=.NONE
								fmt.printf("Runes: Ogre-Mage #%d armed %d traps around (%d,%d); %d mana remains.\n",selected,placed,tile_x,tile_y,mana[selected])
							} else {fmt.println("Runes failed: research Learn Runes and ensure the Ogre-Mage has 200 mana.")}
						} else if spell_target_mode==.EXORCISM {
							damage_dealt,affected_targets,cast_ok:=cast_native_exorcism(&world,&assets,motions,alive,hit_points,mana,unholy_armor_ticks,selected,tile_x,tile_y)
							if cast_ok {
								native_spell_break_invisibility(invisibility_ticks,selected)
								spell_target_mode=.NONE
								for target in affected_targets {
									spawn_native_effect(assets.script,impact_effects,death_effects,projectiles,motions[target],u8(EXORCISM_EFFECT_KIND))
									if hit_points[target]==0 {remove_dead_unit(&world,&assets,target,alive,hit_points,motions,assets.script,death_effects,impact_effects,attacks,orders,projectiles,&selected)}
								}
								fmt.printf("Exorcism: damaged %d Undead unit(s) for %d total HP; Paladin #%d has %d mana remaining.\n",len(affected_targets),damage_dealt,selected,mana[selected])
							} else {fmt.println("Exorcism failed: target an area containing Undead and make sure the Paladin has at least 4 mana.")}
							delete(affected_targets)
						} else if spell_target_mode==.RAISE_DEAD {
							raised_count,cast_ok:=cast_native_raise_dead(&world,&assets,&motions,&alive,&hit_points,mana,&orders,&attacks,&construction,&build_orders,&harvest_orders,&gold_mine_stock,&training_orders,&render_order,&render_order_count,&raised_corpse_used,selected,tile_x,tile_y)
							if cast_ok {
								native_spell_break_invisibility(invisibility_ticks,selected)
								spell_target_mode=.NONE
								fmt.printf("Raise Dead: raised %d Skeleton(s); Death Knight #%d has %d mana remaining.\n",raised_count,selected,mana[selected])
							} else {fmt.println("Raise Dead failed: click within six tiles of an unused corpse and ensure the Death Knight has 50 mana per corpse.")}
						} else if spell_target_mode==.HOLY_VISION {
							if cast_native_holy_vision(&world,&assets,alive,mana,&fog,selected,tile_x,tile_y) {
								native_spell_break_invisibility(invisibility_ticks,selected)
								spell_target_mode=.NONE
								fmt.printf("Holy Vision: area revealed for 1.5 seconds; Paladin #%d has %d mana remaining.\n",selected,mana[selected])
							} else {fmt.println("Holy Vision failed: target a map tile and make sure the Paladin has 25 mana.")}
						} else {
							target:=fog_unit_at_tile(&world,&assets,motions,alive,&fog,invisibility_ticks,campaign_local_player,tile_x,tile_y)
							if target>=0 {
							if spell_target_mode==.FLAME_SHIELD {
								if cast_native_flame_shield(&world,&assets,motions,alive,mana,flame_shield_ticks,&flame_shield_pending,projectiles,death_effects,impact_effects,selected,target) {
									native_spell_break_invisibility(invisibility_ticks,selected)
									spell_target_mode=.NONE
									fmt.printf("Flame Shield: unit #%d is shielded for 500 ticks; a fireball flash appears, then five native flame rings orbit it and damage nearby units. Mage #%d has %d mana remaining.\n",target,selected,mana[selected])
								} else {fmt.println("Flame Shield failed: target an unshielded living non-building unit and ensure the Mage has 80 mana.")}
							} else if spell_target_mode==.INVISIBILITY {
								if cast_native_invisibility(&world,&assets,alive,mana,invisibility_ticks,selected,target) {
									spell_target_mode=.NONE
									spawn_native_effect(assets.script,impact_effects,death_effects,projectiles,motions[target],u8(POLYMORPH_EFFECT_KIND))
									fmt.printf("Invisibility: unit #%d is hidden from enemy selection for 2,000 ticks; Mage #%d has %d mana remaining.\n",target,selected,mana[selected])
								} else {fmt.println("Invisibility failed: target a living non-building unit and ensure the Mage has 200 mana.")}
							} else if spell_target_mode==.POLYMORPH {
								if cast_native_polymorph(&world,&assets,motions,alive,hit_points,mana,speed_modifiers,bloodlust_ticks,unholy_armor_ticks,flame_shield_ticks,invisibility_ticks,orders,attacks,build_orders,harvest_orders,projectiles,selected,target) {
									native_spell_break_invisibility(invisibility_ticks,selected)
									spell_target_mode=.NONE
									spawn_native_effect(assets.script,impact_effects,death_effects,projectiles,motions[target],u8(POLYMORPH_EFFECT_KIND))
									fmt.printf("Polymorph: enemy unit #%d became a neutral critter; Mage #%d has %d mana remaining.\n",target,selected,mana[selected])
								} else {fmt.println("Polymorph failed: target a visible enemy non-building and ensure the Mage has 200 mana.")}
							} else if spell_target_mode==.UNHOLY_ARMOR {
								if cast_native_unholy_armor(&world,&assets,alive,hit_points,mana,unholy_armor_ticks,selected,target) {
									native_spell_break_invisibility(invisibility_ticks,selected)
									spell_target_mode=.NONE
									spawn_native_effect(assets.script,impact_effects,death_effects,projectiles,motions[target],u8(UNHOLY_ARMOR_EFFECT_KIND))
									fmt.printf("Unholy Armor: unit #%d has %d HP and is invulnerable for 500 ticks; Death Knight #%d has %d mana remaining.\n",target,hit_points[target],selected,mana[selected])
								} else {fmt.println("Unholy Armor failed: target a living non-building unit and ensure the Death Knight has 200 mana.")}
							} else if spell_target_mode==.BLOODLUST {
								if cast_native_bloodlust(&world,&assets,alive,mana,bloodlust_ticks,selected,target) {
									native_spell_break_invisibility(invisibility_ticks,selected)
									spell_target_mode=.NONE
									spawn_native_effect(assets.script,impact_effects,death_effects,projectiles,motions[target],u8(BLOODLUST_EFFECT_KIND))
									fmt.printf("Bloodlust: unit #%d will deal double damage for 750 ticks; Ogre-Mage #%d has %d mana remaining.\n",target,selected,mana[selected])
								} else {fmt.println("Bloodlust failed: target a different friendly non-building unit and ensure the Ogre-Mage has 60 mana.")}
							} else if spell_target_mode==.HEAL {
								healed,cast_ok:=cast_native_heal(&world,&assets,alive,hit_points,mana,selected,target)
								if cast_ok {
									native_spell_break_invisibility(invisibility_ticks,selected)
									spell_target_mode=.NONE
									fmt.printf("Heal: unit #%d restored %d HP; Paladin #%d has %d mana remaining.\n",target,healed,selected,mana[selected])
								} else {fmt.println("Heal failed: target must be a friendly organic unit with missing health, and the Paladin needs 5 mana per HP.")}
							} else if cast_native_speed_spell(&world,&assets,alive,mana,speed_modifiers,selected,target,spell_target_mode) {
								native_spell_break_invisibility(invisibility_ticks,selected)
								spell:=spell_target_mode
								spell_target_mode=.NONE
								if spell==.SLOW {fmt.printf("Slow: unit #%d slowed for 1,000 ticks; Mage #%d has %d mana remaining.\n",target,selected,mana[selected])}
								else {fmt.printf("Haste: unit #%d hastened for 1,000 ticks; Death Knight #%d has %d mana remaining.\n",target,selected,mana[selected])}
							} else {fmt.println("Spell failed: target must be a living non-building unit, and the caster needs 50 mana.")}
							} else if spell_target_mode==.HEAL {fmt.println("No visible unit at that location. Select a friendly organic target.")}
							else {fmt.println("No visible unit at that location. Select a visible unit.")}
						}
					} else if command_index<0 && mouse_x>=hud.map_bounds.x && mouse_x<hud.map_bounds.x+hud.map_bounds.w && mouse_y>=hud.map_bounds.y && mouse_y<hud.map_bounds.y+hud.map_bounds.h {
						minimap_dragging=true
						map_x:=(mouse_x-hud.map_bounds.x)/hud.map_bounds.w*f32(world.width)
						map_y:=(mouse_y-hud.map_bounds.y)/hud.map_bounds.h*f32(world.height)
						cam_x=map_x-f32(1280-HUD_WIDTH)/(zoom*2)
						cam_y=map_y-800/(zoom*2)
					} else if command_index<0 && mouse_x>=HUD_WIDTH {
						build_mode=false
						selection_dragging=true
						selection_drag_moved=false
						keys:=sdl.GetKeyboardState(nil)
						selection_additive=keys[int(sdl.Scancode.LSHIFT)] || keys[int(sdl.Scancode.RSHIFT)]
						drag_start_x,drag_start_y=mouse_x,mouse_y
					}
				} else if event.button.button==sdl.BUTTON_RIGHT && mouse_x>=HUD_WIDTH && selected>=0 && build_mode {
					if alive[selected] {
						kind,valid:=builder_building_kind(world.units[selected].kind,build_choice)
						tile_x:=int((event.button.x-HUD_WIDTH)/zoom+cam_x)
						tile_y:=int(event.button.y/zoom+cam_y)
						if valid && start_build_order(&world,&assets,motions,alive,orders,attacks,build_orders,selected,kind,tile_x,tile_y) {
							capture_targets[selected]=-1
							worker_harvest_cancel(&harvest_orders[selected])
							fmt.printf("Worker #%d moving to build kind %d at %d,%d.\n",selected,kind,tile_x,tile_y)
							game_audio_play_unit_response(&game_audio,audio_bank,world.units[selected],campaign_local_player)
							build_mode=false
						} else {fmt.println("Cannot place there: outside the map, blocked terrain, occupied footprint, or unavailable build data.")}
					} else {build_mode=false}
				} else if event.button.button==sdl.BUTTON_RIGHT && mouse_x>=HUD_WIDTH && selected>=0 && selection_count>1 && !build_mode {
					tile_x:=int((event.button.x-HUD_WIDTH)/zoom+cam_x)
					tile_y:=int(event.button.y/zoom+cam_y)
					if tile_x>=0 && tile_y>=0 && tile_x<world.width && tile_y<world.height {
						target:=fog_unit_at_tile(&world,&assets,motions,alive,&fog,invisibility_ticks,campaign_local_player,tile_x,tile_y)
						capture_target:=target>=0 && campaign_objective_capture_target(campaign_kind,campaign_mission,world.units[target])
						escort_destination:=target>=0 && campaign_objective_escort_destination(campaign_kind,campaign_mission,world.units[target])
						transport_passenger:=target>=0 && campaign_objective_is_human10_transport(campaign_kind,campaign_mission) && campaign_human10_traitor_target(world.units[target])
						enemy_target:=target>=0 && !capture_target && !escort_destination && world.units[target].owner!=world.units[selected].owner && world.units[target].kind!=92 && world.units[target].kind!=93 && !oil_platform_kind(world.units[target].kind)
						move_speaker:=-1
						issued:=0
						for unit,index in world.units {
							if !selected_flags[index] || !alive[index] || int(unit.owner)!=campaign_local_player || motions[index].mine_entry_stage!=0 || escort_destination && !campaign_objective_escort_unit(campaign_kind,campaign_mission,unit) || enemy_target && !campaign_objective_can_attack_target(campaign_kind,campaign_mission,unit,world.units[target]) {continue}
							capture_targets[index]=-1
							if escort_destination {
								transport_tasks[index]=CAMPAIGN_TRANSPORT_TASK_IDLE
								if start_objective_destination_order(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,index,target,campaign_kind,campaign_mission) {
									if campaign_objective_is_human10_transport(campaign_kind,campaign_mission) && world.units[index].kind==28 {transport_tasks[index]=CAMPAIGN_TRANSPORT_TASK_UNLOAD}
									game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)
									issued+=1
								}
								else {fmt.printf("Unit #%d cannot reach %s.\n",index,campaign_objective_escort_destination_name(campaign_kind,campaign_mission))}
							} else if transport_passenger && world.units[index].kind==28 {
								if start_human10_transport_load_order(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,transport_tasks,passenger_carriers,passenger_delivered,index,target,campaign_local_player) {game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player);issued+=1}
								else {fmt.printf("Transport #%d cannot reach or load that Alterac traitor.\n",index)}
							} else if capture_target {
								if start_objective_capture_order(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,capture_targets,index,target,campaign_kind,campaign_mission) {game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player);issued+=1}
								else {fmt.printf("Unit #%d cannot reach %s.\n",index,campaign_objective_capture_target_name(campaign_kind,campaign_mission))}
							 } else if target<0 && int(unit.kind)<len(assets.rules) && native_wall_context_allowed(assets.rules[unit.kind],projectile_goal_sqm_flags(&world,tile_x,tile_y)) {
                                if start_wall_attack(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,index,tile_x,tile_y) {game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player);issued+=1}
                            } else if target>=0 && world.units[target].kind==92 && worker_kind(unit.kind) && int(unit.owner)==campaign_local_player {
								if start_gold_harvest_order(&world,&assets,motions,alive,gold_mine_stock,orders,attacks,build_orders,harvest_orders,index,target) {issued+=1}
							 } else if hud_demolition_card_kind(unit.kind) && target>=0 && target!=index && (world.units[target].owner>=8 || offline_relationships[unit.owner][world.units[target].owner]==0) {
                                if start_demolition(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,index,target,tile_x,tile_y) {game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player);issued+=1}
                            } else if enemy_target && !hud_demolition_card_kind(unit.kind) {
								if int(unit.kind)<len(assets.rules) && assets.rules[unit.kind].basic_damage+assets.rules[unit.kind].piercing_damage>0 {
									worker_harvest_cancel(&harvest_orders[index]);build_orders[index]={}
									move_order_clear(&orders[index])
									attacks[index]={}
									melee:=assets.rules[unit.kind].weapon_type==0x1d
									needs_approach:=!unit_in_ground_target_attack_range(&world,&assets,unit,motions[index],world.units[target],motions[target])
									if needs_approach {
										approach,reachable:=plan_attack_approach(&world,&assets,motions,alive,index,target)
										if reachable {orders[index]=approach}
									}
									target_x,target_y:=motion_tile_anchor(motions[target],world.units[target],&assets)
									attacks[index]=Attack_Order{target=target,active=true,target_x=i16(target_x),target_y=i16(target_y)}
									game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)
									issued+=1
								}
							} else if int(unit.kind)<len(assets.rules) && assets.rules[unit.kind].flags&0x20==0 {
								worker_harvest_cancel(&harvest_orders[index]);build_orders[index]={};attacks[index]={}
                                route,reachable:=player_point_move_route(&world,&assets,motions,alive,index,tile_x,tile_y)
								move_order_clear(&orders[index])
                                if reachable {orders[index]=route;if move_speaker<0 {move_speaker=index};issued+=1}
								else {fmt.printf("Selected unit #%d cannot reach destination %d,%d.\n",index,tile_x,tile_y)}
							}
						}
                        if move_speaker>=0 {
                            move_feedback_start(assets.script,((event.button.x-HUD_WIDTH)/zoom+cam_x)*32,(event.button.y/zoom+cam_y)*32,sdl.GetTicks())
                            game_audio_play_unit_response(&game_audio,audio_bank,world.units[move_speaker],campaign_local_player)
                        }
						if escort_destination {fmt.printf("Group escort: %d unit(s) moving to %s.\n",issued,campaign_objective_escort_destination_name(campaign_kind,campaign_mission))}
						else if transport_passenger {fmt.printf("Group transport: %d Transport(s) sent to an Alterac traitor.\n",issued)}
						else if capture_target {fmt.printf("Group capture: %d unit(s) moving to %s.\n",issued,campaign_objective_capture_target_name(campaign_kind,campaign_mission))}
						else if enemy_target {fmt.printf("Group attack: %d unit(s) assigned to target #%d.\n",issued,target)}
						else {fmt.printf("Group move: %d unit(s) received orders near %d,%d.\n",issued,tile_x,tile_y)}
					}
				} else if event.button.button==sdl.BUTTON_RIGHT && mouse_x>=HUD_WIDTH && selected>=0 {
                    unit:=world.units[selected]
                    if alive[selected] && motions[selected].mine_entry_stage==0 && int(unit.kind)<len(assets.rules) && assets.rules[unit.kind].flags&0x20==0 {
						tile_x:=int((event.button.x-HUD_WIDTH)/zoom+cam_x)
                        tile_y:=int(event.button.y/zoom+cam_y)
                        if tile_x>=0 && tile_y>=0 && tile_x<world.width && tile_y<world.height {
                            target:=fog_unit_at_tile(&world,&assets,motions,alive,&fog,invisibility_ticks,campaign_local_player,tile_x,tile_y)
							capture_targets[selected]=-1
                            if target<0 && native_wall_context_allowed(assets.rules[unit.kind],projectile_goal_sqm_flags(&world,tile_x,tile_y)) {
                                if start_wall_attack(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,selected,tile_x,tile_y) {game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)}
                            } else if target>=0 && campaign_objective_is_human10_transport(campaign_kind,campaign_mission) && unit.kind==28 && campaign_human10_traitor_target(world.units[target]) {
								transport_tasks[selected]=CAMPAIGN_TRANSPORT_TASK_IDLE
								if start_human10_transport_load_order(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,transport_tasks,passenger_carriers,passenger_delivered,selected,target,campaign_local_player) {
									game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)
									fmt.printf("Transport #%d sent to load an Alterac traitor.\n",selected)
								} else {fmt.println("Cannot load that Alterac traitor: no route or the Transport is full.")}
							} else if target>=0 && campaign_objective_escort_destination(campaign_kind,campaign_mission,world.units[target]) {
								transport_tasks[selected]=CAMPAIGN_TRANSPORT_TASK_IDLE
								if start_objective_destination_order(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,selected,target,campaign_kind,campaign_mission) {
									if campaign_objective_is_human10_transport(campaign_kind,campaign_mission) && unit.kind==28 {transport_tasks[selected]=CAMPAIGN_TRANSPORT_TASK_UNLOAD}
									game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)
									fmt.printf("Unit #%d moving to %s.\n",selected,campaign_objective_escort_destination_name(campaign_kind,campaign_mission))
								} else {fmt.printf("Cannot reach %s.\n",campaign_objective_escort_destination_name(campaign_kind,campaign_mission))}
							} else if target>=0 && campaign_objective_capture_target(campaign_kind,campaign_mission,world.units[target]) {
								if start_objective_capture_order(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,capture_targets,selected,target,campaign_kind,campaign_mission) {
									game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)
									fmt.printf("Unit #%d moving to secure %s.\n",selected,campaign_objective_capture_target_name(campaign_kind,campaign_mission))
								} else {fmt.printf("Cannot reach %s.\n",campaign_objective_capture_target_name(campaign_kind,campaign_mission))}
							} else if target>=0 && campaign_objective_is_xhuman12(campaign_kind,campaign_mission) && world.units[target].kind==101 && world.units[target].owner==15 && !campaign_objective_can_attack_target(campaign_kind,campaign_mission,unit,world.units[target]) {
								fmt.println("Only Khadgar can destroy the Dark Portal.")
							} else if target>=0 && target!=selected && oil_platform_kind(world.units[target].kind) && oil_tanker_kind(unit.kind) {
								if start_oil_harvest_order(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,selected,target) {
									game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)
									fmt.printf("Oil tanker #%d sent to platform #%d; it will seek a reachable refinery.\n",selected,target)
								} else {fmt.println("Cannot harvest that oil platform: no route, wrong owner, or tanker is committed to construction.")}
							} else if target>=0 && target!=selected && world.units[target].kind==92 && (unit.kind==2 || unit.kind==3) {
								if start_gold_harvest_order(&world,&assets,motions,alive,gold_mine_stock,orders,attacks,build_orders,harvest_orders,selected,target) {
									game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)
									fmt.printf("Worker #%d sent to gold mine #%d (%d actions remain).\n",selected,target,gold_mine_stock[target])
								} else {fmt.println("Cannot harvest that mine: no stock, no route, or worker is committed to construction.")}
							} else if (unit.kind==2 || unit.kind==3) && native_forest_cell(&world,tree_table,tile_x,tile_y) {
								if start_lumber_harvest_order(&world,tree_table,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,selected,tile_x,tile_y) {
									game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)
									fmt.printf("Worker #%d sent to forest at %d,%d.\n",selected,tile_x,tile_y)
								} else {fmt.println("Cannot harvest that forest: no reachable trees or worker is committed to construction.")}
							} else {
								transport_tasks[selected]=CAMPAIGN_TRANSPORT_TASK_IDLE
								worker_harvest_cancel(&harvest_orders[selected])
								build_orders[selected]={}
								if target>=0 && target!=selected && (world.units[target].owner>=8 || offline_relationships[unit.owner][world.units[target].owner]==0) && hud_demolition_card_kind(unit.kind) && campaign_objective_can_attack_target(campaign_kind,campaign_mission,unit,world.units[target]) {
                                    if start_demolition(&world,&assets,motions,alive,orders,attacks,build_orders,harvest_orders,selected,target,tile_x,tile_y) {game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)}
                                } else if target>=0 && target!=selected && world.units[target].owner!=unit.owner && !hud_demolition_card_kind(unit.kind) && campaign_objective_can_attack_target(campaign_kind,campaign_mission,unit,world.units[target]) {
                                if assets.rules[unit.kind].basic_damage+assets.rules[unit.kind].piercing_damage>0 {
                                    delete(orders[selected].path);orders[selected]={}
                                    melee:=assets.rules[unit.kind].weapon_type==0x1d
                                    needs_approach:=!unit_in_ground_target_attack_range(&world,&assets,unit,motions[selected],world.units[target],motions[target])
                                    if needs_approach {
                                        approach,reachable:=plan_attack_approach(&world,&assets,motions,alive,selected,target)
                                        if reachable {orders[selected]=approach}
                                    }
                                    target_x,target_y:=motion_tile_anchor(motions[target],world.units[target],&assets)
                                    attacks[selected]=Attack_Order{target=target,active=true,target_x=i16(target_x),target_y=i16(target_y)}
									game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)
                                }
								} else {
									attacks[selected]={}
                                    route,reachable:=player_point_move_route(&world,&assets,motions,alive,selected,tile_x,tile_y)
					move_order_clear(&orders[selected])
					if reachable {
                        orders[selected]=route
                        move_feedback_start(assets.script,((event.button.x-HUD_WIDTH)/zoom+cam_x)*32,(event.button.y/zoom+cam_y)*32,sdl.GetTicks())
						game_audio_play_unit_response(&game_audio,audio_bank,unit,campaign_local_player)
                        fmt.printf("Move order: unit #%d to %d,%d (%d cached waypoints).\n",selected,tile_x,tile_y,len(route.path))
					} else {
						fmt.printf("Move order: unit #%d cannot reach %d,%d.\n",selected,tile_x,tile_y)
					}
								}
                            }
                        }
                    }
                }
			case .MOUSE_BUTTON_UP:
				if event.button.button==sdl.BUTTON_LEFT && minimap_dragging {minimap_dragging=false;continue}
				if event.button.button!=sdl.BUTTON_LEFT || !selection_dragging {continue}
				mouse_x=event.button.x;mouse_y=event.button.y
				dx,dy:=mouse_x-drag_start_x,mouse_y-drag_start_y
				selection_drag_moved=selection_drag_moved || dx*dx+dy*dy>=25
				selection_dragging=false
				selection_hits:=make([]bool,len(selected_flags),context.temp_allocator)
				if selection_additive {
					for &is_selected,index in selected_flags {
						if is_selected && (index>=len(world.units) || index>=len(alive) || !alive[index] || index>=len(motions) || !gameplay_selectable_entity_visible(&assets,&fog,invisibility_ticks,index,campaign_kind,campaign_mission,world.units[index],motions[index],campaign_local_player,true)) {is_selected=false}
					}
				}
				previous_selected:=selected
			clicked_index:=-1
				if selection_drag_moved {
					left_screen,right_screen:=min(drag_start_x,mouse_x),max(drag_start_x,mouse_x)
					top_screen,bottom_screen:=min(drag_start_y,mouse_y),max(drag_start_y,mouse_y)
					left_screen=max(left_screen,f32(HUD_WIDTH));right_screen=max(right_screen,f32(HUD_WIDTH))
					box_left,box_right:=(left_screen-HUD_WIDTH)/zoom+cam_x,(right_screen-HUD_WIDTH)/zoom+cam_x
					box_top,box_bottom:=top_screen/zoom+cam_y,bottom_screen/zoom+cam_y
					for unit,index in world.units {
						if index>=len(alive) || !alive[index] || index>=len(motions) || !gameplay_selectable_entity_visible(&assets,&fog,invisibility_ticks,index,campaign_kind,campaign_mission,unit,motions[index],campaign_local_player,false) {continue}
						w,h:=unit_footprint(&assets,unit.kind)
						ax,ay:=motion_tile_anchor(motions[index],unit,&assets)
						if f32(ax)<box_right && f32(ax+w)>box_left && f32(ay)<box_bottom && f32(ay+h)>box_top {
							selection_hits[index]=true
						}
					}
				} else {
					cell_x:=(mouse_x-HUD_WIDTH)/zoom+cam_x;cell_y:=mouse_y/zoom+cam_y
					for draw_index:=render_order_count-1;draw_index>=0;draw_index-=1 {
						index:=render_order[draw_index]
						if index<0 || index>=len(world.units) || index>=len(alive) || !alive[index] {continue}
						unit:=world.units[index]
						if index>=len(motions) || !gameplay_selectable_entity_visible(&assets,&fog,invisibility_ticks,index,campaign_kind,campaign_mission,unit,motions[index],campaign_local_player,true) {continue}
						w,h:=unit_footprint(&assets,unit.kind)
						m:=motions[index];ax:=f32(m.x)/32-f32(w)/2;ay:=f32(m.y)/32-f32(h)/2
						if cell_x>=ax && cell_y>=ay && cell_x<ax+f32(w) && cell_y<ay+f32(h) {clicked_index=index;selection_hits[index]=true;break}
					}
				}
				selected,selection_count=gameplay_selection_combine(selected_flags,selection_hits,selection_additive,!selection_drag_moved)
				if selection_additive {
					if !selection_drag_moved && clicked_index>=0 && selected_flags[clicked_index] {selected=clicked_index}
					else if previous_selected>=0 && previous_selected<len(selected_flags) && selected_flags[previous_selected] {selected=previous_selected}
				}
                for hit,index in selection_hits {if hit && selected_flags[index] && alive[index] && (int(world.units[index].owner)==campaign_local_player || world.units[index].owner==15) {_=game_audio_play_selection(&game_audio,audio_bank,world.units[index],campaign_local_player,!construction[index].active || construction[index].complete);break}}
				if selection_drag_moved {fmt.printf("Box selected %d unit(s).\n",selection_count)}
				else if clicked_index>=0 && selected_flags[clicked_index] {
					unit:=world.units[clicked_index];rule:=Unit_Rule{}
					if int(unit.kind)<len(assets.rules) {rule=assets.rules[unit.kind]}
					fmt.printf("Selected #%d: player %d, kind %d, HP %d/%d, armor %d, basic/piercing %d/%d, weapon 0x%02x\n",clicked_index,unit.owner,unit.kind,hit_points[clicked_index],rule.max_hp,rule.armor,rule.basic_damage,rule.piercing_damage,rule.weapon_type)
					training_choice_cursor=0
					research_choice_cursor=0
				} else if clicked_index>=0 {fmt.printf("Deselected #%d; %d unit(s) remain selected.\n",clicked_index,selection_count)}
            case .MOUSE_WHEEL:
				center_x:=cam_x+f32(1280-HUD_WIDTH)/(zoom*2);center_y:=cam_y+400/zoom
                zoom=math.clamp(zoom+event.wheel.y*4,8,96)
				cam_x=center_x-f32(1280-HUD_WIDTH)/(zoom*2);cam_y=center_y-400/zoom
            }
        }
        if !online_active {
            lumber_state:=Match_State{world=world,motions=motions,harvest_orders=harvest_orders,alive=alive,hit_points=hit_points}
            match_lumber_reconcile(&lumber_state)
            match_repair_cleanup(&lumber_state)
        }
        if game_menu.open || game_audio.preferences!=game_settings {game_audio_apply_settings(&game_audio,game_menu.draft if game_menu.open && game_menu.page==.SOUND else game_settings)}
        if save_requested {
            save:=Game_Save{
                version=GAME_SAVE_VERSION,map_path=map_path,campaign_kind=campaign_kind,campaign_mission=campaign_mission,campaign_local_player=campaign_local_player,
                world=world,motions=motions,speed_modifiers=speed_modifiers,bloodlust_ticks=bloodlust_ticks,invisibility_ticks=invisibility_ticks,flame_shield_ticks=flame_shield_ticks,unholy_armor_ticks=unholy_armor_ticks,flame_shield_pending=flame_shield_pending[:],
                orders=orders,attacks=attacks,ai_runtime=ai_runtime,ai_dispatch_states=ai_dispatch_states,ai_resume_states=ai_resume_states,alive=alive,hit_points=hit_points,mana=mana,mana_regen_timer=mana_regen_timer,selected_flags=selected_flags,
                construction=construction,build_orders=build_orders,harvest_orders=harvest_orders,capture_targets=capture_targets,transport=transport,transport_tasks=transport_tasks,passenger_carriers=passenger_carriers,passenger_delivered=passenger_delivered,
                training_orders=training_orders,research_orders=research_orders,raised_corpse_used=raised_corpse_used,gold_mine_stock=gold_mine_stock,projectiles=projectiles,death_effects=death_effects,impact_effects=impact_effects,rune_traps=rune_traps,
                combat_rng=combat_rng,presentation_rng=presentation_rng,fog=fog,selected=selected,cam_x=cam_x,cam_y=cam_y,zoom=zoom,paused=paused,hd=hd,markers=markers,build_mode=build_mode,spell_target_mode=spell_target_mode,build_choice=build_choice,training_choice_cursor=training_choice_cursor,research_choice_cursor=research_choice_cursor,simulation_tick=simulation_tick,
            }
            target:=save_requested_path if save_requested_path!="" else GAME_SAVE_PATH
            if game_save_write(target,&save) {fmt.println("Game saved to",target);game_menu.status="Game saved.";if save_requested_path!="" {game_menu.open=false}}
            else {game_menu.status="Could not save the game."}
            save_requested = false;delete(save_requested_path);save_requested_path=""
        }
        now:=sdl.GetTicks()
        if game_menu.open || (paused && !single_tick) {
            last_tick = now
            next_tick_interval_ms = game_speed_interval_ms(game_settings.game_speed, simulation_tick_phase)
        }
        simulation_updates_this_frame := 0
        for !online_active && simulation_updates_this_frame < 3 && campaign_result == .NONE && !render_check && !game_menu.open && ((!paused && now-last_tick>=next_tick_interval_ms) || single_tick) {
			match := Match_State{
                raised_corpse_used=raised_corpse_used,
				campaign_kind=campaign_kind,
				campaign_mission=campaign_mission,
				campaign_local_player=campaign_local_player,
				world=world,
				motions=motions,
				speed_modifiers=speed_modifiers,
				bloodlust_ticks=bloodlust_ticks,
				invisibility_ticks=invisibility_ticks,
				flame_shield_ticks=flame_shield_ticks,
				unholy_armor_ticks=unholy_armor_ticks,
				flame_shield_pending=flame_shield_pending,
				orders=orders,
				attacks=attacks,
				ai_runtime=ai_runtime,
				ai_dispatch_states=ai_dispatch_states,
				ai_resume_states=ai_resume_states,
				alive=alive,
				hit_points=hit_points,
				mana=mana,
				mana_regen_timer=mana_regen_timer,
				selected_flags=selected_flags,
				construction=construction,
				build_orders=build_orders,
				harvest_orders=harvest_orders,
				capture_targets=capture_targets,
				transport=transport,transport_tasks=transport_tasks,
				passenger_carriers=passenger_carriers,
				passenger_delivered=passenger_delivered,
				training_orders=training_orders,
				research_orders=research_orders,
				gold_mine_stock=gold_mine_stock,
				projectiles=projectiles,
				death_effects=death_effects,
				impact_effects=impact_effects,
				rune_traps=rune_traps,
				combat_rng=combat_rng,presentation_rng=presentation_rng,
				fog=fog,
				selected=selected,
				simulation_tick=simulation_tick,
				assets=assets,
				tree_table=tree_table,
                demolition_tables=demolition_tables,
				tree_table_ok=tree_table_ok,
				offline_setup=offline_setup,
				offline_relationships=offline_relationships,
				ai_bin=ai_bin,
				ai_bin_available=ai_bin_available,
				render_order=render_order,
				render_order_count=render_order_count,
				trace_script_events=trace_script_events,
			}
			match_step(&match)
            raised_corpse_used=match.raised_corpse_used
			campaign_kind=match.campaign_kind
			campaign_mission=match.campaign_mission
			campaign_local_player=match.campaign_local_player
			world=match.world
			motions=match.motions
			speed_modifiers=match.speed_modifiers
			bloodlust_ticks=match.bloodlust_ticks
			invisibility_ticks=match.invisibility_ticks
			flame_shield_ticks=match.flame_shield_ticks
			unholy_armor_ticks=match.unholy_armor_ticks
			flame_shield_pending=match.flame_shield_pending
			orders=match.orders
			attacks=match.attacks
			ai_runtime=match.ai_runtime
			ai_dispatch_states=match.ai_dispatch_states
			ai_resume_states=match.ai_resume_states
			alive=match.alive
			hit_points=match.hit_points
			mana=match.mana
			mana_regen_timer=match.mana_regen_timer
			selected_flags=match.selected_flags
			construction=match.construction
			build_orders=match.build_orders
			harvest_orders=match.harvest_orders
			capture_targets=match.capture_targets
			transport=match.transport
			transport_tasks=match.transport_tasks
			passenger_carriers=match.passenger_carriers
			passenger_delivered=match.passenger_delivered
			training_orders=match.training_orders
			research_orders=match.research_orders
			gold_mine_stock=match.gold_mine_stock
			projectiles=match.projectiles
			death_effects=match.death_effects
			impact_effects=match.impact_effects
			rune_traps=match.rune_traps
			combat_rng=match.combat_rng;presentation_rng=match.presentation_rng
			fog=match.fog
			selected=match.selected
			simulation_tick=match.simulation_tick
			assets=match.assets
			tree_table=match.tree_table
			tree_table_ok=match.tree_table_ok
			offline_setup=match.offline_setup
			offline_relationships=match.offline_relationships
			ai_bin=match.ai_bin
			ai_bin_available=match.ai_bin_available
			render_order=match.render_order
			render_order_count=match.render_order_count
			trace_script_events=match.trace_script_events
			for sound in match.sounds {game_audio_play_unit_sound(&game_audio,audio_bank,sound.id)}
			delete(match.sounds)
			fog_of_war_update(&fog, &world, &assets, motions, alive, campaign_local_player, construction,harvest_orders)
			if campaign_objective_active {
				campaign_status=campaign_objective_status_with_transport_cargo(&world,&assets,alive,construction,motions,campaign_hostiles,passenger_carriers,passenger_delivered,campaign_kind,campaign_mission,campaign_local_player,harvest_orders)
				if campaign_status.result != .NONE {
					campaign_result=campaign_status.result
					paused=true
					if campaign_result == .VICTORY {
						progress_path:=campaign_progress_path()
						progress:=campaign_progress_load(progress_path)
						campaign_progress_mark_completed(&progress,campaign_kind,campaign_mission)
						campaign_progress_saved=campaign_progress_save(progress_path,progress)
						delete(progress_path)
						if campaign_progress_saved { fmt.printf("Campaign mission %d completed; progress saved.\n",campaign_mission) }
						else { fmt.printf("Campaign mission %d completed, but progress could not be saved.\n",campaign_mission) }
						campaign_result_labels[0]=frontend_label_create(renderer,hud.font,"Mission Complete")
						campaign_result_labels[1]=frontend_label_create(renderer,hud.font,campaign_objective_victory_text(campaign_status,campaign_kind,campaign_mission))
						hint:="Progress could not be saved. Press Enter for the campaign menu."
						if campaign_progress_saved { hint="Progress saved. Press Enter for the campaign menu." }
						campaign_result_labels[2]=frontend_label_create(renderer,hud.font,hint)
					} else {
						fmt.println("Campaign mission failed:",campaign_objective_defeat_text(campaign_status,campaign_kind,campaign_mission))
						campaign_result_labels[0]=frontend_label_create(renderer,hud.font,"Defeat")
						campaign_result_labels[1]=frontend_label_create(renderer,hud.font,campaign_objective_defeat_text(campaign_status,campaign_kind,campaign_mission))
						campaign_result_labels[2]=frontend_label_create(renderer,hud.font,"Press Enter to retry from the campaign menu.")
					}
				}
			}
			render_order_count=compact_native_draw_order(render_order,render_order_count,alive)
			resort_native_draw_order(render_order,render_order_count,motions)
			if single_tick || paused { last_tick = now }
			else { last_tick += next_tick_interval_ms }
			simulation_tick_phase = (simulation_tick_phase+1)%3
			next_tick_interval_ms = game_speed_interval_ms(game_settings.game_speed, simulation_tick_phase)
			single_tick=false
			simulation_updates_this_frame += 1
        }
        performance_sim_ms+=sdl.GetTicks()-frame_started
        if !online_active && !paused && !game_menu.open && !render_check && campaign_result==.NONE && game_speed_needs_catchup(sdl.GetTicks(),last_tick,next_tick_interval_ms,simulation_updates_this_frame,skipped_presentations) {
            skipped_presentations+=1
            free_all(context.temp_allocator)
            continue
        }
        skipped_presentations=0
        render_started:=sdl.GetTicks()
        game_hud_refresh_minimap(renderer,&hud,&world,terrain,cv4,&fog)
		for i:=len(selected_flags); i<len(world.units); i+=1 {selected_flags=append_value(bool,selected_flags,false)}
		selection_count=0
		if selected>=0 && (selected>=len(world.units) || selected>=len(alive) || !alive[selected] || selected>=len(motions) || !gameplay_selectable_entity_visible(&assets,&fog,invisibility_ticks,selected,campaign_kind,campaign_mission,world.units[selected],motions[selected],campaign_local_player,true)) {selected=-1}
		for &is_selected,index in selected_flags {
			if is_selected && index < len(world.units) && index < len(alive) && alive[index] && index < len(motions) && gameplay_selectable_entity_visible(&assets,&fog,invisibility_ticks,index,campaign_kind,campaign_mission,world.units[index],motions[index],campaign_local_player,true) {
				selection_count+=1
				if selected<0 {selected=index}
			} else {is_selected=false}
		}
		title:=fmt.tprintf("War2Arena | %s | Click/drag selects; Shift adds/toggles; Ctrl+1-0 saves groups; number recalls; right-click orders", "HD" if hd else "Classic")
		if selection_count>1 {title=fmt.tprintf("War2Arena | %s | %d units selected | right-click to move or attack as a group", "HD" if hd else "Classic",selection_count)}
		else if selected>=0 {resources:=world.player_resources[int(world.units[selected].owner)];title=fmt.tprintf("War2Arena | %s | Unit #%d player %d kind %d | %dG %dL %dO | State %d frame %d | right-click resource sites to harvest", "HD" if hd else "Classic",selected,world.units[selected].owner,world.units[selected].kind,resources.gold,resources.lumber,resources.oil,motions[selected].state,motions[selected].frame)}
		if selected>=0 && alive[selected] {
			choices,choice_count:=native_training_choices_for_producer(&world,alive,construction,selected)
			if choice_count>0 {
				training_choice_cursor%=choice_count
				if training_orders[selected].active {
					order:=training_orders[selected]
					title=fmt.tprintf("War2Arena | Building #%d training kind %d | %d/%d | Training in progress",selected,order.item,order.progress,order.duration)
				} else {
					item:=choices[training_choice_cursor];rule:=assets.rules[item];resources:=world.player_resources[int(world.units[selected].owner)]
					title=fmt.tprintf("War2Arena | Building #%d | Train kind %d (%dG/%dL/%dO; bank %dG/%dL/%dO) | See command card hotkeys",selected,item,rule.gold_cost,rule.lumber_cost,rule.oil_cost,resources.gold,resources.lumber,resources.oil)
				}
			}
			if research_orders[selected].active {
				order:=research_orders[selected]
				title=fmt.tprintf("War2Arena | Building #%d researching upgrade %d | %d/%d | Research in progress",selected,order.item,order.progress,order.duration)
			} else if !training_orders[selected].active {
				choices,choice_count:=native_research_choices_for_building(&world,&assets,alive,construction,selected)
				if choice_count>0 {
					research_choice_cursor%=choice_count
					item:=choices[research_choice_cursor];rule:=assets.upgrades[item];resources:=world.player_resources[int(world.units[selected].owner)]
					title=fmt.tprintf("War2Arena | Building #%d | Research upgrade %d (%dG/%dL/%dO; bank %dG/%dL/%dO) | See command card hotkeys",selected,item,rule.gold_cost,rule.lumber_cost,rule.oil_cost,resources.gold,resources.lumber,resources.oil)
				}
			}
		}
		if selected>=0 && world.units[selected].kind==92 && selected<len(gold_mine_stock) {title=fmt.tprintf("War2Arena | Gold mine #%d | %d actions of stock",selected,gold_mine_stock[selected])}
		if selected>=0 && selected<len(harvest_orders) && harvest_orders[selected].active && !harvest_orders[selected].repair && !harvest_orders[selected].return_only {
			resources:=world.player_resources[int(world.units[selected].owner)]
			if harvest_orders[selected].source==.Lumber {title=fmt.tprintf("War2Arena | Worker #%d harvesting forest | %dG %dL %dO",selected,resources.gold,resources.lumber,resources.oil)}
			else if harvest_orders[selected].source==.Oil {title=fmt.tprintf("War2Arena | Oil tanker #%d serving platform #%d | %dG %dL %dO",selected,harvest_orders[selected].mine,resources.gold,resources.lumber,resources.oil)}
			else {title=fmt.tprintf("War2Arena | Worker #%d gold mine #%d | %dG %dL %dO",selected,harvest_orders[selected].mine,resources.gold,resources.lumber,resources.oil)}
		}
		if build_mode && selected>=0 {
			kind,_:=builder_building_kind(world.units[selected].kind,build_choice)
			resources:=world.player_resources[int(world.units[selected].owner)]
			rule:=assets.rules[kind]
			title=fmt.tprintf("War2Arena | Build %d costs %dG/%dL/%dO | bank %dG/%dL/%dO | green available, red blocked or unaffordable",kind,rule.gold_cost,rule.lumber_cost,rule.oil_cost,resources.gold,resources.lumber,resources.oil)
		}
        cursor_now:=sdl.GetTicks()
        game_edge_scroll(window,&world,mouse_x,mouse_y,zoom,f32(cursor_now-cursor_previous_tick)/1000,&cam_x,&cam_y,!game_menu.open && !command_hotkey_editor.active && !online_chat_open && !paused,game_settings.mouse_scroll)
        cursor_previous_tick=cursor_now
        _=sdl.SetWindowTitle(window,arena_player.Window_Title(title))
        grayscale:=pause_scene_required(online_active,paused,game_menu.open)
        if !grayscale {paused_scene.valid=false}
        if !grayscale || !paused_scene.valid || paused_scene.dirty {
        capturing:=grayscale && pause_scene_begin(renderer,&paused_scene)
        _=sdl.SetRenderDrawColor(renderer,16,19,24,255);_=sdl.RenderClear(renderer)
		render_clip:=sdl.Rect{HUD_WIDTH,0,1280-HUD_WIDTH,800}
		_=sdl.SetRenderClipRect(renderer,&render_clip)
		render_cam_x:=cam_x-f32(HUD_WIDTH)/zoom
        for y in 0..<world.height {for x in 0..<world.width {
			dx:=f32(HUD_WIDTH)+(f32(x)-cam_x)*zoom;dy:=(f32(y)-cam_y)*zoom
			if dx+zoom<f32(HUD_WIDTH) || dy+zoom<0 || dx>1280 || dy>800 {continue}
			destination:=sdl.FRect{dx,dy,zoom,zoom}
			if !fog_tile_explored(&fog,x,y) && !fog_tile_visible(&fog,x,y) {
				_=sdl.SetRenderDrawColor(renderer,0,0,0,255)
				_=sdl.RenderFillRect(renderer,&destination)
				continue
			}
            tile:=world.tiles[y*world.width+x]
            index:=native_terrain_tile_index(world.era,cv4,tile)
            src:=sdl.FRect{f32(index%16)*32,f32(index/16)*32,32,32}
			_=sdl.RenderTexture(renderer,terrain,&src,&destination)

        }}
		for i in 0..<render_order_count {
			index:=render_order[i]
			render_unit:=world.units[index]
			if unit_is_start_location_marker(render_unit.kind) {continue}
			if !fog_entity_visible_with_invisibility(&fog,render_unit,motions[index],&assets,invisibility_ticks,index,campaign_local_player) {continue}
			base_kind:=unit_base_kind(render_unit.kind)
			if index<len(harvest_orders) && harvest_orders[index].active && int(base_kind)<len(assets.rules) {
				cargo_kind,has_cargo:=native_worker_cargo_sprite(render_unit.kind,motions[index].state,assets.rules[base_kind].flags,harvest_orders[index].cargo_flags)
				if has_cargo {render_unit.kind=cargo_kind}
			}
            if selected_flags[index] && int(base_kind)<len(assets.rules) && assets.rules[base_kind].flags&0x20==0 {
                viewer:=online_seat if online_active else campaign_local_player
                related:=selection_outline_relationship(&world,offline_relationships,int(render_unit.owner),viewer,online_active)
                color:=selection_outline_color(selection_outline_palette_index(int(render_unit.owner),viewer,related))
                draw_selection_outline(renderer,&assets,render_unit.kind,motions[index],color,render_cam_x,cam_y,zoom)
            }
			_=draw_unit(renderer,&assets,render_unit,motions[index],hd,render_cam_x,cam_y,zoom,int(construction[index].render_offset))
		}
        for effect in death_effects {
			if fog_tile_visible(&fog,int(effect.motion.x)/32,int(effect.motion.y)/32) {_=draw_death_effect(renderer,&assets,effect,hd,render_cam_x,cam_y,zoom)}
		}
        for effect in impact_effects {
			if fog_tile_visible(&fog,int(effect.motion.x)/32,int(effect.motion.y)/32) {_=draw_death_effect(renderer,&assets,effect,hd,render_cam_x,cam_y,zoom)}
		}
        // Fog is composited after sprites so large units cannot extend into
        // hidden terrain merely because one tile of their footprint is visible.
        for y in 0..<world.height {for x in 0..<world.width {
            dx:=f32(HUD_WIDTH)+(f32(x)-cam_x)*zoom;dy:=(f32(y)-cam_y)*zoom
            if dx+zoom<f32(HUD_WIDTH) || dy+zoom<0 || dx>1280 || dy>800 {continue}
            destination:=sdl.FRect{dx,dy,zoom,zoom}
            if !fog_tile_explored(&fog,x,y) && !fog_tile_visible(&fog,x,y) {
                _=sdl.SetRenderDrawColor(renderer,0,0,0,255);_=sdl.RenderFillRect(renderer,&destination)
                continue
            }
			if !fog_tile_visible(&fog,x,y) {
				_=sdl.SetRenderDrawColor(renderer,0,0,0,165)
				_=sdl.RenderFillRect(renderer,&destination)
			}
			cell:=y*fog.width+x
			if fog_masks!=nil && cell<len(fog.visible_shade) && cell<len(fog.explored_shade) {
				visible_shade,explored_shade:=fog.visible_shade[cell],fog.explored_shade[cell]
				if visible_shade>0 && visible_shade<16 {
					src_mask:=sdl.FRect{320+f32(visible_shade)*32,0,32,32}
					_=sdl.SetTextureAlphaMod(fog_masks,165)
					_=sdl.RenderTexture(renderer,fog_masks,&src_mask,&destination)
				}
				unexplored:=NATIVE_FOG_COMBINE[explored_shade][visible_shade]
				if unexplored>0 && unexplored<16 {
					src_mask:=sdl.FRect{320+f32(unexplored)*32,0,32,32}
					_=sdl.SetTextureAlphaMod(fog_masks,255)
					_=sdl.RenderTexture(renderer,fog_masks,&src_mask,&destination)
				}
			}
        }}
        for unit,index in world.units {
			if !alive[index] || unit_is_start_location_marker(unit.kind) {continue}
			if !fog_entity_visible_with_invisibility(&fog,unit,motions[index],&assets,invisibility_ticks,index,campaign_local_player) {continue}
            flashing:=unit.kind==92 && mine_order_flashing(index)
            base:=unit_base_kind(unit.kind)
            building:=int(base)<len(assets.rules) && assets.rules[base].flags&0x20!=0
            if (selected_flags[index] && building) || flashing {
                viewer:=online_seat if online_active else campaign_local_player
                related:=selection_outline_relationship(&world,offline_relationships,int(unit.owner),viewer,online_active)
                color:=selection_outline_color(selection_outline_palette_index(int(unit.owner),viewer,related))
                draw_selection_outline(renderer,&assets,unit.kind,motions[index],color,render_cam_x,cam_y,zoom)
            }
            if markers {
                w,h:=unit_footprint(&assets,unit.kind);m:=motions[index]
                _=sdl.SetRenderDrawColor(renderer,70,170,255,255)
                rect:=sdl.FRect{f32(HUD_WIDTH)+(f32(m.x)/32-f32(w)/2-cam_x)*zoom,(f32(m.y)/32-f32(h)/2-cam_y)*zoom,f32(w)*zoom,f32(h)*zoom}
                _=sdl.RenderRect(renderer,&rect)
            }
        }
		if selection_dragging && selection_drag_moved {
			left,right:=min(drag_start_x,mouse_x),max(drag_start_x,mouse_x)
			top,bottom:=min(drag_start_y,mouse_y),max(drag_start_y,mouse_y)
			left=max(left,f32(HUD_WIDTH))
			selection_rect:=sdl.FRect{left,top,max(0,right-left),bottom-top}
			_=sdl.SetRenderDrawColor(renderer,175,220,255,240)
			_=sdl.RenderRect(renderer,&selection_rect)
		}
        if online_active {online_selection_draw(renderer)}
        if markers {for order in orders {
            if !order.active || len(order.path)==0 && !order.native_point { continue }
            _=sdl.SetRenderDrawColor(renderer,255,225,70,230)
            point:=Move_Point{order.native_goal_x,order.native_goal_y}
            if !order.native_point {point=order.path[len(order.path)-1]}
			target:=sdl.FRect{f32(HUD_WIDTH)+(f32(point.x)-cam_x)*zoom,(f32(point.y)-cam_y)*zoom,zoom,zoom}
            _=sdl.RenderRect(renderer,&target)
        }}
        move_feedback_update(assets.script,sdl.GetTicks())
        _=draw_death_effect(renderer,&assets,move_feedback.effect,hd,render_cam_x,cam_y,zoom)
		if build_mode && selected>=0 && selected<len(world.units) && alive[selected] && mouse_x>=0 && mouse_y>=0 {
			kind,kind_ok:=builder_building_kind(world.units[selected].kind,build_choice)
			tile_x:=int((mouse_x-HUD_WIDTH)/zoom+cam_x);tile_y:=int(mouse_y/zoom+cam_y)
			if kind_ok {
				w,h:=unit_footprint(&assets,kind)
				resources:=world.player_resources[int(world.units[selected].owner)]
				placeable:=building_placement_clear(&world,&assets,motions,alive,kind,tile_x,tile_y,world.units[selected].kind) && !build_site_reserved(&assets,build_orders,kind,tile_x,tile_y,selected) && native_player_can_afford(resources,assets.rules[kind])
				if placeable {_=sdl.SetRenderDrawColor(renderer,70,235,115,230)} else {_=sdl.SetRenderDrawColor(renderer,245,75,65,230)}
				ghost:=sdl.FRect{f32(HUD_WIDTH)+(f32(tile_x)-cam_x)*zoom,(f32(tile_y)-cam_y)*zoom,f32(w)*zoom,f32(h)*zoom}
				_=sdl.RenderRect(renderer,&ghost)
			}
		}
		for shot in projectiles {
			if !shot.active {continue}
			attacker_is_local:=shot.attacker>=0 && shot.attacker<len(world.units) && int(world.units[shot.attacker].owner)==campaign_local_player
			if !attacker_is_local && !fog_tile_visible(&fog,int(shot.x)/32,int(shot.y)/32) {continue}
			if !draw_projectile(renderer,&assets,shot,hd,render_cam_x,cam_y,zoom) {
				if shot.weapon_type==13 || shot.weapon_type==14 {_=sdl.SetRenderDrawColor(renderer,225,205,155,255)}
				else {_=sdl.SetRenderDrawColor(renderer,255,205,65,255)}
				mark:=sdl.FRect{f32(HUD_WIDTH)+(f32(shot.x)/32-cam_x)*zoom-3,(f32(shot.y)/32-cam_y)*zoom-3,6,6}
				_=sdl.RenderFillRect(renderer,&mark)
			}
		}
        for unit,index in world.units {
			if !alive[index] || hit_points[index]<=0 || unit_is_start_location_marker(unit.kind) {continue}
			if !fog_entity_visible_with_invisibility(&fog,unit,motions[index],&assets,invisibility_ticks,index,campaign_local_player) {continue}
			max_hp:=assets.rules[unit.kind].max_hp
            if max_hp<=0 {continue}
            w,h:=unit_footprint(&assets,unit.kind);m:=motions[index]
            if game_settings.healthbar_mode==0 || game_settings.healthbar_mode==2 && hit_points[index]<max_hp {
                box:=unit_selection_outline(&assets,unit.kind,m)
                bx:=f32(HUD_WIDTH)+(f32(box.left)/32-cam_x)*zoom
                by:=(f32(box.bottom)/32-cam_y)*zoom+3 if game_settings.healthbars_below else (f32(box.top)/32-cam_y)*zoom-4
                bw:=f32(box.right-box.left+1)/32*zoom
                hud_fill(renderer,bx,by,bw,3,0,0,0,255)
                color:=hud_health_color(hit_points[index],max_hp)
                hud_fill(renderer,bx,by,bw*f32(clamp(hit_points[index],0,max_hp))/f32(max_hp),3,color.r,color.g,color.b,255)
            }
			if construction[index].active && !construction[index].complete {
				progress:=sdl.FRect{f32(HUD_WIDTH)+(f32(m.x)/32-f32(w)/2-cam_x)*zoom,(f32(m.y)/32-f32(h)/2-cam_y)*zoom-7,zoom*f32(w)*f32(construction[index].progress)/255,2}
				_=sdl.SetRenderDrawColor(renderer,70,210,255,255);_=sdl.RenderFillRect(renderer,&progress)
			}
			if training_orders[index].active && training_orders[index].duration>0 {
				progress:=sdl.FRect{f32(HUD_WIDTH)+(f32(m.x)/32-f32(w)/2-cam_x)*zoom,(f32(m.y)/32-f32(h)/2-cam_y)*zoom-10,zoom*f32(w)*f32(training_orders[index].progress)/f32(training_orders[index].duration),2}
				_=sdl.SetRenderDrawColor(renderer,255,220,80,255);_=sdl.RenderFillRect(renderer,&progress)
			}
			if research_orders[index].active && research_orders[index].duration>0 {
				progress:=sdl.FRect{f32(HUD_WIDTH)+(f32(m.x)/32-f32(w)/2-cam_x)*zoom,(f32(m.y)/32-f32(h)/2-cam_y)*zoom-13,zoom*f32(w)*f32(research_orders[index].progress)/f32(research_orders[index].duration),2}
				_=sdl.SetRenderDrawColor(renderer,100,180,255,255);_=sdl.RenderFillRect(renderer,&progress)
			}
		}
		_=sdl.SetRenderClipRect(renderer,nil)
		food_view:=Match_State{world=world,assets=assets,alive=alive,hit_points=hit_points,construction=construction,harvest_orders=harvest_orders,transport=transport,passenger_carriers=passenger_carriers}
		food:=hud_food_for_match(&food_view,campaign_local_player)
		if online_active && online_state.has_view && online_state.view.has_food {food=online_state.view.food}
		game_hud_draw(renderer,&hud,&world,&assets,motions,alive,selected_flags,hit_points,mana,invisibility_ticks,speed_modifiers,construction,training_orders,research_orders,harvest_orders,&fog,campaign_local_player,selected,selection_count,cam_x,cam_y,zoom,paused || game_menu.open,hd,spell_target_mode,game_settings.game_speed,order_target_mode,worker_build_page,build_mode,build_choice,campaign_kind>=2,transport,food)
		hotkey_hud_draw(renderer,&hud,&world,&assets,alive,selected_flags,construction,training_orders,research_orders,harvest_orders,selected,campaign_local_player,worker_build_page,selection_count,build_mode,campaign_kind>=2,transport)
		if campaign_objective_active && campaign_result == .NONE && !game_settings.hide_objectives {
			hud_fill(renderer,HUD_WIDTH+14,40,500,66,18,13,9,220)
			hud_rect(renderer,HUD_WIDTH+14,40,500,66,142,100,45,255)
			hud_text_draw(renderer,hud.font,&hud.text[26],"MISSION OBJECTIVES",HUD_WIDTH+28,45)
			hud_text_draw(renderer,hud.font,&hud.text[27],campaign_objective_progress_text(campaign_status,campaign_kind,campaign_mission),HUD_WIDTH+28,63)
			hud_text_draw(renderer,hud.font,&hud.text[28],campaign_objective_description(campaign_kind,campaign_mission),HUD_WIDTH+28,80)
		}
        if capturing {_=pause_scene_finish(renderer,&paused_scene)}
        }
        if grayscale {pause_scene_draw(renderer,&paused_scene)}
		if campaign_result != .NONE {
			hud_fill(renderer,HUD_WIDTH+54,285,540,190,12,9,7,242)
			hud_rect(renderer,HUD_WIDTH+54,285,540,190,176,126,55,255)
			frontend_draw_label(renderer,campaign_result_labels[0],HUD_WIDTH+54+(540-campaign_result_labels[0].w)/2,320)
			frontend_draw_label(renderer,campaign_result_labels[1],HUD_WIDTH+54+(540-campaign_result_labels[1].w)/2,365)
			frontend_draw_label(renderer,campaign_result_labels[2],HUD_WIDTH+54+(540-campaign_result_labels[2].w)/2,415)
		}
        if game_menu.open { game_menu_draw(renderer, &game_menu, game_settings.game_speed, mouse_x, mouse_y) }
		hotkeys_draw(renderer,hud.font)
        if render_check {
            if game_menu_check && !game_menu.open {fmt.eprintln("HUD Menu click did not open the campaign menu.");arena_last_error="Campaign menu input check failed.";return}
            if end_scenario_check==1 && (campaign_result!=.DEFEAT || game_menu.open || !paused) {arena_last_error="Surrender input check failed.";return}
            if end_scenario_check==2 && !arena_exit_program {arena_last_error="Exit Program input check failed.";return}
            if building_command_check>=7 {
                if building_check_target<0 || alive[building_check_target] || selected>=0 || game_menu.open || world.player_resources[campaign_local_player]!=building_check_bank {fmt.eprintln("Construction cancellation SDL input failed:",building_command_check);arena_last_error="Construction cancellation input check failed.";return}
                fmt.println("Construction cancellation SDL input/refund check passed:",building_command_check)
            } else if building_command_check>0 && building_command_check!=5 && building_command_check!=6 {
                valid:=false
                if building_command_check==1 {valid=training_orders[selected].active && training_orders[selected].item==2}
                else if building_command_check==2 {valid=research_orders[selected].active && research_orders[selected].item==0}
                else {valid=!training_orders[selected].active && !research_orders[selected].active && world.player_resources[campaign_local_player]==building_check_bank && world.player_pending_upgrades[campaign_local_player]==0}
                if !valid {fmt.eprintln("Building card click failed to start/cancel production:",building_command_check);arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
                fmt.println("Building card SDL click/start/cancel check passed:",building_command_check)
            }
            if worker_command_check>0 {
                task:=harvest_orders[selected]
                valid:=task.active && order_target_mode==.NONE
                if worker_command_check==1 {valid=valid && task.repair && task.repair_target==worker_check_target}
                else if worker_command_check==2 {valid=valid && task.return_only && task.phase==.To_Depot && task.depot>=0}
                else {valid=valid && !task.repair && !task.return_only && task.source==.Gold && task.mine==worker_check_target}
                if !valid {fmt.eprintln("Worker card click failed to issue its gameplay order:",worker_command_check);arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
                fmt.println("Worker card SDL click/target input issued gameplay order",worker_command_check)
            }
            if hud_build_check==4 {
                if worker_build_page!=0 || build_mode || build_orders[selected].active || game_menu.open {fmt.eprintln("Worker menu cancellation changed an order or opened the pause menu.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
                fmt.println("Build menu right-click, Cancel button, and Escape consumed pending selection without issuing a build order or opening the pause menu.")
            }
            if hud_build_check==3 {
                if worker_build_page!=0 || build_mode || !build_orders[selected].active || build_orders[selected].kind!=58 {fmt.eprintln("Build-menu input did not issue the Farm placement order.");arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
                fmt.println("Build-menu icon and battlefield clicks issued a reachable Farm build order.")
            }
            surface:=sdl.RenderReadPixels(renderer,nil)
            if surface==nil {fmt.eprintln(sdl.GetError());arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return};defer sdl.DestroySurface(surface)
            c,_:=strings.clone_to_cstring(screenshot);defer delete(c)
            if !img.SavePNG(surface,c) {fmt.eprintln(sdl.GetError());arena_last_error="Warcraft II could not continue. Check its installation and generated runtime assets.";return}
            fmt.println("Saved",screenshot);return
        }
        if online_active {
            online_text(renderer,hud.font,HUD_WIDTH+12,30,"Observer - full map" if online_seat>=8 else "Multiplayer")
            for line,i in online_state.chat[max(0,len(online_state.chat)-4):] {online_text(renderer,hud.font,HUD_WIDTH+12,54+f32(i)*22,fmt.tprintf("%s%s: %s","[Observers] " if line.observers else "",line.name,line.text))}
            if online_chat_open {online_text(renderer,hud.font,HUD_WIDTH+12,745,fmt.tprintf("%s (Tab to switch): %s_","Allies" if online_chat_allies && online_seat<8 else "Everyone",online_buffer(online_chat_input[:])))}
            if online_error!="" {online_text(renderer,hud.font,HUD_WIDTH+12,720,online_error)}
            if online_state.lobby.finished {online_text(renderer,hud.font,HUD_WIDTH+12,690,fmt.tprintf("Match finished. Winning team: %d. Esc returns to the menu.",online_state.winner_team+1))}
        }
        if online_replay.active {draw_online_replay(renderer,hud.font)}
        draw_ranked_result(renderer,&hud)
        game_cursor_size=game_menu.draft.mouse_size if game_menu.open && game_menu.page==.PREFERENCES else game_settings.mouse_size
        cursors.Rebuild(&game_cursors,window,!hd,game_cursor_size)
        set_game_cursor(game_cursor_index(&world,&assets,motions,alive,&fog,invisibility_ticks,campaign_local_player,selected,mouse_x,mouse_y,cam_x,cam_y,zoom,order_target_mode,spell_target_mode,build_mode,!game_menu.open && !command_hotkey_editor.active && !online_chat_open && !paused && (!online_active || online_seat<8)))
        if performance_stall {sdl.Delay(100)}
        performance_render_ms+=sdl.GetTicks()-render_started
        _=sdl.RenderPresent(renderer)
        if !performance_check {_=sdl.ShowWindow(window)}
        frame_elapsed:=sdl.GetTicks()-frame_started
        if frame_elapsed<16 {sdl.Delay(u32(16-frame_elapsed))}
        if performance_check {
            performance_frames+=1
            elapsed:=sdl.GetTicks()-performance_started
            if elapsed>=5000 {
                fmt.printf("PERF elapsed_ms=%d frames=%d ticks=%d sim_ms=%d render_ms=%d speed=%d\n",elapsed,performance_frames,simulation_tick,performance_sim_ms,performance_render_ms,game_settings.game_speed+1)
                if performance_actor>=0 {fmt.printf("MOVE actor=%d pixels=%d\n",performance_actor,int(motions[performance_actor].x)-int(performance_origin))}
                running=false
            }
        }
        free_all(context.temp_allocator)
    }
			for &order in orders { move_order_clear(&order) }
}
