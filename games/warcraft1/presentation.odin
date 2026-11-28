package warcraft1

import "core:fmt"
import "core:strings"
import "core:time"
import sdl "vendor:sdl3"
import sdlimg "vendor:sdl3/image"
import mix "vendor:sdl3/mixer"
import ttf "vendor:sdl3/ttf"


frontend_sprites,widget_sprites,portrait_sprites: Sprite_Atlas
faction_hud: [2]Sprite_Atlas
campaign_map_atlas: Sprite_Atlas
campaign_briefing_decoder: ^sdlimg.AnimationDecoder
campaign_briefing_texture: ^sdl.Texture
campaign_briefing_audio: ^mix.Audio
campaign_briefing_frame_duration_ms: u64
campaign_briefing_frame_elapsed_ms: f64
campaign_briefing_video_complete: bool
campaign_briefing_scroll_position: f32
startup_splash_screen: bool
startup_intro_after_logo: bool
startup_intro_active: bool
native_cursor_surfaces: [16]^sdl.Surface
native_cursors: [16]^sdl.Cursor
native_cursor_state: int
pixel_ratio_canvas: ^sdl.Texture
game_art_loaded: bool
menu_page: int // 0 main, 1 campaign faction, 2 campaign missions, 3 custom faction, 4 custom maps, 5 options
app_quit_requested: bool
ui_font,menu_font,body_font,briefing_font: ^ttf.Font
ui_text,menu_text,body_text,briefing_text: ^ttf.Text
text_engine: ^ttf.TextEngine
font_initialized: bool
frontend_background: ^sdl.Texture
ui_mouse_x,ui_mouse_y: f32
custom_enemy_race: int = 1
// 00413370: selectors store Off=0, displayed 0=1, ... displayed 6=7.
custom_army_counts: [7]int = {2,1,1,1,1,1,1}
custom_army_row: int
options_slider_drag: int = -1
options_scroll_drag: bool
options_scroll_grab_offset: f32

load_ui_assets :: proc(r: ^sdl.Renderer) {
 background_path,_:=strings.clone_to_cstring(fmt.tprintf("%shd/backgrounds/FE_Background.png",DATA_DIR),context.temp_allocator)
 frontend_background=sdlimg.LoadTexture(r,background_path)
	font_initialized=ttf.Init()
	if font_initialized {
		path,_:=strings.clone_to_cstring(fmt.tprintf("%sfonts/BLQ55.ttf",DATA_DIR),context.temp_allocator)
		ui_font=ttf.OpenFont(path,12);menu_font=ttf.OpenFont(path,FRONTEND_FONT_SIZE)
		body_font=ttf.OpenFont(path,18)
		briefing_font=ttf.OpenFont(path,80)
		text_engine=ttf.CreateRendererTextEngine(r)
		if text_engine!=nil && ui_font!=nil {ui_text=ttf.CreateText(text_engine,ui_font,"",0)}
		if text_engine!=nil && menu_font!=nil {menu_text=ttf.CreateText(text_engine,menu_font,"",0)}
		if text_engine!=nil && body_font!=nil {body_text=ttf.CreateText(text_engine,body_font,"",0)}
		if text_engine!=nil && briefing_font!=nil {briefing_text=ttf.CreateText(text_engine,briefing_font,"",0)}
	}
	frontend_sprites=load_sprite_atlas(r,fmt.tprintf("%sskins/Modern_Graphics.png",DATA_DIR),fmt.tprintf("%sskins/Modern_Graphics.json",DATA_DIR),"logo_main")
	widget_sprites=load_sprite_atlas(r,fmt.tprintf("%sskins/Modern_Widgets.png",DATA_DIR),fmt.tprintf("%sskins/Modern_Widgets.json",DATA_DIR),"large")
	portrait_sprites=load_sprite_atlas(r,fmt.tprintf("%shd/portrait/Portrait-face.png",DATA_DIR),fmt.tprintf("%shd/portrait/Portrait-face.json",DATA_DIR),"forest_0")
	faction_hud[0]=load_sprite_atlas(r,fmt.tprintf("%shd/HUD/Human.png",DATA_DIR),fmt.tprintf("%shd/HUD/Human.json",DATA_DIR),"TopLeft")
	faction_hud[1]=load_sprite_atlas(r,fmt.tprintf("%shd/HUD/Orc.png",DATA_DIR),fmt.tprintf("%shd/HUD/Orc.json",DATA_DIR),"TopLeft")
}

load_campaign_selection_art :: proc(r: ^sdl.Renderer) {
	if campaign_map_atlas.texture!=nil {return}
	// The native mission selector loads the shipped Maps atlas over FE_Background.
	campaign_map_atlas=load_sprite_atlas(r,fmt.tprintf("%sskins/Maps.png",DATA_DIR),fmt.tprintf("%sskins/Maps.json",DATA_DIR),"human_m1")
}

