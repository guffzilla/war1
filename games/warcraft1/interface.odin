package warcraft1

import "core:fmt"
import sdl "vendor:sdl3"
import mix "vendor:sdl3/mixer"

COMMAND_GRID_COLUMNS :: 3
COMMAND_GRID_MAX_ROWS :: 2
COMMAND_GRID_X: f32 = f32(7) * HUD_GRID_SCALE
COMMAND_GRID_Y: f32 = f32(165) * HUD_GRID_SCALE
COMMAND_GRID_CELL_W: f32 = f32(31) * HUD_GRID_SCALE
COMMAND_GRID_CELL_H: f32 = f32(24) * HUD_GRID_SCALE
COMMAND_GRID_STEP_X: f32 = f32(31) * HUD_GRID_SCALE
COMMAND_GRID_STEP_Y: f32 = f32(23) * HUD_GRID_SCALE

Command :: struct {
	label, action, tooltip_key, tooltip_advice_key: string,
	kind, slot, portrait, profile: int,
	hotkey, tooltip_mode: u8,
	native_argument: int,
	native_visibility_callback, native_action_callback: u32,
}

native_clear_build_mode :: proc() {
	build_mode=""
	native_build_kind=-1
}

native_command_build_mode :: proc(kind: int) -> string {
	switch kind {
	case 32, 33: return "farm"
	case 34, 35: return "barracks"
	case 36, 37: return "church"
	case 38, 39: return "tower"
	case 42, 43: return "lumber"
	case 44, 45: return "stable"
	case 46, 47: return "blacksmith"
	case 52: return "road"
	case 53: return "wall"
	}
	return ""
}

// The executable profile's action callback selects behavior. The label key is
// retained only for localized text, and callback pairs disambiguate shared
// callbacks such as submenu entry, research, and cancellation.
native_command_action :: proc(record: Native_Command_Record) -> string {
	switch record.action_callback {
	case 0x004ec860: return "attack"
	case 0x004ec870:
		if record.visibility_callback==0x004f5be0 {return "build_basic"}
		if record.visibility_callback==0x004f5c20 {return "build_advanced"}
	case 0x004ec9e0: return "stop"
	case 0x004eca00: return "harvest"
	case 0x004eca10: return "cancel"
	case 0x004eca30: return "train"
	case 0x004ecaa0: return "move"
	case 0x004ecab0: return native_command_build_mode(int(record.argument))
	case 0x004ecb20: return "townhall"
	case 0x004ecbe0: return "repair"
	case 0x004ecbf0, 0x004ed4d0, 0x004edd50: return "cancel_esc"
	case 0x004ecc20: return "returngoods"
	case 0x004ecc60:
		switch record.argument {
		case 17: return "heal"
		case 18: return "vision"
		case 19: return "invisible"
		case 20: return "raise"
		case 21: return "shield"
		case 22, 23: return "elemental"
		case 24, 25: return "summon"
		case 26, 27: return "rain"
		}
	case 0x004eccd0:
		switch record.visibility_callback {
		case 0x004f5db0: return "cancel"
		case 0x004f5d80: return "cancelqueue"
		case 0x004f5d60: return "cancelresearch"
		}
	case 0x004ecce0:
		switch native_command_upgrade_slot(record.visibility_callback) {
		case 0: return "ranged"
		case 1: return "weapon"
		case 2: return "mounted"
		case 9: return "armor"
		}
		switch record.visibility_callback {
		case 0x004f5a30, 0x004f5a50, 0x004f5a70, 0x004f5a90, 0x004f5ab0, 0x004f5ad0: return "researchspell"
		}
	}
	return ""
}

native_command_kind :: proc(record: Native_Command_Record) -> int {
	switch record.action_callback {
	case 0x004ec870, 0x004ecab0, 0x004ecb20:
		return int(record.argument)
	case 0x004eca30:
		return int(record.argument)
	case 0x004ecce0:
		switch record.visibility_callback {
		case 0x004f5a30: return 0
		case 0x004f5a50: return 1
		case 0x004f5a70: return 2
		case 0x004f5a90: return 3
		case 0x004f5ab0: return 4
		case 0x004f5ad0: return 5
		}
	}
	return -1
}

native_command_from_record :: proc(profile: int,record: Native_Command_Record) -> Command {
	action:=native_command_action(record)
	tip:=fmt.aprintf("tooltip_%s",record.label_key,allocator=context.temp_allocator)
	advice:=fmt.aprintf("tooltip_advice_%s",record.label_key,allocator=context.temp_allocator)
	label:=custom_ui_label(tip,record.label_key)
	return Command{label,action,tip,advice,native_command_kind(record),int(record.slot),int(record.portrait),profile,record.hotkey,record.tooltip_mode,int(record.argument),record.visibility_callback,record.action_callback}
}

native_command_tooltip_cost :: proc(command: Command) -> string {
	gold,wood:=0,0
	if command.tooltip_mode==1 {
		gold,wood=original_cost(command.native_argument)
	} else if command.tooltip_mode==2 {
		if command.action=="researchspell" && command.kind>=0 && command.kind<len(SPELL_RESEARCH_COSTS) {
			gold=SPELL_RESEARCH_COSTS[command.kind]
		} else if command.action=="weapon" || command.action=="armor" || command.action=="ranged" || command.action=="mounted" {
			slot:=1
			if command.action=="ranged" {slot=0} else if command.action=="mounted" {slot=2} else if command.action=="armor" {slot=9}
			team:=local_player_team
			_,_,_,building_index:=native_command_actor()
			if building_index>=0 {team=buildings[building_index].team}
			if int(team)<native_owner_count() {gold=750;if current_scenario.upgrades[slot][team]>0 {gold=1500}}
		}
	}
	if gold<=0 && wood<=0 {return ""}
	if gold>0 && wood>0 {return fmt.aprintf("Cost: %d gold, %d lumber",gold,wood)}
	if gold>0 {return fmt.aprintf("Cost: %d gold",gold)}
	return fmt.aprintf("Cost: %d lumber",wood)
}

