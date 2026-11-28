package warcraft2

import "core:fmt"
import sdl "vendor:sdl3"

Hud_Build_Context :: struct {
    flags: u32,
    town_hall,lumber_mill,shipyard,keep,castle,expansion: bool,
}

// Descriptors in groups 111..114. Byte 17 carries the action's building
// argument; byte 16 is a separate availability-callback argument.
hud_build_item :: proc(worker: u8, page, slot: int) -> (kind: u8, icon: u16, valid: bool) {
    if (worker != 2 && worker != 3) || slot < 0 || slot >= 8 || page < 1 || page > 2 { return }
    basic := [8]u8{58,60,74,76,82,0,64,103}
    advanced := [8]u8{72,78,84,68,66,62,80,70}
    basic_icons := [8]u16{38,42,40,44,46,0,60,92}
    advanced_icons := [8]u16{48,52,50,58,56,62,64,72}
    if page == 1 && slot == 5 { return }
    kind = (basic[slot] if page == 1 else advanced[slot])+(worker-2)
    icon = (basic_icons[slot] if page == 1 else advanced_icons[slot])+u16(worker-2)
    valid = true
    return
}

hud_build_choice :: proc(worker, kind: u8) -> (int,bool) {
    for choice in 0..<BUILDING_CHOICE_COUNT {
        candidate,ok := builder_building_kind(worker,choice)
        if ok && candidate == kind { return choice,true }
    }
    return 0,false
}

// 004e4270..004e4793: visibility is scenario-mask driven; advanced
// availability also tests per-player building counters. Resources are
// checked when choosing/placing, rather than hiding the button.
hud_build_state :: proc(c: Hud_Build_Context, page, slot: int) -> (visible,enabled: bool) {
    if slot == 8 { return true,true }
    if slot < 0 || slot >= 8 || page < 1 || page > 2 || page == 1 && slot == 5 { return false,false }
    basic_masks := [8]u32{0x10000,0x20000,0x4000000,0x40000,0x20000000,0,0x2000000,0x80000000}
    advanced_masks := [8]u32{0x40000000,0x200000,0x400000,0x800000,0x80000,0x1000000,0x100000,0x8000}
    mask := basic_masks[slot] if page == 1 else advanced_masks[slot]
    visible = c.flags&mask != 0
    if page == 1 {
        if slot == 7 { visible = visible && c.expansion }
        enabled = visible && (slot == 2 || c.town_hall)
    } else {
        prerequisite := c.castle
        switch slot {
        case 0: prerequisite = c.town_hall && c.lumber_mill
        case 1,2: prerequisite = c.town_hall && c.shipyard
        case 3,4: prerequisite = c.keep || c.castle
        }
        enabled = visible && prerequisite
    }
    return
}

hud_build_context :: proc(world: ^Pud, alive: []bool, construction: []Construction_State, owner: int, expansion: bool) -> Hud_Build_Context {
    c := Hud_Build_Context{flags=world.player_scenario_action_flags[owner],expansion=expansion}
    for unit,index in world.units {
        if int(unit.owner) != owner || !alive[index] || construction[index].active && !construction[index].complete { continue }
        switch unit.kind {
        case 74,75: c.town_hall = true
        case 88,89: c.keep = true; c.town_hall = true
        case 90,91: c.castle = true; c.town_hall = true
        case 76,77: c.lumber_mill = true
        case 72,73: c.shipyard = true
        }
    }
    return c
}

hud_build_slot :: proc(x,y: f32) -> int {
    if x < 20 || y < 478 { return -1 }
    column,row := int((x-20)/96),int((y-478)/56)
    if column >= 3 || row >= 3 || x-(20+f32(column*96)) >= 90 || y-(478+f32(row*56)) >= 52 { return -1 }
    return row*3+column
}

hud_build_menu_draw :: proc(renderer: ^sdl.Renderer, hud: ^Game_Hud, world: ^Pud, assets: ^Unit_Assets, worker: Placed_Unit, page: int, c: Hud_Build_Context, hd,placing: bool, build_choice: int) {
    title := "BASIC BUILDINGS" if page == 1 else "ADVANCED BUILDINGS"
    hud_text_draw(renderer,hud.font,&hud.text[10],title,65,453)
    footer := "Left-click to place; Escape cancels" if placing else "Choose a building; Escape returns"
    mx,my: f32
    _ = sdl.GetMouseState(&mx,&my)
    for slot in 0..<9 {
        visible,enabled := hud_build_state(c,page,slot)
        if !visible || placing && slot != 8 { continue }
        kind,icon,valid := hud_build_item(worker.kind,page,slot)
        label := "Cancel"
        if slot == 8 { icon = 91 }
        else if valid { label = frontend_locale_text(hud.locale,fmt.tprintf("stat_txt_%d",int(kind)+2),"Build") }
        else { continue }
        x,y := f32(20+(slot%3)*96),f32(478+(slot/3)*56)
        hud_fill(renderer,x,y,90,52,22,22,21,232)
        hud_rect(renderer,x,y,90,52,177 if enabled else 76,143 if enabled else 73,91 if enabled else 69,255)
        _ = hud_icon_draw(renderer,hud,icon,worker.owner,world.era,hd,x+16,y+1,58)
        if !enabled { hud_fill(renderer,x+1,y+1,88,50,0,0,0,155) }
        // Names remain available in the footer without overprinting small icons.
        if hud_build_slot(mx,my) == slot {footer=label if enabled else fmt.tprintf("%s (locked)",label)}
    }
    if hud.command_status!="" {footer=hud.command_status}
    hud_text_draw(renderer,hud.font,&hud.text[23],footer,20,668)
    if placing {
        kind,ok := builder_building_kind(worker.kind,build_choice)
        if ok && int(kind) < len(assets.rules) {
            rule := assets.rules[kind]
            hud_text_draw(renderer,hud.font,&hud.text[11],frontend_locale_text(hud.locale,fmt.tprintf("stat_txt_%d",int(kind)+2),"Build"),20,488)
            hud_text_draw(renderer,hud.font,&hud.text[12],fmt.tprintf("%d gold / %d lumber / %d oil",rule.gold_cost,rule.lumber_cost,rule.oil_cost),20,512)
            hud_text_draw(renderer,hud.font,&hud.text[13],"Left-click to place; right-click cancels",20,542)
        }
    }
}