stop_campaign_presentation_clip :: proc() {
	campaign_stream_stop()
	if campaign_briefing_decoder!=nil {_=sdlimg.CloseAnimationDecoder(campaign_briefing_decoder);campaign_briefing_decoder=nil}
	if campaign_briefing_texture!=nil {sdl.DestroyTexture(campaign_briefing_texture);campaign_briefing_texture=nil}
	campaign_briefing_frame_duration_ms,campaign_briefing_frame_elapsed_ms=0,0
	campaign_briefing_video_complete=false
	if briefing_track!=nil {
		_=mix.StopTrack(briefing_track,0)
		_=mix.SetTrackAudio(briefing_track,nil)
	}
	if campaign_briefing_audio!=nil {mix.DestroyAudio(campaign_briefing_audio);campaign_briefing_audio=nil}
}

stop_campaign_briefing_media :: proc() {
	stop_campaign_presentation_clip()
}

start_campaign_presentation_clip :: proc(video_relative_path, audio_relative_path: string) -> bool {
	stop_campaign_presentation_clip()
	if video_relative_path=="campaign_scenes/opening_story.webp" {
		if !campaign_stream_start() {return false}
	} else {
	video_path:=campaign_media_path(video_relative_path)
	video_c,_:=strings.clone_to_cstring(video_path,context.temp_allocator)
	if video_c!=nil {campaign_briefing_decoder=sdlimg.CreateAnimationDecoder(video_c)}
	if campaign_briefing_decoder==nil {
		fmt.println("Campaign presentation animation unavailable:",video_path)
		fmt.println("Check the installed movies and the packaged FFmpeg decoder.")
		return false
	}
	// Decode the first frame immediately so missing or corrupt sidecars fall
	// through to the next story segment instead of leaving a blank screen.
	frame:^sdl.Surface
	duration:u64
	if !sdlimg.GetAnimationDecoderFrame(campaign_briefing_decoder,&frame,&duration) || frame==nil {
		stop_campaign_presentation_clip()
		return false
	}
	campaign_briefing_texture=sdl.CreateTextureFromSurface(game_renderer,frame)
	sdl.DestroySurface(frame)
	if campaign_briefing_texture==nil {stop_campaign_presentation_clip();return false}
	campaign_briefing_frame_duration_ms=max(u64(1),duration)
	}
	if briefing_track==nil || audio_relative_path=="" {return true}
	audio_path,_:=strings.clone_to_cstring(campaign_media_path(audio_relative_path),context.temp_allocator)
	campaign_briefing_audio=mix.LoadAudio(audio_mixer,audio_path,false)
	if campaign_briefing_audio==nil {
		fmt.println("Campaign presentation audio unavailable:",audio_relative_path)
		return true
	}
	if mix.SetTrackAudio(briefing_track,campaign_briefing_audio) {
		_=mix.SetTrackGain(briefing_track,1)
		_=mix.PlayTrack(briefing_track,0)
	} else {
		fmt.println("Could not assign campaign presentation audio:",sdl.GetError())
	}
	return true
}

start_campaign_presentation_media :: proc(video_relative_path, audio_relative_path: string) -> bool {
	stop_campaign_briefing_media()
	return start_campaign_presentation_clip(video_relative_path,audio_relative_path)
}

start_campaign_briefing_media :: proc(race: int) {
	campaign_briefing_scroll_position=0
	key:="human" if race==0 else "orc"
	speech_key:="hum" if race==0 else "orc"
	mission:=clamp(campaign_number,1,12)
	// The movie audio stream is silent. The original registers and plays the
	// campaign-specific speech cue (FUN_004e8a20 -> FUN_004f3ed0(0)).
	_ = start_campaign_presentation_media(fmt.tprintf("campaign_scenes/%s_intro.webp",key),"")
	set_campaign_briefing_music()
	audio_path:=fmt.tprintf("sound/speech/%ssc%d8.wav",speech_key,mission)
	campaign_briefing_audio=load_audio(audio_path)
	if campaign_briefing_audio==nil {
		fmt.println("Campaign briefing voice unavailable:",audio_path)
		return
	}
	if briefing_track==nil || !mix.SetTrackAudio(briefing_track,campaign_briefing_audio) {
		fmt.println("Could not assign campaign briefing voice:",sdl.GetError())
		return
	}
	_=mix.SetTrackGain(briefing_track,sfx_volume)
	if !mix.PlayTrack(briefing_track,0) {fmt.println("Campaign briefing voice playback failed:",sdl.GetError())}
}

