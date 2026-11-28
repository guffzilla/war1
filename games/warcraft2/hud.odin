package warcraft2

import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"
import ttf "vendor:sdl3/ttf"

HUD_WIDTH :: 320
HUD_MAP_BOX :: sdl.FRect{24, 39, 272, 154}

Hud_Text_Cache :: struct {
	hash: u64,
	texture: ^sdl.Texture,
	w, h: f32,
}

Game_Hud :: struct {
    hide_minimap_terrain:bool,
    preferences:Game_Settings,
    food:Native_Food_Count,
    widgets:[2]Frontend_Sprite_Atlas,
    online:bool,
	human_background, orc_background: ^sdl.Texture,
	minimap: ^sdl.Texture,
	font, resource_font: ^ttf.Font,
	ranked_title_font,ranked_value_font: ^ttf.Font,
	map_bounds: sdl.FRect,
	minimap_tile_hash: u64,
	text: [36]Hud_Text_Cache,
	hotkey_text: [9]Hud_Text_Cache,
	portraits: [2]Hud_Portrait_Atlas,
	locale: map[string]string,
	command_status: string,
}

hud_text_hash :: proc(value: string) -> u64 {
	hash: u64 = 1469598103934665603
	for b in value {
		hash = (hash ~ u64(b))*1099511628211
	}
	return hash
}

hud_text_draw :: proc(renderer: ^sdl.Renderer, font: ^ttf.Font, cache: ^Hud_Text_Cache, value: string, x, y: f32, color:sdl.Color={242,222,177,255}) {
	hash := hud_text_hash(value) ~ (u64(color.r)<<24 | u64(color.g)<<16 | u64(color.b)<<8 | u64(color.a))
	if cache.texture == nil || cache.hash != hash {
		if cache.texture != nil { sdl.DestroyTexture(cache.texture) }
		text, _ := strings.clone_to_cstring(value, context.temp_allocator)
		surface := ttf.RenderText_Blended(font, text, len(value), color)
		if surface == nil { cache.texture = nil; return }
		cache.texture = sdl.CreateTextureFromSurface(renderer, surface)
		cache.w, cache.h = f32(surface.w), f32(surface.h)
		sdl.DestroySurface(surface)
		cache.hash = hash
	}
	if cache.texture != nil {
		destination := sdl.FRect{x, y, cache.w, cache.h}
		_ = sdl.RenderTexture(renderer, cache.texture, nil, &destination)
	}
}

game_hud_create :: proc(renderer: ^sdl.Renderer, data_dir: string, world: ^Pud, terrain: ^sdl.Texture, cv4: []u8) -> (Game_Hud, bool) {
	hud: Game_Hud
    hud.widgets[0]=frontend_load_sprite_atlas(renderer,data_dir,"Classic_HUD_Widgets")
    hud.widgets[1]=frontend_load_sprite_atlas(renderer,data_dir,"Modern_HUD_Widgets")
	human_path, _ := strings.clone_to_cstring(fmt.tprintf("%s/Art/hd/HUD/BG_Human.png", data_dir), context.temp_allocator)
	orc_path, _ := strings.clone_to_cstring(fmt.tprintf("%s/Art/hd/HUD/BG_Orc.png", data_dir), context.temp_allocator)
	hud.human_background = img.LoadTexture(renderer, human_path)
	hud.orc_background = img.LoadTexture(renderer, orc_path)
	if hud.human_background == nil || hud.orc_background == nil {
		fmt.eprintln("Could not load the Remastered in-game HUD background art:", sdl.GetError())
		game_hud_destroy(&hud)
		return {}, false
	}
	_ = sdl.SetTextureScaleMode(hud.human_background, .LINEAR)
	_ = sdl.SetTextureScaleMode(hud.orc_background, .LINEAR)
	hud.portraits[0] = hud_portrait_atlas_load(renderer, data_dir, false)
	hud.portraits[1] = hud_portrait_atlas_load(renderer, data_dir, true)
	_ = read_json(fmt.tprintf("%s/Strings/enUS.json", data_dir), &hud.locale)

	font_path, _ := strings.clone_to_cstring(fmt.tprintf("%s/Font/BLQ55.ttf", data_dir), context.temp_allocator)
	hud.font = ttf.OpenFont(font_path, 13)
	hud.resource_font = ttf.OpenFont(font_path, 18)
	hud.ranked_title_font=ttf.OpenFont(font_path,42)
	hud.ranked_value_font=ttf.OpenFont(font_path,56)
	if hud.font == nil || hud.resource_font == nil {
		fmt.eprintln("Could not load the Remastered HUD font:", sdl.GetError())
		game_hud_destroy(&hud)
		return {}, false
	}

	map_scale := min(HUD_MAP_BOX.w/f32(world.width), HUD_MAP_BOX.h/f32(world.height))
	map_w, map_h := f32(world.width)*map_scale, f32(world.height)*map_scale
	hud.map_bounds = sdl.FRect{HUD_MAP_BOX.x+(HUD_MAP_BOX.w-map_w)*0.5, HUD_MAP_BOX.y+(HUD_MAP_BOX.h-map_h)*0.5, map_w, map_h}
	hud.minimap = sdl.CreateTexture(renderer, .RGBA32, .TARGET, i32(world.width), i32(world.height))
	if hud.minimap == nil {
		fmt.eprintln("Could not create the minimap texture:", sdl.GetError())
		game_hud_destroy(&hud)
		return {}, false
	}
	_ = sdl.SetTextureScaleMode(hud.minimap, .NEAREST)
	return hud, true
}

