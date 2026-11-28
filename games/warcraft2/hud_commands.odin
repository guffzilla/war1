package warcraft2

import "core:fmt"
import sdl "vendor:sdl3"

Hud_Order_Target :: enum { NONE, MOVE, ATTACK, HARVEST, REPAIR, ATTACK_GROUND, PATROL, DEMOLISH, UNLOAD }

// 008c5f48 descriptors use three columns; native movement/combat slots
// include Patrol (3), Stand Ground (4), and eligible Attack Ground (5).
hud_combat_card_kind :: proc(kind: u8) -> bool {
    switch kind {
    case 0,1,4,5,6,7,8,9,14,15,18,19,32,33: return true
    }
    return false
}

hud_commands_owned :: proc(world: ^Pud, alive: []bool, selected, local_player: int) -> bool {
    return local_player >= 0 && local_player < len(world.player_resources) && selected >= 0 && selected < len(world.units) && selected < len(alive) && alive[selected] && int(world.units[selected].owner) == local_player
}

hud_demolition_card_kind :: proc(kind:u8) -> bool {return kind==14 || kind==15}

hud_combat_slot :: proc(x,y: f32,kind:u8=0) -> int {
    step,height:=81,75;if hud_demolition_card_kind(kind) {step,height=56,50}
    if x < 20 || y < 478 { return -1 }
    column, row := int((x-20)/96), int((y-478)/f32(step))
    if column >= 3 || row >= 3 || x-(20+f32(column*96)) >= 90 || y-(478+f32(row*step)) >= f32(height) { return -1 }
    return row*3+column
}

hud_combat_icon :: proc(kind: u8, slot: int, levels: [11]u8) -> u16 {
    orc := u16(kind&1)
    if slot==8 && hud_demolition_card_kind(kind) {return 142+orc}
    if slot==3 {return 184+orc if kind==32 || kind==33 || hud_demolition_card_kind(kind) else 178+orc}
    if slot==4 {return 180+orc}
    if slot==5 {return 182+orc}
    if kind==32 || kind==33 {
     if slot==0 {return 157-orc}
     if slot==1 {return 153-orc*3+u16(min(levels[4],2))}
     return 144+orc*3+u16(min(levels[3],2))
    }
    if slot == 0 { return 83+orc }
    if slot == 1 { return 164+orc*3+u16(min(levels[2],2)) }
    return 124+orc*3+u16(min(levels[0],2)) if kind == 8 || kind == 9 || kind == 18 || kind == 19 else 116+orc*3+u16(min(levels[1],2))
}

hud_combat_card_draw :: proc(renderer: ^sdl.Renderer, hud: ^Game_Hud, unit: Placed_Unit, era: int, hd: bool, target_mode: Hud_Order_Target, levels: [11]u8,ground_available:bool=false) {
    labels := [9]string{"Move", "Stop", "Attack","Patrol","Stand Ground","Attack Ground","","","Demolish"}
    demo:=hud_demolition_card_kind(unit.kind)
    step,height,icon_size,label_y:=81,75,82,56
    if demo {step,height,icon_size,label_y=56,50,46,34}
    for slot in 0..<9 {
        if slot>=6 && !(demo && slot==8) || slot==4 && demo || slot==5 && !ground_available {continue}
        x,y := f32(20+(slot%3)*96), f32(478+(slot/3)*step)
        hud_fill(renderer,x,y,90,f32(height),22,22,21,232)
        active := (slot == 0 && target_mode == .MOVE) || (slot == 2 && target_mode == .ATTACK) || (slot==5 && target_mode==.ATTACK_GROUND) || (slot==3 && target_mode==.PATROL) || (slot==8 && target_mode==.DEMOLISH)
        hud_rect(renderer,x,y,90,f32(height),255 if active else 177,220 if active else 143,112 if active else 91,255)
        _ = hud_icon_draw(renderer,hud,hud_combat_icon(unit.kind,slot,levels),unit.owner,era,hd,x+4,y+3,f32(icon_size))
        hud_text_draw(renderer,hud.font,&hud.text[11+slot*2],labels[slot],x+8,y+f32(label_y))
    }
    if target_mode==.NONE {hud_text_draw(renderer,hud.font,&hud.text[30],"Choose an order, then left-click",20,642)}
    else {hud_text_draw(renderer,hud.font,&hud.text[31],"Right-click or Escape cancels targeting",20,642)}
}

// The command layer only touches owned, living mobile selections. Stop
// releases the route allocation. Native tankers retain the interpreter until
// the queued Stop reaches its checkpoint.
hud_stop_selection :: proc(world: ^Pud, assets: ^Unit_Assets, alive, flags: []bool, motions: []Native_Motion, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, capture_targets: []int, local_player: int,transport:[]Transport_State=nil) -> int {
    issued := 0
    for unit,index in world.units {
        if !flags[index] || !alive[index] || motions[index].mine_entry_stage!=0 || int(unit.owner) != local_player || int(unit.kind) >= len(assets.rules) || assets.rules[unit.kind].flags&0x20 != 0 || unit_is_start_location_marker(unit.kind) { continue }
        queued_tanker_stop:=tanker_queue_stop(world,assets,motions,orders,index)
        queued_repair_stop:=native_repair_queue_stop(&harvest_orders[index])
        move_order_clear(&orders[index])
        attacks[index], build_orders[index] = {}, {}
        if !queued_repair_stop {worker_harvest_cancel(&harvest_orders[index])}
        capture_targets[index] = -1
        if index<len(transport) {transport_state_clear_intention(&transport[index])}
        if !queued_tanker_stop && !queued_repair_stop && !motions[index].ground_step {_ = native_motion_start(assets.script,&motions[index],unit.kind,2)}
        issued += 1
    }
    return issued
}