set_campaign_briefing_music :: proc() {
	if audio_mixer==nil || music_track==nil {return}
	_=mix.StopTrack(music_track,0)
	_=mix.SetTrackAudio(music_track,nil)
	if music_audio!=nil {mix.DestroyAudio(music_audio);music_audio=nil}
	// 004d3d10 requests 004f4090(15) for both faction briefings.
	// 0040daf0 registers remastered resource 15 as warroomh_r; the
	// classic branch resolves 568+15=583 (warrh_opl). Do not infer race.
	filename:="warrh_opl.ogg" if music_classic else "warroomh_r.ogg"
	metadata:="warrh_opl.txt" if music_classic else "warroomh.txt"
	music_audio=load_audio(fmt.tprintf("sound/music/%s",filename))
	if music_audio!=nil && !play_music_with_native_loop(music_track,music_audio,filename,metadata) {
		fmt.println("Campaign briefing music playback failed:",sdl.GetError())
	}
}

start_startup_splash_media :: proc() -> bool {
	startup_intro_active=false
	startup_splash_screen=start_campaign_presentation_media(
		"campaign_scenes/logocentered_intro.webp",
		"campaign_scenes/logocentered_intro.opus",
	)
	return startup_splash_screen
}

advance_startup_splash :: proc() {
	if startup_intro_after_logo {
		startup_intro_after_logo=false
		if start_campaign_presentation_media("campaign_scenes/opening_story.webp","campaign_scenes/opening_story.opus") {
			startup_intro_active=true
			startup_splash_screen=true
			return
		}
	}
	startup_intro_active=false
	startup_splash_screen=false
	stop_campaign_briefing_media()
}

restart_campaign_briefing_clip :: proc() -> bool {
	key:="human" if campaign_race==0 else "orc"
	video_path:=campaign_media_path(fmt.tprintf("campaign_scenes/%s_intro.webp",key))
	video_c,_:=strings.clone_to_cstring(video_path,context.temp_allocator)
	if campaign_briefing_decoder!=nil {_=sdlimg.CloseAnimationDecoder(campaign_briefing_decoder);campaign_briefing_decoder=nil}
	if video_c==nil {return false}
	campaign_briefing_decoder=sdlimg.CreateAnimationDecoder(video_c)
	if campaign_briefing_decoder==nil {return false}
	frame:^sdl.Surface
	duration:u64
	if !sdlimg.GetAnimationDecoderFrame(campaign_briefing_decoder,&frame,&duration) || frame==nil {
		_=sdlimg.CloseAnimationDecoder(campaign_briefing_decoder);campaign_briefing_decoder=nil
		return false
	}
	texture:=sdl.CreateTextureFromSurface(game_renderer,frame)
	sdl.DestroySurface(frame)
	if texture==nil {
		_=sdlimg.CloseAnimationDecoder(campaign_briefing_decoder);campaign_briefing_decoder=nil
		return false
	}
	if campaign_briefing_texture!=nil {sdl.DestroyTexture(campaign_briefing_texture)}
	campaign_briefing_texture=texture
	campaign_briefing_frame_duration_ms=max(u64(1),duration)
	campaign_briefing_frame_elapsed_ms=0
	campaign_briefing_video_complete=false
	return true
}

update_campaign_briefing_media :: proc(dt: f32) {
	// FUN_004d37b0 advances the briefing scroll by elapsed time at 25 native
	// canvas pixels per second (the 0.025 multiplier on the millisecond clock).
	if briefing_screen {campaign_briefing_scroll_position=min(CAMPAIGN_BRIEFING_REVEAL,campaign_briefing_scroll_position+dt*25)}
	if campaign_stream_active {
		campaign_stream_update(dt)
		if campaign_briefing_video_complete && briefing_track!=nil {_=mix.StopTrack(briefing_track,0)}
		return
	}
	if campaign_briefing_decoder==nil || campaign_briefing_video_complete {return}
	if campaign_briefing_frame_duration_ms>0 {campaign_briefing_frame_elapsed_ms+=f64(dt)*1000}
	steps:=0
	for (campaign_briefing_frame_duration_ms==0 || campaign_briefing_frame_elapsed_ms>=f64(campaign_briefing_frame_duration_ms)) && steps<8 {
		if campaign_briefing_frame_duration_ms>0 {campaign_briefing_frame_elapsed_ms-=f64(campaign_briefing_frame_duration_ms)}
		frame:^sdl.Surface
		duration:u64
		if !sdlimg.GetAnimationDecoderFrame(campaign_briefing_decoder,&frame,&duration) {
			// FUN_004d3d10 reopens the same short faction movie while its
			// localized briefing text has not reached the end of the scroll.
			if briefing_screen && restart_campaign_briefing_clip() {return}
			campaign_briefing_video_complete=true
			if briefing_track!=nil {_=mix.StopTrack(briefing_track,0)}
			return
		}
		if frame!=nil {
			if campaign_briefing_texture!=nil {sdl.DestroyTexture(campaign_briefing_texture)}
			campaign_briefing_texture=sdl.CreateTextureFromSurface(game_renderer,frame)
			sdl.DestroySurface(frame)
		}
		campaign_briefing_frame_duration_ms=max(u64(1),duration)
		steps+=1
	}
}

