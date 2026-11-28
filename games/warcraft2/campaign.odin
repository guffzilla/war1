package warcraft2

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import sdl "vendor:sdl3"

Campaign_Progress :: struct {
	version: int,
	completed: [4]u16,
}

Campaign_Mission_Result :: enum u8 {
	NONE,
	VICTORY,
	DEFEAT,
}

// 004d2b40 copies these scenario tables into DAT_00919210, DAT_00919290, and
// DAT_00919310. Base-campaign entries interleave Human/Orc maps; the expansion
// starts after the 28 base entries.
NATIVE_CAMPAIGN_ACTION_FLAGS: [52]u32 = {
	0x04030003, 0x04030003, 0x04070013, 0x04070013, 0x440700d3, 0x440700d3, 0x466701d3, 0x466701d3,
	0x6ee709d7, 0x6ee709d7, 0x6eef09df, 0x00000000, 0x6eef0bdf, 0x6eef09df, 0x7fef2bdf, 0x6eef0bdf,
	0x00000000, 0x7fef2bdf, 0x7fef2bdf, 0x7fef6bdf, 0x7fff6bff, 0x7fff6bff, 0x7fff6fff, 0x7fff6fff,
	0x7fffffff, 0x7fffffff, 0x7fffffff, 0x7fffffff, 0x00000100, 0x7fff7fff, 0x3fff7fff, 0x7fff7fff,
	0x7fffffff, 0x7fff7fff, 0x7fffffff, 0x7fff7fff, 0x7fff7fff, 0x7fff3fff, 0x7fffffff, 0x7fffffff,
	0x444500c2, 0x7fffffff, 0x7fffffff, 0x7fffffff, 0x7fffffff, 0x7ffff91f, 0x7fffffff, 0x7fffffff,
	0x7ffffbff, 0x7fffffff, 0x7fffffff, 0x7fffffff,
}

// DAT_00919290 receives the table at 008c1c88 and gates single-upgrade choices.
NATIVE_CAMPAIGN_UPGRADE_AVAILABILITY_MASKS: [52]u32 = {
	0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000,
	0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00100003, 0x00000000,
	0x00100003, 0x00100c00, 0x0010000b, 0x00140c00, 0x0010005b, 0x00152c00, 0x001000db, 0x0015ac00,
	0x001003db, 0x001fac00, 0x001003db, 0x001fac00, 0x001ffffe, 0x001fffff, 0x001fffff, 0x001fffff,
	0x001fffff, 0x001fffff, 0x001fffff, 0x001fffff, 0x001fffff, 0x001fffff, 0x001fffff, 0x001fffff,
	0x001ffefe, 0x001fffff, 0x001fffff, 0x001fffff, 0x001fffff, 0x001c7fff, 0x001fffff, 0x001fffff,
	0x001fffff, 0x001fffff, 0x001fffff, 0x001fffff,
}

// DAT_00919310 receives the table at 008c1d58 and gates native tech callbacks.
// DAT_00919350 is a separate in-progress word and starts at zero.
NATIVE_CAMPAIGN_TECH_AVAILABILITY_MASKS: [52]u32 = {
	0x00000, 0x00000, 0x00001, 0x00001, 0x00003, 0x00003, 0x00143, 0x00143,
	0x01157, 0x01157, 0xf317f, 0x00000, 0xf33ff, 0xf317f, 0xf33ff, 0xf33ff,
	0x00000, 0xf33ff, 0xf33ff, 0xf33ff, 0xf33ff, 0xf33ff, 0xf33ff, 0xf33ff,
	0xf33ff, 0xf33ff, 0xf33ff, 0xf33ff, 0xf3fff, 0xf3fff, 0xf3fff, 0xf3fff,
	0xf3fff, 0xf3fff, 0xf3fff, 0xf3fff, 0xf3fff, 0xf3fff, 0xf3fff, 0xf3fff,
	0xe3fff, 0xf3fff, 0xf3fff, 0xf3fff, 0xf3fff, 0xf3c3f, 0xf3fff, 0xf3fff,
	0xf3fff, 0xf3fff, 0xf3fff, 0xf3fff,
}

native_campaign_scenario_index :: proc(campaign, mission: int) -> int {
	if mission < 1 { return -1 }
	switch campaign {
	case 0:
		if mission <= 14 { return (mission-1)*2 }
	case 1:
		if mission <= 14 { return (mission-1)*2+1 }
	case 2:
		if mission <= 12 { return 28+(mission-1)*2 }
	case 3:
		if mission <= 12 { return 28+(mission-1)*2+1 }
	}
	return -1
}

native_campaign_apply_scenario_masks :: proc(world: ^Pud, campaign, mission: int) -> bool {
	index := native_campaign_scenario_index(campaign,mission)
	if index < 0 || index >= len(NATIVE_CAMPAIGN_TECH_AVAILABILITY_MASKS) || index >= len(NATIVE_CAMPAIGN_ACTION_FLAGS) || index >= len(NATIVE_CAMPAIGN_UPGRADE_AVAILABILITY_MASKS) { return false }
	for player in 0..<len(world^.player_pending_upgrades) {
		world^.player_scenario_action_flags[player] = NATIVE_CAMPAIGN_ACTION_FLAGS[index]
		world^.player_upgrade_availability[player] = NATIVE_CAMPAIGN_UPGRADE_AVAILABILITY_MASKS[index]
		world^.player_tech_availability[player] = NATIVE_CAMPAIGN_TECH_AVAILABILITY_MASKS[index]
		world^.player_upgrade_in_progress[player] = 0
		world^.player_pending_upgrades[player] = 0
	}
	return true
}

Campaign_Objective_Status :: struct {
	result: Campaign_Mission_Result,
	farms, barracks, castles, fortresses, hostile_strongholds, hostile_fortresses, shadowmoon_fortresses, mystic_sanctums, bleeding_hollow_units, oil_platforms, hostile_castles, shipyards, hostile_shipyards, hostile_refineries, hostile_oil_platforms, hostile_transports, hostile_derricks, hostile_ships, hostile_mage_towers, dalaran_units, kul_tiras_units, kul_tiras_ships, recaptured_transports, dragons_captured, dragons_remaining, death_knights, living_units, hostile_units, tol_barad_forces, dun_modr_forces, transports_built, traitors_delivered, traitors_available, mages_to_rescue, mages_rescued, peasants_to_rescue, peasants_rescued, rescue_targets_lost: int,
	danath_alive, danath_rescued, danath_at_circle, turalyon_alive, turalyon_rescued, turalyon_at_circle, turalyon_at_portal, alleria_alive, alleria_at_circle, khadgar_alive, kurdran_alive, deathwing_alive, deathwing_lair_alive, grommash_alive, teron_alive, dentarg_alive, kargath_alive, thunderlords_recruited, shattered_hand_rescued, daemon_alive, death_knight_temple_alive, runestone_captured, chogall_alive, chogall_at_circle, zuljin_alive, zuljin_rescued, zuljin_at_circle, elven_archer_alive, elven_archer_rescued, elven_archer_at_circle, uther_alive, uther_rescued, uther_at_circle, alterac_mage_alive, alterac_mage_rescued, alterac_mage_at_circle: bool,
	great_portal_alive, dark_portal_alive, dark_portal_captured, dragon_roost_alive, dragon_roost_captured: bool,
	thunderlords_remaining, shattered_hand_remaining: int,
}

// Campaign progress belongs in the user's writable Arena data directory,
// separate from the installed Warcraft II runtime files.
campaign_progress_path :: proc() -> string {
	raw := sdl.GetPrefPath("wcarena", "Warcraft Arena")
	if raw == nil { return "" }
	defer sdl.free(raw)
	path, err := filepath.join([]string{string(cstring(raw)), "war2-campaign-progress.json"}, context.allocator)
	if err != nil { return "" }
	return path
}

campaign_progress_load :: proc(path: string) -> Campaign_Progress {
	progress := Campaign_Progress{version=1}
	bytes, err := os.read_entire_file(path, context.allocator)
	migrated := false
	if err != nil {
		current_path := campaign_progress_path()
		is_current := current_path != "" && path == current_path
		delete(current_path)
		if !is_current { return progress }
		bytes, err = os.read_entire_file("campaign-progress.json", context.allocator)
		if err != nil { return progress }
		migrated = true
	}
	defer delete(bytes)
	if json.unmarshal(bytes, &progress) != nil || progress.version != 1 {
		fmt.eprintln("Ignoring invalid campaign progress file:", path)
		return Campaign_Progress{version=1}
	}
	if migrated { _ = campaign_progress_save(path, progress) }
	return progress
}

campaign_progress_save :: proc(path: string, progress: Campaign_Progress) -> bool {
	bytes, err := json.marshal(progress)
	if err != nil {
		fmt.eprintln("Could not serialize campaign progress:", err)
		return false
	}
	defer delete(bytes)
	if path == "" { return false }
	temporary := fmt.tprintf("%s.tmp", path)
	if os.write_entire_file(temporary, bytes) != nil {
		fmt.eprintln("Could not save campaign progress:", path)
		return false
	}
	if os.rename(temporary, path) != nil {
		_ = os.remove(temporary)
		fmt.eprintln("Could not replace campaign progress:", path)
		return false
	}
	return true
}

campaign_progress_completed :: proc(progress: Campaign_Progress, campaign, mission: int) -> bool {
	if campaign < 0 || campaign >= len(progress.completed) || mission < 1 || mission > 16 { return false }
	return progress.completed[campaign] & (u16(1) << u16(mission-1)) != 0
}

campaign_progress_unlocked :: proc(progress: Campaign_Progress, campaign, mission: int) -> bool {
	if campaign < 0 || campaign >= len(progress.completed) || mission < 1 || mission > 16 { return false }
	return mission == 1 || campaign_progress_completed(progress, campaign, mission-1)
}

campaign_progress_mark_completed :: proc(progress: ^Campaign_Progress, campaign, mission: int) {
	if campaign < 0 || campaign >= len(progress^.completed) || mission < 1 || mission > 16 { return }
	progress^.completed[campaign] |= u16(1) << u16(mission-1)
}

campaign_identity_from_map_path :: proc(path: string) -> (campaign, mission: int) {
	normalized_path, _ := strings.replace_all(path, "\\", "/", context.temp_allocator)
	lower_path, _ := strings.to_lower(normalized_path, context.temp_allocator)
	for kind in 0..<len(FRONTEND_CAMPAIGN_MISSION_COUNTS) {
		for mission_number in 1..=FRONTEND_CAMPAIGN_MISSION_COUNTS[kind] {
			candidate, _ := strings.to_lower(frontend_campaign_map_path(kind, mission_number), context.temp_allocator)
			if strings.contains(lower_path, candidate) { return kind, mission_number }
		}
	}
	return -1, 0
}

campaign_objective_is_elimination :: proc(campaign, mission: int) -> bool {
	// These missions include hostile-force elimination, sometimes alongside a
	// separately tracked survival or construction condition.
	return (campaign == 0 && (mission == 4 || mission == 5 || mission == 6 || mission == 8 || mission == 11 || mission == 13)) ||
		(campaign == 1 && (mission == 4 || mission == 5 || mission == 12 || mission == 13 || mission == 14)) ||
		(campaign == 2 && (mission == 2 || mission == 4 || mission == 8 || mission == 10)) ||
		(campaign == 3 && (mission == 3 || mission == 4 || mission == 6))
}

campaign_objective_requires_danath :: proc(campaign, mission: int) -> bool {
	return campaign == 2 && mission == 2
}

campaign_objective_requires_teron :: proc(campaign, mission: int) -> bool {
	return campaign == 3 && (mission == 4 || mission == 6)
}

campaign_objective_requires_castle :: proc(campaign, mission: int) -> bool {
	return campaign == 0 && mission == 8 || campaign == 2 && mission == 4
}

campaign_objective_is_shipyard_race :: proc(campaign, mission: int) -> bool {
	return campaign == 2 && mission == 5
}

campaign_objective_is_refinery_destroy :: proc(campaign, mission: int) -> bool {
	return campaign == 0 && mission == 7
}

campaign_objective_is_orc10_targets :: proc(campaign, mission: int) -> bool {
	return campaign == 1 && mission == 10
}

campaign_objective_is_orc11_stronghold :: proc(campaign, mission: int) -> bool {
	return campaign == 1 && mission == 11
}

campaign_objective_is_human12_targets :: proc(campaign, mission: int) -> bool {
	return campaign == 0 && mission == 12
}

campaign_objective_is_great_portal_destroy :: proc(campaign, mission: int) -> bool {
	return campaign == 0 && mission == 14
}

campaign_objective_is_xorc1 :: proc(campaign, mission: int) -> bool {
	return campaign == 3 && mission == 1
}

campaign_objective_is_xorc7 :: proc(campaign, mission: int) -> bool {
	return campaign == 3 && mission == 7
}

campaign_objective_is_xorc11 :: proc(campaign, mission: int) -> bool {
	return campaign == 3 && mission == 11
}

campaign_objective_is_xorc9 :: proc(campaign, mission: int) -> bool {
	return campaign == 3 && mission == 9
}

campaign_objective_is_xorc8 :: proc(campaign, mission: int) -> bool {
	return campaign == 3 && mission == 8
}

campaign_objective_is_xorc12 :: proc(campaign, mission: int) -> bool {
	return campaign == 3 && mission == 12
}

campaign_objective_is_xorc10 :: proc(campaign, mission: int) -> bool {
	return campaign == 3 && mission == 10
}

campaign_objective_is_xorc5 :: proc(campaign, mission: int) -> bool {
	return campaign == 3 && mission == 5
}

campaign_objective_is_xorc2 :: proc(campaign, mission: int) -> bool {
	return campaign == 3 && mission == 2
}

campaign_xorc2_thunderlord_hall :: proc(unit: Placed_Unit) -> bool {
	// 2XORC02.PUD's unique Violet Town Hall is the clan recruitment trigger.
	return unit.kind == 75 && unit.x == 16 && unit.y == 81
}

campaign_objective_is_xhuman1 :: proc(campaign, mission: int) -> bool {
	return campaign == 2 && mission == 1
}

campaign_objective_is_xhuman3 :: proc(campaign, mission: int) -> bool {
	return campaign == 2 && mission == 3
}

campaign_objective_is_xhuman6 :: proc(campaign, mission: int) -> bool {
	return campaign == 2 && mission == 6
}

campaign_objective_is_xhuman7 :: proc(campaign, mission: int) -> bool {
	return campaign == 2 && mission == 7
}

campaign_objective_is_xhuman9 :: proc(campaign, mission: int) -> bool {
	return campaign == 2 && mission == 9
}

campaign_objective_is_xhuman10 :: proc(campaign, mission: int) -> bool {
	return campaign == 2 && mission == 10
}

campaign_objective_is_xhuman11 :: proc(campaign, mission: int) -> bool {
	return campaign == 2 && mission == 11
}

campaign_objective_is_xhuman12 :: proc(campaign, mission: int) -> bool {
	return campaign == 2 && mission == 12
}

campaign_objective_selectable_unit :: proc(campaign, mission: int, unit: Placed_Unit, local_player: int) -> bool {
	return int(unit.owner) == local_player || campaign_objective_is_xhuman1(campaign, mission) && unit.kind == 20 && unit.owner == 0 || campaign_objective_is_xhuman3(campaign, mission) && unit.kind == 44 && unit.owner == 6 || campaign_objective_is_xhuman6(campaign, mission) && (unit.kind == 44 || unit.kind == 46) && unit.owner == 6 || campaign_objective_is_xhuman11(campaign, mission) && unit.owner == 0 && (unit.kind == 20 || unit.kind == 24 || unit.kind == 44) || campaign_objective_is_xhuman12(campaign, mission) && unit.kind == 24 && unit.owner == 4
}

campaign_objective_escort_unit :: proc(campaign, mission: int, unit: Placed_Unit) -> bool {
	if campaign_objective_is_xhuman3(campaign, mission) { return unit.kind == 44 && unit.owner == 6 }
	if campaign_objective_is_xhuman6(campaign, mission) { return (unit.kind == 44 || unit.kind == 46) && unit.owner == 6 }
	if campaign_objective_is_xorc10(campaign, mission) { return unit.kind == 10 && unit.owner == 5 }
	return true
}

campaign_objective_can_attack_target :: proc(campaign, mission: int, attacker, target: Placed_Unit) -> bool {
	if campaign_objective_is_xhuman12(campaign, mission) && target.kind == 101 && target.owner == 15 {
		return attacker.kind == 24 && attacker.owner == 4
	}
	return true
}

campaign_objective_is_orc8_runestone :: proc(campaign, mission: int) -> bool {
	return campaign == 1 && mission == 8
}

campaign_objective_is_orc9_build :: proc(campaign, mission: int) -> bool {
	return campaign == 1 && mission == 9
}

campaign_objective_is_orc6_escort :: proc(campaign, mission: int) -> bool {
	return campaign == 1 && mission == 6
}

campaign_objective_is_orc7_transports :: proc(campaign, mission: int) -> bool {
	return campaign == 1 && mission == 7
}

campaign_objective_is_orc2_rescue :: proc(campaign, mission: int) -> bool {
	return campaign == 1 && mission == 2
}

campaign_objective_is_naval_base_build :: proc(campaign, mission: int) -> bool {
	return (campaign == 0 || campaign == 1) && mission == 3
}

campaign_objective_is_human2_rescue :: proc(campaign, mission: int) -> bool {
	return campaign == 0 && mission == 2
}

campaign_objective_is_human9_escort :: proc(campaign, mission: int) -> bool {
	return campaign == 0 && mission == 9
}

campaign_objective_is_human10_transport :: proc(campaign, mission: int) -> bool {
	return campaign == 0 && mission == 10
}

campaign_objective_is_human11_rescue :: proc(campaign, mission: int) -> bool {
	return campaign == 0 && mission == 11
}

campaign_human11_rescue_target :: proc(unit: Placed_Unit) -> bool {
	// HUMAN11.PUD assigns the six captive Peasants and three Mages to neutral slot 3.
	return unit.owner == 3 && (unit.kind == 2 || unit.kind == 10)
}

campaign_human10_traitor_target :: proc(unit: Placed_Unit) -> bool {
	return unit.kind == 2 && unit.owner == 4 && unit.x >= 110 && unit.x <= 111 && unit.y >= 110 && unit.y <= 113
}

campaign_objective_capture_target :: proc(campaign, mission: int, target: Placed_Unit) -> bool {
	if campaign_objective_is_xhuman1(campaign, mission) { return target.owner == 0 && (target.kind == 44 || target.kind == 46) }
	if campaign_objective_is_xorc2(campaign, mission) { return target.owner == 3 && campaign_xorc2_thunderlord_hall(target) || target.owner == 6 }
	if campaign_objective_is_xorc12(campaign, mission) { return target.kind == 101 && target.owner == 15 }
	if campaign_objective_is_orc8_runestone(campaign, mission) { return target.kind == 102 && target.owner == 7 }
	if campaign_objective_is_orc7_transports(campaign, mission) { return campaign_orc7_transport_target(target) && target.owner == 2 }
	if campaign_objective_is_orc2_rescue(campaign, mission) { return target.kind == 53 && target.owner == 2 }
	if campaign_objective_is_human2_rescue(campaign, mission) { return campaign_human2_prisoner_target(target) && target.owner == 6 }
	if campaign_objective_is_human9_escort(campaign, mission) { return target.kind == 52 && target.owner == 3 }
	if campaign_objective_is_xorc10(campaign, mission) { return target.kind == 10 && target.owner == 4 }
	if campaign_objective_is_xorc5(campaign, mission) { return target.owner == 2 && (target.kind == 43 || target.kind == 71) }
	if campaign_objective_is_human11_rescue(campaign, mission) { return campaign_human11_rescue_target(target) }
	return false
}

campaign_orc7_transport_target :: proc(unit: Placed_Unit) -> bool {
	return unit.kind == 29 && (unit.x == 110 && unit.y == 112 || unit.x == 108 && unit.y == 114)
}

campaign_human2_prisoner_target :: proc(unit: Placed_Unit) -> bool {
	return unit.kind == 8 && (unit.x == 4 && (unit.y == 3 || unit.y == 4) || unit.x == 5 && (unit.y == 3 || unit.y == 4) || unit.x == 6 && (unit.y == 3 || unit.y == 4))
}

campaign_objective_capture_target_name :: proc(campaign, mission: int) -> string {
	if campaign_objective_is_xhuman1(campaign, mission) { return "Turalyon or Danath" }
	if campaign_objective_is_xorc2(campaign, mission) { return "the Thunderlord village or Shattered Hand" }
	if campaign_objective_is_xorc12(campaign, mission) { return "the Dark Portal" }
	if campaign_objective_is_orc8_runestone(campaign, mission) { return "the Runestone" }
	if campaign_objective_is_orc7_transports(campaign, mission) { return "the Orc Transport" }
	if campaign_objective_is_orc2_rescue(campaign, mission) { return "Zul'jin" }
	if campaign_objective_is_human2_rescue(campaign, mission) { return "the Elven Archer" }
	if campaign_objective_is_human9_escort(campaign, mission) { return "Uther the Lightbringer" }
	if campaign_objective_is_xorc10(campaign, mission) { return "the Alterac Mage" }
	if campaign_objective_is_xorc5(campaign, mission) { return "a Dragon or the Dragon Roost" }
	if campaign_objective_is_human11_rescue(campaign, mission) { return "a Mage or Peasant" }
	return "the objective"
}

campaign_objective_escort_destination :: proc(campaign, mission: int, target: Placed_Unit) -> bool {
	if campaign_objective_is_xhuman3(campaign, mission) { return target.kind == 101 && target.owner == 15 }
	if campaign_objective_is_xhuman6(campaign, mission) { return target.kind == 100 && target.owner == 15 }
	return (campaign_objective_is_xhuman1(campaign, mission) || campaign_objective_is_orc6_escort(campaign, mission) || campaign_objective_is_orc2_rescue(campaign, mission) || campaign_objective_is_human2_rescue(campaign, mission) || campaign_objective_is_human9_escort(campaign, mission) || campaign_objective_is_human10_transport(campaign, mission) || campaign_objective_is_xorc10(campaign, mission)) && target.kind == 100 && target.owner == 15
}

campaign_objective_escort_destination_name :: proc(campaign, mission: int) -> string {
	if campaign_objective_is_xhuman3(campaign, mission) { return "the Dark Portal" }
	if campaign_objective_is_xhuman6(campaign, mission) { return "the Circle of Power" }
	if campaign_objective_is_xhuman1(campaign, mission) || campaign_objective_is_orc6_escort(campaign, mission) || campaign_objective_is_orc2_rescue(campaign, mission) || campaign_objective_is_human2_rescue(campaign, mission) || campaign_objective_is_human9_escort(campaign, mission) || campaign_objective_is_human10_transport(campaign, mission) || campaign_objective_is_xorc10(campaign, mission) { return "the Circle of Power" }
	return "the destination"
}

campaign_unit_is_ship :: proc(kind: u8) -> bool {
	// Warcraft II's naval unit kinds include tankers, transports, destroyers,
	// battleships, submarines, and giant turtles. Aircraft are separate.
	return kind >= 26 && kind <= 33 || kind == 38 || kind == 39
}

campaign_objective_is_opening_build :: proc(campaign, mission: int) -> bool {
	return campaign >= 0 && campaign < 2 && mission == 1
}

campaign_objectives_supported :: proc(campaign, mission: int) -> bool {
	return campaign_objective_is_opening_build(campaign, mission) || campaign_objective_is_elimination(campaign, mission) || campaign_objective_is_shipyard_race(campaign, mission) || campaign_objective_is_refinery_destroy(campaign, mission) || campaign_objective_is_orc10_targets(campaign, mission) || campaign_objective_is_orc11_stronghold(campaign, mission) || campaign_objective_is_orc8_runestone(campaign, mission) || campaign_objective_is_orc9_build(campaign, mission) || campaign_objective_is_orc6_escort(campaign, mission) || campaign_objective_is_orc7_transports(campaign, mission) || campaign_objective_is_orc2_rescue(campaign, mission) || campaign_objective_is_human2_rescue(campaign, mission) || campaign_objective_is_human9_escort(campaign, mission) || campaign_objective_is_human10_transport(campaign, mission) || campaign_objective_is_human11_rescue(campaign, mission) || campaign_objective_is_naval_base_build(campaign, mission) || campaign_objective_is_human12_targets(campaign, mission) || campaign_objective_is_great_portal_destroy(campaign, mission) || campaign_objective_is_xhuman1(campaign, mission) || campaign_objective_is_xhuman3(campaign, mission) || campaign_objective_is_xhuman6(campaign, mission) || campaign_objective_is_xhuman7(campaign, mission) || campaign_objective_is_xhuman9(campaign, mission) || campaign_objective_is_xhuman11(campaign, mission) || campaign_objective_is_xhuman12(campaign, mission) || campaign_objective_is_xorc1(campaign, mission) || campaign_objective_is_xorc2(campaign, mission) || campaign_objective_is_xorc7(campaign, mission) || campaign_objective_is_xorc11(campaign, mission) || campaign_objective_is_xorc9(campaign, mission) || campaign_objective_is_xorc8(campaign, mission) || campaign_objective_is_xorc10(campaign, mission) || campaign_objective_is_xorc12(campaign, mission) || campaign_objective_is_xorc5(campaign, mission)
}

campaign_hostile_players :: proc(world: ^Pud, statuses: [16]u8, local_player: int) -> [16]bool {
	result: [16]bool
	if local_player < 0 || local_player >= 8 { return result }
	for player in 0..<8 {
		if player == local_player || statuses[player] != 1 { continue }
		for unit in world.units {
			if int(unit.owner) == player { result[player] = true; break }
		}
	}
	return result
}