native_spell_command_requires_target :: proc(argument: int) -> bool {
	if argument<17 || argument>27 {return false}
	flags:=NATIVE_SPELL_COMMAND_TARGET_FLAGS
	return (flags[argument-17]&1)!=0
}

native_command_upgrade_slot :: proc(callback: u32) -> int {
	switch callback {
	case 0x004f5910,0x004f5940,0x004f5970: return 1
	case 0x004f5820,0x004f5850,0x004f5880: return 0
	case 0x004f58b0,0x004f58e0: return 2
	case 0x004f59a0,0x004f59d0,0x004f5a00: return 9
	}
	return -1
}

native_command_upgrade_variant :: proc(callback: u32) -> int {
	switch callback {
	case 0x004f5910,0x004f5820,0x004f58b0,0x004f59a0: return 0
	case 0x004f5940,0x004f5850,0x004f58e0,0x004f59d0: return 1
	case 0x004f5970,0x004f5880,0x004f5a00: return 2
	}
	return -1
}

native_command_has_worker :: proc() -> bool {
	for index in native_selected_unit_order() {u:=units[index];if friendly(u.team) && native_unit_alive(u) && is_worker(u) {return true}}
	return false
}

// FUN_004f54c0 exposes worker actions only while a selected native entity can
// accept an order (native status bit 0x08 is clear).
native_command_has_orderable_unit :: proc() -> bool {
	for index in native_selected_unit_order() {u:=units[index];if friendly(u.team) && unit_accepts_orders(u) {return true}}
	return false
}

native_command_has_cargo :: proc() -> bool {
	for index in native_selected_unit_order() {u:=units[index];if friendly(u.team) && native_unit_alive(u) && is_worker(u) && (u.carried_gold>0 || u.carried_wood>0) {return true}}
	return false
}

native_command_actor :: proc() -> (profile,race,unit_index,building_index: int) {
	profile,race,unit_index,building_index=-1,0,-1,-1
	for entity in native_selected_entity_order() {
		switch entity.kind {
		case .Unit:
			if entity.index<0 || entity.index>=len(units) {continue}
			u:=units[entity.index]
			if !friendly(u.team) || !native_unit_alive(u) {continue}
			profile=int(u.native_command_profile);if profile==0 && u.kind!=0 {profile=u.kind};if profile<0 || profile>60 {profile=u.kind}
			return profile,team_race(u.team),entity.index,-1
		case .Building:
			if entity.index<0 || entity.index>=len(buildings) {continue}
			b:=buildings[entity.index]
			if !friendly(b.team) || b.health<=0 {continue}
			return b.kind,team_race(b.team),-1,entity.index
		case .Mine, .None:
			continue
		}
	}
	return
}

native_command_feature :: proc(command: Command) -> int {
	// Native training visibility and FUN_004eca30 use the paired faction
	// feature bit: footman/grunt share 0, peasant/peon share 1, etc.
	if command.action=="train" {return command.kind/2}
	if command.action=="road" {return 21};if command.action=="wall" {return 22}
	kind:=command.kind
	if kind<32 || kind>49 {kind=building_kind_for_mode(command.action)}
	if kind>=32 && kind<=47 {return 7+(kind-32)/2}
	return -1
}

native_command_completed_kind_pair :: proc(team: u8,kind: int) -> bool {
	for building in buildings {
		// FUN_004de9c0 maps each faction pair (42/43, 44/45, 46/47) to one
		// per-owner prerequisite counter. The HUD gates read those counters,
		// so either paired structure kind satisfies the gate for that owner.
		if building.team==team && (building.kind==kind || building.kind==kind+1) && building.health>0 && !building.constructing {return true}
	}
	return false
}

native_command_has_depot :: proc(team: u8) -> bool {
	// The native command callbacks test DAT_00735b74 directly. It is the
	// currently registered receiving-building pointer, not a scan for any
	// surviving depot. Native removal clears this pointer without selecting a
	// replacement when another depot remains.
	return int(team)<native_owner_count() && native_depot_ids[team]!=0
}

// Native pointer table 00706d80 maps kinds 42/43 to DAT_00735ba0,
// kinds 44/45 to DAT_00735bb8, and kinds 46/47 to DAT_00735bac.
// FUN_004de9c0 increments these per-owner counters only for completed
// structures (status bit 0x80); FUN_004deb10 decrements the same counters.
native_command_building_prerequisites :: proc(team: u8,kind: int) -> bool {
	if int(team)>=native_owner_count() {return false}
	if kind==36 || kind==37 || kind==44 || kind==45 || kind==46 || kind==47 {
		return native_command_completed_kind_pair(team,42)
	}
	if kind==38 || kind==39 {return native_command_completed_kind_pair(team,46)}
	return true
}

// Native training callbacks 004f55c0/004f55f0/004f5620 require the
// Lumber Mill, Blacksmith, and Stable counters reflected here.
native_command_training_prerequisites :: proc(team: u8,kind: int) -> bool {
	if int(team)>=native_owner_count() || kind<0 || kind>=14 {return false}
	switch kind/2 {
	case 2: return native_command_completed_kind_pair(team,42) && native_command_completed_kind_pair(team,46)
	case 3: return native_command_completed_kind_pair(team,44) && native_command_completed_kind_pair(team,46)
	case 4: return native_command_completed_kind_pair(team,42)
	}
	return true
}

native_command_building_kind_available :: proc(kind: int,team: u8) -> bool {
	if kind<32 || kind>49 || int(team)>=native_owner_count() {return false}
	feature:=7+(kind-32)/2
	if !feature_allowed(feature) {return false}
	if !native_command_building_prerequisites(team,kind) {return false}
	if (kind==40 || kind==41) && native_command_has_depot(team) {return false}
	return true
}

