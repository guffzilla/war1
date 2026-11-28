package warcraft2

import "core:fmt"
import "core:os"

Building_Refund_Case :: struct {category,gold,lumber,oil,expected_gold,expected_lumber,expected_oil: int, pending: u32}
Building_Card_Cases :: struct {descriptors: []Building_Command_Descriptor, refunds: []Building_Refund_Case}

verify_building_commands :: proc(data_dir: string) -> bool {
    cases: Building_Card_Cases
    if !read_json("analysis/hud/building-card-cases.json",&cases) {return false}
    defer {delete(cases.descriptors);delete(cases.refunds)}
    descriptors:=NATIVE_BUILDING_COMMANDS
    if len(cases.descriptors)!=len(descriptors) || len(cases.refunds)!=27 {return false}
    for descriptor,index in descriptors {
        if descriptor!=cases.descriptors[index] || descriptor.slot>=9 {return false}
    }
    assets: Unit_Assets
    if !read_json("analysis/units/rules.json",&assets.rules) {return false}
    defer {delete(assets.rules);delete(assets.upgrades)}
    unit_data,unit_err:=os.read_entire_file(fmt.tprintf("%s/Rez/unitdata.dat",data_dir),context.allocator)
    if unit_err!=nil {return false};defer delete(unit_data)
    if len(unit_data)!=5948 || !apply_map_unit_overrides(&assets,unit_data[:5694]) {return false}
    assets.upgrades=make([]Upgrade_Rule,52)
    upgrade_data,err:=os.read_entire_file(fmt.tprintf("%s/Rez/upgrades.dat",data_dir),context.allocator)
    if err!=nil {return false};defer delete(upgrade_data)
    if !apply_map_upgrade_overrides(&assets,upgrade_data) {return false}
    units:=[6]Placed_Unit{{kind=74,owner=0},{kind=80,owner=0},{kind=82,owner=0},{kind=60,owner=0},{kind=74,owner=1},{kind=88,owner=0}}
    world:=Pud{units=units[:]}
    initialize_native_player_defaults(&world)
    world.ai_unit_kind_counts=native_ai_unit_kind_counts_for_world(&world)
    alive:=[6]bool{true,true,true,true,true,true}
    construction: [6]Construction_State
    training: [6]Training_Order
    research: [6]Research_Order
    for test in cases.refunds {
        world.player_resources[0]={gold=1000,lumber=2000,oil=3000}
        if test.category==0 {
            original:=assets.rules[2]
            assets.rules[2].gold_cost,assets.rules[2].lumber_cost,assets.rules[2].oil_cost=test.gold,test.lumber,test.oil
            training[0]={item=2,active=true}
            if !building_command_cancel(&world,&assets,alive[:],training[:],research[:],0,0) {return false}
            assets.rules[2]=original
        } else {
            item:=u8(33) if test.category==1 else u8(0)
            original:=assets.upgrades[item]
            assets.upgrades[item].gold_cost,assets.upgrades[item].lumber_cost,assets.upgrades[item].oil_cost=test.gold,test.lumber,test.oil
            research[0]={item=item,active=true}
            if item>=32 {world.player_upgrade_in_progress[0]=original.completion_mask}
            else {world.player_pending_upgrades[0]=original.completion_mask}
            if !building_command_cancel(&world,&assets,alive[:],training[:],research[:],0,0) {return false}
            assets.upgrades[item]=original
            if world.player_upgrade_in_progress[0]!=test.pending || world.player_pending_upgrades[0]!=0 {return false}
        }
        if world.player_resources[0]!=(Player_Resources{test.expected_gold,test.expected_lumber,test.expected_oil}) || training[0].active || research[0].active {return false}
        before:=world.player_resources[0]
        if building_command_cancel(&world,&assets,alive[:],training[:],research[:],0,0) || world.player_resources[0]!=before {return false}
    }
    world.player_resources[0]={gold=10000,lumber=10000,oil=10000}
    card:=hud_building_card(&world,&assets,alive[:],construction[:],training[:],research[:],0)
    if !card.present[0] || card.commands[0].item!=2 || card.commands[0].icon!=0 {return false}
    if building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],4,0,0) {return false}
    before:=world.player_resources[0]
    if !building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],0,0,0) || training[0].item!=2 || world.player_resources[0].gold!=before.gold-assets.rules[2].gold_cost {return false}
    paid:=world.player_resources[0]
    if building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],0,0,0) || world.player_resources[0]!=paid {return false}
    if !building_command_cancel(&world,&assets,alive[:],training[:],research[:],0,0) || world.player_resources[0]!=before {return false}
    card=hud_building_card(&world,&assets,alive[:],construction[:],training[:],research[:],1)
    if !card.present[0] || card.commands[0].item!=10 || !card.present[1] || card.commands[1].item!=39 || card.commands[2].item!=37 {return false}
    if !building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],1,0,0) {return false}
    paid=world.player_resources[0]
    if start_research_order(&world,&assets,research[:],training[:],alive[:],construction[:],1,39) || world.player_resources[0]!=paid || research[1].active {return false}
    if !building_command_cancel(&world,&assets,alive[:],training[:],research[:],1,0) {return false}
    if !building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],1,0,1) || research[1].item!=39 {return false}
    paid=world.player_resources[0]
    if start_training_order(&world,&assets,training[:],alive[:],construction[:],1,10,research[:]) || building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],1,0,0) || world.player_resources[0]!=paid {return false}
    if !building_command_cancel(&world,&assets,alive[:],training[:],research[:],1,0) || world.player_upgrade_in_progress[0]!=0 {return false}
    card=hud_building_card(&world,&assets,alive[:],construction[:],training[:],research[:],2)
    if !card.present[0] || card.commands[0].item!=0 || card.commands[1].item!=8 || card.commands[2].item!=22 {return false}
    if !building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],2,0,0) {return false}
    research[2].progress=research[2].duration
    hp: [6]int
    motions: [6]Native_Motion
    advance_research_orders(&world,&assets,alive[:],hp[:],motions[:],research[:])
    card=hud_building_card(&world,&assets,alive[:],construction[:],training[:],research[:],2)
    if !card.present[0] || card.commands[0].item!=1 || card.commands[0].icon!=118 {return false}
    world.units[2].kind=76
    world.units[4]={kind=8,owner=0}
    hp[4]=assets.rules[8].max_hp
    card=hud_building_card(&world,&assets,alive[:],construction[:],training[:],research[:],3)
    if !card.present[1] || card.commands[1].item!=8 {return false}
    if !building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],2,0,1) {return false}
    research[2].progress=research[2].duration
    advance_research_orders(&world,&assets,alive[:],hp[:],motions[:],research[:])
    card=hud_building_card(&world,&assets,alive[:],construction[:],training[:],research[:],3)
    if !card.present[1] || card.commands[1].item!=18 || world.units[4].kind!=18 {return false}
    card=hud_building_card(&world,&assets,alive[:],construction[:],training[:],research[:],2)
    if card.present[1] || !card.present[3] || !card.present[4] || !card.present[5] {return false}
    world.player_scenario_action_flags[0]=0
    card=hud_building_card(&world,&assets,alive[:],construction[:],training[:],research[:],0)
    if card.present[0] || start_training_order(&world,&assets,training[:],alive[:],construction[:],0,2,research[:]) {return false}
    world.player_scenario_action_flags[0]=2
    world.units[5].kind=88
    card=hud_building_card(&world,&assets,alive[:],construction[:],training[:],research[:],5)
    if !card.present[0] || card.commands[0].item!=2 {return false}
    world.units[5].kind=90
    if !building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],5,0,0) {return false}
    _=building_command_cancel(&world,&assets,alive[:],training[:],research[:],5,0)
    construction[0]={active=true,complete=false}
    if building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],0,0,0) {return false}
    construction[0]={}
    world.player_resources[0]={}
    if building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],0,0,0) || training[0].active {return false}
    fmt.println("84 native building descriptors and 27 native refunds match; direct training/research, costs, ownership, busy/incomplete gates, scenario masks, Castle worker production, cancellation, and upgrade-icon progression passed.")
    return true
}