game_hud_refresh_minimap :: proc(renderer: ^sdl.Renderer, hud: ^Game_Hud, world: ^Pud, terrain: ^sdl.Texture, cv4: []u8, fog: ^Fog_Of_War) {
	hash: u64 = 1469598103934665603
	for tile, index in world.tiles {
		hash = (hash ~ u64(tile))*1099511628211
		if fog_tile_explored(fog, index%world.width, index/world.width) { hash = (hash ~ 0x31)*1099511628211 }
		if fog_tile_visible(fog, index%world.width, index/world.width) { hash = (hash ~ 0x73)*1099511628211 }
	}
	if hud.hide_minimap_terrain {hash=hash~0x51ed270b}
	if hud.minimap_tile_hash == hash { return }
	hud.minimap_tile_hash = hash
	if !sdl.SetRenderTarget(renderer, hud.minimap) {
		fmt.eprintln("Could not refresh the minimap texture:", sdl.GetError())
		return
	}
	_ = sdl.SetRenderDrawColor(renderer, 0, 0, 0, 255)
	_ = sdl.RenderClear(renderer)
	for y in 0..<world.height { for x in 0..<world.width {
        if hud.hide_minimap_terrain {continue}
		if !fog_tile_explored(fog, x, y) && !fog_tile_visible(fog, x, y) { continue }
		tile := world.tiles[y*world.width+x]
		index := native_terrain_tile_index(world.era,cv4,tile)
		source := sdl.FRect{f32(index%16)*32, f32(index/16)*32, 32, 32}
		destination := sdl.FRect{f32(x), f32(y), 1, 1}
		_ = sdl.RenderTexture(renderer, terrain, &source, &destination)
		if !fog_tile_visible(fog, x, y) {
			_ = sdl.SetRenderDrawColor(renderer, 0, 0, 0, 165)
			_ = sdl.RenderFillRect(renderer, &destination)
		}
	} }
	_ = sdl.SetRenderTarget(renderer, nil)
}

game_hud_destroy :: proc(hud: ^Game_Hud) {
    for &atlas in hud.widgets {frontend_destroy_sprite_atlas(&atlas)}
	for &atlas in hud.portraits { hud_portrait_atlas_destroy(&atlas) }
	delete(hud.locale)
	if hud.human_background != nil { sdl.DestroyTexture(hud.human_background); hud.human_background = nil }
	if hud.orc_background != nil { sdl.DestroyTexture(hud.orc_background); hud.orc_background = nil }
	if hud.minimap != nil { sdl.DestroyTexture(hud.minimap); hud.minimap = nil }
	if hud.font != nil { ttf.CloseFont(hud.font); hud.font = nil }
	if hud.resource_font != nil { ttf.CloseFont(hud.resource_font); hud.resource_font = nil }
	if hud.ranked_title_font!=nil {ttf.CloseFont(hud.ranked_title_font);hud.ranked_title_font=nil}
	if hud.ranked_value_font!=nil {ttf.CloseFont(hud.ranked_value_font);hud.ranked_value_font=nil}
	for &entry in hud.text {
		if entry.texture != nil { sdl.DestroyTexture(entry.texture); entry.texture = nil }
	}
	for &entry in hud.hotkey_text {if entry.texture!=nil {sdl.DestroyTexture(entry.texture);entry.texture=nil}}
}