native_command_build_available :: proc(command: Command) -> bool {
	feature:=native_command_feature(command)
	if feature<0 || !feature_allowed(feature) {return false}
	if command.action=="road" || command.action=="wall" {return true}
	kind:=command.kind
	if kind<32 || kind>49 {kind=building_kind_for_mode(command.action)}
	team:=local_player_team
	_,_,unit_index,_:=native_command_actor()
	if unit_index>=0 {team=units[unit_index].team}
	return native_command_building_kind_available(kind,team)
}

native_command_is_visible :: proc(command: Command,record: Native_Command_Record,profile,unit_index,building_index: int,group: bool) -> bool {
	if command.action=="" {return false}
	if building_index>=0 {
		building:=buildings[building_index]
		// FUN_004f6070 only permits construction cancel while status +0x10
		// lacks 0x80. FUN_0050acc0 sets that bit when a structure completes.
		if building.constructing {return record.visibility_callback==0x0045e470}
		// FUN_004dc810/004dc8c0/004dc960 set entity +0x0e bit 0x10 for
		// active training/research. FUN_004f6070 then exposes only its
		// matching cancellation callback until FUN_004dfd10 clears the bit.
		// Wall job 0x35 is the third native cancellation mode (callback 4f5db0).
		if building.wall_construction.active {return record.visibility_callback==0x004f5db0}
		if len(building.queue)>0 {return record.visibility_callback==0x004f5d80}
		if building.research!="" {return record.visibility_callback==0x004f5d60}
	}
	upgrade_slot:=native_command_upgrade_slot(record.visibility_callback)
	if upgrade_slot>=0 {
		variant:=native_command_upgrade_variant(record.visibility_callback)
		team:=local_player_team
		if unit_index>=0 {team=units[unit_index].team} else if building_index>=0 {team=buildings[building_index].team}
		if int(team)>=native_owner_count() || variant<0 || int(current_scenario.upgrades[upgrade_slot][team])!=variant || native_research_slot_pending(u8(team),upgrade_slot) {return false}
	}
	if command.action=="move" || command.action=="stop" {
		if record.visibility_callback==0x004f54c0 {return native_command_has_orderable_unit()}
		return unit_index>=0 || group
	}
	if command.action=="attack" {
		if unit_index<0 && !group {return false}
		if group && record.visibility_callback==0x004f5bb0 && native_command_has_worker() {return false}
	}
	if command.action=="repair" {return unit_index>=0 && native_command_has_worker() && native_command_has_orderable_unit()}
	if command.action=="harvest" {return unit_index>=0 && native_command_has_worker() && native_command_has_orderable_unit() && !native_command_has_cargo()}
	if command.action=="returngoods" {
		if unit_index<0 || !native_command_has_cargo() || !native_command_has_orderable_unit() {return false}
		return native_receiving_building(units[unit_index].team)>=0
	}
	if command.action=="build_basic" {
		return unit_index>=0 && native_command_has_worker() && native_command_has_orderable_unit() && (feature_allowed(7)||feature_allowed(8)||feature_allowed(12))
	}
	if command.action=="build_advanced" {
		if unit_index<0 || !native_command_has_worker() || !native_command_has_orderable_unit() {return false}
		team:=units[unit_index].team
		race:=team_race(team)
		return native_command_building_kind_available(46+race,team) || native_command_building_kind_available(36+race,team) || native_command_building_kind_available(44+race,team) || native_command_building_kind_available(38+race,team) || native_command_building_kind_available(40+race,team)
	}
	if command.action=="cancel_esc" {return profile>=53 && profile<=58}
	if command.action=="cancel" {
		if building_index<0 {return false}
		building:=buildings[building_index]
		return building.constructing && record.visibility_callback==0x0045e470 || building.wall_construction.active && record.visibility_callback==0x004f5db0
	}
	if command.action=="cancelqueue" {return building_index>=0 && len(buildings[building_index].queue)>0}
	if command.action=="cancelresearch" {return building_index>=0 && buildings[building_index].research!=""}
	if command.action=="train" {
		if building_index<0 || !feature_allowed(command.kind/2) {return false}
		if !native_command_training_prerequisites(buildings[building_index].team,command.kind) {return false}
		return true
	}
	if command.action=="researchspell" {
		if building_index<0 || command.kind<0 || command.kind>=6 || spell_researched[command.kind] {return false}
		if native_research_slot_pending(buildings[building_index].team,3+command.kind) {return false}
		feature:=18+command.kind;if command.kind>=3 {feature=12+command.kind}
		return feature_allowed(feature)
	}
	if command.action=="weapon" || command.action=="armor" || command.action=="ranged" || command.action=="mounted" {
		if building_index<0 {return false}
		team:=buildings[building_index].team
		slot:=native_command_upgrade_slot(record.visibility_callback);variant:=native_command_upgrade_variant(record.visibility_callback)
		if slot<0 || variant<0 || int(team)>=native_owner_count() {return false}
		return int(current_scenario.upgrades[slot][team])==variant && variant<2
	}
	if command.action=="farm" || command.action=="barracks" || command.action=="church" || command.action=="tower" || command.action=="townhall" || command.action=="lumber" || command.action=="stable" || command.action=="blacksmith" || command.action=="road" || command.action=="wall" {
		if command.action=="road" || command.action=="wall" {return native_command_build_available(command)}
		return unit_index>=0 && native_command_has_worker() && native_command_has_orderable_unit() && native_command_build_available(command)
	}
	spell_index:=spell_research_index(command.action)
	if spell_index>=0 {return unit_index>=0 && spell_researched[spell_index]}
	if command.action=="summon" {return unit_index>=0 && spell_available("summon")}
	if command.action=="rain" {return unit_index>=0 && spell_available("rain")}
	if command.action=="elemental" {return unit_index>=0 && spell_available("elemental")}
	return false
}

