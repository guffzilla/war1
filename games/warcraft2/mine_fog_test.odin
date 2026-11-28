package warcraft2

import "core:testing"

@(test)
explored_mines_remain_visible_under_fog :: proc(t: ^testing.T) {
    fog := fog_of_war_create(8, 8)
    defer fog_of_war_destroy(&fog)
    assets: Unit_Assets
    mine := Placed_Unit{kind=92, owner=15, x=3, y=3}
    motion := Native_Motion{x=3*32+16, y=3*32+16}
    testing.expect(t, !fog_entity_visible(&fog, mine, motion, &assets, 0))
    fog.explored[3*8+3] = true
    testing.expect(t, fog_entity_visible(&fog, mine, motion, &assets, 0))
    mine.kind = 0
    testing.expect(t, !fog_entity_visible(&fog, mine, motion, &assets, 0))
}