hud_fill :: proc(renderer: ^sdl.Renderer, x, y, w, h: f32, r, g, b, a: u8) {
	_ = sdl.SetRenderDrawColor(renderer, r, g, b, a)
	rect := sdl.FRect{x, y, w, h}
	_ = sdl.RenderFillRect(renderer, &rect)
}

hud_rect :: proc(renderer: ^sdl.Renderer, x, y, w, h: f32, r, g, b, a: u8) {
	_ = sdl.SetRenderDrawColor(renderer, r, g, b, a)
	rect := sdl.FRect{x, y, w, h}
	_ = sdl.RenderRect(renderer, &rect)
}

hud_command_index :: proc(x, y: f32) -> int {
	if x < 20 || x >= 302 || y < 478 || y >= 644 { return -1 }
	column := int((x-20)/145)
	row := int((y-478)/58)
	if column < 0 || column >= 2 || row < 0 || row >= 3 { return -1 }
	if x-(20+f32(column*145)) >= 137 || y-(478+f32(row*58)) >= 50 { return -1 }
	return row*2+column
}

hud_unit_preview :: proc(renderer: ^sdl.Renderer, assets: ^Unit_Assets, unit: Placed_Unit, motion: Native_Motion, hd: bool, x, y, size: f32) {
	w, h := unit_footprint(assets, unit.kind)
	zoom := min(46, size/f32(max(w, h)))
	world_x, world_y := f32(motion.x)/32, f32(motion.y)/32
	cam_x := world_x-(x+size*0.5)/zoom
	cam_y := world_y-(y+size*0.65)/zoom
	_ = draw_unit(renderer, assets, unit, motion, hd, cam_x, cam_y, zoom)
}

hud_unit_name :: proc(assets: ^Unit_Assets, kind: u8) -> string {
	if int(kind) >= len(assets.sprites) { return fmt.tprintf("kind %d", kind) }
	path := assets.sprites[kind].sprite
	start := 0
	for i in 0..<len(path) { if path[i] == '/' { start = i+1 } }
	end := len(path)
	for i in start..<len(path) { if path[i] == '.' { end = i; break } }
	if end > start { return path[start:end] }
	return fmt.tprintf("kind %d", kind)
}