selection_commands :: proc() -> [dynamic]Command {
	commands:=make([dynamic]Command,0,8,context.temp_allocator)
	profile,race,unit_index,building_index:=native_command_actor()
	if profile<0 || profile>=len(NATIVE_COMMAND_PROFILES) {return commands}
	group:=selected_entity_count()>1
	// A group containing only workers can use the worker command card; the
	// command handlers already dispatch the resulting order to the selection.
	if group {
		only_workers:=true
		for entity in native_selected_entity_order() {
			if entity.kind!=.Unit || entity.index<0 || entity.index>=len(units) || !friendly(units[entity.index].team) || !is_worker(units[entity.index]) {only_workers=false;break}
		}
		if only_workers {group=false}
	}
	if group {profile=59+race}
	set:=NATIVE_COMMAND_PROFILES[profile]
	slots:[6]bool
	for i in 0..<int(set.count) {
		record:=NATIVE_COMMAND_RECORDS[set.records[i]]
		command:=native_command_from_record(profile,record)
		if group && command.action!="move" && command.action!="stop" && command.action!="attack" {continue}
		if command.slot<0 || command.slot>=len(slots) || slots[command.slot] {continue}
		if !native_command_is_visible(command,record,profile,unit_index,building_index,group) {continue}
		slots[command.slot]=true
		append(&commands,command)
	}
	return commands
}

native_set_selected_command_profile :: proc(profile: int) {
	if profile<0 || profile>60 {return}
	for index in native_selected_unit_order() {
		u:=&units[index]
		if friendly(u.team) && native_unit_alive(u) && is_worker(u^) {u.native_command_profile=u8(profile)}
	}
}

native_restore_selected_command_profile :: proc() {
	for index in native_selected_unit_order() {
		u:=&units[index]
		if friendly(u.team) && native_unit_alive(u) && is_worker(u^) && u.kind>=0 && u.kind<=60 {u.native_command_profile=u8(u.kind)}
	}
}

native_hotkey_matches :: proc(code: u8,key: sdl.Scancode) -> bool {
	switch code {
	case 0x01: return key==.ESCAPE
	case 0x11: return key==.W
	case 0x12: return key==.E
	case 0x13: return key==.R
	case 0x14: return key==.T
	case 0x16: return key==.U
	case 0x17: return key==.I
	case 0x18: return key==.O
	case 0x19: return key==.P
	case 0x1e: return key==.A
	case 0x1f: return key==.S
	case 0x20: return key==.D
	case 0x21: return key==.F
	case 0x22: return key==.G
	case 0x23: return key==.H
	case 0x25: return key==.K
	case 0x26: return key==.L
	case 0x30: return key==.B
	case 0x31: return key==.N
	case 0x32: return key==.M
	case 0x33: return key==.COMMA
	case 0x35: return key==.SLASH
	}
	return false
}

