package warcraft2

import background "../../shared/process"
import transition "../../shared/transition"

import "core:fmt"
import "core:os"
import "core:strings"
import "core:encoding/json"
import "core:sync"
import "core:thread"
import arena_maps "../../shared/maps"
import arena_player "../../shared/player"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"
import mixer "vendor:sdl3/mixer"
import ttf "vendor:sdl3/ttf"

Frontend_Label :: struct {
	texture: ^sdl.Texture,
	w, h: f32,
}

Frontend_Sprite_Rect :: struct { x, y, w, h: int }
Frontend_Sprite_Record :: struct { frame: Frontend_Sprite_Rect }
Frontend_Sprite_Metadata :: struct { frames: map[string]Frontend_Sprite_Record }
Frontend_Sprite_Atlas :: struct {
	texture: ^sdl.Texture,
	frames: map[string]sdl.FRect,
}

Frontend_Scenario_Map :: struct {
	name: string,
	path: string,
	is_folder: bool,
	label: Frontend_Label,
}

FRONTEND_SCENARIO_MAPS_PER_PAGE :: 8

custom_setup_pending: bool
custom_setup_race, custom_setup_resources, custom_setup_units, custom_setup_opponents, custom_setup_location, custom_setup_tileset: int // 0 keeps map defaults

frontend_quicksave_button_at :: proc(x, y: f32, save_exists: bool) -> int {
	if save_exists && x >= 212 && x < 428 && y >= 176 && y < 210 {return 0}
	if x >= 273 && x < 367 && y >= 326 && y < 350 {return 1}
	return -1
}

FRONTEND_CAMPAIGN_CARD_X: [4]f32 = {188, 55, 472, 338}
FRONTEND_CAMPAIGN_MISSION_COUNTS: [4]int = {14, 14, 12, 12}
FRONTEND_MISSION_ROWS :: 10

frontend_campaign_prefix :: proc(kind: int) -> string {
	switch kind {
	case 0: return "human"
	case 1: return "orc"
	case 2: return "xhuman"
	case 3: return "xorc"
	}
	return "human"
}

frontend_campaign_act_art_path :: proc(kind, act: int) -> string {
	act_number := act+1
	switch kind {
	case 0: return fmt.tprintf("Backgrounds/umaact%d.png", act_number)
	case 1: return fmt.tprintf("Backgrounds/orcact%d.png", act_number)
	case 2: return fmt.tprintf("Backgrounds/2xhact%d.png", act_number)
	case 3: return fmt.tprintf("Backgrounds/2xoact%d.png", act_number)
	}
	return ""
}

frontend_campaign_briefing_art_path :: proc(kind, act: int) -> string {
	act_number := act+1
	switch kind {
	case 0, 2: return fmt.tprintf("Backgrounds/splash_briefing_human%02d.png", act_number)
	case 1, 3: return fmt.tprintf("Backgrounds/splash_briefing_orc%02d.png", act_number)
	}
	return ""
}

frontend_campaign_map_path :: proc(kind, mission: int) -> string {
	switch kind {
	case 0: return fmt.tprintf("Campaign/Human/HUMAN%02d.PUD", mission)
	case 1: return fmt.tprintf("Campaign/Orc/ORC%02d.PUD", mission)
	case 2: return fmt.tprintf("Campaign/XHuman/2XHUM%02d.PUD", mission)
	case 3: return fmt.tprintf("Campaign/XOrc/2XORC%02d.PUD", mission)
	}
	return ""
}

frontend_campaign_movie_name :: proc(kind, mission_index: int) -> string {
	act := mission_index/4+1
	if mission_index%4 != 0 || act <= 1 || kind >= 2 { return "" }
	if kind == 0 { return fmt.tprintf("human_act_%d", act) }
	return fmt.tprintf("orc_act_%d", act)
}

frontend_campaign_mission_rect :: proc(index: int) -> sdl.FRect {
	return sdl.FRect{83, 87+f32(index)*20, 220, 18}
}

frontend_campaign_mission_at :: proc(x, y: f32, mission_count, offset: int) -> int {
	for index in 0..<min(FRONTEND_MISSION_ROWS,mission_count-offset) {
		button := frontend_campaign_mission_rect(index)
		if x >= button.x && y >= button.y && x < button.x+button.w && y < button.y+button.h { return index+offset }
	}
	return -1
}

frontend_mission_nav_at :: proc(x,y: f32) -> int {
	if y>=324 && y<344 {
		if x>=137 && x<270 {return 14}
		if x>=370 && x<503 {return 15}
	}
	if x>=305 && x<317 && y>=87 && y<107 {return 16}
	if x>=305 && x<317 && y>=267 && y<287 {return 17}
	return -1
}

frontend_scenario_map_rect :: proc(index: int) -> sdl.FRect {
	return sdl.FRect{96, 118+f32(index)*22, 250, 20}
}

frontend_scenario_map_at :: proc(x, y: f32, map_count, page_index: int) -> int {
	start := page_index*FRONTEND_SCENARIO_MAPS_PER_PAGE
	visible_count := min(FRONTEND_SCENARIO_MAPS_PER_PAGE, map_count-start)
	for index in 0..<visible_count {
		button := frontend_scenario_map_rect(index)
		if x >= button.x && y >= button.y && x < button.x+button.w && y < button.y+button.h { return index }
	}
	return -1
}

frontend_scenario_nav_rect :: proc(index: int) -> sdl.FRect {
	if index<3 {return sdl.FRect{96+f32(index)*47,96,44,18}}
	if index==3 {return sdl.FRect{401,322,155,20}}
	return sdl.FRect{90,322,155,20}
}

frontend_scenario_dropdown_rect :: proc(control: int) -> sdl.FRect {
	switch control {
	case 1: return {232,62,126,20}
	case 2: return {388,116,152,20}
	case 6: return {388,150,152,20}
	case 5: return {388,184,152,20}
	case 3: return {388,218,152,20}
	case 4: return {388,252,152,20}
	case 7: return {388,286,152,20}
	}
	return {}
}

frontend_scenario_dropdown_count :: proc(control: int) -> int {
	switch control {
	case 1,3,5: return 5
	case 2: return 3
	case 6: return 8
	case 4,7: return 2
	}
	return 0
}

frontend_scenario_dropdown_menu :: proc(control: int) -> sdl.FRect {
	box:=frontend_scenario_dropdown_rect(control)
	count:=frontend_scenario_dropdown_count(control)
	return {box.x,min(box.y+box.h,318-f32(count)*20),box.w,f32(count)*20}
}

frontend_scenario_nav_at :: proc(x, y: f32) -> int {
	for index in 0..<5 {
		button := frontend_scenario_nav_rect(index)
		if x >= button.x && y >= button.y && x < button.x+button.w && y < button.y+button.h { return index }
	}
	return -1
}

frontend_collect_scenario_maps :: proc(directory: string, maps: ^[dynamic]Frontend_Scenario_Map) {
	entries, read_error := os.read_all_directory_by_path(directory, context.temp_allocator)
	if read_error != nil { return }
	defer os.file_info_slice_delete(entries, context.temp_allocator)
	for entry in entries {
		if entry.type == .Directory && entry.name!=".incoming" {
			frontend_collect_scenario_maps(entry.fullpath, maps)
		} else if entry.type == .Regular && (strings.equal_fold(os.ext(entry.name), ".pud") || strings.equal_fold(os.ext(entry.name), ".wcamap")) {
			map_path, path_error := strings.clone(entry.fullpath, context.allocator)
			if path_error != nil { continue }
			map_name, name_error := strings.clone(strings.trim_suffix(entry.name, os.ext(entry.name)), context.allocator)
			if name_error != nil {
				delete(map_path, context.allocator)
				continue
			}
			append(maps, Frontend_Scenario_Map{name=map_name, path=map_path})
		}
	}
}

// Read one directory at a time so maps with identical names remain distinguishable.
frontend_scenario_read_directory :: proc(renderer: ^sdl.Renderer, font: ^ttf.Font, directory: string, maps: ^[dynamic]Frontend_Scenario_Map, size_filter: int = 0, user_root: string = "") {
    for &item in maps^ { frontend_label_destroy(&item.label); delete(item.name); delete(item.path) }
    clear(maps)
    entries, err := os.read_all_directory_by_path(directory, context.temp_allocator)
    if err != nil { return }
    defer os.file_info_slice_delete(entries, context.temp_allocator)
    for entry in entries {
        folder := entry.type == .Directory
        if !folder && (entry.type != .Regular || (!strings.equal_fold(os.ext(entry.name), ".pud") && !strings.equal_fold(os.ext(entry.name), ".wcamap"))) { continue }
        if !folder && size_filter > 0 {
            world, ok := load_pud(entry.fullpath)
            if !ok { continue }
            matches := world.width == size_filter && world.height == size_filter
            destroy_pud(&world)
            if !matches { continue }
        }
        name := strings.clone(entry.name)
        path := strings.clone(entry.fullpath)
        append(maps, Frontend_Scenario_Map{name=name, path=path, is_folder=folder})
    }
    if user_root != "" { append(maps, Frontend_Scenario_Map{name=strings.clone("My Maps"),path=strings.clone(user_root),is_folder=true}) }
    frontend_sort_scenario_maps(maps^[:])
    for &item in maps^ {
        label := fmt.tprintf("[+] %s", item.name) if item.is_folder else item.name
        item.label = frontend_label_create(renderer, font, label)
    }
}

frontend_sort_scenario_maps :: proc(maps: []Frontend_Scenario_Map) {
	for index in 1..<len(maps) {
		current := maps[index]
		position := index
		for position > 0 && ((!maps[position-1].is_folder && current.is_folder) || (maps[position-1].is_folder == current.is_folder && strings.compare(maps[position-1].name, current.name) > 0)) {
			maps[position] = maps[position-1]
			position -= 1
		}
		maps[position] = current
	}
}

