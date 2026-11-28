package warcraft1

import "core:encoding/json"
import "core:os"
import "core:fmt"
import "core:strings"

Save_Game :: struct {
 width,height: int,
	version: int,
	next_entity_id: u32,
	race,mission: int,
	gold,wood: int,
	units: [dynamic]Unit,
	buildings: [dynamic]Building,
	mines: [dynamic]Mine,
	projectiles: [dynamic]Projectile,
	tiles,flags: []u16,
	native_unit_grid_flags: []bool,
	native_unit_grid_owner: []u16,
	native_occupancy_owner_kind: []u8,
	explored,roads: []bool,
	native_fog_overlay: []u16,
	walls: []f32,
	camera_x,camera_y,elapsed: f32,
	weapon,armor,ranged,result: int,
	combat_random_state: u32,
	native_game_random_state: u32,
	native_sound_random_state: u32,
	wind_x,wind_y: int,
	team_gold,team_wood: [OWNER_CAPACITY]int,
	team_gold_harvested,team_wood_harvested,team_score: [OWNER_CAPACITY]int,
	native_score_pool,native_score_cap: int,
	native_score_units_lost,native_score_buildings_lost: [OWNER_CAPACITY]int,
	ai_clock: f32,
	spell_researched: [6]bool,
	mounted,speed,tick_phase: int,
	campaign_check_ticks: int,
	depot_ids: [OWNER_CAPACITY]u32,
	depot_anchors: [OWNER_CAPACITY][2]int,
	ai_tree_search_start,ai_tree_search_end,ai_base_anchor: [OWNER_CAPACITY][2]int,
	custom_game: bool,
	custom_map_choice,custom_enemy_race: int,
    custom_map_path: string,
	custom_army: [7]int,
	scenario: Scenario,
	ai_route_words: [dynamic]u16,
	ai_focus: Native_AI_Focus,
	ai_recruit_threshold,ai_recruit_interval,ai_recruit_departures,ai_recruit_limit: u16,
}
Preferences :: struct {
	version: int,
	unlocked: [2]int,
	master_volume: f32,
	music_muted: bool,
	speed: int,
	music_volume: f32,
	sfx_volume: f32,
	music_classic: bool,
 graphics_classic: bool,
	mouse_scroll_speed,keyboard_scroll_speed: int,
	healthbar_mode: int,
	healthbar_above: bool,
	resourcebar_alignment: int,
	mouse_size: int,
	mouse_trapped,window_fullscreen,hide_objectives: bool,
	ui_scale_mode,ui_scale_fixed: int,
	use_window_aspect: bool,
	non_square_pixels: bool,
	display_screen_index: int,
	qwerty_hotkeys: bool,
}

save_preferences :: proc() {
	p:=Preferences{version=10,graphics_classic=graphics_classic,unlocked=campaign_unlocked,master_volume=master_volume,music_muted=music_muted,speed=game_speed,music_volume=music_volume,sfx_volume=sfx_volume,music_classic=music_classic,mouse_scroll_speed=mouse_scroll_speed,keyboard_scroll_speed=keyboard_scroll_speed,healthbar_mode=healthbar_mode,healthbar_above=healthbar_above,resourcebar_alignment=resourcebar_alignment,mouse_size=mouse_size,mouse_trapped=mouse_trapped,window_fullscreen=window_fullscreen,hide_objectives=hide_objectives,ui_scale_mode=ui_scale_mode,ui_scale_fixed=ui_scale_fixed,use_window_aspect=use_window_aspect,non_square_pixels=non_square_pixels,display_screen_index=display_screen_index,qwerty_hotkeys=qwerty_hotkeys}
	data,err:=json.marshal(p)
	if err!=nil {return};defer delete(data)
	_ = write_save_file("preferences.json",data)
}

load_preferences :: proc() -> bool {
	// Supported installations are Remastered. Fresh/older preferences default
	// to HD graphics and Remastered music; explicit saved choices override them.
	graphics_classic=false
	music_classic=false
	data,err:=os.read_entire_file("preferences.json",context.allocator)
	if err!=nil {return false};defer delete(data)
	p:Preferences
	if json.unmarshal(data,&p)!=nil || (p.version<1 || p.version>10) {return false}
	for value,i in p.unlocked {campaign_unlocked[i]=clamp(value,1,12)}
	if p.master_volume>=0 && p.master_volume<=1 {master_volume=p.master_volume}
	music_muted=p.music_muted
	if p.version>=2 && p.speed>=0 && p.speed<=6 {game_speed=p.speed}
	if p.version>=3 {
		if p.music_volume>=0 && p.music_volume<=1 {music_volume=p.music_volume}
		if p.sfx_volume>=0 && p.sfx_volume<=1 {sfx_volume=p.sfx_volume}
	}
	if p.version>=4 {music_classic=p.music_classic}
	if p.version>=10 {qwerty_hotkeys=p.qwerty_hotkeys}
	if p.version>=5 {
		mouse_scroll_speed=clamp(p.mouse_scroll_speed,0,6)
		keyboard_scroll_speed=clamp(p.keyboard_scroll_speed,0,6)
		healthbar_mode=clamp(p.healthbar_mode,0,2)
		healthbar_above=p.healthbar_above
		resourcebar_alignment=clamp(p.resourcebar_alignment,0,2)
		mouse_size=clamp(p.mouse_size,15,100)
		mouse_trapped=p.mouse_trapped
		window_fullscreen=p.window_fullscreen
		hide_objectives=p.hide_objectives
	}
	if p.version>=6 {
		ui_scale_mode=clamp(p.ui_scale_mode,0,2)
		ui_scale_fixed=clamp(p.ui_scale_fixed,2,9)
		use_window_aspect=p.use_window_aspect
	}
	if p.version>=7 {display_screen_index=max(0,p.display_screen_index)}
	if p.version>=8 {non_square_pixels=p.non_square_pixels}
 if p.version>=9 {graphics_classic=p.graphics_classic}
	return true
}

