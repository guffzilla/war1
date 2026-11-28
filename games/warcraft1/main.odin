package warcraft1

import "core:fmt"
import transition "../../shared/transition"
import "core:math"
import "core:os"
import "core:encoding/json"
import "core:strings"
import arena_player "../../shared/player"
import sdl "vendor:sdl3"
import sdlimg "vendor:sdl3/image"
import mix "vendor:sdl3/mixer"
import ttf "vendor:sdl3/ttf"

WINDOW_W :: 1280
// The original frontend canvas is 3840x2160 and the shipped backgrounds are
// 16:9. A 1280x720 logical window keeps one uniform 1/3 frontend scale.
WINDOW_H :: 720
HUD_H    :: 0
HUD_W: int = 330
WORLD_W: int = WINDOW_W-330
TILE     :: 48
MAX_MAP_CELLS :: 128*128
MAP_W: int = 64
MAP_H: int = 64
DATA_ROOT: string = "Warcraft I Remastered/x86/data/hd/units/"
DATA_DIR: string = "Warcraft I Remastered/x86/data/"

Sprite_Atlas :: struct {
	texture: ^sdl.Texture,
	team_texture: ^sdl.Texture,
	team_records: map[string]Sprite_Record,
	owner_textures: [8]^sdl.Texture,
	owner_palettes: [8]^sdl.Palette,
	frames: map[string]sdl.FRect,
	records: map[string]Sprite_Record,
}

terrain_atlas: ^sdl.Texture
terrain_frames: [dynamic]sdl.FRect
terrain_tiles: [MAX_MAP_CELLS]u16
terrain_flags: [MAX_MAP_CELLS]u16
minimap_map_colors: []u8
minimap_pixels: [MAX_MAP_CELLS]Minimap_Pixel
minimap_texture: ^sdl.Texture
audio_mixer: ^mix.Mixer
music_audio: ^mix.Audio
music_track: ^mix.Track
briefing_track: ^mix.Track
sfx_tracks: [50]^mix.Track
sfx_track_audio: [50]^mix.Audio
native_audio_identity: map[^mix.Audio]string
sfx_button, sfx_build, sfx_explode, sfx_slime: ^mix.Audio
sfx_bowfire, sfx_bowhit, sfx_club, sfx_catapult, sfx_fireball, sfx_firehit: ^mix.Audio
sfx_sword1, sfx_sword2, sfx_sword3: ^mix.Audio
sfx_axes: [4]^mix.Audio
sfx_building_explosions: [3]^mix.Audio
native_scenario_audio: [2][8]^mix.Audio
native_order_ack_audio: [2][4]^mix.Audio
native_result_voice_audio: [2][8]^mix.Audio

Sprite_Rect :: struct { x, y, w, h: int }
Sprite_Size :: struct {w,h: int}
Sprite_Record :: struct { frame: Sprite_Rect, spriteSourceSize: Sprite_Rect, sourceSize: Sprite_Size, trimmed: bool }
Sprite_Metadata :: struct { frames: map[string]Sprite_Record }
Minimap_Pixel :: struct { r,g,b,a: u8 }

Unit :: struct {
	entity_id: u32,
	native_slot: u16,
	native_startup_delay: u8,
	native_startup_clock: f32,
	x, y: f32,
	target_x, target_y: f32,
	team: u8,
	sprite_name: string,
	direction: u8,
	selected: bool,
	native_selection_order: u8,
	health: f32,
	// Decay and daemon healing can reach zero HP without setting death status.
	native_zero_health_active: bool,
	attack_wait: f32,
	order_target: int,
	gathering: bool,
	gather_index: int,
	gather_wait: f32,
	mining: bool,
	mine_index: int,
	carried_gold: int,
	returning_gold: bool,
    kind: int,
    // Native entity +0x1c chooses the command card. Workers change this to
    // profiles 53..56 while browsing their building pages.
    native_command_profile: u8,
    native_sound_id: u8,
    max_health, damage, attack_range, move_speed, mana: f32,
    animation_clock: f32,
	death_clock,attack_animation: f32,
	death_script: Native_Motion,
	death_script_clock: f32,
	death_phase: int, // 0 pending, 1 dying, 2 corpse, 3 released
	native_score_registered: bool,
	death_hidden: bool,
	native_release_pending: bool,
	native_ai_rebuild,native_ai_reserved: bool,
	native_ai_reserve_timer: u16,
	native_ai_reserve_clock: f32,
	decay_clock: f32,
	attack_pending: bool,
	attack_windup: f32,
	move_order: bool,
	invisible_seconds,invulnerable_seconds: f32,
	repair_target: int,
	construction_target: int,
	construction_inside, construction_waiting: bool,
	resource_inside, resource_deposit: bool,
	resource_target: int,
	resource_script: Native_Motion,
	resource_clock: f32,
	entry: Native_Worker_Entry,
	wall_construction: Native_Wall_Construction,
	order_transition: Native_Order_Transition,
    building_target, wall_target, carried_wood: int,
    next_x, next_y, path_wait: f32,
	native_collision_failures: u8,
	native_collision_script: Native_Motion,
	native_collision_clock: f32,
	// Native unit +0x3c points to the hostile unit that most recently
	// acquired this unit as an aggressor/retaliation target.
	native_secondary_target_id: u32,
	// Native +0x18 suppresses repeated team alert dispatches for 4000 ticks.
	native_alert_seconds: f32,
	// Order type/suborder chosen by the last traced native callback.
	native_callback_order, native_callback_suborder: u8,
	// 0050a850 per-entity fog callback markers at native status bits 0x20/0x100.
	native_fog_dispatch_flags: u16,
	// Transient native +0x10 state bits used while a worker target cursor is active.
	native_status_flags: u16,
	// Original status 0x8000: a resolved group order awaits dispatch jitter.
	native_group_delay: bool,
	native_status_checkpoint_consumed: bool,
	native_ai_flags: u16,
	native_ai_route: u16,
	native_ai_spell: Native_AI_Spell,
	native_ai_anchor: [2]int,
	native_idle_script: Native_Motion,
	native_idle_clock: f32,
    path_revision: int,
	native_path: [20]u8,
	native_path_cursor,native_path_goal,native_path_expected: int,
	native_path_valid: bool,
	motion: Native_Motion,
	motion_clock: f32,
	motion_checkpoint: bool,
	ground_cell: int,
	native_ground_detached: bool,
	attack_script: Native_Motion,
	attack_clock: f32,
	attack_sound: u8,
	repair_script: Native_Motion,
	repair_clock: f32,
	native_worker_arrival: Native_Worker_Arrival,
	native_worker_memory: Native_Worker_Memory,
	native_worker_return: Native_Worker_Return,
	harvest_script: Native_Motion,
	harvest_clock: f32,
	harvest_ticks: int,
	harvest_sound: u8,
	mana_ticks: int,
	mana_clock: f32,
}

Building :: struct {
	entity_id: u32,
	native_slot: u16,
	native_selection_order: u8,
	native_startup_delay: u8,
	native_startup_clock: f32,
	x, y: f32,
	team: u8,
	sprite_name: string,
	health: f32,
	footprint: int,
	height: int,
    kind: int,
    max_health: f32,
    constructing, selected: bool,
    build_remaining, build_duration: f32,
	// build_progress maps signed native +0x56, also used for repair charges.
	build_wait,build_progress: int,
    builder: int,
    queue: [dynamic]int,
    queue_time: f32,
	training_counter,research_counter: Native_Production,
	wall_construction: Native_Wall_Construction,
	native_score_registered: bool,
	research: string,
	research_time,research_duration: f32,
	research_cost: int,
	death: Native_Structure_Death,
	native_ai_idle: Native_Motion,
	native_ai_clock: f32,
	native_ai_timer: int,
	native_ai_free_training: bool,
	// Original flags 0x400 (rebuild after release) and 0x200 (reserved slot).
	native_ai_rebuild,native_ai_reserved: bool,
	native_ai_reserve_timer: u16,
	native_ai_reserve_clock: f32,
	// Static structures retain the native owner callback marker after first reveal.
	native_fog_dispatch_flags: u16,
}

