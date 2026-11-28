package warcraft2

import "core:fmt"

Hud_Build_Case :: struct {
    worker: u8,
    page: int,
    ctx: Hud_Build_Context `json:"context"`,
    icons: [9]u16,
    kinds: [9]u8,
    visible,enabled: [9]bool,
}

verify_hud_build_menu :: proc() -> bool {
    cases: []Hud_Build_Case
    if !read_json("analysis/hud/build-cases.json",&cases) { return false }
    defer delete(cases)
    if len(cases) != 320 { return false }
    for test in cases {
        for slot in 0..<9 {
            visible,enabled := hud_build_state(test.ctx,test.page,slot)
            if visible != test.visible[slot] || enabled != test.enabled[slot] {fmt.eprintln("Native build predicate mismatch:",test,slot);return false}
            kind,icon,valid := hud_build_item(test.worker,test.page,slot)
            if slot == 8 {
                if test.kinds[slot] != 110 || test.icons[slot] != 91 { return false }
            } else if valid {
                if kind != test.kinds[slot] || icon != test.icons[slot] { return false }
                choice,found := hud_build_choice(test.worker,kind)
                recovered,ok := builder_building_kind(test.worker,choice)
                if !found || !ok || recovered != kind { return false }
            } else if test.kinds[slot] != 0 { return false }
        }
    }
    if _,_,valid := hud_build_item(0,1,0); valid { return false }
    if hud_build_slot(212,590) != 8 || hud_build_slot(110,478) != -1 || hud_build_slot(20,530) != -1 || hud_build_slot(302,590) != -1 { return false }
    // Existing saved build-choice indices retain their meaning.
    if kind,ok := builder_building_kind(2,14); !ok || kind != 86 { return false }
    if kind,ok := builder_building_kind(3,14); !ok || kind != 87 { return false }
    units := [5]Placed_Unit{{kind=74,owner=0},{kind=76,owner=0},{kind=72,owner=1},{kind=88,owner=0},{kind=90,owner=0}}
    alive := [5]bool{true,true,true,true,false}
    construction: [5]Construction_State
    construction[1] = {active=true,complete=false}
    world := Pud{units=units[:]}
    world.player_scenario_action_flags[0] = 0x12345678
    c := hud_build_context(&world,alive[:],construction[:],0,true)
    if !c.town_hall || !c.keep || c.castle || c.lumber_mill || c.shipyard || c.flags != 0x12345678 || !c.expansion { return false }
    fmt.println("Build menu icons, action arguments, and visibility/availability match 320 native cases; hitboxes, saved choices, and live prerequisite checks passed.")
    return true
}