validate_save :: proc(s: Save_Game) -> bool {
 width,height:=64,64
 if s.version>=71 {width,height=s.width,s.height}
 if !valid_map_dimensions(width,height) || !s.custom_game && width!=64 {return false}
 cells:=width*height
 if len(s.tiles)!=cells || len(s.flags)!=cells || len(s.explored)!=cells || len(s.roads)!=cells || len(s.walls)!=cells {return false}
 if s.version>=58 && len(s.native_fog_overlay)!=cells {return false}
 if s.version>=62 && (len(s.native_unit_grid_flags)!=cells || len(s.native_unit_grid_owner)!=cells || len(s.native_occupancy_owner_kind)!=cells) {return false}
 // Validate against the saved map, independent of whichever mission is open.
 old_width,old_height:=MAP_W,MAP_H;MAP_W,MAP_H=width,height;defer {MAP_W,MAP_H=old_width,old_height}
 if s.custom_game {saved_scenario:=s.scenario;sw,sh:=scenario_dimensions(&saved_scenario);if sw!=width || sh!=height {return false}}

	if s.version<2 || s.version>71 || s.race<0 || s.race>1 || s.mission<1 || s.gold<0 || s.wood<0 || s.gold>100000000 || s.wood>100000000 {return false}
	if s.version>=58 {
		for state in s.native_fog_overlay {
			low:=(state&0x1f);high:=(state>>8)&0x1f
			if low>10 || high>10 || (state&0x00e0)!=0 || (state&0xe000)!=0 {return false}
		}
	}
	if s.version>=59 {
		for unit in s.units {if unit.native_fog_dispatch_flags&~u16(0x0120)!=0 {return false}}
	}
	if s.version>=60 {
		for building in s.buildings {if building.native_fog_dispatch_flags&~u16(0x0120)!=0 {return false}}
	}
	if s.version>=61 {
		for owner in s.native_unit_grid_owner {if owner>200 {return false}}
	}
	if s.version>=62 {
		for kind in s.native_occupancy_owner_kind {if kind>NATIVE_OCCUPANT_MINE {return false}}
	}
	if s.version>=64 {
		for unit in s.units {if unit.native_status_flags&~(NATIVE_WORKER_TARGET_MASK|u16(0x4000))!=0 {return false}}
	}
	if s.custom_game {
		if s.version<30 || s.mission>26 || s.custom_enemy_race<0 || s.custom_enemy_race>1 {return false}
        if s.version>=70 && s.custom_map_path!="" {
            if s.mission!=1 || len(s.custom_map_path)>4096 || !strings.has_suffix(strings.to_lower(s.custom_map_path,context.temp_allocator),".wcamap") {return false}
        } else if s.custom_map_choice<5 || s.custom_map_choice>=26 {return false}
		for value in s.custom_army {if value<0 || value>7 {return false}}
		if !saved_scenario_valid(s.scenario,s.race,s.mission) {return false}
	} else if s.mission>12 {return false}
	if s.version>=33 {
		if !(s.ai_focus.clock>=0 && s.ai_focus.clock<=ANIMATION_TICK) || s.ai_focus.anchor.x< -1 || s.ai_focus.anchor.x>=MAP_W || s.ai_focus.anchor.y< -1 || s.ai_focus.anchor.y>=MAP_H {return false}
	}
	if len(s.ai_route_words)>32768 {return false}
	if s.version>=32 {for u in s.units {
		if u.native_ai_route!=0 && (int(u.native_ai_route&0x3fff)+2>=len(s.ai_route_words) || u.native_ai_anchor.x<0 || u.native_ai_anchor.x>=MAP_W || u.native_ai_anchor.y<0 || u.native_ai_anchor.y>=MAP_H) {return false}
	}}
	if s.campaign_check_ticks<0 || s.campaign_check_ticks>=160 {return false}
	if s.version>=29 {
		for team in 0..<5 {
			for axis in 0..<2 {
				if s.ai_tree_search_start[team][axis]<-1 || s.ai_tree_search_start[team][axis]>=MAP_W || s.ai_tree_search_end[team][axis]<-1 || s.ai_tree_search_end[team][axis]>=MAP_W || s.ai_base_anchor[team][axis]<0 || s.ai_base_anchor[team][axis]>=MAP_W {return false}
			}
		}
	}
	if s.mounted<0 || s.mounted>2 || s.speed<0 || s.speed>6 || s.tick_phase<0 || s.tick_phase>1 {return false}
    if s.version>=36 {
        occupied: [200]bool
        for unit in s.units {
			if unit.native_startup_delay>7 || !(unit.native_startup_clock>=0 && unit.native_startup_clock<=ANIMATION_TICK) {return false}
            if unit.native_slot>200 {return false}
            if unit.native_ai_reserved && (native_unit_alive(unit) || unit.death_phase!=3 || unit.native_release_pending || unit.death_script.active || !unit.native_ai_rebuild) {return false}
            if unit.native_release_pending && (native_unit_alive(unit) || unit.death_phase!=3 || !unit.death_script.active) {return false}
            if !(unit.native_ai_reserve_clock>=0 && unit.native_ai_reserve_clock<=ANIMATION_TICK) {return false}
            if !native_unit_alive(unit) && unit.death_phase>=3 && !unit.native_release_pending && !unit.native_ai_reserved {continue}
            if unit.native_slot==0 || occupied[int(unit.native_slot)-1] {return false}
            occupied[int(unit.native_slot)-1]=true
        }
        for building in s.buildings {
			if building.native_startup_delay>7 || !(building.native_startup_clock>=0 && building.native_startup_clock<=ANIMATION_TICK) {return false}
            if building.native_slot>200 {return false}
            if building.native_ai_reserved && (building.health>0 || building.death.phase!=2 || building.death.release_pending || !building.native_ai_rebuild) {return false}
            if building.native_ai_reserve_timer>255 || !(building.native_ai_reserve_clock>=0 && building.native_ai_reserve_clock<=ANIMATION_TICK) {return false}
            if building.health<=0 && building.death.phase>=2 && !building.death.release_pending && !building.native_ai_reserved {continue}
            if building.native_slot==0 || occupied[int(building.native_slot)-1] {return false}
            occupied[int(building.native_slot)-1]=true
        }
        for mine in s.mines {
			if mine.native_startup_delay>7 || !(mine.native_startup_clock>=0 && mine.native_startup_clock<=ANIMATION_TICK) {return false}
            if mine.native_slot>200 {return false}
            if mine.gold<=0 && mine.death.phase>=2 && !mine.death.release_pending {continue}
            if mine.native_slot==0 || occupied[int(mine.native_slot)-1] {return false}
            occupied[int(mine.native_slot)-1]=true
        }
    }
	if len(s.units)>4096 || len(s.buildings)>4096 || len(s.mines)>1024 {return false}
	if s.version>=9 {
		if s.next_entity_id==0 {return false}
		seen_ids:=make(map[u32]bool,context.temp_allocator)
		defer delete(seen_ids)
		for u in s.units {
			if u.entity_id==0 || u.entity_id>=s.next_entity_id || seen_ids[u.entity_id] {return false}
			seen_ids[u.entity_id]=true
		}
		for b in s.buildings {
			if b.entity_id==0 || b.entity_id>=s.next_entity_id || seen_ids[b.entity_id] {return false}
			seen_ids[b.entity_id]=true
		}
		if s.version>=56 {for mine in s.mines {
			if mine.entity_id==0 || mine.entity_id>=s.next_entity_id || seen_ids[mine.entity_id] {return false}
			seen_ids[mine.entity_id]=true
		}}
	}
	if s.version>=17 {
		for id,team in s.depot_ids {
			anchor:=s.depot_anchors[team]
			if !native_inside(anchor) {return false}
			if id==0 {continue}
			found:=false
			for b in s.buildings {if b.entity_id==id && b.team==u8(team) && b.health>0 && !b.constructing && is_resource_depot(b.kind) && anchor.x==int(b.x) && anchor.y==int(b.y) {found=true;break}}
			if !found {return false}
		}
	}
	contained_buildings:=make(map[int]bool,context.temp_allocator)
	defer delete(contained_buildings)
	pending_walls:=make(map[int]bool,context.temp_allocator)
	defer delete(pending_walls)
	for u in s.units {
		if u.native_zero_health_active && (s.version<66 || u.health!=0 || u.mana!=0 && u.kind!=28 || u.death_phase!=0 || u.kind<0 || u.kind>=32 || ORIGINAL_DECAY_TICKS[u.kind]==0 || u.death_hidden || u.native_ai_reserved || u.native_release_pending) {return false}
		wall:=u.wall_construction
		if !native_production_valid(wall.counter) || !(wall.clock>=0 && wall.clock<=ANIMATION_TICK) {return false}
		if wall.counter.active {
			if !is_worker(u) || !native_unit_alive(u) || unit_is_contained(u) || u.entry.phase!=0 || wall.cell<0 || wall.cell>=MAP_W*MAP_H || wall.counter.limit!=int(ORIGINAL_BUILD_TICKS[53]) {return false}
			if s.flags[wall.cell]&0x10==0 || s.walls[wall.cell]>0 || pending_walls[wall.cell] {return false}
			pending_walls[wall.cell]=true
		}
		if s.version>=24 {
			if u.ground_cell<0 || u.ground_cell>=MAP_W*MAP_H {return false}
			if native_unit_alive(u) {
				expected:=navigation_cell(u.x,u.y)
				if u.motion.active {expected=navigation_cell(u.next_x,u.next_y)}
				if u.order_transition.active {expected=navigation_cell(u.order_transition.goal.x,u.order_transition.goal.y)}
				if u.entry.phase==2 {expected=native_cell(u.entry.goal)}
				if u.ground_cell!=expected {return false}
			}
		}
		spell:=u.native_ai_spell
        if spell.order!=0 {
            if spell.order<17 || spell.order>27 || u.kind<10 || u.kind>13 || !native_unit_alive(u) || spell.point.x< -2 || spell.point.x>65 || spell.point.y< -2 || spell.point.y>65 {return false}
            if !native_ai_spell_order_valid(u.kind,spell.order) {return false}
            targeted:=spell.order==17 || spell.order==19 || spell.order==21
            if targeted {
                found:=false
                for target in s.units {if target.entity_id==spell.target_id {found=true;break}}
                if !found && spell.order==17 {for target in s.buildings {if target.entity_id==spell.target_id && target.kind>=32 && target.kind<=50 {found=true;break}}}
                if !found && spell.order==17 {for target in s.mines {if target.entity_id==spell.target_id {found=true;break}}}
                if spell.target_id==0 || !found {return false}
            } else if spell.target_id!=0 {return false}
        }
        if !(spell.clock>=0 && spell.clock<=ANIMATION_TICK) || spell.script.wait<0 || spell.script.wait>255 || spell.script.frame<0 || spell.script.frame>255 || (spell.script.active && (spell.order==0 || spell.script.pc<0 || spell.script.pc>=len(animation_script))) {return false}
        if u.native_ai_flags&~u16(0x1f)!=0 || !(u.native_idle_clock>=0 && u.native_idle_clock<=ANIMATION_TICK) || u.native_idle_script.wait<0 || u.native_idle_script.wait>255 || u.native_idle_script.frame<0 || u.native_idle_script.frame>255 || (u.native_idle_script.active && (u.native_idle_script.pc<0 || u.native_idle_script.pc>=len(animation_script))) {return false}
		if !native_order_transition_valid(u,len(s.units),len(s.buildings)) {return false}
        held:=u.order_transition.spell
        if held.order!=0 {
            targeted:=held.order==17 || held.order==19 || held.order==21
            if targeted {
                found:=false
                for target in s.units {if target.entity_id==held.target_id {found=true;break}}
                if !found && held.order==17 {for target in s.buildings {if target.entity_id==held.target_id && target.kind>=32 && target.kind<=50 {found=true;break}}}
                if !found && held.order==17 {for target in s.mines {if target.entity_id==held.target_id {found=true;break}}}
                if held.target_id==0 || !found {return false}
            } else if held.target_id!=0 {return false}
        }
		if !native_attack_sound_valid(u.kind,u.attack_sound) || !native_attack_sound_valid(u.kind,u.order_transition.sound) {return false}
		if !native_worker_entry_valid(u,s.buildings[:],s.mines[:]) {return false}
		if u.native_ground_detached && !is_worker(u) {return false}
		if s.version>=47 && u.entry.phase==2 && !u.native_ground_detached {return false}
		if !(u.harvest_clock>=0 && u.harvest_clock<=ANIMATION_TICK) || u.harvest_ticks<0 || u.harvest_ticks>(51 if s.version>=45 else 50) || (u.harvest_sound!=0 && (u.harvest_sound<28 || u.harvest_sound>31)) {return false}
		if u.harvest_script.wait<0 || u.harvest_script.wait>255 || u.harvest_script.frame<0 || u.harvest_script.frame>255 || (u.harvest_script.active && (!is_worker(u) || !u.gathering || u.gather_index<0 || u.carried_wood>0 || u.harvest_script.pc<0 || u.harvest_script.pc>=len(animation_script))) {return false}
		if !(u.resource_clock>=0 && u.resource_clock<=ANIMATION_TICK) || u.resource_script.wait<0 || u.resource_script.wait>255 || u.resource_script.frame<0 || u.resource_script.frame>255 {return false}
		if u.resource_inside {
			if !is_worker(u) || !native_unit_alive(u) || u.construction_inside || u.selected || (!u.mining && !u.gathering && !u.resource_deposit) || !u.resource_script.active || u.resource_script.pc<0 || u.resource_script.pc>=len(animation_script) {return false}
			if u.resource_deposit {
				if u.resource_target<0 || u.resource_target>=len(s.buildings) {return false}
				b:=s.buildings[u.resource_target]
				if b.health<=0 || b.constructing || b.team!=u.team || (b.kind!=40 && b.kind!=41 && b.kind!=48 && b.kind!=49) || u.x!=b.x || u.y!=b.y || u.carried_gold!=0 || u.carried_wood!=0 {return false}
			} else {
				if u.resource_target<0 || u.resource_target>=len(s.mines) || !u.mining || u.carried_gold!=100 || u.carried_wood!=0 {return false}
				m:=s.mines[u.resource_target];if u.x!=m.x || u.y!=m.y {return false}
			}
		}
		if u.death_hidden && native_unit_alive(u) {return false}
		if u.death_phase<0 || u.death_phase>3 || !(u.death_script_clock>=0 && u.death_script_clock<=ANIMATION_TICK) || (u.death_script.active && (native_unit_alive(u) || u.death_phase<1 || u.death_phase>2 && !u.native_release_pending || u.death_script.pc<0 || u.death_script.pc>=len(animation_script))) || u.death_script.wait<0 || u.death_script.wait>255 || u.death_script.frame<0 || u.death_script.frame>255 {return false}
		if !(u.repair_clock>=0 && u.repair_clock<=ANIMATION_TICK) || (u.repair_script.active && (u.repair_target<0 || u.repair_script.pc<0 || u.repair_script.pc>=len(animation_script))) || u.repair_script.wait<0 || u.repair_script.wait>255 || u.repair_script.frame<0 || u.repair_script.frame>255 {return false}
		if !native_worker_arrival_valid(u,len(s.buildings),len(s.mines)) {return false}
		if !native_worker_memory_valid(u.native_worker_memory,len(s.mines)) {return false}
		if u.native_worker_return.active && (!is_worker(u) || !native_unit_alive(u) || !native_inside(u.native_worker_return.point) || u.native_worker_return.depot_id>=s.next_entity_id || u.carried_gold==0 && u.carried_wood==0) {return false}
		if s.version>=6 {
			if u.native_sound_id!=0 {
				expected:=native_unit_sound_id(u.kind,0)
				if expected==35 {if u.native_sound_id<35 || u.native_sound_id>37 {return false}} else if u.native_sound_id!=expected {return false}
			}
		}
		if !(u.mana_clock>=0 && u.mana_clock<=ANIMATION_TICK) || u.mana_ticks<0 || u.mana_ticks>60 || (s.version>=4 && u.kind>=10 && u.kind<=14 && u.mana_ticks==0) {return false}
		if !(u.attack_clock>=0 && u.attack_clock<=ANIMATION_TICK) || (u.attack_script.active && (u.attack_script.pc<0 || u.attack_script.pc>=len(animation_script))) || u.attack_script.wait<0 || u.attack_script.wait>255 || u.attack_script.frame<0 || u.attack_script.frame>255 {return false}
		if !(u.motion_clock>=0 && u.motion_clock<=ANIMATION_TICK) || (u.motion.active && (u.motion.pc<0 || u.motion.pc>=len(animation_script))) || u.motion.wait<0 || u.motion.wait>255 || u.motion.frame<0 || u.motion.frame>255 {return false}
		if u.native_path_cursor<0 || u.native_path_cursor>20 || u.native_path_goal<0 || u.native_path_goal>=MAP_W*MAP_H || u.native_path_expected<0 || u.native_path_expected>=MAP_W*MAP_H {return false}
		if u.native_collision_failures>15 {return false}
		if !(u.native_collision_clock>=0 && u.native_collision_clock<=ANIMATION_TICK) || u.native_collision_script.wait<0 || u.native_collision_script.wait>255 || u.native_collision_script.frame<0 || u.native_collision_script.frame>255 {return false}
		if u.native_collision_script.active && (!native_unit_alive(u) || u.native_collision_script.pc<0 || u.native_collision_script.pc>=len(animation_script) || u.motion.active || u.order_transition.active) {return false}
		if u.native_callback_order==1 && native_unit_alive(u) {return false}
		if s.version>=28 && (!(u.native_alert_seconds>=0 && u.native_alert_seconds<=4000*ANIMATION_TICK) || (u.native_callback_order!=0 && u.native_callback_order!=1 && u.native_callback_order!=2 && u.native_callback_order!=3 && u.native_callback_order!=6 && u.native_callback_order!=7 && u.native_callback_order!=8 && u.native_callback_order!=9 && u.native_callback_order!=12 && u.native_callback_order!=13 && u.native_callback_order!=10 && u.native_callback_order!=11 && u.native_callback_order!=14 && !native_ai_spell_order_valid(u.kind,u.native_callback_order)) || u.native_callback_suborder>31) {return false}
		for direction in u.native_path {if direction>=8 && direction!=254 {return false}}
		if sprite_for_kind(u.kind)=="" || u.kind>=32 && u.kind<=51 {return false}
		if !(u.x>=0 && u.y>=0 && u.x<f32(MAP_W) && u.y<f32(MAP_H) && u.health>=0 && u.max_health>0 && u.health<=u.max_health && u.mana>=0 && u.mana<=255 && u.invisible_seconds>=0 && u.invulnerable_seconds>=0) || u.team>4 || u.kind<0 || u.kind>55 {return false}
		if u.repair_target < -1 || u.repair_target>=len(s.buildings) {return false}
		if u.construction_target < -1 || u.construction_target>=len(s.buildings) {return false}
		if u.construction_waiting && (!u.construction_inside || !u.resource_script.active || u.resource_script.pc<0 || u.resource_script.pc>=len(animation_script)) {return false}
		if u.construction_inside {
			if s.version>=68 && (!u.resource_script.active || u.resource_script.pc<0 || u.resource_script.pc>=len(animation_script)) {return false}
			if !native_unit_alive(u) || !is_worker(u) || u.construction_target<0 || u.selected || (!u.construction_waiting && contained_buildings[u.construction_target]) {return false}
			b:=s.buildings[u.construction_target]
			if b.health<=0 || (!b.constructing && !u.construction_waiting) || b.team!=u.team || u.x!=b.x || u.y!=b.y {return false}
			if !u.construction_waiting {contained_buildings[u.construction_target]=true}
		}
		if !(u.target_x>=0 && u.target_x<f32(MAP_W) && u.target_y>=0 && u.target_y<f32(MAP_H) && u.move_speed>0 && u.move_speed<=20 && u.death_clock>=0 && u.attack_wait>=0 && u.decay_clock>=0 && u.decay_clock<4 && u.attack_windup>=0 && u.attack_windup<=30) {return false}
		if u.order_target < -1 || u.order_target>=len(s.units) || u.building_target < -1 || u.building_target>=len(s.buildings) || u.wall_target < -1 || u.wall_target>=MAP_W*MAP_H {return false}
		if u.mine_index < -1 || u.mine_index>=len(s.mines) || u.gather_index < -1 || u.gather_index>=MAP_W*MAP_H {return false}
	}
	for b in s.buildings {
		if b.native_ai_timer<0 || b.native_ai_timer>65535 || !(b.native_ai_clock>=0 && b.native_ai_clock<=ANIMATION_TICK) || b.native_ai_idle.wait<0 || b.native_ai_idle.wait>255 || b.native_ai_idle.frame<0 || b.native_ai_idle.frame>255 || (b.native_ai_idle.active && (b.native_ai_idle.pc<0 || b.native_ai_idle.pc>=len(animation_script))) {return false}
		if s.version>=65 {
			wall:=b.wall_construction
			if !native_production_valid(wall.counter) || !(wall.clock>=0 && wall.clock<=ANIMATION_TICK) || wall.counter.active && !wall.active {return false}
			if wall.active {
				if (b.kind!=40 && b.kind!=41) || b.health<=0 || b.constructing || wall.cell<0 || wall.cell>=MAP_W*MAP_H || wall.counter.active && wall.counter.limit!=int(ORIGINAL_BUILD_TICKS[53]) {return false}
				if s.flags[wall.cell]&0x10==0 || s.walls[wall.cell]>0 || pending_walls[wall.cell] {return false}
				pending_walls[wall.cell]=true
			}
		}
		if !native_structure_death_valid(b.death,b.health>0) {return false}
		if !(b.x>=0 && b.y>=0 && b.x+f32(b.footprint)<=f32(MAP_W) && b.y+f32(building_height(b))<=f32(MAP_H) && b.health>=0 && b.max_health>0 && b.health<=b.max_health && b.queue_time>=0) || b.kind<32 || b.kind>49 || b.team>4 || b.footprint<1 || b.footprint>4 || len(b.queue)>5 {return false}
		if s.version>=12 {
			if !native_production_valid(b.training_counter) || !native_production_valid(b.research_counter) || b.build_wait<0 || b.build_wait>10 {return false}
			if s.version>=43 && !b.constructing {
				if b.build_progress< -32768 || b.build_progress>32767 {return false}
			} else if b.build_progress<0 || b.build_progress>int(ORIGINAL_BUILD_TICKS[b.kind])+1 {return false}
			if b.training_counter.cancel_requested && len(b.queue)==0 || b.research_counter.cancel_requested && b.research=="" {return false}
			if b.training_counter.active && (len(b.queue)==0 || b.queue[0]<0 || b.queue[0]>=14 || b.training_counter.limit!=int(ORIGINAL_BUILD_TICKS[b.queue[0]])) {return false}
			if b.research_counter.active && (b.research=="" || b.research_counter.limit!=research_counter_limit(b.research)) {return false}
		}
		for kind in b.queue {if kind<0 || kind>=14 {return false}}
		if b.constructing && !(b.build_duration>0 && b.build_remaining>=0 && b.build_remaining<=b.build_duration && b.builder>=-1 && b.builder<len(s.units)) {return false}
		if b.research!="" && (!is_research_action(b.research) || !(b.research_duration>0 && b.research_time>=0 && b.research_time<=b.research_duration) || b.research_cost<0) {return false}
	}
	for mine in s.mines {
		if s.version>=56 && mine.entity_id==0 {return false}
		alive:=mine.gold>0 if s.version<54 else native_mine_alive(mine)
		if !native_structure_death_valid(mine.death,alive) {return false}
		if !(mine.x>=0 && mine.y>=0 && mine.x<f32(MAP_W) && mine.y<f32(MAP_H)) || mine.team>4 || mine.gold<0 || mine.gold>100000000 {return false}
		if s.version>=54 && !(mine.health>=0 && mine.max_health>0 && mine.health<=mine.max_health) {return false}
	}
	if len(s.projectiles)>8192 {return false}
	active_projectiles:=0
	for p in s.projectiles {
		if !(p.x>=-8 && p.y>=-8 && p.x<=72 && p.y<=72 && p.target_x>=-8 && p.target_y>=-8 && p.target_x<=72 && p.target_y<=72 && p.damage>=0 && p.damage<=255 && (p.effect || p.speed>0) && p.splash>=0) || p.team>4 || p.kind<0 {return false}
		if s.version<5 {if p.kind>2 {return false}} else {
			if projectile_sprite(p.kind)=="" || p.source < -1 || p.source>=len(s.units) || p.direction<0 || p.direction>7 || !(p.native_clock>=0 && p.native_clock<=ANIMATION_TICK) {return false}
			if p.active {
				active_projectiles+=1
				if p.effect {if p.kind!=3 && p.kind!=4 && p.kind!=8 && p.kind!=9 {return false}} else if !p.native.initialized || !p.native.active {return false}
			}
			if p.effect {
				if (p.kind!=3 && p.kind!=4 && p.kind!=8 && p.kind!=9) || p.effect_hits<0 || p.effect_ticks<0 || p.effect_ticks>10000 {return false}
				if p.kind==3 && p.effect_hits>25 || p.kind==4 && p.effect_hits>255 {return false}
				if p.active && s.version>=8 && (!p.effect_animation.active || p.effect_animation.pc<0 || p.effect_animation.pc>=len(animation_script)) {return false}
			} else if p.native.initialized {
				n:=p.native
				if n.kind!=p.kind || n.state<0 || n.state>6 || n.flags<0 || n.flags>3 || n.damage<0 || n.damage>255 || n.x < -128 || n.x>MAP_W*16+128 || n.y < -128 || n.y>MAP_H*16+128 || n.target_x < -128 || n.target_x>MAP_W*16+128 || n.target_y < -128 || n.target_y>MAP_H*16+128 || n.distance<0 || n.distance>max(MAP_W,MAP_H)*32 || n.arc_step<0 || n.arc_step>255 {return false}
				if n.line.major<0 || n.line.major>max(MAP_W,MAP_H)*32 || n.line.minor<0 || n.line.minor>n.line.major || n.line.error<0 || n.line.error>max(MAP_W,MAP_H)*32 || n.animation.pc<0 || n.animation.pc>=len(animation_script) || n.animation.wait<0 || n.animation.wait>255 || n.animation.frame<0 || n.animation.frame>255 {return false}
			}
		}
		if p.target < -1 || p.target>=len(s.units) || p.building < -1 || p.building>=len(s.buildings) || p.wall < -1 || p.wall>=MAP_W*MAP_H {return false}
	}
	if active_projectiles>100 {return false}
	for health in s.walls {if !(health>=0 && health<=100) {return false}}
	for amount in s.team_gold {if amount<0 || amount>100000000 {return false}}
	for amount in s.team_wood {if amount<0 || amount>100000000 {return false}}
	if s.version>=49 {
		for amount in s.team_gold_harvested {if amount<0 || amount>100000000 {return false}}
		for amount in s.team_wood_harvested {if amount<0 || amount>100000000 {return false}}
		for amount in s.team_score {if amount<0 || amount>100000000 {return false}}
	}
	if s.version>=50 && (s.native_score_pool<0 || s.native_score_pool>30000 || s.native_score_cap<1 || s.native_score_cap>30000) {return false}
	if s.version>=52 {for amount in s.native_score_units_lost {if amount<0 || amount>1000000 {return false}};for amount in s.native_score_buildings_lost {if amount<0 || amount>1000000 {return false}}}
	if !(s.ai_clock>=0 && s.ai_clock<=5) || s.ranged<0 || s.ranged>2 {return false}
	if s.version>=63 {
		selection_ranks: [13]bool
		for unit in s.units {
			if unit.native_selection_order>12 {return false}
			if unit.native_selection_order>0 {
				if !unit.selected || selection_ranks[unit.native_selection_order] {return false}
				selection_ranks[unit.native_selection_order]=true
			}
		}
		for building in s.buildings {
			if building.native_selection_order>12 {return false}
			if building.native_selection_order>0 {
				if !building.selected || selection_ranks[building.native_selection_order] {return false}
				selection_ranks[building.native_selection_order]=true
			}
		}
		for mine in s.mines {
			if mine.native_selection_order>12 {return false}
			if mine.native_selection_order>0 {
				if !mine.selected || selection_ranks[mine.native_selection_order] {return false}
				selection_ranks[mine.native_selection_order]=true
			}
		}
	} else if s.version>=57 {
		// Versions 57 through 62 stored order only for units.
		selection_ranks: [13]bool
		for unit in s.units {
			if unit.native_selection_order>12 {return false}
			if unit.native_selection_order>0 {
				if !unit.selected || selection_ranks[unit.native_selection_order] {return false}
				selection_ranks[unit.native_selection_order]=true
			}
		}
	}
	if !(s.camera_x>=0 && s.camera_y>=0 && s.camera_x<f32(MAP_W)*TILE && s.camera_y<f32(MAP_H)*TILE) {return false}
	return s.elapsed>=0 && s.weapon>=0 && s.weapon<=2 && s.armor>=0 && s.armor<=2 && s.result>=-1 && s.result<=1 && s.wind_x>=-2 && s.wind_x<=2 && s.wind_y>=-2 && s.wind_y<=2
}