units: [dynamic]Unit
buildings: [dynamic]Building
Mine :: struct {
	entity_id: u32,
	native_slot: u16,
	native_selection_order: u8,
	native_startup_delay: u8,
	native_startup_clock: f32,
	x, y: f32,
	team: u8,
	health, max_health: f32,
	gold: int,
	selected: bool,
	native_score_registered: bool,
	death: Native_Structure_Death,
}
mines: [dynamic]Mine
next_entity_id: u32 = 1
local_player_team: u8 = 0
network_active: bool
camera_x, camera_y: f32
human_sprites, orc_sprites: Sprite_Atlas
building_sprites, hud_sprites: Sprite_Atlas
mission_objective: string
mission_title: string
mission_intro: string
selection_dragging: bool
selection_start_x, selection_start_y, selection_mouse_x, selection_mouse_y: f32
selection_additive: bool
last_selection_click_entity_id: u32
last_selection_click_tick: u64
minimap_dragging: bool
build_mode: string
native_build_kind: int = -1
worker_mode: string
game_started: bool
briefing_screen: bool
player_gold: int = 1000
player_wood: int = 400

set_color :: proc(r: ^sdl.Renderer, red, green, blue: u8) {
	_ = sdl.SetRenderDrawColor(r, red, green, blue, 255)
}

fill :: proc(r: ^sdl.Renderer, x, y, w, h: f32) {
	rect := sdl.FRect{x, y, w, h}
	_ = sdl.RenderFillRect(r, &rect)
}

draw_atlas_sprite :: proc(r: ^sdl.Renderer, atlas: Sprite_Atlas, key: string, x, y, w, h: f32) {
	if atlas.texture == nil { return }
	if frame, ok := atlas.frames[key]; ok {
		dst := sdl.FRect{x, y, w, h}
		_ = sdl.RenderTexture(r, atlas.texture, &frame, &dst)
	}
}

direction_for :: proc(dx, dy: f32) -> u8 {
	if abs(dx) > abs(dy)*2 { if dx > 0 { return 2 }; return 6 }
	if abs(dy) > abs(dx)*2 { if dy > 0 { return 4 }; return 0 }
	if dx > 0 { if dy > 0 { return 3 }; return 1 }
	if dy > 0 { return 5 }
	return 7
}

load_sprite_atlas :: proc(renderer: ^sdl.Renderer, image_path, metadata_path, frame_key: string) -> Sprite_Atlas {
	atlas := Sprite_Atlas{}
	image_cstring, path_error := strings.clone_to_cstring(image_path, context.temp_allocator)
	if path_error != nil { return atlas }
	atlas.texture = sdlimg.LoadTexture(renderer, image_cstring)
	if atlas.texture == nil { return atlas }
	bytes, read_error := os.read_entire_file(metadata_path, context.allocator)
	if read_error != nil {
		fmt.println("Could not read sprite metadata:", metadata_path)
		return atlas
	}
	defer delete(bytes)
	metadata: Sprite_Metadata
	if json_error := json.unmarshal(bytes, &metadata); json_error != nil {
		fmt.println("Could not parse sprite metadata:", metadata_path)
		return atlas
	}
	atlas.frames = make(map[string]sdl.FRect, context.allocator)
	atlas.records=metadata.frames
	for key, record in metadata.frames {
		atlas.frames[key] = sdl.FRect{f32(record.frame.x), f32(record.frame.y), f32(record.frame.w), f32(record.frame.h)}
	}
	if _, ok := atlas.frames[frame_key]; !ok {
		fmt.println("Sprite frame not found in metadata:", frame_key)
	}
	graphics_load_team_mask(renderer,&atlas,image_path,metadata_path)
	return atlas
}

load_audio :: proc(relative_path: string,predecode := false) -> ^mix.Audio {
	if audio_mixer == nil { return nil }
	path, err := strings.clone_to_cstring(fmt.tprintf("%s%s", DATA_DIR, relative_path), context.temp_allocator)
	if err != nil { return nil }
	audio:=mix.LoadAudio(audio_mixer, path, predecode)
	if audio!=nil && native_audio_identity!=nil {native_audio_identity[audio]=relative_path}
	return audio
}

parse_music_loop_integer :: proc(bytes: []u8, index: ^int) -> (int, bool) {
	for index^ < len(bytes) && (bytes[index^] == u8(' ') || bytes[index^] == u8('\t') || bytes[index^] == u8('\r') || bytes[index^] == u8('\n')) {
		index^ += 1
	}
	if index^ >= len(bytes) { return 0, false }
	value := 0
	has_digit := false
	for index^ < len(bytes) && bytes[index^] >= u8('0') && bytes[index^] <= u8('9') {
		value = value*10 + int(bytes[index^]-u8('0'))
		index^ += 1
		has_digit = true
	}
	return value, has_digit
}

native_music_loop_points :: proc(audio_filename, metadata_filename: string) -> (int, int, bool) {
	metadata_name:=metadata_filename
	if metadata_name == "" {
		if !strings.has_suffix(audio_filename, ".ogg") { return 0, 0, false }
		stem := audio_filename[:len(audio_filename)-4]
		if strings.has_suffix(stem, "_r") { stem = stem[:len(stem)-2] }
		metadata_name = fmt.tprintf("%s.txt", stem)
	}
	metadata_path := fmt.tprintf("%ssound/music/%s", DATA_DIR, metadata_name)
	bytes, err := os.read_entire_file(metadata_path, context.temp_allocator)
	if err != nil { return 0, 0, false }
	defer delete(bytes,context.temp_allocator)
	index := 0
	loop_start, start_ok := parse_music_loop_integer(bytes, &index)
	loop_end, end_ok := parse_music_loop_integer(bytes, &index)
	if !start_ok || !end_ok || loop_start < 0 || loop_end <= loop_start { return 0, 0, false }
	return loop_start, loop_end, true
}

play_music_full_track_loop :: proc(track: ^mix.Track) -> bool {
	if !mix.PlayTrack(track, 0) { return false }
	_=mix.SetTrackLoops(track, -1)
	return true
}

play_music_with_native_loop :: proc(track: ^mix.Track, audio: ^mix.Audio, audio_filename: string, metadata_filename := "") -> bool {
	if track == nil || audio == nil || !mix.SetTrackAudio(track, audio) { return false }
	_=mix.SetTrackGain(track, 0 if music_muted else music_volume)
	options := sdl.CreateProperties()
	if options == 0 { return play_music_full_track_loop(track) }
	properties_ok := sdl.SetNumberProperty(options, mix.PROP_PLAY_LOOPS_NUMBER, -1)
	loop_start, loop_end, has_loop_points := native_music_loop_points(audio_filename, metadata_filename)
	if has_loop_points {
		properties_ok = properties_ok && sdl.SetNumberProperty(options, mix.PROP_PLAY_LOOP_START_FRAME_NUMBER, sdl.Sint64(loop_start))
		properties_ok = properties_ok && sdl.SetNumberProperty(options, mix.PROP_PLAY_MAX_FRAME_NUMBER, sdl.Sint64(loop_end))
	} else {
		fmt.println("Music loop metadata unavailable; looping full track:", audio_filename)
	}
	if !properties_ok {
		sdl.DestroyProperties(options)
		fmt.println("Could not configure native music loop properties; looping full track:", audio_filename, sdl.GetError())
		return play_music_full_track_loop(track)
	}
	defer sdl.DestroyProperties(options)
	return mix.PlayTrack(track, options)
}

play_sound :: proc(audio: ^mix.Audio) {
	if audio_mixer == nil || audio == nil {return}
	// FUN_004f4ca0 stops the previous channel for the same registered sample,
	// then uses Mix_PlayChannel(-1,...). Preserve that single-instance rule.
	identity:=""
	if native_audio_identity!=nil {identity=native_audio_identity[audio]}
	for track,i in sfx_tracks {
		if track==nil || !mix.TrackPlaying(track) {continue}
		existing:=sfx_track_audio[i]
		same_sample:=existing==audio
		if !same_sample && existing!=nil && identity!="" && native_audio_identity!=nil {same_sample=native_audio_identity[existing]==identity}
		if same_sample {
			_=mix.StopTrack(track,0)
			_=mix.SetTrackAudio(track,nil)
			sfx_track_audio[i]=nil
		}
	}
	for track,i in sfx_tracks {
		if track==nil || mix.TrackPlaying(track) {continue}
		if mix.SetTrackAudio(track,audio) {
			sfx_track_audio[i]=audio
			_=mix.SetTrackGain(track,sfx_volume)
			if mix.PlayTrack(track,0) {return}
			sfx_track_audio[i]=nil
		}
	}
}