perform_command :: proc(command: Command) {
	if network_active {
		if command.action=="researchspell" {
			if command.kind>=0 && command.kind<6 {net_submit_selected_building_command(.Research,u32(command.kind+4))}
			return
		}
		for action,i in NET_RESEARCH_ACTIONS {
			if i<4 && command.action==action {net_submit_selected_building_command(.Research,u32(i));return}
		}
		if command.action=="cancelresearch" {net_submit_selected_building_command(.Cancel_Research);return}
		if command.action=="cancelqueue" {net_submit_selected_building_command(.Cancel_Training);return}
		if command.action=="cancel" {
			if command.native_visibility_callback==0x004f5db0 {net_submit_selected_building_command(.Cancel_Wall)
			} else {net_submit_selected_building_command(.Cancel_Construction)}
			return
		}
		supported:=command.action=="attack" || command.action=="move" || command.action=="harvest" || command.action=="repair" || command.action=="returngoods" || command.action=="stop" || command.action=="train" || building_kind_for_mode(command.action)>=0 || command.action=="road" || command.action=="wall" || command.action=="build_basic" || command.action=="build_advanced" || command.action=="cancel_esc"
		if !supported {message("This command is not synchronized in multiplayer yet");return}
	}
 if command.action=="build_basic" || command.action=="build_advanced" {native_set_selected_command_profile(command.kind);return}
 if command.action=="cancel_esc" {
		if command.profile>=53 && command.profile<=56 {native_restore_selected_command_profile()}
		if command.profile==57 || command.profile==58 {
			// The placement-mode cancel callbacks FUN_004ed4d0/FUN_004edd50
			// queue packets 5/8 and raise FUN_004f6d80's local command gate.
			if !native_local_command_begin() {return}
			native_clear_build_mode();native_restore_selected_command_profile()
		}
		return
	}
 attack_command=false
	if command.action=="attack" {attack_command=true;move_command=false;worker_mode="";spell_mode="";native_clear_build_mode();message("Right click an enemy to attack");return}
	if command.action=="move" {move_command=true;worker_mode="";spell_mode="";native_clear_build_mode();message("Right click a destination to move");return}
	if command.action=="harvest" || command.action=="repair" {worker_mode=command.action;move_command=false;spell_mode="";native_clear_build_mode();message("Right click a resource or building");return}
	if command.action=="returngoods" {
		if network_active {net_submit_return_goods();message("Returning carried resources");return}
		has_cargo_worker:=false
		for index in native_selected_unit_order() {u:=units[index];if friendly(u.team) && is_worker(u) && unit_accepts_orders(u) && (u.carried_gold>0 || u.carried_wood>0) {has_cargo_worker=true;break}}
		if has_cargo_worker && !native_local_command_begin() {return}
		worker_mode=""
		for index in native_selected_unit_order() {u:=&units[index];if friendly(u.team) && is_worker(u^) && unit_accepts_orders(u^) {native_queue_worker_return(u)}}
		message("Returning carried resources");return
	}
	move_command=false
	if command.action=="researchspell" {queue_spell_research(command.kind);return}
	if command.action == "train" {if network_active {net_submit_selected_train(command.kind)} else {queue_training(command.kind)};return}
	if command.action == "stop" {
		move_command=false;worker_mode=""
		if network_active {net_submit_selected_stop()
		} else {
			has_orderable:=false
			for index in native_selected_unit_order() {u:=units[index];if u.wall_construction.counter.active || unit_accepts_orders(u) {has_orderable=true;break}}
			if has_orderable && !native_local_command_begin() {return}
			for index in native_selected_unit_order() {u:=&units[index];if u.wall_construction.counter.active {u.wall_construction.cancel_requested=true} else if unit_accepts_orders(u^) {stop_unit(u)}}
		}
		return
	}
	if command.action == "heal" || command.action=="rain" || command.action == "vision" || command.action=="raise" || command.action=="invisible" || command.action=="shield" || command.action=="summon" || command.action=="elemental" {
		move_command=false;worker_mode="";native_clear_build_mode()
		if native_spell_command_requires_target(command.native_argument) {
			for index in native_selected_unit_order() {
				u:=units[index]
				if !friendly(u.team) || !native_unit_alive(u) || !native_ai_spell_order_valid(int(u.kind),u8(command.native_argument)) {continue}
				if int(u.mana)<native_spell_command_cost(u8(command.native_argument)) {message("Not enough mana");return}
				if !native_local_command_begin() {return}
				spell_mode=command.action;message("Right click a target or location to cast the selected spell");return
			}
			message("Select the appropriate spellcaster");return
		}
		for index in native_selected_unit_order() {
			u:=units[index]
			if friendly(u.team) && native_unit_alive(u) && native_ai_spell_order_valid(int(u.kind),u8(command.native_argument)) {
					spell_mode=command.action
					if network_active {
					orders,cast_accepted:=net_selected_spell_orders(u.x,u.y,u8(command.native_argument),u.entity_id)
						sent:=net_submit_local_batch(orders[:])
						delete(orders)
						spell_mode=""
					if sent && cast_accepted {native_order_acknowledgment()}
						return
					}
					cast_ok:=cast_spell(index,u.x,u.y);spell_mode=""
				if cast_ok {native_order_acknowledgment()}
				return
			}
		}
		message("Select the appropriate spellcaster");return
	}
	if command.action=="weapon" || command.action=="armor" || command.action=="ranged" || command.action=="mounted" {
		queue_research(command.action);return
	}
	if command.action=="cancelresearch" {
		for entity in native_selected_entity_order() {
			if entity.kind!=.Building {continue}
			b:=&buildings[entity.index]
			if b.research!="" {
				// Native FUN_004edce0 queues packet 0x0d, which clears the
				// command gate and arms the selected entity's cancel bit in 004dc7f0.
				if !native_local_command_begin() {return}
				native_cancel_research(b);return
			}
		}
		return
	}
	if command.action=="cancel" || command.action=="cancelqueue" {
		if network_active && command.native_visibility_callback==0x004f5db0 {
			net_submit_selected_building_command(.Cancel_Wall);return
		}
		for entity in native_selected_entity_order() {
			if entity.kind!=.Building {continue}
			b:=&buildings[entity.index]
			if command.native_visibility_callback==0x004f5db0 && b.wall_construction.active {
				if !native_local_command_begin() {return}
				b.wall_construction.cancel_requested=true;return
			}
			if command.action=="cancelqueue" && len(b.queue)>0 {
				// The native cancel-production packet marks only the selected
				// producer; its production callback performs the refund later.
				if !native_local_command_begin() {return}
				native_cancel_training(b);return
			}
			if command.action=="cancel" && b.constructing {
				for &worker in units {if worker.construction_target==entity.index {stop_unit(&worker)}}
				g,w,_,_:=building_cost(b.kind);player_gold+=g*3/4;player_wood+=w*3/4;b.health=0;world_revision+=1;begin_native_building_death(entity.index);return
			}
		}
		return
	}
	if command.action=="townhall" {
		team:=local_player_team
		for index in native_selected_unit_order() {if friendly(units[index].team) && is_worker(units[index]) {team=units[index].team;break}}
		if int(team)>=native_owner_count() {message("Select a worker to rebuild the Town Hall");return}
		anchor:=native_depot_anchors[team]
		build_mode="townhall";native_build_kind=command.kind
		if network_active {
			orders:=net_selected_build_order(f32(anchor.x),f32(anchor.y))
			sent:=net_submit_local_batch(orders[:])
			delete(orders)
			if sent {native_clear_build_mode();native_restore_selected_command_profile()}
		} else {
			place_structure(f32(anchor.x),f32(anchor.y))
			if build_mode!="" {native_clear_build_mode();native_restore_selected_command_profile()}
		}
		return
	}
	mode_kind:=building_kind_for_mode(command.action)
	if mode_kind>=32 && mode_kind<=49 {
		gold,wood,_,_:=building_cost(mode_kind)
		if player_gold<gold || player_wood<wood {message("Not enough gold or lumber");return}
	} else if command.action=="road" || command.action=="wall" {
		cost:=50;if command.action=="wall" {cost=100}
		if player_gold<cost {message("Not enough gold");return}
	}
	if !native_local_command_begin() {return}
	move_command=false;worker_mode="";spell_mode="";build_mode=command.action
	native_build_kind=command.kind if command.kind>=32 && command.kind<=49 else -1
	if command.action=="road" || command.action=="wall" || building_kind_for_mode(command.action)>=0 {
		_,race,_,_:=native_command_actor()
		native_set_selected_command_profile(57+race)
	}
	message("Click explored ground to place the selected structure")
}