snapshot_cells :: proc(values: []$T) -> []T {
 out:=make([]T,len(values),context.temp_allocator);copy(out,values);return out
}
free_saved_cells :: proc(s: ^Save_Game) {
 delete(s.tiles);delete(s.flags);delete(s.explored);delete(s.roads);delete(s.walls)
 delete(s.native_unit_grid_flags);delete(s.native_unit_grid_owner);delete(s.native_occupancy_owner_kind);delete(s.native_fog_overlay)
}

snapshot_game :: proc() -> Save_Game {
	if !native_unit_grid_initialized {native_unit_grid_rebuild()}
s:=Save_Game{version=71,width=MAP_W,height=MAP_H,native_unit_grid_flags=snapshot_cells(native_unit_grid_flags[:MAP_W*MAP_H]),native_unit_grid_owner=snapshot_cells(native_unit_grid_owner[:MAP_W*MAP_H]),native_occupancy_owner_kind=snapshot_cells(native_occupancy_owner_kind[:MAP_W*MAP_H]),depot_ids=native_depot_ids,depot_anchors=native_depot_anchors,ai_tree_search_start=native_ai_tree_search_start,ai_tree_search_end=native_ai_tree_search_end,ai_base_anchor=native_ai_base_anchor,next_entity_id=next_entity_id,mounted=mounted_level,speed=game_speed,tick_phase=game_tick_phase,race=campaign_race,mission=campaign_number,gold=player_gold,wood=player_wood,units=units,buildings=buildings,mines=mines,projectiles=projectiles,tiles=snapshot_cells(terrain_tiles[:MAP_W*MAP_H]),flags=snapshot_cells(terrain_flags[:MAP_W*MAP_H]),explored=snapshot_cells(explored[:MAP_W*MAP_H]),native_fog_overlay=snapshot_cells(native_fog_overlay[:MAP_W*MAP_H]),roads=snapshot_cells(road_cells[:MAP_W*MAP_H]),walls=snapshot_cells(wall_health[:MAP_W*MAP_H]),camera_x=camera_x,camera_y=camera_y,elapsed=mission_elapsed,weapon=weapon_level,armor=armor_level,result=mission_result,combat_random_state=combat_random_state,native_game_random_state=native_game_random_state,native_sound_random_state=native_sound_random_state,wind_x=native_wind_x,wind_y=native_wind_y,team_gold=team_gold,team_wood=team_wood,team_gold_harvested=team_gold_harvested,team_wood_harvested=team_wood_harvested,team_score=team_score,native_score_pool=native_score_pool,native_score_cap=native_score_cap,native_score_units_lost=native_score_units_lost,native_score_buildings_lost=native_score_buildings_lost,ai_clock=ai_clock,ranged=ranged_level,spell_researched=spell_researched,campaign_check_ticks=campaign_check_ticks}
	s.ai_focus=native_ai_focus
	s.ai_route_words=current_scenario.ai_route_words
	s.ai_recruit_threshold,s.ai_recruit_interval,s.ai_recruit_departures,s.ai_recruit_limit=current_scenario.ai_recruit_threshold,current_scenario.ai_recruit_interval,current_scenario.ai_recruit_departures,current_scenario.ai_recruit_limit
	if custom_game_active {
		s.custom_game=true;s.custom_enemy_race=custom_enemy_race;s.custom_army=custom_army_counts
		s.custom_map_choice=custom_map_choice_for_path(custom_game_path)
        if s.custom_map_choice<0 && strings.has_suffix(strings.to_lower(custom_game_path,context.temp_allocator),".wcamap") {s.custom_map_path=custom_game_path}
		s.scenario=current_scenario
	}
	return s
}