frontend_standard_button_count :: proc(page: int) -> int {
	switch page {
	case 0: return 6
	case 2, 3: return 2
	case 8: return 5
	}
	return 1
}

frontend_briefing_button_at :: proc(x,y: f32) -> int {
	if x>=477 && x<593 && y>=304 && y<324 {return 0}
	return -1
}

frontend_locale_text :: proc(locale: map[string]string, key, fallback: string) -> string {
	if value, found := locale[key]; found && value != "" { return value }
	return fallback
}

frontend_label_create :: proc(renderer: ^sdl.Renderer, font: ^ttf.Font, value: string, color := sdl.Color{240, 220, 170, 255}) -> Frontend_Label {
	text, _ := strings.clone_to_cstring(value, context.temp_allocator)
	surface := ttf.RenderText_Blended(font, text, len(value), color)
	if surface == nil { return {} }
	result := Frontend_Label{texture=sdl.CreateTextureFromSurface(renderer, surface), w=f32(surface.w), h=f32(surface.h)}
	sdl.DestroySurface(surface)
	return result
}

frontend_label_create_wrapped :: proc(renderer: ^sdl.Renderer, font: ^ttf.Font, value: string, wrap_width: i32, color := sdl.Color{240, 220, 170, 255}) -> Frontend_Label {
	text, _ := strings.clone_to_cstring(value, context.temp_allocator)
	surface := ttf.RenderText_Blended_Wrapped(font, text, len(value), color, wrap_width)
	if surface == nil { return {} }
	result := Frontend_Label{texture=sdl.CreateTextureFromSurface(renderer, surface), w=f32(surface.w), h=f32(surface.h)}
	sdl.DestroySurface(surface)
	return result
}

frontend_label_destroy :: proc(label: ^Frontend_Label) {
	if label.texture != nil { sdl.DestroyTexture(label.texture); label.texture = nil }
}

frontend_load_sprite_atlas :: proc(renderer: ^sdl.Renderer, data_dir, atlas_name: string) -> Frontend_Sprite_Atlas {
	atlas: Frontend_Sprite_Atlas
	image_path, _ := strings.clone_to_cstring(fmt.tprintf("%s/skins/%s.png", data_dir, atlas_name), context.temp_allocator)
	metadata_path := fmt.tprintf("%s/skins/%s.json", data_dir, atlas_name)
	atlas.texture = img.LoadTexture(renderer, image_path)
	if atlas.texture == nil { fmt.eprintln("Could not load Remastered UI atlas:", metadata_path); return atlas }
	_ = sdl.SetTextureScaleMode(atlas.texture, .LINEAR)
	bytes, read_error := os.read_entire_file(metadata_path, context.allocator)
	if read_error != nil {
		fmt.eprintln("Could not read Remastered UI metadata:", metadata_path)
		sdl.DestroyTexture(atlas.texture)
		return {}
	}
	defer delete(bytes)
	metadata: Frontend_Sprite_Metadata
	if json_error := json.unmarshal(bytes, &metadata); json_error != nil {
		fmt.eprintln("Could not parse Remastered UI metadata:", metadata_path)
		sdl.DestroyTexture(atlas.texture)
		return {}
	}
	atlas.frames = make(map[string]sdl.FRect, context.allocator)
	for key, record in metadata.frames {
		atlas.frames[key] = sdl.FRect{f32(record.frame.x), f32(record.frame.y), f32(record.frame.w), f32(record.frame.h)}
	}
	delete(metadata.frames)
	return atlas
}

frontend_destroy_sprite_atlas :: proc(atlas: ^Frontend_Sprite_Atlas) {
	if atlas.texture != nil { sdl.DestroyTexture(atlas.texture); atlas.texture = nil }
	if atlas.frames != nil { for key in atlas.frames {delete(key)}; delete(atlas.frames); atlas.frames = nil }
}

frontend_draw_sprite :: proc(renderer: ^sdl.Renderer, atlas: Frontend_Sprite_Atlas, key: string, x, y, w, h: f32) {
	if atlas.texture == nil { return }
	if source, ok := atlas.frames[key]; ok {
		destination := sdl.FRect{x, y, w, h}
		_ = sdl.RenderTexture(renderer, atlas.texture, &source, &destination)
	}
}

frontend_draw_label :: proc(renderer: ^sdl.Renderer, label: Frontend_Label, x, y: f32) {
	if label.texture == nil { return }
	destination := sdl.FRect{x, y, label.w, label.h}
	_ = sdl.RenderTexture(renderer, label.texture, nil, &destination)
}

frontend_button_rect :: proc(index, count: int) -> sdl.FRect {
	if count == 6 { return sdl.FRect{254,168+f32(index)*20,132,18.5} }
	start_y := f32(180)
	if count == 5 { start_y = 140 }
	if count == 4 { start_y = 162 }
	if count == 3 { start_y = 198 }
	if count == 2 { start_y = 266 }
	if count == 1 { start_y = 300 }
	return sdl.FRect{158, start_y+f32(index)*39, 324, 34}
}

frontend_button_rect_horizontal :: proc(index, count: int) -> sdl.FRect {
	width := f32(210)
	gap := f32(16)
	start_x := (640-(f32(count)*width+f32(count-1)*gap))/2
	return sdl.FRect{start_x+f32(index)*(width+gap), 310, width, 30}
}

frontend_draw_button_at :: proc(renderer: ^sdl.Renderer, widgets: Frontend_Sprite_Atlas, label: Frontend_Label, button: sdl.FRect, hovered: bool) {
	button_rect := button
	if widgets.texture != nil {
		frontend_draw_sprite(renderer, widgets, "large_hovered" if hovered else "large", button_rect.x, button_rect.y, button_rect.w, button_rect.h)
	} else {
		if hovered { _ = sdl.SetRenderDrawColor(renderer, 49, 29, 12, 235) }
		else { _ = sdl.SetRenderDrawColor(renderer, 25, 18, 12, 215) }
		_ = sdl.RenderFillRect(renderer, &button_rect)
		if hovered { _ = sdl.SetRenderDrawColor(renderer, 236, 183, 82, 255) }
		else { _ = sdl.SetRenderDrawColor(renderer, 142, 100, 45, 255) }
		_ = sdl.RenderRect(renderer, &button_rect)
	}
	frontend_draw_label(renderer, label, button_rect.x+(button_rect.w-label.w)/2, button_rect.y+(button_rect.h-label.h)/2)
}

frontend_draw_button :: proc(renderer: ^sdl.Renderer, widgets: Frontend_Sprite_Atlas, label: Frontend_Label, index, count: int, hovered: bool, horizontal := false) {
	button := frontend_button_rect(index, count)
	if horizontal { button = frontend_button_rect_horizontal(index, count) }
	frontend_draw_button_at(renderer, widgets, label, button, hovered)
}

frontend_button_at :: proc(x, y: f32, count: int, horizontal := false) -> int {
	for index in 0..<count {
		button := frontend_button_rect(index, count)
		if horizontal { button = frontend_button_rect_horizontal(index, count) }
		if x >= button.x && y >= button.y && x < button.x+button.w && y < button.y+button.h { return index }
	}
	return -1
}

frontend_campaign_card_at :: proc(x, y: f32) -> int {
	for kind in 0..<4 {
		left := FRONTEND_CAMPAIGN_CARD_X[kind]
		if x >= left && x < left+113 && y >= 104 && y < 302 { return kind }
	}
	if x >= 253 && x < 387 && y >= 323 && y < 343 { return 4 }
	return -1
}

frontend_draw_texture :: proc(renderer: ^sdl.Renderer, texture: ^sdl.Texture) {
	if texture == nil { return }
	destination := sdl.FRect{0, 0, 640, 360}
	_ = sdl.RenderTexture(renderer, texture, nil, &destination)
}

frontend_read_video_frame :: proc(source: ^os.File, pixels: []u8) -> bool {
	read_count := 0
	for read_count < len(pixels) {
		count, err := os.read(source, pixels[read_count:])
		if count > 0 { read_count += count }
		if err != nil || count == 0 { return false }
	}
	return true
}

// Decode one bundled VP9/Opus movie through the FFmpeg runtime staged beside
// the executable. SDL plays the matching WAV track while frames stream in.