draw_commands :: proc(r: ^sdl.Renderer) {
 commands:=selection_commands()
 for command in commands {
  x:=COMMAND_GRID_X+f32(command.slot%COMMAND_GRID_COLUMNS)*COMMAND_GRID_STEP_X
  y:=COMMAND_GRID_Y+f32(command.slot/COMMAND_GRID_COLUMNS)*COMMAND_GRID_STEP_Y
  draw_atlas_sprite(r,graphics_widgets(),"action",x,y,COMMAND_GRID_CELL_W,COMMAND_GRID_CELL_H)
  icon:=command.portrait
  if icon>=0 {
   inset:=2*HUD_GRID_SCALE
   graphics_draw_team_sprite(r,graphics_portraits(),graphics_portrait_key(icon),local_player_team,{x+inset,y+2.5*HUD_GRID_SCALE,27*HUD_GRID_SCALE,19*HUD_GRID_SCALE})
  }
  if ui_mouse_x>=x && ui_mouse_x<x+COMMAND_GRID_CELL_W && ui_mouse_y>=y && ui_mouse_y<y+COMMAND_GRID_CELL_H {
	  tip_x,tip_y:=f32(HUD_W+20),f32(WINDOW_H-135)
	  set_color(r,255,229,174);text_at(r,tip_x,tip_y,fmt.tprintf("%s [%s]",command.label,command_hotkey_hint(command)))
	  advice:=custom_ui_label(command.tooltip_advice_key,"")
	  if advice!="" {set_color(r,221,211,190);_=draw_wrapped_font(r,ui_text,tip_x,tip_y+20,112,15,advice)}
	  if cost:=native_command_tooltip_cost(command);cost!="" {set_color(r,244,225,180);text_at(r,tip_x,WINDOW_H-79,cost)}
  }
 }
}

draw_game_hud :: proc(r: ^sdl.Renderer) {
 draw_selection_panel(r)
 draw_minimap(r)
 draw_commands(r)
 draw_session_overlay(r)
}

handle_hud_click :: proc(x,y: f32) {
 if options_contains(graphics_toggle_rect(),x,y) {play_sound(sfx_button);set_graphics_classic(!graphics_classic);return}
 if options_contains(hud_minimap_rect(),x,y) {set_camera_from_minimap(x,y);return}
 if options_contains(hud_menu_rect(),x,y) {play_sound(sfx_button);paused=!paused;pause_menu_page=.Main;return}
 if x<COMMAND_GRID_X || y<COMMAND_GRID_Y {return}
	column:=int((x-COMMAND_GRID_X)/COMMAND_GRID_STEP_X)
	row:=int((y-COMMAND_GRID_Y)/COMMAND_GRID_STEP_Y)
	if column<0 || column>=COMMAND_GRID_COLUMNS || row<0 || row>=COMMAND_GRID_MAX_ROWS {return}
	cell_x:=COMMAND_GRID_X+f32(column)*COMMAND_GRID_STEP_X
	cell_y:=COMMAND_GRID_Y+f32(row)*COMMAND_GRID_STEP_Y
	if x>=cell_x+COMMAND_GRID_CELL_W || y>=cell_y+COMMAND_GRID_CELL_H {return}
	slot:=row*COMMAND_GRID_COLUMNS+column
 commands:=selection_commands()
	for command in commands {if command.slot==slot {perform_command(command);return}}
}

set_camera_from_minimap :: proc(x,y: f32) {
	box:=hud_minimap_rect()
 camera_x=(clamp(x,box.x,box.x+box.w)-box.x)/box.w*f32(MAP_W*TILE)-f32(WORLD_W)/2
	camera_y=(clamp(y,box.y,box.y+box.h)-box.y)/box.h*f32(MAP_H*TILE)-(WINDOW_H-HUD_H)/2
	camera_x=clamp(camera_x,0,f32(MAP_W*TILE-WORLD_W))
	camera_y=clamp(camera_y,0,f32(MAP_H*TILE-(WINDOW_H-HUD_H)))
}

finish_selection :: proc(mouse_x,mouse_y: f32) {
	selection_dragging=false
	mx,my:=clamp(mouse_x,0,f32(WORLD_W-1)),clamp(mouse_y,0,f32(WINDOW_H-HUD_H-1))
	if !selection_additive {native_clear_entity_selection()}
	if mx==selection_start_x && my==selection_start_y {
		wx,wy:=(mx+camera_x)/TILE,(my+camera_y)/TILE
		target:=native_click_hit_test(wx,wy)
		if target.kind==.Unit {
			u:=&units[target.index]
			keys:=sdl.GetKeyboardState(nil)
			control_group:=keys[int(sdl.Scancode.LCTRL)] || keys[int(sdl.Scancode.RCTRL)]
			now:=sdl.GetTicks()
			double_click:=last_selection_click_entity_id==u.entity_id && now-last_selection_click_tick<=499
			if control_group || double_click {
				last_selection_click_entity_id=0
				group:=native_double_click_select_units(target.index,selection_additive)
				if group.count>0 {
					for i in 0..<group.count {native_selection_mark(group.entities[i])}
					native_selection_assign_order(group.entities[:group.count])
				} else if !selection_additive {
					// If native group selection has no eligible candidates, retain
					// the ordinary click's inspection and selection behavior.
					select_unit_from_click(target.index)
				}
			} else {
				last_selection_click_entity_id=u.entity_id
				last_selection_click_tick=now
				select_unit_from_click(target.index)
			}
		} else if target.kind==.Building {
			last_selection_click_entity_id=0
			if selection_additive {native_clear_entity_selection()}
			b:=&buildings[target.index]
			b.selected=true
			native_selection_assign_order([]Native_Selection_Ref{{.Building,target.index}})
		} else if target.kind==.Mine {
			last_selection_click_entity_id=0
			// Kind 50 cannot extend a unit group, so both plain and Shift-click
			// leave only the mine selected.
			native_clear_entity_selection()
			mines[target.index].selected=true
			native_selection_assign_order([]Native_Selection_Ref{{.Mine,target.index}})
		} else {
			last_selection_click_entity_id=0
		}
	} else {
			last_selection_click_entity_id=0
		left,right:=min(selection_start_x,mx),max(selection_start_x,mx)
		top,bottom:=min(selection_start_y,my),max(selection_start_y,my)
		scale:=16.0/f32(TILE)
		selection:=native_box_select_units(
			int((left+camera_x)*scale),int((top+camera_y)*scale),
			int((right+camera_x)*scale),int((bottom+camera_y)*scale),
			int((selection_start_x+camera_x)*scale),int((selection_start_y+camera_y)*scale),selection_additive,
		)
		for i in 0..<selection.count {native_selection_mark(selection.entities[i])}
		if selection.count>0 || !selection_additive {native_selection_assign_order(selection.entities[:selection.count])}
	}
}