saved_scenario_valid :: proc(s: Scenario,race,number: int) -> bool {
 scenario:=s;width,height:=scenario_dimensions(&scenario)
 if !valid_map_dimensions(width,height) {return false}
 if len(s.editor_tiles)!=0 && (len(s.editor_tiles)!=width*height || len(s.editor_flags)!=width*height) {return false}
 old_width,old_height:=MAP_W,MAP_H;MAP_W,MAP_H=width,height;defer {MAP_W,MAP_H=old_width,old_height}

	if s.race!=race || s.number!=number || len(s.entities)>200 || len(s.roads)>4096 || len(s.walls)>4096 || len(s.directive)>4096 {return false}
	era,layout,valid:=terrain_reference(s.terrain_index)
	defer delete(layout)
	if !valid || s.era!=era || s.layout!=layout {return false}
	for team in 0..<5 {
		if s.control_types[team]>2 || s.gold[team]<0 || s.gold[team]>100000000 || s.wood[team]<0 || s.wood[team]>100000000 {return false}
		for upgrade in 0..<10 {if s.upgrades[upgrade][team]>2 {return false}}
	}
	for e in s.entities {
		if !(e.x>=0 && e.y>=0 && e.x<f32(MAP_W) && e.y<f32(MAP_H)) || e.kind<0 || e.kind>55 || e.owner>4 || e.direction>7 || e.startup_delay>7 || e.gold<0 || e.gold>100000000 {return false}
	}
	line_lists:=[2][]Scenario_Line{s.roads[:],s.walls[:]}
	for lines in line_lists {for line in lines {
		if line.x1<0 || line.x1>=MAP_W || line.x2<0 || line.x2>=MAP_W || line.y1<0 || line.y1>=MAP_H || line.y2<0 || line.y2>=MAP_H || line.owner>4 {return false}
	}}
	return true
}