frontend_play_movie :: proc(renderer: ^sdl.Renderer, window: ^sdl.Window, data_dir, movie_name: string, duration_limit: int = 0, screenshot_path: string = "") -> (played, continue_menu, movie_finished: bool) {
	executable_dir, path_err := os.get_executable_directory(context.temp_allocator)
	if path_err != nil { fmt.eprintln("Could not locate the War2Arena runtime:", path_err); return false, true, false }
	ffmpeg_path := fmt.tprintf("%s/ffmpeg.exe", executable_dir)
	if !os.exists(ffmpeg_path) { fmt.eprintln("FFmpeg runtime is missing. Rebuild with setup.ps1 to enable movie playback."); return false, true, false }
	video_path := fmt.tprintf("%s/Movies/%s.webm", data_dir, movie_name)
	audio_path := fmt.tprintf("%s/Movies/%s.wav", data_dir, movie_name)
	if !os.exists(video_path) { fmt.eprintln("Movie not found:", video_path); return false, true, false }
	audio_path_c, _ := strings.clone_to_cstring(audio_path, context.temp_allocator)

	video_texture := sdl.CreateTexture(renderer, .RGBA32, .STREAMING, 960, 540)
	if video_texture == nil { fmt.eprintln("Could not create the intro video texture:", sdl.GetError()); return false, true, false }
	defer sdl.DestroyTexture(video_texture)
	_ = sdl.SetTextureScaleMode(video_texture, .LINEAR)
	hint_font_path, _ := strings.clone_to_cstring(fmt.tprintf("%s/Font/BLQ55.ttf", data_dir), context.temp_allocator)
	hint_font := ttf.OpenFont(hint_font_path, 14)
	skip_hint: Frontend_Label
	if hint_font != nil {
		defer ttf.CloseFont(hint_font)
		skip_hint = frontend_label_create(renderer, hint_font, "Click or Esc to skip")
	}
	defer frontend_label_destroy(&skip_hint)
	frame_pixels := make([]u8, 960*540*4, context.allocator)
	defer delete(frame_pixels)

	reader, writer, pipe_err := os.pipe()
	if pipe_err != nil { fmt.eprintln("Could not create the intro decoder pipe:", pipe_err); return false, true, false }
	command := make([dynamic]string, 0, 20, context.temp_allocator)
	append(&command, ffmpeg_path, "-hide_banner", "-loglevel", "error", "-nostdin", "-i", video_path)
	if duration_limit > 0 { append(&command, "-t", fmt.tprintf("%d", duration_limit)) }
	append(&command, "-vf", "fps=30,scale=960:540:force_original_aspect_ratio=decrease,pad=960:540:(ow-iw)/2:(oh-ih)/2", "-an", "-pix_fmt", "rgba", "-f", "rawvideo", "pipe:1")
	process, process_err := background.Start(os.Process_Desc{command=command[:], stdout=writer})
	_ = os.close(writer)
	if process_err != nil {
		_ = os.close(reader)
		fmt.eprintln("Could not start the intro decoder:", process_err)
		return false, true, false
	}
	process_finished, process_closed := false, false
	stream:=Frontend_Movie_Stream{source=reader,pixels=frame_pixels}
	reader_thread:=frontend_movie_start_reader(&stream)
	if reader_thread==nil {
		_=os.process_kill(process);_,_=os.process_wait(process);_=os.close(reader)
		fmt.eprintln("Could not start the intro video reader")
		return false,true,false
	}
	defer {
		sync.lock(&stream.mutex);stream.stopping=true;sync.unlock(&stream.mutex)
		// Killing the decoder releases any blocked pipe read before joining.
		if !process_finished && !process_closed {_=os.process_kill(process)}
		thread.join(reader_thread);thread.destroy(reader_thread)
		if !process_closed {
			_, _ = os.process_wait(process)
		}
		_ = os.close(reader)
	}
	mixer_initialized := mixer.Init()
	if !mixer_initialized { fmt.eprintln("SDL audio mixer could not initialize:", sdl.GetError()) }
	audio_mixer: ^mixer.Mixer
	audio: ^mixer.Audio
	if mixer_initialized {
		audio_mixer = mixer.CreateMixerDevice(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, nil)
		if audio_mixer != nil { audio = mixer.LoadAudio(audio_mixer, audio_path_c, false) }
	}
	if audio_mixer == nil || audio == nil { fmt.eprintln("Intro audio is unavailable:", sdl.GetError()) }
	audio_started := false

	played, continue_menu, movie_finished = true, true, false
	skip_movie := false
	frame_index := 0
	playback_started: u64
	decoder_started:=sdl.GetTicks()
	for {
		event: sdl.Event
		for sdl.PollEvent(&event) {
			#partial switch event.type {
			case .QUIT, .WINDOW_CLOSE_REQUESTED:
				continue_menu = false
				process_finished = false
				break
			case .KEY_DOWN:
				if event.key.scancode == .ESCAPE { skip_movie = true; break }
			case .MOUSE_BUTTON_DOWN:
				if event.button.button==sdl.BUTTON_LEFT {skip_movie=true;break}
			}
		}
		if !continue_menu { break }
		if skip_movie { break }
		// Pace decoded frames from the first presentation, not process launch.
		// Input stays live both during decoder startup and between frames.
		if frame_index>0 && sdl.GetTicks()-playback_started<u64(frame_index)*1000/30 {sdl.Delay(1);continue}
		sync.lock(&stream.mutex)
		ready,done:=stream.ready,stream.done
		uploaded:=false
		if ready {uploaded=sdl.UpdateTexture(video_texture,nil,&frame_pixels[0],960*4);stream.ready=false}
		sync.unlock(&stream.mutex)
		if !ready && done {
			process_finished = true
			movie_finished = true
			break
		}
		if !ready {
			if frame_index==0 && sdl.GetTicks()-decoder_started>30000 {fmt.eprintln("Intro decoder did not produce a first frame.");break}
			sdl.Delay(1);continue
		}
		if !uploaded {
			fmt.eprintln("Could not upload an intro frame:", sdl.GetError())
			break
		}
		_ = sdl.SetRenderDrawColor(renderer, 0, 0, 0, 255)
		_ = sdl.RenderClear(renderer)
		video_rect := sdl.FRect{0, 0, 640, 360}
		_ = sdl.RenderTexture(renderer, video_texture, nil, &video_rect)
		frontend_draw_label(renderer, skip_hint, 16, 337)
		if screenshot_path != "" && frame_index == 90 {
			surface := sdl.RenderReadPixels(renderer, nil)
			if surface != nil {
				path, _ := strings.clone_to_cstring(screenshot_path, context.temp_allocator)
				if !img.SavePNG(surface, path) { fmt.eprintln("Could not save intro screenshot:", sdl.GetError()) }
				sdl.DestroySurface(surface)
			}
		}
		_ = sdl.RenderPresent(renderer)
		if frame_index==0 {
			_ = sdl.ShowWindow(window)
			playback_started=sdl.GetTicks()
			// The player must see the first frame before hearing the soundtrack.
			audio_started=audio_mixer!=nil && audio!=nil && mixer.PlayAudio(audio_mixer,audio)
			if !audio_started && audio_mixer!=nil && audio!=nil {fmt.eprintln("Could not start intro audio:",sdl.GetError())}
		}
		frame_index += 1
	}
	if audio_started { _ = mixer.StopAllTracks(audio_mixer, 0) }
	if audio != nil { mixer.DestroyAudio(audio) }
	if audio_mixer != nil { mixer.DestroyMixer(audio_mixer) }
	if mixer_initialized { mixer.Quit() }
	if !process_finished { _ = os.process_kill(process) }
	_, wait_err := os.process_wait(process)
	process_closed = true
	if wait_err != nil { fmt.eprintln("Could not stop the intro decoder cleanly:", wait_err) }
	if frame_index == 0 { played = false }
	return played, continue_menu, movie_finished
}

Frontend_Campaign_Info :: struct {
	name: string,
	act: string,
	mission: string,
	summary: string,
	map_path: string,
	act_art: string,
	briefing_art: string,
}

frontend_campaign_info :: proc(kind: int) -> Frontend_Campaign_Info {
	switch kind {
	case 0:
		return {"Human Campaign", "The Shores of Lordaeron", "Hillsbrad", "Orcish marauders have been sighted near the Hillsbrad foothills. Build an outpost to support the Alliance.", "Campaign/Human/HUMAN01.PUD", "Backgrounds/umaact1.png", "Backgrounds/splash_briefing_human01.png"}
	case 1:
		return {"Orc Campaign", "Seas of Blood", "Zul'dare", "Establish an outpost on Lordaeron's southern shores and prepare the Horde for its assault.", "Campaign/Orc/ORC01.PUD", "Backgrounds/orcact1.png", "Backgrounds/splash_briefing_orc01.png"}
	case 2:
		return {"Beyond the Dark Portal: Human", "A Time for Heroes", "Alleria's Journey", "A new Orcish invasion is imminent. Gather Alleria, Turalyon, and Danath at New Stormwind.", "Campaign/XHuman/2XHUM01.PUD", "Backgrounds/2xhact1.png", "Backgrounds/2xhact1.png"}
	case 3:
		return {"Beyond the Dark Portal: Orc", "Draenor, The Red World", "Slayer of the Shadowmoon", "Lead the Shadowmoon armies as Ner'zhul prepares to reopen the rift into Azeroth.", "Campaign/XOrc/2XORC01.PUD", "Backgrounds/2xoact1.png", "Backgrounds/2xoact1.png"}
	}
	return {}
}

frontend_load_texture :: proc(renderer: ^sdl.Renderer, data_dir, relative_path: string) -> ^sdl.Texture {
	path, _ := strings.clone_to_cstring(fmt.tprintf("%s/%s", data_dir, relative_path), context.temp_allocator)
	texture := img.LoadTexture(renderer, path)
	if texture != nil { _ = sdl.SetTextureScaleMode(texture, .LINEAR) }
	return texture
}