audio_position_visible :: proc(x,y: f32) -> bool {
	sx:=x*f32(TILE)-camera_x
	sy:=y*f32(TILE)-camera_y
	return sx>=0 && sx<f32(WORLD_W) && sy>=0 && sy<f32(WINDOW_H-HUD_H)
}

play_spatial_sound :: proc(audio: ^mix.Audio,x,y: f32) {
	if audio_position_visible(x,y) {play_sound(audio)}
}

read_u16_le :: proc(bytes: []u8, offset: int) -> u16 {
	if offset < 0 || offset+1 >= len(bytes) { return 0 }
	return u16(bytes[offset]) | (u16(bytes[offset+1]) << 8)
}

read_u32_le :: proc(bytes: []u8, offset: int) -> u32 {
	if offset < 0 || offset+3 >= len(bytes) { return 0 }
	return u32(bytes[offset]) | (u32(bytes[offset+1]) << 8) | (u32(bytes[offset+2]) << 16) | (u32(bytes[offset+3]) << 24)
}

load_terrain :: proc(renderer: ^sdl.Renderer) {
    if !load_terrain_cells() { campaign_error = "Could not load mission terrain"; return }
	delete(minimap_map_colors)
	map_colors_path:=fmt.tprintf("%shd/classic/%s_mapColors.bin",DATA_DIR,current_scenario.era)
	map_colors, map_colors_error:=os.read_entire_file(map_colors_path,context.allocator)
	if map_colors_error==nil {minimap_map_colors=map_colors}
    if renderer == nil { return }
	if !load_minimap_palette() {return}
	if minimap_texture!=nil {sdl.DestroyTexture(minimap_texture);minimap_texture=nil}
	minimap_texture=sdl.CreateTexture(renderer,.RGBA32,.STREAMING,i32(MAP_W),i32(MAP_H))
	if minimap_texture!=nil {_=sdl.SetTextureScaleMode(minimap_texture,.NEAREST)}
	era := "Forest"
    if current_scenario.era == "swamp" { era = "Swamp" }; if current_scenario.era == "dung" { era = "Dung" }
    image_path := fmt.tprintf("%shd/bgs/bgs_%s.png", DATA_DIR, era)
	metadata_path := fmt.tprintf("%shd/bgs/bgs_%s.json", DATA_DIR, era)
	image_cstring, path_error := strings.clone_to_cstring(image_path, context.temp_allocator)
	if path_error != nil { return }
	terrain_atlas = sdlimg.LoadTexture(renderer, image_cstring)
	if terrain_atlas == nil { return }
	// 00513d60 registers the HD background atlas with linear sampling.
	// 005100b0 loads both terrain and fog entries from that same atlas.
	_=sdl.SetTextureScaleMode(terrain_atlas,.LINEAR)
	_=sdl.SetTextureBlendMode(terrain_atlas,sdl.BLENDMODE_BLEND)
	bytes, read_error := os.read_entire_file(metadata_path, context.allocator)
	if read_error != nil { return }
	defer delete(bytes)
	metadata: Sprite_Metadata
	if json_error := json.unmarshal(bytes, &metadata); json_error != nil { return }
	defer free_sprite_records(&metadata.frames)
	delete(terrain_frames)
	terrain_frames = make([dynamic]sdl.FRect, len(metadata.frames), context.allocator)
	for tile_id in 0..<len(terrain_frames) {
		key := fmt.tprintf("%s_%v", current_scenario.era, tile_id)
		if record, ok := metadata.frames[key]; ok {
			terrain_frames[tile_id] = sdl.FRect{f32(record.frame.x), f32(record.frame.y), f32(record.frame.w), f32(record.frame.h)}
		}
	}
}