select_unit_from_click :: proc(target_index: int) {
	if target_index<0 || target_index>=len(units) {return}
	u:=&units[target_index]
	old_order:=native_selected_entity_order()
	if selection_additive && !native_selection_can_extend(u^) {
		native_clear_entity_selection()
		u.selected=true
		native_selection_assign_order([]Native_Selection_Ref{{.Unit,target_index}})
	} else if selection_additive && u.selected {
		if native_worker_target_mode_latched && (u.kind==2 || u.kind==3) {native_collision_leave_worker_target_mode(u)}
		u.selected=false
		kept:=make([dynamic]Native_Selection_Ref,0,12,context.temp_allocator)
		for entity in old_order {
			if entity.kind==.Unit && entity.index==target_index {continue}
			if native_selection_is_marked(entity) {append(&kept,entity)}
		}
		native_selection_assign_order(kept[:])
	} else if !u.selected && (!selection_additive || selected_entity_count()<12) {
		u.selected=true
		if selection_additive {
			combined:=make([dynamic]Native_Selection_Ref,0,12,context.temp_allocator)
			for entity in old_order {if native_selection_is_marked(entity) {append(&combined,entity)}}
			append(&combined,Native_Selection_Ref{.Unit,target_index})
			native_selection_assign_order(combined[:])
		} else {native_selection_assign_order([]Native_Selection_Ref{{.Unit,target_index}})}
	}
}

native_clear_entity_selection :: proc() {
	for &u in units {
		if u.selected && native_worker_target_mode_latched && (u.kind==2 || u.kind==3) {native_collision_leave_worker_target_mode(&u)}
		u.selected=false;u.native_selection_order=0
	}
	for &b in buildings {b.selected=false;b.native_selection_order=0}
	for &mine in mines {mine.selected=false;mine.native_selection_order=0}
}

native_selection_mark :: proc(entity: Native_Selection_Ref) {
	switch entity.kind {
	case .Unit: if entity.index>=0 && entity.index<len(units) {units[entity.index].selected=true}
	case .Building: if entity.index>=0 && entity.index<len(buildings) {buildings[entity.index].selected=true}
	case .Mine: if entity.index>=0 && entity.index<len(mines) {mines[entity.index].selected=true}
	case .None:
	}
}

native_selection_is_marked :: proc(entity: Native_Selection_Ref) -> bool {
	switch entity.kind {
	case .Unit: return entity.index>=0 && entity.index<len(units) && units[entity.index].selected
	case .Building: return entity.index>=0 && entity.index<len(buildings) && buildings[entity.index].selected
	case .Mine: return entity.index>=0 && entity.index<len(mines) && mines[entity.index].selected
	case .None: return false
	}
	return false
}

// FUN_0050b050 bases Shift-click preservation on the clicked record's owner
// and group-selectable kind, plus whether any record is already selected. It
// does not validate the existing group's owners or kinds before retaining it.
native_selection_can_extend :: proc(target: Unit) -> bool {
	if !friendly(target.team) || !native_unit_alive(target) || unit_is_contained(target) || target.native_ai_reserved || target.death_hidden || target.kind<0 || target.kind>31 {return false}
	return selected_entity_count()>0
}

selected_entity_count :: proc() -> int {
	count:=0
	for unit in units {if unit.selected {count+=1}}
	for building in buildings {if building.selected {count+=1}}
	for mine in mines {if mine.selected {count+=1}}
	return count
}

selected_unit_count :: proc() -> int {
	count:=0
	for u in units {if u.selected && friendly(u.team) && native_unit_alive(u) {count+=1}}
	return count
}