draw_campaign_briefing_media :: proc(r: ^sdl.Renderer) -> bool {
	if campaign_briefing_texture==nil {return false}
	// The source briefing is 1280x800 (16:10); crop the 40-pixel top/bottom overscan.
	src:=sdl.FRect{0,40,1280,720}
	dst:=sdl.FRect{0,0,WINDOW_W,WINDOW_H}
	return sdl.RenderTexture(r,campaign_briefing_texture,&src,&dst)
}

draw_startup_splash :: proc(r: ^sdl.Renderer) {
	set_color(r,0,0,0)
	_ = sdl.RenderClear(r)
	if startup_intro_active {
		if campaign_briefing_texture!=nil {
			src:=sdl.FRect{0,0,1280,720}
			dst:=sdl.FRect{0,0,WINDOW_W,WINDOW_H}
			_ = sdl.RenderTexture(r,campaign_briefing_texture,&src,&dst)
		}
	} else {
		_ = draw_campaign_briefing_media(r)
	}
}

// The deployed frontend backgrounds are 5120x2160. The native renderer uses
// a centered 3840x2160 viewport, so crop 640 pixels from each horizontal edge
// before scaling that 16:9 viewport to the logical window.
draw_frontend_background :: proc(r: ^sdl.Renderer,texture: ^sdl.Texture) {
	if texture==nil {return}
	src:=sdl.FRect{640,0,3840,2160}
	dst:=sdl.FRect{0,0,WINDOW_W,WINDOW_H}
	_ = sdl.RenderTexture(r,texture,&src,&dst)
}

load_game_art :: proc(r: ^sdl.Renderer) {
	if game_art_loaded {return}
	human_sprites=load_sprite_atlas(r,fmt.tprintf("%sunits_human_sprites.png",DATA_ROOT),fmt.tprintf("%sunits_human_sprites.json",DATA_ROOT),"human/grunt.grp/grunt_0")
	orc_sprites=load_sprite_atlas(r,fmt.tprintf("%sunits_orc_sprites.png",DATA_ROOT),fmt.tprintf("%sunits_orc_sprites.json",DATA_ROOT),"orc/grunt.grp/grunt_0")
	common_sprites=load_sprite_atlas(r,fmt.tprintf("%sunits_common_sprites.png",DATA_ROOT),fmt.tprintf("%sunits_common_sprites.json",DATA_ROOT),"ogre.grp/ogre_0")
	special_sprites=load_sprite_atlas(r,fmt.tprintf("%sunits_special_sprites.png",DATA_ROOT),fmt.tprintf("%sunits_special_sprites.json",DATA_ROOT),"lothar.grp/lothar_0")
	hud_sprites=load_sprite_atlas(r,fmt.tprintf("%sskins/Modern_HUD_Widgets.png",DATA_DIR),fmt.tprintf("%sskins/Modern_HUD_Widgets.json",DATA_DIR),"carry_gold")
	game_art_loaded=true
}

destroy_ui_assets :: proc() {
 hud_destroy()
 frontend_widgets_destroy()
	stop_campaign_briefing_media()
	if frontend_background!=nil {sdl.DestroyTexture(frontend_background);frontend_background=nil}
	if result_background_texture!=nil {sdl.DestroyTexture(result_background_texture);result_background_texture=nil;result_background_key=""}
	if ui_text!=nil {ttf.DestroyText(ui_text)};if menu_text!=nil {ttf.DestroyText(menu_text)}
	if body_text!=nil {ttf.DestroyText(body_text)}
	if briefing_text!=nil {ttf.DestroyText(briefing_text)}
	if text_engine!=nil {ttf.DestroyRendererTextEngine(text_engine)}
	if ui_font!=nil {ttf.CloseFont(ui_font)};if menu_font!=nil {ttf.CloseFont(menu_font)}
	if body_font!=nil {ttf.CloseFont(body_font)}
	if briefing_font!=nil {ttf.CloseFont(briefing_font)}
	if font_initialized {ttf.Quit()}
	destroy_sprite_atlas(&frontend_sprites);destroy_sprite_atlas(&widget_sprites);destroy_sprite_atlas(&portrait_sprites)
	destroy_sprite_atlas(&campaign_map_atlas)
	for &atlas in faction_hud {destroy_sprite_atlas(&atlas)}
}

ui_button :: proc(r: ^sdl.Renderer,x,y,w,h: f32,label: string,active: bool=false) {
 box:=sdl.FRect{x,y,w,h};hovered:=frontend_hover(r,box)
 state_sprite:="large_active" if active else "large_hovered" if hovered else "large"
 scale:=h/120
 draw_ui_frame(r,widget_sprites,state_sprite,x,y,w,h,15,scale)
 padding:=5*scale
 frontend_label(r,{x+padding,y+padding,w-2*padding,h-2*padding},label,1,active || hovered,255,min(FRONTEND_FONT_SIZE,h*2/3))
}

