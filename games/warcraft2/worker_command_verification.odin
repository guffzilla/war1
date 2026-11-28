package warcraft2

import "core:encoding/json"
import "core:fmt"

Worker_Root_Case :: struct {
    worker: u8,
    count: int,
    gather,cargo,expansion: bool,
    flags: u32,
    enabled: [8]bool,
    icons: [8]u16,
    arguments: [8]u8,
}
Worker_Repair_Case :: struct { hp,maximum,credit,gold,lumber,expected_hp,expected_credit,expected_gold,expected_lumber: int }
Worker_Command_Cases :: struct {root: []Worker_Root_Case, repairs: []Worker_Repair_Case}

verify_worker_commands :: proc() -> bool {
    cases: Worker_Command_Cases
    if !read_json("analysis/hud/worker-command-cases.json",&cases) {return false}
    defer {delete(cases.root);delete(cases.repairs)}
    if len(cases.root)!=48 || len(cases.repairs)!=108 {return false}
    for test in cases.root {
        for slot in 0..<8 {
            if hud_worker_slot_state(slot,test.count,test.gather,test.cargo,test.flags,test.expansion)!=test.enabled[slot] || hud_worker_icon(test.worker,slot)!=test.icons[slot] {fmt.eprintln("Worker root descriptor mismatch:",test,slot);return false}
            if slot==6 && test.arguments[slot]!=111+(test.worker-2)*2 || slot==7 && test.arguments[slot]!=112+(test.worker-2)*2 {return false}
        }
    }
    for test in cases.repairs {
        hp,credit:=test.hp,test.credit
        bank:=Player_Resources{gold=test.gold,lumber=test.lumber}
        _=worker_repair_pulse(&hp,test.maximum,&credit,&bank)
        if hp!=test.expected_hp || credit!=test.expected_credit || bank.gold!=test.expected_gold || bank.lumber!=test.expected_lumber {fmt.eprintln("Native repair arithmetic mismatch:",test);return false}
    }
    units:=[4]Placed_Unit{{x=1,y=1,kind=2,owner=0},{x=3,y=1,kind=74,owner=0},{x=6,y=1,kind=58,owner=0},{x=9,y=9,kind=58,owner=1}}
    world:=Pud{width=16,height=16,units=units[:]}
    world.player_resources[0]={gold=20,lumber=20}
    rules: [110]Unit_Rule
    for &rule in rules {rule.footprint_w=1;rule.footprint_h=1;rule.max_hp=40}
    rules[2].flags=0x100
    rules[58].flags=0x20
    rules[74].flags=0x1020
    assets:=Unit_Assets{rules=rules[:]}
    alive:=[4]bool{true,true,true,true}
    hp:=[4]int{30,40,32,30}
    construction: [4]Construction_State
    motions: [4]Native_Motion
    orders: [4]Move_Order
    attacks: [4]Attack_Order
    builds: [4]Build_Order
    harvest: [4]Harvest_Order
    defer {for &order in orders {move_order_clear(&order)}}
    for unit,index in units {motions[index]=initialize_unit_motion(&assets,unit)}
    if start_worker_repair(&world,&assets,motions[:],alive[:],hp[:],construction[:],orders[:],attacks[:],builds[:],harvest[:],0,3) {return false}
    if !start_worker_repair(&world,&assets,motions[:],alive[:],hp[:],construction[:],orders[:],attacks[:],builds[:],harvest[:],0,2) || !harvest[0].repair || !orders[0].active {return false}
    move_order_clear(&orders[0]);motions[0].x=5*32+16;motions[0].y=48
    for _ in 0..<3 {advance_worker_manual_orders(&world,&assets,motions[:],alive[:],hp[:],construction[:],orders[:],harvest[:])}
    if hp[2]!=40 || world.player_resources[0].gold!=19 || world.player_resources[0].lumber!=19 || harvest[0].active {return false}
    harvest[0]={cargo_flags=0xa0,active=true,mine=99}
    worker_harvest_cancel(&harvest[0])
    if harvest[0].active || harvest[0].cargo_flags!=0xa0 {return false}
    construction[1]={active=true,complete=false}
    if start_worker_return_cargo(&world,&assets,motions[:],alive[:],construction[:],orders[:],attacks[:],builds[:],harvest[:],0) || harvest[0].cargo_flags!=0xa0 {return false}
    construction[1]={}
    if !start_worker_return_cargo(&world,&assets,motions[:],alive[:],construction[:],orders[:],attacks[:],builds[:],harvest[:],0) || !harvest[0].return_only {return false}
    move_order_clear(&orders[0]);motions[0].x=2*32+16;motions[0].y=48
    for _ in 0..<2 {advance_worker_manual_orders(&world,&assets,motions[:],alive[:],hp[:],construction[:],orders[:],harvest[:])}
    if world.player_resources[0].gold!=119 || harvest[0].cargo_flags&0xe0!=0 || harvest[0].active {return false}
    harvest[0]={cargo_flags=0x60}
    if !start_worker_return_cargo(&world,&assets,motions[:],alive[:],construction[:],orders[:],attacks[:],builds[:],harvest[:],0) {return false}
    advance_worker_manual_orders(&world,&assets,motions[:],alive[:],hp[:],construction[:],orders[:],harvest[:])
    if world.player_resources[0].lumber!=119 || harvest[0].active {return false}
    // New task fields survive saves; omitted fields from older saves default
    // false, retaining the previous harvesting interpretation.
    original:=Harvest_Order{active=true,repair=true,repair_target=2,cargo_flags=0xa0}
    bytes,err:=json.marshal(original)
    if err!=nil {return false};defer delete(bytes)
    restored: Harvest_Order
    if json.unmarshal(bytes,&restored)!=nil || restored!=original {return false}
    legacy_text:=`{"active":true,"cargo_flags":160}`
    legacy: Harvest_Order
    if json.unmarshal(transmute([]u8)legacy_text,&legacy)!=nil || legacy.repair || legacy.return_only || legacy.cargo_flags!=0xa0 {return false}
    fmt.println("48 native worker-card cases and 108 repair updates match; repair arrival/cost/completion, gold/lumber return, cargo preservation, invalid depots, and task save compatibility passed.")
    return true
}