draw_world :: proc(r: ^sdl.Renderer) {
	graphics_prepare(r)
	terrain_atlas,terrain_frames:=graphics_terrain()
	building_sprites:=graphics_world_atlas(building_sprites)
	set_color(r, 23, 29, 33)
	_ = sdl.RenderClear(r)
	world_view:=sdl.Rect{i32(HUD_W),0,i32(WORLD_W),WINDOW_H}
	_ = sdl.SetRenderViewport(r,&world_view)
	world_clip:=sdl.Rect{0,0,i32(WORLD_W),WINDOW_H}
	_ = sdl.SetRenderClipRect(r,&world_clip)

	cols := (WORLD_W + TILE - 1) / TILE
	rows := (WINDOW_H - HUD_H + TILE - 1) / TILE
	for gy in 0..<rows {
		for gx in 0..<cols {
			world_x := int(camera_x / f32(TILE)) + gx
			world_y := int(camera_y / f32(TILE)) + gy
			if world_x < 0 || world_y < 0 || world_x >= MAP_W || world_y >= MAP_H {
				continue
			}
			px := f32(gx*TILE) - (camera_x - f32(int(camera_x/f32(TILE)))*f32(TILE))
			py := f32(gy*TILE) - (camera_y - f32(int(camera_y/f32(TILE)))*f32(TILE))
			tile_id := int(terrain_tiles[world_y*MAP_W+world_x]&0x7ff)
			if terrain_atlas != nil && tile_id >= 0 && tile_id < len(terrain_frames) && terrain_frames[tile_id].w > 0 {
				src := terrain_frames[tile_id]
				dst := sdl.FRect{px, py, TILE, TILE}
				_ = sdl.RenderTexture(r, terrain_atlas, &src, &dst)
			} else {
				set_color(r, 75, 94, 61)
				fill(r, px, py, TILE-1, TILE-1)
			}
		}
	}

	draw_map_details(r)
	for building in buildings {
		if building.health <= 0 && building.death.phase==2 || !cell_visible(building.x,building.y) && !friendly(building.team) { continue }
		px := building.x*f32(TILE)-camera_x
		py := building.y*f32(TILE)-camera_y
		if px < -TILE*2 || py < -TILE*2 || px > f32(WORLD_W) || py > WINDOW_H-HUD_H { continue }
		atlas := atlas_for_sprite(building.sprite_name,true)
        key := building.sprite_name
        if building.constructing {
			key, _ = strings.replace_all(key,"_2","_1",context.temp_allocator)
			progress:=min(255,building.build_progress*255/max(1,int(ORIGINAL_BUILD_TICKS[building.kind])))
			stage:=0;if progress>=85 {stage=1};if progress>=170 {stage=2}
			key=fmt.tprintf("%s%d",key[:len(key)-1],stage)
		}
		extent := f32(building.footprint*TILE+12)
		dst := sdl.FRect{px-6, py-6, extent, f32(building_height(building)*TILE+12)}
		key=graphics_team_key(key,building.team)
        if frame, ok := atlas.frames[key]; atlas.texture != nil && ok {
			if graphics_classic {dst=graphics_classic_destination(atlas.records[key],px+f32(building.footprint*TILE)/2,py+f32(building_height(building)*TILE)/2)}
			graphics_draw_team_sprite(r,atlas,key,building.team,dst)
		}
		draw_native_building_fire(r,building)
		if net_session_active && building.team<NET_MAX_PLAYERS && building.health>0 {color:=NET_PLAYER_COLORS[building.team];set_color(r,color[0],color[1],color[2]);fill(r,px+4,py+4,24,4)}
		if building.selected && building.health>0 {
			set_color(r,255,222,112)
			_ = sdl.RenderRect(r,&dst)
		}
	}
	for mine in mines {
		if mine.death.phase==2 || !cell_visible(mine.x,mine.y) { continue }
		if frame, ok := building_sprites.frames["other/mine.grp/mine_0"]; building_sprites.texture != nil && ok {
			px := mine.x*f32(TILE)-camera_x
			py := mine.y*f32(TILE)-camera_y
			dst := sdl.FRect{px-f32(TILE)*0.35, py-f32(TILE)*0.55, f32(TILE)*2.7, f32(TILE)*2.3}
			if graphics_classic {dst=graphics_classic_destination(building_sprites.records["other/mine.grp/mine_0"],px+1.5*TILE,py+1.5*TILE)}
			_ = sdl.RenderTexture(r, building_sprites.texture, &frame, &dst)
			if (mine.selected || mine_order_flashing(mine.entity_id)) && mine.death.phase<2 {
				set_color(r,255,222,112)
				_ = sdl.RenderRect(r,&dst)
			}
		}
	}
	for unit in units {
		if unit_is_contained(unit) || !native_unit_alive(unit) && unit.death_hidden {continue}
		if !native_unit_alive(unit) && unit.death_phase==3 || !friendly(unit.team) && (!unit_fog_visible(unit) || unit.invisible_seconds>0) { continue }
		display_x,display_y:=unit.x,unit.y
		if online_enabled {display_x,display_y=online_render_position(unit.entity_id,unit.x,unit.y)}
		px := display_x*f32(TILE) - camera_x
		py := display_y*f32(TILE) - camera_y
		if px < -TILE || py < -TILE || px > f32(WORLD_W) || py > WINDOW_H-HUD_H {
			continue
		}
		sprite_name:=unit_display_sprite(unit)
		atlas := atlas_for_sprite(sprite_name)
        direction := int(unit.direction)
        flip: sdl.FlipMode = .NONE
        if direction > 4 { direction = 8-direction; flip = .HORIZONTAL }
        base_frame := 0
        if unit.native_idle_script.active {base_frame=unit.native_idle_script.frame}
        if unit.motion.active {base_frame=unit.motion.frame}
        if unit.attack_script.active {base_frame=unit.attack_script.frame}
		if unit.native_ai_spell.script.active {base_frame=unit.native_ai_spell.script.frame}
		if unit.repair_script.active {base_frame=unit.repair_script.frame}
		if unit.harvest_script.active {base_frame=unit.harvest_script.frame}
		if unit.native_worker_arrival.script.active {base_frame=unit.native_worker_arrival.script.frame}
		if unit.entry.phase>0 {base_frame=unit.entry.script.frame}
		if unit.wall_construction.counter.active {base_frame=unit.wall_construction.counter.script.frame}
		if unit.order_transition.active {base_frame=unit.order_transition.script.frame}
		if !native_unit_alive(unit) {base_frame=unit.death_script.frame}
        frame_key := ""
        if len(sprite_name) > 0 { frame_key = fmt.tprintf("%s%d",sprite_name[:len(sprite_name)-1],base_frame+direction) }
        if _,found := atlas.frames[frame_key]; !found && len(sprite_name)>0 { frame_key = fmt.tprintf("%s%d",sprite_name[:len(sprite_name)-1],direction) }
		if !native_unit_alive(unit) && unit.death_phase==2 {
			atlas=building_sprites
			frame_key=fmt.tprintf("common/other/death.grp/death_%d",base_frame+direction)
		}
		frame_key=graphics_team_key(frame_key,unit.team)
		if frame, ok := atlas.frames[frame_key]; atlas.texture != nil && ok && frame.w > 0 {
			dst := sdl.FRect{px+2, py+3, 44, 42}
			if record,found:=atlas.records[frame_key];found && record.sourceSize.h>0 {
				// Preserve the trimmed frame's scale and position on its source
				// canvas; wider weapon/death frames must not be squeezed.
				baseline_key:=sprite_name
				if !native_unit_alive(unit) && unit.death_phase==2 {baseline_key="common/other/death.grp/death_0"}
				baseline:=atlas.records[baseline_key];scale:=f32(48)/f32(max(1,baseline.sourceSize.h))
				canvas_w,canvas_h:=f32(record.sourceSize.w)*scale,f32(record.sourceSize.h)*scale
				x_offset:=f32(record.spriteSourceSize.x)*scale
				if flip==.HORIZONTAL {x_offset=canvas_w-f32(record.spriteSourceSize.x+record.frame.w)*scale}
				dst=sdl.FRect{px+24-canvas_w/2+x_offset,py+48-canvas_h+f32(record.spriteSourceSize.y)*scale,frame.w*scale,frame.h*scale}
			}
			if graphics_classic {dst=graphics_classic_destination(atlas.records[frame_key],px+TILE/2,py+TILE/2,flip)}
			graphics_draw_team_sprite(r,atlas,frame_key,unit.team,dst,flip)
		} else {
			if friendly(unit.team) { set_color(r, 89, 153, 208) } else { set_color(r, 184, 76, 61) }
			fill(r, px+12, py+10, 24, 28)
		}
		if !native_unit_alive(unit) {continue}
		show_healthbar:=healthbar_mode==0 || healthbar_mode==2 && unit.health<unit.max_health
		if show_healthbar {
			health_y:=py+37
			if healthbar_above {health_y=py-5}
			set_color(r,31,36,39);fill(r,px+9,health_y,30,5)
			set_color(r,94,195,109);fill(r,px+10,health_y+1,26*unit.health/max(1,unit.max_health),3)
		}
		if net_session_active && unit.team<NET_MAX_PLAYERS {color:=NET_PLAYER_COLORS[unit.team];set_color(r,color[0],color[1],color[2]);fill(r,px+16,py+45,18,3)}
		if unit.selected {
			set_color(r, 255, 222, 112)
			_ = sdl.RenderRect(r, &sdl.FRect{px+7, py+6, 34, 42})
		}
	}
	draw_projectiles(r)
	// FUN_00514a90 submits its world-sprite batch before 00511c10 draws fog.
	draw_fog(r)
	if selection_dragging {
		set_color(r, 245, 225, 143)
		left := min(selection_start_x, selection_mouse_x)
		top := min(selection_start_y, selection_mouse_y)
		rect := sdl.FRect{left, top, abs(selection_mouse_x-selection_start_x), abs(selection_mouse_y-selection_start_y)}
		_ = sdl.RenderRect(r, &rect)
	}

	_ = sdl.SetRenderClipRect(r,nil)
	_ = sdl.SetRenderViewport(r,nil)
	draw_game_hud(r)
}

draw_minimap_marker :: proc(x,y: f32,kind: int,color_index: u8,owner: u8=255) {
	if kind<0 || kind>=len(NATIVE_MINIMAP_ENTITY_SIZES) {return}
	color:=NATIVE_MINIMAP_PALETTE[int(color_index)]
	if owner<NET_MAX_PLAYERS && (net_session_active || custom_game_active || online_enabled && online_loaded) {if index:=graphics_team_index(owner);index>=0 {color=NET_PLAYER_COLORS[index]}}
	size:=NATIVE_MINIMAP_ENTITY_SIZES[kind]
	left,top:=max(0,int(x)),max(0,int(y))
	width,height:=min(int(size[0]),MAP_W-left),min(int(size[1]),MAP_H-top)
	if width<=0 || height<=0 {return}
	pixel:=Minimap_Pixel{color[0],color[1],color[2],255}
	for py in top..<top+height {for px in left..<left+width {minimap_pixels[py*MAP_W+px]=pixel}}
}

draw_minimap :: proc(r: ^sdl.Renderer) {
	minimap_box:=hud_minimap_rect();base_x,base_y:=minimap_box.x,minimap_box.y
 pixel_scale:=minimap_box.w/f32(MAP_W)
	// Native FUN_00514a90 renders a 64x64 color buffer: palette-indexed
	// terrain is shown only for fog state 0; all other fog states stay black.
	for gy in 0..<MAP_H {
		for gx in 0..<MAP_W {
			cell:=gy*MAP_W+gx
			pixel:=Minimap_Pixel{0,0,0,255}
			if native_fog_team_state(cell,local_player_team)==0 {
				tile_id:=int(terrain_tiles[cell]&0x7ff)
				if tile_id<len(minimap_map_colors) {
					palette_id:=int(minimap_map_colors[tile_id])
					color:=NATIVE_MINIMAP_PALETTE[palette_id]
					pixel=Minimap_Pixel{color[0],color[1],color[2],255}
				}
			}
			minimap_pixels[cell]=pixel
		}
	}
	// FUN_00512030 queues size-scaled actor rectangles using the native
	// kind extents and owner's palette index; dynamic markers sit over fog.
	for u in units {
		if !native_unit_alive(u) || unit_is_contained(u) || (!friendly(u.team) && !unit_fog_visible(u)) {continue}
		point:=unit_ground_point(u)
		if net_session_active && u.team<NET_MAX_PLAYERS {draw_minimap_marker(f32(point.x),f32(point.y),u.kind,0,u.team)
		} else if int(u.team)<len(NATIVE_MINIMAP_OWNER_COLORS) {
			draw_minimap_marker(f32(point.x),f32(point.y),u.kind,NATIVE_MINIMAP_OWNER_COLORS[u.team],u.team)
		}
	}
	for building in buildings {
		if building.death.phase>=2 || (!friendly(building.team) && !cell_visible(building.x,building.y)) {continue}
		if int(building.team)>=len(NATIVE_MINIMAP_OWNER_COLORS) && !(net_session_active && building.team<NET_MAX_PLAYERS) {continue}
		color_index:=NATIVE_MINIMAP_OWNER_COLORS[min(int(building.team),len(NATIVE_MINIMAP_OWNER_COLORS)-1)]
		if building.team==local_player_team && building.entity_id==native_depot_ids[building.team] {
			color_index=NATIVE_MINIMAP_PRIMARY_DEPOT_COLOR
		}
		draw_minimap_marker(building.x,building.y,building.kind,color_index,building.team)
	}
	for mine in mines {
		if mine.death.phase>=2 || !explored[navigation_cell(mine.x,mine.y)] {continue}
		color_index:=NATIVE_MINIMAP_OWNER_COLORS[min(int(mine.team),len(NATIVE_MINIMAP_OWNER_COLORS)-1)]
		draw_minimap_marker(mine.x,mine.y,50,color_index)
	}
	draw_minimap_viewport()
	if minimap_texture!=nil {
		_=sdl.UpdateTexture(minimap_texture,nil,rawptr(&minimap_pixels[0]),i32(MAP_W*4))
		dst:=minimap_box
		_=sdl.RenderTexture(r,minimap_texture,nil,&dst)
	} else {
		for y in 0..<MAP_H {for x in 0..<MAP_W {
			p:=minimap_pixels[y*MAP_W+x]
			set_color(r,p.r,p.g,p.b)
			fill(r,base_x+f32(x)*pixel_scale,base_y+f32(y)*pixel_scale,pixel_scale,pixel_scale)
		}}
	}

}