campaign_objective_progress_text :: proc(status: Campaign_Objective_Status, campaign, mission: int) -> string {
	if campaign_objective_is_opening_build(campaign, mission) {
		return fmt.tprintf("Farms: %d / 4     Barracks: %d / 1", status.farms, status.barracks)
	}
	if campaign_objective_is_xorc1(campaign, mission) {
		return fmt.tprintf("Death Knights remaining: %d     Temple: %s     Grommash: %s", status.death_knights, "standing" if status.death_knight_temple_alive else "destroyed", "alive" if status.grommash_alive else "lost")
	}
	if campaign_objective_is_xorc2(campaign, mission) {
		heroes_alive := 0
		if status.dentarg_alive { heroes_alive += 1 }
		if status.kargath_alive { heroes_alive += 1 }
		return fmt.tprintf("Bonechewers: %d     Thunderlords: %s     Shattered Hand: %s     Heroes: %d/2", status.hostile_units, "recruited" if status.thunderlords_recruited else "awaiting", "rescued" if status.shattered_hand_rescued else "awaiting", heroes_alive)
	}
	if campaign_objective_is_human11_rescue(campaign, mission) {
		return fmt.tprintf("Mages: %d/%d     Peasants: %d/%d     Alterac: %d", status.mages_rescued, status.mages_to_rescue, status.peasants_rescued, status.peasants_to_rescue, status.hostile_units)
	}
	if campaign_objective_is_xhuman1(campaign, mission) {
		return fmt.tprintf("Turalyon: %s     Danath: %s     Alleria: %s", "at Circle" if status.turalyon_at_circle else "rescued" if status.turalyon_rescued else "captive", "at Circle" if status.danath_at_circle else "rescued" if status.danath_rescued else "captive", "at Circle" if status.alleria_at_circle else "alive" if status.alleria_alive else "lost")
	}
	if campaign_objective_is_xhuman3(campaign, mission) {
		return fmt.tprintf("Strongholds: %d     Fortresses: %d     Turalyon: %s", status.hostile_strongholds, status.hostile_fortresses, "at Portal" if status.turalyon_at_portal else "alive" if status.turalyon_alive else "lost")
	}
	if campaign_objective_is_xhuman6(campaign, mission) {
		return fmt.tprintf("Bleeding Hollow: %d     Turalyon: %s     Danath: %s", status.bleeding_hollow_units, "at Circle" if status.turalyon_at_circle else "alive" if status.turalyon_alive else "lost", "at Circle" if status.danath_at_circle else "alive" if status.danath_alive else "lost")
	}
	if campaign_objective_is_xhuman7(campaign, mission) {
		heroes_alive := 0
		if status.khadgar_alive { heroes_alive += 1 }
		if status.alleria_alive { heroes_alive += 1 }
		if status.kurdran_alive { heroes_alive += 1 }
		return fmt.tprintf("Deathwing: %s     Dragon Roost: %s     Heroes alive: %d / 3", "alive" if status.deathwing_alive else "defeated", "standing" if status.deathwing_lair_alive else "destroyed", heroes_alive)
	}
	if campaign_objective_is_xhuman9(campaign, mission) {
		return fmt.tprintf("Shadowmoon Fortress: %d     Mystic Sanctum: %d", status.shadowmoon_fortresses, status.mystic_sanctums)
	}
	if campaign_objective_is_xhuman10(campaign, mission) {
		heroes_alive := 0
		if status.alleria_alive { heroes_alive += 1 }
		if status.khadgar_alive { heroes_alive += 1 }
		if status.kurdran_alive { heroes_alive += 1 }
		if status.turalyon_alive { heroes_alive += 1 }
		if status.danath_alive { heroes_alive += 1 }
		return fmt.tprintf("Orc forces remaining: %d     Heroes alive: %d / 5", status.hostile_units, heroes_alive)
	}
	if campaign_objective_is_xhuman11(campaign, mission) {
		heroes_alive := 0
		if status.alleria_alive { heroes_alive += 1 }
		if status.khadgar_alive { heroes_alive += 1 }
		if status.turalyon_alive { heroes_alive += 1 }
		return fmt.tprintf("Hostile forces remaining: %d     Heroes alive: %d / 3", status.hostile_units, heroes_alive)
	}
	if campaign_objective_is_xhuman12(campaign, mission) {
		return fmt.tprintf("Khadgar: %s     Dark Portal: %s", "alive" if status.khadgar_alive else "lost", "standing" if status.dark_portal_alive else "destroyed")
	}
	if campaign == 0 && mission == 5 {
		return fmt.tprintf("Tol Barad forces: %d     Dun Modr forces: %d", status.tol_barad_forces, status.dun_modr_forces)
	}
	if campaign_objective_is_elimination(campaign, mission) {
		if campaign_objective_requires_danath(campaign, mission) {
			return fmt.tprintf("Hostile forces remaining: %d     Danath: %s", status.hostile_units, "alive" if status.danath_alive else "lost")
		}
		if campaign_objective_requires_teron(campaign, mission) {
			label := "Human forces remaining" if mission == 4 else "Hostile forces remaining"
			return fmt.tprintf("%s: %d     Teron: %s", label, status.hostile_units, "alive" if status.teron_alive else "lost")
		}
		if campaign_objective_requires_castle(campaign, mission) {
			return fmt.tprintf("Hostile forces remaining: %d     Castle: %d / 1", status.hostile_units, min(status.castles, 1))
		}
		return fmt.tprintf("Hostile forces remaining: %d", status.hostile_units)
	}
	if campaign_objective_is_shipyard_race(campaign, mission) {
		return fmt.tprintf("Shipyards: %d / 3     Orc Shipyards remaining: %d", min(status.shipyards, 3), status.hostile_shipyards)
	}
	if campaign_objective_is_xorc7(campaign, mission) {
		return fmt.tprintf("Shipyards: %d / 5     Enemy ships remaining: %d", min(status.shipyards, 5), status.hostile_ships)
	}
	if campaign_objective_is_xorc11(campaign, mission) {
		return fmt.tprintf("Mage Towers remaining: %d     Dalaran forces remaining: %d", status.hostile_mage_towers, status.dalaran_units)
	}
	if campaign_objective_is_xorc9(campaign, mission) {
		return fmt.tprintf("Daemon: %s", "alive" if status.daemon_alive else "defeated")
	}
	if campaign_objective_is_xorc10(campaign, mission) {
		return fmt.tprintf("Human forces remaining: %d     Alterac Mage: %s", status.hostile_units, "at Circle" if status.alterac_mage_at_circle else "rescued" if status.alterac_mage_rescued else "awaiting rescue")
	}
	if campaign_objective_is_xorc5(campaign, mission) {
		return fmt.tprintf("Dragon Roost: %s     Dragons captured: %d", "captured" if status.dragon_roost_captured else "standing", status.dragons_captured)
	}
	if campaign_objective_is_xorc8(campaign, mission) {
		return fmt.tprintf("Kul Tiras ships remaining: %d     Green forces remaining: %d", status.kul_tiras_ships, status.kul_tiras_units)
	}
	if campaign_objective_is_xorc12(campaign, mission) {
		return fmt.tprintf("Dark Portal: %s     Human forces remaining: %d", "captured" if status.dark_portal_captured else "not captured", status.hostile_units)
	}
	if campaign_objective_is_orc8_runestone(campaign, mission) {
		return fmt.tprintf("Human Castle: %s     Runestone: %s", "destroyed" if status.hostile_castles == 0 else "standing", "secured" if status.runestone_captured else "not secured")
	}
	if campaign_objective_is_orc9_build(campaign, mission) {
		return fmt.tprintf("Fortress: %d / 1     Shipyards: %d / 2", min(status.fortresses, 1), min(status.shipyards, 2))
	}
	if campaign_objective_is_orc6_escort(campaign, mission) {
		return fmt.tprintf("Cho'gall: %s     Circle of Power: %s", "alive" if status.chogall_alive else "lost", "reached" if status.chogall_at_circle else "not reached")
	}
	if campaign_objective_is_orc7_transports(campaign, mission) {
		return fmt.tprintf("Orc Transports recaptured: %d / 2     Stromgarde forces remaining: %d", min(status.recaptured_transports, 2), status.hostile_units)
	}
	if campaign_objective_is_orc2_rescue(campaign, mission) {
		return fmt.tprintf("Zul'jin: %s     Circle of Power: %s", "lost" if !status.zuljin_alive else "rescued" if status.zuljin_rescued else "captive", "reached" if status.zuljin_at_circle else "not reached")
	}
	if campaign_objective_is_human2_rescue(campaign, mission) {
		return fmt.tprintf("Elven Archer: %s     Circle of Power: %s", "lost" if !status.elven_archer_alive else "rescued" if status.elven_archer_rescued else "captive", "reached" if status.elven_archer_at_circle else "not reached")
	}
	if campaign_objective_is_human9_escort(campaign, mission) {
		return fmt.tprintf("Uther: %s     Circle of Power: %s", "lost" if !status.uther_alive else "rescued" if status.uther_rescued else "awaiting escort", "reached" if status.uther_at_circle else "not reached")
	}
	if campaign_objective_is_human10_transport(campaign, mission) {
		return fmt.tprintf("Transport: %d / 1     Alterac traitors delivered: %d / 4", min(status.transports_built, 1), min(status.traitors_delivered, 4))
	}
	if campaign_objective_is_naval_base_build(campaign, mission) {
		return fmt.tprintf("Shipyard: %d / 1     Oil Platforms: %d / 4", min(status.shipyards, 1), min(status.oil_platforms, 4))
	}
	if campaign_objective_is_refinery_destroy(campaign, mission) {
		return fmt.tprintf("Oil Refineries remaining: %d", status.hostile_refineries)
	}
	if campaign_objective_is_orc10_targets(campaign, mission) {
		return fmt.tprintf("Oil Platforms: %d     Refineries: %d     Stratholme Castle: %s", status.hostile_oil_platforms, status.hostile_refineries, "standing" if status.hostile_castles > 0 else "destroyed")
	}
	if campaign_objective_is_orc11_stronghold(campaign, mission) {
		return fmt.tprintf("Elven Stronghold: %s", "standing" if status.hostile_castles > 0 else "destroyed")
	}
	if campaign_objective_is_human12_targets(campaign, mission) {
		return fmt.tprintf("Orc Transports: %d     Oil Derricks: %d     Shipyards: %d", status.hostile_transports, status.hostile_derricks, status.hostile_shipyards)
	}
	if campaign_objective_is_great_portal_destroy(campaign, mission) {
		return "Great Portal: destroyed" if !status.great_portal_alive else "Great Portal: standing"
	}
	return ""
}

campaign_objective_description :: proc(campaign, mission: int) -> string {
	if campaign_objective_is_opening_build(campaign, mission) { return "Build three new Farms and a Barracks." }
	if campaign_objective_is_xorc1(campaign, mission) { return "Destroy all Death Knights and their Temple. Grommash Hellscream must survive." }
	if campaign_objective_is_xorc2(campaign, mission) { return "Recruit the Thunderlords, destroy the Bonechewers, rescue the Shattered Hand, and keep Dentarg and Kargath alive." }
	if campaign_objective_is_human11_rescue(campaign, mission) { return "Free all Mages and Peasants, then destroy Alterac." }
	if campaign == 0 && mission == 5 { return "Reclaim Tol Barad and destroy the Orcish outpost at Dun Modr." }
	if campaign_objective_is_xhuman1(campaign, mission) { return "Rescue Turalyon and Danath, then escort both to the Circle of Power with Alleria." }
	if campaign_objective_is_xhuman3(campaign, mission) { return "Destroy Strongholds and Fortresses; escort Turalyon to the Portal alive." }
	if campaign_objective_is_xhuman6(campaign, mission) { return "Destroy Bleeding Hollow (Orange); return both heroes to the Circle." }
	if campaign_objective_is_xhuman7(campaign, mission) { return "Destroy Deathwing and his Dragon Roost; keep all three heroes alive." }
	if campaign_objective_is_xhuman9(campaign, mission) { return "Destroy the Shadowmoon Fortress and Ner'zhul's Mystic Sanctum." }
	if campaign_objective_is_xhuman10(campaign, mission) { return "Defeat the besieging Orc forces; Alleria, Khadgar, Kurdran, Turalyon, and Danath must survive." }
	if campaign_objective_is_xhuman11(campaign, mission) { return "Destroy all enemy forces; Alleria, Khadgar, and Turalyon must survive." }
	if campaign_objective_is_xhuman12(campaign, mission) { return "Destroy the Dark Portal with Khadgar; he must survive." }
	if campaign_objective_is_elimination(campaign, mission) {
		switch campaign {
		case 0:
			switch mission {
			case 4: return "Destroy the Orc base and its defenders."
			case 6: return "Destroy Dun Algaz."
			case 8: return "Quell the peasant uprising, build a Castle, and destroy all enemy forces."
			case 13: return "Destroy Blackrock Spire and eradicate enemy forces."
			}
		case 1:
			if mission == 4 { return "Destroy Hillsbrad and the Alliance defenders." }
			if mission == 5 { return "Retake Dun Modr and destroy Tol Barad." }
			if mission == 12 { return "Destroy the Stormreaver clan and the Twilight's Hammer clan." }
			if mission == 13 { return "Destroy Dalaran and the Alliance's defenders." }
			if mission == 14 { return "Destroy all enemy forces." }
		case 2:
			if mission == 2 { return "Destroy all enemy forces. Danath must survive." }
			if mission == 4 { return "Build a Castle and destroy all enemy forces." }
			return "Destroy all enemy forces."
		case 3:
			if mission == 3 { return "Destroy the Thunderlord Clan (Violet) and the Bonechewers (Green)." }
			if mission == 4 { return "Destroy the Humans. Teron must survive." }
			if mission == 6 { return "Destroy everything. Teron must survive." }
		}
	}
	if campaign_objective_is_shipyard_race(campaign, mission) { return "Build three Shipyards and destroy all Orcish Shipyards." }
	if campaign_objective_is_xorc7(campaign, mission) { return "Build five Shipyards and destroy all enemy ships." }
	if campaign_objective_is_xorc11(campaign, mission) { return "Destroy all Mage Towers and all of Dalaran (Violet)." }
	if campaign_objective_is_xorc9(campaign, mission) { return "Slay the Daemon who holds the Jeweled Sceptre." }
	if campaign_objective_is_xorc10(campaign, mission) { return "Destroy the Human settlements, then rescue the Alterac Mage and return him to the Circle of Power." }
	if campaign_objective_is_xorc5(campaign, mission) { return "Capture the Dragon Roost in the mountains; capture as many Dragons as possible." }
	if campaign_objective_is_xorc8(campaign, mission) { return "Destroy Kul Tiras' navy and the Human settlement of Kul Tiras (Green)." }
	if campaign_objective_is_xorc12(campaign, mission) { return "Capture the Dark Portal and destroy all Humans." }
	if campaign_objective_is_orc8_runestone(campaign, mission) { return "Destroy the Human Castle and secure the Runestone." }
	if campaign_objective_is_orc9_build(campaign, mission) { return "Build a Fortress and a Shipyard on the island at the mouth of Tyr's Bay." }
	if campaign_objective_is_orc6_escort(campaign, mission) { return "Escort Cho'gall to the Circle of Power at Grim Batol." }
	if campaign_objective_is_orc7_transports(campaign, mission) { return "Recapture the Orc Transports and destroy Stromgarde." }
	if campaign_objective_is_orc2_rescue(campaign, mission) { return "Rescue Zuljin and return him to the Circle of Power." }
	if campaign_objective_is_human2_rescue(campaign, mission) { return "Rescue a captured Elven Archer and return him to the Circle of Power." }
	if campaign_objective_is_human9_escort(campaign, mission) { return "Escort Uther the Lightbringer to the Circle of Power at Caer Darrow." }
	if campaign_objective_is_human10_transport(campaign, mission) { return "Build a Transport and deliver four Alterac traitors to the Circle of Power at Stratholme." }
	if campaign_objective_is_naval_base_build(campaign, mission) { return "Build a Shipyard and four Oil Platforms." }
	if campaign_objective_is_refinery_destroy(campaign, mission) { return "Destroy five Oil Refineries." }
	if campaign_objective_is_orc10_targets(campaign, mission) { return "Destroy all Oil Platforms and Refineries, and destroy Stratholme." }
	if campaign_objective_is_orc11_stronghold(campaign, mission) { return "Destroy the Elven Stronghold." }
	if campaign_objective_is_human12_targets(campaign, mission) { return "Destroy Orc Transports, all Oil Derricks, and all Shipyards." }
	if campaign_objective_is_great_portal_destroy(campaign, mission) { return "Destroy the Great Portal." }
	return ""
}

campaign_objective_victory_text :: proc(status: Campaign_Objective_Status, campaign, mission: int) -> string {
	if campaign_objective_is_opening_build(campaign, mission) { return fmt.tprintf("Objectives met: %d/4 Farms and %d/1 Barracks.", status.farms, status.barracks) }
	if campaign_objective_is_xorc1(campaign, mission) { return "Objectives met: the Death Knights and their Temple were destroyed; Grommash survived." }
	if campaign_objective_is_xorc2(campaign, mission) { return "Objectives met: the Thunderlords were recruited, the Bonechewers defeated, and Shattered Hand rescued; Dentarg and Kargath survived." }
	if campaign_objective_is_human11_rescue(campaign, mission) { return "Objectives met: all Mages and Peasants were freed, and Alterac was defeated." }
	if campaign == 0 && mission == 5 { return "Objectives met: Tol Barad was reclaimed and Dun Modr was destroyed." }
	if campaign_objective_is_xhuman1(campaign, mission) { return "Objectives met: Turalyon and Danath reached New Stormwind with Alleria." }
	if campaign_objective_is_xhuman10(campaign, mission) { return "Objectives met: the siege was broken and all five Alliance heroes survived." }
	if campaign_objective_requires_danath(campaign, mission) { return "Objectives met: all enemy forces defeated; Danath survived." }
	if campaign_objective_requires_teron(campaign, mission) {
		return "Objectives met: all human forces defeated; Teron survived." if mission == 4 else "Objectives met: all hostile forces defeated; Teron survived."
	}
	if campaign_objective_requires_castle(campaign, mission) { return "Objectives met: Castle built and all enemy forces defeated." }
	if campaign_objective_is_shipyard_race(campaign, mission) { return "Objectives met: three Shipyards built and all Orcish Shipyards destroyed." }
	if campaign_objective_is_xorc7(campaign, mission) { return "Objectives met: five Shipyards built and all enemy ships destroyed." }
	if campaign_objective_is_xorc11(campaign, mission) { return "Objectives met: all Mage Towers and Dalaran's forces were destroyed." }
	if campaign_objective_is_xorc9(campaign, mission) { return "Objectives met: the Daemon holding the Jeweled Sceptre was slain." }
	if campaign_objective_is_xorc10(campaign, mission) { return "Objectives met: the Human settlements were destroyed and the Alterac Mage reached the Circle of Power." }
	if campaign_objective_is_xorc5(campaign, mission) { return fmt.tprintf("Objectives met: the Dragon Roost was captured. Dragons secured: %d.", status.dragons_captured) }
	if campaign_objective_is_xorc8(campaign, mission) { return "Objectives met: Kul Tiras' navy and Green settlement were destroyed." }
	if campaign_objective_is_xorc12(campaign, mission) { return "Objectives met: the Dark Portal was captured and all Humans were destroyed." }
	if campaign_objective_is_orc8_runestone(campaign, mission) { return "Objectives met: the Human Castle was destroyed and the Runestone was secured." }
	if campaign_objective_is_orc9_build(campaign, mission) { return "Objectives met: a Fortress and a second Shipyard were completed." }
	if campaign_objective_is_orc6_escort(campaign, mission) { return "Objectives met: Cho'gall reached the Circle of Power at Grim Batol." }
	if campaign_objective_is_orc7_transports(campaign, mission) { return "Objectives met: both Orc Transports were recaptured and Stromgarde was destroyed." }
	if campaign_objective_is_orc2_rescue(campaign, mission) { return "Objectives met: Zul'jin was rescued and returned to the Circle of Power." }
	if campaign_objective_is_human2_rescue(campaign, mission) { return "Objectives met: an Elven Archer was rescued and returned to the Circle of Power." }
	if campaign_objective_is_human9_escort(campaign, mission) { return "Objectives met: Uther the Lightbringer reached the Circle of Power." }
	if campaign_objective_is_human10_transport(campaign, mission) { return "Objectives met: a Transport delivered four Alterac traitors to Stratholme." }
	if campaign_objective_is_naval_base_build(campaign, mission) { return "Objectives met: one Shipyard and four Oil Platforms were completed." }
	if campaign_objective_is_refinery_destroy(campaign, mission) { return "Objectives met: all five Oil Refineries destroyed." }
	if campaign_objective_is_orc10_targets(campaign, mission) { return "Objectives met: all Oil Platforms and Refineries were destroyed, along with Stratholme." }
	if campaign_objective_is_orc11_stronghold(campaign, mission) { return "Objectives met: the Elven Stronghold was destroyed." }
	if campaign_objective_is_human12_targets(campaign, mission) { return "Objectives met: all Orc Transports, Oil Derricks, and Shipyards destroyed." }
	if campaign_objective_is_great_portal_destroy(campaign, mission) { return "Objectives met: the Great Portal was destroyed." }
	if campaign_objective_is_xhuman3(campaign, mission) { return "Objectives met: all enemy Strongholds and Fortresses were destroyed, and Turalyon reached the Dark Portal." }
	if campaign_objective_is_xhuman6(campaign, mission) { return "Objectives met: Bleeding Hollow was destroyed, and Turalyon and Danath returned to the Circle of Power." }
	if campaign_objective_is_xhuman7(campaign, mission) { return "Objectives met: Deathwing and his Dragon Roost were destroyed; Khadgar, Alleria, and Kurdran survived." }
	if campaign_objective_is_xhuman9(campaign, mission) { return "Objectives met: the Shadowmoon Fortress and Ner'zhul's Mystic Sanctum were destroyed." }
	if campaign_objective_is_xhuman11(campaign, mission) { return "Objectives met: all enemy forces were defeated; Alleria, Khadgar, and Turalyon survived." }
	if campaign_objective_is_xhuman12(campaign, mission) { return "Objectives met: Khadgar destroyed the Dark Portal and survived." }
	if campaign == 1 && mission == 12 { return "Objectives met: the Stormreaver and Twilight's Hammer clans were destroyed." }
	if campaign == 1 && mission == 5 { return "Objectives met: Dun Modr was retaken and Tol Barad was destroyed." }
	if campaign == 1 && mission == 13 { return "Objectives met: Dalaran and the Alliance's defenders were destroyed." }
	if campaign == 3 && mission == 3 { return "Objectives met: both Orc clans were destroyed." }
	if campaign_objective_is_elimination(campaign, mission) { return "Objectives met: all hostile forces defeated." }
	return "Mission objectives met."
}

campaign_objective_defeat_text :: proc(status: Campaign_Objective_Status, campaign, mission: int) -> string {
	if campaign_objective_is_xhuman1(campaign, mission) && !status.danath_alive { return "Danath was lost." }
	if campaign_objective_is_xhuman1(campaign, mission) && !status.turalyon_alive { return "Turalyon was lost." }
	if campaign_objective_is_xhuman1(campaign, mission) && !status.alleria_alive { return "Alleria was lost." }
	if campaign_objective_is_xhuman3(campaign, mission) && !status.turalyon_alive { return "Turalyon was lost before reaching the Dark Portal." }
	if campaign_objective_is_xhuman6(campaign, mission) && !status.turalyon_alive { return "Turalyon was lost before returning to the Circle of Power." }
	if campaign_objective_is_xhuman6(campaign, mission) && !status.danath_alive { return "Danath was lost before returning to the Circle of Power." }
	if campaign_objective_is_xhuman7(campaign, mission) && !status.khadgar_alive { return "Khadgar was lost." }
	if campaign_objective_is_xhuman7(campaign, mission) && !status.alleria_alive { return "Alleria was lost." }
	if campaign_objective_is_xhuman7(campaign, mission) && !status.kurdran_alive { return "Kurdran was lost." }
	if campaign_objective_is_xhuman11(campaign, mission) && !status.alleria_alive { return "Alleria was lost." }
	if campaign_objective_is_xhuman11(campaign, mission) && !status.khadgar_alive { return "Khadgar was lost." }
	if campaign_objective_is_xhuman11(campaign, mission) && !status.turalyon_alive { return "Turalyon was lost." }
	if campaign_objective_is_xhuman12(campaign, mission) && !status.khadgar_alive { return "Khadgar was lost before destroying the Dark Portal." }
	if campaign_objective_is_xhuman10(campaign, mission) && !status.alleria_alive { return "Alleria was lost during the siege." }
	if campaign_objective_is_xhuman10(campaign, mission) && !status.khadgar_alive { return "Khadgar was lost during the siege." }
	if campaign_objective_is_xhuman10(campaign, mission) && !status.kurdran_alive { return "Kurdran was lost during the siege." }
	if campaign_objective_is_xhuman10(campaign, mission) && !status.turalyon_alive { return "Turalyon was lost during the siege." }
	if campaign_objective_is_xhuman10(campaign, mission) && !status.danath_alive { return "Danath was lost during the siege." }
	if campaign_objective_is_human11_rescue(campaign, mission) && status.rescue_targets_lost > 0 { return "A Mage or Peasant was lost before being freed." }
	if campaign_objective_is_human2_rescue(campaign, mission) && !status.elven_archer_alive { return "The captured Elven Archer was lost." }
	if campaign_objective_is_human9_escort(campaign, mission) && !status.uther_alive { return "Uther the Lightbringer was lost." }
	if campaign_objective_is_orc2_rescue(campaign, mission) && !status.zuljin_alive { return "Zul'jin was lost." }
	if campaign_objective_is_xorc10(campaign, mission) && !status.alterac_mage_alive { return "The Alterac Mage was lost." }
	if campaign_objective_is_xorc5(campaign, mission) && !status.dragon_roost_alive { return "The Dragon Roost was destroyed before it could be captured." }
	if campaign_objective_is_xorc2(campaign, mission) && !status.dentarg_alive { return "Dentarg was lost." }
	if campaign_objective_is_xorc2(campaign, mission) && !status.kargath_alive { return "Kargath Bladefist was lost." }
	if campaign_objective_is_orc6_escort(campaign, mission) && !status.chogall_alive { return "Cho'gall was lost." }
	if campaign_objective_requires_danath(campaign, mission) && !status.danath_alive { return "Danath was lost." }
	if campaign_objective_requires_teron(campaign, mission) && !status.teron_alive { return "Teron Gorefiend was lost." }
	if campaign_objective_is_xorc1(campaign, mission) && !status.grommash_alive { return "Grommash Hellscream was lost." }
	return "All of your forces have been lost."
}

