package warcraft2

import sdl "vendor:sdl3"

worker_kind :: proc(kind: u8) -> bool { return kind == 2 || kind == 3 }

// Cargo belongs to the worker, even after its harvesting order is cancelled.
worker_harvest_cancel :: proc(order: ^Harvest_Order) {
    previous:=order^
    order^ = {cargo_flags=previous.cargo_flags}
    // Native Stop/Move leave +70 (the remembered oil source) intact.
    // Cancel the active job independently of that remembered pointer.
    if previous.source==.Oil && previous.mine>=0 {
     order.source=.Oil;order.mine=previous.mine;order.depot=-1;order.return_only=previous.return_only
    }
    if previous.source==.Lumber && previous.native_lumber {
     order.source=.Lumber;order.mine=previous.mine;order.depot=-1;order.native_lumber=true;order.return_only=previous.return_only
    }
}

// Arithmetic in 004be220: four HP per work callback, one gold and
// lumber on every second callback. The credit is shared by the target.
worker_repair_pulse :: proc(hp: ^int, maximum: int, credit: ^int, bank: ^Player_Resources) -> bool {
    if hp^ >= maximum || bank.gold <= 0 || bank.lumber <= 0 { return false }
    hp^ = min(hp^+4,maximum)
    credit^ += 1
    if credit^ >= 2 {credit^ -= 2; bank.gold -= 1; bank.lumber -= 1}
    return true
}

start_worker_repair :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, hp: []int, construction: []Construction_State, orders: []Move_Order, attacks: []Attack_Order, builds: []Build_Order, harvest: []Harvest_Order, worker,target: int) -> bool {
    if worker>=0 && worker<len(motions) && motions[worker].mine_entry_stage!=0 {return false}
    if worker < 0 || worker >= len(world.units) || target < 0 || target >= len(world.units) || !alive[worker] || !alive[target] { return false }
    unit,building := world.units[worker],world.units[target]
    if !worker_kind(unit.kind) || int(unit.owner)>=len(world.player_resources) || unit.owner != building.owner || int(building.kind) >= len(assets.rules) || assets.rules[building.kind].flags&0x20 == 0 || hp[target] >= assets.rules[building.kind].max_hp || construction[target].active && !construction[target].complete || builds[worker].active { return false }
    native:=native_ground_pursuit_supported(world,assets,motions,worker,target) && len(assets.script)>0
    route:Move_Order;reachable:bool
    if native {route,reachable=native_repair_route(world,assets,motions,alive,worker,target)}
    else {route,reachable=plan_gold_harvest_leg(world,assets,motions,alive,worker,target)}
    if !reachable { return false }
    move_order_clear(&orders[worker]); orders[worker] = route
    attacks[worker] = {}
    cargo := harvest[worker].cargo_flags
    harvest[worker] = {active=true,repair=true,repair_target=target,cargo_flags=cargo,native_repair=native}
    return true
}

find_worker_return_route :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, construction: []Construction_State, worker: int, source: Harvest_Source, cargo:u8=0) -> (int,Move_Order,bool) {
    if source==.Oil {return find_oil_refinery_route(world,assets,motions,alive,worker,construction)}
    if source==.Gold {return find_gold_depot_route(world,assets,motions,alive,worker,construction,0xa0 if cargo==0 else cargo)}
    return find_lumber_depot_route(world,assets,motions,alive,worker,construction,0x60 if cargo==0 else cargo)
}

hud_return_selection :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,construction:[]Construction_State,orders:[]Move_Order,attacks:[]Attack_Order,builds:[]Build_Order,harvest:[]Harvest_Order,flags:[]bool,targets:[]int,owner:int) -> int {
 issued:=0
 for unit,i in world.units {
  if !flags[i] || !alive[i] || int(unit.owner)!=owner {continue}
  if start_worker_return_cargo(world,assets,motions,alive,construction,orders,attacks,builds,harvest,i) {targets[i]=-1;issued+=1}
 }
 return issued
}