draw_font_text :: proc(r: ^sdl.Renderer,x,y: f32,text: string) -> bool {
	return draw_font_object(r,ui_text,x,y,text)
}

draw_wrapped_font :: proc(r: ^sdl.Renderer,object: ^ttf.Text,x,y: f32,max_chars: int,line_height: f32,value: string) -> int {
	offset,line:=0,0
	for offset<len(value) {
		end:=min(offset+max_chars,len(value))
		if end<len(value) {
			for end>offset && value[end]!=' ' {end-=1}
			if end==offset {end=min(offset+max_chars,len(value))}
		}
		line_text,err:=strings.clone_to_cstring(value[offset:end],context.temp_allocator)
		if err==nil {_=draw_font_object(r,object,x,y+f32(line)*line_height,string(line_text))}
		offset=end
		for offset<len(value) && value[offset]==' ' {offset+=1}
		line+=1
	}
	return line
}

draw_font_object :: proc(r: ^sdl.Renderer,object: ^ttf.Text,x,y: f32,text: string) -> bool {
	if object==nil {return false}
	c,err:=strings.clone_to_cstring(text,context.temp_allocator);if err!=nil {return false}
	rr,gg,bb,aa:u8;_ = sdl.GetRenderDrawColor(r,&rr,&gg,&bb,&aa)
	_ = ttf.SetTextString(object,c,0);_ = ttf.SetTextColor(object,rr,gg,bb,aa)
	return ttf.DrawRendererText(object,x,y)
}

draw_ui_frame :: proc(r: ^sdl.Renderer,atlas: Sprite_Atlas,key: string,x,y,w,h: f32,border: f32,scale: f32) {
	draw_ui_frame_borders(r,atlas,key,x,y,w,h,border,border,border,border,scale)
}

draw_ui_frame_borders :: proc(r: ^sdl.Renderer,atlas: Sprite_Atlas,key: string,x,y,w,h,left,top,right,bottom,scale: f32) {
	if atlas.texture==nil {return}
	if src,ok:=atlas.frames[key];ok {
		dst:=sdl.FRect{x,y,w,h}
		_ = sdl.RenderTexture9Grid(r,atlas.texture,&src,left,top,right,bottom,scale,&dst)
	}
}

portrait_for_kind :: proc(kind: int) -> int {
	if kind>=32 && kind<=50 {return kind-18}
	if kind>=52 && kind<=55 {return 4+kind%2}
 if kind>=0 && kind<len(NATIVE_HUD_PORTRAITS) {return NATIVE_HUD_PORTRAITS[kind]}
 return -1
}

native_entity_name_keys: [52]string = {
	"unit_human_footman_name", "unit_orc_grunt_name", "unit_human_peasant_name", "unit_orc_peon_name",
	"unit_human_catapult_name", "unit_human_catapult_name", "unit_human_knight_name", "unit_orc_raider_name",
	"unit_human_archer_name", "unit_orc_spearman_name", "unit_human_conjurer_name", "unit_orc_warlock_name",
	"unit_human_cleric_name", "unit_orc_necrolyte_name", "unit_other_medivh_name", "unit_other_lothar_name",
	"unit_other_wounded_name", "unit_other_griselda_name", "unit_other_garona_name", "unit_other_ogre_name",
	"unit_other_dragon_name", "unit_other_spider_name", "unit_other_slime_name", "unit_other_elemental_name",
	"unit_other_scorpion_name", "unit_other_brigand_name", "unit_other_skeleton_name", "unit_other_skeleton_name",
	"unit_other_daemon_name", "unit_other_dragon_name", "unit_other_dragon_name", "unit_other_elemental_name",
	"unit_building_farm_name", "unit_building_farm_name", "unit_building_barracks_name", "unit_building_barracks_name",
	"unit_building_church_name", "unit_building_temple_name", "unit_building_tower_name", "unit_building_tower_name",
	"unit_building_townhall_name", "unit_building_townhall_name", "unit_building_mill_name", "unit_building_mill_name",
	"unit_building_stables_name", "unit_building_kennel_name", "unit_building_blacksmith_name", "unit_building_blacksmith_name",
	"unit_building_stormwind_name", "unit_building_blackrock_name", "unit_building_mine_name", "unit_building_blacksmith_name",
}

native_entity_name :: proc(kind: int) -> string {
	if kind<0 || kind>=len(native_entity_name_keys) {return ""}
	if label,ok:=campaign_texts[native_entity_name_keys[kind]];ok {return label}
	return ""
}

draw_selection_panel :: proc(r: ^sdl.Renderer) {
 draw_hud_background(r)
 draw_hud_resources(r)
 draw_hud_selection(r)
 draw_hud_objectives(r)
	if status_seconds>0 {
		set_color(r,255,222,155)
		text_at(r,f32(HUD_W+20),WINDOW_H-32,status_message)
	}
}