campaign_objective_status :: proc(world: ^Pud, alive: []bool, construction: []Construction_State, hostile_players: [16]bool, campaign, mission, local_player: int) -> Campaign_Objective_Status {
	status: Campaign_Objective_Status
	if !campaign_objectives_supported(campaign, mission) { return status }
	if campaign_objective_is_opening_build(campaign, mission) {
		farm_kind := u8(58) if campaign == 0 else u8(59)
		barracks_kind := u8(60) if campaign == 0 else u8(61)
		for unit, index in world.units {
			if index >= len(alive) || !alive[index] || int(unit.owner) != local_player { continue }
			status.living_units += 1
			is_complete := index >= len(construction) || !construction[index].active || construction[index].complete
			if !is_complete { continue }
			if unit.kind == farm_kind { status.farms += 1 }
			if unit.kind == barracks_kind { status.barracks += 1 }
		}
	} else if campaign_objective_is_elimination(campaign, mission) || campaign_objective_is_shipyard_race(campaign, mission) || campaign_objective_is_refinery_destroy(campaign, mission) || campaign_objective_is_orc10_targets(campaign, mission) || campaign_objective_is_orc11_stronghold(campaign, mission) || campaign_objective_is_orc8_runestone(campaign, mission) || campaign_objective_is_orc9_build(campaign, mission) || campaign_objective_is_orc6_escort(campaign, mission) || campaign_objective_is_orc7_transports(campaign, mission) || campaign_objective_is_orc2_rescue(campaign, mission) || campaign_objective_is_human2_rescue(campaign, mission) || campaign_objective_is_human9_escort(campaign, mission) || campaign_objective_is_human10_transport(campaign, mission) || campaign_objective_is_human11_rescue(campaign, mission) || campaign_objective_is_xhuman1(campaign, mission) || campaign_objective_is_xhuman3(campaign, mission) || campaign_objective_is_xhuman6(campaign, mission) || campaign_objective_is_xhuman7(campaign, mission) || campaign_objective_is_xhuman9(campaign, mission) || campaign_objective_is_xhuman11(campaign, mission) || campaign_objective_is_xhuman12(campaign, mission) || campaign_objective_is_naval_base_build(campaign, mission) || campaign_objective_is_human12_targets(campaign, mission) || campaign_objective_is_great_portal_destroy(campaign, mission) || campaign_objective_is_xorc1(campaign, mission) || campaign_objective_is_xorc2(campaign, mission) || campaign_objective_is_xorc7(campaign, mission) || campaign_objective_is_xorc11(campaign, mission) || campaign_objective_is_xorc9(campaign, mission) || campaign_objective_is_xorc8(campaign, mission) || campaign_objective_is_xorc10(campaign, mission) || campaign_objective_is_xorc5(campaign, mission) || campaign_objective_is_xorc12(campaign, mission) {
		for unit, index in world.units {
			if index >= len(alive) { continue }
			if campaign_objective_is_human11_rescue(campaign, mission) && (unit.owner == 3 || int(unit.owner) == local_player) {
				if unit.kind == 10 { status.mages_to_rescue += 1 }
				if unit.kind == 2 { status.peasants_to_rescue += 1 }
				if !alive[index] { status.rescue_targets_lost += 1 }
				else if int(unit.owner) == local_player {
					if unit.kind == 10 { status.mages_rescued += 1 }
					if unit.kind == 2 { status.peasants_rescued += 1 }
				}
			}
			if !alive[index] { continue }
			if int(unit.owner) == local_player { status.living_units += 1 }
			if campaign_objective_is_xorc2(campaign, mission) {
				if unit.kind == 23 && (unit.owner == 1 || int(unit.owner) == local_player) { status.dentarg_alive = true }
				if unit.kind == 47 && (unit.owner == 6 || int(unit.owner) == local_player) {
					status.kargath_alive = true
					if int(unit.owner) == local_player { status.shattered_hand_rescued = true }
				}
				if unit.owner == 3 { status.thunderlords_remaining += 1 }
				if unit.owner == 6 { status.shattered_hand_remaining += 1 }
				if campaign_xorc2_thunderlord_hall(unit) && int(unit.owner) == local_player { status.thunderlords_recruited = true }
			}
			if campaign_objective_is_xhuman1(campaign, mission) {
				if unit.kind == 46 && (unit.owner == 0 || int(unit.owner) == local_player) {
					status.danath_alive = true
					if int(unit.owner) == local_player { status.danath_rescued = true }
				}
				if unit.kind == 44 && (unit.owner == 0 || int(unit.owner) == local_player) {
					status.turalyon_alive = true
					if int(unit.owner) == local_player { status.turalyon_rescued = true }
				}
				if unit.kind == 20 && (unit.owner == 0 || int(unit.owner) == local_player) { status.alleria_alive = true }
			}
			if campaign_objective_is_xhuman3(campaign, mission) && unit.kind == 44 && unit.owner == 6 {
				status.turalyon_alive = true
			}
			if campaign_objective_is_xhuman6(campaign, mission) && unit.owner == 6 {
				if unit.kind == 44 { status.turalyon_alive = true }
				if unit.kind == 46 { status.danath_alive = true }
			}
			if campaign_objective_is_xhuman7(campaign, mission) {
				if unit.owner == 5 && unit.kind == 35 { status.deathwing_alive = true }
				if unit.owner == 5 && unit.kind == 71 { status.deathwing_lair_alive = true }
				if unit.owner == 4 && unit.kind == 20 { status.alleria_alive = true }
				if unit.owner == 4 && unit.kind == 22 { status.kurdran_alive = true }
				if unit.owner == 4 && unit.kind == 24 { status.khadgar_alive = true }
			}
			if campaign_objective_is_xhuman9(campaign, mission) && unit.owner == 5 {
				// 2XHUM09.PUD identifies the named targets by their unique Black
				// Fortress and Altar of Storms. The two nearby Temples are guards.
				if unit.kind == 91 { status.shadowmoon_fortresses += 1 }
				if unit.kind == 63 { status.mystic_sanctums += 1 }
			}
			if campaign_objective_is_xhuman10(campaign, mission) && (unit.owner == 0 || int(unit.owner) == local_player) {
				// 2XHUM10.PUD puts all five protected heroes in neutral slot 0.
				if unit.kind == 20 { status.alleria_alive = true }
				if unit.kind == 22 { status.kurdran_alive = true }
				if unit.kind == 24 { status.khadgar_alive = true }
				if unit.kind == 44 { status.turalyon_alive = true }
				if unit.kind == 46 { status.danath_alive = true }
			}
			if campaign_objective_is_xhuman11(campaign, mission) && unit.owner == 0 {
				// 2XHUM11.PUD places its three protected campaign heroes in allied slot 0.
				if unit.kind == 20 { status.alleria_alive = true }
				if unit.kind == 24 { status.khadgar_alive = true }
				if unit.kind == 44 { status.turalyon_alive = true }
			}
			if campaign_objective_is_xorc10(campaign, mission) && unit.kind == 10 && (unit.owner == 4 || int(unit.owner) == local_player) {
				status.alterac_mage_alive = true
				if int(unit.owner) == local_player { status.alterac_mage_rescued = true }
			}
			if campaign_objective_is_xorc5(campaign, mission) {
				if unit.kind == 43 && unit.owner == 2 { status.dragons_remaining += 1 }
				if unit.kind == 43 && int(unit.owner) == local_player { status.dragons_captured += 1 }
				if unit.kind == 71 && (unit.owner == 2 || int(unit.owner) == local_player) {
					status.dragon_roost_alive = true
					if int(unit.owner) == local_player { status.dragon_roost_captured = true }
				}
			}
			if campaign_objective_is_xhuman12(campaign, mission) {
				if unit.owner == 4 && unit.kind == 24 { status.khadgar_alive = true }
				if unit.owner == 15 && unit.kind == 101 { status.dark_portal_alive = true }
			}
			if unit.owner < 16 && hostile_players[unit.owner] {
				status.hostile_units += 1
				if campaign == 0 && mission == 5 {
					if unit.owner == 0 { status.tol_barad_forces += 1 }
					if unit.owner == 5 { status.dun_modr_forces += 1 }
				}
				if campaign_objective_is_xhuman3(campaign, mission) {
					if unit.kind == 89 { status.hostile_strongholds += 1 }
					if unit.kind == 91 { status.hostile_fortresses += 1 }
				}
				if campaign_objective_is_xhuman6(campaign, mission) && unit.owner == 4 { status.bleeding_hollow_units += 1 }
			}
			if campaign_objective_is_shipyard_race(campaign, mission) {
				complete := index >= len(construction) || !construction[index].active || construction[index].complete
				if int(unit.owner) == local_player && unit.kind == 72 && complete { status.shipyards += 1 }
				if unit.owner < 16 && hostile_players[unit.owner] && unit.kind == 73 { status.hostile_shipyards += 1 }
			}
			if campaign_objective_is_xorc7(campaign, mission) {
				complete := index >= len(construction) || !construction[index].active || construction[index].complete
				if int(unit.owner) == local_player && unit.kind == 73 && complete { status.shipyards += 1 }
				if unit.owner < 16 && hostile_players[unit.owner] && campaign_unit_is_ship(unit.kind) { status.hostile_ships += 1 }
			}
			if campaign_objective_is_xorc11(campaign, mission) {
				// The installed map assigns Dalaran (Violet) to player slot 3.
				if int(unit.owner) == 3 { status.dalaran_units += 1 }
				if unit.owner < 16 && hostile_players[unit.owner] && unit.kind == 80 { status.hostile_mage_towers += 1 }
			}
			// 2XORC09.PUD contains a single hostile kind-56 Daemon carrying
			// the Jeweled Sceptre objective.
			if campaign_objective_is_xorc9(campaign, mission) && unit.kind == 56 && unit.owner == 1 {
				status.daemon_alive = true
			}
			if campaign_objective_is_xorc8(campaign, mission) && int(unit.owner) == 2 {
				status.kul_tiras_units += 1
				if campaign_unit_is_ship(unit.kind) { status.kul_tiras_ships += 1 }
			}
			if campaign_objective_is_xorc12(campaign, mission) && unit.kind == 101 && int(unit.owner) == local_player {
				status.dark_portal_captured = true
			}
			if campaign_objective_is_refinery_destroy(campaign, mission) && unit.owner < 16 && hostile_players[unit.owner] && unit.kind == 85 {
				status.hostile_refineries += 1
			}
			if campaign_objective_is_orc10_targets(campaign, mission) && unit.owner == 1 {
				// ORC10.PUD assigns Stratholme's objectives to player 1: six
				// Human Oil Platforms (86), a Refinery (84), and its Castle (90).
				if unit.kind == 86 { status.hostile_oil_platforms += 1 }
				if unit.kind == 84 { status.hostile_refineries += 1 }
				if unit.kind == 90 { status.hostile_castles += 1 }
			}
			if campaign_objective_is_orc11_stronghold(campaign, mission) && unit.owner == 1 && unit.kind == 90 {
				// ORC11.PUD's unique Elven Stronghold is the player-1 Castle.
				status.hostile_castles += 1
			}
			if campaign_objective_is_orc8_runestone(campaign, mission) {
				// ORC08.PUD's Human Castle is owned by slot 1; its unique Runestone
				// is the neutral kind-102 object in slot 7.
				if unit.kind == 90 && unit.owner == 1 { status.hostile_castles += 1 }
				if unit.kind == 102 && int(unit.owner) == local_player { status.runestone_captured = true }
			}
			if campaign_objective_is_orc9_build(campaign, mission) {
				// ORC09.PUD starts with one Orc Shipyard; this briefing calls for
				// another Shipyard and a new Blackrock Fortress (kind 91).
				complete := index >= len(construction) || !construction[index].active || construction[index].complete
				if int(unit.owner) == local_player && complete {
					if unit.kind == 73 { status.shipyards += 1 }
					if unit.kind == 91 { status.fortresses += 1 }
				}
			}
			if campaign_objective_is_naval_base_build(campaign, mission) {
				shipyard_kind := u8(72) if campaign == 0 else u8(73)
				platform_kind := u8(86) if campaign == 0 else u8(87)
				complete := index >= len(construction) || !construction[index].active || construction[index].complete
				if int(unit.owner) == local_player && complete {
					if unit.kind == shipyard_kind { status.shipyards += 1 }
					if unit.kind == platform_kind { status.oil_platforms += 1 }
				}
			}
			if campaign_objective_is_human10_transport(campaign, mission) {
				if int(unit.owner) == local_player && unit.kind == 28 { status.transports_built += 1 }
				if campaign_human10_traitor_target(unit) { status.traitors_available += 1 }
			}
			if campaign_objective_is_orc6_escort(campaign, mission) && unit.kind == 49 && unit.owner == 3 {
				// ORC06.PUD places Cho'gall as the unique kind-49 neutral Ogre.
				status.chogall_alive = true
			}
			if campaign_objective_is_orc7_transports(campaign, mission) && campaign_orc7_transport_target(unit) && int(unit.owner) == local_player {
				status.recaptured_transports += 1
			}
			if campaign_objective_is_orc2_rescue(campaign, mission) && unit.kind == 53 && (unit.owner == 2 || int(unit.owner) == local_player) {
				status.zuljin_alive = true
				if int(unit.owner) == local_player { status.zuljin_rescued = true }
			}
			if campaign_objective_is_human2_rescue(campaign, mission) && campaign_human2_prisoner_target(unit) && (unit.owner == 6 || int(unit.owner) == local_player) {
				status.elven_archer_alive = true
				if int(unit.owner) == local_player { status.elven_archer_rescued = true }
			}
			if campaign_objective_is_human9_escort(campaign, mission) && unit.kind == 52 && (unit.owner == 3 || int(unit.owner) == local_player) {
				status.uther_alive = true
				if int(unit.owner) == local_player { status.uther_rescued = true }
			}
			if campaign_objective_is_human12_targets(campaign, mission) && unit.owner < 16 && hostile_players[unit.owner] {
				// HUMAN12.PUD's hostile objectives use Orc transport 29,
				// Oil Platform 87, and Orc Shipyard 73.
				if unit.kind == 29 { status.hostile_transports += 1 }
				if unit.kind == 87 { status.hostile_derricks += 1 }
				if unit.kind == 73 { status.hostile_shipyards += 1 }
			}
			// HUMAN14.PUD places the Great Portal as the unique kind-101
			// gate owned by neutral slot 15.
			if campaign_objective_is_great_portal_destroy(campaign, mission) && unit.kind == 101 && unit.owner == 15 {
				status.great_portal_alive = true
			}
			// 2XORC01.PUD uses kind 11 for the Death Knights, kind 81 for
			// their Temple, and the unique kind-25 hero for Grommash.
			if campaign_objective_is_xorc1(campaign, mission) {
				if unit.kind == 25 { status.grommash_alive = true }
				if unit.owner < 16 && hostile_players[unit.owner] {
					if unit.kind == 11 { status.death_knights += 1 }
					if unit.kind == 81 { status.death_knight_temple_alive = true }
				}
			}
			// XHuman mission 2's PUD places Danath as the unique kind-46 unit
			// owned by slot 4. Keep his survival separate from local-player units.
			if campaign_objective_requires_danath(campaign, mission) && unit.kind == 46 && unit.owner == 4 {
				status.danath_alive = true
			}
			// 2XORC04.PUD and 2XORC06.PUD place Teron as kind 21 in slot 7.
			if campaign_objective_requires_teron(campaign, mission) && unit.kind == 21 && unit.owner == 7 {
				status.teron_alive = true
			}
			if campaign_objective_requires_castle(campaign, mission) && int(unit.owner) == local_player && unit.kind == 90 {
				complete := index >= len(construction) || !construction[index].active || construction[index].complete
				if complete { status.castles += 1 }
			}
		}
	}
	if status.living_units == 0 || (campaign_objective_requires_danath(campaign, mission) && !status.danath_alive) || (campaign_objective_requires_teron(campaign, mission) && !status.teron_alive) || (campaign_objective_is_xorc1(campaign, mission) && !status.grommash_alive) || (campaign_objective_is_xorc2(campaign, mission) && (!status.dentarg_alive || !status.kargath_alive)) || (campaign_objective_is_human11_rescue(campaign, mission) && status.rescue_targets_lost > 0) || (campaign_objective_is_xhuman1(campaign, mission) && (!status.danath_alive || !status.turalyon_alive || !status.alleria_alive)) || (campaign_objective_is_xhuman3(campaign, mission) && !status.turalyon_alive) || (campaign_objective_is_xhuman6(campaign, mission) && (!status.turalyon_alive || !status.danath_alive)) || (campaign_objective_is_xhuman7(campaign, mission) && (!status.khadgar_alive || !status.alleria_alive || !status.kurdran_alive)) || (campaign_objective_is_xhuman11(campaign, mission) && (!status.alleria_alive || !status.khadgar_alive || !status.turalyon_alive)) || (campaign_objective_is_xhuman10(campaign, mission) && (!status.alleria_alive || !status.khadgar_alive || !status.kurdran_alive || !status.turalyon_alive || !status.danath_alive)) || (campaign_objective_is_xhuman12(campaign, mission) && !status.khadgar_alive) || (campaign_objective_is_xorc10(campaign, mission) && !status.alterac_mage_alive) || (campaign_objective_is_xorc5(campaign, mission) && !status.dragon_roost_alive) { status.result = .DEFEAT }
	else if campaign_objective_is_opening_build(campaign, mission) && status.farms >= 4 && status.barracks >= 1 { status.result = .VICTORY }
	else if campaign_objective_is_xorc1(campaign, mission) && status.death_knights == 0 && !status.death_knight_temple_alive { status.result = .VICTORY }
	else if campaign_objective_is_xorc2(campaign, mission) && status.hostile_units == 0 && status.thunderlords_recruited && status.shattered_hand_rescued { status.result = .VICTORY }
	else if campaign_objective_is_xhuman7(campaign, mission) && !status.deathwing_alive && !status.deathwing_lair_alive { status.result = .VICTORY }
	else if campaign_objective_is_xhuman9(campaign, mission) && status.shadowmoon_fortresses == 0 && status.mystic_sanctums == 0 { status.result = .VICTORY }
	else if campaign_objective_is_xhuman11(campaign, mission) && status.hostile_units == 0 { status.result = .VICTORY }
	else if campaign_objective_is_xhuman12(campaign, mission) && !status.dark_portal_alive { status.result = .VICTORY }
	else if campaign_objective_is_xorc5(campaign, mission) && status.dragon_roost_captured { status.result = .VICTORY }
	else if campaign_objective_is_shipyard_race(campaign, mission) && status.shipyards >= 3 && status.hostile_shipyards == 0 { status.result = .VICTORY }
	else if campaign_objective_is_xorc7(campaign, mission) && status.shipyards >= 5 && status.hostile_ships == 0 { status.result = .VICTORY }
	else if campaign_objective_is_xorc11(campaign, mission) && status.hostile_mage_towers == 0 && status.dalaran_units == 0 { status.result = .VICTORY }
	else if campaign_objective_is_xorc9(campaign, mission) && !status.daemon_alive { status.result = .VICTORY }
	else if campaign_objective_is_xorc8(campaign, mission) && status.kul_tiras_units == 0 && status.kul_tiras_ships == 0 { status.result = .VICTORY }
	else if campaign_objective_is_xorc12(campaign, mission) && status.dark_portal_captured && status.hostile_units == 0 { status.result = .VICTORY }
	else if campaign_objective_is_orc8_runestone(campaign, mission) && status.hostile_castles == 0 && status.runestone_captured { status.result = .VICTORY }
	else if campaign_objective_is_orc9_build(campaign, mission) && status.fortresses > 0 && status.shipyards >= 2 { status.result = .VICTORY }
	else if campaign_objective_is_orc6_escort(campaign, mission) && !status.chogall_alive { status.result = .DEFEAT }
	else if campaign_objective_is_orc7_transports(campaign, mission) && status.hostile_units == 0 && status.recaptured_transports >= 2 { status.result = .VICTORY }
	else if campaign_objective_is_orc2_rescue(campaign, mission) && !status.zuljin_alive { status.result = .DEFEAT }
	else if campaign_objective_is_human2_rescue(campaign, mission) && !status.elven_archer_alive { status.result = .DEFEAT }
	else if campaign_objective_is_human9_escort(campaign, mission) && !status.uther_alive { status.result = .DEFEAT }
	else if campaign_objective_is_naval_base_build(campaign, mission) && status.shipyards > 0 && status.oil_platforms >= 4 { status.result = .VICTORY }
	else if campaign_objective_is_refinery_destroy(campaign, mission) && status.hostile_refineries == 0 { status.result = .VICTORY }
	else if campaign_objective_is_orc10_targets(campaign, mission) && status.hostile_oil_platforms == 0 && status.hostile_refineries == 0 && status.hostile_castles == 0 { status.result = .VICTORY }
	else if campaign_objective_is_orc11_stronghold(campaign, mission) && status.hostile_castles == 0 { status.result = .VICTORY }
	else if campaign_objective_is_human12_targets(campaign, mission) && status.hostile_transports == 0 && status.hostile_derricks == 0 && status.hostile_shipyards == 0 { status.result = .VICTORY }
	else if campaign_objective_is_great_portal_destroy(campaign, mission) && !status.great_portal_alive { status.result = .VICTORY }
	else if campaign_objective_is_human11_rescue(campaign, mission) && status.hostile_units == 0 && status.mages_rescued == status.mages_to_rescue && status.peasants_rescued == status.peasants_to_rescue { status.result = .VICTORY }
	else if campaign == 0 && mission == 5 && status.hostile_units == 0 && status.tol_barad_forces == 0 && status.dun_modr_forces == 0 { status.result = .VICTORY }
	else if campaign_objective_is_elimination(campaign, mission) && status.hostile_units == 0 && (!campaign_objective_requires_castle(campaign, mission) || status.castles > 0) { status.result = .VICTORY }
	return status
}

campaign_objective_status_with_motions :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, construction: []Construction_State, motions: []Native_Motion, hostile_players: [16]bool, campaign, mission, local_player: int) -> Campaign_Objective_Status {
	status := campaign_objective_status(world, alive, construction, hostile_players, campaign, mission, local_player)
	if status.result != .NONE { return status }
	if campaign_objective_is_xhuman3(campaign, mission) {
		turalyon_index, portal_index := -1, -1
		for unit, index in world.units {
			if index >= len(alive) || !alive[index] { continue }
			if unit.kind == 44 && unit.owner == 6 { turalyon_index = index }
			if unit.kind == 101 && unit.owner == 15 { portal_index = index }
		}
		if turalyon_index >= 0 && portal_index >= 0 && turalyon_index < len(motions) && portal_index < len(motions) {
			status.turalyon_at_portal = unit_tiles_adjacent(assets, world.units[turalyon_index], motions[turalyon_index], world.units[portal_index], motions[portal_index])
		}
		if status.turalyon_at_portal && status.hostile_strongholds == 0 && status.hostile_fortresses == 0 { status.result = .VICTORY }
		return status
	}
	if campaign_objective_is_xhuman6(campaign, mission) {
		turalyon_index, danath_index, circle_index := -1, -1, -1
		for unit, index in world.units {
			if index >= len(alive) || !alive[index] { continue }
			if unit.owner == 6 && unit.kind == 44 { turalyon_index = index }
			if unit.owner == 6 && unit.kind == 46 { danath_index = index }
			if unit.kind == 100 && unit.owner == 15 { circle_index = index }
		}
		if turalyon_index >= 0 && danath_index >= 0 && circle_index >= 0 && turalyon_index < len(motions) && danath_index < len(motions) && circle_index < len(motions) {
			status.turalyon_at_circle = unit_tiles_adjacent(assets, world.units[turalyon_index], motions[turalyon_index], world.units[circle_index], motions[circle_index])
			status.danath_at_circle = unit_tiles_adjacent(assets, world.units[danath_index], motions[danath_index], world.units[circle_index], motions[circle_index])
		}
		if status.bleeding_hollow_units == 0 && status.turalyon_at_circle && status.danath_at_circle { status.result = .VICTORY }
		return status
	}
	if campaign_objective_is_xhuman1(campaign, mission) {
			danath_index, turalyon_index, alleria_index, circle_index := -1, -1, -1, -1
		for unit, index in world.units {
			if index >= len(alive) || !alive[index] { continue }
			if unit.kind == 46 && (unit.owner == 0 || int(unit.owner) == local_player) { danath_index = index }
			if unit.kind == 44 && (unit.owner == 0 || int(unit.owner) == local_player) { turalyon_index = index }
			if unit.kind == 20 && (unit.owner == 0 || int(unit.owner) == local_player) { alleria_index = index }
			if unit.kind == 100 && unit.owner == 15 { circle_index = index }
		}
		if circle_index >= 0 && circle_index < len(motions) {
			if danath_index >= 0 && danath_index < len(motions) {
				status.danath_at_circle = unit_tiles_adjacent(assets, world.units[danath_index], motions[danath_index], world.units[circle_index], motions[circle_index])
			}
			if turalyon_index >= 0 && turalyon_index < len(motions) {
				status.turalyon_at_circle = unit_tiles_adjacent(assets, world.units[turalyon_index], motions[turalyon_index], world.units[circle_index], motions[circle_index])
			}
			if alleria_index >= 0 && alleria_index < len(motions) {
				status.alleria_at_circle = unit_tiles_adjacent(assets, world.units[alleria_index], motions[alleria_index], world.units[circle_index], motions[circle_index])
			}
		}
		if status.danath_rescued && status.turalyon_rescued && status.danath_at_circle && status.turalyon_at_circle && status.alleria_at_circle { status.result = .VICTORY }
		return status
	}
	if !campaign_objective_is_orc6_escort(campaign, mission) && !campaign_objective_is_orc2_rescue(campaign, mission) && !campaign_objective_is_human2_rescue(campaign, mission) && !campaign_objective_is_human9_escort(campaign, mission) && !campaign_objective_is_xorc10(campaign, mission) { return status }
	character_index, circle_index := -1, -1
	for unit, index in world.units {
		if index >= len(alive) || !alive[index] { continue }
		if campaign_objective_is_orc6_escort(campaign, mission) && unit.kind == 49 && unit.owner == 3 { character_index = index }
		if campaign_objective_is_orc2_rescue(campaign, mission) && unit.kind == 53 && int(unit.owner) == local_player { character_index = index }
		if campaign_objective_is_human2_rescue(campaign, mission) && campaign_human2_prisoner_target(unit) && int(unit.owner) == local_player { character_index = index }
		if campaign_objective_is_human9_escort(campaign, mission) && unit.kind == 52 && int(unit.owner) == local_player { character_index = index }
		if campaign_objective_is_xorc10(campaign, mission) && unit.kind == 10 && int(unit.owner) == local_player { character_index = index }
		if unit.kind == 100 && unit.owner == 15 { circle_index = index }
	}
	if character_index >= 0 && circle_index >= 0 && character_index < len(motions) && circle_index < len(motions) {
		at_circle := unit_tiles_adjacent(assets, world.units[character_index], motions[character_index], world.units[circle_index], motions[circle_index])
		if campaign_objective_is_orc6_escort(campaign, mission) {
			status.chogall_at_circle = at_circle
		} else if campaign_objective_is_orc2_rescue(campaign, mission) {
			status.zuljin_at_circle = at_circle
		} else if campaign_objective_is_human2_rescue(campaign, mission) {
			status.elven_archer_at_circle = at_circle
		} else if campaign_objective_is_xorc10(campaign, mission) {
			status.alterac_mage_at_circle = at_circle
		} else {
			status.uther_at_circle = at_circle
		}
		if at_circle && (campaign_objective_is_orc6_escort(campaign, mission) || status.zuljin_rescued || status.elven_archer_rescued || status.uther_rescued || campaign_objective_is_xorc10(campaign, mission) && status.alterac_mage_rescued && status.hostile_units == 0) { status.result = .VICTORY }
	}
	return status
}

campaign_objective_status_with_transport_cargo :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, construction: []Construction_State, motions: []Native_Motion, hostile_players: [16]bool, passenger_carriers: []int, passenger_delivered: []bool, campaign, mission, local_player: int,harvest:[]Harvest_Order=nil) -> Campaign_Objective_Status {
    present:=make([]bool,len(alive),context.temp_allocator);copy(present,alive)
    for _,i in present {if harvest_mine_contained(world,harvest,i) || harvest_depot_contained(world,harvest,i) || harvest_oil_contained(world,harvest,i) {present[i]=true}}
	status := campaign_objective_status_with_motions(world, assets, present, construction, motions, hostile_players, campaign, mission, local_player)
	if !campaign_objective_is_human10_transport(campaign, mission) || status.result != .NONE { return status }
	status.traitors_delivered, status.traitors_available = 0, 0
	for delivered in passenger_delivered { if delivered { status.traitors_delivered += 1 } }
	for unit, index in world.units {
		if !campaign_human10_traitor_target(unit) { continue }
		if index < len(passenger_delivered) && passenger_delivered[index] { continue }
		carrier := -1
		if index < len(passenger_carriers) { carrier = passenger_carriers[index] }
		if carrier >= 0 {
			if carrier < len(alive) && alive[carrier] { status.traitors_available += 1 }
		} else if index < len(alive) && alive[index] && unit.owner == 4 {
			status.traitors_available += 1
		}
	}
	if status.transports_built > 0 && status.traitors_delivered >= 4 { status.result = .VICTORY }
	else if status.traitors_available + status.traitors_delivered < 4 { status.result = .DEFEAT }
	return status
}

campaign_return_to_menu :: proc(data_dir: string) -> bool {
 arena_return_menu=true
 return true
}

