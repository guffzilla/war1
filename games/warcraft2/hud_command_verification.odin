package warcraft2

import "core:fmt"

Hud_Command_Case :: struct { kind,owner: u8, levels: [11]u8, icons: [3]u16 }

verify_hud_commands :: proc() -> bool {
    cases: []Hud_Command_Case
    if !read_json("analysis/hud/command-cases.json",&cases) { return false }
    defer delete(cases)
    if len(cases) != 810 { return false }
    for test in cases {
        levels := test.levels
        if !hud_combat_card_kind(test.kind) { return false }
        for slot in 0..<3 {
            if hud_combat_icon(test.kind,slot,levels) != test.icons[slot] { fmt.eprintln("Native command icon mismatch:",test,slot); return false }
        }
    }
    // Edge and gutter clicks must not activate neighboring buttons.
    hitboxes := [9][3]int{{20,478,0},{109,552,0},{110,478,-1},{115,478,-1},{116,478,1},{212,478,2},{302,478,-1},{20,553,-1},{19,478,-1}}
    for test in hitboxes {
        if hud_combat_slot(f32(test[0]),f32(test[1])) != test[2] { return false }
    }
    units := [4]Placed_Unit{{x=1,y=1,kind=0,owner=0},{x=6,y=6,kind=0,owner=1},{x=10,y=10,kind=0,owner=0},{x=12,y=12,kind=0,owner=0}}
    world := Pud{width=16,height=16,units=units[:]}
    rules := [1]Unit_Rule{{flags=0x80001,footprint_w=1,footprint_h=1,basic_damage=6,weapon_type=0x1d}}
    script := [12]u8{2,0,0,0,0,0,10,0,0,0,1,1}
    assets := Unit_Assets{rules=rules[:],script=script[:]}
    alive := [4]bool{true,true,true,false}
    flags := [4]bool{true,true,false,true}
    motions: [4]Native_Motion
    orders: [4]Move_Order
    attacks: [4]Attack_Order
    builds: [4]Build_Order
    harvests: [4]Harvest_Order
    captures := [4]int{1,1,1,1}
    defer { for &order in orders { move_order_clear(&order) } }
    for unit,index in units {
        motions[index] = initialize_unit_motion(&assets,unit)
        orders[index] = {path=make([]Move_Point,1),active=true}
        attacks[index] = {target=1,active=true}
    }
    if hud_commands_owned(&world,alive[:],1,0) || hud_commands_owned(&world,alive[:],3,0) || hud_commands_owned(&world,alive[:],-1,0) || !hud_commands_owned(&world,alive[:],0,0) { return false }
    issued := hud_target_selection(&world,&assets,alive[:],flags[:],motions[:],orders[:],attacks[:],builds[:],harvests[:],captures[:],0,4,4,-1,.ATTACK,-1,0)
    if issued != 1 || !orders[0].active || attacks[0].active || attacks[0].tactical!=.ATTACK_MOVE { return false }
    issued = hud_target_selection(&world,&assets,alive[:],flags[:],motions[:],orders[:],attacks[:],builds[:],harvests[:],captures[:],0,4,4,2,.ATTACK,-1,0)
    if issued != 0 || attacks[0].tactical!=.ATTACK_MOVE { return false }
    harvests[0].cargo_flags = 0xa0
    issued = hud_target_selection(&world,&assets,alive[:],flags[:],motions[:],orders[:],attacks[:],builds[:],harvests[:],captures[:],0,4,4,1,.MOVE,-1,0)
    if issued != 1 || !orders[0].active || attacks[0].active || captures[0] != -1 || harvests[0].cargo_flags != 0xa0 { return false }
    last := orders[0].path[len(orders[0].path)-1]
    if last.x != 4 || last.y != 4 { return false }
    issued = hud_target_selection(&world,&assets,alive[:],flags[:],motions[:],orders[:],attacks[:],builds[:],harvests[:],captures[:],0,6,6,1,.ATTACK,-1,0)
    if issued != 1 || !attacks[0].active || attacks[0].target != 1 { return false }
    if hud_stop_selection(&world,&assets,alive[:],flags[:],motions[:],orders[:],attacks[:],builds[:],harvests[:],captures[:],0) != 1 { return false }
    if orders[0].active || len(orders[0].path) != 0 || attacks[0].active || motions[0].state != 2 || harvests[0].cargo_flags != 0xa0 { return false }
    for index in 1..<4 {
        if !orders[index].active || !attacks[index].active || captures[index] != 1 { return false }
    }
    flags[2] = true
    if hud_stop_selection(&world,&assets,alive[:],flags[:],motions[:],orders[:],attacks[:],builds[:],harvests[:],captures[:],0) != 2 { return false }
    if orders[2].active || len(orders[2].path) != 0 || attacks[2].active || !orders[1].active || !orders[3].active { return false }
    flags[2] = false
    motions[0].state = 4
    issued = hud_target_selection(&world,&assets,alive[:],flags[:],motions[:],orders[:],attacks[:],builds[:],harvests[:],captures[:],0,1,1,-1,.MOVE,-1,0)
    if issued != 1 || orders[0].active || motions[0].state != 2 { return false }
    fmt.println("Combat command icons match 810 native predicates; Move/Attack/Stop, hitboxes, and selection ownership checks passed.")
    return true
}