hp_style_cursor :: proc(hp,max_hp:f32) -> string {
	// FUN_004cfc90 selects modern_stat_hp_red/yellow/green at integer 50% and 75% cutoffs.
	percent:=int(hp*100/max(1,max_hp))
	if percent<50 {return "portrait_hp_red_cursor"}
	if percent<75 {return "portrait_hp_yellow_cursor"}
	return "portrait_hp_green_cursor"
}

draw_native_health_bar :: proc(r: ^sdl.Renderer,x,y,w,h,value,maximum:f32,cursor:string) {
 ratio:=clamp(value/max(1,maximum),0,1);s:=HUD_GRID_SCALE
 atlas:=graphics_widgets();factor:=f32(1) if graphics_classic else 9
 cropped:=graphics_classic && w<24*s
 key:="portrait_hp_cropped" if cropped else "portrait_hp"
 draw_ui_frame_borders(r,atlas,key,x,y,w,h,factor,factor,factor,3*factor,s/factor)
 draw_atlas_sprite(r,atlas,cursor,x+s,y+s,max(0,w-2*s)*ratio,max(0,h-4*s))
}

draw_selection_group_panel :: proc(r: ^sdl.Renderer,selection: []Native_Selection_Ref) {
	columns:=3
	if len(selection)>9 {columns=4}
	// FUN_004ceaa0: 29px cells on 31px steps through nine selections;
	// 22px cells on 23px steps above nine. Row height/step are 23px/22px.
	cell_scale:=HUD_GRID_SCALE
	native_cell_w,native_step_x:=29,31
	if columns==4 {native_cell_w,native_step_x=22,23}
	cell_w:=f32(native_cell_w)*cell_scale
	step_x:=f32(native_step_x)*cell_scale
	cell_h:=f32(23)*cell_scale
	step_y:=f32(22)*cell_scale
	for entity,position in selection {
		kind:=-1;hp,max_hp:f32;team:=u8(255)
		switch entity.kind {
		case .Unit:
			if entity.index>=0 && entity.index<len(units) {u:=units[entity.index];kind,hp,max_hp=u.kind,u.health,u.max_health;team=u.team}
		case .Building:
			if entity.index>=0 && entity.index<len(buildings) {b:=buildings[entity.index];kind,hp,max_hp=b.kind,b.health,b.max_health;team=b.team}
		case .Mine:
			if entity.index>=0 && entity.index<len(mines) {m:=mines[entity.index];kind,hp,max_hp=50,m.health,m.max_health}
		case .None:
		}
		if kind<0 {continue}
		column:=position%columns;row:=position/columns
		x:=8*cell_scale+f32(column)*step_x;y:=89*cell_scale+f32(row)*step_y
  hud_portrait(r,{x,y,cell_w,cell_h},kind,team)
		bar_y:=y+cell_h*16/23
		bar_h:=cell_h*7/23
		draw_native_health_bar(r,x,bar_y,cell_w,bar_h,hp,max_hp,hp_style_cursor(hp,max_hp))
	}
}

draw_main_menu :: proc(r: ^sdl.Renderer) {
	set_color(r,12,18,29);_ = sdl.RenderClear(r)
	draw_frontend_background(r,frontend_background)
	s:=campaign_ui_scale()
	// FUN_004d21a0: centered 1600x900 button panel, with 800x120 rows.
	panel_x,panel_y,panel_w,panel_h:=f32(1120)*s,f32(900)*s,f32(1600)*s,f32(900)*s
	draw_atlas_sprite(r,frontend_sprites,"logo_main",f32(920)*s,f32(-250)*s,f32(2000)*s,f32(1333)*s)
	labels:=[6]string{
		custom_ui_label("oneplay_campaign","Campaign"),
		custom_ui_label("title_button_loadgame","Load Game"),
		custom_ui_label("title_button_custom","Custom Game"),
		"Multiplayer",
		custom_ui_label("menu_opts","Options"),
		custom_ui_label("menu_game_button_quit","Quit Game"),
	}
	for row in 0..<6 {
		ui_button(r,panel_x+400*s,panel_y+(150+f32(row)*120)*s,800*s,120*s,labels[row])
	}
	if campaign_error!="" {set_color(r,255,130,110);text_at(r,panel_x,panel_y+panel_h,campaign_error)}
}

init_native_cursor :: proc() {
	// The cursor index and hotspot values follow the shipped cursor_hotspots.json
	// and FUN_004dee00's sixteen-entry cursor table.
	names:=[16]string{"arrow.png","arrowx.png","cross.png","target.png","target2.png","select.png","target3.png","watch.png","ptr_n.png","ptr_ne.png","ptr_e.png","ptr_se.png","ptr_s.png","ptr_sw.png","ptr_w.png","ptr_nw.png"}
	for i in 0..<len(names) {
		path,err:=strings.clone_to_cstring(fmt.tprintf("%shd/cursor/%s",DATA_DIR,names[i]),context.temp_allocator)
		if err!=nil {continue}
		native_cursor_surfaces[i]=sdlimg.Load(path)
	}
	apply_native_cursor_size()
}

