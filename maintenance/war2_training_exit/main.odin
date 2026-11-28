package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

Case :: struct {
	producer, item: u8,
	w, h, movement, sx, sy, x, y: int,
	flags, mask: u16,
	layout: string,
	terrain: []u16,
	occupants: []int,
	found: bool,
}

main :: proc() {
	if len(os.args) != 2 { os.exit(2) }
	raw, err := os.read_entire_file(os.args[1], context.temp_allocator)
	cases: []Case
	if err != nil || json.unmarshal(raw, &cases, allocator=context.temp_allocator) != nil || len(cases) != 420 { os.exit(1) }
	for c in cases {
		rules: [110]w.Unit_Rule
		flags, masks: [3]u16
		flags[c.movement], masks[c.movement] = c.flags, c.mask
		rules[c.producer] = {footprint_w=c.w, footprint_h=c.h}
		rules[c.item].movement_class = c.movement
		assets := w.Unit_Assets{rules=rules[:], movement_flags=flags[:], movement_masks=masks[:]}
		units := make([]w.Placed_Unit, len(c.occupants)+1, context.temp_allocator)
		units[0] = {kind=c.producer, x=u16(c.sx), y=u16(c.sy)}
		for cell, i in c.occupants {
			units[i+1] = {kind=2, x=u16(cell%32), y=u16(cell/32)}
		}
		world := w.Pud{width=32, height=32, terrain_flags=c.terrain, units=units}
		x, y, found := w.find_training_spawn_tile(&world, &assets, nil, nil, 0, c.item)
		if found != c.found || found && (x != c.x || y != c.y) {
			fmt.eprintln("Training exit differs", c.producer, c.item, c.layout, c.sx, c.sy, x, y, found, c.x, c.y, c.found)
			os.exit(1)
		}
	}
	fmt.println("Matched", len(cases), "original training exits.")
}