start_worker_return_cargo :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, construction: []Construction_State, orders: []Move_Order, attacks: []Attack_Order, builds: []Build_Order, harvest: []Harvest_Order, worker: int) -> bool {
    if worker>=0 && worker<len(motions) && motions[worker].mine_entry_stage!=0 {return false}
    if worker < 0 || worker >= len(world.units) || !alive[worker] || !worker_kind(world.units[worker].kind) && !oil_tanker_kind(world.units[worker].kind) || int(world.units[worker].owner)>=len(world.player_resources) || builds[worker].active { return false }
    old := harvest[worker]
    if old.cargo_flags&0x20 == 0 || !oil_tanker_kind(world.units[worker].kind) && old.cargo_flags&0xc0 == 0 { return false }
    source := Harvest_Source.Oil if oil_tanker_kind(world.units[worker].kind) else .Gold if old.cargo_flags&0x80 != 0 else .Lumber
    depot,route,found := find_worker_return_route(world,assets,motions,alive,construction,worker,source,old.cargo_flags)
    if source==.Lumber && old.native_lumber {
     move_order_clear(&route)
     depot,route,found=native_lumber_depot_route(world,assets,motions,alive,worker,construction,old.cargo_flags)
    }
    if !found && source==.Oil && motions[worker].tanker_hold>0 {
     move_order_clear(&orders[worker]);worker_harvest_cancel(&harvest[worker]);motions[worker].tanker_stop=true;return true
    }
    if !found { return false }
    move_order_clear(&orders[worker]); orders[worker] = route; attacks[worker] = {}
    resume := old.active && !old.repair && !old.return_only && old.source == source
    if source==.Oil {resume=old.source==.Oil && old.cargo_flags&8!=0 && old.mine>=0 && old.mine<len(world.units) && oil_platform_kind(world.units[old.mine].kind) && world.units[old.mine].owner==world.units[worker].owner}
    if source==.Lumber && old.native_lumber {resume=old.cargo_flags&8!=0 && old.mine>=0 && old.mine<world.width*world.height}
    harvest[worker] = {active=true,return_only=!resume,source=source,phase=.To_Depot,mine=old.mine if resume else -1,depot=depot,cargo_flags=old.cargo_flags,native_lumber=old.native_lumber && source==.Lumber}
    if source==.Oil {motions[worker].tanker_stop=false}
    return true
}

advance_worker_manual_orders :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, hp: []int, construction: []Construction_State, orders: []Move_Order, harvest: []Harvest_Order) {
    for &task,worker in harvest {
        if !task.active || task.source==.Oil || (!task.repair && !task.return_only) || depot_work_phase(task.phase) { continue }
        if task.native_repair {
            if !alive[worker] {worker_harvest_cancel(&task)}
            continue
        }
        if !alive[worker] { task = {}; continue }
        if !worker_kind(world.units[worker].kind) || int(world.units[worker].owner)>=len(world.player_resources) {worker_harvest_cancel(&task);continue}
        target := task.repair_target if task.repair else task.depot
        if target < 0 || target >= len(world.units) || !alive[target] || world.units[target].owner != world.units[worker].owner || construction[target].active && !construction[target].complete {
            move_order_clear(&orders[worker])
            if task.return_only {
                depot,route,found:=find_worker_return_route(world,assets,motions,alive,construction,worker,task.source)
                if found {task.depot=depot;task.route_blocked=false;orders[worker]=route;continue}
            }
            worker_harvest_cancel(&task)
            _ = native_motion_start(assets.script,&motions[worker],world.units[worker].kind,2)
            continue
        }
        if task.route_blocked {continue}
        if orders[worker].active { continue }
        if !unit_tiles_adjacent(assets,world.units[worker],motions[worker],world.units[target],motions[target]) {
            route,reachable := plan_gold_harvest_leg(world,assets,motions,alive,worker,target,24 if task.return_only else 0)
            if reachable {move_order_clear(&orders[worker]);orders[worker]=route}
            else {worker_harvest_cancel(&task)}
            continue
        }
        if task.repair {
            rule := assets.rules[world.units[target].kind]
            if !worker_repair_pulse(&hp[target],rule.max_hp,&construction[target].repair_credit,&world.player_resources[int(world.units[worker].owner)]) {
                worker_harvest_cancel(&task)
                _ = native_motion_start(assets.script,&motions[worker],world.units[worker].kind,2)
                continue
            }
            construction[target].hp = i16(hp[target])
            motions[worker].direction = motion_facing_toward(int(motions[target].x)-int(motions[worker].x),int(motions[target].y)-int(motions[worker].y))
            if motions[worker].state != 4 {_ = native_motion_start(assets.script,&motions[worker],world.units[worker].kind,4)}
        } else {
            cargo,accepted := native_harvest_deposit(&world.player_resources[int(world.units[worker].owner)],task.cargo_flags,assets.rules[world.units[worker].kind].flags,assets.rules[world.units[target].kind].flags,native_harvest_structure_bonuses(world,alive,construction,world.units[worker].owner))
            if accepted {task = {cargo_flags=cargo&0x1f}}
            else {worker_harvest_cancel(&task)}
            _ = native_motion_start(assets.script,&motions[worker],world.units[worker].kind,2)
        }
    }
}

