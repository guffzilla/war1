package warcraft1

import "core:testing"
import runtime "base:runtime"

@(test)
campaign_townhall_peasant_portrait_click_queues_worker :: proc(t: ^testing.T) {
	temp := runtime.default_temp_allocator_temp_begin()
	defer runtime.default_temp_allocator_temp_end(temp)
	old_units, old_buildings := units, buildings
	old_scenario, old_selected_team, old_campaign_race := current_scenario, local_player_team, campaign_race
	old_network_active, old_network_loaded := network_active, online_loaded
	old_local_command_pending := native_local_command_pending
	old_gold, old_wood := player_gold, player_wood
	old_message, old_message_seconds := status_message, status_seconds
	old_hud_scale, old_command_x, old_command_y := HUD_GRID_SCALE, COMMAND_GRID_X, COMMAND_GRID_Y
	old_cell_w, old_cell_h, old_step_x, old_step_y := COMMAND_GRID_CELL_W, COMMAND_GRID_CELL_H, COMMAND_GRID_STEP_X, COMMAND_GRID_STEP_Y
	defer {
		for &building in buildings { delete(building.queue) }
		delete(units)
		delete(buildings)
		units, buildings = old_units, old_buildings
		current_scenario, local_player_team, campaign_race = old_scenario, old_selected_team, old_campaign_race
		network_active, online_loaded = old_network_active, old_network_loaded
		native_local_command_pending = old_local_command_pending
		player_gold, player_wood = old_gold, old_wood
		status_message, status_seconds = old_message, old_message_seconds
		HUD_GRID_SCALE, COMMAND_GRID_X, COMMAND_GRID_Y = old_hud_scale, old_command_x, old_command_y
		COMMAND_GRID_CELL_W, COMMAND_GRID_CELL_H = old_cell_w, old_cell_h
		COMMAND_GRID_STEP_X, COMMAND_GRID_STEP_Y = old_step_x, old_step_y
	}

	units = make([dynamic]Unit, 0, 4)
	buildings = make([dynamic]Building, 0, 4)
	current_scenario = Scenario{race=0, allowed=0xffffffff}
	local_player_team, campaign_race = 0, 0
	network_active, online_loaded = false, false
	native_local_command_pending = false
	player_gold, player_wood = 10000, 10000
	status_message, status_seconds = "", 0
	HUD_GRID_SCALE = 3
	COMMAND_GRID_X, COMMAND_GRID_Y = 21, 495
	COMMAND_GRID_CELL_W, COMMAND_GRID_CELL_H = 93, 72
	COMMAND_GRID_STEP_X, COMMAND_GRID_STEP_Y = 93, 69

	append(&units, Unit{kind=2, team=0, health=400, max_health=400})
	append(&units, Unit{kind=2, team=0, health=400, max_health=400})
	append(&buildings, Building{kind=40, team=0, health=1000, max_health=1000, selected=true, native_selection_order=1, builder=-1})
	append(&buildings, Building{kind=32, team=0, health=1000, max_health=1000, builder=-1})

	commands := selection_commands()
	defer delete(commands)
	peasant_visible := false
	for command in commands {
		if command.action == "train" && command.kind == 2 && command.slot == 0 && command.portrait == 4 { peasant_visible = true }
	}
	if !testing.expect(t, peasant_visible, "The selected Town Hall must expose the Human Peasant portrait in slot 0") { return }
	if !testing.expect(t, population_limit() == network_population_limit(0), "Campaign and displayed food capacity must agree") { return }

	// Exercise the same HUD hit-test and command dispatch used by a real click.
	handle_hud_click(COMMAND_GRID_X+1, COMMAND_GRID_Y+1)
	testing.expect(t, len(buildings[0].queue) == 1 && buildings[0].queue[0] == 2, "Clicking the Peasant portrait must queue a Peasant at the selected Town Hall")
	testing.expect(t, player_gold < 10000 && status_message == "Training queued", "Accepted portrait click must reserve resources and report the queued order")
}