// The frontend uses the installed Remastered logo, widgets, and campaign atlas
// before opening the selected campaign's Act I card and mission briefing.
run_frontend :: proc(data_dir: string, screenshot_path: string = "", autoplay_intro := false, movie_test_seconds: int = 0, campaign_check := false, mission_check := false, briefing_check := false, scenario_check := false, load_check := false, options_check := false) -> (map_path: string, launch: bool) {
	profile_replay := arena_player.Replay_Path != "" && arena_player.Replay_Game == "warcraft2"
	if !sdl.Init({.VIDEO, .AUDIO}) { fmt.eprintln(sdl.GetError()); return "", false }
	defer {if arena_host_window==nil {sdl.Quit()} else {sdl.QuitSubSystem({.VIDEO,.AUDIO})}}
	if !ttf.Init() { fmt.eprintln(sdl.GetError()); return "", false }
 defer ttf.Quit()

	window := arena_host_window
 if window==nil {window=sdl.CreateWindow("Warcraft II Remastered",1280,720,{.HIDDEN,.RESIZABLE})}
	if window == nil { fmt.eprintln(sdl.GetError()); return "", false }
	defer {if arena_host_window==nil {sdl.DestroyWindow(window)}}
 _=sdl.SetWindowTitle(window,arena_player.Window_Title("Warcraft Arena - Warcraft II"))
 init_game_cursors(window,data_dir);defer destroy_game_cursors()
	renderer := sdl.CreateRenderer(window, nil)
	if renderer == nil { fmt.eprintln(sdl.GetError()); return "", false }
	defer sdl.DestroyRenderer(renderer)
	_ = sdl.SetRenderLogicalPresentation(renderer, 640, 360, .LETTERBOX)
	transition.Present(renderer,640,360)
	_ = sdl.SetRenderVSync(renderer, 1)
	_ = sdl.SetRenderDrawBlendMode(renderer, sdl.BLENDMODE_BLEND)

	background_path, _ := strings.clone_to_cstring(fmt.tprintf("%s/Backgrounds/main_background_characters.png", data_dir), context.temp_allocator)
	background := img.LoadTexture(renderer, background_path)
	if background == nil { fmt.eprintln("Could not load the Warcraft II Remastered title background:", sdl.GetError()); return "", false }
	defer sdl.DestroyTexture(background)
	_ = sdl.SetTextureScaleMode(background, .LINEAR)
	plain_background:=frontend_load_texture(renderer,data_dir,"Backgrounds/main_background.png")
	defer {if plain_background!=nil {sdl.DestroyTexture(plain_background)}}
	graphics := frontend_load_sprite_atlas(renderer, data_dir, "Modern_Graphics")
	if graphics.texture == nil { return "", false }
	defer frontend_destroy_sprite_atlas(&graphics)
	campaign_maps := frontend_load_sprite_atlas(renderer,data_dir,"Maps")
	defer frontend_destroy_sprite_atlas(&campaign_maps)
	widgets := frontend_load_sprite_atlas(renderer, data_dir, "Modern_Widgets_Human")
	if widgets.texture == nil { return "", false }
	defer frontend_destroy_sprite_atlas(&widgets)
	menu_widgets:=frontend_load_sprite_atlas(renderer,data_dir,"Modern_Widgets_Orc")
	defer frontend_destroy_sprite_atlas(&menu_widgets)

	font_path, _ := strings.clone_to_cstring(fmt.tprintf("%s/Font/BLQ55.ttf", data_dir), context.temp_allocator)
	font := ttf.OpenFont(font_path, 17)
	if font == nil { fmt.eprintln("Could not load the Warcraft II UI font:", sdl.GetError()); return "", false }
	defer ttf.CloseFont(font)
	heading_font := ttf.OpenFont(font_path, 25)
	if heading_font == nil { fmt.eprintln("Could not load the Warcraft II heading font:", sdl.GetError()); return "", false }
	defer ttf.CloseFont(heading_font)
	body_font := ttf.OpenFont(font_path, 13)
	if body_font == nil { fmt.eprintln("Could not load the Warcraft II briefing font:", sdl.GetError()); return "", false }
	defer ttf.CloseFont(body_font)
	briefing_font_path,_:=strings.clone_to_cstring(fmt.tprintf("%s/Font/NotoSans-Regular.ttf",data_dir),context.temp_allocator)
	briefing_font := ttf.OpenFont(briefing_font_path, 10)
	if briefing_font == nil {fmt.eprintln("Could not load the Warcraft II narration font:",sdl.GetError());return "",false}
	defer ttf.CloseFont(briefing_font)
	locale_path := fmt.tprintf("%s/Strings/enUS.json", data_dir)
	locale_bytes, locale_error := os.read_entire_file_from_path(locale_path, context.allocator)
	locale: map[string]string
	if locale_error == nil {
		if json_error := json.unmarshal(locale_bytes, &locale); json_error != nil { fmt.eprintln("Could not parse campaign text:", json_error) }
		delete(locale_bytes)
	} else {
		fmt.eprintln("Could not read campaign text:", locale_path)
	}
	defer { if locale != nil { for key,value in locale {delete(key);delete(value)}; delete(locale) } }
	campaign_progress_file := campaign_progress_path()
	defer delete(campaign_progress_file)
	campaign_progress := campaign_progress_load(campaign_progress_file)
	game_settings := game_settings_load(game_settings_path())
    _=game_settings_apply_window(window,&game_settings,game_settings,true)
	hotkeys_ensure(data_dir)

	main_font:=ttf.OpenFont(font_path,44);if main_font==nil {return "",false};defer ttf.CloseFont(main_font)
	main_labels := [6]Frontend_Label{
		frontend_label_create(renderer, main_font, frontend_locale_text(locale, "singleplayer_new", "New Campaign"),{220,220,220,255}),
		frontend_label_create(renderer, main_font, frontend_locale_text(locale, "customscenario", "Custom Scenario"),{220,220,220,255}),
		frontend_label_create(renderer, main_font, frontend_locale_text(locale,"load","Load"),{220,220,220,255}),
		frontend_label_create(renderer, main_font, frontend_locale_text(locale, "multiplayer", "Multiplayer"),{220,220,220,255}),
		frontend_label_create(renderer, main_font, frontend_locale_text(locale, "options", "Options"),{220,220,220,255}),
		frontend_label_create(renderer, main_font, frontend_locale_text(locale, "exit_game", "Exit Game"),{220,220,220,255}),
	}
    for &label in main_labels {label.w/=4;label.h/=4;if label.texture!=nil {_=sdl.SetTextureScaleMode(label.texture,.LINEAR)}}
	defer { for &label in main_labels { frontend_label_destroy(&label) } }
	options_labels := [3]Frontend_Label{
		frontend_label_create(renderer, font, frontend_locale_text(locale, "option_preference_intro", "Play Introduction")),
		frontend_label_create(renderer, font, frontend_locale_text(locale, "credits", "Credits")),
		frontend_label_create(renderer, font, "Back"),
	}
	defer { for &label in options_labels { frontend_label_destroy(&label) } }
	options_speed_label := frontend_label_create(renderer, font, fmt.tprintf("%s: %s", frontend_locale_text(locale, "option_speed_game_speed", "Game Speed"), game_speed_name(game_settings.game_speed)))
	options_speed_hint := frontend_label_create(renderer, body_font, "Click Game Speed to cycle, or use + / -")
	options_keyboard_label := frontend_label_create(renderer,font,"Edit Hotkeys...")
	defer frontend_label_destroy(&options_speed_hint)
	defer frontend_label_destroy(&options_speed_label)
	defer frontend_label_destroy(&options_keyboard_label)
	scenario_nav_labels := [5]Frontend_Label{
		frontend_label_create(renderer, briefing_font, "Prev",{240,240,240,255}),
		frontend_label_create(renderer, briefing_font, "Next",{240,240,240,255}),
		frontend_label_create(renderer, briefing_font, "Up",{240,240,240,255}),
        frontend_label_create(renderer, briefing_font, "Start Game",{240,240,240,255}),
        frontend_label_create(renderer, briefing_font, "Cancel Game",{240,240,240,255}),
	}
	defer { for &label in scenario_nav_labels { frontend_label_destroy(&label) } }
	scenario_heading := frontend_label_create(renderer, briefing_font, "Custom Game Setup",{25,20,15,255})
	defer frontend_label_destroy(&scenario_heading)
	scenario_empty_message := frontend_label_create(renderer, body_font, "This folder contains no maps or folders.")
	defer frontend_label_destroy(&scenario_empty_message)
	campaign_faction_labels := [4]Frontend_Label{
		frontend_label_create(renderer, briefing_font, "Human Campaign",{240,240,240,255}),
		frontend_label_create(renderer, briefing_font, "Orc Campaign",{240,240,240,255}),
		frontend_label_create(renderer, briefing_font, "Human Campaign",{240,240,240,255}),
		frontend_label_create(renderer, briefing_font, "Orc Campaign",{240,240,240,255}),
	}
	defer { for &label in campaign_faction_labels { frontend_label_destroy(&label) } }
	chapter_labels := [2]Frontend_Label{
		frontend_label_create(renderer, font, "Select Mission"),
		frontend_label_create(renderer, font, "Back"),
	}
	defer { for &label in chapter_labels { frontend_label_destroy(&label) } }
	briefing_labels := [1]Frontend_Label{frontend_label_create(renderer, briefing_font, "Continue",{240,240,240,255})}
	defer { for &label in briefing_labels { frontend_label_destroy(&label) } }
	page_headings := [2]Frontend_Label{
		frontend_label_create(renderer, heading_font, "Choose a Campaign"),
		frontend_label_create(renderer, heading_font, "Credits"),
	}
	defer { for &label in page_headings { frontend_label_destroy(&label) } }
	options_heading := frontend_label_create(renderer, heading_font, frontend_locale_text(locale, "options", "Options"))
	defer frontend_label_destroy(&options_heading)
	load_game_heading := frontend_label_create(renderer, heading_font, "Load Game")
	defer frontend_label_destroy(&load_game_heading)
	quicksave_label := frontend_label_create(renderer, font, "Quick Save")
	defer frontend_label_destroy(&quicksave_label)
	no_save_message := frontend_label_create(renderer, body_font, "No saved game yet. Press F5 during a mission to save.")
	defer frontend_label_destroy(&no_save_message)
	unsupported_headings := [2]Frontend_Label{main_labels[2], main_labels[3]}
	unsupported_message := frontend_label_create_wrapped(renderer, body_font, "This feature is not available in this reconstruction yet.", 500)
	defer frontend_label_destroy(&unsupported_message)
	credits_message := frontend_label_create(renderer, font, "War2Arena - Warcraft II reconstruction in Odin")
	defer frontend_label_destroy(&credits_message)
	scenario_maps := make([dynamic]Frontend_Scenario_Map, 0, 32, context.allocator)
	scenario_root := strings.clone(fmt.tprintf("%s/Maps", data_dir))
    defer delete(scenario_root)
    scenario_directory := strings.clone(scenario_root)
    defer delete(scenario_directory)
    scenario_user_root := arena_maps.Custom_Directory("warcraft2")
    defer delete(scenario_user_root)
	frontend_scenario_read_directory(renderer, briefing_font, scenario_directory, &scenario_maps, 0, scenario_user_root)
	scenario_count_label := frontend_label_create(renderer, body_font, fmt.tprintf("%d maps installed", len(scenario_maps)))
	defer frontend_label_destroy(&scenario_count_label)
	defer {
		for &scenario_map in scenario_maps {
			frontend_label_destroy(&scenario_map.label)
			delete(scenario_map.name, context.allocator)
			delete(scenario_map.path, context.allocator)
		}
		delete(scenario_maps)
	}
	campaign_infos := [4]Frontend_Campaign_Info{
		frontend_campaign_info(0), frontend_campaign_info(1), frontend_campaign_info(2), frontend_campaign_info(3),
	}
	campaign_act_art: [4][4]^sdl.Texture
	campaign_briefing_art: [4][4]^sdl.Texture
	campaign_mission_labels: [4][14]Frontend_Label
	campaign_briefing_heading_labels: [4][14]Frontend_Label
	campaign_details_labels: [4][14]Frontend_Label
	campaign_objectives_labels: [4][14]Frontend_Label
	roman_numbers:=[14]string{"I","II","III","IV","V","VI","VII","VIII","IX","X","XI","XII","XIII","XIV"}
	objective_heading:=frontend_label_create(renderer,briefing_font,"Objectives",{240,240,240,255})
	defer frontend_label_destroy(&objective_heading)
	mission_previous:=frontend_label_create(renderer,briefing_font,"Previous",{240,240,240,255})
	mission_start:=frontend_label_create(renderer,briefing_font,"Start Game",{240,240,240,255})
	mission_locked:=frontend_label_create(renderer,briefing_font,"Locked",{145,145,145,255})
	defer {frontend_label_destroy(&mission_previous);frontend_label_destroy(&mission_start);frontend_label_destroy(&mission_locked)}
	for kind in 0..<len(campaign_infos) {
		for act in 0..<4 { campaign_act_art[kind][act] = frontend_load_texture(renderer, data_dir, frontend_campaign_act_art_path(kind, act)) }
		prefix := frontend_campaign_prefix(kind)
		for act in 0..<4 {
			briefing_art_path := frontend_campaign_briefing_art_path(kind, act)
			if briefing_art_path == "" && act == 0 { briefing_art_path = campaign_infos[kind].briefing_art }
			if briefing_art_path != "" { campaign_briefing_art[kind][act] = frontend_load_texture(renderer, data_dir, briefing_art_path) }
		}
		for mission_index in 0..<FRONTEND_CAMPAIGN_MISSION_COUNTS[kind] {
			mission_number := mission_index+1
			name_key := fmt.tprintf("%s_%d_name", prefix, mission_number)
			fallback_name := fmt.tprintf("Mission %d", mission_number)
			if mission_index == 0 { fallback_name = campaign_infos[kind].mission }
			mission_name := frontend_locale_text(locale, name_key, fallback_name)
			campaign_mission_labels[kind][mission_index] = frontend_label_create(renderer, briefing_font, fmt.tprintf("%s. %s", roman_numbers[mission_index], mission_name),{240,240,240,255})
			briefing_title:=strings.to_upper(mission_name,context.temp_allocator)
			campaign_briefing_heading_labels[kind][mission_index] = frontend_label_create(renderer, briefing_font, fmt.tprintf("%s. %s", roman_numbers[mission_index], briefing_title),{240,240,240,255})
			summary_key := fmt.tprintf("%s_%d_summary", prefix, mission_number)
			objectives_key := fmt.tprintf("%s_%d_objectives", prefix, mission_number)
			summary_fallback := "Mission briefing unavailable."
			if mission_index == 0 { summary_fallback = campaign_infos[kind].summary }
			summary := frontend_locale_text(locale, summary_key, summary_fallback)
			objectives := frontend_locale_text(locale, objectives_key, "Objectives unavailable.")
			campaign_objectives_labels[kind][mission_index] = frontend_label_create_wrapped(renderer,briefing_font,objectives,142,{240,240,240,255})
			campaign_details_labels[kind][mission_index] = frontend_label_create_wrapped(renderer, body_font, fmt.tprintf("%s\n\nObjectives:\n%s", summary, objectives), 570)
		}
	}
	defer {
		for kind in 0..<len(campaign_infos) {
			for act in 0..<4 { if campaign_act_art[kind][act] != nil { sdl.DestroyTexture(campaign_act_art[kind][act]) } }
			for act in 0..<4 { if campaign_briefing_art[kind][act] != nil { sdl.DestroyTexture(campaign_briefing_art[kind][act]) } }
			for mission_index in 0..<FRONTEND_CAMPAIGN_MISSION_COUNTS[kind] {
				frontend_label_destroy(&campaign_mission_labels[kind][mission_index])
				frontend_label_destroy(&campaign_briefing_heading_labels[kind][mission_index])
				frontend_label_destroy(&campaign_details_labels[kind][mission_index])
				frontend_label_destroy(&campaign_objectives_labels[kind][mission_index])
			}
		}
	}
	page := 0 // 0 title, 1 campaign selection, 2 act card, 3 briefing, 4 credits, 5 mission selection, 6 custom scenarios, 7 unavailable mode, 8 options, 9 load game
	selected_campaign := 0
	selected_mission := 0
	mission_scroll := 0
	act_started: u64
	scenario_page_index := 0
    scenario_selected := -1
    scenario_depth := 0
    scenario_size_filter := 0
    scenario_tileset := 0
    scenario_race := 0
    scenario_resources, scenario_units, scenario_opponents, scenario_location := 0, 0, 0, 1
    scenario_dropdown := 0
    scenario_width, scenario_height, scenario_available_opponents := 0, 0, 0
	unsupported_choice := 0
	if campaign_check { page = 1 }
	if mission_check { page, selected_campaign, selected_mission = 5, 0, 0 }
	if briefing_check { page, selected_campaign, selected_mission = 3, 3, 0 }
	if scenario_check { page = 6 }
	if load_check { page = 9 }
	if options_check { page = 8 }
	if movie_test_seconds > 0 {
		_, _, _ = frontend_play_movie(renderer, window, data_dir, "intro", movie_test_seconds, "analysis/intro-check.png")
		return "", false
	}
	if autoplay_intro && !profile_replay && !game_settings.skip_intro {
		logo_played, continue_menu, logo_finished := frontend_play_movie(renderer, window, data_dir, "logo")
		if !continue_menu { return "", false }
		if logo_played && logo_finished {
			_, continue_menu, _ := frontend_play_movie(renderer, window, data_dir, "intro")
			if !continue_menu { return "", false }
		}
	}
	menu_audio:=frontend_audio_create(data_dir)
	defer frontend_audio_destroy(&menu_audio)
    if load_check {_,_=run_frontend_saved_games(renderer,window,plain_background,data_dir,&menu_audio,screenshot_path);return "",false}
    if options_check {_=run_frontend_options(renderer,window,background,plain_background,data_dir,&menu_audio,screenshot_path);return "",false}
	frontend_audio_music(&menu_audio,page!=2 && page!=3)
    if arena_open_lobby {
        arena_open_lobby=false
        online_map,online_launch:=run_online_lobby(renderer,window,background,widgets,body_font,data_dir,&menu_audio)
        if online_launch {return online_map,true}
    }
	hovered := -1
	last_campaign_mission_click: u64
	last_campaign_mission_clicked := -1
	mouse_x, mouse_y := f32(-1), f32(-1)
	running := true
	menu_shown := false
	launch = false
	if profile_replay {
		map_path, launch = run_online_lobby(renderer,window,background,widgets,body_font,data_dir,&menu_audio)
		if launch { return map_path, true }
	}
	briefing: Frontend_Briefing
	briefing_active := false
	defer {if briefing_active {frontend_briefing_destroy(&briefing)}}
	for running {
		event: sdl.Event
		for sdl.PollEvent(&event) {
			_ = sdl.ConvertEventToRenderCoordinates(renderer, &event)
			if hotkeys_event(renderer,event) {continue}
			#partial switch event.type {
			case .QUIT, .WINDOW_CLOSE_REQUESTED:
				running = false
			case .MOUSE_MOTION:
				mouse_x, mouse_y = event.motion.x, event.motion.y
				if page == 1 { hovered = frontend_campaign_card_at(mouse_x, mouse_y) }
				else if page == 3 { hovered = frontend_briefing_button_at(mouse_x,mouse_y) }
				else if page == 5 {
					hovered = frontend_campaign_mission_at(mouse_x, mouse_y, FRONTEND_CAMPAIGN_MISSION_COUNTS[selected_campaign],mission_scroll)
					if hovered < 0 {hovered=frontend_mission_nav_at(mouse_x,mouse_y)}
				} else if page == 6 {
					hovered = frontend_scenario_map_at(mouse_x, mouse_y, len(scenario_maps), scenario_page_index)
					if hovered < 0 {
						nav_choice := frontend_scenario_nav_at(mouse_x, mouse_y)
						if nav_choice >= 0 { hovered = 20+nav_choice }
					}
				} else if page == 9 {
					hovered = frontend_quicksave_button_at(mouse_x,mouse_y,os.exists(GAME_SAVE_PATH))
				} else {
					button_count := frontend_standard_button_count(page)
					hovered = frontend_button_at(mouse_x, mouse_y, button_count, page == 2 || page == 3)
				}
			case .KEY_DOWN:
				if page == 8 {
					if delta := game_speed_key_delta(event.key.key); delta != 0 {
						game_settings.game_speed = game_speed_step(game_settings.game_speed, delta)
						_ = game_settings_save(game_settings_path(), game_settings)
						frontend_label_destroy(&options_speed_label)
						options_speed_label = frontend_label_create(renderer, font, fmt.tprintf("%s: %s", frontend_locale_text(locale, "option_speed_game_speed", "Game Speed"), game_speed_name(game_settings.game_speed)))
						continue
					}
				}
				if event.key.scancode == .ESCAPE {
                    _=frontend_audio_click(&menu_audio)
					if page == 0 { running = false }
					else if page == 1 { page = 0 }
					else if page == 2 { page = 5 }
					else if page == 3 { page = 5 }
					else if page == 5 { page = 1 }
					else if page == 4 { page = 8 }
					else if page == 9 { page = 0 }
					else { page = 0 }
					hovered = -1
				}
				if event.key.scancode == .RETURN && page == 0 { _=frontend_audio_click(&menu_audio);page = 1; hovered = -1 }
				else if event.key.scancode == .RETURN && page == 2 {_=frontend_audio_click(&menu_audio);page=3;hovered=-1}
			case .MOUSE_WHEEL:
				if page==5 {mission_scroll=clamp(mission_scroll-int(event.wheel.y),0,max(0,FRONTEND_CAMPAIGN_MISSION_COUNTS[selected_campaign]-FRONTEND_MISSION_ROWS))}
				else if page==6 && scenario_dropdown==0 {
					page_count:=(len(scenario_maps)+FRONTEND_SCENARIO_MAPS_PER_PAGE-1)/FRONTEND_SCENARIO_MAPS_PER_PAGE
					scenario_page_index=clamp(scenario_page_index-int(event.wheel.y),0,max(0,page_count-1))
				}
			case .MOUSE_BUTTON_DOWN:
				if event.button.button != sdl.BUTTON_LEFT { continue }
				mouse_x, mouse_y = event.button.x, event.button.y
				if page==2 {_=frontend_audio_click(&menu_audio);page=3;hovered=-1;continue}
                if page == 6 {
                    if scenario_dropdown != 0 {
                        menu:=frontend_scenario_dropdown_menu(scenario_dropdown)
                        if mouse_x >= menu.x && mouse_x < menu.x+menu.w && mouse_y >= menu.y && mouse_y < menu.y+menu.h {
                            _=frontend_audio_click(&menu_audio)
                            selected_option := int((mouse_y-menu.y)/20)
                            if scenario_dropdown == 1 {
                                sizes := [5]int{0,32,64,96,128}
                                scenario_size_filter = sizes[selected_option]
                                frontend_scenario_read_directory(renderer, briefing_font, scenario_directory, &scenario_maps, scenario_size_filter, scenario_user_root if scenario_depth == 0 else "")
                                scenario_page_index, scenario_selected = 0, -1
                            } else if scenario_dropdown == 2 { scenario_race = selected_option }
                            else if scenario_dropdown == 3 { scenario_resources = selected_option }
                            else if scenario_dropdown == 4 { scenario_units = selected_option }
                            else if scenario_dropdown == 5 {
								scenario_tileset = selected_option
                            } else if scenario_dropdown == 6 { scenario_opponents = selected_option }
                            else { scenario_location = selected_option }
                        }
                        scenario_dropdown = 0
                        continue
                    }
                    for control in 1..=7 {
                        box:=frontend_scenario_dropdown_rect(control)
                        if mouse_x>=box.x && mouse_x<box.x+box.w && mouse_y>=box.y && mouse_y<box.y+box.h {scenario_dropdown=control;break}
                    }
                    if scenario_dropdown != 0 {_=frontend_audio_click(&menu_audio);continue}
                }
				choice := -1
				if page == 1 { choice = frontend_campaign_card_at(mouse_x, mouse_y) }
				else if page == 3 { choice = frontend_briefing_button_at(mouse_x,mouse_y) }
				else if page == 5 { choice = frontend_campaign_mission_at(mouse_x, mouse_y, FRONTEND_CAMPAIGN_MISSION_COUNTS[selected_campaign],mission_scroll);if choice<0 {choice=frontend_mission_nav_at(mouse_x,mouse_y)} }
				else if page == 6 {
					choice = frontend_scenario_map_at(mouse_x, mouse_y, len(scenario_maps), scenario_page_index)
					if choice < 0 {
						nav_choice := frontend_scenario_nav_at(mouse_x, mouse_y)
						if nav_choice >= 0 { choice = 20+nav_choice }
					}
				} else if page == 9 { choice = frontend_quicksave_button_at(mouse_x,mouse_y,os.exists(GAME_SAVE_PATH)) }
				else { choice = frontend_button_at(mouse_x, mouse_y, frontend_standard_button_count(page), page == 2 || page == 3) }
				if choice < 0 { continue }
                _=frontend_audio_click(&menu_audio)
				if page == 0 {
					switch choice {
					case 0: page = 1
					case 1: page, scenario_page_index = 6, 0
					case 2:
                        saved,quit:=run_frontend_saved_games(renderer,window,plain_background,data_dir,&menu_audio)
                        if saved!="" {map_path=strings.clone(saved,context.temp_allocator);delete(saved);launch=true;running=false} else if quit {running=false}
					case 3:
                        online_map,online_launch:=run_online_lobby(renderer,window,background,widgets,body_font,data_dir,&menu_audio)
                        if online_launch {map_path=online_map;launch=true;running=false}
					case 4: if run_frontend_options(renderer,window,background,plain_background,data_dir,&menu_audio) {running=false}
					case 5: running = false
					}
				} else if page == 1 {
					if choice == 4 { page = 0 }
					else if choice < 4 {
						selected_campaign = choice
						selected_mission=0;mission_scroll=0;page=5
					}
				} else if page == 2 {
					if choice == 0 { page = 5 } else { page = 1 }
				} else if page == 3 {
					if choice == 0 {
						if campaign_progress_unlocked(campaign_progress, selected_campaign, selected_mission+1) {
							map_path = fmt.tprintf("%s/%s", data_dir, frontend_campaign_map_path(selected_campaign, selected_mission+1))
							launch, running = true, false
						} else { page = 5 }
					} else { page = 5 }
				} else if page == 5 {
					if choice == 14 { page = 1 }
					else if choice==16 {mission_scroll=max(0,mission_scroll-1)}
					else if choice==17 {mission_scroll=min(max(0,FRONTEND_CAMPAIGN_MISSION_COUNTS[selected_campaign]-FRONTEND_MISSION_ROWS),mission_scroll+1)}
					else if choice==15 && campaign_progress_unlocked(campaign_progress,selected_campaign,selected_mission+1) {
						movie_name := frontend_campaign_movie_name(selected_campaign, selected_mission)
						if movie_name != "" && os.exists(fmt.tprintf("%s/Movies/%s.webm", data_dir, movie_name)) {
							frontend_audio_music(&menu_audio,false)
                            _, continue_menu, _ := frontend_play_movie(renderer, window, data_dir, movie_name)
							if !continue_menu { running = false }
						}
						if running { page = 2;act_started=sdl.GetTicks() }
					}
					else if choice<FRONTEND_CAMPAIGN_MISSION_COUNTS[selected_campaign] && campaign_progress_unlocked(campaign_progress,selected_campaign,choice+1) {
						selected_mission=choice
						now:=sdl.GetTicks()
						if last_campaign_mission_clicked==choice && now-last_campaign_mission_click<=500 {
							// Match the normal mission-start route after the Act card:
							// open the briefing, where Continue launches the selected map.
							page=3
							last_campaign_mission_clicked=-1
						} else {last_campaign_mission_clicked=choice;last_campaign_mission_click=now}
					}
				} else if page == 6 {
					if choice >= 20 {
						nav_choice := choice-20
						page_count := (len(scenario_maps)+FRONTEND_SCENARIO_MAPS_PER_PAGE-1)/FRONTEND_SCENARIO_MAPS_PER_PAGE
						switch nav_choice {
						case 0: scenario_page_index = max(0, scenario_page_index-1)
						case 1: scenario_page_index = min(max(0, page_count-1), scenario_page_index+1)
						case 2:
                            if scenario_depth > 0 {
                                parent := strings.clone(os.dir(scenario_directory))
                                delete(scenario_directory); scenario_directory = parent
                                scenario_depth -= 1
                                if scenario_depth == 0 { delete(scenario_directory); scenario_directory = strings.clone(scenario_root) }
                                frontend_scenario_read_directory(renderer, briefing_font, scenario_directory, &scenario_maps, scenario_size_filter, scenario_user_root if scenario_depth == 0 else "")
                                scenario_page_index, scenario_selected = 0, -1
                            }
                        case 3:
                            if scenario_selected >= 0 && scenario_selected < len(scenario_maps) && !scenario_maps[scenario_selected].is_folder && scenario_width > 0 && scenario_height > 0 {
                                if scenario_opponents > scenario_available_opponents {
                                    _ = sdl.ShowSimpleMessageBox({.WARNING}, "Custom Scenario", "This map does not have enough computer player slots for the selected opponent count.", window)
                                    continue
                                }
                                preview,preview_ok:=load_pud(scenario_maps[scenario_selected].path)
                                if !preview_ok {_=sdl.ShowSimpleMessageBox({.ERROR},"Custom Scenario","The selected map could not be loaded.",window);continue}
                                tileset_error:=custom_scenario_apply_tileset(&preview,scenario_tileset)
                                destroy_pud(&preview)
                                if tileset_error!="" {message,_:=strings.clone_to_cstring(tileset_error,context.temp_allocator);_=sdl.ShowSimpleMessageBox({.ERROR},"Custom Scenario",message,window);continue}
                                map_path = strings.clone(scenario_maps[scenario_selected].path)
                                custom_setup_race, custom_setup_resources, custom_setup_units, custom_setup_opponents, custom_setup_location, custom_setup_tileset, custom_setup_pending = scenario_race, scenario_resources, scenario_units, scenario_opponents, scenario_location, scenario_tileset, true
                                launch, running = true, false
                            }
                        case 4: page = 0
                        }
					} else {
						map_index := scenario_page_index*FRONTEND_SCENARIO_MAPS_PER_PAGE+choice
						if map_index >= 0 && map_index < len(scenario_maps) {
							if scenario_maps[map_index].is_folder {
                                next_directory := strings.clone(scenario_maps[map_index].path)
                                delete(scenario_directory); scenario_directory = next_directory
                                scenario_depth += 1
                                frontend_scenario_read_directory(renderer, briefing_font, scenario_directory, &scenario_maps, scenario_size_filter, scenario_user_root if scenario_depth == 0 else "")
                                scenario_page_index, scenario_selected = 0, -1
                            } else {
                                scenario_selected = map_index
                                preview, preview_ok := load_pud(scenario_maps[map_index].path)
                                scenario_width, scenario_height, scenario_available_opponents = 0, 0, 0
                                if preview_ok {
                                    scenario_width, scenario_height = preview.width, preview.height
                                    statuses:=native_ai_scenario_player_statuses(preview.player_owner_type)
                                    has_human:=false
                                    for slot in 0..<8 {if statuses[slot]==4 || statuses[slot]==5 {scenario_available_opponents+=1};if statuses[slot]==5 {has_human=true}}
                                    if has_human {scenario_available_opponents-=1}
                                    destroy_pud(&preview)
                                }
                            }
						}
					}
				} else if page == 7 { page = 0 }
				else if page == 8 {
					switch choice {
					case 0:
						next_settings := game_settings
						next_settings.game_speed = game_speed_cycle(game_settings.game_speed)
						game_settings = next_settings
						_ = game_settings_save(game_settings_path(), game_settings)
						frontend_label_destroy(&options_speed_label)
						options_speed_label = frontend_label_create(renderer, font, fmt.tprintf("%s: %s", frontend_locale_text(locale, "option_speed_game_speed", "Game Speed"), game_speed_name(game_settings.game_speed)))
					case 1:
						hotkeys_open()
					case 2:
                        frontend_audio_music(&menu_audio,false)
						_, continue_menu, _ := frontend_play_movie(renderer, window, data_dir, "intro")
						if !continue_menu { running = false }
					case 3: page = 4
					case 4: page = 0
					}
				} else if page == 9 {
					if choice == 1 {page=0}
					else if choice == 0 && os.exists(GAME_SAVE_PATH) {map_path=GAME_SAVE_PATH;launch=true;running=false}
				} else if page == 4 { page = 8 }
				else { page = 0 }
				hovered = -1
			}
		}

		if launch {
            frontend_audio_music(&menu_audio,false)
			transition.Loading(renderer,font,"Loading mission...","Preparing terrain, units and audio",640,360,background,true)
			return map_path,true
		}
		if page==2 && act_started>0 && sdl.GetTicks()-act_started>=4000 {page=3}
		frontend_audio_music(&menu_audio,page!=2 && page!=3 && running)
		if page == 3 && !briefing_active {
			briefing=frontend_briefing_create(renderer,briefing_font,locale,data_dir,selected_campaign,selected_mission+1)
			briefing_active=true
		} else if page != 3 && briefing_active {
			frontend_briefing_destroy(&briefing)
			briefing_active=false
		}
		if briefing_active {frontend_briefing_update(&briefing)}
		_ = sdl.SetRenderDrawColor(renderer, 8, 8, 8, 255)
		_ = sdl.RenderClear(renderer)
		if page == 2 {
			frontend_draw_texture(renderer, campaign_act_art[selected_campaign][selected_mission/4])
		} else if page == 3 {
			act_index := selected_mission/4
			if campaign_briefing_art[selected_campaign][act_index] != nil { frontend_draw_texture(renderer, campaign_briefing_art[selected_campaign][act_index]) }
			else { frontend_draw_texture(renderer, campaign_act_art[selected_campaign][selected_mission/4]) }
		} else {
			background_source := sdl.FRect{640, 0, 3840, 2160}
			background_rect := sdl.FRect{0, 0, 640, 360}
			menu_background:=background
			if (page==1 || page==5 || page==6) && plain_background!=nil {menu_background=plain_background}
			_ = sdl.RenderTexture(renderer, menu_background, &background_source, &background_rect)
		}
		if page == 0 {
			// The logo atlas includes large transparent margins. Position its
            // visible artwork, measured against twitchtutorial.mov 08:50.
            if logo,ok:=graphics.frames["logo_main"];ok {source:=sdl.FRect{logo.x+105,logo.y+277,1790,838};dest:=sdl.FRect{190,16,260,122};_=sdl.RenderTexture(renderer,graphics.texture,&source,&dest)}
            frontend_draw_nine_slice(renderer,graphics,"frame_large",{196,151,248,151},300,30)
			for label, index in main_labels { frontend_draw_button(renderer,menu_widgets,label,index,6,hovered==index) }
		} else if page == 1 {
			frontend_draw_sprite(renderer, graphics, "logo_tod", 75, 28, 205, 80)
			frontend_draw_sprite(renderer, graphics, "logo_btdp", 359, 28, 205, 80)
			campaign_sketches := [4]string{"sketch_human1", "sketch_orc2", "sketch_human2", "sketch_orc1"}
			campaign_sketches_hovered := [4]string{"sketch_human1_hovered", "sketch_orc2_hovered", "sketch_human2_hovered", "sketch_orc1_hovered"}
			for kind in 0..<4 {
				left := FRONTEND_CAMPAIGN_CARD_X[kind]
				key := campaign_sketches[kind]
				if hovered == kind { key = campaign_sketches_hovered[kind] }
				frontend_draw_sprite(renderer, graphics, key, left, 104, 113, 180)
				frontend_draw_button_at(renderer,menu_widgets,campaign_faction_labels[kind],sdl.FRect{left,282,113,20},hovered==kind)
			}
			frontend_draw_button_at(renderer, menu_widgets, mission_previous, sdl.FRect{253, 323, 134, 20}, hovered == 4)
		} else if page == 2 {
			// Act art is shown briefly before the briefing, without menu buttons.
		} else if page == 3 {
			story_frame:=sdl.FRect{20,29,415,301}
			objectives_frame:=sdl.FRect{450,174,168,155}
			_=sdl.SetRenderDrawColor(renderer,0,0,0,100);_=sdl.RenderFillRect(renderer,&objectives_frame)
			_=sdl.SetRenderDrawColor(renderer,145,132,103,150);_=sdl.RenderRect(renderer,&story_frame);_=sdl.RenderRect(renderer,&objectives_frame)
			heading:=campaign_briefing_heading_labels[selected_campaign][selected_mission]
			frontend_draw_label(renderer,heading,20+(415-heading.w)/2,38)
			if briefing.count>0 {frontend_briefing_draw(renderer,&briefing)}
			else {frontend_draw_label(renderer, campaign_details_labels[selected_campaign][selected_mission], 41, 80)}
			frontend_draw_label(renderer,objective_heading,463,181)
			frontend_draw_label(renderer,campaign_objectives_labels[selected_campaign][selected_mission],463,199)
			frontend_draw_button_at(renderer,widgets,briefing_labels[0],sdl.FRect{477,304,116,20},hovered==0)
		} else if page == 5 {
			list_panel:=sdl.FRect{71,56,258,257}
			_=sdl.SetRenderDrawColor(renderer,45,32,24,140);_=sdl.RenderFillRect(renderer,&list_panel)
			_=sdl.SetRenderDrawColor(renderer,197,174,118,255);_=sdl.RenderRect(renderer,&list_panel)
			frontend_draw_sprite(renderer,graphics,"missionselect_banner_tod" if selected_campaign<2 else "missionselect_banner_btdp",50,18,300,48)
			frontend_draw_label(renderer,campaign_faction_labels[selected_campaign],200-campaign_faction_labels[selected_campaign].w/2,73)
			for row in 0..<min(FRONTEND_MISSION_ROWS,FRONTEND_CAMPAIGN_MISSION_COUNTS[selected_campaign]-mission_scroll) {
				mission_index:=row+mission_scroll
				button:=frontend_campaign_mission_rect(row)
				unlocked:=campaign_progress_unlocked(campaign_progress,selected_campaign,mission_index+1)
				mission_label:=campaign_mission_labels[selected_campaign][mission_index]
				if !unlocked && mission_label.texture!=nil {_=sdl.SetTextureColorMod(mission_label.texture,125,125,125)}
				frontend_draw_button_at(renderer,menu_widgets,mission_label,button,unlocked && (hovered==mission_index || selected_mission==mission_index))
				if !unlocked {frontend_draw_label(renderer,mission_locked,button.x+button.w-mission_locked.w-7,button.y+(button.h-mission_locked.h)/2)}
				if !unlocked && mission_label.texture!=nil {_=sdl.SetTextureColorMod(mission_label.texture,255,255,255)}
			}
			up:=frontend_label_create(renderer,briefing_font,"^");down:=frontend_label_create(renderer,briefing_font,"v")
			frontend_draw_button_at(renderer,menu_widgets,up,sdl.FRect{305,87,12,18},hovered==16)
			frontend_draw_button_at(renderer,menu_widgets,down,sdl.FRect{305,267,12,18},hovered==17)
			frontend_label_destroy(&up);frontend_label_destroy(&down)
			frontend_draw_sprite(renderer,graphics,"frame_paper01",346,45,222,264)
			frontend_draw_sprite(renderer,campaign_maps,fmt.tprintf("%s_act%d",frontend_campaign_prefix(selected_campaign),selected_mission/4+1),356,58,202,145)
			obj_frame:=sdl.FRect{355,219,205,82}
			_=sdl.SetRenderDrawColor(renderer,100,95,62,255);_=sdl.RenderRect(renderer,&obj_frame)
			obj:=campaign_objectives_labels[selected_campaign][selected_mission]
			if obj.texture!=nil {_=sdl.SetTextureColorMod(obj.texture,50,43,32)}
			frontend_draw_label(renderer,obj,366,232)
			if obj.texture!=nil {_=sdl.SetTextureColorMod(obj.texture,255,255,255)}
			frontend_draw_button_at(renderer,menu_widgets,mission_previous,sdl.FRect{137,324,133,20},hovered==14)
			frontend_draw_button_at(renderer,menu_widgets,mission_start,sdl.FRect{370,324,133,20},hovered==15)
		} else if page == 6 {
            frontend_draw_sprite(renderer,graphics,"title_banner_blank",145,4,350,48)
            frontend_draw_label(renderer,scenario_heading,(640-scenario_heading.w)/2,31)
            path_label:=frontend_label_create(renderer,briefing_font,fmt.tprintf("Folder: %s",os.base(scenario_directory)),{30,25,20,255})
            frontend_draw_label(renderer,path_label,96,63);frontend_label_destroy(&path_label)
            list_panel:=sdl.FRect{89,111,275,187}
            _=sdl.SetRenderDrawColor(renderer,58,43,35,150);_=sdl.RenderFillRect(renderer,&list_panel)
            _=sdl.SetRenderDrawColor(renderer,201,183,135,255);_=sdl.RenderRect(renderer,&list_panel)
            visible_count:=min(FRONTEND_SCENARIO_MAPS_PER_PAGE,len(scenario_maps)-scenario_page_index*FRONTEND_SCENARIO_MAPS_PER_PAGE)
            for index in 0..<visible_count {
                map_index:=scenario_page_index*FRONTEND_SCENARIO_MAPS_PER_PAGE+index
                frontend_draw_button_at(renderer,menu_widgets,scenario_maps[map_index].label,frontend_scenario_map_rect(index),hovered==index || scenario_selected==map_index)
            }
            if len(scenario_maps)==0 {frontend_draw_label(renderer,scenario_empty_message,100,150)}
            details:=sdl.FRect{373,62,183,247}
            _=sdl.SetRenderDrawColor(renderer,112,94,70,180);_=sdl.RenderRect(renderer,&details)
            if scenario_selected>=0 && scenario_selected<len(scenario_maps) {
                selected_label:=frontend_label_create_wrapped(renderer,briefing_font,fmt.tprintf("%s\n%d x %d  |  %d AI slots",scenario_maps[scenario_selected].name,scenario_width,scenario_height,scenario_available_opponents),150,{30,25,20,255})
                frontend_draw_label(renderer,selected_label,388,67);frontend_label_destroy(&selected_label)
            }
            size_names:=[5]string{"Any size","32 x 32","64 x 64","96 x 96","128 x 128"}
            sizes:=[5]int{0,32,64,96,128};size_index:=0
            for size,i in sizes {if size==scenario_size_filter {size_index=i}}
            race_names:=[3]string{"Random","Human","Orc"}
            resource_names:=[5]string{"Map Default","Random","Low","Medium","High"}
            unit_names:=[2]string{"Map Default","One Worker"}
            tileset_names:=[5]string{"Map Default","Forest","Winter","Wasteland","Orc Swamp"}
            opponent_names:=[8]string{"Map Default","1 Opponent","2 Opponents","3 Opponents","4 Opponents","5 Opponents","6 Opponents","7 Opponents"}
            location_names:=[2]string{"Fixed Location","Random Location"}
            captions:=[7]string{"Map size:","Your Race:","Resources:","Units:","Map Tileset:","Opponents:","Starting Location:"}
            values:=[7]string{size_names[size_index],race_names[scenario_race],resource_names[scenario_resources],unit_names[scenario_units],tileset_names[scenario_tileset],opponent_names[scenario_opponents],location_names[scenario_location]}
            for control in 1..=7 {
                box:=frontend_scenario_dropdown_rect(control)
                if control!=1 {
                    caption:=frontend_label_create(renderer,briefing_font,captions[control-1],{25,20,15,255})
                    frontend_draw_label(renderer,caption,box.x,box.y-13);frontend_label_destroy(&caption)
                }
                value:=frontend_label_create(renderer,briefing_font,fmt.tprintf("%s  v",values[control-1]),{240,240,240,255})
                frontend_draw_button_at(renderer,menu_widgets,value,box,false);frontend_label_destroy(&value)
            }
            for index in 0..<len(scenario_nav_labels) {frontend_draw_button_at(renderer,menu_widgets,scenario_nav_labels[index],frontend_scenario_nav_rect(index),hovered==20+index)}
            if scenario_dropdown!=0 {
                menu:=frontend_scenario_dropdown_menu(scenario_dropdown)
                for option in 0..<frontend_scenario_dropdown_count(scenario_dropdown) {
                    text:=size_names[option] if scenario_dropdown==1 else race_names[option] if scenario_dropdown==2 else resource_names[option] if scenario_dropdown==3 else unit_names[option] if scenario_dropdown==4 else tileset_names[option] if scenario_dropdown==5 else opponent_names[option] if scenario_dropdown==6 else location_names[option]
                    label:=frontend_label_create(renderer,briefing_font,text,{240,240,240,255})
                    frontend_draw_button_at(renderer,menu_widgets,label,sdl.FRect{menu.x,menu.y+f32(option)*20,menu.w,20},false);frontend_label_destroy(&label)
                }
            }
		} else if page == 7 {
			heading := unsupported_headings[unsupported_choice]
			frontend_draw_label(renderer, heading, (640-heading.w)/2, 100)
			panel := sdl.FRect{70, 148, 500, 72}
			_ = sdl.SetRenderDrawColor(renderer, 23, 16, 10, 205)
			_ = sdl.RenderFillRect(renderer, &panel)
			frontend_draw_label(renderer, unsupported_message, panel.x+(panel.w-unsupported_message.w)/2, panel.y+(panel.h-unsupported_message.h)/2)
			back_label := frontend_label_create(renderer, font, "Back")
			frontend_draw_button(renderer, widgets, back_label, 0, 1, hovered == 0)
			frontend_label_destroy(&back_label)
		} else if page == 8 {
			frontend_draw_label(renderer, options_heading, (640-options_heading.w)/2, 102)
					frontend_draw_button(renderer, widgets, options_speed_label, 0, 5, hovered == 0)
					frontend_draw_button(renderer, widgets, options_keyboard_label, 1, 5, hovered == 1)
					for label, index in options_labels { frontend_draw_button(renderer, widgets, label, index+2, 5, hovered == index+2) }
					frontend_draw_label(renderer, options_speed_hint, (640-options_speed_hint.w)/2, 350)
		} else if page == 9 {
			frontend_draw_label(renderer,load_game_heading,(640-load_game_heading.w)/2,102)
			panel:=sdl.FRect{70,148,500,94}
			_=sdl.SetRenderDrawColor(renderer,23,16,10,205);_=sdl.RenderFillRect(renderer,&panel)
			_=sdl.SetRenderDrawColor(renderer,142,100,45,255);_=sdl.RenderRect(renderer,&panel)
			if os.exists(GAME_SAVE_PATH) {frontend_draw_button_at(renderer,widgets,quicksave_label,sdl.FRect{212,176,216,34},hovered==0)}
			else {frontend_draw_label(renderer,no_save_message,(640-no_save_message.w)/2,181)}
			back_label:=frontend_label_create(renderer,font,"Back")
			frontend_draw_button_at(renderer,widgets,back_label,sdl.FRect{273,326,94,24},hovered==1)
			frontend_label_destroy(&back_label)
		} else if page == 4 {
			heading := page_headings[1]
			frontend_draw_label(renderer, heading, (640-heading.w)/2, 112)
			panel := sdl.FRect{118, 158, 404, 58}
			_ = sdl.SetRenderDrawColor(renderer, 23, 16, 10, 205)
			_ = sdl.RenderFillRect(renderer, &panel)
			frontend_draw_label(renderer, credits_message, panel.x+(panel.w-credits_message.w)/2, panel.y+(panel.h-credits_message.h)/2)
			back_label := frontend_label_create(renderer, font, "Back")
			frontend_draw_button(renderer, widgets, back_label, 0, 1, hovered == 0)
			frontend_label_destroy(&back_label)
		} else {
			page = 0
		}
		hotkeys_draw(renderer,font)
		if screenshot_path != "" {
			surface := sdl.RenderReadPixels(renderer, nil)
			if surface == nil { fmt.eprintln(sdl.GetError()); return "", false }
			defer sdl.DestroySurface(surface)
			path, _ := strings.clone_to_cstring(screenshot_path, context.temp_allocator)
			if !img.SavePNG(surface, path) { fmt.eprintln(sdl.GetError()); return "", false }
			fmt.println("Saved", screenshot_path)
			return "", false
		}
		_ = sdl.RenderPresent(renderer)
		update_menu_cursor(window)
		if !menu_shown { _ = sdl.ShowWindow(window); menu_shown = true }
		sdl.Delay(10)
	}
	return map_path, launch
}