apply_native_cursor_size :: proc() {
	if sdl.GetCursor()!=nil {_=sdl.SetCursor(sdl.GetDefaultCursor())}
	for i in 0..<len(native_cursors) {
		if native_cursors[i]!=nil {sdl.DestroyCursor(native_cursors[i]);native_cursors[i]=nil}
	}
	if mouse_size<=0 {_=sdl.HideCursor();return}
	pixel_height:=i32(WINDOW_H)
	if game_window!=nil {pixel_width:i32;_=sdl.GetWindowSizeInPixels(game_window,&pixel_width,&pixel_height)}
	scale:=f32(mouse_size)/100*f32(max(1,pixel_height))/CAMPAIGN_CANVAS_H
	for i in 0..<len(native_cursor_surfaces) {
		surface:=native_cursor_surfaces[i]
		if surface==nil {continue}
		w,h:=i32(max(1,int(f32(surface.w)*scale))),i32(max(1,int(f32(surface.h)*scale)))
		scaled:=sdl.ScaleSurface(surface,w,h,.LINEAR)
		if scaled==nil {continue}
		hot_x,hot_y:=native_cursor_hotspot(i)
		native_cursors[i]=sdl.CreateColorCursor(scaled,i32(f32(hot_x)*scale),i32(f32(hot_y)*scale))
		sdl.DestroySurface(scaled)
	}
	set_native_cursor(native_cursor_state)
}

destroy_native_cursor :: proc() {
	if sdl.GetCursor()!=nil {_=sdl.SetCursor(sdl.GetDefaultCursor())}
	for i in 0..<len(native_cursors) {
		if native_cursors[i]!=nil {sdl.DestroyCursor(native_cursors[i]);native_cursors[i]=nil}
		if native_cursor_surfaces[i]!=nil {sdl.DestroySurface(native_cursor_surfaces[i]);native_cursor_surfaces[i]=nil}
	}
}

destroy_pixel_ratio_canvas :: proc() {
	if pixel_ratio_canvas!=nil {sdl.DestroyTexture(pixel_ratio_canvas);pixel_ratio_canvas=nil}
}

native_cursor_hotspot :: proc(index: int) -> (x,y: int) {
	switch index {
	case 0,1: return 32,0
	case 2,3,4,6,7: return 80,80
	case 5: return 60,60
	case 8: return 80,15
	case 9: return 134,22
	case 10: return 150,76
	case 11: return 134,130
	case 12: return 80,138
	case 13: return 25,130
	case 14: return 20,76
	case 15: return 25,22
	}
	return 0,0
}

set_native_cursor :: proc(index: int) {
	if server_worker_mode {return}
	native_cursor_state=clamp(index,0,15)
	if mouse_size<=0 {_=sdl.HideCursor();return}
	if native_cursors[native_cursor_state]!=nil {
		_=sdl.SetCursor(native_cursors[native_cursor_state])
		_=sdl.ShowCursor()
	}
}

begin_application_frame :: proc(r: ^sdl.Renderer) -> bool {
	if non_square_pixels && pixel_ratio_canvas!=nil && sdl.SetRenderTarget(r,pixel_ratio_canvas) {return true}
	return false
}

present_application_frame :: proc(r: ^sdl.Renderer, offscreen: bool) {
	if offscreen {
		_=sdl.SetRenderTarget(r,nil)
		set_color(r,0,0,0);_=sdl.RenderClear(r)
		dst:=sdl.FRect{-128,0,1536,WINDOW_H}
		_=sdl.RenderTexture(r,pixel_ratio_canvas,nil,&dst)
	}
	_=sdl.RenderPresent(r)
}

options_set_slider :: proc(row: int,x: f32) {
	bar:=options_slider_rect(row)
	value:=clamp((x-bar.x)/bar.w,0,1)
	switch row {
	case 0: game_speed=1+int(value*5+0.5);simulation_accumulator=0;game_tick_phase=0
	case 1:
		music_volume=f32(int(value*100+0.5))/100
		if music_track!=nil {_=mix.SetTrackGain(music_track,0 if music_muted else music_volume)}
	case 2: sfx_volume=f32(int(value*100+0.5))/100
	case 6: mouse_scroll_speed=int(value*6+0.5)
	case 7: keyboard_scroll_speed=int(value*6+0.5)
	case 8:
		new_size:=15+int(value*85+0.5)
		if new_size!=mouse_size {mouse_size=new_size;apply_native_cursor_size()}
	case 15: if ui_scale_mode==1 {ui_scale_fixed=2+int(value*7+0.5)}
	}
}