handle_game_key :: proc(key: sdl.Scancode,mod: sdl.Keymod) -> bool {
	if startup_splash_screen {
		advance_startup_splash()
		return true
	}
	if briefing_screen {
		if key==.RETURN || key==.SPACE {finish_campaign_briefing()}
		if key==.ESCAPE {cancel_campaign_briefing()}
		return true
	}
 if game_started && paused && mission_result==0 && pause_menu_key(key) {return true}
	if key==.PAGEUP || key==.PAGEDOWN {
		if network_active {message("Game speed is synchronized for this multiplayer session");return true}
		game_speed=clamp(game_speed+(1 if key==.PAGEUP else -1),0,6);simulation_accumulator=0;game_tick_phase=0
		message(fmt.tprintf("Game speed: %d / 7",game_speed+1));save_preferences();return true
	}
	if !game_started {
		if custom_no_units_popup && menu_page==3 {
			if key==.RETURN || key==.SPACE || key==.ESCAPE {custom_no_units_popup=false;campaign_error=""}
			return true
		}
		if key==.ESCAPE {
			if menu_page==5 {menu_page=0;options_scroll_offset=0;options_slider_drag=-1;return true}
			if menu_page==4 {menu_page=3;return true}
			if menu_page==3 {custom_slider_drag=-1;custom_scroll_drag=false;custom_scroll_arrow=0;menu_page=0;return true}
			if menu_page>0 {menu_page-=1;return true}
			return false
		}
		if !briefing_screen && menu_page==0 {
			if key==.C {menu_page=3;custom_menu_show_map();return true}
			if key==.M {net_lobby_enter();return true}
			if key==.RETURN || key==.SPACE {menu_page=1}
			return true
		}
		if menu_page==3 {
			if key==.H {campaign_race=0;return true}
			if key==.O {campaign_race=1;return true}
			if key==.E {custom_enemy_race=1-custom_enemy_race;return true}
			if key==.LEFT {delete(custom_selected_user_map);custom_selected_user_map="";custom_map_index=(custom_map_index+25)%26;custom_menu_show_map();campaign_error="";return true}
			if key==.RIGHT {delete(custom_selected_user_map);custom_selected_user_map="";custom_map_index=(custom_map_index+1)%26;custom_menu_show_map();campaign_error="";return true}
			if key==.UP {custom_army_row=(custom_army_row+6)%7;return true}
			if key==.DOWN {custom_army_row=(custom_army_row+1)%7;return true}
			if key==.Z {custom_army_counts[custom_army_row]=max(0,custom_army_counts[custom_army_row]-1);campaign_error="";return true}
			if key==.X {custom_army_counts[custom_army_row]=min(7,custom_army_counts[custom_army_row]+1);campaign_error="";return true}
			if key==.RETURN || key==.SPACE {
				_ = begin_custom_game()
				return true
			}
			return true
		}
		if menu_page==1 {
			if key==.H {select_campaign(0);return true}
			if key==.O {select_campaign(1);return true}
			if key==.RETURN || key==.SPACE {select_campaign(campaign_race)}
			return true
		}
		if menu_page==5 {
			if key==.LEFT || key==.MINUS {master_volume=max(0,master_volume-0.1);if audio_mixer!=nil {_=mix.SetMixerGain(audio_mixer,master_volume)};save_preferences()}
			if key==.RIGHT || key==.EQUALS {master_volume=min(1,master_volume+0.1);if audio_mixer!=nil {_=mix.SetMixerGain(audio_mixer,master_volume)};save_preferences()}
			if key==.M {music_muted=!music_muted;if music_track!=nil {_=mix.SetTrackGain(music_track,0 if music_muted else music_volume)};save_preferences()}
			if key==.RETURN || key==.SPACE {menu_page=0}
			return true
		}
		if !briefing_screen && menu_page==2 {
			maximum:=campaign_unlocked[campaign_race]
			if key==.LEFT || key==.UP {campaign_number=max(1,campaign_number-1)}
			if key==.RIGHT || key==.DOWN {campaign_number=min(maximum,campaign_number+1)}
		}
		if key==.RETURN || key==.SPACE {
			if campaign_mission_unlocked(campaign_race,campaign_number) {_ = open_mission(campaign_race,campaign_number,"",true)}
			else {campaign_error="Complete the previous mission to unlock this one."}
		}
		return true
	}
	if !paused && mission_result==0 && key!=.ESCAPE && key!=.F10 {
		for command in selection_commands() {
			if command_hotkey_matches(command,key,mod) {perform_command(command);return true}
		}
	}
	if key==.F5 {set_graphics_classic(!graphics_classic);return true}
	if key==.F10 {
  if paused && pause_menu_options_open {pause_menu_options_open=false;menu_page=0}
  paused=!paused;pause_menu_page=.Main;return true
 }
	if key==.ESCAPE {
		if paused && pause_menu_options_open {
			pause_menu_options_open=false;menu_page=0;options_scroll_offset=0
			return true
		}
		if paused {paused=false;return true}
		for command in selection_commands() {
			if command.hotkey==0x01 {perform_command(command);return true}
		}
		if network_active {
			if build_mode!="" {native_clear_build_mode();native_restore_selected_command_profile()} else if spell_mode!="" {spell_mode=""} else if worker_mode!="" {worker_mode=""} else if move_command {move_command=false} else if attack_command {attack_command=false} else {paused=true}
			return true
		}
		if build_mode!="" {
			if !native_local_command_begin() {return true}
			native_clear_build_mode();native_restore_selected_command_profile()
		} else if spell_mode!="" {spell_mode=""} else if worker_mode!="" {worker_mode=""} else if move_command {move_command=false} else if attack_command {attack_command=false} else {paused=!paused}
		return true
	}
	if network_active && mission_result!=0 {message("This multiplayer match has ended");return true}
	if key==.MINUS || key==.EQUALS {
		master_volume=clamp(master_volume+(-0.1 if key==.MINUS else 0.1),0,1)
		if audio_mixer!=nil {_ = mix.SetMixerGain(audio_mixer,master_volume)}
		save_preferences();return true
	}
	if paused || mission_result!=0 {
		if key==.SPACE && mission_result==0 {paused=false;pause_menu_options_open=false;menu_page=0}
		if key==.Q {game_started,briefing_screen,paused=false,false,false;pause_menu_options_open=false;menu_page=0}
		if key==.R {_ = open_mission(campaign_race,campaign_number,custom_game_path)}
		if key==.N && mission_result==1 && !custom_game_active {if campaign_number<12 {_ = open_mission(campaign_race,campaign_number+1,"",true)} else {game_started,briefing_screen=false,false}}
		if key==.N && mission_result==1 && custom_game_active {message("Choose a new custom map from the main menu")}
		if key==.Q && custom_game_active {game_started,briefing_screen,paused=false,false,false;menu_page=0}
		return true
	}
	if key==.F8 {music_muted=!music_muted;if music_track!=nil {_ = mix.SetTrackGain(music_track,0 if music_muted else music_volume)};save_preferences()}
	return true
}