destroy_game_textures :: proc() {
	graphics_destroy()
	delete(minimap_map_colors);minimap_map_colors=nil
	if minimap_texture!=nil {sdl.DestroyTexture(minimap_texture);minimap_texture=nil}
	delete(native_tree_table);native_tree_table=nil
	delete(native_rubble_table);native_rubble_table=nil
	delete(native_wall_table);native_wall_table=nil
	delete(native_road_table);native_road_table=nil
	if terrain_atlas != nil { sdl.DestroyTexture(terrain_atlas) }
	destroy_sprite_atlas(&human_sprites)
	destroy_sprite_atlas(&orc_sprites)
	destroy_sprite_atlas(&building_sprites)
	destroy_sprite_atlas(&hud_sprites)
	destroy_sprite_atlas(&common_sprites)
	destroy_sprite_atlas(&special_sprites)
	destroy_ui_assets()
}

free_sprite_records :: proc(records: ^map[string]Sprite_Record) {
	for key in records^ {delete(key)}
	delete(records^);records^=nil
}

destroy_sprite_atlas :: proc(atlas: ^Sprite_Atlas) {
	if atlas.texture!=nil {sdl.DestroyTexture(atlas.texture)}
	graphics_destroy_team_data(atlas)
	delete(atlas.frames)
	free_sprite_records(&atlas.records)
	atlas^={}
}

draw_menu :: proc(r: ^sdl.Renderer) {
	if menu_page==0 {draw_main_menu(r)}
	else if menu_page==1 {draw_faction_menu(r)}
	else if menu_page==2 {draw_campaign_menu(r)}
	else if menu_page==5 {draw_options_menu(r)}
	else if menu_page==6 {draw_lobby(r)}
	else {draw_custom_faction_menu(r)}
}

draw_briefing :: proc(r: ^sdl.Renderer) {
	set_color(r, 12, 18, 29)
	_ = sdl.RenderClear(r)
	if !draw_campaign_briefing_media(r) {draw_frontend_background(r,frontend_background)}
	// FUN_004d37b0 reads 0.25 (0068d35c), not 0.025: a centered
	// half-width panel. Title and content bounds are relative to that group.
	s:=campaign_ui_scale()
	set_campaign_briefing_font_size()
	text_object:=briefing_text if briefing_text!=nil else body_text
	frame_x,frame_y,frame_w:=CAMPAIGN_CANVAS_W*0.25,f32(240),CAMPAIGN_CANVAS_W*0.5
	draw_ui_frame(r,frontend_sprites,"frame_textscroll",frame_x*s,frame_y*s,frame_w*s,1680*s,100,s)
	title_w,title_h:=campaign_text_width(text_object,mission_title),campaign_text_height(text_object,mission_title)
	title_x:=frame_x*s+(frame_w*s-title_w)*0.5
	title_y:=(frame_y+75)*s+(f32(120)*s-title_h)*0.5
	draw_campaign_text(r,text_object,title_x,title_y,mission_title)
	// The two native layout rows shrink the opening blank space while
	// expanding the text group upward. This is a reveal from the bottom,
	// not text starting at the top and immediately scrolling out of view.
	content_x,content_y:=(frame_x+125)*s,(frame_y+225)*s
	content_w,content_h:=(frame_w-250)*s,CAMPAIGN_BRIEFING_REVEAL*s
	clip:=sdl.Rect{i32(content_x),i32(content_y),i32(content_w),i32(content_h)}
	_=sdl.SetRenderClipRect(r,&clip)
	reveal_space:=max(0,CAMPAIGN_BRIEFING_REVEAL-campaign_briefing_scroll_position)*s
	draw_native_briefing_text(r,text_object,content_x,content_y+reveal_space,content_w,s,mission_intro)
	_=sdl.SetRenderClipRect(r,nil)
	button:=campaign_briefing_continue_bounds()
	hovered:=ui_mouse_x>=button.x && ui_mouse_x<button.x+button.w && ui_mouse_y>=button.y && ui_mouse_y<button.y+button.h
	draw_ui_frame(r,widget_sprites,"large_hovered" if hovered else "large",button.x,button.y,button.w,button.h,15,s)
	label:=custom_ui_label("global_continue","Continue")
	label_w,label_h:=campaign_text_width(text_object,label),campaign_text_height(text_object,label)
	draw_campaign_text(r,text_object,button.x+(button.w-label_w)*0.5,button.y+(button.h-label_h)*0.5,label,false,hovered)
}

draw_native_briefing_text :: proc(r: ^sdl.Renderer,object: ^ttf.Text,x,y,max_width,scale: f32,value: string) {
	// 004d3d10 splits on LF. Each paragraph reserves wrapped_lines*120
	// pixels, but 004b3440 -> 004a0b80 draws its wrapped glyph rows at
	// the default font's 80px height, rather than the block's 120px stride.
	offset:=0
	paragraph_y:=y
	for offset<=len(value) {
		end:=offset
		for end<len(value) && value[end]!='\n' {end+=1}
		paragraph:=strings.trim_space(value[offset:end])
		lines:=campaign_wrapped_line_count(object,max_width,paragraph)
		_ = draw_campaign_wrapped_text(r,object,x,paragraph_y,max_width,80*scale,paragraph)
		paragraph_y+=f32(lines)*120*scale
		if end==len(value) {break}
		offset=end+1
	}
}

count_player_units :: proc() -> int {
	count := 0
	for unit in units { if friendly(unit.team) && native_unit_alive(unit) { count += 1 } }
	return count
}

count_buildings :: proc(prefix: string) -> int {
	count := 0
	for building in buildings {
		if len(building.sprite_name) >= 6+len(prefix) && building.sprite_name[6:6+len(prefix)] == prefix && friendly(building.team) && !building.constructing && building.health > 0 { count += 1 }
	}
	return count
}

has_selected_worker :: proc() -> bool {
	for index in native_selected_unit_order() {
		unit:=units[index]
		if friendly(unit.team) && native_unit_alive(unit) && is_worker(unit) { return true }
	}
	return false
}

is_building_tile :: proc(x, y: int) -> bool {
	for building in buildings {
		bx, by := int(building.x), int(building.y)
		if (building.health > 0 || building.death.phase<2) && x >= bx && x < bx+building.footprint && y >= by && y < by+building_height(building) { return true }
	}
	return false
}

is_tree_tile :: proc(x, y: int) -> bool {
	if x < 0 || y < 0 || x >= MAP_W || y >= MAP_H { return false }
	return current_scenario.era != "dung" && native_tree_harvestable(y*MAP_W+x)
}