options_menu_drag :: proc(x: f32) {
	if options_slider_drag>=0 && !options_disabled(options_slider_drag) {options_set_slider(options_slider_drag,x)}
}

options_display_label :: proc() -> string {
	if game_window==nil {return fmt.tprintf("Display %d",display_screen_index+1)}
	name:=sdl.GetDisplayName(sdl.GetDisplayForWindow(game_window))
	if name!=nil {return string(name)}
	return fmt.tprintf("Display %d",display_screen_index+1)
}

custom_ui_label :: proc(key,fallback: string) -> string {
	if label,ok:=campaign_texts[key];ok && label!="" {return label}
	return fallback
}

// Order follows the original executable's custom map list: Town, Any, the
// three random biomes, then the seven fixed maps for each biome.
custom_map_names: [26]string = {
	"set_map_town","set_map_any",
	"custom_map_forest_random","custom_map_swamp_random","custom_map_dungeon_random",
	"custom_map_forest_1","custom_map_forest_2","custom_map_forest_3","custom_map_forest_4","custom_map_forest_5","custom_map_forest_6","custom_map_forest_7",
	"custom_map_swamp_1","custom_map_swamp_2","custom_map_swamp_3","custom_map_swamp_4","custom_map_swamp_5","custom_map_swamp_6","custom_map_swamp_7",
	"custom_map_dungeon_1","custom_map_dungeon_2","custom_map_dungeon_3","custom_map_dungeon_4","custom_map_dungeon_5","custom_map_dungeon_6","custom_map_dungeon_7",
}
custom_map_index: int
custom_map_rng_state: u32
custom_map_rng_seeded: bool
custom_map_selection_pending: bool

custom_map_random15 :: proc() -> int {
	if !custom_map_rng_seeded {
		custom_map_rng_state=u32(time.to_unix_seconds(time.now()))
		custom_map_rng_seeded=true
	}
	// Matches FUN_004e5a30: the original map selector uses this 32-bit LCG
	// and takes bits 16..30 for each random map choice.
	custom_map_rng_state=custom_map_rng_state*0x015a4e35+1
	return int((custom_map_rng_state>>16)&0x7fff)
}

custom_map_label :: proc(index: int) -> string {
	key:=custom_map_names[clamp(index,0,25)]
	if label,ok:=campaign_texts[key];ok && label!="" {return label}
	return key
}

custom_map_path_for_index :: proc(index: int) -> string {
	// 004e5d80 seeds once at the start of each new single-player game.
	custom_map_rng_seeded=false
	custom_map_selection_pending=true
	if index>=5 && index<26 {
		map_index:=index-5
		terrain:="f" if map_index<7 else "s" if map_index<14 else "d"
		return fmt.tprintf("%smaps/one_%s%02d.bin",DATA_DIR,terrain,map_index%7+1)
	}
	map_group:=0
	if index==0 {map_group=custom_map_random15()%2}
	else if index==1 {map_group=custom_map_random15()%3}
	else {map_group=clamp(index-2,0,2)}
	map_number:=custom_map_random15()%7+1
	terrain:="f" if map_group==0 else "s" if map_group==1 else "d"
	return fmt.tprintf("%smaps/one_%s%02d.bin",DATA_DIR,terrain,map_number)
}

custom_map_choice_for_path :: proc(path: string) -> int {
	for index in 5..<26 {
		map_index:=index-5
		terrain:="f" if map_index<7 else "s" if map_index<14 else "d"
		if strings.has_suffix(path,fmt.tprintf("/one_%s%02d.bin",terrain,map_index%7+1)) {return index}
	}
	return -1
}

draw_faction_menu :: proc(r: ^sdl.Renderer) {
	set_color(r,12,18,29);_ = sdl.RenderClear(r)
	draw_frontend_background(r,frontend_background)
	frontend_title(r,custom_ui_label("oneplay_title","Choose Campaign"))
	human_hover:=ui_mouse_x>=210 && ui_mouse_x<560 && ui_mouse_y>=155 && ui_mouse_y<505
	orc_hover:=ui_mouse_x>=720 && ui_mouse_x<1070 && ui_mouse_y>=155 && ui_mouse_y<505
	draw_atlas_sprite(r,frontend_sprites,"factionlogo_human_hovered" if human_hover else "factionlogo_human",210,155,350,350)
	draw_atlas_sprite(r,frontend_sprites,"factionlogo_orc_hovered" if orc_hover else "factionlogo_orc",720,155,350,350)
	ui_button(r,240,550,290,50,custom_ui_label("oneplay_human","Human Campaign"))
	ui_button(r,750,550,290,50,custom_ui_label("oneplay_orc","Orc Campaign"))
	ui_button(r,510,670,260,40,custom_ui_label("oneplay_cancel","Cancel"))
}