save_game :: proc() -> bool {
	if !game_started {message("Start a mission before saving");return false}
	s:=snapshot_game()
	if !validate_save(s) {message("Game state failed validation; save was not written");return false}
	data,err:=json.marshal(s)
	if err!=nil {message("Could not encode saved game");return false};defer delete(data)
	if !write_save_file("savegame.json",data) {message("Could not write saved game");return false}
	message("Game saved");return true
}

write_save_file :: proc(path: string, data: []u8) -> bool {
	// Write beside the destination before replacing it. An interrupted write
	// leaves the previous save intact. Windows rename uses MoveFileExW.
	temporary := fmt.tprintf("%s.tmp",path)
	if os.write_entire_file(temporary,data)!=nil { return false }
	return os.rename(temporary,path)==nil
}

load_game :: proc() -> bool {
	data,err:=os.read_entire_file("savegame.json",context.allocator)
	if err!=nil {message("No saved game found");campaign_error="No saved game found";return false}
	defer delete(data)
	if len(data)>16*1024*1024 {message("Saved game exceeds the allowed size");return false}
	s:Save_Game
 defer free_saved_cells(&s)
	if json.unmarshal(data,&s)!=nil {message("Saved game is invalid; current mission was preserved");return false}
	if s.version<8 {
		for &p in s.projectiles {
			if !p.effect || !p.active {continue}
			p.speed=1
			p.effect_animation=native_projectile_animation(p.kind,0)
			if p.kind==4 {p.effect_ticks=0;p.effect_hits=0;p.y=p.target_y-7.5}
		}
	}
	if !validate_save(s) {message("Saved game is invalid; current mission was preserved");return false}
	if s.custom_game {
		path:=s.custom_map_path if s.version>=70 && s.custom_map_path!="" else custom_map_path_for_index(s.custom_map_choice)
        if !open_mission(s.race,s.mission,path) {return false}
		periods:=current_scenario.ai_production_periods
		legacy_routes:=[dynamic]u16{}
		legacy_threshold,legacy_interval,legacy_departures,legacy_limit:=current_scenario.ai_recruit_threshold,current_scenario.ai_recruit_interval,current_scenario.ai_recruit_departures,current_scenario.ai_recruit_limit
		if s.version<32 {for word in current_scenario.ai_route_words {append(&legacy_routes,word)}}
		release_scenario(&current_scenario)
		current_scenario=s.scenario
        load_terrain(game_renderer)
		// Saves written before the native terrain resource key was retained
		// omitted the optional field; recover it from the validated terrain ID.
		if current_scenario.terrain_resource_id==0 {current_scenario.terrain_resource_id=terrain_resource_for_index(current_scenario.terrain_index)}
		if s.version<31 {current_scenario.ai_production_periods=periods}
		if s.version<32 {current_scenario.ai_route_words=legacy_routes;current_scenario.ai_recruit_threshold,current_scenario.ai_recruit_interval,current_scenario.ai_recruit_departures,current_scenario.ai_recruit_limit=legacy_threshold,legacy_interval,legacy_departures,legacy_limit}
		roads,walls=current_scenario.roads,current_scenario.walls
		delete(mission_objective);mission_objective=strings.clone(current_scenario.directive)
		custom_enemy_race,custom_army_counts=s.custom_enemy_race,s.custom_army
		custom_map_index=max(0,s.custom_map_choice)
		delete(custom_selected_user_map)
		custom_selected_user_map=strings.clone(s.custom_map_path) if s.version>=70 && s.custom_map_path!="" else ""
	} else if !open_mission(s.race,s.mission) {return false}
	if s.version>=32 {
		delete(current_scenario.ai_route_words);current_scenario.ai_route_words=s.ai_route_words
		current_scenario.ai_recruit_threshold,current_scenario.ai_recruit_interval,current_scenario.ai_recruit_departures,current_scenario.ai_recruit_limit=s.ai_recruit_threshold,s.ai_recruit_interval,s.ai_recruit_departures,s.ai_recruit_limit
	}
	for &b in buildings {delete(b.queue)}
	delete(units);delete(buildings);delete(mines);delete(projectiles)
	units,buildings,mines=s.units,s.buildings,s.mines
	// Target cursors and the replacement/sound-suppression bit are transient
	// callback state and are not restored by native save loading.
	native_worker_target_mode_latched=false
	for &unit in units {
		unit.native_status_flags&=~(NATIVE_WORKER_TARGET_MASK|u16(0x4000))
		unit.native_status_checkpoint_consumed=false
		if unit.native_command_profile>60 || unit.native_command_profile==0 && unit.kind!=0 {unit.native_command_profile=u8(clamp(unit.kind,0,60))}
	}
	if s.version<55 {
		// Older in-flight attack transitions did not retain the callback class.
		// Recover wall attacks exactly; ordinary attacks default to the common
		// order-8 checkpoint because the prior live order was already cleared.
		for &u in units {if u.order_transition.active && u.order_transition.attack {
			t:=&u.order_transition
			t.callback_order=7 if t.wall>=0 else 8
			t.callback_suborder=31
		}}
	}
	if s.version<54 {
		for &mine in mines {
			mine.max_health=original_max_health(50)
			mine.health=mine.max_health if mine.gold>0 && mine.death.phase==0 else 0
		}
	}
	if s.version>=33 {native_ai_focus=s.ai_focus} else {
		reset_native_ai_focus()
		for &u in units {if u.native_ai_route==0 {u.native_ai_anchor=unit_ground_point(u)}}
	}
	if s.version<31 {
		for &u in units {u.native_ai_flags=native_ai_initial_flags(u.kind,u.team);u.native_idle_script={};u.native_idle_clock=0}
	}
	projectiles=s.projectiles
	if s.version>=9 {
		next_entity_id=s.next_entity_id
	} else {
		next_entity_id=1
		for &u in units {u.entity_id=allocate_entity_id()}
		for &b in buildings {b.entity_id=allocate_entity_id()}
	}
	if s.version<56 {
		// Mines gained persistent entity identity so targeted Heal can retain
		// its native kind-50 primary across approach and save/load.
		for &mine in mines {mine.entity_id=allocate_entity_id()}
	}
	if s.version<36 {native_migrate_entity_slots()}
	if s.version<57 {for &u in units {u.native_selection_order=0}}
	if s.version<37 {native_ai_migrate_rebuild_metadata()}
	if s.version<38 {native_ai_migrate_unit_requests()}
	native_ai_correct_unit_rebuild_metadata()
	combat_random_state=s.combat_random_state
	native_game_random_state=1
	if s.version>=27 {native_game_random_state=s.native_game_random_state}
	native_wind_x,native_wind_y=s.wind_x,s.wind_y
	campaign_check_ticks=s.campaign_check_ticks
	native_sound_random_state=1
	if s.version>=6 {native_sound_random_state=s.native_sound_random_state}
	if s.version<5 {
		migration_seed:=combat_random_state
		legacy_kinds:=[3]int{2,1,0}
		for &p in projectiles {
			p.kind=legacy_kinds[p.kind];p.source=-1
			p.x+=0.5;p.y+=0.5
			if p.target>=0 {p.target_x+=0.5;p.target_y+=0.5}
			p.direction=int(direction_for(p.target_x-p.x,p.target_y-p.y))
			if p.active {p.native=native_projectile_begin(p.kind,{int(p.x*16),int(p.y*16)},{int(p.target_x*16),int(p.target_y*16)},int(p.damage),p.target>=0 || p.building>=0,&migration_seed)}
		}
	}
	team_gold,team_wood,ai_clock=s.team_gold,s.team_wood,s.ai_clock
	if s.version>=49 {team_gold_harvested,team_wood_harvested,team_score=s.team_gold_harvested,s.team_wood_harvested,s.team_score
	} else {
		team_gold_harvested={}
		team_wood_harvested={}
		reset_native_game_score()
	}
	reset_native_score_mission(s.mission)
	if s.version>=50 {native_score_pool,native_score_cap=s.native_score_pool,s.native_score_cap}
	if s.version>=52 {native_score_units_lost,native_score_buildings_lost=s.native_score_units_lost,s.native_score_buildings_lost
	} else {reset_native_score_stats()}
	native_score_enabled=true
	if s.version<51 {
		for &u in units {
			if u.death_phase==2 {u.team=4;u.native_score_registered=true
			} else {u.native_score_registered=native_score_is_unit_kind(u.kind) && u.team<5 && (native_unit_alive(u) || u.death_phase==1)}
		}
		for &b in buildings {b.native_score_registered=b.kind>=32 && b.kind<=50 && b.team<5 && (b.health>0 || b.death.phase==0)}
	}
	if s.version<53 {
		for &mine in mines {
			for entity in current_scenario.entities {
				if entity.kind==50 && entity.x==mine.x && entity.y==mine.y {mine.team=entity.owner;break}
			}
			mine.native_score_registered=mine.team<5 && native_mine_alive(mine)
		}
	}
	for i in 0..<len(units) {
		u:=&units[i]
		if s.version<68 && u.construction_inside && !u.resource_script.active {
			// Older active builders did not retain their contained callback script.
			u.resource_script=native_animation_begin(u.kind,2);u.resource_clock=0
			u.resource_script.wait=80 if u.construction_waiting else 255
		}
		if s.version<47 && u.entry.phase==2 {u.native_ground_detached=true}
		if s.version<46 && (u.carried_gold>0 || u.carried_wood>0) && (u.mining || u.gathering) && !u.resource_inside {
			depot_id:=s.depot_ids[u.team];point:=s.depot_anchors[u.team]
			if u.entry.phase!=0 && u.entry.kind==3 {b:=buildings[u.entry.target];depot_id=b.entity_id;point={int(b.x),int(b.y)}
			} else if u.native_worker_arrival.order==11 && u.native_worker_arrival.target>=0 {b:=buildings[u.native_worker_arrival.target];depot_id=b.entity_id;point={int(b.x),int(b.y)}}
			u.native_worker_return=Native_Worker_Return{active=true,depot_id=depot_id,point=point}
		}
		if s.version<45 && (u.carried_gold>0 || u.carried_wood>0 || u.resource_inside && u.resource_deposit) {
			// Older saves inferred this flag from job booleans. Preserve that
			// behavior where a remembered site can be reconstructed.
			if u.gathering && u.gather_index>=0 {u.native_worker_memory=Native_Worker_Memory{kind=1,point={u.gather_index%MAP_W,u.gather_index/MAP_W}}
			} else if u.mining && u.mine_index>=0 && u.mine_index<len(mines) && native_mine_alive(mines[u.mine_index]) {
				m:=mines[u.mine_index];u.native_worker_memory=Native_Worker_Memory{kind=2,point={int(m.x),int(m.y)},mine=u.mine_index}
			}
		}
		if s.version<25 && u.attack_script.active {u.attack_sound=u.native_sound_id}
		if s.version<24 {
			set_unit_ground_from_position(u)
			if u.motion.active {u.ground_cell=navigation_cell(u.next_x,u.next_y)}
			if u.order_transition.active {u.ground_cell=navigation_cell(u.order_transition.goal.x,u.order_transition.goal.y)}
			if u.entry.phase==2 {u.ground_cell=native_cell(u.entry.goal)}
		}
		delete(u.sprite_name);u.sprite_name=sprite_for_kind(u.kind)
		if s.version<14 && u.gathering && u.carried_wood==0 {u.harvest_ticks=clamp(int(u.gather_wait/2.5*50),0,50)}
		if s.version<11 && !native_unit_alive(u) {
			elapsed:=u.death_clock
			if elapsed>14 {u.death_phase=3} else {u.death_clock=0;advance_unit_death(u,elapsed)}
		}
		if s.version<6 {u.native_sound_id=0}
		if s.version<4 && u.kind>=10 && u.kind<=14 {u.mana_ticks=40;u.mana_clock=0;u.mana=f32(int(u.mana))}
	}
	if s.version>=6 {native_sound_random_state=s.native_sound_random_state}
	for &b in buildings {
		if s.version<16 && b.health<=0 {b.death.phase=2}
		if s.version<68 && b.constructing {
			if b.build_wait<=0 {b.build_wait=10}
			if !b.native_ai_idle.active {b.native_ai_idle=native_animation_begin(b.kind,2);b.native_ai_clock=0}
			progress:=min(255,b.build_progress*255/max(1,int(ORIGINAL_BUILD_TICKS[b.kind])))
			b.native_ai_idle.frame=0 if progress<85 else 1 if progress<170 else 2
		}
		delete(b.sprite_name);b.sprite_name=sprite_for_kind(b.kind)
		if s.version<12 {
			if len(b.queue)>0 {
				limit:=int(ORIGINAL_BUILD_TICKS[b.queue[0]])
				old_duration:=f32(limit*2+1)*ANIMATION_TICK
				b.training_counter=native_production_migrate(b.kind,limit,b.queue_time,old_duration)
				b.queue_time=native_production_elapsed(b.training_counter)
			}
			if b.research!="" {
				b.research_counter=native_production_migrate(b.kind,research_counter_limit(b.research),b.research_time,b.research_duration,2)
				b.research_duration=native_production_duration(b.kind,research_counter_limit(b.research),2)
				b.research_time=min(b.research_duration,native_production_elapsed(b.research_counter))
			}
			if b.constructing {
				ticks:=int(max(0,b.build_duration-b.build_remaining)/ANIMATION_TICK+0.0001)
				b.build_progress=min(int(ORIGINAL_BUILD_TICKS[b.kind]),ticks/10)
				b.build_wait=10-ticks%10
			}
		}
		if s.version<67 && b.research!="" {
			spell:=spell_research_index(b.research)
			if spell>=0 {b.research=SPELL_RESEARCH_ACTIONS[spell]}
			// Earlier saves used training state 5 for research order 16.
			// Retain counters, but resume at the correct idle-script entry;
			// the original checkpoint phase cannot be recovered from that script.
			if s.version>=12 && b.research_counter.active {b.research_counter.script=native_animation_begin(b.kind,2)}
			b.research_duration=native_production_duration(b.kind,research_counter_limit(b.research),2)
			b.research_time=min(b.research_time,b.research_duration)
		}
	}
	if s.version<16 {for &mine in mines {if mine.gold<=0 {mine.death.phase=2}}}
	if s.version>=17 {native_depot_ids,native_depot_anchors=s.depot_ids,s.depot_anchors} else {reset_native_depots()}
	if s.version>=29 {native_ai_tree_search_start,native_ai_tree_search_end,native_ai_base_anchor=s.ai_tree_search_start,s.ai_tree_search_end,s.ai_base_anchor} else {reset_native_ai_anchors()}
	ensure_native_building_fires()
	player_gold,player_wood=s.gold,s.wood
	copy(terrain_tiles[:],s.tiles);copy(terrain_flags[:],s.flags)
	copy(explored[:],s.explored);copy(road_cells[:],s.roads);copy(wall_health[:],s.walls)
	if s.version>=62 {
		copy(native_unit_grid_flags[:],s.native_unit_grid_flags);copy(native_unit_grid_owner[:],s.native_unit_grid_owner)
		copy(native_occupancy_owner_kind[:],s.native_occupancy_owner_kind)
		native_unit_grid_initialized=true
		native_sync_unit_terrain_flags()
	} else {
		native_unit_grid_initialized=false
		native_unit_grid_rebuild()
	}
	if s.version>=58 {copy(native_fog_overlay[:],s.native_fog_overlay)} else {
		native_fog_reset()
		for cell in 0..<MAP_W*MAP_H {if s.explored[cell] {native_fog_store_team_state(cell,local_player_team,0)}}
	}
	if s.version<19 {
		for cell in 0..<MAP_W*MAP_H {
			if wall_health[cell]>0 {place_native_connection(cell%MAP_W,cell/MAP_W,true)
			} else if road_cells[cell] {place_native_connection(cell%MAP_W,cell/MAP_W,false)}
		}
	}
	camera_x,camera_y=s.camera_x,s.camera_y
	camera_x=clamp(camera_x,0,f32(max(0,MAP_W*TILE-WORLD_W)));camera_y=clamp(camera_y,0,f32(max(0,MAP_H*TILE-WINDOW_H)))
	mission_elapsed,weapon_level,armor_level,mission_result=s.elapsed,s.weapon,s.armor,s.result
	ranged_level=s.ranged
	mounted_level=s.mounted
	if s.version>=3 {game_speed=s.speed;game_tick_phase=s.tick_phase}
	spell_researched=s.spell_researched
	game_started,briefing_screen,paused=true,false,false
	update_visibility()
	if custom_game_active {message("Loaded Custom Game")} else {message(fmt.aprintf("Loaded %s mission %d",race_label(),campaign_number))}
	return true
}