// Explicit Move ignores entities under the cursor. Attack on empty terrain
// starts attack-move; a clicked entity still requires a visible legal enemy.
hud_target_selection :: proc(world: ^Pud, assets: ^Unit_Assets, alive, flags: []bool, motions: []Native_Motion, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, capture_targets: []int, local_player, tile_x,tile_y,target: int, mode: Hud_Order_Target, campaign_kind, campaign_mission: int) -> int {
    if mode == .NONE || tile_x < 0 || tile_y < 0 || tile_x >= world.width || tile_y >= world.height { return 0 }
    if mode==.ATTACK && target==-1 {
     issued:=0
     for unit,index in world.units {if flags[index] && alive[index] && int(unit.owner)==local_player && start_attack_coordinate(world,assets,motions,alive,orders,attacks,build_orders,harvest_orders,index,tile_x,tile_y) {capture_targets[index]=-1;issued+=1}}
     return issued
    }
    if mode==.DEMOLISH {
     issued:=0
     for unit,index in world.units {if flags[index] && alive[index] && int(unit.owner)==local_player && start_demolition(world,assets,motions,alive,orders,attacks,build_orders,harvest_orders,index,target,tile_x,tile_y) {capture_targets[index]=-1;issued+=1}}
     return issued
    }
    if mode==.PATROL {
     issued:=0
     for unit,index in world.units {if flags[index] && alive[index] && int(unit.owner)==local_player && start_tactical_order(world,assets,motions,alive,orders,attacks,build_orders,harvest_orders,index,tile_x,tile_y,.PATROL) {capture_targets[index]=-1;issued+=1}}
     return issued
    }
    if mode==.ATTACK_GROUND {
     issued:=0
     for unit,index in world.units {if flags[index] && alive[index] && int(unit.owner)==local_player && start_ground_attack(world,assets,motions,alive,orders,attacks,build_orders,harvest_orders,index,tile_x,tile_y) {capture_targets[index]=-1;issued+=1}}
     return issued
    }
    if mode == .ATTACK && (target < 0 || target >= len(world.units) || !alive[target] || int(world.units[target].owner) == local_player || world.units[target].owner == 15) { return 0 }
    issued := 0
    for unit,index in world.units {
        if !flags[index] || !alive[index] || motions[index].mine_entry_stage!=0 || int(unit.owner) != local_player || int(unit.kind) >= len(assets.rules) || assets.rules[unit.kind].flags&0x20 != 0 || unit_is_start_location_marker(unit.kind) { continue }
        next_order: Move_Order
        if mode == .ATTACK {
            if assets.rules[unit.kind].basic_damage+assets.rules[unit.kind].piercing_damage <= 0 || !campaign_objective_can_attack_target(campaign_kind,campaign_mission,unit,world.units[target]) { continue }
            melee := assets.rules[unit.kind].weapon_type == 0x1d
            in_range := unit_in_ground_target_attack_range(world,assets,unit,motions[index],world.units[target],motions[target])
            if !in_range {
                reachable: bool
                next_order,reachable = plan_attack_approach(world,assets,motions,alive,index,target)
                if !reachable { continue }
            }
        } else {
            route,reachable := player_point_move_route(world,assets,motions,alive,index,tile_x,tile_y)
            if !reachable { continue }
            next_order = route
        }
        move_order_clear(&orders[index])
        orders[index] = next_order
        attacks[index], build_orders[index] = {}, {}
        worker_harvest_cancel(&harvest_orders[index])
        capture_targets[index] = -1
        if mode == .ATTACK {
            tx,ty := motion_tile_anchor(motions[target],world.units[target],assets)
            attacks[index] = {target=target,active=true,target_x=i16(tx),target_y=i16(ty)}
        } else if !next_order.active {
            _ = native_motion_start(assets.script,&motions[index],unit.kind,2)
        }
        issued += 1
    }
    return issued
}

hud_stand_ground_selection :: proc(world:^Pud,assets:^Unit_Assets,alive,flags:[]bool,motions:[]Native_Motion,orders:[]Move_Order,attacks:[]Attack_Order,build:[]Build_Order,harvest:[]Harvest_Order,captures:[]int,owner:int) -> int {
 issued:=0
 for unit,index in world.units {if flags[index] && alive[index] && int(unit.owner)==owner && start_tactical_order(world,assets,motions,alive,orders,attacks,build,harvest,index,0,0,.STAND_GROUND) {captures[index]=-1;issued+=1}}
 return issued
}
