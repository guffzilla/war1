package warcraft2

import "core:testing"

@(test)
townhall_peasant_portrait_hitbox_queues_peasant :: proc(t: ^testing.T) {
	units := [1]Placed_Unit{{kind=74, owner=0}}
	world := Pud{units=units[:]}
	world.player_scenario_action_flags[0] = 0xffffffff
	world.player_resources[0] = {gold=1000, lumber=1000, oil=1000}
	rules: [92]Unit_Rule
	rules[2] = Unit_Rule{kind=2, gold_cost=400, construction_rate=5}
	rules[74].flags=0x20
	assets := Unit_Assets{rules=rules[:]}
	alive := [1]bool{true}
	construction: [1]Construction_State
	training: [1]Training_Order
	research: [1]Research_Order

	// This is the in-game Town Hall's Peasant portrait rectangle and slot.
	slot := hud_build_slot(30, 490)
	card := hud_building_card(&world, &assets, alive[:], construction[:], training[:], research[:], 0)
	if !testing.expect(t, slot == 0 && card.present[0] && card.commands[0].item == 2, "Town Hall portrait hitbox must resolve to the Peasant command") { return }

	before := world.player_resources[0]
	accepted := building_command_start(&world, &assets, alive[:], construction[:], training[:], research[:], 0, 0, slot)
	testing.expect(t, accepted && training[0].active && training[0].item == 2, "Clicking the Peasant portrait must start Peasant production")
	testing.expect(t, world.player_resources[0].gold == before.gold-rules[2].gold_cost, "Peasant production must reserve its gold cost")
}