// Root descriptors 2/3. Build menus require one worker; resource buttons
// reflect the selected workers' cargo, as in 004e47d0/004e4810.
hud_worker_slot_state :: proc(slot, count: int, can_gather,has_cargo: bool, flags: u32, expansion: bool) -> bool {
    switch slot {
    case 0,1,2,3: return true
    case 4: return can_gather
    case 5: return has_cargo
    case 6: return count == 1 && (flags&0x24070000 != 0 || flags&0x2000000 != 0 || expansion && flags&0x80000000 != 0)
    case 7: return count == 1 && flags&0x41f88000 != 0
    }
    return false
}

hud_worker_cargo_state :: proc(world: ^Pud, alive,selected: []bool, harvest: []Harvest_Order, owner: int) -> (gather,cargo: bool) {
    for unit,index in world.units {
        if !alive[index] || !selected[index] || int(unit.owner) != owner || !worker_kind(unit.kind) { continue }
        if harvest[index].cargo_flags&0x20 != 0 {cargo=true} else {gather=true}
    }
    return
}

hud_worker_card_draw :: proc(renderer: ^sdl.Renderer, hud: ^Game_Hud, world: ^Pud, unit: Placed_Unit, count: int, gather,cargo,expansion,hd: bool) {
    labels := [8]string{"Move","Stop","Attack","Repair","Harvest","Return cargo","Basic build","Advanced build"}
    mx,my: f32
    _ = sdl.GetMouseState(&mx,&my)
    footer := "Choose a command; see icon hotkeys"
    hud_text_draw(renderer,hud.font,&hud.text[10],"WORKER COMMANDS",76,453)
    for slot in 0..<8 {
        enabled := hud_worker_slot_state(slot,count,gather,cargo,world.player_scenario_action_flags[unit.owner],expansion)
        // Native resource/menu predicates use the always-false visibility
        // callback, so unavailable buttons are absent.
        if !enabled { continue }
        x,y := f32(20+(slot%3)*96),f32(478+(slot/3)*56)
        hud_fill(renderer,x,y,90,52,22,22,21,232)
        hud_rect(renderer,x,y,90,52,177,143,91,255)
        _ = hud_icon_draw(renderer,hud,hud_worker_icon(unit.kind,slot),unit.owner,world.era,hd,x+16,y+1,58)
        if hud_build_slot(mx,my)==slot {footer=labels[slot]}
    }
    if hud.command_status!="" {footer=hud.command_status}
    hud_text_draw(renderer,hud.font,&hud.text[23],footer,20,668)
}

hud_worker_icon :: proc(kind: u8, slot: int) -> u16 {
    variant := u16(kind-2)
    icons := [8]u16{83+variant,164+variant*3,116+variant*3,85,86,89+variant,87,88}
    return icons[slot]
}