game_hud_draw :: proc(renderer: ^sdl.Renderer, hud: ^Game_Hud, world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive, selected_flags: []bool, hit_points, mana, invisibility_ticks, speed_modifiers: []int, construction: []Construction_State, training_orders: []Training_Order, research_orders: []Research_Order, harvest_orders: []Harvest_Order, fog: ^Fog_Of_War, local_player: int, selected, selection_count: int, cam_x, cam_y, zoom: f32, paused, hd: bool, spell_target_mode: Spell_Target_Mode, game_speed: int, order_target_mode: Hud_Order_Target, worker_build_page: int, placing_building: bool, build_choice: int, expansion: bool,transport:[]Transport_State=nil,food:Hud_Food_Count={}) {
	owner := local_player
 hud.food=food
	background := hud.human_background
	if owner >= 0 && owner < len(world.player_side) && world.player_side[owner] == 1 { background = hud.orc_background }
	background_source := sdl.FRect{1, 1, 855, 2160}
	background_destination := sdl.FRect{0, 0, HUD_WIDTH, 800}
	_ = sdl.RenderTexture(renderer, background, &background_source, &background_destination)

	// The left HUD overlays the battlefield with the original Remastered stonework.
	// Render the live map overview, then place friendly, hostile, and neutral unit markers.
	hud_fill(renderer, hud.map_bounds.x-2, hud.map_bounds.y-2, hud.map_bounds.w+4, hud.map_bounds.h+4, 7, 8, 9, 255)
	_ = sdl.RenderTexture(renderer, hud.minimap, nil, &hud.map_bounds)
	for unit, index in world.units {
		if index >= len(alive) || !alive[index] || unit_is_start_location_marker(unit.kind) { continue }
		if !fog_entity_visible_with_invisibility(fog, unit, motions[index], assets, invisibility_ticks, index, local_player) { continue }
		m := motions[index]
		mx := hud.map_bounds.x+(f32(m.x)/32/f32(world.width))*hud.map_bounds.w
		my := hud.map_bounds.y+(f32(m.y)/32/f32(world.height))*hud.map_bounds.h
		if selected_flags[index] { _ = sdl.SetRenderDrawColor(renderer, 255, 231, 112, 255) }
		else if unit.owner == 15 { _ = sdl.SetRenderDrawColor(renderer, 245, 198, 65, 255) }
		else {color:=native_player_color(unit.owner);_=sdl.SetRenderDrawColor(renderer,color.r,color.g,color.b,255)}
		marker_size := f32(3)
		if selected_flags[index] { marker_size = 5 }
		marker := sdl.FRect{mx-marker_size*0.5, my-marker_size*0.5, marker_size, marker_size}
		_ = sdl.RenderFillRect(renderer, &marker)
	}
	view_left := max(cam_x, 0)
	view_top := max(cam_y, 0)
	view_right := min(cam_x+960/zoom, f32(world.width))
	view_bottom := min(cam_y+800/zoom, f32(world.height))
	if view_right > view_left && view_bottom > view_top {
		view := sdl.FRect{
			hud.map_bounds.x+view_left/f32(world.width)*hud.map_bounds.w,
			hud.map_bounds.y+view_top/f32(world.height)*hud.map_bounds.h,
			(view_right-view_left)/f32(world.width)*hud.map_bounds.w,
			(view_bottom-view_top)/f32(world.height)*hud.map_bounds.h,
		}
		_ = sdl.SetRenderDrawColor(renderer, 255, 238, 185, 255)
		_ = sdl.RenderRect(renderer, &view)
	}
	_ = sdl.SetRenderDrawColor(renderer, 190, 152, 86, 255)
	map_border := sdl.FRect{HUD_MAP_BOX.x, HUD_MAP_BOX.y, HUD_MAP_BOX.w, HUD_MAP_BOX.h}
	_ = sdl.RenderRect(renderer, &map_border)

	hud_resource_strip_draw(renderer,hud,world,owner,hd,food)
	hud_text_draw(renderer, hud.font, &hud.text[4], "SELECTED UNIT", 112, 211)

	if selection_count > 1 {
		hud_text_draw(renderer, hud.font, &hud.text[5], fmt.tprintf("%d units selected", selection_count), 112, 235)
		hud_text_draw(renderer, hud.font, &hud.text[29], "", 32, 437)
		shown := 0
		for unit, index in world.units {
			if index >= len(alive) || !alive[index] || !selected_flags[index] { continue }
			column, row := shown%5, shown/5
			if row >= 3 { break }
			x, y := f32(30+column*51), f32(258+row*48)
			hud_fill(renderer, x, y, 43, 40, 20, 21, 21, 220)
			if unit.owner == 15 { _ = sdl.SetRenderDrawColor(renderer, 215, 179, 94, 255) }
			else if int(unit.owner) == owner { _ = sdl.SetRenderDrawColor(renderer, 72, 165, 212, 255) }
			else { _ = sdl.SetRenderDrawColor(renderer, 177, 72, 65, 255) }
			portrait_frame := sdl.FRect{x, y, 43, 40}
			_ = sdl.RenderRect(renderer, &portrait_frame)
			if !hud_unit_icon_draw(renderer, hud, unit.kind, unit.owner, world.era, hd, x+1, y+1, 41) {
				hud_unit_preview(renderer, assets, unit, motions[index], hd, x+3, y+1, 37)
			}
			max_hp := 1
			if int(unit.kind) < len(assets.rules) { max_hp = max(assets.rules[unit.kind].max_hp,1) }
			color := hud_health_color(hit_points[index], max_hp)
			hud_fill(renderer, x+1, y+37, 41, 3, 39,34,30,255)
			hud_fill(renderer, x+1, y+37, 41*f32(clamp(hit_points[index],0,max_hp))/f32(max_hp), 3, color.r,color.g,color.b,255)
			shown += 1
		}
		hud_text_draw(renderer, hud.font, &hud.text[6], "Group orders: right-click map", 30, 412)
	} else if selected >= 0 && selected < len(world.units) && alive[selected] {
		unit := world.units[selected]
		rule := assets.rules[unit.kind]
		if !hud_unit_icon_draw(renderer, hud, unit.kind, unit.owner, world.era, hd, 28, 237, 76) {
			hud_unit_preview(renderer, assets, unit, motions[selected], hd, 28, 237, 76)
		}
		name := frontend_locale_text(hud.locale, fmt.tprintf("stat_txt_%d", int(unit.kind)+2), hud_unit_name(assets, unit.kind))
		hud_text_draw(renderer, hud.font, &hud.text[5], name, 113, 240)
		hud_text_draw(renderer, hud.font, &hud.text[6], fmt.tprintf("Player %d", unit.owner), 113, 263)
		max_hp := max(rule.max_hp, 1)
		hp := max(0, hit_points[selected])
		hud_text_draw(renderer, hud.font, &hud.text[7], fmt.tprintf("HP  %d / %d", hp, max_hp), 32, 365)
		hud_fill(renderer, 32, 386, 256, 9, 39, 34, 30, 255)
		bar_w := 256*f32(hp)/f32(max_hp)
		color := hud_health_color(hp, max_hp)
		if bar_w > 0 { hud_fill(renderer, 32, 386, min(bar_w,256), 9, color.r, color.g, color.b, 255) }
		hud_rect(renderer, 32, 386, 256, 9, 212, 176, 120, 255)
		if rule.flags&0x20000 != 0 { hud_text_draw(renderer, hud.font, &hud.text[8], fmt.tprintf("MANA %d   ARM %d   DMG %d/%d", mana[selected], rule.armor, rule.basic_damage, rule.piercing_damage), 32, 399) }
		else { hud_text_draw(renderer, hud.font, &hud.text[8], fmt.tprintf("ARM %d   DMG %d/%d   SIGHT %d", rule.armor, rule.basic_damage, rule.piercing_damage, rule.vision_range), 32, 399) }
		if construction[selected].active && !construction[selected].complete {
			hud_text_draw(renderer, hud.font, &hud.text[9], fmt.tprintf("Construction %d%%", construction[selected].progress*100/255), 32, 421)
        } else if harvest_orders[selected].repair && harvest_orders[selected].active {
            hud_text_draw(renderer,hud.font,&hud.text[9],fmt.tprintf("Repairing building #%d",harvest_orders[selected].repair_target),32,421)
        } else if harvest_orders[selected].return_only && harvest_orders[selected].active {
            hud_text_draw(renderer,hud.font,&hud.text[9],"Returning cargo",32,421)
		} else if training_orders[selected].active {
			order := training_orders[selected]
			hud_text_draw(renderer, hud.font, &hud.text[9], fmt.tprintf("Training %d%%", order.progress*100/max(order.duration, 1)), 32, 421)
			hud_fill(renderer, 32, 440, 256, 8, 39, 34, 30, 255)
			hud_fill(renderer, 32, 440, 256*f32(clamp(order.progress, 0, max(order.duration, 1)))/f32(max(order.duration, 1)), 8, 218, 177, 80, 255)
			hud_rect(renderer, 32, 440, 256, 8, 212, 176, 120, 255)
		} else if research_orders[selected].active {
			order := research_orders[selected]
			hud_text_draw(renderer, hud.font, &hud.text[9], fmt.tprintf("Research %d%%", order.progress*100/max(order.duration, 1)), 32, 421)
		} else {
			hud_text_draw(renderer, hud.font, &hud.text[9], "", 32, 421)
		}
		if selected < len(speed_modifiers) && speed_modifiers[selected] < 0 { hud_text_draw(renderer, hud.font, &hud.text[29], fmt.tprintf("SLOWED  %d ticks", -speed_modifiers[selected]), 32, 437) }
		else if selected < len(speed_modifiers) && speed_modifiers[selected] > 0 { hud_text_draw(renderer, hud.font, &hud.text[29], fmt.tprintf("HASTED  %d ticks", speed_modifiers[selected]), 32, 437) }
		else { hud_text_draw(renderer, hud.font, &hud.text[29], "", 32, 437) }
	} else {
		hud_text_draw(renderer, hud.font, &hud.text[5], "No unit selected", 32, 260)
		hud_text_draw(renderer, hud.font, &hud.text[6], "Left-click or drag on the map", 32, 286)
		hud_text_draw(renderer, hud.font, &hud.text[29], "", 32, 437)
	}

 if selection_count==1 && selected>=0 && selected<len(transport) && alive[selected] && transport_kind(world.units[selected].kind) && (world.units[selected].owner==u8(local_player) || online_active && online_seat>=8) {hud_transport_cargo_draw(renderer,hud,world,assets,hit_points,transport[selected],hd)}

	owned_commands := hud_commands_owned(world,alive,selected,local_player)
	combat_card := owned_commands && hud_combat_card_kind(world.units[selected].kind)
	if owned_commands && worker_build_page>0 && (world.units[selected].kind==2 || world.units[selected].kind==3) {
        hud_build_menu_draw(renderer,hud,world,assets,world.units[selected],worker_build_page,hud_build_context(world,alive,construction,local_player,expansion),hd,placing_building,build_choice)
    } else if owned_commands && worker_kind(world.units[selected].kind) {
        gather,cargo:=hud_worker_cargo_state(world,alive,selected_flags,harvest_orders,local_player)
        hud_worker_card_draw(renderer,hud,world,world.units[selected],selection_count,gather,cargo,expansion,hd)
    } else if owned_commands && transport_kind(world.units[selected].kind) && selected<len(transport) {
        hud_transport_card_draw(renderer,hud,world,world.units[selected],transport[selected],selection_count,hd)
    } else if combat_card {
		hud_text_draw(renderer,hud.font,&hud.text[10],"COMMANDS",112,453)
		hud_combat_card_draw(renderer,hud,world.units[selected],world.era,hd,order_target_mode,native_player_upgrade_levels(world,world.units[selected].owner),native_attack_ground_allowed(assets,world.units[selected].kind))
    } else if owned_commands && int(world.units[selected].kind)<len(assets.rules) && assets.rules[world.units[selected].kind].flags&0x20!=0 {
        hud_building_card_draw(renderer,hud,world,assets,alive,construction,training_orders,research_orders,selected,hd)
    } else if owned_commands {
    // Caster controls remain until their native card mapping is complete.
	hud_text_draw(renderer, hud.font, &hud.text[10], "COMMANDS / SKILLS", 112, 453)
	commands: [6][2]string = {
		{"MOVE", "Right-click terrain"},
		{"ATTACK", "Right-click enemy"},
		{"SELECT", "Left-click / drag"},
		{"PAUSE", "Space"},
		{"BUILD", "Select a worker"},
		{"HARVEST", "Select a worker"},
	}
	if selected >= 0 && selected < len(world.units) && alive[selected] {
		kind := world.units[selected].kind
		_, can_build := builder_building_kind(kind, 0)
		if !can_build { commands[4] = {"UNIT STATS", "Armor / damage / sight"} }
		if kind == 2 || kind == 3 { commands[5] = {"HARVEST", "Right-click mines / trees"} }
		else if oil_tanker_kind(kind) { commands[5] = {"HARVEST", "Right-click oil platform"} }
		else { commands[5] = {"ORDERS", "Right-click to command"} }
		if int(kind) < len(assets.rules) && assets.rules[kind].flags&0x20 != 0 {
			commands[0] = {"BUILDING", "Buildings cannot move"}
			commands[1] = {"BUILDING", "Buildings cannot attack"}
			training_choices, training_count := native_training_choices_for_producer(world, alive, construction, selected)
			if training_count > 0 {
				item := training_choices[0]
				commands[4] = {"TRAIN", fmt.tprintf("%s: train (%d)",hotkey_hint(fmt.tprintf("train.%d",item)),item)}
			} else { commands[4] = {"TRAIN", "No available unit"} }
			research_choices, research_count := native_research_choices_for_building(world, assets, alive, construction, selected)
			if research_count > 0 {
				commands[5] = {"RESEARCH", "Choose an upgrade icon"}
			} else { commands[5] = {"RESEARCH", "No available upgrade"} }
		}
		if can_build { commands[4] = {"BASIC BUILD", fmt.tprintf("%s: choose a building",hotkey_hint("basic"))}; commands[5] = {"ADVANCED BUILD",hotkey_hint("advanced")} }
		spell := native_spell_for_caster(kind)
		if spell != .NONE {
			label := "HEAL"
			hint := "Research at a Church"
			if spell == .SLOW { label = "SLOW"; hint = "Learn Slow at Mage Tower" }
			else if spell == .HASTE { label = "HASTE"; hint = "Learn Haste at Temple" }
			else if spell == .BLOODLUST { label = "BLOODLUST"; hint = "Learn at Altar of Storms" }
			if native_spell_available(world, assets, world.units[selected], spell) {
				if spell == .HEAL { hint = "Click, then friendly unit" }
				else if spell == .BLOODLUST { hint = "Click, then friendly unit" }
				else { hint = "Click, then target a unit" }
			}
			commands[4] = {label, hint}
		}
		if native_heal_caster_kind(kind) {
			if native_spell_available(world, assets, world.units[selected], .HOLY_VISION) { commands[5] = {"VISION", "Click map area to reveal"} }
			else { commands[5] = {"VISION", "Paladin Training at Church"} }
			if native_spell_available(world, assets, world.units[selected], .EXORCISM) { commands[1] = {"EXORCISM", "Click an area (7 x 7 tiles)"} }
			else { commands[1] = {"EXORCISM", "Learn Exorcism at Church"} }
		}
		if native_raise_dead_caster_kind(kind) {
			if native_spell_available(world, assets, world.units[selected], .WHIRLWIND) { commands[2] = {"WHIRLWIND", "Click area for roaming storm"} }
			else { commands[2] = {"WHIRLWIND", "Learn at Temple of the Damned"} }
			if native_spell_available(world, assets, world.units[selected], .DEATH_AND_DECAY) { commands[3] = {"DEATH AND DECAY", "Click area for five rot fields"} }
			else { commands[3] = {"DEATH AND DECAY", "Learn at Temple of the Damned"} }
			if native_spell_available(world, assets, world.units[selected], .DEATH_COIL) { commands[0] = {"DEATH COIL", "Click area; 50 shared damage"} }
			else { commands[0] = {"DEATH COIL", "Learn at Temple of Damned"} }
			if native_spell_available(world, assets, world.units[selected], .RAISE_DEAD) { commands[5] = {"RAISE DEAD", "Click near corpses"} }
			else { commands[5] = {"RAISE DEAD", "Learn at Temple of the Damned"} }
			if native_spell_available(world, assets, world.units[selected], .UNHOLY_ARMOR) { commands[1] = {"UNHOLY ARMOR", "Click, then target unit"} }
			else { commands[1] = {"UNHOLY ARMOR", "Learn at Temple"} }
		}
		if native_runes_caster_kind(kind) {
			if native_spell_available(world, assets, world.units[selected], .RUNES) { commands[2] = {"RUNES", "Click tile to lay five traps"} }
			else { commands[2] = {"RUNES", "Learn at Altar of Storms"} }
		}
		if native_polymorph_caster_kind(kind) {
			if native_spell_available(world, assets, world.units[selected], .FLAME_SHIELD) { commands[0] = {"FLAME SHIELD", "Click, then any unit"} }
			else { commands[0] = {"FLAME SHIELD", "Learn at Mage Tower"} }
			if native_spell_available(world, assets, world.units[selected], .POLYMORPH) { commands[1] = {"POLYMORPH", "Click an enemy unit"} }
			else { commands[1] = {"POLYMORPH", "Learn at Mage Tower"} }
			if native_spell_available(world, assets, world.units[selected], .INVISIBILITY) { commands[2] = {"INVISIBILITY", "Click a unit to hide"} }
			else { commands[2] = {"INVISIBILITY", "Learn at Mage Tower"} }
			if native_spell_available(world, assets, world.units[selected], .BLIZZARD) { commands[5] = {"BLIZZARD", "Click area to rain ice"} }
			else { commands[5] = {"BLIZZARD", "Learn at Mage Tower"} }
		}
		if kind == 13 || kind == 23 {
			if native_spell_available(world, assets, world.units[selected], .EYE_OF_KILROGG) { commands[5] = {"EYE OF KILROGG", "Click map to summon scout"} }
			else { commands[5] = {"EYE OF KILROGG", "Learn at Altar of Storms"} }
		}
	}
	for i in 0..<6 {
		column, row := i%2, i/2
		x, y := f32(20+column*145), f32(478+row*58)
		hud_fill(renderer, x, y, 137, 50, 22, 22, 21, 232)
		hud_rect(renderer, x, y, 137, 50, 177, 143, 91, 245)
		cache_label := 11+i*2
		cache_hint := cache_label+1
		hud_text_draw(renderer, hud.font, &hud.text[cache_label], commands[i][0], x+8, y+5)
		hud_text_draw(renderer, hud.font, &hud.text[cache_hint], commands[i][1], x+8, y+27)
	}

	}

	if order_target_mode == .MOVE { hud_text_draw(renderer,hud.font,&hud.text[23],"Move: left-click a destination",20,668) }
	else if order_target_mode == .PATROL {hud_text_draw(renderer,hud.font,&hud.text[23],"Patrol: left-click the other endpoint",20,668)}
	else if order_target_mode == .ATTACK_GROUND {hud_text_draw(renderer,hud.font,&hud.text[23],"Attack Ground: left-click a map tile",20,668)}
	else if order_target_mode == .ATTACK { hud_text_draw(renderer,hud.font,&hud.text[23],"Attack: click an enemy or destination",20,668) }
	else if order_target_mode == .HARVEST {hud_text_draw(renderer,hud.font,&hud.text[23],"Harvest: left-click a mine or trees",20,668)}
    else if order_target_mode == .REPAIR {hud_text_draw(renderer,hud.font,&hud.text[23],"Repair: left-click a damaged building",20,668)}
    else if spell_target_mode == .HOLY_VISION { hud_text_draw(renderer, hud.font, &hud.text[23], "Click an area to reveal it for 1.5 seconds", 20, 668) }
	else if spell_target_mode == .HEAL { hud_text_draw(renderer, hud.font, &hud.text[23], "Select a friendly organic unit to heal", 20, 668) }
	else if spell_target_mode == .SLOW { hud_text_draw(renderer, hud.font, &hud.text[23], "Select a visible unit to slow", 20, 668) }
	else if spell_target_mode == .HASTE { hud_text_draw(renderer, hud.font, &hud.text[23], "Select a visible unit to haste", 20, 668) }
	else if spell_target_mode == .BLOODLUST { hud_text_draw(renderer, hud.font, &hud.text[23], "Select a friendly unit to empower", 20, 668) }
	else if spell_target_mode == .UNHOLY_ARMOR { hud_text_draw(renderer, hud.font, &hud.text[23], "Click unit: half HP, immune (500)", 20, 668) }
	else if spell_target_mode == .POLYMORPH { hud_text_draw(renderer, hud.font, &hud.text[23], "Click an enemy to polymorph it", 20, 668) }
	else if spell_target_mode == .FLAME_SHIELD { hud_text_draw(renderer, hud.font, &hud.text[23], "Click any living non-building unit", 20, 668) }
	else if spell_target_mode == .INVISIBILITY { hud_text_draw(renderer, hud.font, &hud.text[23], "Click a unit to hide from enemies for 2,000 ticks", 20, 668) }
	else if spell_target_mode == .BLIZZARD { hud_text_draw(renderer, hud.font, &hud.text[23], "Click an area to rain Blizzard projectiles; nearby allies can be hit", 20, 668) }
	else if spell_target_mode == .EYE_OF_KILROGG { hud_text_draw(renderer, hud.font, &hud.text[23], "Click a map tile to summon an Eye of Kilrogg scout", 20, 668) }
	else if spell_target_mode == .DEATH_COIL { hud_text_draw(renderer, hud.font, &hud.text[23], "Click area: Death Coil shares up to 50 damage and heals its caster", 20, 668) }
	else if spell_target_mode == .WHIRLWIND { hud_text_draw(renderer, hud.font, &hud.text[23], "Click area: roaming storm pulses for 800 updates", 20, 668) }
	else if spell_target_mode == .RUNES { hud_text_draw(renderer, hud.font, &hud.text[23], "Click tile: lay five runes in a cross; traps deal 50 damage", 20, 668) }
	else if spell_target_mode == .DEATH_AND_DECAY { hud_text_draw(renderer, hud.font, &hud.text[23], "Click area: five rot fields deal splash damage for ten updates", 20, 668) }
	else if spell_target_mode == .RAISE_DEAD { hud_text_draw(renderer, hud.font, &hud.text[23], "Click near corpses to raise up to five Skeletons", 20, 668) }
	else if spell_target_mode == .EXORCISM { hud_text_draw(renderer, hud.font, &hud.text[23], "Click an area to damage nearby Undead", 20, 668) }
	else if paused { hud_text_draw(renderer, hud.font, &hud.text[23], "PAUSED", 137, 668) }
    widgets:=hud.widgets[1 if hd else 0]
    orc:=owner>=0 && owner<len(world.player_side) && world.player_side[owner]==1
    graphics:=GAME_GRAPHICS_HUD_BUTTON
    frontend_draw_sprite(renderer,widgets,"f5_inset_orc" if orc else "f5_inset_human",graphics.x,graphics.y,graphics.w,graphics.h)
    frontend_draw_sprite(renderer,widgets,"f5",graphics.x,graphics.y,graphics.w,graphics.h)
    for r in ([2]sdl.FRect{GAME_MENU_HUD_BUTTON,GAME_PAUSE_HUD_BUTTON}) {frontend_draw_sprite(renderer,widgets,"hud_orc_small" if orc else "hud_human_small",r.x,r.y,r.w,r.h)}
    hud_text_draw(renderer,hud.font,&hud.text[33],"Menu",GAME_MENU_HUD_BUTTON.x+44,10)
    hud_text_draw(renderer,hud.font,&hud.text[34],"Resume" if paused else "Pause",GAME_PAUSE_HUD_BUTTON.x+38,10)
    if hud.online && !paused {hud_fill(renderer,GAME_PAUSE_HUD_BUTTON.x,GAME_PAUSE_HUD_BUTTON.y,GAME_PAUSE_HUD_BUTTON.w,GAME_PAUSE_HUD_BUTTON.h,0,0,0,140)}
}
