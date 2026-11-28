package warcraft2

Fog_Of_War :: struct {
	width, height: int,
	visible, explored: []bool,
	visible_shade, explored_shade: []u8,
	temporary_vision_ticks: []int,
}

fog_of_war_create :: proc(width, height: int) -> Fog_Of_War {
	if width <= 0 || height <= 0 { return {} }
	count := width*height
	fog := Fog_Of_War{width=width, height=height, visible=make([]bool, count), explored=make([]bool, count), visible_shade=make([]u8,count), explored_shade=make([]u8,count), temporary_vision_ticks=make([]int, count)}
	for &shade in fog.visible_shade { shade=16 }
	for &shade in fog.explored_shade { shade=16 }
	return fog
}

fog_of_war_destroy :: proc(fog: ^Fog_Of_War) {
	delete(fog.visible)
	delete(fog.explored)
	delete(fog.visible_shade)
	delete(fog.explored_shade)
	delete(fog.temporary_vision_ticks)
	fog^ = {}
}

fog_of_war_reveal_area :: proc(fog: ^Fog_Of_War, center_x, center_y, radius, duration_ticks: int) -> bool {
	if fog.width <= 0 || fog.height <= 0 || len(fog.temporary_vision_ticks) != fog.width*fog.height || duration_ticks <= 0 || radius < 0 || center_x < 0 || center_y < 0 || center_x >= fog.width || center_y >= fog.height { return false }
	for y in max(0, center_y-radius)..=min(fog.height-1, center_y+radius) { for x in max(0, center_x-radius)..=min(fog.width-1, center_x+radius) {
		dx, dy := x-center_x, y-center_y
		if dx*dx+dy*dy > radius*radius { continue }
		cell := y*fog.width+x
		fog.temporary_vision_ticks[cell] = max(fog.temporary_vision_ticks[cell], duration_ticks)
	} }
	return true
}

fog_of_war_advance_temporary_vision :: proc(fog: ^Fog_Of_War) {
	for &ticks in fog.temporary_vision_ticks { if ticks > 0 { ticks -= 1 } }
}

fog_tile_visible :: proc(fog: ^Fog_Of_War, x, y: int) -> bool {
	return x >= 0 && y >= 0 && x < fog.width && y < fog.height && len(fog.visible) == fog.width*fog.height && fog.visible[y*fog.width+x]
}

fog_tile_explored :: proc(fog: ^Fog_Of_War, x, y: int) -> bool {
	return x >= 0 && y >= 0 && x < fog.width && y < fog.height && len(fog.explored) == fog.width*fog.height && fog.explored[y*fog.width+x]
}

fog_entity_visible :: proc(fog: ^Fog_Of_War, unit: Placed_Unit, motion: Native_Motion, assets: ^Unit_Assets, local_player: int) -> bool {
	if int(unit.owner) == local_player { return true }
	x, y := motion_tile_anchor(motion, unit, assets)
	w, h := unit_footprint(assets, unit.kind)
	for fy in 0..<h { for fx in 0..<w {
		if fog_tile_visible(fog, x+fx, y+fy) { return true }
		if unit.kind == 92 && fog_tile_explored(fog, x+fx, y+fy) { return true }
	} }
	return false
}

fog_entity_visible_with_invisibility :: proc(fog: ^Fog_Of_War, unit: Placed_Unit, motion: Native_Motion, assets: ^Unit_Assets, invisibility_ticks: []int, entity_index, local_player: int) -> bool {
	if native_spell_invisible_to_player(invisibility_ticks, entity_index, unit, local_player) { return false }
	return fog_entity_visible(fog, unit, motion, assets, local_player)
}

// The original's sight tables are squares with their corners clipped.  The
// 3x3 table has no clipped corners, the 5x5 through 9x9 tables omit one
// tile per corner, and the larger tables omit three tiles per corner.
native_sight_contains :: proc(dx, dy, radius: int) -> bool {
	if radius < 0 || abs(dx) > radius || abs(dy) > radius { return false }
	if radius <= 1 { return true }
	corner_cut := 1 if radius < 5 else 2
	return (radius-abs(dx))+(radius-abs(dy)) >= corner_cut
}

fog_of_war_update :: proc(fog: ^Fog_Of_War, world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, local_player: int, construction: []Construction_State = nil,harvest:[]Harvest_Order=nil) {
	if fog.width != world.width || fog.height != world.height || len(fog.visible) != world.width*world.height || len(fog.explored) != world.width*world.height { return }
	count:=world.width*world.height
	// Older saves only retain per-cell explored flags. Preserve those cells as
	// fully explored when recovering the newly tracked edge masks.
	if len(fog.visible_shade)!=count {delete(fog.visible_shade);fog.visible_shade=make([]u8,count)}
	if len(fog.explored_shade)!=count {
		delete(fog.explored_shade);fog.explored_shade=make([]u8,count)
		for &shade,i in fog.explored_shade {shade=0 if fog.explored[i] else 16}
	}
	for &tile in fog.visible { tile = false }
	for &shade in fog.visible_shade { shade=16 }
	for unit, index in world.units {
		contained:=harvest_mine_contained(world,harvest,index)
		base_kind := unit_base_kind(unit.kind)
		if index >= len(alive) || !alive[index] && !contained || int(unit.owner) != local_player || index >= len(motions) || int(base_kind) >= len(assets.rules) { continue }
		anchor_x, anchor_y := motion_tile_anchor(motions[index], unit, assets)
		w, h := unit_footprint(assets, unit.kind)
		radius := clamp(assets.rules[base_kind].vision_range,1,9)
        if contained {
         if harvest[index].mine>=len(alive) || !alive[harvest[index].mine] {continue}
         mine:=world.units[harvest[index].mine]
         if int(mine.kind)>=len(assets.rules) {continue}
         anchor_x,anchor_y=int(mine.x),int(mine.y);w,h=unit_footprint(assets,mine.kind)
         radius=clamp(assets.rules[mine.kind].vision_range,1,9)
        }
		// 004ef350 uses a 7x7 stencil for unfinished structures and the
		// 19x19 stencil for Rangers/Berserkers with the sight upgrade.
		if assets.rules[base_kind].flags&0x20!=0 && index<len(construction) && construction[index].active && !construction[index].complete {radius=3}
		if (base_kind==18 || base_kind==19) && int(unit.owner)<len(world.player_upgrade_levels) && world.player_upgrade_levels[unit.owner][9]!=0 {radius=9}
		center_x, center_y := anchor_x+w/2, anchor_y+h/2
		min_x, max_x := max(0, center_x-radius), min(fog.width-1, center_x+radius)
		min_y, max_y := max(0, center_y-radius), min(fog.height-1, center_y+radius)
		for y in min_y..=max_y { for x in min_x..=max_x {
			dx, dy := x-center_x, y-center_y
			if !native_sight_contains(dx, dy, radius) { continue }
			cell := y*fog.width+x
			shade:=u8(0)
			if radius>=1 && radius<=9 {shade=NATIVE_FOG_SHAPES[radius-1][dy+radius][dx+radius]}
			fog.visible_shade[cell]=NATIVE_FOG_COMBINE[fog.visible_shade[cell]][shade]
			fog.explored_shade[cell]=NATIVE_FOG_COMBINE[fog.explored_shade[cell]][shade]
			fog.visible[cell] = true
			fog.explored[cell] = true
		} }
	}
	for ticks, cell in fog.temporary_vision_ticks { if ticks > 0 { fog.visible[cell] = true; fog.visible_shade[cell]=0 } }
}