is_walkable_tile :: proc(x, y: int) -> bool {
	if x < 0 || y < 0 || x >= MAP_W || y >= MAP_H { return false }
    flags := terrain_flags[y*MAP_W+x]
    if flags & (64|128) != 0 || wall_health[y*MAP_W+x] > 0 || is_building_tile(x,y) { return false }
    for mine in mines { if native_mine_occupies(mine) && x >= int(mine.x) && x < int(mine.x)+3 && y >= int(mine.y) && y < int(mine.y)+3 { return false } }
    return true
}

nearest_open_tile :: proc(x, y: int) -> [2]f32 {
	if is_walkable_tile(x, y) { return [2]f32{f32(x), f32(y)} }
	for radius in 1..<max(MAP_W,MAP_H) {
		for yy in max(0,y-radius)..=min(MAP_H-1,y+radius) {for xx in max(0,x-radius)..=min(MAP_W-1,x+radius) {
			if abs(xx-x)!=radius && abs(yy-y)!=radius {continue}
			if is_walkable_tile(xx,yy) {return {f32(xx),f32(yy)}}
		}}
	}
	return [2]f32{clamp(f32(x),0,f32(MAP_W-1)),clamp(f32(y),0,f32(MAP_H-1))}
}


place_building :: proc(x,y: f32) { place_structure(x,y) }
train_grunt :: proc() { queue_training(campaign_race) }
train_peasant :: proc() { queue_training(2+campaign_race) }

last_startup_error: string

