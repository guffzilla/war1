package warcraft2

import "core:fmt"
import sdl "vendor:sdl3"

Building_Command_Action :: enum { TRAIN, RESEARCH }
Building_Command_Descriptor :: struct { building,slot: u8, icon: u16, item: u8, action: Building_Command_Action, label_id: u16, scenario_mask: u32 }
Building_Command_Card :: struct { commands: [9]Building_Command_Descriptor, present: [9]bool }

hud_building_card :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, construction: []Construction_State, training: []Training_Order, research: []Research_Order, selected: int) -> Building_Command_Card {
    card: Building_Command_Card
    if selected<0 || selected>=len(world.units) || !alive[selected] || construction[selected].active && !construction[selected].complete || training[selected].active || research[selected].active {return card}
    train_items,train_count:=native_training_choices_for_producer(world,alive,construction,selected)
    research_items,research_count:=native_research_choices_for_building(world,assets,alive,construction,selected)
    descriptors:=NATIVE_BUILDING_COMMANDS
    for descriptor in descriptors {
        if descriptor.building!=world.units[selected].kind {continue}
        eligible:=false
        if descriptor.action==.TRAIN {
            if world.player_scenario_action_flags[world.units[selected].owner]&descriptor.scenario_mask==0 {continue}
            for index in 0..<train_count {if train_items[index]==descriptor.item {eligible=true;break}}
        } else {
            for index in 0..<research_count {if research_items[index]==descriptor.item {eligible=true;break}}
        }
        if eligible && !card.present[descriptor.slot] {card.commands[descriptor.slot]=descriptor;card.present[descriptor.slot]=true}
    }
    return card
}

building_command_start :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, construction: []Construction_State, training: []Training_Order, research: []Research_Order, selected,owner,slot: int,food:Native_Food_Count={used=-1}) -> bool {
    if slot<0 || slot>=9 || !hud_commands_owned(world,alive,selected,owner) || training[selected].active || research[selected].active {return false}
    card:=hud_building_card(world,assets,alive,construction,training,research,selected)
    if !card.present[slot] {return false}
    command:=card.commands[slot]
    if command.action==.TRAIN {return start_training_order(world,assets,training,alive,construction,selected,command.item,research,food)}
    return start_research_order(world,assets,research,training,alive,construction,selected,command.item)
}

// Native category completion callbacks 004acb00/004acbc0/004acca0 refund
// all three costs when their completion argument is zero.
building_command_cancel :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, training: []Training_Order, research: []Research_Order, selected,owner: int) -> bool {
    if !hud_commands_owned(world,alive,selected,owner) {return false}
    if training[selected].active {
        item:=training[selected].item
        if int(item)>=len(assets.rules) {return false}
        rule:=assets.rules[item]
        world.player_resources[owner].gold+=rule.gold_cost
        world.player_resources[owner].lumber+=rule.lumber_cost
        world.player_resources[owner].oil+=rule.oil_cost
        training[selected]={}
        return true
    }
    if research[selected].active {
        item:=research[selected].item
        if int(item)>=len(assets.upgrades) {return false}
        rule:=assets.upgrades[item]
        clear_research_pending(world,owner,int(item),rule.completion_mask)
        native_research_refund_cost(&world.player_resources[owner],rule)
        research[selected]={}
        return true
    }
    return false
}

hud_building_card_draw :: proc(renderer: ^sdl.Renderer, hud: ^Game_Hud, world: ^Pud, assets: ^Unit_Assets, alive: []bool, construction: []Construction_State, training: []Training_Order, research: []Research_Order, selected: int, hd: bool) {
    unit:=world.units[selected]
    card:=hud_building_card(world,assets,alive,construction,training,research,selected)
    hud_text_draw(renderer,hud.font,&hud.text[10],"BUILDING COMMANDS",65,453)
    mx,my: f32
    _=sdl.GetMouseState(&mx,&my)
    hover:=hud_build_slot(mx,my)
    footer:="No available production or research"
    costs:=""
    shown:=false
    for slot in 0..<9 {
        if !card.present[slot] {continue}
        shown=true
        command:=card.commands[slot]
        x,y:=f32(20+(slot%3)*96),f32(478+(slot/3)*56)
        affordable:=false
        gold,lumber,oil:=0,0,0
        if command.action==.TRAIN {
            rule:=assets.rules[command.item]
            gold,lumber,oil=rule.gold_cost,rule.lumber_cost,rule.oil_cost
            affordable=native_player_can_afford(world.player_resources[unit.owner],rule) && native_training_food_allowed(command.item,hud.food)
        } else {
            rule:=assets.upgrades[command.item]
            gold,lumber,oil=rule.gold_cost,rule.lumber_cost,rule.oil_cost
            affordable=native_research_can_afford(world.player_resources[unit.owner],rule)
        }
        hud_fill(renderer,x,y,90,52,22,22,21,232)
        hud_rect(renderer,x,y,90,52,177,143,91,255)
        _=hud_icon_draw(renderer,hud,command.icon,unit.owner,world.era,hd,x+16,y+1,58)
        if !affordable {hud_fill(renderer,x+1,y+1,88,50,0,0,0,120)}
        if hover==slot {
            fallback:="Train unit" if command.action==.TRAIN else "Research upgrade"
            footer=frontend_locale_text(hud.locale,fmt.tprintf("stat_txt_%d",command.label_id),fallback)
            costs=fmt.tprintf("%d gold / %d lumber / %d oil",gold,lumber,oil)
        }
    }
    constructing:=construction[selected].active && !construction[selected].complete
    busy:=constructing || training[selected].active || research[selected].active
    if busy {
        if constructing {footer="Under construction"} else {
            footer="Production in progress"
            item:=training[selected].item if training[selected].active else research[selected].item
            action:=Building_Command_Action.TRAIN if training[selected].active else Building_Command_Action.RESEARCH
            descriptors:=NATIVE_BUILDING_COMMANDS
            for descriptor in descriptors {
                if descriptor.building==unit.kind && descriptor.item==item && descriptor.action==action {
                    footer=frontend_locale_text(hud.locale,fmt.tprintf("stat_txt_%d",descriptor.label_id),footer)
                    break
                }
            }
        }
        x,y:=f32(212),f32(590)
        hud_fill(renderer,x,y,90,52,22,22,21,232);hud_rect(renderer,x,y,90,52,177,143,91,255)
        _=hud_icon_draw(renderer,hud,91,unit.owner,world.era,hd,x+16,y+1,58)
        if hover==8 {footer="Cancel construction (75% refund)" if constructing else "Cancel and refund resources"}
    } else if shown && (hover<0 || hover>=9 || !card.present[hover]) {footer="Choose a unit or upgrade"}
    if hud.command_status!="" {footer=hud.command_status}
    hud_text_draw(renderer,hud.font,&hud.text[31],costs,20,650)
    hud_text_draw(renderer,hud.font,&hud.text[23],footer,20,668)
}