verify_campaign_logic :: proc() -> bool {
	world: Pud
	world.units = make([]Placed_Unit, 5)
	world.units[0] = Placed_Unit{kind=2, owner=1}
	world.units[1] = Placed_Unit{kind=58, owner=1}
	world.units[2] = Placed_Unit{kind=58, owner=1}
	world.units[3] = Placed_Unit{kind=58, owner=1}
	world.units[4] = Placed_Unit{kind=60, owner=1}
	defer delete(world.units)
	alive := make([]bool, len(world.units))
	construction := make([]Construction_State, len(world.units))
	defer delete(alive)
	defer delete(construction)
	for &flag in alive { flag = true }
	no_hostiles: [16]bool
	status := campaign_objective_status(&world, alive, construction, no_hostiles, 0, 1, 1)
	if status.result != .NONE || status.farms != 3 || status.barracks != 1 { fmt.println("Human opening mission objective baseline failed:", status); return false }
	world.units = append_value(Placed_Unit, world.units, Placed_Unit{kind=58, owner=1})
	alive = append_value(bool, alive, true)
	construction = append_value(Construction_State, construction, Construction_State{active=true})
	status = campaign_objective_status(&world, alive, construction, no_hostiles, 0, 1, 1)
	if status.result != .NONE || status.farms != 3 { fmt.println("Incomplete Farm incorrectly counted toward victory:", status); return false }
	construction[len(construction)-1].complete = true
	status = campaign_objective_status(&world, alive, construction, no_hostiles, 0, 1, 1)
	if status.result != .VICTORY || status.farms != 4 { fmt.println("Completed objective did not produce victory:", status); return false }
	for &flag in alive { flag = false }
	status = campaign_objective_status(&world, alive, construction, no_hostiles, 0, 1, 1)
	if status.result != .DEFEAT { fmt.println("Elimination did not produce defeat:", status); return false }
	orc_world: Pud
	orc_world.units = make([]Placed_Unit, 5)
	orc_world.units[0] = Placed_Unit{kind=3, owner=0}
	orc_world.units[1] = Placed_Unit{kind=59, owner=0}
	orc_world.units[2] = Placed_Unit{kind=59, owner=0}
	orc_world.units[3] = Placed_Unit{kind=59, owner=0}
	orc_world.units[4] = Placed_Unit{kind=61, owner=0}
	defer delete(orc_world.units)
	orc_alive := make([]bool, len(orc_world.units))
	orc_construction := make([]Construction_State, len(orc_world.units))
	defer delete(orc_alive)
	defer delete(orc_construction)
	for &flag in orc_alive { flag = true }
	orc_status := campaign_objective_status(&orc_world, orc_alive, orc_construction, no_hostiles, 1, 1, 0)
	if orc_status.result != .NONE || orc_status.farms != 3 || orc_status.barracks != 1 { fmt.println("Orc opening mission objective baseline failed:", orc_status); return false }
	orc_world.units = append_value(Placed_Unit, orc_world.units, Placed_Unit{kind=59, owner=0})
	orc_alive = append_value(bool, orc_alive, true)
	orc_construction = append_value(Construction_State, orc_construction, Construction_State{complete=true})
	orc_status = campaign_objective_status(&orc_world, orc_alive, orc_construction, no_hostiles, 1, 1, 0)
	if orc_status.result != .VICTORY || orc_status.farms != 4 { fmt.println("Orc opening mission victory check failed:", orc_status); return false }

	// Destruction missions complete only after every living unit owned by a
	// scenario AI opponent is gone, while the local force still has survivors.
	destroy_world: Pud
	destroy_world.units = make([]Placed_Unit, 5)
	destroy_world.units[0] = Placed_Unit{kind=2, owner=1}
	destroy_world.units[1] = Placed_Unit{kind=3, owner=0}
	destroy_world.units[2] = Placed_Unit{kind=58, owner=0}
	destroy_world.units[3] = Placed_Unit{kind=58, owner=2}
	destroy_world.units[4] = Placed_Unit{kind=100, owner=15}
	defer delete(destroy_world.units)
	destroy_alive := make([]bool, len(destroy_world.units))
	destroy_construction := make([]Construction_State, len(destroy_world.units))
	defer delete(destroy_alive)
	defer delete(destroy_construction)
	for &flag in destroy_alive { flag = true }
	slot_statuses: [16]u8
	slot_statuses[0] = 1
	slot_statuses[2] = 1
	slot_statuses[15] = 2
	hostile_players := campaign_hostile_players(&destroy_world, slot_statuses, 1)
	if !hostile_players[0] || !hostile_players[2] || hostile_players[15] { fmt.println("Campaign opponent/neutral slot classification failed:", hostile_players[0], hostile_players[2], hostile_players[15]); return false }
	destroy_status := campaign_objective_status(&destroy_world, destroy_alive, destroy_construction, hostile_players, 0, 4, 1)
	if destroy_status.result != .NONE || destroy_status.hostile_units != 3 { fmt.println("Human destruction mission completed while enemies remained:", destroy_status); return false }
	destroy_alive[1] = false
	destroy_status = campaign_objective_status(&destroy_world, destroy_alive, destroy_construction, hostile_players, 0, 4, 1)
	if destroy_status.result != .NONE || destroy_status.hostile_units != 2 { fmt.println("Human destruction mission ignored a surviving hostile building:", destroy_status); return false }
	destroy_alive[2] = false
	destroy_status = campaign_objective_status(&destroy_world, destroy_alive, destroy_construction, hostile_players, 0, 4, 1)
	if destroy_status.result != .NONE || destroy_status.hostile_units != 1 { fmt.println("Human destruction mission ignored another hostile player:", destroy_status); return false }
	destroy_alive[3] = false
	destroy_status = campaign_objective_status(&destroy_world, destroy_alive, destroy_construction, hostile_players, 0, 4, 1)
	if destroy_status.result != .VICTORY || destroy_status.hostile_units != 0 { fmt.println("Human destruction mission did not complete after enemy elimination:", destroy_status); return false }
	orc_final_status := campaign_objective_status(&destroy_world, destroy_alive, destroy_construction, hostile_players, 1, 14, 1)
	if orc_final_status.result != .VICTORY || campaign_objective_description(1,14) != "Destroy all enemy forces." { fmt.println("Orc final mission did not use its destroy-all objective:", orc_final_status); return false }

	// Beyond the Dark Portal Human mission 2 requires both enemy elimination
	// and the unique kind-46/owner-4 Danath hero from 2XHUM02.PUD to survive.
	xhuman_world: Pud
	xhuman_world.units = make([]Placed_Unit, 3)
	xhuman_world.units[0] = Placed_Unit{kind=2, owner=1}
	xhuman_world.units[1] = Placed_Unit{kind=3, owner=0}
	xhuman_world.units[2] = Placed_Unit{x=9, y=114, kind=46, owner=4}
	defer delete(xhuman_world.units)
	xhuman_alive := make([]bool, len(xhuman_world.units))
	xhuman_construction := make([]Construction_State, len(xhuman_world.units))
	defer delete(xhuman_alive)
	defer delete(xhuman_construction)
	for &flag in xhuman_alive { flag = true }
	xhuman_hostiles: [16]bool
	xhuman_hostiles[0] = true
	xhuman_status := campaign_objective_status(&xhuman_world, xhuman_alive, xhuman_construction, xhuman_hostiles, 2, 2, 1)
	if xhuman_status.result != .NONE || !xhuman_status.danath_alive || xhuman_status.hostile_units != 1 || campaign_objective_description(2,2) != "Destroy all enemy forces. Danath must survive." { fmt.println("Beyond the Dark Portal Human mission 2 objective baseline failed:", xhuman_status); return false }
	xhuman_alive[1] = false
	xhuman_status = campaign_objective_status(&xhuman_world, xhuman_alive, xhuman_construction, xhuman_hostiles, 2, 2, 1)
	if xhuman_status.result != .VICTORY || campaign_objective_victory_text(xhuman_status, 2, 2) != "Objectives met: all enemy forces defeated; Danath survived." { fmt.println("Danath-survival mission did not complete after enemy elimination:", xhuman_status); return false }
	xhuman_alive[1], xhuman_alive[2] = true, false
	xhuman_status = campaign_objective_status(&xhuman_world, xhuman_alive, xhuman_construction, xhuman_hostiles, 2, 2, 1)
	if xhuman_status.result != .DEFEAT || xhuman_status.danath_alive || campaign_objective_defeat_text(xhuman_status, 2, 2) != "Danath was lost." { fmt.println("Danath's death did not fail the mission:", xhuman_status); return false }

	// Beyond the Dark Portal Human mission 1 requires both neutral heroes and
	// Alleria at New Stormwind's Circle of Power; other Orcs may remain alive.
	xhuman1_world: Pud
	xhuman1_world.width, xhuman1_world.height = 12, 12
	xhuman1_world.units = make([]Placed_Unit, 7)
	xhuman1_world.units[0] = Placed_Unit{kind=0, owner=1}
	xhuman1_world.units[1] = Placed_Unit{kind=46, owner=0}
	xhuman1_world.units[2] = Placed_Unit{kind=44, owner=0}
	xhuman1_world.units[3] = Placed_Unit{kind=20, owner=0}
	xhuman1_world.units[4] = Placed_Unit{kind=8, owner=1}
	xhuman1_world.units[5] = Placed_Unit{kind=100, owner=15}
	xhuman1_world.units[6] = Placed_Unit{kind=1, owner=4}
	defer delete(xhuman1_world.units)
	xhuman1_alive := []bool{true,true,true,true,true,true,true}
	xhuman1_construction := make([]Construction_State, len(xhuman1_world.units))
	defer delete(xhuman1_construction)
	xhuman1_motions := []Native_Motion{{x=16,y=16},{x=48,y=48},{x=64,y=48},{x=96,y=96},{x=112,y=112},{x=176,y=144},{x=240,y=240}}
	xhuman1_assets := Unit_Assets{rules=make([]Unit_Rule, 101)}
	defer delete(xhuman1_assets.rules)
	xhuman1_kinds := [7]int{0,1,8,20,44,46,100}
	for kind in xhuman1_kinds { xhuman1_assets.rules[kind].footprint_w, xhuman1_assets.rules[kind].footprint_h = 1, 1 }
	xhuman1_hostiles: [16]bool
	xhuman1_hostiles[4] = true
	xhuman1_status := campaign_objective_status_with_motions(&xhuman1_world, &xhuman1_assets, xhuman1_alive, xhuman1_construction, xhuman1_motions, xhuman1_hostiles, 2, 1, 1)
	if xhuman1_status.result != .NONE || !xhuman1_status.danath_alive || !xhuman1_status.turalyon_alive || !xhuman1_status.alleria_alive || xhuman1_status.danath_rescued || xhuman1_status.turalyon_rescued || !campaign_objective_capture_target(2,1,xhuman1_world.units[1]) || !campaign_objective_capture_target(2,1,xhuman1_world.units[2]) || campaign_objective_capture_target(2,1,xhuman1_world.units[3]) || campaign_objective_capture_target(2,1,xhuman1_world.units[6]) || !campaign_objective_selectable_unit(2,1,xhuman1_world.units[3],1) || campaign_objective_description(2,1) != "Rescue Turalyon and Danath, then escort both to the Circle of Power with Alleria." { fmt.println("Beyond the Dark Portal Human mission 1 objective baseline failed:", xhuman1_status); return false }
	xhuman1_world.units[1].owner, xhuman1_world.units[2].owner = 1, 1
	xhuman1_motions[1], xhuman1_motions[2] = Native_Motion{x=144,y=144}, Native_Motion{x=176,y=176}
	xhuman1_status = campaign_objective_status_with_motions(&xhuman1_world, &xhuman1_assets, xhuman1_alive, xhuman1_construction, xhuman1_motions, xhuman1_hostiles, 2, 1, 1)
	if xhuman1_status.result != .NONE || !xhuman1_status.danath_rescued || !xhuman1_status.turalyon_rescued || !xhuman1_status.danath_at_circle || !xhuman1_status.turalyon_at_circle || xhuman1_status.alleria_at_circle { fmt.println("Beyond the Dark Portal Human mission 1 ignored a hero or Alleria still outside the Circle:", xhuman1_status); return false }
	xhuman1_motions[3] = Native_Motion{x=144,y=176}
	xhuman1_status = campaign_objective_status_with_motions(&xhuman1_world, &xhuman1_assets, xhuman1_alive, xhuman1_construction, xhuman1_motions, xhuman1_hostiles, 2, 1, 1)
	if xhuman1_status.result != .VICTORY || !xhuman1_status.alleria_at_circle || xhuman1_status.hostile_units != 1 || campaign_objective_victory_text(xhuman1_status, 2, 1) != "Objectives met: Turalyon and Danath reached New Stormwind with Alleria." { fmt.println("Beyond the Dark Portal Human mission 1 did not complete at the Circle with Alleria:", xhuman1_status); return false }
	xhuman1_alive[1] = false
	xhuman1_status = campaign_objective_status(&xhuman1_world, xhuman1_alive, xhuman1_construction, xhuman1_hostiles, 2, 1, 1)
	if xhuman1_status.result != .DEFEAT || campaign_objective_defeat_text(xhuman1_status, 2, 1) != "Danath was lost." { fmt.println("Beyond the Dark Portal Human mission 1 did not fail after Danath's death:", xhuman1_status); return false }

	// Beyond the Dark Portal Human mission 3 requires the enemy Strongholds and
	// Fortresses destroyed and Turalyon at the Dark Portal; unrelated enemies
	// may remain. The installed PUD identifies him as kind 44 in player slot 6.
	xhuman3_world: Pud
	xhuman3_world.width, xhuman3_world.height = 12, 12
	xhuman3_world.units = make([]Placed_Unit, 7)
	xhuman3_world.units[0] = Placed_Unit{kind=2, owner=1}
	xhuman3_world.units[1] = Placed_Unit{x=1,y=1,kind=44,owner=6}
	xhuman3_world.units[2] = Placed_Unit{x=9,y=9,kind=101,owner=15}
	xhuman3_world.units[3] = Placed_Unit{x=4,y=4,kind=89,owner=0}
	xhuman3_world.units[4] = Placed_Unit{x=6,y=6,kind=91,owner=3}
	xhuman3_world.units[5] = Placed_Unit{x=7,y=7,kind=1,owner=4}
	xhuman3_world.units[6] = Placed_Unit{x=11,y=11,kind=89,owner=15}
	defer delete(xhuman3_world.units)
	xhuman3_alive := []bool{true,true,true,true,true,true,true}
	xhuman3_construction := make([]Construction_State, len(xhuman3_world.units))
	defer delete(xhuman3_construction)
	xhuman3_motions := []Native_Motion{{x=16,y=16},{x=48,y=48},{x=304,y=304},{x=144,y=144},{x=208,y=208},{x=240,y=240},{x=368,y=368}}
	xhuman3_assets := Unit_Assets{rules=make([]Unit_Rule, 102)}
	defer delete(xhuman3_assets.rules)
	xhuman3_kinds := [6]int{2,1,44,89,91,101}
	for kind in xhuman3_kinds { xhuman3_assets.rules[kind].footprint_w, xhuman3_assets.rules[kind].footprint_h = 1, 1 }
	xhuman3_hostiles: [16]bool
	xhuman3_hostiles[0], xhuman3_hostiles[3], xhuman3_hostiles[4] = true, true, true
	xhuman3_status := campaign_objective_status_with_motions(&xhuman3_world, &xhuman3_assets, xhuman3_alive, xhuman3_construction, xhuman3_motions, xhuman3_hostiles, 2, 3, 1)
	if xhuman3_status.result != .NONE || !xhuman3_status.turalyon_alive || xhuman3_status.hostile_strongholds != 1 || xhuman3_status.hostile_fortresses != 1 || campaign_objective_description(2,3) != "Destroy Strongholds and Fortresses; escort Turalyon to the Portal alive." || !campaign_objective_escort_destination(2,3,xhuman3_world.units[2]) || !campaign_objective_selectable_unit(2,3,xhuman3_world.units[1],1) || !campaign_objective_escort_unit(2,3,xhuman3_world.units[1]) || campaign_objective_escort_unit(2,3,xhuman3_world.units[0]) { fmt.println("Beyond the Dark Portal Human mission 3 objective baseline failed:", xhuman3_status); return false }
	xhuman3_motions[1] = Native_Motion{x=272,y=304}
	xhuman3_status = campaign_objective_status_with_motions(&xhuman3_world, &xhuman3_assets, xhuman3_alive, xhuman3_construction, xhuman3_motions, xhuman3_hostiles, 2, 3, 1)
	if xhuman3_status.result != .NONE || !xhuman3_status.turalyon_at_portal { fmt.println("Mission 3 did not recognize Turalyon reaching the Dark Portal:", xhuman3_status); return false }
	xhuman3_alive[3] = false
	xhuman3_status = campaign_objective_status_with_motions(&xhuman3_world, &xhuman3_assets, xhuman3_alive, xhuman3_construction, xhuman3_motions, xhuman3_hostiles, 2, 3, 1)
	if xhuman3_status.result != .NONE || xhuman3_status.hostile_strongholds != 0 || xhuman3_status.hostile_fortresses != 1 { fmt.println("Mission 3 ignored its remaining Fortress:", xhuman3_status); return false }
	xhuman3_alive[4] = false
	xhuman3_status = campaign_objective_status_with_motions(&xhuman3_world, &xhuman3_assets, xhuman3_alive, xhuman3_construction, xhuman3_motions, xhuman3_hostiles, 2, 3, 1)
	if xhuman3_status.result != .VICTORY || xhuman3_status.hostile_units != 1 || campaign_objective_victory_text(xhuman3_status, 2, 3) != "Objectives met: all enemy Strongholds and Fortresses were destroyed, and Turalyon reached the Dark Portal." { fmt.println("Mission 3 required unrelated enemy units to be destroyed:", xhuman3_status); return false }
	xhuman3_alive[1] = false
	xhuman3_status = campaign_objective_status_with_motions(&xhuman3_world, &xhuman3_assets, xhuman3_alive, xhuman3_construction, xhuman3_motions, xhuman3_hostiles, 2, 3, 1)
	if xhuman3_status.result != .DEFEAT || campaign_objective_defeat_text(xhuman3_status, 2, 3) != "Turalyon was lost before reaching the Dark Portal." { fmt.println("Mission 3 did not fail when Turalyon was lost:", xhuman3_status); return false }

	// Beyond the Dark Portal Human mission 6 targets Bleeding Hollow (slot 4)
	// and requires both named heroes to return to the Circle.
	xhuman6_world: Pud
	xhuman6_world.width, xhuman6_world.height = 12, 12
	xhuman6_world.units = make([]Placed_Unit, 7)
	xhuman6_world.units[0] = Placed_Unit{kind=2, owner=1}
	xhuman6_world.units[1] = Placed_Unit{x=1,y=1,kind=44,owner=6}
	xhuman6_world.units[2] = Placed_Unit{x=2,y=2,kind=46,owner=6}
	xhuman6_world.units[3] = Placed_Unit{x=9,y=9,kind=100,owner=15}
	xhuman6_world.units[4] = Placed_Unit{x=4,y=4,kind=3,owner=4}
	xhuman6_world.units[5] = Placed_Unit{x=6,y=6,kind=91,owner=4}
	xhuman6_world.units[6] = Placed_Unit{x=7,y=7,kind=1,owner=0}
	defer delete(xhuman6_world.units)
	xhuman6_alive := []bool{true,true,true,true,true,true,true}
	xhuman6_construction := make([]Construction_State, len(xhuman6_world.units))
	defer delete(xhuman6_construction)
	xhuman6_motions := []Native_Motion{{x=16,y=16},{x=48,y=48},{x=80,y=80},{x=304,y=304},{x=144,y=144},{x=208,y=208},{x=240,y=240}}
	xhuman6_assets := Unit_Assets{rules=make([]Unit_Rule, 102)}
	defer delete(xhuman6_assets.rules)
	xhuman6_kinds := [7]int{2,44,46,100,3,91,1}
	for kind in xhuman6_kinds { xhuman6_assets.rules[kind].footprint_w, xhuman6_assets.rules[kind].footprint_h = 1, 1 }
	xhuman6_hostiles: [16]bool
	xhuman6_hostiles[0], xhuman6_hostiles[4], xhuman6_hostiles[5] = true, true, true
	xhuman6_status := campaign_objective_status_with_motions(&xhuman6_world, &xhuman6_assets, xhuman6_alive, xhuman6_construction, xhuman6_motions, xhuman6_hostiles, 2, 6, 1)
	if xhuman6_status.result != .NONE || !xhuman6_status.turalyon_alive || !xhuman6_status.danath_alive || xhuman6_status.bleeding_hollow_units != 2 || !campaign_objective_selectable_unit(2,6,xhuman6_world.units[1],1) || !campaign_objective_selectable_unit(2,6,xhuman6_world.units[2],1) || !campaign_objective_escort_destination(2,6,xhuman6_world.units[3]) || !campaign_objective_escort_unit(2,6,xhuman6_world.units[1]) || campaign_objective_escort_unit(2,6,xhuman6_world.units[0]) || campaign_objective_description(2,6) != "Destroy Bleeding Hollow (Orange); return both heroes to the Circle." { fmt.println("Beyond the Dark Portal Human mission 6 objective baseline failed:", xhuman6_status); return false }
	xhuman6_motions[1], xhuman6_motions[2] = Native_Motion{x=272,y=304}, Native_Motion{x=304,y=272}
	xhuman6_status = campaign_objective_status_with_motions(&xhuman6_world, &xhuman6_assets, xhuman6_alive, xhuman6_construction, xhuman6_motions, xhuman6_hostiles, 2, 6, 1)
	if xhuman6_status.result != .NONE || !xhuman6_status.turalyon_at_circle || !xhuman6_status.danath_at_circle { fmt.println("Mission 6 did not recognize both heroes returning to the Circle:", xhuman6_status); return false }
	xhuman6_alive[4], xhuman6_alive[5] = false, false
	xhuman6_status = campaign_objective_status_with_motions(&xhuman6_world, &xhuman6_assets, xhuman6_alive, xhuman6_construction, xhuman6_motions, xhuman6_hostiles, 2, 6, 1)
	if xhuman6_status.result != .VICTORY || xhuman6_status.hostile_units != 1 || campaign_objective_victory_text(xhuman6_status, 2, 6) != "Objectives met: Bleeding Hollow was destroyed, and Turalyon and Danath returned to the Circle of Power." { fmt.println("Mission 6 required unrelated enemy forces to be defeated:", xhuman6_status); return false }
	xhuman6_alive[1] = false
	xhuman6_status = campaign_objective_status_with_motions(&xhuman6_world, &xhuman6_assets, xhuman6_alive, xhuman6_construction, xhuman6_motions, xhuman6_hostiles, 2, 6, 1)
	if xhuman6_status.result != .DEFEAT || campaign_objective_defeat_text(xhuman6_status, 2, 6) != "Turalyon was lost before returning to the Circle of Power." { fmt.println("Mission 6 did not fail when Turalyon was lost:", xhuman6_status); return false }

	// Beyond the Dark Portal Human mission 7 targets Deathwing and the Dragon
	// Roost in slot 5 while the three named heroes in slot 4 must survive.
	xhuman7_world: Pud
	xhuman7_world.units = make([]Placed_Unit, 7)
	xhuman7_world.units[0] = Placed_Unit{kind=2, owner=1}
	xhuman7_world.units[1] = Placed_Unit{kind=35, owner=5}
	xhuman7_world.units[2] = Placed_Unit{kind=71, owner=5}
	xhuman7_world.units[3] = Placed_Unit{kind=24, owner=4}
	xhuman7_world.units[4] = Placed_Unit{kind=20, owner=4}
	xhuman7_world.units[5] = Placed_Unit{kind=22, owner=4}
	xhuman7_world.units[6] = Placed_Unit{kind=1, owner=0}
	defer delete(xhuman7_world.units)
	xhuman7_alive := []bool{true,true,true,true,true,true,true}
	xhuman7_construction := make([]Construction_State, len(xhuman7_world.units))
	defer delete(xhuman7_construction)
	xhuman7_hostiles: [16]bool
	xhuman7_hostiles[0], xhuman7_hostiles[5] = true, true
	xhuman7_status := campaign_objective_status(&xhuman7_world, xhuman7_alive, xhuman7_construction, xhuman7_hostiles, 2, 7, 1)
	if xhuman7_status.result != .NONE || !xhuman7_status.deathwing_alive || !xhuman7_status.deathwing_lair_alive || !xhuman7_status.khadgar_alive || !xhuman7_status.alleria_alive || !xhuman7_status.kurdran_alive || campaign_objective_description(2,7) != "Destroy Deathwing and his Dragon Roost; keep all three heroes alive." { fmt.println("Beyond the Dark Portal Human mission 7 objective baseline failed:", xhuman7_status); return false }
	xhuman7_alive[1] = false
	xhuman7_status = campaign_objective_status(&xhuman7_world, xhuman7_alive, xhuman7_construction, xhuman7_hostiles, 2, 7, 1)
	if xhuman7_status.result != .NONE || xhuman7_status.deathwing_alive { fmt.println("Mission 7 completed before destroying Deathwing's lair:", xhuman7_status); return false }
	xhuman7_alive[2] = false
	xhuman7_status = campaign_objective_status(&xhuman7_world, xhuman7_alive, xhuman7_construction, xhuman7_hostiles, 2, 7, 1)
	if xhuman7_status.result != .VICTORY || xhuman7_status.hostile_units != 1 || campaign_objective_victory_text(xhuman7_status, 2, 7) != "Objectives met: Deathwing and his Dragon Roost were destroyed; Khadgar, Alleria, and Kurdran survived." { fmt.println("Mission 7 required unrelated enemies to be defeated:", xhuman7_status); return false }
	xhuman7_alive[3] = false
	xhuman7_status = campaign_objective_status(&xhuman7_world, xhuman7_alive, xhuman7_construction, xhuman7_hostiles, 2, 7, 1)
	if xhuman7_status.result != .DEFEAT || campaign_objective_defeat_text(xhuman7_status, 2, 7) != "Khadgar was lost." { fmt.println("Mission 7 did not fail when Khadgar was lost:", xhuman7_status); return false }

	// Beyond the Dark Portal Human mission 9 targets the unique Black Fortress
	// and Altar of Storms; the nearby Temples and other troops are not goals.
	xhuman9_world: Pud
	xhuman9_world.units = make([]Placed_Unit, 6)
	xhuman9_world.units[0] = Placed_Unit{kind=2, owner=1}
	xhuman9_world.units[1] = Placed_Unit{kind=91, owner=5}
	xhuman9_world.units[2] = Placed_Unit{kind=63, owner=5}
	xhuman9_world.units[3] = Placed_Unit{kind=81, owner=5}
	xhuman9_world.units[4] = Placed_Unit{kind=81, owner=5}
	xhuman9_world.units[5] = Placed_Unit{kind=1, owner=5}
	defer delete(xhuman9_world.units)
	xhuman9_alive := []bool{true,true,true,true,true,true}
	xhuman9_construction := make([]Construction_State, len(xhuman9_world.units))
	defer delete(xhuman9_construction)
	xhuman9_hostiles: [16]bool
	xhuman9_hostiles[5] = true
	xhuman9_status := campaign_objective_status(&xhuman9_world, xhuman9_alive, xhuman9_construction, xhuman9_hostiles, 2, 9, 1)
	if xhuman9_status.result != .NONE || xhuman9_status.shadowmoon_fortresses != 1 || xhuman9_status.mystic_sanctums != 1 || campaign_objective_description(2,9) != "Destroy the Shadowmoon Fortress and Ner'zhul's Mystic Sanctum." || campaign_objective_progress_text(xhuman9_status,2,9) != "Shadowmoon Fortress: 1     Mystic Sanctum: 1" { fmt.println("Beyond the Dark Portal Human mission 9 objective baseline failed:", xhuman9_status); return false }
	xhuman9_alive[2] = false
	xhuman9_status = campaign_objective_status(&xhuman9_world, xhuman9_alive, xhuman9_construction, xhuman9_hostiles, 2, 9, 1)
	if xhuman9_status.result != .NONE || xhuman9_status.mystic_sanctums != 0 { fmt.println("Mission 9 completed while the Shadowmoon Fortress remained:", xhuman9_status); return false }
	xhuman9_alive[1] = false
	xhuman9_status = campaign_objective_status(&xhuman9_world, xhuman9_alive, xhuman9_construction, xhuman9_hostiles, 2, 9, 1)
	if xhuman9_status.result != .VICTORY || xhuman9_status.hostile_units != 3 || !xhuman9_alive[3] || !xhuman9_alive[4] || campaign_objective_victory_text(xhuman9_status,2,9) != "Objectives met: the Shadowmoon Fortress and Ner'zhul's Mystic Sanctum were destroyed." { fmt.println("Mission 9 incorrectly required nearby Temples or remaining troops to be destroyed:", xhuman9_status); return false }

	// Beyond the Dark Portal Human mission 10 is won by defeating the three
	// attacking Orc factions; Alleria, Khadgar, Kurdran, Turalyon, and Danath survive.
	xhuman10_world: Pud
	xhuman10_world.units = make([]Placed_Unit, 9)
	xhuman10_world.units[0] = Placed_Unit{kind=2,owner=1}
	xhuman10_world.units[1] = Placed_Unit{kind=20,owner=0}
	xhuman10_world.units[2] = Placed_Unit{kind=22,owner=0}
	xhuman10_world.units[3] = Placed_Unit{kind=24,owner=0}
	xhuman10_world.units[4] = Placed_Unit{kind=44,owner=0}
	xhuman10_world.units[5] = Placed_Unit{kind=46,owner=0}
	xhuman10_world.units[6] = Placed_Unit{kind=1,owner=2}
	xhuman10_world.units[7] = Placed_Unit{kind=1,owner=3}
	xhuman10_world.units[8] = Placed_Unit{kind=1,owner=6}
	defer delete(xhuman10_world.units)
	xhuman10_alive := []bool{true,true,true,true,true,true,true,true,true}
	xhuman10_construction := make([]Construction_State, len(xhuman10_world.units))
	defer delete(xhuman10_construction)
	xhuman10_hostiles: [16]bool
	xhuman10_hostiles[2], xhuman10_hostiles[3], xhuman10_hostiles[6] = true, true, true
	xhuman10_status := campaign_objective_status(&xhuman10_world, xhuman10_alive, xhuman10_construction, xhuman10_hostiles, 2, 10, 1)
	if xhuman10_status.result != .NONE || xhuman10_status.hostile_units != 3 || !xhuman10_status.alleria_alive || !xhuman10_status.kurdran_alive || !xhuman10_status.khadgar_alive || !xhuman10_status.turalyon_alive || !xhuman10_status.danath_alive || campaign_objective_description(2,10) != "Defeat the besieging Orc forces; Alleria, Khadgar, Kurdran, Turalyon, and Danath must survive." || campaign_objective_progress_text(xhuman10_status,2,10) != "Orc forces remaining: 3     Heroes alive: 5 / 5" || !campaign_objective_selectable_unit(2,10,Placed_Unit{kind=20,owner=1},1) { fmt.println("Beyond the Dark Portal Human mission 10 objective baseline failed:", xhuman10_status); return false }
	xhuman10_alive[6], xhuman10_alive[7], xhuman10_alive[8] = false, false, false
	xhuman10_status = campaign_objective_status(&xhuman10_world, xhuman10_alive, xhuman10_construction, xhuman10_hostiles, 2, 10, 1)
	if xhuman10_status.result != .VICTORY || xhuman10_status.hostile_units != 0 || campaign_objective_victory_text(xhuman10_status,2,10) != "Objectives met: the siege was broken and all five Alliance heroes survived." { fmt.println("Mission 10 did not complete after all Orc forces were defeated:", xhuman10_status); return false }
	xhuman10_alive[1] = false
	xhuman10_status = campaign_objective_status(&xhuman10_world, xhuman10_alive, xhuman10_construction, xhuman10_hostiles, 2, 10, 1)
	if xhuman10_status.result != .DEFEAT || campaign_objective_defeat_text(xhuman10_status,2,10) != "Alleria was lost during the siege." { fmt.println("Mission 10 did not fail when Alleria was lost:", xhuman10_status); return false }

	// Beyond the Dark Portal Human mission 11 requires enemy elimination and
	// survival of the three heroes placed in allied slot 0.
	xhuman11_world: Pud
	xhuman11_world.units = make([]Placed_Unit, 7)
	xhuman11_world.units[0] = Placed_Unit{kind=2, owner=1}
	xhuman11_world.units[1] = Placed_Unit{kind=20, owner=0}
	xhuman11_world.units[2] = Placed_Unit{kind=24, owner=0}
	xhuman11_world.units[3] = Placed_Unit{kind=44, owner=0}
	xhuman11_world.units[4] = Placed_Unit{kind=1, owner=2}
	xhuman11_world.units[5] = Placed_Unit{kind=1, owner=3}
	xhuman11_world.units[6] = Placed_Unit{kind=1, owner=7}
	defer delete(xhuman11_world.units)
	xhuman11_alive := []bool{true,true,true,true,true,true,true}
	xhuman11_construction := make([]Construction_State, len(xhuman11_world.units))
	defer delete(xhuman11_construction)
	xhuman11_hostiles: [16]bool
	xhuman11_hostiles[2], xhuman11_hostiles[3], xhuman11_hostiles[7] = true, true, true
	xhuman11_status := campaign_objective_status(&xhuman11_world, xhuman11_alive, xhuman11_construction, xhuman11_hostiles, 2, 11, 1)
	if xhuman11_status.result != .NONE || xhuman11_status.hostile_units != 3 || !xhuman11_status.alleria_alive || !xhuman11_status.khadgar_alive || !xhuman11_status.turalyon_alive || campaign_objective_progress_text(xhuman11_status,2,11) != "Hostile forces remaining: 3     Heroes alive: 3 / 3" || campaign_objective_description(2,11) != "Destroy all enemy forces; Alleria, Khadgar, and Turalyon must survive." || !campaign_objective_selectable_unit(2,11,xhuman11_world.units[1],1) || !campaign_objective_selectable_unit(2,11,xhuman11_world.units[2],1) || !campaign_objective_selectable_unit(2,11,xhuman11_world.units[3],1) { fmt.println("Beyond the Dark Portal Human mission 11 objective baseline failed:", xhuman11_status); return false }
	for index in 4..<7 { xhuman11_alive[index] = false }
	xhuman11_status = campaign_objective_status(&xhuman11_world, xhuman11_alive, xhuman11_construction, xhuman11_hostiles, 2, 11, 1)
	if xhuman11_status.result != .VICTORY || xhuman11_status.hostile_units != 0 || campaign_objective_victory_text(xhuman11_status,2,11) != "Objectives met: all enemy forces were defeated; Alleria, Khadgar, and Turalyon survived." { fmt.println("Mission 11 did not complete after eliminating the hostile clans:", xhuman11_status); return false }
	xhuman11_alive[2] = false
	xhuman11_status = campaign_objective_status(&xhuman11_world, xhuman11_alive, xhuman11_construction, xhuman11_hostiles, 2, 11, 1)
	if xhuman11_status.result != .DEFEAT || campaign_objective_defeat_text(xhuman11_status,2,11) != "Khadgar was lost." { fmt.println("Mission 11 did not fail when a hero was lost:", xhuman11_status); return false }

	// Beyond the Dark Portal Human mission 12 lets only Khadgar attack the
	// neutral Dark Portal; he must remain alive when it is destroyed.
	xhuman12_world: Pud
	xhuman12_world.units = make([]Placed_Unit, 4)
	xhuman12_world.units[0] = Placed_Unit{kind=2, owner=1}
	xhuman12_world.units[1] = Placed_Unit{kind=24, owner=4}
	xhuman12_world.units[2] = Placed_Unit{kind=101, owner=15}
	xhuman12_world.units[3] = Placed_Unit{kind=1, owner=0}
	defer delete(xhuman12_world.units)
	xhuman12_alive := []bool{true,true,true,true}
	xhuman12_construction := make([]Construction_State, len(xhuman12_world.units))
	defer delete(xhuman12_construction)
	xhuman12_hostiles: [16]bool
	xhuman12_hostiles[0] = true
	xhuman12_status := campaign_objective_status(&xhuman12_world, xhuman12_alive, xhuman12_construction, xhuman12_hostiles, 2, 12, 1)
	if xhuman12_status.result != .NONE || !xhuman12_status.khadgar_alive || !xhuman12_status.dark_portal_alive || !campaign_objective_selectable_unit(2,12,xhuman12_world.units[1],1) || !campaign_objective_can_attack_target(2,12,xhuman12_world.units[1],xhuman12_world.units[2]) || campaign_objective_can_attack_target(2,12,xhuman12_world.units[0],xhuman12_world.units[2]) || campaign_objective_description(2,12) != "Destroy the Dark Portal with Khadgar; he must survive." { fmt.println("Beyond the Dark Portal Human mission 12 objective baseline failed:", xhuman12_status); return false }
	xhuman12_alive[2] = false
	xhuman12_status = campaign_objective_status(&xhuman12_world, xhuman12_alive, xhuman12_construction, xhuman12_hostiles, 2, 12, 1)
	if xhuman12_status.result != .VICTORY || xhuman12_status.hostile_units != 1 || campaign_objective_victory_text(xhuman12_status, 2, 12) != "Objectives met: Khadgar destroyed the Dark Portal and survived." { fmt.println("Mission 12 required unrelated enemies to be defeated:", xhuman12_status); return false }
	xhuman12_alive[1] = false
	xhuman12_status = campaign_objective_status(&xhuman12_world, xhuman12_alive, xhuman12_construction, xhuman12_hostiles, 2, 12, 1)
	if xhuman12_status.result != .DEFEAT || campaign_objective_defeat_text(xhuman12_status, 2, 12) != "Khadgar was lost before destroying the Dark Portal." { fmt.println("Mission 12 did not fail when Khadgar was lost:", xhuman12_status); return false }

	// Beyond the Dark Portal Human mission 4 needs a completed human Castle in
	// addition to eliminating the hostile players.
	xhuman4_world: Pud
	xhuman4_world.units = make([]Placed_Unit, 3)
	xhuman4_world.units[0] = Placed_Unit{kind=2, owner=1}
	xhuman4_world.units[1] = Placed_Unit{kind=3, owner=0}
	xhuman4_world.units[2] = Placed_Unit{kind=90, owner=1}
	defer delete(xhuman4_world.units)
	xhuman4_alive := make([]bool, len(xhuman4_world.units))
	xhuman4_construction := make([]Construction_State, len(xhuman4_world.units))
	defer delete(xhuman4_alive)
	defer delete(xhuman4_construction)
	for &flag in xhuman4_alive { flag = true }
	xhuman4_hostiles: [16]bool
	xhuman4_hostiles[0] = true
	xhuman4_construction[2] = Construction_State{active=true}
	xhuman4_status := campaign_objective_status(&xhuman4_world, xhuman4_alive, xhuman4_construction, xhuman4_hostiles, 2, 4, 1)
	if xhuman4_status.result != .NONE || xhuman4_status.castles != 0 { fmt.println("Incomplete Castle incorrectly counted for Beyond the Dark Portal Human mission 4:", xhuman4_status); return false }
	xhuman4_alive[1] = false
	xhuman4_status = campaign_objective_status(&xhuman4_world, xhuman4_alive, xhuman4_construction, xhuman4_hostiles, 2, 4, 1)
	if xhuman4_status.result != .NONE || xhuman4_status.hostile_units != 0 { fmt.println("Mission 4 completed without building its Castle:", xhuman4_status); return false }
	xhuman4_construction[2].complete = true
	xhuman4_status = campaign_objective_status(&xhuman4_world, xhuman4_alive, xhuman4_construction, xhuman4_hostiles, 2, 4, 1)
	if xhuman4_status.result != .VICTORY || xhuman4_status.castles != 1 { fmt.println("Mission 4 did not complete after Castle construction and enemy elimination:", xhuman4_status); return false }

	// Beyond the Dark Portal Human mission 5 requires three completed Human
	// Shipyards and the destruction of hostile Orc Shipyards only.
	xhuman5_world: Pud
	xhuman5_world.units = make([]Placed_Unit, 8)
	xhuman5_world.units[0] = Placed_Unit{kind=2, owner=1}
	xhuman5_world.units[1] = Placed_Unit{kind=3, owner=0}
	xhuman5_world.units[2] = Placed_Unit{kind=72, owner=1}
	xhuman5_world.units[3] = Placed_Unit{kind=72, owner=1}
	xhuman5_world.units[4] = Placed_Unit{kind=72, owner=1}
	xhuman5_world.units[5] = Placed_Unit{kind=73, owner=0}
	xhuman5_world.units[6] = Placed_Unit{kind=78, owner=1}
	xhuman5_world.units[7] = Placed_Unit{kind=79, owner=0}
	defer delete(xhuman5_world.units)
	xhuman5_alive := make([]bool, len(xhuman5_world.units))
	xhuman5_construction := make([]Construction_State, len(xhuman5_world.units))
	defer delete(xhuman5_alive)
	defer delete(xhuman5_construction)
	for &flag in xhuman5_alive { flag = true }
	xhuman5_hostiles: [16]bool
	xhuman5_hostiles[0] = true
	xhuman5_construction[4] = Construction_State{active=true}
	xhuman5_status := campaign_objective_status(&xhuman5_world, xhuman5_alive, xhuman5_construction, xhuman5_hostiles, 2, 5, 1)
	if xhuman5_status.result != .NONE || xhuman5_status.shipyards != 2 || xhuman5_status.hostile_shipyards != 1 { fmt.println("Shipyard objective counters failed to distinguish completed and hostile shipyards:", xhuman5_status); return false }
	xhuman5_construction[4].complete = true
	xhuman5_status = campaign_objective_status(&xhuman5_world, xhuman5_alive, xhuman5_construction, xhuman5_hostiles, 2, 5, 1)
	if xhuman5_status.result != .NONE || xhuman5_status.shipyards != 3 { fmt.println("Mission 5 completed while an Orc Shipyard remained:", xhuman5_status); return false }
	xhuman5_alive[5] = false
	xhuman5_status = campaign_objective_status(&xhuman5_world, xhuman5_alive, xhuman5_construction, xhuman5_hostiles, 2, 5, 1)
	if xhuman5_status.result != .VICTORY || xhuman5_status.hostile_shipyards != 0 { fmt.println("Mission 5 did not complete after all objective shipyards were resolved:", xhuman5_status); return false }

	// Tides of Darkness Human mission 7 uses the five kind-85 Orc Oil Refineries
	// owned by its hostile slot; the kind-84 Human refinery and other units are not goals.
	human7_world: Pud
	human7_world.units = make([]Placed_Unit, 8)
	human7_world.units[0] = Placed_Unit{kind=2, owner=1}
	for i in 1..<6 { human7_world.units[i] = Placed_Unit{kind=85, owner=2} }
	human7_world.units[6] = Placed_Unit{kind=84, owner=2}
	human7_world.units[7] = Placed_Unit{kind=3, owner=2}
	defer delete(human7_world.units)
	human7_alive := make([]bool, len(human7_world.units))
	human7_construction := make([]Construction_State, len(human7_world.units))
	defer delete(human7_alive)
	defer delete(human7_construction)
	for &flag in human7_alive { flag = true }
	human7_hostiles: [16]bool
	human7_hostiles[2] = true
	human7_status := campaign_objective_status(&human7_world, human7_alive, human7_construction, human7_hostiles, 0, 7, 1)
	if human7_status.result != .NONE || human7_status.hostile_refineries != 5 { fmt.println("Human mission 7 did not count its five target refineries:", human7_status); return false }
	for index in 1..<5 { human7_alive[index] = false }
	human7_status = campaign_objective_status(&human7_world, human7_alive, human7_construction, human7_hostiles, 0, 7, 1)
	if human7_status.result != .NONE || human7_status.hostile_refineries != 1 { fmt.println("Human mission 7 completed while a target refinery remained:", human7_status); return false }
	human7_alive[5] = false
	human7_status = campaign_objective_status(&human7_world, human7_alive, human7_construction, human7_hostiles, 0, 7, 1)
	if human7_status.result != .VICTORY || human7_status.hostile_refineries != 0 { fmt.println("Human mission 7 incorrectly required unrelated enemy forces to be eliminated:", human7_status); return false }

	// Tides of Darkness Orc mission 10 tracks Stratholme's Oil Platforms,
	// Refinery, and Castle; unrelated enemy troops need not be eliminated.
	orc10_world: Pud
	orc10_world.units = make([]Placed_Unit, 7)
	orc10_world.units[0] = Placed_Unit{kind=3, owner=0}
	orc10_world.units[1] = Placed_Unit{kind=86, owner=1}
	orc10_world.units[2] = Placed_Unit{kind=86, owner=1}
	orc10_world.units[3] = Placed_Unit{kind=84, owner=1}
	orc10_world.units[4] = Placed_Unit{kind=90, owner=1}
	orc10_world.units[5] = Placed_Unit{kind=0, owner=1}
	orc10_world.units[6] = Placed_Unit{kind=93, owner=15}
	defer delete(orc10_world.units)
	orc10_alive := make([]bool, len(orc10_world.units))
	orc10_construction := make([]Construction_State, len(orc10_world.units))
	defer delete(orc10_alive)
	defer delete(orc10_construction)
	for &flag in orc10_alive { flag = true }
	orc10_hostiles: [16]bool
	orc10_hostiles[1] = true
	orc10_status := campaign_objective_status(&orc10_world, orc10_alive, orc10_construction, orc10_hostiles, 1, 10, 0)
	if orc10_status.result != .NONE || orc10_status.hostile_oil_platforms != 2 || orc10_status.hostile_refineries != 1 || orc10_status.hostile_castles != 1 || campaign_objective_description(1,10) != "Destroy all Oil Platforms and Refineries, and destroy Stratholme." { fmt.println("Tides of Darkness Orc mission 10 objective baseline failed:", orc10_status); return false }
	orc10_alive[1] = false
	orc10_status = campaign_objective_status(&orc10_world, orc10_alive, orc10_construction, orc10_hostiles, 1, 10, 0)
	if orc10_status.result != .NONE || orc10_status.hostile_oil_platforms != 1 { fmt.println("Tides of Darkness Orc mission 10 ignored a remaining Oil Platform:", orc10_status); return false }
	orc10_alive[2], orc10_alive[3], orc10_alive[4] = false, false, false
	orc10_status = campaign_objective_status(&orc10_world, orc10_alive, orc10_construction, orc10_hostiles, 1, 10, 0)
	if orc10_status.result != .VICTORY || orc10_status.hostile_units != 1 || !orc10_alive[5] || !orc10_alive[6] || campaign_objective_victory_text(orc10_status, 1, 10) != "Objectives met: all Oil Platforms and Refineries were destroyed, along with Stratholme." { fmt.println("Tides of Darkness Orc mission 10 incorrectly required unrelated forces or neutrals to be eliminated:", orc10_status); return false }

	// Tides of Darkness Orc mission 11 targets the unique player-1 Castle,
	// the Elven Stronghold, without requiring allied settlements to fall.
	orc11_world: Pud
	orc11_world.units = make([]Placed_Unit, 5)
	orc11_world.units[0] = Placed_Unit{kind=3, owner=0}
	orc11_world.units[1] = Placed_Unit{kind=90, owner=1}
	orc11_world.units[2] = Placed_Unit{kind=90, owner=2}
	orc11_world.units[3] = Placed_Unit{kind=0, owner=2}
	orc11_world.units[4] = Placed_Unit{kind=8, owner=3}
	defer delete(orc11_world.units)
	orc11_alive := make([]bool, len(orc11_world.units))
	orc11_construction := make([]Construction_State, len(orc11_world.units))
	defer delete(orc11_alive)
	defer delete(orc11_construction)
	for &flag in orc11_alive { flag = true }
	orc11_hostiles: [16]bool
	orc11_hostiles[1], orc11_hostiles[2], orc11_hostiles[3] = true, true, true
	orc11_status := campaign_objective_status(&orc11_world, orc11_alive, orc11_construction, orc11_hostiles, 1, 11, 0)
	if orc11_status.result != .NONE || orc11_status.hostile_castles != 1 || campaign_objective_description(1,11) != "Destroy the Elven Stronghold." { fmt.println("Tides of Darkness Orc mission 11 objective baseline failed:", orc11_status); return false }
	orc11_alive[2] = false
	orc11_status = campaign_objective_status(&orc11_world, orc11_alive, orc11_construction, orc11_hostiles, 1, 11, 0)
	if orc11_status.result != .NONE || orc11_status.hostile_castles != 1 { fmt.println("Tides of Darkness Orc mission 11 confused another player's Castle for the Elven Stronghold:", orc11_status); return false }
	orc11_alive[1] = false
	orc11_status = campaign_objective_status(&orc11_world, orc11_alive, orc11_construction, orc11_hostiles, 1, 11, 0)
	if orc11_status.result != .VICTORY || orc11_status.hostile_units != 2 || !orc11_alive[3] || !orc11_alive[4] || campaign_objective_victory_text(orc11_status, 1, 11) != "Objectives met: the Elven Stronghold was destroyed." { fmt.println("Tides of Darkness Orc mission 11 incorrectly required all hostile forces to be destroyed:", orc11_status); return false }

	// Tides of Darkness Orc mission 12 requires the two allied hostile clans
	// to be eliminated; neutral critters are outside the objective.
	orc12_world: Pud
	orc12_world.units = make([]Placed_Unit, 4)
	orc12_world.units[0] = Placed_Unit{kind=3, owner=0}
	orc12_world.units[1] = Placed_Unit{kind=1, owner=1}
	orc12_world.units[2] = Placed_Unit{kind=1, owner=3}
	orc12_world.units[3] = Placed_Unit{kind=57, owner=15}
	defer delete(orc12_world.units)
	orc12_alive := make([]bool, len(orc12_world.units))
	orc12_construction := make([]Construction_State, len(orc12_world.units))
	defer delete(orc12_alive)
	defer delete(orc12_construction)
	for &flag in orc12_alive { flag = true }
	orc12_hostiles: [16]bool
	orc12_hostiles[1], orc12_hostiles[3] = true, true
	orc12_status := campaign_objective_status(&orc12_world, orc12_alive, orc12_construction, orc12_hostiles, 1, 12, 0)
	if orc12_status.result != .NONE || orc12_status.hostile_units != 2 || campaign_objective_description(1,12) != "Destroy the Stormreaver clan and the Twilight's Hammer clan." { fmt.println("Tides of Darkness Orc mission 12 objective baseline failed:", orc12_status); return false }
	orc12_alive[1] = false
	orc12_status = campaign_objective_status(&orc12_world, orc12_alive, orc12_construction, orc12_hostiles, 1, 12, 0)
	if orc12_status.result != .NONE || orc12_status.hostile_units != 1 { fmt.println("Tides of Darkness Orc mission 12 ignored the remaining clan:", orc12_status); return false }
	orc12_alive[2] = false
	orc12_status = campaign_objective_status(&orc12_world, orc12_alive, orc12_construction, orc12_hostiles, 1, 12, 0)
	if orc12_status.result != .VICTORY || orc12_status.hostile_units != 0 || !orc12_alive[3] || campaign_objective_victory_text(orc12_status, 1, 12) != "Objectives met: the Stormreaver and Twilight's Hammer clans were destroyed." { fmt.println("Tides of Darkness Orc mission 12 did not complete after both clans fell:", orc12_status); return false }

	// Tides of Darkness Orc mission 5 has two active hostile garrisons for the
	// Dun Modr and Tol Barad objectives. Neutral creatures remain irrelevant.
	orc5_world: Pud
	orc5_world.units = make([]Placed_Unit, 4)
	orc5_world.units[0] = Placed_Unit{kind=3, owner=5}
	orc5_world.units[1] = Placed_Unit{kind=0, owner=0}
	orc5_world.units[2] = Placed_Unit{kind=8, owner=1}
	orc5_world.units[3] = Placed_Unit{kind=57, owner=15}
	defer delete(orc5_world.units)
	orc5_alive := make([]bool, len(orc5_world.units))
	orc5_construction := make([]Construction_State, len(orc5_world.units))
	defer delete(orc5_alive)
	defer delete(orc5_construction)
	for &flag in orc5_alive { flag = true }
	orc5_hostiles: [16]bool
	orc5_hostiles[0], orc5_hostiles[1] = true, true
	orc5_status := campaign_objective_status(&orc5_world, orc5_alive, orc5_construction, orc5_hostiles, 1, 5, 5)
	if orc5_status.result != .NONE || orc5_status.hostile_units != 2 || campaign_objective_description(1,5) != "Retake Dun Modr and destroy Tol Barad." { fmt.println("Tides of Darkness Orc mission 5 objective baseline failed:", orc5_status); return false }
	orc5_alive[1] = false
	orc5_status = campaign_objective_status(&orc5_world, orc5_alive, orc5_construction, orc5_hostiles, 1, 5, 5)
	if orc5_status.result != .NONE || orc5_status.hostile_units != 1 { fmt.println("Tides of Darkness Orc mission 5 ignored the second garrison:", orc5_status); return false }
	orc5_alive[2] = false
	orc5_status = campaign_objective_status(&orc5_world, orc5_alive, orc5_construction, orc5_hostiles, 1, 5, 5)
	if orc5_status.result != .VICTORY || orc5_status.hostile_units != 0 || !orc5_alive[3] || campaign_objective_victory_text(orc5_status, 1, 5) != "Objectives met: Dun Modr was retaken and Tol Barad was destroyed." { fmt.println("Tides of Darkness Orc mission 5 did not complete after both garrisons fell:", orc5_status); return false }

	// Tides of Darkness Orc mission 13 targets Dalaran and its active Alliance
	// defenders. Neutral monsters on the map do not block victory.
	orc13_world: Pud
	orc13_world.units = make([]Placed_Unit, 4)
	orc13_world.units[0] = Placed_Unit{kind=3, owner=0}
	orc13_world.units[1] = Placed_Unit{kind=1, owner=3}
	orc13_world.units[2] = Placed_Unit{kind=80, owner=3}
	orc13_world.units[3] = Placed_Unit{kind=57, owner=15}
	defer delete(orc13_world.units)
	orc13_alive := make([]bool, len(orc13_world.units))
	orc13_construction := make([]Construction_State, len(orc13_world.units))
	defer delete(orc13_alive)
	defer delete(orc13_construction)
	for &flag in orc13_alive { flag = true }
	orc13_hostiles: [16]bool
	orc13_hostiles[3] = true
	orc13_status := campaign_objective_status(&orc13_world, orc13_alive, orc13_construction, orc13_hostiles, 1, 13, 0)
	if orc13_status.result != .NONE || orc13_status.hostile_units != 2 || campaign_objective_description(1,13) != "Destroy Dalaran and the Alliance's defenders." { fmt.println("Tides of Darkness Orc mission 13 objective baseline failed:", orc13_status); return false }
	orc13_alive[1] = false
	orc13_status = campaign_objective_status(&orc13_world, orc13_alive, orc13_construction, orc13_hostiles, 1, 13, 0)
	if orc13_status.result != .NONE || orc13_status.hostile_units != 1 { fmt.println("Tides of Darkness Orc mission 13 ignored Dalaran's remaining defender:", orc13_status); return false }
	orc13_alive[2] = false
	orc13_status = campaign_objective_status(&orc13_world, orc13_alive, orc13_construction, orc13_hostiles, 1, 13, 0)
	if orc13_status.result != .VICTORY || orc13_status.hostile_units != 0 || !orc13_alive[3] || campaign_objective_victory_text(orc13_status, 1, 13) != "Objectives met: Dalaran and the Alliance's defenders were destroyed." { fmt.println("Tides of Darkness Orc mission 13 did not complete after Dalaran fell:", orc13_status); return false }

	// Tides of Darkness Orc mission 8 requires destroying the Human Castle and
	// capturing the map's unique neutral Runestone object.
	orc8_world: Pud
	orc8_world.units = make([]Placed_Unit, 4)
	orc8_world.units[0] = Placed_Unit{kind=3, owner=0}
	orc8_world.units[1] = Placed_Unit{kind=90, owner=1}
	orc8_world.units[2] = Placed_Unit{kind=102, owner=7}
	orc8_world.units[3] = Placed_Unit{kind=57, owner=15}
	defer delete(orc8_world.units)
	orc8_alive := make([]bool, len(orc8_world.units))
	orc8_construction := make([]Construction_State, len(orc8_world.units))
	defer delete(orc8_alive)
	defer delete(orc8_construction)
	for &flag in orc8_alive { flag = true }
	orc8_hostiles: [16]bool
	orc8_hostiles[1] = true
	orc8_status := campaign_objective_status(&orc8_world, orc8_alive, orc8_construction, orc8_hostiles, 1, 8, 0)
	if orc8_status.result != .NONE || orc8_status.hostile_castles != 1 || orc8_status.runestone_captured || campaign_objective_description(1,8) != "Destroy the Human Castle and secure the Runestone." { fmt.println("Tides of Darkness Orc mission 8 objective baseline failed:", orc8_status); return false }
	orc8_alive[1] = false
	orc8_status = campaign_objective_status(&orc8_world, orc8_alive, orc8_construction, orc8_hostiles, 1, 8, 0)
	if orc8_status.result != .NONE || orc8_status.hostile_castles != 0 || orc8_status.runestone_captured { fmt.println("Tides of Darkness Orc mission 8 completed without securing the Runestone:", orc8_status); return false }
	orc8_world.units[2].owner = 0
	orc8_status = campaign_objective_status(&orc8_world, orc8_alive, orc8_construction, orc8_hostiles, 1, 8, 0)
	if orc8_status.result != .VICTORY || !orc8_status.runestone_captured || !orc8_alive[3] || campaign_objective_victory_text(orc8_status, 1, 8) != "Objectives met: the Human Castle was destroyed and the Runestone was secured." { fmt.println("Tides of Darkness Orc mission 8 did not complete after Castle destruction and Runestone capture:", orc8_status); return false }

	// Tides of Darkness Orc mission 9 starts with one Shipyard, so construction
	// of a second Shipyard and a Fortress must both finish before victory.
	orc9_world: Pud
	orc9_world.units = make([]Placed_Unit, 5)
	orc9_world.units[0] = Placed_Unit{kind=73, owner=5}
	orc9_world.units[1] = Placed_Unit{kind=73, owner=5}
	orc9_world.units[2] = Placed_Unit{kind=91, owner=5}
	orc9_world.units[3] = Placed_Unit{kind=1, owner=0}
	orc9_world.units[4] = Placed_Unit{kind=57, owner=15}
	defer delete(orc9_world.units)
	orc9_alive := make([]bool, len(orc9_world.units))
	orc9_construction := make([]Construction_State, len(orc9_world.units))
	defer delete(orc9_alive)
	defer delete(orc9_construction)
	for &flag in orc9_alive { flag = true }
	orc9_construction[1] = Construction_State{active=true}
	orc9_construction[2] = Construction_State{active=true}
	orc9_hostiles: [16]bool
	orc9_hostiles[0] = true
	orc9_status := campaign_objective_status(&orc9_world, orc9_alive, orc9_construction, orc9_hostiles, 1, 9, 5)
	if orc9_status.result != .NONE || orc9_status.shipyards != 1 || orc9_status.fortresses != 0 || campaign_objective_description(1,9) != "Build a Fortress and a Shipyard on the island at the mouth of Tyr's Bay." { fmt.println("Tides of Darkness Orc mission 9 objective baseline failed:", orc9_status); return false }
	orc9_construction[1].complete = true
	orc9_status = campaign_objective_status(&orc9_world, orc9_alive, orc9_construction, orc9_hostiles, 1, 9, 5)
	if orc9_status.result != .NONE || orc9_status.shipyards != 2 || orc9_status.fortresses != 0 { fmt.println("Tides of Darkness Orc mission 9 completed before its Fortress was built:", orc9_status); return false }
	orc9_construction[2].complete = true
	orc9_status = campaign_objective_status(&orc9_world, orc9_alive, orc9_construction, orc9_hostiles, 1, 9, 5)
	if orc9_status.result != .VICTORY || orc9_status.shipyards != 2 || orc9_status.fortresses != 1 || !orc9_alive[4] || campaign_objective_victory_text(orc9_status, 1, 9) != "Objectives met: a Fortress and a second Shipyard were completed." { fmt.println("Tides of Darkness Orc mission 9 did not complete after both structures finished:", orc9_status); return false }

	// Tides of Darkness Orc mission 3 needs a completed Shipyard and four
	// completed player-owned Oil Platforms; enemy units and neutral mines remain.
	orc3_world: Pud
	orc3_world.units = make([]Placed_Unit, 8)
	orc3_world.units[0] = Placed_Unit{kind=3, owner=5}
	orc3_world.units[1] = Placed_Unit{kind=73, owner=5}
	for i in 2..<6 { orc3_world.units[i] = Placed_Unit{kind=87, owner=5} }
	orc3_world.units[6] = Placed_Unit{kind=0, owner=1}
	orc3_world.units[7] = Placed_Unit{kind=57, owner=15}
	defer delete(orc3_world.units)
	orc3_alive := make([]bool, len(orc3_world.units))
	orc3_construction := make([]Construction_State, len(orc3_world.units))
	defer delete(orc3_alive)
	defer delete(orc3_construction)
	for &flag in orc3_alive { flag = true }
	for i in 1..<6 { orc3_construction[i] = Construction_State{active=true} }
	orc3_hostiles: [16]bool
	orc3_hostiles[1] = true
	orc3_status := campaign_objective_status(&orc3_world, orc3_alive, orc3_construction, orc3_hostiles, 1, 3, 5)
	if orc3_status.result != .NONE || orc3_status.shipyards != 0 || orc3_status.oil_platforms != 0 || campaign_objective_description(1,3) != "Build a Shipyard and four Oil Platforms." { fmt.println("Tides of Darkness Orc mission 3 objective baseline failed:", orc3_status); return false }
	orc3_construction[1].complete = true
	for i in 2..<5 { orc3_construction[i].complete = true }
	orc3_status = campaign_objective_status(&orc3_world, orc3_alive, orc3_construction, orc3_hostiles, 1, 3, 5)
	if orc3_status.result != .NONE || orc3_status.shipyards != 1 || orc3_status.oil_platforms != 3 { fmt.println("Tides of Darkness Orc mission 3 completed before the fourth Oil Platform:", orc3_status); return false }
	orc3_construction[5].complete = true
	orc3_status = campaign_objective_status(&orc3_world, orc3_alive, orc3_construction, orc3_hostiles, 1, 3, 5)
	if orc3_status.result != .VICTORY || orc3_status.shipyards != 1 || orc3_status.oil_platforms != 4 || !orc3_alive[6] || !orc3_alive[7] || campaign_objective_victory_text(orc3_status, 1, 3) != "Objectives met: one Shipyard and four Oil Platforms were completed." { fmt.println("Tides of Darkness Orc mission 3 did not complete after all construction finished:", orc3_status); return false }

	// Tides of Darkness Human mission 3 uses the Human Shipyard/Platform kinds
	// and the same explicit one-plus-four construction goal.
	human3_world: Pud
	human3_world.units = make([]Placed_Unit, 7)
	human3_world.units[0] = Placed_Unit{kind=72, owner=1}
	for i in 1..<5 { human3_world.units[i] = Placed_Unit{kind=86, owner=1} }
	human3_world.units[5] = Placed_Unit{kind=1, owner=0}
	human3_world.units[6] = Placed_Unit{kind=57, owner=15}
	defer delete(human3_world.units)
	human3_alive := make([]bool, len(human3_world.units))
	human3_construction := make([]Construction_State, len(human3_world.units))
	defer delete(human3_alive)
	defer delete(human3_construction)
	for &flag in human3_alive { flag = true }
	for i in 0..<5 { human3_construction[i] = Construction_State{active=true} }
	human3_hostiles: [16]bool
	human3_hostiles[0] = true
	human3_status := campaign_objective_status(&human3_world, human3_alive, human3_construction, human3_hostiles, 0, 3, 1)
	if human3_status.result != .NONE || human3_status.shipyards != 0 || human3_status.oil_platforms != 0 { fmt.println("Tides of Darkness Human mission 3 counted incomplete naval construction:", human3_status); return false }
	human3_construction[0].complete = true
	for i in 1..<4 { human3_construction[i].complete = true }
	human3_status = campaign_objective_status(&human3_world, human3_alive, human3_construction, human3_hostiles, 0, 3, 1)
	if human3_status.result != .NONE || human3_status.shipyards != 1 || human3_status.oil_platforms != 3 { fmt.println("Tides of Darkness Human mission 3 completed before its fourth Oil Platform:", human3_status); return false }
	human3_construction[4].complete = true
	human3_status = campaign_objective_status(&human3_world, human3_alive, human3_construction, human3_hostiles, 0, 3, 1)
	if human3_status.result != .VICTORY || human3_status.shipyards != 1 || human3_status.oil_platforms != 4 || !human3_alive[5] || !human3_alive[6] { fmt.println("Tides of Darkness Human mission 3 did not complete after all structures finished:", human3_status); return false }

	// Tides of Darkness Orc mission 6 escorts the unique kind-49 Cho'gall to
	// the neutral Circle of Power; his death fails the mission.
	orc6_world: Pud
	orc6_world.width, orc6_world.height = 10, 10
	orc6_world.terrain_flags = make([]u16, 100)
	defer delete(orc6_world.terrain_flags)
	orc6_world.units = make([]Placed_Unit, 3)
	orc6_world.units[0] = Placed_Unit{kind=49, owner=3}
	orc6_world.units[1] = Placed_Unit{kind=100, owner=15}
	orc6_world.units[2] = Placed_Unit{kind=1, owner=5}
	defer delete(orc6_world.units)
	orc6_assets := Unit_Assets{rules=make([]Unit_Rule, 101)}
	defer delete(orc6_assets.rules)
	orc6_assets.rules[49].footprint_w, orc6_assets.rules[49].footprint_h = 1, 1
	orc6_assets.rules[100].footprint_w, orc6_assets.rules[100].footprint_h = 1, 1
	orc6_alive := []bool{true, true, true}
	orc6_construction := make([]Construction_State, len(orc6_world.units))
	defer delete(orc6_construction)
	orc6_motions := []Native_Motion{{x=16,y=16}, {x=176,y=176}, {x=48,y=48}}
	orc6_hostiles: [16]bool
	orc6_hostiles[0] = true
	orc6_status := campaign_objective_status_with_motions(&orc6_world, &orc6_assets, orc6_alive, orc6_construction, orc6_motions, orc6_hostiles, 1, 6, 5)
	if orc6_status.result != .NONE || !orc6_status.chogall_alive || orc6_status.chogall_at_circle || campaign_objective_description(1,6) != "Escort Cho'gall to the Circle of Power at Grim Batol." { fmt.println("Tides of Darkness Orc mission 6 escort baseline failed:", orc6_status); return false }
	orc6_motions[0].x, orc6_motions[0].y = 144, 176
	orc6_status = campaign_objective_status_with_motions(&orc6_world, &orc6_assets, orc6_alive, orc6_construction, orc6_motions, orc6_hostiles, 1, 6, 5)
	if orc6_status.result != .VICTORY || !orc6_status.chogall_at_circle || campaign_objective_victory_text(orc6_status, 1, 6) != "Objectives met: Cho'gall reached the Circle of Power at Grim Batol." { fmt.println("Tides of Darkness Orc mission 6 did not complete when Cho'gall reached the Circle:", orc6_status); return false }
	orc6_alive[0] = false
	orc6_status = campaign_objective_status_with_motions(&orc6_world, &orc6_assets, orc6_alive, orc6_construction, orc6_motions, orc6_hostiles, 1, 6, 5)
	if orc6_status.result != .DEFEAT || campaign_objective_defeat_text(orc6_status, 1, 6) != "Cho'gall was lost." { fmt.println("Tides of Darkness Orc mission 6 did not fail after Cho'gall died:", orc6_status); return false }
	orc6_alive[0] = true
	orc6_motions[0].x, orc6_motions[0].y = 16, 16
	escort_orders := make([]Move_Order, len(orc6_world.units))
	escort_attacks := make([]Attack_Order, len(orc6_world.units))
	escort_build_orders := make([]Build_Order, len(orc6_world.units))
	escort_harvest_orders := make([]Harvest_Order, len(orc6_world.units))
	defer { delete(escort_orders); delete(escort_attacks); delete(escort_build_orders); delete(escort_harvest_orders) }
	if !start_objective_destination_order(&orc6_world, &orc6_assets, orc6_motions, orc6_alive, escort_orders, escort_attacks, escort_build_orders, escort_harvest_orders, 0, 1, 1, 6) || !escort_orders[0].active { fmt.println("Cho'gall could not receive a route to the Circle of Power."); return false }

	// Tides of Darkness Orc mission 2 rescues the unique kind-53 Zul'jin from
	// slot 2, then returns him to the neutral Circle of Power.
	orc2_world: Pud
	orc2_world.width, orc2_world.height = 10, 10
	orc2_world.terrain_flags = make([]u16, 100)
	defer delete(orc2_world.terrain_flags)
	orc2_world.units = make([]Placed_Unit, 4)
	orc2_world.units[0] = Placed_Unit{kind=3, owner=0}
	orc2_world.units[1] = Placed_Unit{kind=53, owner=2}
	orc2_world.units[2] = Placed_Unit{kind=100, owner=15}
	orc2_world.units[3] = Placed_Unit{x=8,y=8,kind=57,owner=15}
	defer delete(orc2_world.units)
	orc2_assets := Unit_Assets{rules=make([]Unit_Rule, 101)}
	defer delete(orc2_assets.rules)
	orc2_assets.rules[3].footprint_w, orc2_assets.rules[3].footprint_h = 1, 1
	orc2_assets.rules[53].footprint_w, orc2_assets.rules[53].footprint_h = 1, 1
	orc2_assets.rules[100].footprint_w, orc2_assets.rules[100].footprint_h = 1, 1
	orc2_alive := []bool{true, true, true, true}
	orc2_construction := make([]Construction_State, len(orc2_world.units))
	defer delete(orc2_construction)
	orc2_motions := []Native_Motion{{x=16,y=16}, {x=80,y=16}, {x=176,y=176}, {x=272,y=272}}
	orc2_hostiles: [16]bool
	orc2_hostiles[1] = true
	orc2_status := campaign_objective_status_with_motions(&orc2_world, &orc2_assets, orc2_alive, orc2_construction, orc2_motions, orc2_hostiles, 1, 2, 0)
	if orc2_status.result != .NONE || !orc2_status.zuljin_alive || orc2_status.zuljin_rescued || campaign_objective_description(1,2) != "Rescue Zuljin and return him to the Circle of Power." { fmt.println("Tides of Darkness Orc mission 2 rescue baseline failed:", orc2_status); return false }
	orc2_world.units[1].owner = 0
	orc2_status = campaign_objective_status_with_motions(&orc2_world, &orc2_assets, orc2_alive, orc2_construction, orc2_motions, orc2_hostiles, 1, 2, 0)
	if orc2_status.result != .NONE || !orc2_status.zuljin_rescued || orc2_status.zuljin_at_circle { fmt.println("Tides of Darkness Orc mission 2 completed without returning Zul'jin:", orc2_status); return false }
	orc2_move_orders := make([]Move_Order, len(orc2_world.units))
	orc2_attacks := make([]Attack_Order, len(orc2_world.units))
	orc2_build_orders := make([]Build_Order, len(orc2_world.units))
	orc2_harvest_orders := make([]Harvest_Order, len(orc2_world.units))
	defer { delete(orc2_move_orders); delete(orc2_attacks); delete(orc2_build_orders); delete(orc2_harvest_orders) }
	if !start_objective_destination_order(&orc2_world, &orc2_assets, orc2_motions, orc2_alive, orc2_move_orders, orc2_attacks, orc2_build_orders, orc2_harvest_orders, 1, 2, 1, 2) || !orc2_move_orders[1].active { fmt.println("Rescued Zul'jin could not receive a route to the Circle of Power."); return false }
	orc2_motions[1].x, orc2_motions[1].y = 144, 176
	orc2_status = campaign_objective_status_with_motions(&orc2_world, &orc2_assets, orc2_alive, orc2_construction, orc2_motions, orc2_hostiles, 1, 2, 0)
	if orc2_status.result != .VICTORY || !orc2_status.zuljin_at_circle || campaign_objective_victory_text(orc2_status, 1, 2) != "Objectives met: Zul'jin was rescued and returned to the Circle of Power." { fmt.println("Tides of Darkness Orc mission 2 did not complete when Zul'jin returned:", orc2_status); return false }
	orc2_alive[1] = false
	orc2_status = campaign_objective_status_with_motions(&orc2_world, &orc2_assets, orc2_alive, orc2_construction, orc2_motions, orc2_hostiles, 1, 2, 0)
	if orc2_status.result != .DEFEAT || campaign_objective_defeat_text(orc2_status, 1, 2) != "Zul'jin was lost." { fmt.println("Tides of Darkness Orc mission 2 did not fail after Zul'jin died:", orc2_status); return false }

	// Tides of Darkness Human mission 2 identifies its six captive Archers by
	// their installed PUD positions, excluding the player's own Elven units.
	human2_world: Pud
	human2_world.width, human2_world.height = 10, 10
	human2_world.terrain_flags = make([]u16, 100)
	defer delete(human2_world.terrain_flags)
	human2_world.units = make([]Placed_Unit, 4)
	human2_world.units[0] = Placed_Unit{kind=2, owner=1}
	human2_world.units[1] = Placed_Unit{x=4,y=3,kind=8,owner=6}
	human2_world.units[2] = Placed_Unit{x=8,y=8,kind=100,owner=15}
	human2_world.units[3] = Placed_Unit{x=0,y=9,kind=8,owner=1}
	defer delete(human2_world.units)
	human2_assets := Unit_Assets{rules=make([]Unit_Rule, 101)}
	defer delete(human2_assets.rules)
	human2_assets.rules[2].footprint_w, human2_assets.rules[2].footprint_h = 1, 1
	human2_assets.rules[8].footprint_w, human2_assets.rules[8].footprint_h = 1, 1
	human2_assets.rules[100].footprint_w, human2_assets.rules[100].footprint_h = 1, 1
	human2_alive := []bool{true,true,true,true}
	human2_construction := make([]Construction_State, len(human2_world.units))
	defer delete(human2_construction)
	human2_motions := []Native_Motion{{x=16,y=16},{x=144,y=112},{x=272,y=272},{x=16,y=304}}
	human2_hostiles: [16]bool
	human2_hostiles[0] = true
	human2_status := campaign_objective_status_with_motions(&human2_world, &human2_assets, human2_alive, human2_construction, human2_motions, human2_hostiles, 0, 2, 1)
	if human2_status.result != .NONE || !human2_status.elven_archer_alive || human2_status.elven_archer_rescued || campaign_objective_description(0,2) != "Rescue a captured Elven Archer and return him to the Circle of Power." { fmt.println("Tides of Darkness Human mission 2 did not identify the captive Archer:", human2_status); return false }
	human2_orders := make([]Move_Order, len(human2_world.units))
	human2_attacks := make([]Attack_Order, len(human2_world.units))
	human2_build_orders := make([]Build_Order, len(human2_world.units))
	human2_harvest_orders := make([]Harvest_Order, len(human2_world.units))
	human2_capture_targets := make([]int, len(human2_world.units))
	for &target in human2_capture_targets { target = -1 }
	defer { delete(human2_orders); delete(human2_attacks); delete(human2_build_orders); delete(human2_harvest_orders); delete(human2_capture_targets) }
	if !start_objective_capture_order(&human2_world, &human2_assets, human2_motions, human2_alive, human2_orders, human2_attacks, human2_build_orders, human2_harvest_orders, human2_capture_targets, 0, 1, 0, 2) || !human2_orders[0].active { fmt.println("A unit could not receive a route to rescue the captured Elven Archer."); return false }
	human2_motions[0].x, human2_motions[0].y = 112, 112
	if advance_objective_capture_orders(&human2_world, &human2_assets, human2_motions, human2_alive, human2_orders, human2_attacks, human2_capture_targets, 1, 0, 2) != 1 || human2_world.units[1].owner != 1 { fmt.println("A unit at the captive Archer did not rescue him."); return false }
	human2_status = campaign_objective_status_with_motions(&human2_world, &human2_assets, human2_alive, human2_construction, human2_motions, human2_hostiles, 0, 2, 1)
	if human2_status.result != .NONE || !human2_status.elven_archer_rescued { fmt.println("Tides of Darkness Human mission 2 did not record the rescued Archer:", human2_status); return false }
	if !start_objective_destination_order(&human2_world, &human2_assets, human2_motions, human2_alive, human2_orders, human2_attacks, human2_build_orders, human2_harvest_orders, 1, 2, 0, 2) || !human2_orders[1].active { fmt.println("The rescued Archer could not receive a route to the Circle of Power."); return false }
	human2_motions[1].x, human2_motions[1].y = 240, 272
	human2_status = campaign_objective_status_with_motions(&human2_world, &human2_assets, human2_alive, human2_construction, human2_motions, human2_hostiles, 0, 2, 1)
	if human2_status.result != .VICTORY || !human2_status.elven_archer_at_circle || !human2_alive[3] { fmt.println("Tides of Darkness Human mission 2 did not complete when the rescued Archer returned:", human2_status); return false }
	human2_alive[1] = false
	human2_status = campaign_objective_status_with_motions(&human2_world, &human2_assets, human2_alive, human2_construction, human2_motions, human2_hostiles, 0, 2, 1)
	if human2_status.result != .DEFEAT || campaign_objective_defeat_text(human2_status, 0, 2) != "The captured Elven Archer was lost." { fmt.println("Tides of Darkness Human mission 2 did not fail after the rescued Archer died:", human2_status); return false }

	// Tides of Darkness Human mission 9's unique neutral kind-52 Uther must be
	// recovered and escorted to the Circle of Power.
	human9_world: Pud
	human9_world.width, human9_world.height = 96, 96
	human9_world.terrain_flags = make([]u16, 96*96)
	defer delete(human9_world.terrain_flags)
	human9_world.units = make([]Placed_Unit, 3)
	human9_world.units[0] = Placed_Unit{x=0,y=0,kind=2,owner=6}
	human9_world.units[1] = Placed_Unit{x=12,y=6,kind=52,owner=3}
	human9_world.units[2] = Placed_Unit{x=90,y=89,kind=100,owner=15}
	defer delete(human9_world.units)
	human9_assets := Unit_Assets{rules=make([]Unit_Rule, 101)}
	defer delete(human9_assets.rules)
	human9_assets.rules[2].footprint_w, human9_assets.rules[2].footprint_h = 1, 1
	human9_assets.rules[52].footprint_w, human9_assets.rules[52].footprint_h = 1, 1
	human9_assets.rules[100].footprint_w, human9_assets.rules[100].footprint_h = 1, 1
	human9_alive := []bool{true,true,true}
	human9_construction := make([]Construction_State, len(human9_world.units))
	defer delete(human9_construction)
	human9_motions := []Native_Motion{{x=16,y=16},{x=400,y=208},{x=2896,y=2864}}
	human9_hostiles: [16]bool
	human9_hostiles[1] = true
	human9_status := campaign_objective_status_with_motions(&human9_world, &human9_assets, human9_alive, human9_construction, human9_motions, human9_hostiles, 0, 9, 6)
	if human9_status.result != .NONE || !human9_status.uther_alive || human9_status.uther_rescued || campaign_objective_description(0,9) != "Escort Uther the Lightbringer to the Circle of Power at Caer Darrow." { fmt.println("Tides of Darkness Human mission 9 did not identify Uther:", human9_status); return false }
	human9_orders := make([]Move_Order, len(human9_world.units))
	human9_attacks := make([]Attack_Order, len(human9_world.units))
	human9_build_orders := make([]Build_Order, len(human9_world.units))
	human9_harvest_orders := make([]Harvest_Order, len(human9_world.units))
	human9_capture_targets := make([]int, len(human9_world.units))
	for &target in human9_capture_targets { target = -1 }
	defer { delete(human9_orders); delete(human9_attacks); delete(human9_build_orders); delete(human9_harvest_orders); delete(human9_capture_targets) }
	if !start_objective_capture_order(&human9_world, &human9_assets, human9_motions, human9_alive, human9_orders, human9_attacks, human9_build_orders, human9_harvest_orders, human9_capture_targets, 0, 1, 0, 9) || !human9_orders[0].active { fmt.println("A unit could not receive a route to Uther."); return false }
	human9_motions[0].x, human9_motions[0].y = 368, 208
	if advance_objective_capture_orders(&human9_world, &human9_assets, human9_motions, human9_alive, human9_orders, human9_attacks, human9_capture_targets, 6, 0, 9) != 1 || int(human9_world.units[1].owner) != 6 { fmt.println("A unit at Uther did not recover him."); return false }
	human9_status = campaign_objective_status_with_motions(&human9_world, &human9_assets, human9_alive, human9_construction, human9_motions, human9_hostiles, 0, 9, 6)
	if human9_status.result != .NONE || !human9_status.uther_rescued { fmt.println("Tides of Darkness Human mission 9 did not record Uther's rescue:", human9_status); return false }
	if !start_objective_destination_order(&human9_world, &human9_assets, human9_motions, human9_alive, human9_orders, human9_attacks, human9_build_orders, human9_harvest_orders, 1, 2, 0, 9) || !human9_orders[1].active { fmt.println("Uther could not receive a route to the Circle of Power."); return false }
	human9_motions[1].x, human9_motions[1].y = 2864, 2864
	human9_status = campaign_objective_status_with_motions(&human9_world, &human9_assets, human9_alive, human9_construction, human9_motions, human9_hostiles, 0, 9, 6)
	if human9_status.result != .VICTORY || !human9_status.uther_at_circle { fmt.println("Tides of Darkness Human mission 9 did not complete when Uther reached the Circle:", human9_status); return false }
	human9_alive[1] = false
	human9_status = campaign_objective_status_with_motions(&human9_world, &human9_assets, human9_alive, human9_construction, human9_motions, human9_hostiles, 0, 9, 6)
	if human9_status.result != .DEFEAT || campaign_objective_defeat_text(human9_status, 0, 9) != "Uther the Lightbringer was lost." { fmt.println("Tides of Darkness Human mission 9 did not fail after Uther died:", human9_status); return false }

	// Tides of Darkness Human mission 10 moves four Alterac Peasants through a
	// Human Transport and unloads them beside the Circle of Power.
	human10_world: Pud
	human10_world.width, human10_world.height = 128, 128
	human10_world.terrain_flags = make([]u16, 128*128)
	human10_world.region_ids = make([]u16, 128*128)
	defer {delete(human10_world.terrain_flags);delete(human10_world.region_ids)}
	human10_world.units = make([]Placed_Unit, 6)
	human10_world.units[0] = Placed_Unit{x=20,y=20,kind=28,owner=6}
	human10_world.units[1] = Placed_Unit{x=110,y=110,kind=2,owner=4}
	human10_world.units[2] = Placed_Unit{x=111,y=110,kind=2,owner=4}
	human10_world.units[3] = Placed_Unit{x=110,y=111,kind=2,owner=4}
	human10_world.units[4] = Placed_Unit{x=111,y=111,kind=2,owner=4}
	human10_world.units[5] = Placed_Unit{x=10,y=10,kind=100,owner=15}
	defer delete(human10_world.units)
	human10_masks:=[1]u16{2510};human10_movement_flags:[1]u16
	human10_assets := Unit_Assets{rules=make([]Unit_Rule, 101),movement_masks=human10_masks[:],movement_flags=human10_movement_flags[:]}
	defer delete(human10_assets.rules)
	human10_kinds := [3]int{2,28,100}
	for kind in human10_kinds { human10_assets.rules[kind].footprint_w, human10_assets.rules[kind].footprint_h = 1, 1 }
	human10_alive := []bool{true,true,true,true,true,true}
	human10_construction := make([]Construction_State, len(human10_world.units))
	defer delete(human10_construction)
	human10_motions := []Native_Motion{{x=656,y=656},{x=3536,y=3536},{x=3568,y=3536},{x=3536,y=3568},{x=3568,y=3568},{x=336,y=336}}
	human10_hostiles: [16]bool
	human10_tasks := []int{CAMPAIGN_TRANSPORT_TASK_IDLE,CAMPAIGN_TRANSPORT_TASK_IDLE,CAMPAIGN_TRANSPORT_TASK_IDLE,CAMPAIGN_TRANSPORT_TASK_IDLE,CAMPAIGN_TRANSPORT_TASK_IDLE,CAMPAIGN_TRANSPORT_TASK_IDLE}
	human10_carriers := []int{CAMPAIGN_TRANSPORT_TASK_IDLE,CAMPAIGN_TRANSPORT_TASK_IDLE,CAMPAIGN_TRANSPORT_TASK_IDLE,CAMPAIGN_TRANSPORT_TASK_IDLE,CAMPAIGN_TRANSPORT_TASK_IDLE,CAMPAIGN_TRANSPORT_TASK_IDLE}
	human10_delivered := []bool{false,false,false,false,false,false}
	human10_orders := make([]Move_Order, len(human10_world.units))
	human10_attacks := make([]Attack_Order, len(human10_world.units))
	human10_build_orders := make([]Build_Order, len(human10_world.units))
	human10_harvest_orders := make([]Harvest_Order, len(human10_world.units))
	defer { delete(human10_orders); delete(human10_attacks); delete(human10_build_orders); delete(human10_harvest_orders) }
	human10_status := campaign_objective_status_with_transport_cargo(&human10_world, &human10_assets, human10_alive, human10_construction, human10_motions, human10_hostiles, human10_carriers, human10_delivered, 0, 10, 6)
	if human10_status.result != .NONE || human10_status.transports_built != 1 || human10_status.traitors_available != 4 || campaign_objective_description(0,10) != "Build a Transport and deliver four Alterac traitors to the Circle of Power at Stratholme." { fmt.println("Tides of Darkness Human mission 10 objective baseline failed:", human10_status); return false }
	for passenger in 1..=4 {
		if !start_human10_transport_load_order(&human10_world, &human10_assets, human10_motions, human10_alive, human10_orders, human10_attacks, human10_build_orders, human10_harvest_orders, human10_tasks, human10_carriers, human10_delivered, 0, passenger, 6) { fmt.println("A Transport could not route to an Alterac traitor:", passenger); return false }
		human10_motions[0].x = i16((int(human10_world.units[passenger].x)-1)*32+16)
		human10_motions[0].y = i16(int(human10_world.units[passenger].y)*32+16)
		if advance_human10_transport_tasks(&human10_world, &human10_assets, human10_motions, human10_alive, human10_orders, human10_attacks, human10_tasks, human10_carriers, human10_delivered, 6) != 1 || human10_alive[passenger] || human10_carriers[passenger] != 0 { fmt.println("A Transport did not load an Alterac traitor:", passenger); return false }
	}
	human10_status = campaign_objective_status_with_transport_cargo(&human10_world, &human10_assets, human10_alive, human10_construction, human10_motions, human10_hostiles, human10_carriers, human10_delivered, 0, 10, 6)
	if human10_status.result != .NONE || human10_status.traitors_delivered != 0 || human10_status.traitors_available != 4 { fmt.println("Tides of Darkness Human mission 10 did not preserve loaded traitors as viable:", human10_status); return false }
	if !start_objective_destination_order(&human10_world, &human10_assets, human10_motions, human10_alive, human10_orders, human10_attacks, human10_build_orders, human10_harvest_orders, 0, 5, 0, 10) { fmt.println("The Transport could not receive a route to Stratholme."); return false }
	human10_tasks[0] = CAMPAIGN_TRANSPORT_TASK_UNLOAD
	human10_motions[0].x, human10_motions[0].y = 304, 336
	human10_world.terrain_flags[10*128+9]=2
	if advance_human10_transport_tasks(&human10_world, &human10_assets, human10_motions, human10_alive, human10_orders, human10_attacks, human10_tasks, human10_carriers, human10_delivered, 6) != 4 { fmt.println("The Transport did not unload its four passengers at Stratholme."); return false }
	human10_status = campaign_objective_status_with_transport_cargo(&human10_world, &human10_assets, human10_alive, human10_construction, human10_motions, human10_hostiles, human10_carriers, human10_delivered, 0, 10, 6)
	human10_world.units[0].kind = 2
	human10_status = campaign_objective_status_with_transport_cargo(&human10_world, &human10_assets, human10_alive, human10_construction, human10_motions, human10_hostiles, human10_carriers, human10_delivered, 0, 10, 6)
	if human10_status.result != .NONE || human10_status.transports_built != 0 { fmt.println("Tides of Darkness Human mission 10 completed without a Transport:", human10_status); return false }
	human10_world.units[0].kind = 28
	human10_status = campaign_objective_status_with_transport_cargo(&human10_world, &human10_assets, human10_alive, human10_construction, human10_motions, human10_hostiles, human10_carriers, human10_delivered, 0, 10, 6)
	if human10_status.result != .VICTORY || human10_status.traitors_delivered != 4 || human10_status.transports_built != 1 { fmt.println("Tides of Darkness Human mission 10 did not complete after delivery:", human10_status); return false }

	// Tides of Darkness Orc mission 7 requires recapturing both neutral-slot
	// Orc Transports and eliminating the active Stromgarde player.
	orc7_world: Pud
	orc7_world.units = make([]Placed_Unit, 6)
	orc7_world.units[0] = Placed_Unit{kind=3, owner=5}
	orc7_world.units[1] = Placed_Unit{x=110,y=112,kind=29,owner=2}
	orc7_world.units[2] = Placed_Unit{x=108,y=114,kind=29,owner=2}
	orc7_world.units[3] = Placed_Unit{kind=0, owner=0}
	orc7_world.units[4] = Placed_Unit{kind=8, owner=0}
	orc7_world.units[5] = Placed_Unit{kind=57, owner=15}
	defer delete(orc7_world.units)
	orc7_alive := make([]bool, len(orc7_world.units))
	orc7_construction := make([]Construction_State, len(orc7_world.units))
	defer delete(orc7_alive)
	defer delete(orc7_construction)
	for &flag in orc7_alive { flag = true }
	orc7_hostiles: [16]bool
	orc7_hostiles[0] = true
	orc7_status := campaign_objective_status(&orc7_world, orc7_alive, orc7_construction, orc7_hostiles, 1, 7, 5)
	if orc7_status.result != .NONE || orc7_status.recaptured_transports != 0 || orc7_status.hostile_units != 2 || campaign_objective_description(1,7) != "Recapture the Orc Transports and destroy Stromgarde." { fmt.println("Tides of Darkness Orc mission 7 objective baseline failed:", orc7_status); return false }
	orc7_world.units[1].owner = 5
	orc7_status = campaign_objective_status(&orc7_world, orc7_alive, orc7_construction, orc7_hostiles, 1, 7, 5)
	if orc7_status.result != .NONE || orc7_status.recaptured_transports != 1 || orc7_status.hostile_units != 2 { fmt.println("Tides of Darkness Orc mission 7 miscounted a recaptured Transport:", orc7_status); return false }
	orc7_alive[3], orc7_alive[4] = false, false
	orc7_status = campaign_objective_status(&orc7_world, orc7_alive, orc7_construction, orc7_hostiles, 1, 7, 5)
	if orc7_status.result != .NONE || orc7_status.hostile_units != 0 || orc7_status.recaptured_transports != 1 { fmt.println("Tides of Darkness Orc mission 7 completed before both Transports were recaptured:", orc7_status); return false }
	orc7_world.units[2].owner = 5
	orc7_status = campaign_objective_status(&orc7_world, orc7_alive, orc7_construction, orc7_hostiles, 1, 7, 5)
	if orc7_status.result != .VICTORY || orc7_status.recaptured_transports != 2 || orc7_status.hostile_units != 0 || !orc7_alive[5] || campaign_objective_victory_text(orc7_status, 1, 7) != "Objectives met: both Orc Transports were recaptured and Stromgarde was destroyed." { fmt.println("Tides of Darkness Orc mission 7 did not complete after both objectives:", orc7_status); return false }

	// Tides of Darkness Human mission 12 destroys three hostile target classes,
	// while enemy Refineries and ordinary troops may remain on the map.
	human12_world: Pud
	human12_world.units = make([]Placed_Unit, 10)
	human12_world.units[0] = Placed_Unit{kind=2, owner=1}
	human12_world.units[1] = Placed_Unit{kind=29, owner=0}
	for i in 2..<5 { human12_world.units[i] = Placed_Unit{kind=87, owner=0} }
	for i in 5..<7 { human12_world.units[i] = Placed_Unit{kind=73, owner=0} }
	human12_world.units[7] = Placed_Unit{kind=85, owner=0}
	human12_world.units[8] = Placed_Unit{kind=3, owner=0}
	human12_world.units[9] = Placed_Unit{kind=79, owner=0}
	defer delete(human12_world.units)
	human12_alive := make([]bool, len(human12_world.units))
	human12_construction := make([]Construction_State, len(human12_world.units))
	defer delete(human12_alive)
	defer delete(human12_construction)
	for &flag in human12_alive { flag = true }
	human12_hostiles: [16]bool
	human12_hostiles[0] = true
	human12_status := campaign_objective_status(&human12_world, human12_alive, human12_construction, human12_hostiles, 0, 12, 1)
	if human12_status.result != .NONE || human12_status.hostile_transports != 1 || human12_status.hostile_derricks != 3 || human12_status.hostile_shipyards != 2 { fmt.println("Human mission 12 target counters failed:", human12_status); return false }
	human12_alive[1] = false
	for i in 2..<5 { human12_alive[i] = false }
	for i in 5..<7 { human12_alive[i] = false }
	human12_status = campaign_objective_status(&human12_world, human12_alive, human12_construction, human12_hostiles, 0, 12, 1)
	if human12_status.result != .VICTORY || human12_status.hostile_units != 3 { fmt.println("Human mission 12 incorrectly required unrelated enemy Refineries, Foundries, or troops to be eliminated:", human12_status); return false }

	// Tides of Darkness Human mission 14 ends when its neutral-slot Great Portal
	// (kind 101) is destroyed, even with hostile defenders still alive.
	human14_world: Pud
	human14_world.units = make([]Placed_Unit, 3)
	human14_world.units[0] = Placed_Unit{kind=2, owner=1}
	human14_world.units[1] = Placed_Unit{kind=3, owner=0}
	human14_world.units[2] = Placed_Unit{kind=101, owner=15}
	defer delete(human14_world.units)
	human14_alive := make([]bool, len(human14_world.units))
	human14_construction := make([]Construction_State, len(human14_world.units))
	defer delete(human14_alive)
	defer delete(human14_construction)
	for &flag in human14_alive { flag = true }
	human14_hostiles: [16]bool
	human14_hostiles[0] = true
	human14_status := campaign_objective_status(&human14_world, human14_alive, human14_construction, human14_hostiles, 0, 14, 1)
	if human14_status.result != .NONE || !human14_status.great_portal_alive { fmt.println("Human mission 14 did not detect the Great Portal:", human14_status); return false }
	human14_alive[2] = false
	human14_status = campaign_objective_status(&human14_world, human14_alive, human14_construction, human14_hostiles, 0, 14, 1)
	if human14_status.result != .VICTORY || human14_status.hostile_units != 1 || human14_status.great_portal_alive || campaign_objective_victory_text(human14_status, 0, 14) != "Objectives met: the Great Portal was destroyed." { fmt.println("Human mission 14 did not complete on Great Portal destruction:", human14_status); return false }

	// Beyond the Dark Portal Orc mission 4 eliminates the human players while
	// preserving Teron Gorefiend, whose unique PUD slot is 7.
	xorc4_world: Pud
	xorc4_world.units = make([]Placed_Unit, 5)
	xorc4_world.units[0] = Placed_Unit{kind=3, owner=5}
	xorc4_world.units[1] = Placed_Unit{kind=2, owner=1}
	xorc4_world.units[2] = Placed_Unit{kind=4, owner=2}
	xorc4_world.units[3] = Placed_Unit{kind=6, owner=3}
	xorc4_world.units[4] = Placed_Unit{kind=21, owner=7}
	defer delete(xorc4_world.units)
	xorc4_alive := make([]bool, len(xorc4_world.units))
	xorc4_construction := make([]Construction_State, len(xorc4_world.units))
	defer delete(xorc4_alive)
	defer delete(xorc4_construction)
	for &flag in xorc4_alive { flag = true }
	xorc4_hostiles: [16]bool
	xorc4_hostiles[1], xorc4_hostiles[2], xorc4_hostiles[3] = true, true, true
	xorc4_status := campaign_objective_status(&xorc4_world, xorc4_alive, xorc4_construction, xorc4_hostiles, 3, 4, 5)
	if xorc4_status.result != .NONE || xorc4_status.hostile_units != 3 || !xorc4_status.teron_alive || campaign_objective_description(3,4) != "Destroy the Humans. Teron must survive." { fmt.println("Beyond the Dark Portal Orc mission 4 objective baseline failed:", xorc4_status); return false }
	xorc4_alive[1], xorc4_alive[2], xorc4_alive[3] = false, false, false
	xorc4_status = campaign_objective_status(&xorc4_world, xorc4_alive, xorc4_construction, xorc4_hostiles, 3, 4, 5)
	if xorc4_status.result != .VICTORY || !xorc4_status.teron_alive || campaign_objective_victory_text(xorc4_status, 3, 4) != "Objectives met: all human forces defeated; Teron survived." { fmt.println("Beyond the Dark Portal Orc mission 4 did not complete with Teron alive:", xorc4_status); return false }
	xorc4_alive[4] = false
	xorc4_status = campaign_objective_status(&xorc4_world, xorc4_alive, xorc4_construction, xorc4_hostiles, 3, 4, 5)
	if xorc4_status.result != .DEFEAT || campaign_objective_defeat_text(xorc4_status, 3, 4) != "Teron Gorefiend was lost." { fmt.println("Teron's death did not fail Beyond the Dark Portal Orc mission 4:", xorc4_status); return false }

	// Beyond the Dark Portal Orc mission 7 needs five completed Orc Shipyards
	// and every hostile naval unit; enemy aircraft and ground units may remain.
	xorc7_world: Pud
	xorc7_world.units = make([]Placed_Unit, 11)
	xorc7_world.units[0] = Placed_Unit{kind=3, owner=5}
	for i in 1..=5 { xorc7_world.units[i] = Placed_Unit{kind=73, owner=5} }
	xorc7_world.units[6] = Placed_Unit{kind=78, owner=5}
	xorc7_world.units[7] = Placed_Unit{kind=30, owner=2}
	xorc7_world.units[8] = Placed_Unit{kind=40, owner=2}
	xorc7_world.units[9] = Placed_Unit{kind=58, owner=2}
	xorc7_world.units[10] = Placed_Unit{kind=79, owner=2}
	defer delete(xorc7_world.units)
	xorc7_alive := make([]bool, len(xorc7_world.units))
	xorc7_construction := make([]Construction_State, len(xorc7_world.units))
	defer delete(xorc7_alive)
	defer delete(xorc7_construction)
	for &flag in xorc7_alive { flag = true }
	xorc7_construction[4] = Construction_State{active=true}
	xorc7_construction[5] = Construction_State{active=true}
	xorc7_hostiles: [16]bool
	xorc7_hostiles[2] = true
	xorc7_status := campaign_objective_status(&xorc7_world, xorc7_alive, xorc7_construction, xorc7_hostiles, 3, 7, 5)
	if xorc7_status.result != .NONE || xorc7_status.shipyards != 3 || xorc7_status.hostile_ships != 1 || campaign_objective_description(3,7) != "Build five Shipyards and destroy all enemy ships." { fmt.println("Beyond the Dark Portal Orc mission 7 objective baseline failed:", xorc7_status); return false }
	xorc7_construction[4].complete = true
	xorc7_construction[5].complete = true
	xorc7_status = campaign_objective_status(&xorc7_world, xorc7_alive, xorc7_construction, xorc7_hostiles, 3, 7, 5)
	if xorc7_status.result != .NONE || xorc7_status.shipyards != 5 { fmt.println("Beyond the Dark Portal Orc mission 7 counted incomplete or unrelated buildings as Shipyards:", xorc7_status); return false }
	xorc7_alive[7] = false
	xorc7_status = campaign_objective_status(&xorc7_world, xorc7_alive, xorc7_construction, xorc7_hostiles, 3, 7, 5)
	if xorc7_status.result != .VICTORY || xorc7_status.hostile_ships != 0 || xorc7_status.hostile_units != 3 { fmt.println("Beyond the Dark Portal Orc mission 7 did not complete on the last ship while other enemies remained:", xorc7_status); return false }

	// Beyond the Dark Portal Orc mission 12 requires both capture of the unique
	// neutral Dark Portal and elimination of every active Human force.
	xorc12_world: Pud
	xorc12_world.units = make([]Placed_Unit, 7)
	xorc12_world.units[0] = Placed_Unit{kind=3, owner=5}
	xorc12_world.units[1] = Placed_Unit{kind=101, owner=15}
	xorc12_world.units[2] = Placed_Unit{kind=1, owner=1}
	xorc12_world.units[3] = Placed_Unit{kind=2, owner=2}
	xorc12_world.units[4] = Placed_Unit{kind=4, owner=3}
	xorc12_world.units[5] = Placed_Unit{kind=6, owner=6}
	xorc12_world.units[6] = Placed_Unit{kind=57, owner=0}
	defer delete(xorc12_world.units)
	xorc12_alive := make([]bool, len(xorc12_world.units))
	xorc12_construction := make([]Construction_State, len(xorc12_world.units))
	defer delete(xorc12_alive)
	defer delete(xorc12_construction)
	for &flag in xorc12_alive { flag = true }
	xorc12_hostiles: [16]bool
	xorc12_hostiles[1], xorc12_hostiles[2], xorc12_hostiles[3], xorc12_hostiles[6] = true, true, true, true
	xorc12_status := campaign_objective_status(&xorc12_world, xorc12_alive, xorc12_construction, xorc12_hostiles, 3, 12, 5)
	if xorc12_status.result != .NONE || xorc12_status.dark_portal_captured || xorc12_status.hostile_units != 4 || campaign_objective_description(3,12) != "Capture the Dark Portal and destroy all Humans." { fmt.println("Beyond the Dark Portal Orc mission 12 objective baseline failed:", xorc12_status); return false }
	xorc12_alive[2], xorc12_alive[3], xorc12_alive[4], xorc12_alive[5] = false, false, false, false
	xorc12_status = campaign_objective_status(&xorc12_world, xorc12_alive, xorc12_construction, xorc12_hostiles, 3, 12, 5)
	if xorc12_status.result != .NONE || xorc12_status.dark_portal_captured || xorc12_status.hostile_units != 0 { fmt.println("Beyond the Dark Portal Orc mission 12 completed without capturing the Dark Portal:", xorc12_status); return false }
	xorc12_world.units[1].owner = 5
	xorc12_status = campaign_objective_status(&xorc12_world, xorc12_alive, xorc12_construction, xorc12_hostiles, 3, 12, 5)
	if xorc12_status.result != .VICTORY || !xorc12_status.dark_portal_captured || campaign_objective_victory_text(xorc12_status, 3, 12) != "Objectives met: the Dark Portal was captured and all Humans were destroyed." { fmt.println("Beyond the Dark Portal Orc mission 12 did not complete after capture and elimination:", xorc12_status); return false }
	capture_assets := Unit_Assets{rules=make([]Unit_Rule, 103)}
	defer delete(capture_assets.rules)
	capture_assets.rules[3].footprint_w, capture_assets.rules[3].footprint_h = 1, 1
	capture_assets.rules[102].footprint_w, capture_assets.rules[102].footprint_h = 2, 2
	capture_world: Pud
	capture_world.width, capture_world.height = 10, 10
	capture_world.terrain_flags = make([]u16, 100)
	defer delete(capture_world.terrain_flags)
	capture_world.units = make([]Placed_Unit, 2)
	capture_world.units[0] = Placed_Unit{kind=3, owner=5}
	capture_world.units[1] = Placed_Unit{kind=101, owner=15}
	defer delete(capture_world.units)
	capture_world.ai_unit_kind_counts = native_ai_unit_kind_counts_for_world(&capture_world)
	capture_world.ai_condition_counters = native_ai_condition_counters_for_world(&capture_world, &capture_assets)
	capture_motions := make([]Native_Motion, 2)
	defer delete(capture_motions)
	capture_motions[0], capture_motions[1] = Native_Motion{x=16,y=16}, Native_Motion{x=80,y=16}
	capture_alive := []bool{true, true}
	capture_orders := make([]Move_Order, 2)
	capture_attacks := make([]Attack_Order, 2)
	capture_targets := []int{-1, -1}
	capture_build_orders := make([]Build_Order, 2)
	capture_harvest_orders := make([]Harvest_Order, 2)
	defer { delete(capture_orders); delete(capture_attacks); delete(capture_build_orders); delete(capture_harvest_orders) }
	if !start_objective_capture_order(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_build_orders, capture_harvest_orders, capture_targets, 0, 1, 3, 12) || !capture_orders[0].active { fmt.println("A unit could not receive a route to the Dark Portal."); return false }
	if advance_objective_capture_orders(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_targets, 5, 3, 12) != 0 || capture_world.units[1].owner != 15 { fmt.println("A unit captured the Dark Portal before reaching it."); return false }
	capture_motions[0].x = 48
	if advance_objective_capture_orders(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_targets, 5, 3, 12) != 1 || capture_world.units[1].owner != 5 || capture_targets[0] != -1 { fmt.println("A unit at the Dark Portal perimeter did not capture it."); return false }
	capture_world.units[1] = Placed_Unit{kind=102, owner=7}
	capture_world.ai_unit_kind_counts = native_ai_unit_kind_counts_for_world(&capture_world)
	capture_world.ai_condition_counters = native_ai_condition_counters_for_world(&capture_world, &capture_assets)
	capture_motions[0].x, capture_motions[1].x = 16, 128
	capture_targets[0] = -1
	if !start_objective_capture_order(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_build_orders, capture_harvest_orders, capture_targets, 0, 1, 1, 8) || !capture_orders[0].active { fmt.println("A unit could not receive a route to the Runestone."); return false }
	if advance_objective_capture_orders(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_targets, 5, 1, 8) != 0 || capture_world.units[1].owner != 7 { fmt.println("A unit secured the Runestone before reaching it."); return false }
	capture_motions[0].x = 80
	if advance_objective_capture_orders(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_targets, 5, 1, 8) != 1 || capture_world.units[1].owner != 5 || capture_targets[0] != -1 { fmt.println("A unit at the Runestone perimeter did not secure it."); return false }
	capture_world.units[1] = Placed_Unit{x=110,y=112,kind=29,owner=2}
	capture_world.ai_unit_kind_counts = native_ai_unit_kind_counts_for_world(&capture_world)
	capture_world.ai_condition_counters = native_ai_condition_counters_for_world(&capture_world, &capture_assets)
	capture_motions[0].x, capture_motions[1].x = 16, 80
	capture_targets[0] = -1
	if !start_objective_capture_order(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_build_orders, capture_harvest_orders, capture_targets, 0, 1, 1, 7) || !capture_orders[0].active { fmt.println("A unit could not receive a route to the captured Orc Transport."); return false }
	if advance_objective_capture_orders(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_targets, 5, 1, 7) != 0 || capture_world.units[1].owner != 2 { fmt.println("A unit recaptured the Transport before reaching it."); return false }
	capture_motions[0].x = 48
	if advance_objective_capture_orders(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_targets, 5, 1, 7) != 1 || capture_world.units[1].owner != 5 || capture_targets[0] != -1 { fmt.println("A unit at the Orc Transport did not recapture it."); return false }
	capture_world.units[1] = Placed_Unit{kind=53, owner=2}
	capture_world.ai_unit_kind_counts = native_ai_unit_kind_counts_for_world(&capture_world)
	capture_world.ai_condition_counters = native_ai_condition_counters_for_world(&capture_world, &capture_assets)
	capture_motions[0].x, capture_motions[1].x = 16, 80
	capture_targets[0] = -1
	if !start_objective_capture_order(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_build_orders, capture_harvest_orders, capture_targets, 0, 1, 1, 2) || !capture_orders[0].active { fmt.println("A unit could not receive a route to rescue Zul'jin."); return false }
	if advance_objective_capture_orders(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_targets, 5, 1, 2) != 0 || capture_world.units[1].owner != 2 { fmt.println("A unit rescued Zul'jin before reaching him."); return false }
	capture_motions[0].x = 48
	if advance_objective_capture_orders(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_targets, 5, 1, 2) != 1 || capture_world.units[1].owner != 5 || capture_targets[0] != -1 { fmt.println("A unit at Zul'jin did not rescue him."); return false }
	xorc2_capture_assets := Unit_Assets{rules=make([]Unit_Rule, 103)}
	defer delete(xorc2_capture_assets.rules)
	xorc2_capture_assets.rules[3].footprint_w, xorc2_capture_assets.rules[3].footprint_h = 1, 1
	xorc2_capture_assets.rules[75].footprint_w, xorc2_capture_assets.rules[75].footprint_h = 4, 4
	xorc2_capture_world: Pud
	xorc2_capture_world.width, xorc2_capture_world.height = 96, 96
	xorc2_capture_world.terrain_flags = make([]u16, 96*96)
	defer delete(xorc2_capture_world.terrain_flags)
	xorc2_capture_world.units = make([]Placed_Unit, 5)
	xorc2_capture_world.units[0] = Placed_Unit{kind=3,owner=5}
	xorc2_capture_world.units[1] = Placed_Unit{x=16,y=81,kind=75,owner=3}
	xorc2_capture_world.units[2] = Placed_Unit{x=22,y=81,kind=1,owner=3}
	xorc2_capture_world.units[3] = Placed_Unit{x=28,y=81,kind=47,owner=6}
	xorc2_capture_world.units[4] = Placed_Unit{x=28,y=84,kind=1,owner=6}
	defer delete(xorc2_capture_world.units)
	xorc2_capture_world.ai_unit_kind_counts = native_ai_unit_kind_counts_for_world(&xorc2_capture_world)
	xorc2_capture_world.ai_condition_counters = native_ai_condition_counters_for_world(&xorc2_capture_world, &xorc2_capture_assets)
	xorc2_capture_motions := make([]Native_Motion, 5)
	defer delete(xorc2_capture_motions)
	xorc2_capture_motions[0] = Native_Motion{x=16,y=16}
	xorc2_capture_motions[1] = Native_Motion{x=576,y=2664}
	xorc2_capture_motions[2] = Native_Motion{x=720,y=2656}
	xorc2_capture_motions[3] = Native_Motion{x=912,y=2608}
	xorc2_capture_motions[4] = Native_Motion{x=912,y=2704}
	xorc2_capture_alive := make([]bool, 5)
	for &flag in xorc2_capture_alive { flag = true }
	xorc2_capture_orders := make([]Move_Order, 5)
	xorc2_capture_attacks := make([]Attack_Order, 5)
	xorc2_capture_targets := make([]int, 5)
	for &target in xorc2_capture_targets { target = -1 }
	xorc2_capture_build_orders := make([]Build_Order, 5)
	xorc2_capture_harvest_orders := make([]Harvest_Order, 5)
	defer { delete(xorc2_capture_alive); delete(xorc2_capture_orders); delete(xorc2_capture_attacks); delete(xorc2_capture_targets); delete(xorc2_capture_build_orders); delete(xorc2_capture_harvest_orders) }
	if !start_objective_capture_order(&xorc2_capture_world, &xorc2_capture_assets, xorc2_capture_motions, xorc2_capture_alive, xorc2_capture_orders, xorc2_capture_attacks, xorc2_capture_build_orders, xorc2_capture_harvest_orders, xorc2_capture_targets, 0, 1, 3, 2) || advance_objective_capture_orders(&xorc2_capture_world, &xorc2_capture_assets, xorc2_capture_motions, xorc2_capture_alive, xorc2_capture_orders, xorc2_capture_attacks, xorc2_capture_targets, 5, 3, 2) != 0 || xorc2_capture_world.units[1].owner != 3 { fmt.println("A unit could not route to recruit the Thunderlords."); return false }
	xorc2_capture_motions[0] = Native_Motion{x=496,y=2608}
	if advance_objective_capture_orders(&xorc2_capture_world, &xorc2_capture_assets, xorc2_capture_motions, xorc2_capture_alive, xorc2_capture_orders, xorc2_capture_attacks, xorc2_capture_targets, 5, 3, 2) != 1 || xorc2_capture_world.units[1].owner != 5 || xorc2_capture_world.units[2].owner != 5 || xorc2_capture_world.units[3].owner != 6 { fmt.println("The Thunderlord village did not recruit the full clan."); return false }
	if !start_objective_capture_order(&xorc2_capture_world, &xorc2_capture_assets, xorc2_capture_motions, xorc2_capture_alive, xorc2_capture_orders, xorc2_capture_attacks, xorc2_capture_build_orders, xorc2_capture_harvest_orders, xorc2_capture_targets, 0, 3, 3, 2) { fmt.println("A unit could not route to rescue Shattered Hand."); return false }
	xorc2_capture_motions[0] = Native_Motion{x=880,y=2608}
	if advance_objective_capture_orders(&xorc2_capture_world, &xorc2_capture_assets, xorc2_capture_motions, xorc2_capture_alive, xorc2_capture_orders, xorc2_capture_attacks, xorc2_capture_targets, 5, 3, 2) != 1 || xorc2_capture_world.units[3].owner != 5 || xorc2_capture_world.units[4].owner != 5 { fmt.println("Rescuing Kargath did not bring the full Shattered Hand clan over."); return false }
	capture_assets.rules[10].footprint_w, capture_assets.rules[10].footprint_h = 1, 1
	capture_world.units[1] = Placed_Unit{kind=10, owner=3}
	capture_world.ai_unit_kind_counts = native_ai_unit_kind_counts_for_world(&capture_world)
	capture_world.ai_condition_counters = native_ai_condition_counters_for_world(&capture_world, &capture_assets)
	capture_motions[0].x, capture_motions[1].x = 16, 80
	capture_targets[0] = -1
	if !start_objective_capture_order(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_build_orders, capture_harvest_orders, capture_targets, 0, 1, 0, 11) || !capture_orders[0].active { fmt.println("A unit could not receive a route to free a Mage in Human mission 11."); return false }
	capture_motions[0].x = 48
	if advance_objective_capture_orders(&capture_world, &capture_assets, capture_motions, capture_alive, capture_orders, capture_attacks, capture_targets, 5, 0, 11) != 1 || capture_world.units[1].owner != 5 || capture_targets[0] != -1 { fmt.println("A unit at a Mage did not free it in Human mission 11."); return false }

	// Beyond the Dark Portal Orc mission 11 targets every hostile Mage Tower
	// and the entire Violet Dalaran slot, while another hostile faction may live.
	xorc11_world: Pud
	xorc11_world.units = make([]Placed_Unit, 7)
	xorc11_world.units[0] = Placed_Unit{kind=3, owner=5}
	xorc11_world.units[1] = Placed_Unit{kind=80, owner=3}
	xorc11_world.units[2] = Placed_Unit{kind=80, owner=3}
	xorc11_world.units[3] = Placed_Unit{kind=1, owner=3}
	xorc11_world.units[4] = Placed_Unit{kind=80, owner=6}
	xorc11_world.units[5] = Placed_Unit{kind=2, owner=6}
	xorc11_world.units[6] = Placed_Unit{kind=57, owner=15}
	defer delete(xorc11_world.units)
	xorc11_alive := make([]bool, len(xorc11_world.units))
	xorc11_construction := make([]Construction_State, len(xorc11_world.units))
	defer delete(xorc11_alive)
	defer delete(xorc11_construction)
	for &flag in xorc11_alive { flag = true }
	xorc11_hostiles: [16]bool
	xorc11_hostiles[3], xorc11_hostiles[6] = true, true
	xorc11_status := campaign_objective_status(&xorc11_world, xorc11_alive, xorc11_construction, xorc11_hostiles, 3, 11, 5)
	if xorc11_status.result != .NONE || xorc11_status.hostile_mage_towers != 3 || xorc11_status.dalaran_units != 3 || campaign_objective_description(3,11) != "Destroy all Mage Towers and all of Dalaran (Violet)." { fmt.println("Beyond the Dark Portal Orc mission 11 objective baseline failed:", xorc11_status); return false }
	xorc11_alive[1], xorc11_alive[2], xorc11_alive[3] = false, false, false
	xorc11_status = campaign_objective_status(&xorc11_world, xorc11_alive, xorc11_construction, xorc11_hostiles, 3, 11, 5)
	if xorc11_status.result != .NONE || xorc11_status.dalaran_units != 0 || xorc11_status.hostile_mage_towers != 1 { fmt.println("Beyond the Dark Portal Orc mission 11 ignored a remaining hostile Mage Tower:", xorc11_status); return false }
	xorc11_alive[4] = false
	xorc11_status = campaign_objective_status(&xorc11_world, xorc11_alive, xorc11_construction, xorc11_hostiles, 3, 11, 5)
	if xorc11_status.result != .VICTORY || xorc11_status.hostile_units != 1 || xorc11_alive[5] == false || !xorc11_alive[6] { fmt.println("Beyond the Dark Portal Orc mission 11 incorrectly required unrelated enemies or neutrals to be eliminated:", xorc11_status); return false }

	// Beyond the Dark Portal Orc mission 5 records optional captured Dragons
	// and completes only when the Dragon Roost has been secured.
	xorc5_world: Pud
	xorc5_world.units = make([]Placed_Unit, 5)
	xorc5_world.units[0] = Placed_Unit{kind=1, owner=5}
	xorc5_world.units[1] = Placed_Unit{kind=43, owner=2}
	xorc5_world.units[2] = Placed_Unit{kind=43, owner=2}
	xorc5_world.units[3] = Placed_Unit{kind=71, owner=2}
	xorc5_world.units[4] = Placed_Unit{kind=2, owner=0}
	defer delete(xorc5_world.units)
	xorc5_alive := []bool{true,true,true,true,true}
	xorc5_construction := make([]Construction_State, len(xorc5_world.units))
	defer delete(xorc5_construction)
	xorc5_hostiles: [16]bool
	xorc5_hostiles[0], xorc5_hostiles[2] = true, true
	xorc5_status := campaign_objective_status(&xorc5_world, xorc5_alive, xorc5_construction, xorc5_hostiles, 3, 5, 5)
	if xorc5_status.result != .NONE || xorc5_status.dragons_remaining != 2 || xorc5_status.dragons_captured != 0 || !xorc5_status.dragon_roost_alive || xorc5_status.dragon_roost_captured || !campaign_objective_capture_target(3,5,xorc5_world.units[1]) || !campaign_objective_capture_target(3,5,xorc5_world.units[3]) || campaign_objective_description(3,5) != "Capture the Dragon Roost in the mountains; capture as many Dragons as possible." || campaign_objective_progress_text(xorc5_status,3,5) != "Dragon Roost: standing     Dragons captured: 0" { fmt.println("Beyond the Dark Portal Orc mission 5 objective baseline failed:", xorc5_status); return false }
	xorc5_world.units[1].owner = 5
	xorc5_status = campaign_objective_status(&xorc5_world, xorc5_alive, xorc5_construction, xorc5_hostiles, 3, 5, 5)
	if xorc5_status.result != .NONE || xorc5_status.dragons_captured != 1 || xorc5_status.dragons_remaining != 1 { fmt.println("Mission 5 did not count captured Dragons as optional progress:", xorc5_status); return false }
	xorc5_world.units[3].owner = 5
	xorc5_status = campaign_objective_status(&xorc5_world, xorc5_alive, xorc5_construction, xorc5_hostiles, 3, 5, 5)
	if xorc5_status.result != .VICTORY || !xorc5_status.dragon_roost_captured || xorc5_status.hostile_units != 2 || campaign_objective_victory_text(xorc5_status,3,5) != "Objectives met: the Dragon Roost was captured. Dragons secured: 1." { fmt.println("Mission 5 incorrectly required all enemy Dragons or units to be eliminated:", xorc5_status); return false }
	xorc5_alive[3] = false
	xorc5_status = campaign_objective_status(&xorc5_world, xorc5_alive, xorc5_construction, xorc5_hostiles, 3, 5, 5)
	if xorc5_status.result != .DEFEAT || campaign_objective_defeat_text(xorc5_status,3,5) != "The Dragon Roost was destroyed before it could be captured." { fmt.println("Mission 5 did not fail after losing the required Dragon Roost:", xorc5_status); return false }

	// Beyond the Dark Portal Orc mission 9 is complete when its unique
	// hostile Daemon is slain, even while other hostile forces remain.
	xorc9_world: Pud
	xorc9_world.units = make([]Placed_Unit, 4)
	xorc9_world.units[0] = Placed_Unit{kind=3, owner=5}
	xorc9_world.units[1] = Placed_Unit{kind=56, owner=1}
	xorc9_world.units[2] = Placed_Unit{kind=2, owner=6}
	xorc9_world.units[3] = Placed_Unit{kind=57, owner=15}
	defer delete(xorc9_world.units)
	xorc9_alive := make([]bool, len(xorc9_world.units))
	xorc9_construction := make([]Construction_State, len(xorc9_world.units))
	defer delete(xorc9_alive)
	defer delete(xorc9_construction)
	for &flag in xorc9_alive { flag = true }
	xorc9_hostiles: [16]bool
	xorc9_hostiles[1], xorc9_hostiles[6] = true, true
	xorc9_status := campaign_objective_status(&xorc9_world, xorc9_alive, xorc9_construction, xorc9_hostiles, 3, 9, 5)
	if xorc9_status.result != .NONE || !xorc9_status.daemon_alive || campaign_objective_description(3,9) != "Slay the Daemon who holds the Jeweled Sceptre." { fmt.println("Beyond the Dark Portal Orc mission 9 objective baseline failed:", xorc9_status); return false }
	xorc9_alive[1] = false
	xorc9_status = campaign_objective_status(&xorc9_world, xorc9_alive, xorc9_construction, xorc9_hostiles, 3, 9, 5)
	if xorc9_status.result != .VICTORY || xorc9_status.daemon_alive || xorc9_status.hostile_units != 1 || !xorc9_alive[3] || campaign_objective_victory_text(xorc9_status, 3, 9) != "Objectives met: the Daemon holding the Jeweled Sceptre was slain." { fmt.println("Beyond the Dark Portal Orc mission 9 did not complete when the Daemon was slain:", xorc9_status); return false }

	// Beyond the Dark Portal Orc mission 10 requires the Human settlements
	// destroyed and the neutral Alterac Mage rescued and escorted to the Circle.
	xorc10_world: Pud
	xorc10_world.width, xorc10_world.height = 96, 96
	xorc10_world.terrain_flags = make([]u16, 96*96)
	defer delete(xorc10_world.terrain_flags)
	xorc10_world.units = make([]Placed_Unit, 5)
	xorc10_world.units[0] = Placed_Unit{x=0,y=0,kind=3,owner=5}
	xorc10_world.units[1] = Placed_Unit{x=12,y=6,kind=10,owner=4}
	xorc10_world.units[2] = Placed_Unit{x=90,y=89,kind=100,owner=15}
	xorc10_world.units[3] = Placed_Unit{kind=2,owner=0}
	xorc10_world.units[4] = Placed_Unit{kind=2,owner=6}
	defer delete(xorc10_world.units)
	xorc10_assets := Unit_Assets{rules=make([]Unit_Rule, 101)}
	defer delete(xorc10_assets.rules)
	xorc10_assets.rules[3].footprint_w, xorc10_assets.rules[3].footprint_h = 1, 1
	xorc10_assets.rules[10].footprint_w, xorc10_assets.rules[10].footprint_h = 1, 1
	xorc10_assets.rules[100].footprint_w, xorc10_assets.rules[100].footprint_h = 1, 1
	xorc10_alive := []bool{true,true,true,true,true}
	xorc10_construction := make([]Construction_State, len(xorc10_world.units))
	defer delete(xorc10_construction)
	xorc10_motions := []Native_Motion{{x=16,y=16},{x=400,y=208},{x=2896,y=2864},{},{}}
	xorc10_hostiles: [16]bool
	xorc10_hostiles[0], xorc10_hostiles[6] = true, true
	xorc10_status := campaign_objective_status_with_motions(&xorc10_world, &xorc10_assets, xorc10_alive, xorc10_construction, xorc10_motions, xorc10_hostiles, 3, 10, 5)
	if xorc10_status.result != .NONE || !xorc10_status.alterac_mage_alive || xorc10_status.alterac_mage_rescued || xorc10_status.hostile_units != 2 || campaign_objective_description(3,10) != "Destroy the Human settlements, then rescue the Alterac Mage and return him to the Circle of Power." || campaign_objective_progress_text(xorc10_status,3,10) != "Human forces remaining: 2     Alterac Mage: awaiting rescue" || !campaign_objective_capture_target(3,10,xorc10_world.units[1]) || !campaign_objective_escort_destination(3,10,xorc10_world.units[2]) { fmt.println("Beyond the Dark Portal Orc mission 10 objective baseline failed:", xorc10_status); return false }
	xorc10_orders := make([]Move_Order, len(xorc10_world.units))
	xorc10_attacks := make([]Attack_Order, len(xorc10_world.units))
	xorc10_build_orders := make([]Build_Order, len(xorc10_world.units))
	xorc10_harvest_orders := make([]Harvest_Order, len(xorc10_world.units))
	xorc10_capture_targets := make([]int, len(xorc10_world.units))
	for &target in xorc10_capture_targets { target = -1 }
	defer { delete(xorc10_orders); delete(xorc10_attacks); delete(xorc10_build_orders); delete(xorc10_harvest_orders); delete(xorc10_capture_targets) }
	if !start_objective_capture_order(&xorc10_world, &xorc10_assets, xorc10_motions, xorc10_alive, xorc10_orders, xorc10_attacks, xorc10_build_orders, xorc10_harvest_orders, xorc10_capture_targets, 0, 1, 3, 10) { fmt.println("An Orc mission unit could not receive an order to rescue the Alterac Mage."); return false }
	xorc10_motions[0].x, xorc10_motions[0].y = 368, 208
	if advance_objective_capture_orders(&xorc10_world, &xorc10_assets, xorc10_motions, xorc10_alive, xorc10_orders, xorc10_attacks, xorc10_capture_targets, 5, 3, 10) != 1 { fmt.println("The Alterac Mage was not rescued."); return false }
	xorc10_status = campaign_objective_status_with_motions(&xorc10_world, &xorc10_assets, xorc10_alive, xorc10_construction, xorc10_motions, xorc10_hostiles, 3, 10, 5)
	if xorc10_status.result != .NONE || !xorc10_status.alterac_mage_rescued || !campaign_objective_escort_unit(3,10,xorc10_world.units[1]) { fmt.println("Mission 10 completed before the Mage reached the Circle:", xorc10_status); return false }
	xorc10_alive[3], xorc10_alive[4] = false, false
	xorc10_status = campaign_objective_status_with_motions(&xorc10_world, &xorc10_assets, xorc10_alive, xorc10_construction, xorc10_motions, xorc10_hostiles, 3, 10, 5)
	if xorc10_status.result != .NONE || xorc10_status.hostile_units != 0 { fmt.println("Mission 10 completed without returning the Mage:", xorc10_status); return false }
	if !start_objective_destination_order(&xorc10_world, &xorc10_assets, xorc10_motions, xorc10_alive, xorc10_orders, xorc10_attacks, xorc10_build_orders, xorc10_harvest_orders, 1, 2, 3, 10) { fmt.println("The rescued Alterac Mage could not receive an order to the Circle."); return false }
	xorc10_motions[1].x, xorc10_motions[1].y = 2864, 2864
	xorc10_status = campaign_objective_status_with_motions(&xorc10_world, &xorc10_assets, xorc10_alive, xorc10_construction, xorc10_motions, xorc10_hostiles, 3, 10, 5)
	if xorc10_status.result != .VICTORY || !xorc10_status.alterac_mage_at_circle || campaign_objective_victory_text(xorc10_status,3,10) != "Objectives met: the Human settlements were destroyed and the Alterac Mage reached the Circle of Power." { fmt.println("Mission 10 did not complete after eliminating the Humans and returning the Mage:", xorc10_status); return false }
	xorc10_alive[1] = false
	xorc10_status = campaign_objective_status_with_motions(&xorc10_world, &xorc10_assets, xorc10_alive, xorc10_construction, xorc10_motions, xorc10_hostiles, 3, 10, 5)
	if xorc10_status.result != .DEFEAT || campaign_objective_defeat_text(xorc10_status,3,10) != "The Alterac Mage was lost." { fmt.println("Mission 10 did not fail when the rescued Mage died:", xorc10_status); return false }

	// Beyond the Dark Portal Orc mission 8 requires the Green Kul Tiras fleet
	// and settlement to be gone; unrelated hostile players may remain.
	xorc8_world: Pud
	xorc8_world.units = make([]Placed_Unit, 6)
	xorc8_world.units[0] = Placed_Unit{kind=3, owner=5}
	xorc8_world.units[1] = Placed_Unit{kind=30, owner=2}
	xorc8_world.units[2] = Placed_Unit{kind=38, owner=2}
	xorc8_world.units[3] = Placed_Unit{kind=1, owner=2}
	xorc8_world.units[4] = Placed_Unit{kind=40, owner=2}
	xorc8_world.units[5] = Placed_Unit{kind=2, owner=4}
	defer delete(xorc8_world.units)
	xorc8_alive := make([]bool, len(xorc8_world.units))
	xorc8_construction := make([]Construction_State, len(xorc8_world.units))
	defer delete(xorc8_alive)
	defer delete(xorc8_construction)
	for &flag in xorc8_alive { flag = true }
	xorc8_hostiles: [16]bool
	xorc8_hostiles[2], xorc8_hostiles[4] = true, true
	xorc8_status := campaign_objective_status(&xorc8_world, xorc8_alive, xorc8_construction, xorc8_hostiles, 3, 8, 5)
	if xorc8_status.result != .NONE || xorc8_status.kul_tiras_ships != 2 || xorc8_status.kul_tiras_units != 4 || campaign_objective_description(3,8) != "Destroy Kul Tiras' navy and the Human settlement of Kul Tiras (Green)." { fmt.println("Beyond the Dark Portal Orc mission 8 objective baseline failed:", xorc8_status); return false }
	xorc8_alive[1], xorc8_alive[2] = false, false
	xorc8_status = campaign_objective_status(&xorc8_world, xorc8_alive, xorc8_construction, xorc8_hostiles, 3, 8, 5)
	if xorc8_status.result != .NONE || xorc8_status.kul_tiras_ships != 0 || xorc8_status.kul_tiras_units != 2 { fmt.println("Beyond the Dark Portal Orc mission 8 ignored remaining Green settlement forces:", xorc8_status); return false }
	xorc8_alive[3], xorc8_alive[4] = false, false
	xorc8_status = campaign_objective_status(&xorc8_world, xorc8_alive, xorc8_construction, xorc8_hostiles, 3, 8, 5)
	if xorc8_status.result != .VICTORY || xorc8_status.kul_tiras_units != 0 || xorc8_status.hostile_units != 1 { fmt.println("Beyond the Dark Portal Orc mission 8 incorrectly required another hostile player to be eliminated:", xorc8_status); return false }

	// Beyond the Dark Portal Orc mission 6 uses the same hero-survival check,
	// but its brief calls for the destruction of all hostile forces.
	xorc6_world: Pud
	xorc6_world.units = make([]Placed_Unit, 4)
	xorc6_world.units[0] = Placed_Unit{kind=3, owner=5}
	xorc6_world.units[1] = Placed_Unit{kind=1, owner=1}
	xorc6_world.units[2] = Placed_Unit{kind=58, owner=2}
	xorc6_world.units[3] = Placed_Unit{kind=21, owner=7}
	defer delete(xorc6_world.units)
	xorc6_alive := make([]bool, len(xorc6_world.units))
	xorc6_construction := make([]Construction_State, len(xorc6_world.units))
	defer delete(xorc6_alive)
	defer delete(xorc6_construction)
	for &flag in xorc6_alive { flag = true }
	xorc6_hostiles: [16]bool
	xorc6_hostiles[1], xorc6_hostiles[2] = true, true
	xorc6_status := campaign_objective_status(&xorc6_world, xorc6_alive, xorc6_construction, xorc6_hostiles, 3, 6, 5)
	if xorc6_status.result != .NONE || xorc6_status.hostile_units != 2 || !xorc6_status.teron_alive || campaign_objective_description(3,6) != "Destroy everything. Teron must survive." { fmt.println("Beyond the Dark Portal Orc mission 6 objective baseline failed:", xorc6_status); return false }
	xorc6_alive[1], xorc6_alive[2] = false, false
	xorc6_status = campaign_objective_status(&xorc6_world, xorc6_alive, xorc6_construction, xorc6_hostiles, 3, 6, 5)
	if xorc6_status.result != .VICTORY || !xorc6_status.teron_alive || campaign_objective_victory_text(xorc6_status, 3, 6) != "Objectives met: all hostile forces defeated; Teron survived." { fmt.println("Beyond the Dark Portal Orc mission 6 did not complete with Teron alive:", xorc6_status); return false }
	xorc6_alive[3] = false
	xorc6_status = campaign_objective_status(&xorc6_world, xorc6_alive, xorc6_construction, xorc6_hostiles, 3, 6, 5)
	if xorc6_status.result != .DEFEAT || campaign_objective_defeat_text(xorc6_status, 3, 6) != "Teron Gorefiend was lost." { fmt.println("Teron's death did not fail Beyond the Dark Portal Orc mission 6:", xorc6_status); return false }

	// Beyond the Dark Portal Orc mission 1 destroys the hostile Death Knights
	// and Temple, while Grommash survives and unrelated enemy units may remain.
	xorc1_world: Pud
	xorc1_world.units = make([]Placed_Unit, 6)
	xorc1_world.units[0] = Placed_Unit{kind=3, owner=5}
	xorc1_world.units[1] = Placed_Unit{kind=11, owner=6}
	xorc1_world.units[2] = Placed_Unit{kind=11, owner=6}
	xorc1_world.units[3] = Placed_Unit{kind=81, owner=6}
	xorc1_world.units[4] = Placed_Unit{kind=25, owner=0}
	xorc1_world.units[5] = Placed_Unit{kind=55, owner=6}
	defer delete(xorc1_world.units)
	xorc1_alive := make([]bool, len(xorc1_world.units))
	xorc1_construction := make([]Construction_State, len(xorc1_world.units))
	defer delete(xorc1_alive)
	defer delete(xorc1_construction)
	for &flag in xorc1_alive { flag = true }
	xorc1_hostiles: [16]bool
	xorc1_hostiles[6] = true
	xorc1_status := campaign_objective_status(&xorc1_world, xorc1_alive, xorc1_construction, xorc1_hostiles, 3, 1, 5)
	if xorc1_status.result != .NONE || xorc1_status.death_knights != 2 || !xorc1_status.death_knight_temple_alive || !xorc1_status.grommash_alive || campaign_objective_description(3,1) != "Destroy all Death Knights and their Temple. Grommash Hellscream must survive." { fmt.println("Beyond the Dark Portal Orc mission 1 objective baseline failed:", xorc1_status); return false }
	xorc1_alive[1] = false
	xorc1_status = campaign_objective_status(&xorc1_world, xorc1_alive, xorc1_construction, xorc1_hostiles, 3, 1, 5)
	if xorc1_status.result != .NONE || xorc1_status.death_knights != 1 { fmt.println("Beyond the Dark Portal Orc mission 1 ignored a remaining Death Knight:", xorc1_status); return false }
	xorc1_alive[2], xorc1_alive[3] = false, false
	xorc1_status = campaign_objective_status(&xorc1_world, xorc1_alive, xorc1_construction, xorc1_hostiles, 3, 1, 5)
	if xorc1_status.result != .VICTORY || xorc1_status.hostile_units != 1 || campaign_objective_victory_text(xorc1_status, 3, 1) != "Objectives met: the Death Knights and their Temple were destroyed; Grommash survived." { fmt.println("Beyond the Dark Portal Orc mission 1 did not complete with Grommash alive:", xorc1_status); return false }
	xorc1_alive[4] = false
	xorc1_status = campaign_objective_status(&xorc1_world, xorc1_alive, xorc1_construction, xorc1_hostiles, 3, 1, 5)
	if xorc1_status.result != .DEFEAT || campaign_objective_defeat_text(xorc1_status, 3, 1) != "Grommash Hellscream was lost." { fmt.println("Grommash's death did not fail Beyond the Dark Portal Orc mission 1:", xorc1_status); return false }

	// Beyond the Dark Portal Orc mission 2 recruits the Violet Thunderlords,
	// rescues the Shattered Hand, defeats Green Bonechewers, and protects both heroes.
	xorc2_world: Pud
	xorc2_world.units = make([]Placed_Unit, 7)
	xorc2_world.units[0] = Placed_Unit{kind=1, owner=5}
	xorc2_world.units[1] = Placed_Unit{kind=23, owner=5}
	xorc2_world.units[2] = Placed_Unit{x=16,y=81,kind=75,owner=3}
	xorc2_world.units[3] = Placed_Unit{kind=1,owner=3}
	xorc2_world.units[4] = Placed_Unit{kind=47,owner=6}
	xorc2_world.units[5] = Placed_Unit{kind=1,owner=6}
	xorc2_world.units[6] = Placed_Unit{kind=1,owner=2}
	defer delete(xorc2_world.units)
	xorc2_alive := make([]bool, len(xorc2_world.units))
	xorc2_construction := make([]Construction_State, len(xorc2_world.units))
	defer delete(xorc2_alive)
	defer delete(xorc2_construction)
	for &flag in xorc2_alive { flag = true }
	xorc2_hostiles: [16]bool
	xorc2_hostiles[2] = true
	xorc2_status := campaign_objective_status(&xorc2_world, xorc2_alive, xorc2_construction, xorc2_hostiles, 3, 2, 5)
	if xorc2_status.result != .NONE || xorc2_status.hostile_units != 1 || !xorc2_status.dentarg_alive || !xorc2_status.kargath_alive || xorc2_status.thunderlords_remaining != 2 || xorc2_status.shattered_hand_remaining != 2 || xorc2_status.thunderlords_recruited || xorc2_status.shattered_hand_rescued || !campaign_objective_capture_target(3,2,xorc2_world.units[2]) || !campaign_objective_capture_target(3,2,xorc2_world.units[4]) || campaign_objective_capture_target(3,2,xorc2_world.units[3]) || campaign_objective_description(3,2) != "Recruit the Thunderlords, destroy the Bonechewers, rescue the Shattered Hand, and keep Dentarg and Kargath alive." { fmt.println("Beyond the Dark Portal Orc mission 2 objective baseline failed:", xorc2_status); return false }
	xorc2_world.units[2].owner, xorc2_world.units[3].owner = 5, 5
	xorc2_world.units[4].owner, xorc2_world.units[5].owner = 5, 5
	xorc2_status = campaign_objective_status(&xorc2_world, xorc2_alive, xorc2_construction, xorc2_hostiles, 3, 2, 5)
	if xorc2_status.result != .NONE || !xorc2_status.thunderlords_recruited || !xorc2_status.shattered_hand_rescued || xorc2_status.thunderlords_remaining != 0 || xorc2_status.shattered_hand_remaining != 0 { fmt.println("Mission 2 did not record both recruited clans:", xorc2_status); return false }
	xorc2_alive[6] = false
	xorc2_status = campaign_objective_status(&xorc2_world, xorc2_alive, xorc2_construction, xorc2_hostiles, 3, 2, 5)
	if xorc2_status.result != .VICTORY || campaign_objective_victory_text(xorc2_status, 3, 2) != "Objectives met: the Thunderlords were recruited, the Bonechewers defeated, and Shattered Hand rescued; Dentarg and Kargath survived." { fmt.println("Mission 2 completed before or after the wrong clan objectives:", xorc2_status); return false }
	xorc2_alive[1] = false
	xorc2_status = campaign_objective_status(&xorc2_world, xorc2_alive, xorc2_construction, xorc2_hostiles, 3, 2, 5)
	if xorc2_status.result != .DEFEAT || campaign_objective_defeat_text(xorc2_status, 3, 2) != "Dentarg was lost." { fmt.println("Dentarg's death did not fail Beyond the Dark Portal Orc mission 2:", xorc2_status); return false }
	xorc2_alive[1], xorc2_alive[4] = true, false
	xorc2_status = campaign_objective_status(&xorc2_world, xorc2_alive, xorc2_construction, xorc2_hostiles, 3, 2, 5)
	if xorc2_status.result != .DEFEAT || campaign_objective_defeat_text(xorc2_status, 3, 2) != "Kargath Bladefist was lost." { fmt.println("Kargath's death did not fail Beyond the Dark Portal Orc mission 2:", xorc2_status); return false }

	// Beyond the Dark Portal Orc mission 3 has exactly two active hostile slots
	// in its map: the Thunderlords and Bonechewers. Neutral monsters are separate.
	xorc3_world: Pud
	xorc3_world.units = make([]Placed_Unit, 4)
	xorc3_world.units[0] = Placed_Unit{kind=3, owner=5}
	xorc3_world.units[1] = Placed_Unit{kind=1, owner=2}
	xorc3_world.units[2] = Placed_Unit{kind=1, owner=3}
	xorc3_world.units[3] = Placed_Unit{kind=57, owner=15}
	defer delete(xorc3_world.units)
	xorc3_alive := make([]bool, len(xorc3_world.units))
	xorc3_construction := make([]Construction_State, len(xorc3_world.units))
	defer delete(xorc3_alive)
	defer delete(xorc3_construction)
	for &flag in xorc3_alive { flag = true }
	xorc3_hostiles: [16]bool
	xorc3_hostiles[2], xorc3_hostiles[3] = true, true
	xorc3_status := campaign_objective_status(&xorc3_world, xorc3_alive, xorc3_construction, xorc3_hostiles, 3, 3, 5)
	if xorc3_status.result != .NONE || xorc3_status.hostile_units != 2 || campaign_objective_description(3,3) != "Destroy the Thunderlord Clan (Violet) and the Bonechewers (Green)." { fmt.println("Beyond the Dark Portal Orc mission 3 objective baseline failed:", xorc3_status); return false }
	xorc3_alive[1], xorc3_alive[2] = false, false
	xorc3_status = campaign_objective_status(&xorc3_world, xorc3_alive, xorc3_construction, xorc3_hostiles, 3, 3, 5)
	if xorc3_status.result != .VICTORY || xorc3_status.hostile_units != 0 || !xorc3_alive[3] { fmt.println("Beyond the Dark Portal Orc mission 3 did not complete after both clans fell:", xorc3_status); return false }

	// Tides of Darkness Human mission 8 requires both enemy elimination and a
	// completed local Castle; neutral creatures do not block completion.
	human8_world: Pud
	human8_world.units = make([]Placed_Unit, 4)
	human8_world.units[0] = Placed_Unit{kind=2, owner=6}
	human8_world.units[1] = Placed_Unit{kind=2, owner=2}
	human8_world.units[2] = Placed_Unit{kind=57, owner=15}
	human8_world.units[3] = Placed_Unit{kind=90, owner=6}
	defer delete(human8_world.units)
	human8_alive := []bool{true,true,true,true}
	human8_construction := make([]Construction_State, len(human8_world.units))
	defer delete(human8_construction)
	human8_construction[3] = Construction_State{active=true}
	human8_hostiles: [16]bool
	human8_hostiles[2] = true
	human8_status := campaign_objective_status(&human8_world, human8_alive, human8_construction, human8_hostiles, 0, 8, 6)
	if human8_status.result != .NONE || human8_status.hostile_units != 1 || human8_status.castles != 0 || campaign_objective_description(0,8) != "Quell the peasant uprising, build a Castle, and destroy all enemy forces." { fmt.println("Tides of Darkness Human mission 8 objective baseline failed:", human8_status); return false }
	human8_alive[1] = false
	human8_status = campaign_objective_status(&human8_world, human8_alive, human8_construction, human8_hostiles, 0, 8, 6)
	if human8_status.result != .NONE || human8_status.hostile_units != 0 || human8_status.castles != 0 { fmt.println("Tides of Darkness Human mission 8 completed without a finished Castle:", human8_status); return false }
	human8_construction[3].complete = true
	human8_status = campaign_objective_status(&human8_world, human8_alive, human8_construction, human8_hostiles, 0, 8, 6)
	if human8_status.result != .VICTORY || human8_status.castles != 1 || !human8_alive[2] || campaign_objective_victory_text(human8_status, 0, 8) != "Objectives met: Castle built and all enemy forces defeated." { fmt.println("Tides of Darkness Human mission 8 did not complete after both objectives:", human8_status); return false }

	// Human mission 5 must defeat both installed hostile settlements: Tol Barad
	// is slot 0, and the Orc outpost at Dun Modr is slot 5.
	human5_world: Pud
	human5_world.units = make([]Placed_Unit, 3)
	human5_world.units[0] = Placed_Unit{kind=0, owner=1}
	human5_world.units[1] = Placed_Unit{kind=0, owner=0}
	human5_world.units[2] = Placed_Unit{kind=1, owner=5}
	defer delete(human5_world.units)
	human5_alive := []bool{true,true,true}
	human5_construction := make([]Construction_State, len(human5_world.units))
	defer delete(human5_construction)
	human5_hostiles: [16]bool
	human5_hostiles[0], human5_hostiles[5] = true, true
	human5_status := campaign_objective_status(&human5_world, human5_alive, human5_construction, human5_hostiles, 0, 5, 1)
	if human5_status.result != .NONE || human5_status.tol_barad_forces != 1 || human5_status.dun_modr_forces != 1 || campaign_objective_description(0,5) != "Reclaim Tol Barad and destroy the Orcish outpost at Dun Modr." { fmt.println("Tides of Darkness Human mission 5 objective baseline failed:", human5_status); return false }
	human5_alive[1] = false
	human5_status = campaign_objective_status(&human5_world, human5_alive, human5_construction, human5_hostiles, 0, 5, 1)
	if human5_status.result != .NONE || human5_status.tol_barad_forces != 0 || human5_status.dun_modr_forces != 1 { fmt.println("Human mission 5 completed before Dun Modr fell:", human5_status); return false }
	human5_alive[2] = false
	human5_status = campaign_objective_status(&human5_world, human5_alive, human5_construction, human5_hostiles, 0, 5, 1)
	if human5_status.result != .VICTORY || campaign_objective_victory_text(human5_status, 0, 5) != "Objectives met: Tol Barad was reclaimed and Dun Modr was destroyed." { fmt.println("Human mission 5 did not complete after both settlements fell:", human5_status); return false }

	// Tides of Darkness Human mission 11 frees all neutral Mages and Peasants,
	// then requires both Alterac player slots to be eliminated.
	human11_world: Pud
	human11_world.units = make([]Placed_Unit, 5)
	human11_world.units[0] = Placed_Unit{kind=0, owner=6}
	human11_world.units[1] = Placed_Unit{kind=2, owner=3}
	human11_world.units[2] = Placed_Unit{kind=10, owner=3}
	human11_world.units[3] = Placed_Unit{kind=0, owner=4}
	human11_world.units[4] = Placed_Unit{kind=10, owner=4}
	defer delete(human11_world.units)
	human11_alive := []bool{true,true,true,true,true}
	human11_construction := make([]Construction_State, len(human11_world.units))
	defer delete(human11_construction)
	human11_hostiles: [16]bool
	human11_hostiles[1], human11_hostiles[4] = true, true
	human11_status := campaign_objective_status(&human11_world, human11_alive, human11_construction, human11_hostiles, 0, 11, 6)
	if human11_status.result != .NONE || human11_status.hostile_units != 2 || human11_status.mages_to_rescue != 1 || human11_status.peasants_to_rescue != 1 || campaign_objective_description(0,11) != "Free all Mages and Peasants, then destroy Alterac." { fmt.println("Tides of Darkness Human mission 11 objective baseline failed:", human11_status); return false }
	if !campaign_objective_capture_target(0, 11, human11_world.units[1]) || !campaign_objective_capture_target(0, 11, human11_world.units[2]) || campaign_objective_capture_target(0, 11, human11_world.units[4]) { fmt.println("Human mission 11 did not limit rescue orders to neutral Mages and Peasants."); return false }
	human11_world.units[1].owner, human11_world.units[2].owner = 6, 6
	human11_alive[3], human11_alive[4] = false, false
	human11_status = campaign_objective_status(&human11_world, human11_alive, human11_construction, human11_hostiles, 0, 11, 6)
	if human11_status.result != .VICTORY || human11_status.mages_rescued != 1 || human11_status.peasants_rescued != 1 || campaign_objective_victory_text(human11_status, 0, 11) != "Objectives met: all Mages and Peasants were freed, and Alterac was defeated." { fmt.println("Tides of Darkness Human mission 11 did not complete after both objectives:", human11_status); return false }
	human11_world.units[2].owner = 3
	human11_alive[2], human11_alive[3], human11_alive[4] = false, true, true
	human11_status = campaign_objective_status(&human11_world, human11_alive, human11_construction, human11_hostiles, 0, 11, 6)
	if human11_status.result != .DEFEAT || human11_status.rescue_targets_lost != 1 || campaign_objective_defeat_text(human11_status, 0, 11) != "A Mage or Peasant was lost before being freed." { fmt.println("Tides of Darkness Human mission 11 did not fail when a captive was lost:", human11_status); return false }
	destroy_alive[0] = false
	destroy_status = campaign_objective_status(&destroy_world, destroy_alive, destroy_construction, hostile_players, 0, 4, 1)
	if destroy_status.result != .DEFEAT { fmt.println("Total destruction was incorrectly recorded as victory:", destroy_status); return false }
	if !campaign_objectives_supported(0, 2) || !campaign_objectives_supported(0, 3) || !campaign_objectives_supported(0, 5) || !campaign_objectives_supported(0, 6) || !campaign_objectives_supported(0, 7) || !campaign_objectives_supported(0, 8) || !campaign_objectives_supported(0, 9) || !campaign_objectives_supported(0, 10) || !campaign_objectives_supported(0, 11) || !campaign_objectives_supported(0, 12) || !campaign_objectives_supported(0, 13) || !campaign_objectives_supported(0, 14) || !campaign_objectives_supported(1, 2) || !campaign_objectives_supported(1, 3) || !campaign_objectives_supported(1, 5) || !campaign_objectives_supported(1, 6) || !campaign_objectives_supported(1, 7) || !campaign_objectives_supported(1, 8) || !campaign_objectives_supported(1, 9) || !campaign_objectives_supported(1, 10) || !campaign_objectives_supported(1, 11) || !campaign_objectives_supported(1, 12) || !campaign_objectives_supported(1, 13) || !campaign_objectives_supported(1, 14) || !campaign_objectives_supported(2, 8) || !campaign_objectives_supported(2, 1) || !campaign_objectives_supported(2, 2) || !campaign_objectives_supported(2, 3) || !campaign_objectives_supported(2, 4) || !campaign_objectives_supported(2, 5) || !campaign_objectives_supported(2, 6) || !campaign_objectives_supported(2, 7) || !campaign_objectives_supported(2, 9) || !campaign_objectives_supported(2, 10) || !campaign_objectives_supported(2, 11) || !campaign_objectives_supported(2, 12) || !campaign_objectives_supported(3, 1) || !campaign_objectives_supported(3, 2) || !campaign_objectives_supported(3, 3) || !campaign_objectives_supported(3, 4) || !campaign_objectives_supported(3, 5) || !campaign_objectives_supported(3, 6) || !campaign_objectives_supported(3, 7) || !campaign_objectives_supported(3, 8) || !campaign_objectives_supported(3, 9) || !campaign_objectives_supported(3, 10) || !campaign_objectives_supported(3, 11) { fmt.println("Campaign objective mission whitelist failed."); return false }

	progress := Campaign_Progress{version=1}
	if campaign_progress_completed(progress, 0, 1) { fmt.println("New campaign unexpectedly has completed progress."); return false }
	if !campaign_progress_unlocked(progress, 0, 1) || campaign_progress_unlocked(progress, 0, 2) || campaign_progress_unlocked(progress, -1, 1) { fmt.println("New campaign mission unlock state is invalid."); return false }
	campaign_progress_mark_completed(&progress, 0, 1)
	if !campaign_progress_completed(progress, 0, 1) || campaign_progress_completed(progress, 1, 1) || !campaign_progress_unlocked(progress, 0, 2) || campaign_progress_unlocked(progress, 0, 3) { fmt.println("Campaign progress bit isolation or mission unlocking failed."); return false }
	campaign_progress_mark_completed(&progress, 0, 2)
	if !campaign_progress_unlocked(progress, 0, 3) || campaign_progress_unlocked(progress, 1, 2) { fmt.println("Campaign mission unlocks did not follow completion order."); return false }
	progress_path := fmt.tprintf("campaign-progress-check-%d.json", os.get_pid())
	if os.exists(progress_path) { fmt.println("Campaign progress verification file already exists:", progress_path); return false }
	defer { if os.exists(progress_path) { _ = os.remove(progress_path) } }
	if !campaign_progress_save(progress_path, progress) { return false }
	loaded_progress := campaign_progress_load(progress_path)
	if !campaign_progress_completed(loaded_progress, 0, 1) || campaign_progress_completed(loaded_progress, 1, 1) { fmt.println("Campaign progress file round-trip failed."); return false }
	campaign, mission := campaign_identity_from_map_path("Data\\campaign\\orc\\orC14.pud")
	if campaign != 1 || mission != 14 { fmt.println("Map identity parsing failed:", campaign, mission); return false }
	if native_campaign_scenario_index(0,1) != 0 || native_campaign_scenario_index(1,1) != 1 || native_campaign_scenario_index(2,1) != 28 || native_campaign_scenario_index(3,12) != 51 || native_campaign_scenario_index(3,13) != -1 {
		fmt.println("Campaign mission to native scenario-index mapping failed.");return false
	}
	state_world:Pud
	if !native_campaign_apply_scenario_masks(&state_world,0,6) || state_world.player_scenario_action_flags[0] != 0x6eef09df || state_world.player_upgrade_availability[0] != 0 || state_world.player_tech_availability[0] != 0xf317f || state_world.player_upgrade_in_progress[0] != 0 || state_world.player_pending_upgrades[0] != 0 { fmt.println("Native Human campaign scenario masks failed:",state_world.player_scenario_action_flags[0],state_world.player_upgrade_availability[0],state_world.player_tech_availability[0],state_world.player_upgrade_in_progress[0],state_world.player_pending_upgrades[0]);return false }
	if !native_campaign_apply_scenario_masks(&state_world,1,6) || state_world.player_scenario_action_flags[1] != 0 || state_world.player_upgrade_availability[1] != 0 || state_world.player_tech_availability[1] != 0 || state_world.player_upgrade_in_progress[1] != 0 || state_world.player_pending_upgrades[1] != 0 { fmt.println("Native Orc campaign scenario masks failed:",state_world.player_scenario_action_flags[1],state_world.player_upgrade_availability[1],state_world.player_tech_availability[1],state_world.player_upgrade_in_progress[1],state_world.player_pending_upgrades[1]);return false }
	if !native_campaign_apply_scenario_masks(&state_world,2,7) || state_world.player_scenario_action_flags[15] != 0x444500c2 || state_world.player_upgrade_availability[15] != 0x001ffefe || state_world.player_tech_availability[15] != 0xe3fff || state_world.player_upgrade_in_progress[15] != 0 || state_world.player_pending_upgrades[15] != 0 { fmt.println("Native XHuman campaign scenario masks failed:",state_world.player_scenario_action_flags[15],state_world.player_upgrade_availability[15],state_world.player_tech_availability[15],state_world.player_upgrade_in_progress[15],state_world.player_pending_upgrades[15]);return false }
	if !native_campaign_apply_scenario_masks(&state_world,3,12) || state_world.player_scenario_action_flags[15] != 0x7fffffff || state_world.player_upgrade_availability[15] != 0x001fffff || state_world.player_tech_availability[15] != 0xf3fff || state_world.player_upgrade_in_progress[15] != 0 || state_world.player_pending_upgrades[15] != 0 { fmt.println("Native XOrc campaign scenario masks failed:",state_world.player_scenario_action_flags[15],state_world.player_upgrade_availability[15],state_world.player_tech_availability[15],state_world.player_upgrade_in_progress[15],state_world.player_pending_upgrades[15]);return false }
	if native_campaign_apply_scenario_masks(&state_world,-1,1) { fmt.println("Invalid campaign identity unexpectedly applied scenario masks.");return false }
	for action_flags, player in state_world.player_scenario_action_flags {
		if action_flags != 0x7fffffff || state_world.player_upgrade_availability[player] != 0x001fffff || state_world.player_tech_availability[player] != 0xf3fff || state_world.player_upgrade_in_progress[player] != 0 || state_world.player_pending_upgrades[player] != 0 {fmt.println("Native campaign state masks did not reach every player slot:",player,action_flags,state_world.player_upgrade_availability[player],state_world.player_tech_availability[player],state_world.player_upgrade_in_progress[player],state_world.player_pending_upgrades[player]);return false}
	}
	// Exercise every executable scenario index, including both alternating base
	// campaigns and the expansion range, through the real map-identity mapping.
	mask_audit_world: Pud
	for index in 0..<len(NATIVE_CAMPAIGN_ACTION_FLAGS) {
		campaign, mission := 0, 0
		if index < 28 {
			mission = index/2+1
			if index%2 == 0 { campaign = 0 } else { campaign = 1 }
		} else {
			offset := index-28
			mission = offset/2+1
			if offset%2 == 0 { campaign = 2 } else { campaign = 3 }
		}
		if native_campaign_scenario_index(campaign,mission) != index || !native_campaign_apply_scenario_masks(&mask_audit_world,campaign,mission) {
			fmt.println("Native campaign scenario mask index could not be applied:",index,campaign,mission)
			return false
		}
		for player in 0..<16 {
			if mask_audit_world.player_scenario_action_flags[player] != NATIVE_CAMPAIGN_ACTION_FLAGS[index] || mask_audit_world.player_upgrade_availability[player] != NATIVE_CAMPAIGN_UPGRADE_AVAILABILITY_MASKS[index] || mask_audit_world.player_tech_availability[player] != NATIVE_CAMPAIGN_TECH_AVAILABILITY_MASKS[index] || mask_audit_world.player_upgrade_in_progress[player] != 0 || mask_audit_world.player_pending_upgrades[player] != 0 {
				fmt.println("Native campaign scenario masks do not match the table:",index,player)
				return false
			}
		}
	}
	return true
}