Run :: proc(host_window: ^sdl.Window=nil) {
    Arena_Reset()
    defer hotkeys_shutdown()
    if exe_dir,err := os.get_executable_directory(context.allocator); err == nil { _ = os.change_directory(exe_dir) }
    graphical_startup:=!installation_headless()
    if graphical_startup {
        if !sdl.Init(sdl.INIT_VIDEO) {last_startup_error=fmt.aprintf("Warcraft I video startup failed: %s",sdl.GetError());fmt.println(last_startup_error);return}
        defer {if host_window==nil {sdl.Quit()} else {sdl.QuitSubSystem(sdl.INIT_VIDEO)}}
    }
    if !configure_data_directory() {last_startup_error="Warcraft I installation selection was cancelled or could not finish.";if !graphical_startup {os.exit(1)};return}
    if installation_has_arg("--check-install") {fmt.println("Compatible Remastered content:",installation_profile_id);fmt.println("Data:",DATA_DIR);fmt.println("This is a compatibility check, not proof of ownership.");return}
    for arg in os.args[1:] {if arg=="--server-worker" {server_worker_mode=true;run_server_worker();return}}
    net_host_requested:=false
    net_join_endpoint:=""
    for arg in os.args[1:] {
        if arg=="--net-host" {net_host_requested=true}
        if strings.has_prefix(arg,"--net-join=") {net_join_endpoint=arg[len("--net-join="):]}
    }
    defer net_shutdown()
    defer online_shutdown()
    for arg in os.args[1:] {if arg=="--native-navigation-check" {if !run_native_navigation_check() {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--multiplayer-visibility-parity-check" {if !run_multiplayer_visibility_parity_check() {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--custom-startup-parity-check" {if !run_custom_startup_parity_check() {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-movement-parity-check" {if !run_native_movement_parity_check() {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-interaction-parity-check" {
        fixture:="analysis/native_interaction_parity.json"
        for option in os.args[1:] {if strings.has_prefix(option,"--native-interaction-fixture=") {fixture=option[len("--native-interaction-fixture="):]}}
        if !run_native_interaction_parity_check(fixture_path=fixture) {os.exit(1)};return
    }}
    for arg in os.args[1:] {if arg=="--native-effect-pool-parity-check" {if !run_native_interaction_parity_check("effect_pool_") {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-training-capacity-check" {if !run_native_training_capacity_check() {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-food-lifecycle-check" {if !run_native_interaction_parity_check("food_","analysis/native_food_lifecycle.json") {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-shared-resources-check" {if !run_native_interaction_parity_check("resource_shared_","analysis/native_shared_resources_replay.json") {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-combined-battle-check" {if !run_native_interaction_parity_check("battle_multi_","analysis/native_combined_battles_replay.json") {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-concurrent-spell-check" {if !run_native_interaction_parity_check("spell_multi_","analysis/native_concurrent_spells_replay.json") {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-group-order-check" {if !run_native_interaction_parity_check("commands_multi_","analysis/native_group_orders_replay.json") {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-sound-check" {if !run_native_sound_id_check() {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-motion-check" {if !run_native_motion_check() {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-combat-check" {if !run_native_combat_check() {os.exit(1)};return}}
    for arg in os.args[1:] {if arg=="--native-projectile-check" {if !run_native_projectile_check() {os.exit(1)};return}}
    for arg in os.args[1:] { if arg == "--selfcheck" { if !run_selfcheck() { os.exit(1) }; return } }
	// FUN_004e9e00 sets DAT_00746834 only after its exact preferences read;
	// state 8 enters intro state 0 when set. Use this game's valid prefs file.
	startup_intro_after_logo=load_preferences()
	campaign_progress_load()
 hud_update_layout()
	init_native_cursor()
	defer destroy_native_cursor()
	audio_initialized := false
	if !mix.Init() {
		fmt.println("SDL_mixer init failed:", sdl.GetError())
	} else {
		audio_initialized = true
		audio_mixer = mix.CreateMixerDevice(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, nil)
		if audio_mixer == nil {
			fmt.println("Audio device unavailable:", sdl.GetError())
		} else {
			native_audio_identity=make(map[^mix.Audio]string,context.allocator)
			music_suffix:="_r" if !music_classic else "_opl"
			music_audio = load_audio(fmt.tprintf("sound/music/human1%s.ogg",music_suffix))
			if music_audio == nil { fmt.println("Could not load campaign music:", sdl.GetError()) }
			music_track = mix.CreateTrack(audio_mixer)
			if music_track != nil {
				if music_audio != nil {
					if !play_music_with_native_loop(music_track, music_audio, fmt.tprintf("human1%s.ogg", music_suffix)) { fmt.println("Music playback failed:", sdl.GetError()) }
				}
			} else { fmt.println("Could not create music track:", sdl.GetError()) }
			briefing_track = mix.CreateTrack(audio_mixer)
			if briefing_track == nil {fmt.println("Could not create campaign briefing audio track:",sdl.GetError())}
			sfx_button = load_audio("sound/sfx/button.wav",true)
			sfx_build = load_audio("sound/sfx/constrct.wav",true)
			sfx_explode = load_audio("sound/sfx/explode.wav",true)
			sfx_slime = load_audio("sound/sfx/slime.wav",true)
			for i in 0..<4 {sfx_axes[i]=load_audio(fmt.tprintf("sound/sfx/axe%d.wav",i+1),true)}
			for i in 0..<3 {sfx_building_explosions[i]=load_audio(fmt.tprintf("sound/sfx/bldexpl%d.wav",i+1),true)}
			// Axe samples are reserved for harvesting; combat uses the native ID map.
			sfx_sword1 = load_audio("sound/sfx/sword1.wav",true)
			sfx_sword2 = load_audio("sound/sfx/sword2.wav",true)
			sfx_sword3 = load_audio("sound/sfx/sword3.wav",true)
			sfx_bowfire = load_audio("sound/sfx/bowfire.wav",true)
			sfx_bowhit = load_audio("sound/sfx/bowhit.wav",true)
			sfx_club = load_audio("sound/sfx/club.wav",true)
			sfx_catapult = load_audio("sound/sfx/catapult.wav",true)
			sfx_fireball = load_audio("sound/sfx/fireball.wav",true)
			sfx_firehit = load_audio("sound/sfx/firehit.wav",true)
			for race in 0..<2 {
				for cue in 0..<4 {
					native_order_ack_audio[race][cue]=load_audio(NATIVE_ORDER_ACK_SOUND_PATHS[race][cue],true)
				}
				for cue in 0..<8 {
					native_result_voice_audio[race][cue]=load_audio(NATIVE_RESULT_VOICE_SOUND_PATHS[race][cue],true)
				}
				for event_id in 16..<24 {
					path:=native_scenario_event_sound_path(race,event_id)
					native_scenario_audio[race][event_id-16]=load_audio(path,true)
				}
			}
			for &track in sfx_tracks {track=mix.CreateTrack(audio_mixer)}
		}
	}

    defer destroy_audio(audio_initialized)
    if audio_mixer != nil { _ = mix.SetMixerGain(audio_mixer,master_volume) }
	// Keep the window hidden while renderer and original UI textures are loading.
	// Show it only after the first complete frame has been rendered.
	window := host_window
 if window==nil {window=sdl.CreateWindow("Warcraft I - Odin Rebuild", WINDOW_W, WINDOW_H, sdl.WindowFlags{.RESIZABLE, .HIDDEN})}
	if window == nil {
		last_startup_error=fmt.aprintf("Could not create Warcraft I window: %s",sdl.GetError());fmt.println(last_startup_error)
		return
	}
	game_window=window
	defer {if host_window==nil {sdl.DestroyWindow(window)}}
 _=sdl.SetWindowTitle(window,arena_player.Window_Title("Warcraft Arena - Warcraft I"))
	if use_window_aspect {_=sdl.SetWindowAspectRatio(window,16.0/9.0,16.0/9.0)}
	if arena_player.Local_Client==0 {move_window_to_display(display_screen_index)}
 if arena_player.Local_Client>0 {window_fullscreen=false;mouse_trapped=false}
	if window_fullscreen {_=sdl.SetWindowFullscreen(window,true)}
	if mouse_trapped {_=sdl.SetWindowMouseGrab(window,true)}
	apply_native_cursor_size()

	renderer := sdl.CreateRenderer(window, nil)
	if renderer == nil {
		last_startup_error=fmt.aprintf("Could not create Warcraft I renderer: %s",sdl.GetError());fmt.println(last_startup_error)
		return
	}
	defer sdl.DestroyRenderer(renderer)
    game_renderer = renderer
    _ = sdl.SetRenderLogicalPresentation(renderer,WINDOW_W,WINDOW_H,.LETTERBOX)
    transition.Present(renderer,WINDOW_W,WINDOW_H)
    _ = sdl.SetRenderVSync(renderer,1)
	pixel_ratio_canvas=sdl.CreateTexture(renderer,.RGBA8888,.TARGET,WINDOW_W,WINDOW_H)
	if pixel_ratio_canvas==nil {fmt.println("Could not create pixel-ratio render target:",sdl.GetError())}
	defer destroy_pixel_ratio_canvas()
	defer destroy_game_textures()
    load_ui_assets(renderer)
 if frontend_background==nil || frontend_sprites.texture==nil || menu_font==nil {last_startup_error="Warcraft I could not load its menu graphics or fonts. Check the selected installation.";return}
    init_campaign_texts()
	load_animation_script()
    for arg in os.args[1:] {if strings.has_prefix(arg,"--arena-map=") {
        path:=arg[len("--arena-map="):]
        if !open_mission(editor_map_race(path),1,path) {last_startup_error=campaign_error;return}
    }}
    if net_host_requested || net_join_endpoint!="" {
        net_lobby_enter()
        if net_host_requested {net_lobby_host()} else {net_buffer_set(net_join_address[:],net_join_endpoint);net_lobby_join()}
    }
    for arg in os.args[1:] { if arg == "--render-check" { run_render_check(renderer); return } }
	profile_replay_start:=arena_player.Replay_Path!="" && arena_player.Replay_Game=="warcraft1"
	if profile_replay_start {online_enter()}
	if !game_started && menu_page!=6 && !profile_replay_start {
		if !start_startup_splash_media() && startup_intro_after_logo {advance_startup_splash()}
	}
	offscreen:=begin_application_frame(renderer)
	if game_started {
		draw_world(renderer)
	} else if briefing_screen {
		draw_briefing(renderer)
	} else if startup_splash_screen {
		draw_startup_splash(renderer)
	} else {
		draw_menu(renderer)
	}
	present_application_frame(renderer,offscreen)
	_ = sdl.ShowWindow(window)

	running := true
	last_tick := sdl.GetTicks()
	for running {
  hud_update_layout()
		installation_options_poll()
		if app_quit_requested {break}
		 event: sdl.Event
		for sdl.PollEvent(&event) {
            _ = sdl.ConvertEventToRenderCoordinates(renderer,&event)
            if game_started && online_replay_event(event) {continue}
			if non_square_pixels {
				#partial switch event.type {
				case .MOUSE_BUTTON_DOWN: event.button.x=(event.button.x-f32(WINDOW_W)*0.5)/1.2+f32(WINDOW_W)*0.5
				case .MOUSE_BUTTON_UP: event.button.x=(event.button.x-f32(WINDOW_W)*0.5)/1.2+f32(WINDOW_W)*0.5
				case .MOUSE_MOTION: event.motion.x=(event.motion.x-f32(WINDOW_W)*0.5)/1.2+f32(WINDOW_W)*0.5
				}
			}
			if hotkeys_event(renderer,event) {continue}
			#partial switch event.type {
			case .QUIT:
				running = false
			case .MOUSE_BUTTON_DOWN:
                ui_mouse_x,ui_mouse_y=event.button.x,event.button.y
                if game_started && net_chat_open {continue}
                if !game_started {
                    if event.button.button == sdl.BUTTON_LEFT {
						play_sound(sfx_button)
						if !options_scroll_start(event.button.x,event.button.y) {campaign_click(event.button.x,event.button.y)}
					}
                    continue
                }
                if paused || mission_result != 0 {
					if event.button.button==sdl.BUTTON_LEFT {
						play_sound(sfx_button)
						if pause_menu_options_open && mission_result==0 {
							if !options_scroll_start(event.button.x,event.button.y) {campaign_click(event.button.x,event.button.y)}
							if menu_page!=5 {pause_menu_options_open=false}
						} else if mission_result==0 {pause_menu_click(event.button.x,event.button.y)}
					}
					continue
				}
                if event.button.x < f32(HUD_W) {
					if event.button.button==sdl.BUTTON_LEFT {
						if options_contains(hud_minimap_rect(),event.button.x,event.button.y) {minimap_dragging=true;set_camera_from_minimap(event.button.x,event.button.y)} else {handle_hud_click(event.button.x,event.button.y)}
					}
					continue
				}
				play_sound(sfx_button)
				mx := event.button.x-f32(HUD_W)
				my := event.button.y
				if my < WINDOW_H-HUD_H {
					world_x := (mx + camera_x) / f32(TILE)
					world_y := (my + camera_y) / f32(TILE)
					if event.button.button == sdl.BUTTON_LEFT {
						if build_mode != "" {
							if network_active {
								orders:=net_selected_build_order(world_x,world_y)
								sent:=net_submit_local_batch(orders[:])
								delete(orders)
								if sent {native_clear_build_mode();native_restore_selected_command_profile()}
							} else {place_building(world_x, world_y)}
						} else {
							keys := sdl.GetKeyboardState(nil)
							selection_additive = keys[int(sdl.Scancode.LSHIFT)] || keys[int(sdl.Scancode.RSHIFT)]
							selection_start_x, selection_start_y = mx, my
							selection_mouse_x, selection_mouse_y = mx, my
							selection_dragging = true
						}
					} else if event.button.button == sdl.BUTTON_RIGHT {
						_=mine_order_feedback(world_x,world_y)
                        if network_active {
                            issuing_spell:=spell_mode!=""
                            sent:=false
                            spell_accepted:=false
                            orders: [dynamic]Net_Packet
                            if issuing_spell {
                                orders,spell_accepted=net_selected_spell_orders(world_x,world_y)
                            } else {
                                orders=net_selected_orders(world_x,world_y)
                            }
                            sent=net_submit_local_batch(orders[:])
                            delete(orders)
                            if sent && spell_accepted {native_order_acknowledgment();spell_mode=""}
                            move_command,attack_command=false,false
                            worker_mode=""
                        } else {
                            issuing_spell:=spell_mode!=""
                            command_pending_before:=native_local_command_pending
                            issue_order(world_x,world_y)
				if !issuing_spell && !command_pending_before && native_local_command_pending {native_order_acknowledgment()}
                        }
                    }
                }
            case .MOUSE_BUTTON_UP:
				if event.button.button==sdl.BUTTON_LEFT {
					custom_slider_drag=-1;custom_scroll_drag=false;custom_scroll_arrow=0
					options_scroll_drag=false;options_scroll_arrow=0
					if options_slider_drag>=0 {options_slider_drag=-1;save_preferences()}
				}
                ui_mouse_x,ui_mouse_y=event.button.x,event.button.y
                minimap_dragging=false
                if event.button.button == sdl.BUTTON_LEFT && selection_dragging { finish_selection(event.button.x-f32(HUD_W),event.button.y) }
			case .MOUSE_MOTION:
                ui_mouse_x,ui_mouse_y=event.motion.x,event.motion.y
                if !game_started && menu_page==3 {custom_menu_drag(event.motion.x,event.motion.y)}
				if !game_started && menu_page==5 {options_menu_drag(event.motion.x);options_scroll_drag_to(event.motion.y)}
				if game_started && paused && pause_menu_options_open && menu_page==5 {options_menu_drag(event.motion.x);options_scroll_drag_to(event.motion.y)}
				if minimap_dragging {set_camera_from_minimap(event.motion.x,event.motion.y)}
				if selection_dragging {
					selection_mouse_x, selection_mouse_y = event.motion.x-f32(HUD_W), event.motion.y
				}
            case .MOUSE_WHEEL:
                if game_started && paused && !pause_menu_options_open && pause_menu_page==.Objectives {pause_objectives_scroll_by(event.wheel.y);continue}
                if !game_started && menu_page==3 && !custom_no_units_popup {
                    list:=custom_menu_layout().map_list
                    if custom_menu_contains(list,ui_mouse_x/CUSTOM_MENU_SCALE,ui_mouse_y/CUSTOM_MENU_SCALE) {custom_map_scroll=clamp(f32(int(custom_map_scroll-event.wheel.y*list.h*0.1)),0,custom_menu_scroll_limit())}
                }
				if !game_started && menu_page==5 && options_contains(options_view(),ui_mouse_x,ui_mouse_y) {
					options_menu_scroll(event.wheel.y)
				}
				if game_started && paused && pause_menu_options_open && menu_page==5 && options_contains(options_view(),ui_mouse_x,ui_mouse_y) {
					options_menu_scroll(event.wheel.y)
				}
            case .TEXT_INPUT:
                net_text_input(string(event.text.text))
            case .KEY_DOWN:
                if event.key.scancode==.F5 && event.key.repeat {continue}
                if menu_page==5 && (!game_started || paused && pause_menu_options_open) {_=options_menu_key(event.key.scancode);continue}
                if game_started && paused && mission_result==0 && !net_chat_open && pause_menu_key(event.key.scancode) {continue}
                if net_input_key(event.key.scancode) {continue}
				if !handle_game_key(event.key.scancode,event.key.mod) { running = false }
			}
			native_sync_worker_target_mode()
		}
		online_pump()
		if net_session_active && !online_enabled {net_pump();net_request_tick()}

		now := sdl.GetTicks()
		dt := min(f32(now-last_tick)/1000.0, 0.25)
		last_tick = now
		if status_seconds>0 {status_seconds=max(0,status_seconds-dt)}
		if game_started {update_native_approach_alert()}
		keys := sdl.GetKeyboardState(nil)
		scroll_speeds:=ORIGINAL_SCROLL_SPEED
		keyboard_pan_speed:=f32(scroll_speeds[clamp(keyboard_scroll_speed,0,6)])*60
		mouse_pan_speed:=f32(scroll_speeds[clamp(mouse_scroll_speed,0,6)])*60
		if game_started && !net_chat_open && !paused && (keys[int(sdl.Scancode.LEFT)] || keys[int(sdl.Scancode.KP_4)]) { camera_x -= keyboard_pan_speed*dt }
		if game_started && !net_chat_open && !paused && (keys[int(sdl.Scancode.RIGHT)] || keys[int(sdl.Scancode.KP_6)]) { camera_x += keyboard_pan_speed*dt }
		if game_started && !net_chat_open && !paused && (keys[int(sdl.Scancode.UP)] || keys[int(sdl.Scancode.KP_8)]) { camera_y -= keyboard_pan_speed*dt }
		if game_started && !net_chat_open && !paused && (keys[int(sdl.Scancode.DOWN)] || keys[int(sdl.Scancode.KP_2)]) { camera_y += keyboard_pan_speed*dt }
		if game_started && !net_chat_open && !paused && sdl.GetMouseFocus()==game_window && ui_mouse_x>=f32(HUD_W) && ui_mouse_x<f32(WINDOW_W) && ui_mouse_y>=0 && ui_mouse_y<f32(WINDOW_H) {
			mx:=ui_mouse_x-f32(HUD_W)
			if mx<8 {camera_x-=mouse_pan_speed*dt} else if mx>=f32(WORLD_W-8) {camera_x+=mouse_pan_speed*dt}
			if ui_mouse_y<8 {camera_y-=mouse_pan_speed*dt} else if ui_mouse_y>=f32(WINDOW_H-HUD_H-8) {camera_y+=mouse_pan_speed*dt}
		}
		camera_x = clamp(camera_x, 0, f32(max(0,MAP_W*TILE-WORLD_W)))
		camera_y = clamp(camera_y, 0, f32(max(0,MAP_H*TILE-(WINDOW_H-HUD_H))))

		if briefing_screen || startup_splash_screen {update_campaign_briefing_media(dt)}
		if startup_splash_screen && campaign_briefing_video_complete {
			advance_startup_splash()
		}
		if game_started && (!paused || network_active) && mission_result==0 && (!network_active || net_is_connected()) {
			simulation_accumulator+=dt
			if network_active {simulation_accumulator=min(simulation_accumulator,native_tick_seconds()*2)}
			for simulation_accumulator>=native_tick_seconds() && net_can_advance_tick() {
				interval:=native_tick_seconds();simulation_accumulator-=interval;game_tick_phase=1-game_tick_phase
				update_simulation(ANIMATION_TICK)
			}
		}

		update_game_cursor()
		offscreen:=begin_application_frame(renderer)
		if game_started {
			draw_world(renderer)
		} else if briefing_screen {
			draw_briefing(renderer)
		} else if startup_splash_screen {
			draw_startup_splash(renderer)
		} else {
			draw_menu(renderer)
		}
		draw_network_chat(renderer)
        draw_online_replay(renderer)
		hotkeys_draw(renderer)
		present_application_frame(renderer,offscreen)
        free_all(context.temp_allocator)
	}

    save_preferences()
}

destroy_audio :: proc(initialized: bool) {
    if audio_mixer != nil { _ = mix.StopAllTracks(audio_mixer,0) }
    for track in sfx_tracks {if track!=nil {mix.DestroyTrack(track)}}
    if music_track != nil { mix.DestroyTrack(music_track) }
    if briefing_track != nil { mix.DestroyTrack(briefing_track) }
    if sfx_button != nil { mix.DestroyAudio(sfx_button) }
    if sfx_build != nil { mix.DestroyAudio(sfx_build) }
	if sfx_explode != nil { mix.DestroyAudio(sfx_explode) }
	if sfx_slime != nil { mix.DestroyAudio(sfx_slime) }
	for sound in sfx_axes {if sound!=nil {mix.DestroyAudio(sound)}}
	for sound in sfx_building_explosions {if sound!=nil {mix.DestroyAudio(sound)}}
	for race in native_result_voice_audio {for sound in race {if sound!=nil {mix.DestroyAudio(sound)}}}
	for bank in native_scenario_audio {for sound in bank {if sound!=nil {mix.DestroyAudio(sound)}}}
	for bank in native_order_ack_audio {for sound in bank {if sound!=nil {mix.DestroyAudio(sound)}}}
    if sfx_bowfire != nil { mix.DestroyAudio(sfx_bowfire) }
    if sfx_bowhit != nil { mix.DestroyAudio(sfx_bowhit) }
    if sfx_club != nil { mix.DestroyAudio(sfx_club) }
    if sfx_catapult != nil { mix.DestroyAudio(sfx_catapult) }
	if sfx_fireball != nil { mix.DestroyAudio(sfx_fireball) }
	if sfx_firehit != nil { mix.DestroyAudio(sfx_firehit) }
    if sfx_sword1 != nil { mix.DestroyAudio(sfx_sword1) }
    if sfx_sword2 != nil { mix.DestroyAudio(sfx_sword2) }
    if sfx_sword3 != nil { mix.DestroyAudio(sfx_sword3) }
    if music_audio != nil { mix.DestroyAudio(music_audio) }
    if audio_mixer != nil { mix.DestroyMixer(audio_mixer) }
    if initialized { mix.Quit() }
}
