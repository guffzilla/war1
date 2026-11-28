package warcraft1

import transition "../../shared/transition"

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:encoding/json"
import sdl "vendor:sdl3"
import sdlimg "vendor:sdl3/image"
import mix "vendor:sdl3/mixer"
import ttf "vendor:sdl3/ttf"

Scenario_Entity :: struct { x, y: f32, kind: int, owner: u8, gold: int, direction: u8, ai_route_draw: int, ai_route_selected: bool, startup_delay: u8 }
Scenario_Line :: struct { x1, y1, x2, y2: int, owner: u8 }
Scenario :: struct {
    width,height: int,
    editor_tiles,editor_flags: []u16,
    editor_teams_configured: bool,
    editor_teams: [8]u8,
	race: int,
	number: int,
	allowed: u32,
	objective_flags: u16,
	required_exit_heroes: int,
	worker_training_targets: [OWNER_CAPACITY]u16,
	ai_production_periods: [19]u16,
	ai_route_words: [dynamic]u16,
	ai_recruit_threshold,ai_recruit_interval,ai_recruit_departures,ai_recruit_limit: u16,
	gold, wood: [OWNER_CAPACITY]int,
	upgrades: [10][OWNER_CAPACITY]u8,
	control_types: [OWNER_CAPACITY]u8,
	terrain_index, terrain_resource_id: int,
	era, layout, directive: string,
	entities: [dynamic]Scenario_Entity,
	startup_random_state: u32,
	roads, walls: [dynamic]Scenario_Line,
}

current_scenario: Scenario
campaign_race: int
campaign_number: int = 1
campaign_texts: map[string]string
campaign_error: string
custom_game_active: bool
custom_game_path: string
game_renderer: ^sdl.Renderer
game_window: ^sdl.Window
mouse_scroll_speed: int = 3
keyboard_scroll_speed: int = 3
healthbar_mode: int = 2 // native default: only when damaged
healthbar_above: bool = true
resourcebar_alignment: int = 2 // native default: right
mouse_size: int = 30
mouse_trapped: bool = true
window_fullscreen: bool = true // native DAT_0070c218 bit clear selects fullscreen
hide_objectives: bool
display_screen_index: int
ui_scale_mode: int // native values: automatic 0, fixed 1, classic 2
ui_scale_fixed: int = 3
use_window_aspect: bool = true
non_square_pixels: bool
options_scroll_offset: f32
paused: bool
pause_menu_options_open: bool
mission_result: int // 0 playing, 1 victory, -1 defeat
result_background_texture: ^sdl.Texture
result_background_key: string
mission_elapsed: f32
campaign_check_ticks: int
entry_x, entry_y: f32
// Next mission index; mirrors native missionsCompleted + 1.
campaign_unlocked: [2]int = {1, 1}
campaign_last_mission_click: u64
campaign_last_mission_clicked: int = -1

Campaign_Progress :: struct { version: int, unlocked: [2]int }

campaign_progress_path :: proc() -> string {
	raw := sdl.GetPrefPath("wcarena", "Warcraft Arena")
	if raw == nil { return "" }
	defer sdl.free(raw)
	path, err := filepath.join([]string{string(cstring(raw)), "war1-campaign-progress.json"}, context.allocator)
	if err != nil { return "" }
	return path
}

campaign_progress_load :: proc() {
	path := campaign_progress_path()
	if path == "" { return }
	defer delete(path)
	bytes, err := os.read_entire_file(path, context.allocator)
	if err != nil { return }
	defer delete(bytes)
	progress: Campaign_Progress
	if json.unmarshal(bytes, &progress) != nil || progress.version != 1 { return }
	for value, race in progress.unlocked {
		campaign_unlocked[race] = max(campaign_unlocked[race], clamp(value, 1, 12))
	}
}

campaign_progress_save :: proc() -> bool {
	path := campaign_progress_path()
	if path == "" { return false }
	defer delete(path)
	bytes, err := json.marshal(Campaign_Progress{version=1, unlocked=campaign_unlocked})
	if err != nil { return false }
	defer delete(bytes)
	temporary := fmt.tprintf("%s.tmp", path)
	if os.write_entire_file(temporary, bytes) != nil { return false }
	if os.rename(temporary, path) != nil { _ = os.remove(temporary); return false }
	return true
}

campaign_mission_unlocked :: proc(race, mission: int) -> bool {
	return race >= 0 && race < len(campaign_unlocked) && mission >= 1 && mission <= 12 && mission <= campaign_unlocked[race]
}
common_sprites, special_sprites: Sprite_Atlas
roads, walls: [dynamic]Scenario_Line
wall_health: [MAX_MAP_CELLS]f32

race_name :: proc(race: int) -> string { if race == 1 { return "orc" }; return "human" }
race_label :: proc() -> string { if campaign_race == 1 { return "Orc" }; return "Human" }

scenario_entity_race :: proc(kind: int) -> (race: int, known: bool) {
	if kind >= 32 && kind <= 49 { return kind & 1, true }
	if kind == 2 || kind == 3 || kind >= 52 && kind <= 55 { return kind & 1, true }
	return 0, false
}
friendly :: proc(team: u8) -> bool { return team == local_player_team }
hostile :: proc(team: u8) -> bool { return int(team)<native_playable_owners() && !net_teams_allied(team,local_player_team) }

team_race :: proc(team: u8) -> int {
	for building in buildings {
		if building.team==team && building.kind>=32 && building.kind<=49 {return building.kind&1}
	}
	for unit in units {
		if unit.team==team && (unit.kind==2 || unit.kind==3 || unit.kind>=52 && unit.kind<=55) {return unit.kind&1}
	}
	// Keep the faction identity after its last live unit or building is gone.
	// Result screens and network state still need the original team race then.
	for entity in current_scenario.entities {
		if entity.owner != team { continue }
		race, known := scenario_entity_race(entity.kind)
		if known { return race }
	}
	return campaign_race if team==0 else 1-campaign_race
}

set_local_player_team :: proc(team: u8) -> bool {
	if int(team)>=native_playable_owners() { return false }
	local_player_team = team
	player_gold, player_wood = team_gold[team], team_wood[team]
	weapon_level=int(current_scenario.upgrades[1][team])
	ranged_level=int(current_scenario.upgrades[0][team])
	armor_level=int(current_scenario.upgrades[9][team])
	mounted_level=int(current_scenario.upgrades[2][team])
	for i in 0..<6 {spell_researched[i]=current_scenario.upgrades[i+3][team]>0}
	for unit in units {if unit.team==team && native_unit_alive(unit) {entry_x,entry_y=unit.x,unit.y;break}}
	for building in buildings {if building.team==team && building.health>0 && (building.kind==40 || building.kind==41) {entry_x,entry_y=building.x+1.5,building.y+1.5;break}}
	camera_x=clamp(entry_x*f32(TILE)-f32(WORLD_W)/2,0,f32(MAP_W*TILE-WORLD_W))
	camera_y=clamp(entry_y*f32(TILE)-(WINDOW_H-HUD_H)/2,0,f32(MAP_H*TILE-(WINDOW_H-HUD_H)))
	visible={}
	update_visibility()
	return true
}

terrain_reference :: proc(index: int) -> (era, layout: string, valid: bool) {
	base := 32
	era = "forest"
	if index >= 80 { base, era = 80, "dung" } else if index >= 56 { base, era = 56, "swamp" }
	if index < base || index >= base+24 || (index-base)%2 != 0 { return "", "", false }
	return era, fmt.aprintf("%s%02d", era, (index-base)/2+1), true
}

terrain_resource_for_index :: proc(index: int) -> int {
	if index>=80 {return 0xb7}
	if index>=56 {return 0xb4}
	return 0xb1
}

decode_scenario :: proc(bytes: []u8, race, number: int) -> (scenario: Scenario, error: string) {
 old_width,old_height:=MAP_W,MAP_H;MAP_W,MAP_H=64,64;defer {MAP_W,MAP_H=old_width,old_height}

	if len(bytes) < 0xda { return {}, "Scenario header is truncated" }
	scenario.race, scenario.number = race, number
	scenario.allowed = read_u32_le(bytes, 0)
	for kind in 32..<51 {scenario.ai_production_periods[kind-32]=read_u16_le(bytes,kind*2-10)}
	scenario.objective_flags=read_u16_le(bytes,0x8e)
	scenario.required_exit_heroes=int(read_u16_le(bytes,0x92))
	for p in 0..<5 {
		scenario.control_types[p]=bytes[0x88+p]
		if scenario.control_types[p]>2 {return {}, "Scenario player control type is invalid"}
		scenario.worker_training_targets[p]=read_u16_le(bytes,0x96+p*2)
		scenario.wood[p] = int(read_u32_le(bytes, 0x5c+p*4))
		scenario.gold[p] = int(read_u32_le(bytes, 0x70+p*4))
		for u in 0..<10 { scenario.upgrades[u][p] = bytes[4+u*5+p] }
	}
	scenario.terrain_index = int(read_u16_le(bytes, 0xd0))
	scenario.terrain_resource_id = int(read_u16_le(bytes, 0xd6))
	era, layout, valid := terrain_reference(scenario.terrain_index)
	if !valid || read_u16_le(bytes, 0xd2) != u16(scenario.terrain_index+1) { return {}, "Scenario terrain reference is invalid" }
	scenario.era, scenario.layout = era, layout
	marker_one, marker_two := -1, -1
	for i in 0..<len(bytes)-3 {
		if read_u32_le(bytes, i) == 0xffffffff {
			if marker_one < 0 { marker_one = i; continue }
			if i >= marker_one+4 { marker_two = i; break }
		}
	}
	if marker_two < 0 || marker_two+6 > len(bytes) { return {}, "Scenario entity header is missing" }
	position := int(read_u16_le(bytes, marker_two+4))
	if position < marker_two+6 || position >= len(bytes) { return {}, "Scenario entity offset is outside the file" }
	for {
		if position+2 > len(bytes) { return {}, "Scenario entity list is unterminated" }
		if read_u16_le(bytes, position) == 0xffff { position += 2; break }
		if position+4 > len(bytes) { return {}, "Scenario entity record is truncated" }
		e := Scenario_Entity{x=f32(int(bytes[position])/2), y=f32(int(bytes[position+1])/2), kind=int(bytes[position+2]), owner=bytes[position+3]}
		if e.x >= f32(MAP_W) || e.y >= f32(MAP_H) || e.owner > 4 || e.kind > 55 { return {}, "Scenario entity contains invalid coordinates or type" }
		position += 4
		if e.kind == 50 {
			if position+2 > len(bytes) { return {}, "Gold mine record is truncated" }
			// FUN_004eb5a0 shifts the reserve byte by eight, then rounds to 100.
			e.gold = int(bytes[position+1])*256
			e.gold -= e.gold%100
			position += 2
		}
		append(&scenario.entities, e)
	}
	for section in 0..<2 {
		for {
			if position+2 > len(bytes) { return {}, "Road or wall list is unterminated" }
			if read_u16_le(bytes, position) == 0xffff { position += 2; break }
			if position+5 > len(bytes) { return {}, "Road or wall record is truncated" }
			line := Scenario_Line{int(bytes[position])/2, int(bytes[position+1])/2, int(bytes[position+2])/2, int(bytes[position+3])/2, bytes[position+4]}
			position += 5
			if line.x1 >= MAP_W || line.x2 >= MAP_W || line.y1 >= MAP_H || line.y2 >= MAP_H { return {}, "Road or wall has invalid coordinates" }
			if section == 0 { append(&scenario.roads, line) } else { append(&scenario.walls, line) }
		}
	}
	text_offset := int(read_u16_le(bytes, 0x94))
	if text_offset > 0 {
		if text_offset >= len(bytes) { return {}, "Objective text offset is invalid" }
		end := text_offset
		for end < len(bytes) && bytes[end] != 0 { end += 1 }
		if end == len(bytes) { return {}, "Objective text is unterminated" }
		scenario.directive = strings.clone(string(bytes[text_offset:end]))
	}
	if len(scenario.entities) == 0 { return {}, "Scenario has no entities" }
	native_ai_read_routes(&scenario,bytes)
	return scenario, ""
}

load_scenario :: proc(race, number: int) -> (scenario: Scenario, error: string) {
	path := fmt.tprintf("%smaps/%s%02d.bin", DATA_DIR, race_name(race), number)
	return load_scenario_file(path,race,number)
}

load_scenario_file :: proc(path: string, race, number: int) -> (scenario: Scenario, error: string) {
	bytes, err := os.read_entire_file(path,context.allocator)
	if err != nil { return {}, fmt.aprintf("Cannot read %s", path) }
	defer delete(bytes)
	return decode_scenario(bytes, race, number)
}

custom_race_kind :: proc(kind, race: int) -> int {
	// Original conversion table at 00706400, applied only for the Orc race.
	if race==1 && (kind>=0 && kind<=13 || kind>=32 && kind<=49) {return kind~1}
	if kind==48 || kind==49 {return 48+race}
	return kind
}

begin_custom_game :: proc() -> bool {
	// 004c9e20 sums selector indices, rather than displayed troop counts.
	total:=0
	for count in custom_army_counts {total+=count}
	if total<8 && custom_selected_user_map=="" {
		custom_no_units_popup=true
		custom_slider_drag=-1;custom_scroll_drag=false;custom_scroll_arrow=0
		campaign_error=custom_ui_label("custom_no_units_error","You must have at least 1 unit")
		return false
	}
	custom_slider_drag=-1;custom_scroll_drag=false;custom_scroll_arrow=0
	path:=custom_selected_user_map if custom_selected_user_map!="" else custom_map_path_for_index(custom_map_index)
    number:=1 if custom_selected_user_map!="" else custom_map_index+1
    opened:=open_mission(campaign_race,number,path)
	if opened {reset_native_game_score()}
	return opened
}

custom_map_parse_block :: proc(bytes: []u8, offset: int, owner_map: [5]u8, terrain_flags: []u8, race, enemy_race: int, entities: ^[dynamic]Scenario_Entity, roads, walls: ^[dynamic]Scenario_Line) -> bool {
	if offset<0 || offset>=len(bytes) {return false}
	position:=offset
	for position<len(bytes) && bytes[position]!=0xff {
		if position+4>len(bytes) {return false}
		owner_index:=int(bytes[position+3])
		mapped_owner:=u8(0)
		if owner_index<len(owner_map) {mapped_owner=owner_map[owner_index]}
		e:=Scenario_Entity{x=f32(int(bytes[position])/2),y=f32(int(bytes[position+1])/2),kind=int(bytes[position+2]),owner=mapped_owner}
		if e.owner==0 {e.kind=custom_race_kind(e.kind,race)}
		if e.owner==1 {e.kind=custom_race_kind(e.kind,enemy_race)}
		created:=len(entities^)<200 && custom_entity_cell_open(entities^[:],terrain_flags,walls^[:],int(e.x),int(e.y),e.kind)
		if created {custom_initialize_entity(&e,bytes[0x88+int(e.owner)])}
		position+=4
		if position<len(bytes) && bytes[position]==0xfe {
			if position+2>len(bytes) {return false}
			if e.kind==50 {e.gold=int(bytes[position+1])*256}
			position+=2
		}
		if e.kind==50 {e.gold-=e.gold%100}
		if e.x>=f32(MAP_W) || e.y>=f32(MAP_H) || e.owner>=5 {return false}
		if created {append(entities,e)}
	}
	if position+2>len(bytes) {return false}
	position+=2
	for position<len(bytes) && bytes[position]!=0xff {
		if position+5>len(bytes) {return false}
		owner_index:=int(bytes[position+4])
		mapped_owner:=u8(0)
		if owner_index<len(owner_map) {mapped_owner=owner_map[owner_index]}
		line:=Scenario_Line{int(bytes[position])/2,int(bytes[position+1])/2,int(bytes[position+2])/2,int(bytes[position+3])/2,mapped_owner}
		if line.x1>=MAP_W || line.x2>=MAP_W || line.y1>=MAP_H || line.y2>=MAP_H {return false}
		append(roads,line)
		custom_map_line_flags(terrain_flags,line,false)
		position+=5
	}
	if position+2>len(bytes) {return false}
	position+=2
	for position<len(bytes) && bytes[position]!=0xff {
		if position+5>len(bytes) {return false}
		owner_index:=int(bytes[position+4])
		mapped_owner:=u8(0)
		if owner_index<len(owner_map) {mapped_owner=owner_map[owner_index]}
		line:=Scenario_Line{int(bytes[position])/2,int(bytes[position+1])/2,int(bytes[position+2])/2,int(bytes[position+3])/2,mapped_owner}
		if line.x1>=MAP_W || line.x2>=MAP_W || line.y1>=MAP_H || line.y2>=MAP_H {return false}
		append(walls,line)
		custom_map_line_flags(terrain_flags,line,true)
		position+=5
	}
	return position<len(bytes)
}

custom_map_entities :: proc(bytes, terrain_flags: []u8, race, enemy_race: int) -> (entities: [dynamic]Scenario_Entity, roads, walls: [dynamic]Scenario_Line, found: bool) {
	entities,roads,walls={},{},{}
	if len(bytes)<0xe0 || bytes[0xdc]==0 {return}
	position:=0xdd
	control:=int(bytes[0xdc])
	for control!=0 {
		if position+3>len(bytes) {return entities,roads,walls,false}
		control=int(bytes[position+2])
		position+=3
	}
	// FUN_004eb6b0 advances through aligned FFFF words until the paired section marker.
	for {
		marker:=-1
		for position+2<=len(bytes) {
			if read_u16_le(bytes,position)==0xffff {marker=position;break}
			position+=2
		}
		if marker<0 || marker+4>len(bytes) {return entities,roads,walls,false}
		position=marker+4
		if read_u16_le(bytes,marker+2)==0xffff {break}
	}
	for position+2<=len(bytes) {
		list_start:=position
		candidate_count:=0
		for position+2<=len(bytes) && read_u16_le(bytes,position)!=0xffff {candidate_count+=1;position+=2}
		if position+2>len(bytes) {return entities,roads,walls,false}
		if candidate_count==0 {break}
		selected:=custom_map_random15()%candidate_count
		descriptor:=int(read_u16_le(bytes,list_start+selected*2))
		if descriptor+4>len(bytes) {return entities,roads,walls,false}
		first_block:=int(read_u16_le(bytes,descriptor))
		second_block:=int(read_u16_le(bytes,descriptor+2))
		// One-player setup selects side 1 in 004e60d0. For local team 0,
		// 004eb6b0 applies the normal map to the first block and the reversed
		// map to its optional opponent block.
		first_owner_map:=[5]u8{0,1,2,3,4}
		second_owner_map:=[5]u8{1,0,2,3,4}
		if first_block!=0xffff && !custom_map_parse_block(bytes,first_block,first_owner_map,terrain_flags,race,enemy_race,&entities,&roads,&walls) {return entities,roads,walls,false}
		if second_block!=0xffff && !custom_map_parse_block(bytes,second_block,second_owner_map,terrain_flags,race,enemy_race,&entities,&roads,&walls) {return entities,roads,walls,false}
		position+=2
	}
	return entities,roads,walls,len(entities)>0 || len(roads)>0 || len(walls)>0
}
custom_wall_contains :: proc(x,y: int, line: Scenario_Line) -> bool {
	if line.owner==4 {return false}
	cx,cy:=line.x1,line.y1
	// 00507e80 advances X for horizontal records, Y for vertical records.
	dx:=1 if line.y2<=line.y1 else 0
	dy:=1 if line.y1<line.y2 else 0
	for {
		if cx==x && cy==y {return true}
		cx+=dx;cy+=dy
		if cx>line.x2 || cy>line.y2 {break}
	}
	return false
}

custom_map_line_flags :: proc(flags: []u8,line: Scenario_Line,wall: bool) {
	bits:=scenario_line_flags(line.owner,wall)
	if bits==0 {return}
	x,y:=line.x1,line.y1
	dx:=1 if line.y2<=line.y1 else 0
	dy:=1 if line.y1<line.y2 else 0
	for {
		offset:=(y*MAP_W+x)*2
		value:=(read_u16_le(flags,offset)&0xfff0)|bits
		flags[offset]=u8(value&255);flags[offset+1]=u8(value>>8)
		x+=dx;y+=dy
		if x>line.x2 || y>line.y2 {break}
	}
}

// RNG calls in 005095a0 and its loading-time 00506040 branch, in order.
custom_initialize_entity :: proc(entity: ^Scenario_Entity, control: u8) {
	if entity.kind<32 {entity.direction=u8(custom_map_random15()&7)}
	if entity.kind==50 {entity.gold=(custom_map_random15()&0x1fff)+26000}
	// AI catapults call 00505f00 even while loading; other ordinary combat
	// units skip the random strategy selection until loading has finished.
	if control==1 && (entity.kind==4 || entity.kind==5) {entity.ai_route_draw=custom_map_random15();entity.ai_route_selected=true}
	entity.startup_delay=u8(custom_map_random15()&7)
}

custom_entity_cell_open :: proc(entities: []Scenario_Entity, terrain_flags: []u8, map_walls: []Scenario_Line, x,y,kind: int) -> bool {
	w,h:=1,1
	if kind>=32 && kind<=49 {w,h=original_building_size(kind)}
	if kind==50 {w,h=3,3}
	if x<0 || y<0 || x+w>MAP_W || y+h>MAP_H {return false}
	mask:=u16(0x3cc);if kind>=32 {mask|=0x10}
	for cy in y..<y+h {for cx in x..<x+w {
		if read_u16_le(terrain_flags,(cy*MAP_W+cx)*2)&mask!=0 {return false}
		for wall in map_walls {if custom_wall_contains(cx,cy,wall) {return false}}
		for e in entities {
			ew,eh:=1,1
			if e.kind>=32 && e.kind<=49 {ew,eh=original_building_size(e.kind)}
			if e.kind==50 {ew,eh=3,3}
			if cx>=int(e.x) && cx<int(e.x)+ew && cy>=int(e.y) && cy<int(e.y)+eh {return false}
		}
	}}
	return true
}

custom_spawn_tile :: proc(entities: []Scenario_Entity, terrain_flags: []u8, map_walls: []Scenario_Line, base_x, base_y: f32) -> (x, y: f32, found: bool) {
	anchor_x,anchor_y:=int(base_x),int(base_y)
	px,py:=anchor_x-1,anchor_y-1
	dx:=[4]int{1,0,-1,0};dy:=[4]int{0,1,0,-1}
	expand_x:=[4]int{1,-1,-1,1};expand_y:=[4]int{1,-1,1,1}
	for width:=3;width<=13;width+=2 {
		height:=width
		for edge in 0..<4 {
			direction:=edge
			length:=width;if direction&1!=0 {length=height}
			for _ in 0..<length {
				cx,cy:=px,py
				if custom_entity_cell_open(entities,terrain_flags,map_walls,cx,cy,0) {return f32(cx),f32(cy),true}
				px+=dx[direction];py+=dy[direction]
			}
			px-=dx[direction];py-=dy[direction]
		}
	px-=expand_x[0];py-=expand_y[0]
	}
	return 0,0,false
}

make_custom_scenario :: proc(path: string, race, enemy_race, number: int, startup_seed: ^u32=nil) -> (scenario: Scenario, error: string) {
 old_width,old_height:=MAP_W,MAP_H;MAP_W,MAP_H=64,64;defer {MAP_W,MAP_H=old_width,old_height}

	// A selector call may already have consumed biome/map draws. A direct
	// retry starts a new date-seeded game without those selector draws.
	if startup_seed!=nil {custom_map_rng_state=startup_seed^;custom_map_rng_seeded=true
	} else if !custom_map_selection_pending {custom_map_rng_seeded=false}
	custom_map_selection_pending=false
	bytes, read_error:=os.read_entire_file(path,context.allocator)
	if read_error!=nil {return {},fmt.aprintf("Cannot read %s",path)}
	defer delete(bytes)
	if len(bytes)<0xe0 {return {},"Custom map header is truncated"}
	terrain_index:=int(read_u16_le(bytes,0xd0))
	era,layout,valid:=terrain_reference(terrain_index)
	if !valid || read_u16_le(bytes,0xd2)!=u16(terrain_index+1) {delete(layout);return {},"Custom map terrain reference is invalid"}
	terrain_flags,terrain_error:=os.read_entire_file(fmt.tprintf("%sart/bgs/%s.vcm",DATA_DIR,layout),context.allocator)
	if terrain_error!=nil || len(terrain_flags)!=MAP_W*MAP_H*2 {
		delete(terrain_flags)
		delete(layout)
		return {},"Custom map terrain flags are unavailable"
	}
	defer delete(terrain_flags)
	// 004e5d80 consumes a map-level random draw before selecting block lists.
	_=custom_map_random15()
	map_entities,map_roads,map_walls,entities_found:=custom_map_entities(bytes,terrain_flags,race,enemy_race)
	if !entities_found {delete(map_entities);delete(map_roads);delete(map_walls);delete(layout);return {},"Custom map contains no readable resource placements"}
	s:=Scenario{race=race,number=number}
	native_ai_read_routes(&s,bytes)
	// FUN_004eb6b0 replaces the map's availability mask before adding armies.
	s.allowed=0x600880
	for kind in 32..<51 {s.ai_production_periods[kind-32]=read_u16_le(bytes,kind*2-10)}
	s.terrain_index=terrain_index
	s.terrain_resource_id=int(read_u16_le(bytes,0xd6))
	s.era,s.layout=era,layout
	s.objective_flags=read_u16_le(bytes,0x8e)
	s.required_exit_heroes=int(read_u16_le(bytes,0x92))
	s.directive=strings.clone("Defeat your opponent")
	text_offset:=int(read_u16_le(bytes,0x94))
	if text_offset>0 && text_offset<len(bytes) {
		text_end:=text_offset
		for text_end<len(bytes) && bytes[text_end]!=0 {text_end+=1}
		if text_end<len(bytes) {delete(s.directive);s.directive=strings.clone(string(bytes[text_offset:text_end]))}
	}
	for team in 0..<5 {
		s.control_types[team]=bytes[0x88+team]
		s.worker_training_targets[team]=read_u16_le(bytes,0x96+team*2)
		s.wood[team]=int(read_u32_le(bytes,0x5c+team*4))
		s.gold[team]=int(read_u32_le(bytes,0x70+team*4))
		for upgrade in 0..<10 {s.upgrades[upgrade][team]=bytes[4+upgrade*5+team]}
	}
	delete(s.entities)
	s.entities=[dynamic]Scenario_Entity{}
	delete(s.roads);s.roads=map_roads
	delete(s.walls);s.walls=map_walls
	has_player_hall:=false
	player_x,player_y:=f32(8),f32(8)
	for e in map_entities {
		if era!="dung" && (e.kind==40 || e.kind==41) {
			if e.owner==0 && !has_player_hall {has_player_hall=true;player_x,player_y=e.x,e.y}
		} else if era=="dung" && (e.kind==2 || e.kind==3) {
			if e.owner==0 && !has_player_hall {has_player_hall=true;player_x,player_y=e.x,e.y}
		}
	}
	for e in map_entities {append(&s.entities,e)}
	unit_kinds:=[7]int{2,0,8,6,4,12,10}
	army_masks:=[7]u32{0x2,0x101,0x1110,0x7108,0x5104,0x39240,0x1c5420}
	spawn_order:=[7]int{6,4,5,2,1,3,0}
	player_race:=race
	if !has_player_hall {delete(map_entities);release_scenario(&s);return {},"Custom map has no starting army anchor"}
	for slot in spawn_order {
		count:=custom_army_counts[slot]
		if count>0 {s.allowed|=army_masks[slot]}
		kind:=custom_race_kind(unit_kinds[slot],player_race)
		for n in 1..<count {
			if len(s.entities)>=200 {continue}
			x,y,found:=custom_spawn_tile(s.entities[:],terrain_flags,s.walls[:],player_x,player_y)
			// Original allocation failure drops this unit and continues setup.
			if !found {continue}
			entity:=Scenario_Entity{x=x,y=y,kind=kind,owner=0}
			custom_initialize_entity(&entity,s.control_types[0])
			append(&s.entities,entity)
		}
	}
	if era=="dung" {
		// The authored worker is only the army placement anchor (004eb6b0).
		for entity_index in 0..<len(s.entities) {
			e:=s.entities[entity_index]
			if e.owner==0 && e.kind==2+race {
				ordered_remove(&s.entities,entity_index)
				break
			}
		}
		s.allowed=0
		for upgrade in 3..<9 {for team in 0..<5 {s.upgrades[upgrade][team]=1}}
	}
	s.startup_random_state=custom_map_rng_state
	delete(map_entities)
	return s,""
}

release_scenario :: proc(s: ^Scenario) {
	delete(s.editor_tiles);delete(s.editor_flags)
	delete(s.entities); delete(s.roads); delete(s.walls);delete(s.ai_route_words)
	delete(s.layout); delete(s.directive)
	s^ = {}
}

init_campaign_texts :: proc() {
	bytes, err := os.read_entire_file(fmt.tprintf("%sstrings/enUS.json",DATA_DIR),context.allocator)
	if err != nil { campaign_error = "The installed localization file could not be read"; return }
	defer delete(bytes)
	if err := json.unmarshal(bytes, &campaign_texts); err != nil { campaign_error = "The installed localization file could not be decoded" }
}

set_mission_text :: proc() {
	key := fmt.tprintf("%s_%d", race_name(campaign_race), campaign_number)
	mission_title = campaign_texts[fmt.tprintf("%s_title", key)]
	mission_intro = campaign_texts[fmt.tprintf("%s_text", key)]
	delete(mission_objective)
	mission_objective = fmt.aprintf("%s %s", campaign_texts[fmt.tprintf("%s_objectives_1", key)], campaign_texts[fmt.tprintf("%s_objectives_2", key)])
}

sprite_kind_names: [56]string
sprite_for_kind :: proc(kind: int) -> string {
	if kind<0 || kind>=len(sprite_kind_names) {return ""}
	if sprite_kind_names[kind]=="" {sprite_kind_names[kind]=sprite_for_kind_uncached(kind)}
	return sprite_kind_names[kind]
}

sprite_for_kind_uncached :: proc(kind: int) -> string {
	if kind >= 0 && kind < 14 {
		names := [7]string{"grunt", "peon", "catapult", "knight", "spear", "wizard", "cleric"}
		return fmt.aprintf("%s/%s.grp/%s_0", race_name(kind%2), names[kind/2], names[kind/2])
	}
	if kind >= 32 && kind < 48 {
		names := [8]string{"farm_2", "barr_2", "church_2", "tower_2", "thall_2", "lumber_2", "stable_2", "black_2"}
		name := names[(kind-32)/2]
		if kind == 37 { name = "temple_2" }; if kind == 45 { name = "kennel_2" }
		return fmt.aprintf("%s/%s.grp/%s_0", race_name(kind%2), name, name)
	}
	if kind == 48 { return "human/strmwind.grp/strmwind_0" }
	if kind == 49 { return "orc/blakrock.grp/blakrock_0" }
	if kind >= 52 && kind <= 55 {
		name := "peonl" if kind<54 else "peong"
		return fmt.aprintf("%s/%s.grp/%s_0",race_name(kind%2),name,name)
	}
	names := [32]string{14="medivh",15="lothar",16="wounded",17="garona",18="garona",19="ogre",21="spider",22="slime",23="firel",24="scorp",25="brigand",26="oskel",27="dskel",28="demon",31="watel"}
	if kind >= 0 && kind < len(names) && names[kind] != "" { name := names[kind]; return fmt.aprintf("%s.grp/%s_0", name, name) }
	return ""
}

// 004e8dd0 selects display type 52/53 for lumber and 54/55 for gold.
// The logical worker type and its order animation remain unchanged.
unit_display_sprite :: proc(unit: Unit) -> string {
	if (unit.kind==2 || unit.kind==3) && native_unit_alive(unit) {
		if unit.carried_gold>0 {return sprite_for_kind(54+unit.kind%2)}
		if unit.carried_wood>0 {return sprite_for_kind(52+unit.kind%2)}
	}
	return unit.sprite_name
}

atlas_for_sprite :: proc(key: string, building := false) -> Sprite_Atlas {
	if graphics_classic {return classic_world}
	if building && !strings.contains(key, "strmwind") && !strings.contains(key, "blakrock") { return building_sprites }
	if strings.has_prefix(key, "human/") { return human_sprites }
	if strings.has_prefix(key, "orc/") { return orc_sprites }
	if strings.has_prefix(key, "ogre.") || strings.has_prefix(key, "slime.") || strings.has_prefix(key, "demon.") || strings.has_prefix(key, "watel.") { return common_sprites }
	return special_sprites
}

open_mission :: proc(race, number: int, requested_custom_path: string = "", show_briefing: bool = false) -> bool {
	if game_renderer!=nil {transition.Loading(game_renderer,ui_font,"Loading campaign..." if requested_custom_path=="" else "Loading map...",fmt.tprintf("%s - Mission %d",race_name(race),number),WINDOW_W,WINDOW_H,frontend_background)}
	mine_order_flash={}
	if race < 0 || race > 1 || (requested_custom_path=="" && (number < 1 || number > 12)) { return false }
	set_native_cursor(7)
	defer set_native_cursor(0)
	// Retry may pass custom_game_path, which is replaced during this call.
	custom_path:=strings.clone(requested_custom_path)
	defer delete(custom_path)
	scenario: Scenario
	err: string
	if custom_path=="" {scenario,err=load_scenario(race,number)}
	else if strings.has_suffix(strings.to_lower(custom_path,context.temp_allocator),".wcamap") {scenario,err=make_editor_scenario(custom_path,race)}
	else if net_session_active && net_lobby.loading {scenario,err=make_lobby_scenario(custom_path,number)}
	else {scenario,err=make_custom_scenario(custom_path,race,custom_enemy_race,number)}
	if err != "" { campaign_error = err; fmt.println(err); return false }
	if game_renderer!=nil {load_game_art(game_renderer)}
	release_scenario(&current_scenario)
	current_scenario = scenario
 MAP_W,MAP_H=scenario_dimensions(&scenario)
	campaign_race, campaign_number = race, number
	reset_native_score_mission(number)
	reset_native_score_stats()
	// FUN_004e5d80 holds DAT_00747898 while initial entities are registered;
	// score helpers still update counts but suppress score/pool changes then.
	native_score_enabled=false
	custom_game_active=custom_path!=""
	delete(custom_game_path);custom_game_path=""
	if custom_game_active {custom_game_path=strings.clone(custom_path)}
	local_player_team = 0
	network_active = false
	native_sound_random_state=1
	for b in buildings {delete(b.queue)}
	clear(&units); clear(&buildings); clear(&mines)
	native_unit_grid_initialized=false
	next_entity_id = 1
	player_gold, player_wood = scenario.gold[0], scenario.wood[0]
	mission_elapsed, mission_result, paused = 0, 0, false
	pause_menu_options_open=false
 pause_menu_page=.Main
	campaign_check_ticks=0
	simulation_accumulator=0
	game_tick_phase=0
	// FUN_004eb0b0 presents the faction briefing on a fresh campaign start
	// before FUN_004e5d80 initializes the live mission.
	game_started, briefing_screen = !show_briefing, show_briefing
	native_clear_build_mode();selection_dragging = false;move_command=false;attack_command=false;spell_mode=""
	native_worker_target_mode_latched=false
	if custom_path=="" {set_mission_text()} else {
		mission_title="Custom Game"
		mission_intro=""
		delete(mission_objective);mission_objective=strings.clone(scenario.directive)
	}
		for entity in scenario.entities {
		delay:=entity.startup_delay
		if entity.kind == 50 {
			if !custom_game_active {_=native_game_rand15();delay=u8(native_game_rand15()&7)}
			mine_health:=original_max_health(50)
			append(&mines, Mine{entity_id=allocate_entity_id(),native_slot=native_allocate_entity_slot(),native_startup_delay=delay,x=entity.x,y=entity.y,team=entity.owner,health=mine_health,max_health=mine_health,gold=entity.gold})
			native_score_register_mine(&mines[len(mines)-1]);continue
		}
		sprite := sprite_for_kind(entity.kind)
		if entity.kind >= 32 && entity.kind <= 49 {
			footprint,height := original_building_size(entity.kind)
			hp := original_max_health(entity.kind)
			if !custom_game_active {delay=u8(native_game_rand15()&7)}
			append(&buildings, Building{entity_id=allocate_entity_id(),native_slot=native_allocate_entity_slot(),native_startup_delay=delay, x=entity.x, y=entity.y, team=entity.owner, sprite_name=sprite, health=hp, footprint=footprint,height=height, kind=entity.kind,max_health=hp,builder=-1,native_ai_rebuild=native_player_control(entity.owner)==1 && entity.kind<48})
			native_score_register_building(&buildings[len(buildings)-1])
		} else {
			u := Unit{entity_id=allocate_entity_id(),native_slot=native_allocate_entity_slot(), x=entity.x,y=entity.y,target_x=entity.x,target_y=entity.y,team=entity.owner,sprite_name=sprite,health=60,order_target=-1,gather_index=-1,mine_index=-1,kind=entity.kind,native_sound_id=0,building_target=-1}
			configure_unit(&u)
			// Loading sets 0x400; computer workers/catapults clear it in 00506040.
			u.native_ai_rebuild=native_ai_loaded_rebuild_eligible(u.kind,u.team)
			if custom_game_active {u.direction=entity.direction} else {u.direction=u8(native_game_rand15()&7)}
			if entity.ai_route_selected {native_ai_choose_route(&u,entity.ai_route_draw)} else if !custom_game_active && native_ai_catapult_route_enabled() && native_player_control(u.team)==1 && (u.kind==4 || u.kind==5) {native_ai_choose_route(&u,int(native_game_rand15()))}
			if entity.owner==native_neutral_owner() {u.health=5}
			if !custom_game_active {delay=u8(native_game_rand15()&7)}
			u.native_startup_delay=delay
			append(&units, u)
			native_score_register_unit(&units[len(units)-1])
		}
	}
	roads, walls = scenario.roads, scenario.walls
	wall_health = {}
	for line in walls {
		for y in min(line.y1,line.y2)..=max(line.y1,line.y2) {
			for x in min(line.x1,line.x2)..=max(line.x1,line.x2) { wall_health[y*MAP_W+x] = 100 }
		}
	}
	if terrain_atlas != nil { sdl.DestroyTexture(terrain_atlas); terrain_atlas = nil }
	clear(&terrain_frames)
	load_terrain(game_renderer)
	// Replay FUN_004de150/FUN_004de090 writes after the base map flags load.
	native_unit_grid_rebuild()
	destroy_sprite_atlas(&building_sprites)
	era := "forest"; if scenario.era == "swamp" { era = "swamp" }
	if game_renderer != nil {
		destroy_sprite_atlas(&building_sprites)
		building_sprites = load_sprite_atlas(game_renderer, fmt.tprintf("%shd/units/units_%s_sprites.png", DATA_DIR, era), fmt.tprintf("%shd/units/units_%s_sprites.json", DATA_DIR, era), "other/mine.grp/mine_0")
	}
	entry_x, entry_y = 0, 0
	for unit in units { if friendly(unit.team) { entry_x, entry_y = unit.x, unit.y; break } }
	camera_x, camera_y = entry_x*f32(TILE)-f32(WORLD_W)/2, entry_y*f32(TILE)-(WINDOW_H-HUD_H)/2
	for building in buildings {
		if friendly(building.team) && (building.kind == 40 || building.kind == 41) {
			camera_x = (building.x+1.5)*TILE-f32(WORLD_W)/2
			camera_y = (building.y+1.5)*TILE-(WINDOW_H-HUD_H)/2
			break
		}
	}
	if custom_game_active {
		// 004e7540 prefers the Hall, otherwise the first active local entity.
		// 004e74c0 -> 004dd5b0 uses its tile as the viewport's top-left.
		found:=false
		for entity in scenario.entities {
			if entity.owner!=0 {continue}
			if !found {entry_x,entry_y=entity.x,entity.y;found=true}
			if entity.kind==40 || entity.kind==41 {entry_x,entry_y=entity.x,entity.y;break}
		}
		camera_x,camera_y=entry_x*TILE,entry_y*TILE
	}
	camera_x=clamp(camera_x,0,f32(MAP_W*TILE-WORLD_W))
	camera_y=clamp(camera_y,0,f32(MAP_H*TILE-(WINDOW_H-HUD_H)))
	reset_visibility()
	for cell in 0..<MAP_W*MAP_H {
		if wall_health[cell]<=0 {continue}
		variant:=int(terrain_tiles[cell]&0x7ff)-10
		if variant<0 || variant>=native_wall_variants {place_native_connection(cell%MAP_W,cell/MAP_W,true)
		} else {wall_health[cell]=f32(max(1,int(terrain_tiles[cell]>>11)))}
	}
	reset_ai()
	if custom_game_active {native_game_random_state=scenario.startup_random_state}
	reset_native_depots()
	reset_native_scenario_alerts()
	native_score_enabled=true
	if show_briefing && custom_path=="" {
		start_campaign_briefing_media(race)
	} else {
		stop_campaign_briefing_media()
		set_campaign_music()
	}
	campaign_error = ""
	return true
}

select_campaign :: proc(race: int) {
	campaign_race=clamp(race,0,1)
	campaign_number=clamp(campaign_unlocked[campaign_race],1,12)
	campaign_error=""
	menu_page=2
	load_campaign_selection_art(game_renderer)
}

load_terrain_cells :: proc() -> bool {
 MAP_W,MAP_H=scenario_dimensions(&current_scenario)
 if !valid_map_dimensions(MAP_W,MAP_H) {return false}
 terrain_tiles={};terrain_flags={}
	if !load_native_terrain_tables() {return false}
    if len(current_scenario.editor_tiles)==MAP_W*MAP_H && len(current_scenario.editor_flags)==MAP_W*MAP_H {
        copy(terrain_tiles[:],current_scenario.editor_tiles);copy(terrain_flags[:],current_scenario.editor_flags);return true
    }
	tiles,err := os.read_entire_file(fmt.tprintf("%sart/bgs/%s.vmp",DATA_DIR,current_scenario.layout),context.allocator)
	if err != nil { return false };defer delete(tiles)
	flags,ferr := os.read_entire_file(fmt.tprintf("%sart/bgs/%s.vcm",DATA_DIR,current_scenario.layout),context.allocator)
	if ferr != nil { return false };defer delete(flags)
	if len(tiles)!=MAP_W*MAP_H*2 || len(flags)!=MAP_W*MAP_H*2 {return false}
	for i in 0..<MAP_W*MAP_H {terrain_tiles[i]=read_u16_le(tiles,i*2);terrain_flags[i]=read_u16_le(flags,i*2)}
	for line in current_scenario.roads {apply_native_scenario_line(line,false)}
	for line in current_scenario.walls {apply_native_scenario_line(line,true)}
	return true
}

feature_allowed :: proc(feature: int) -> bool {
	return feature >= 0 && feature < 23 && (current_scenario.allowed & (u32(1)<<u32(feature))) != 0
}

text_at :: proc(r: ^sdl.Renderer, x,y: f32, text: string) {
	if draw_font_text(r,x,y,text) {return}
	c, err := strings.clone_to_cstring(text, context.temp_allocator)
	if err == nil { _ = sdl.RenderDebugText(r,x,y,c) }
}

CAMPAIGN_CANVAS_W :: f32(3840)
CAMPAIGN_CANVAS_H :: f32(2160)

campaign_ui_scale :: proc() -> f32 {
	// Frontend coordinates use the fixed 2160-high canvas. Multiplying this
	// by the gameplay UI scale moves frontend menus beyond the window edges.
	return FRONTEND_SCALE
}

set_campaign_briefing_font_size :: proc() {
	if briefing_font==nil {return}
	// skins.json defines default_font as 80px on the 3840x2160 campaign canvas.
	size:=80*campaign_ui_scale()
	if ttf.GetFontSize(briefing_font)!=size {_=ttf.SetFontSize(briefing_font,size)}
}

campaign_ui_point :: proc(x,y: f32) -> (f32,f32) {
	s:=campaign_ui_scale()
	return x*s,y*s
}

CAMPAIGN_BRIEFING_REVEAL :: f32(1305)

campaign_briefing_continue_bounds :: proc() -> sdl.FRect {
	// 004d37b0 -> 00518400(-50,width) -> 004d3290: navigation starts
	// at -50+24, y=1930, spans width-48, and has four equal columns.
	// 004d3610 is the only populated callback, in the fourth column.
	s:=campaign_ui_scale()
	column_w:=(CAMPAIGN_CANVAS_W-48)*0.25
	return sdl.FRect{(-50+24+3*column_w)*s,1930*s,column_w*s,120*s}
}

finish_campaign_briefing :: proc() {
	transition.Loading(game_renderer,ui_font,"Loading mission...",mission_title,WINDOW_W,WINDOW_H,frontend_background)
	game_started,briefing_screen=true,false
	stop_campaign_briefing_media()
	set_campaign_music()
}

cancel_campaign_briefing :: proc() {
	game_started,briefing_screen=false,false
	menu_page=2
	stop_campaign_briefing_media()
}

draw_campaign_text :: proc(r: ^sdl.Renderer,object: ^ttf.Text,x,y: f32,text: string,dimmed: bool=false,hovered: bool=false) {
	// widgets_default in skins.json applies a black 5x5 drop-text offset;
	// mission rows and their nested labels use that component skin.
	offset:=5*campaign_ui_scale()
	alpha:u8=255
	if dimmed {alpha=128}
	_ = sdl.SetRenderDrawColor(r,0,0,0,alpha)
	draw_font_object(r,object,x+offset,y+offset,text)
	if hovered && !dimmed {
		_ = sdl.SetRenderDrawColor(r,255,210,80,255)
	} else {
		_ = sdl.SetRenderDrawColor(r,255,255,255,alpha)
	}
	draw_font_object(r,object,x,y,text)
}

campaign_text_width :: proc(object: ^ttf.Text,value: string) -> f32 {
	if object==nil {return f32(len(value))*8}
	c,err:=strings.clone_to_cstring(value,context.temp_allocator)
	if err!=nil {return 0}
	_=ttf.SetTextString(object,c,0)
	w,h:i32;_=ttf.GetTextSize(object,&w,&h)
	return f32(w)
}

campaign_text_height :: proc(object: ^ttf.Text,value: string) -> f32 {
	if object==nil {return 16}
	c,err:=strings.clone_to_cstring(value,context.temp_allocator)
	if err!=nil {return 0}
	_=ttf.SetTextString(object,c,0)
	w,h:i32;_=ttf.GetTextSize(object,&w,&h)
	return f32(h)
}

draw_campaign_wrapped_text :: proc(r: ^sdl.Renderer,object: ^ttf.Text,x,y,max_width,line_height: f32,value: string) -> int {
	line:="";line_number:=0;offset:=0
	for offset<len(value) {
		if value[offset]=='\n' {
			if line!="" {draw_campaign_text(r,object,x,y+f32(line_number)*line_height,line);line_number+=1;line=""}
			offset+=1
			continue
		}
		if value[offset]=='\r' {offset+=1;continue}
		if value[offset]==' ' {offset+=1;continue}
		if offset>=len(value) {break}
		end:=offset
		for end<len(value) && value[end]!=' ' && value[end]!='\n' && value[end]!='\r' {end+=1}
		word:=value[offset:end]
		candidate:=word if line=="" else fmt.tprintf("%s %s",line,word)
		if line!="" && campaign_text_width(object,candidate)>max_width {
			draw_campaign_text(r,object,x,y+f32(line_number)*line_height,line)
			line_number+=1;line=word
		} else {line=candidate}
		offset=end
	}
	if line!="" {draw_campaign_text(r,object,x,y+f32(line_number)*line_height,line);line_number+=1}
	return line_number
}

campaign_wrapped_line_count :: proc(object: ^ttf.Text,max_width: f32,value: string) -> int {
	line:="";line_number:=0;offset:=0
	for offset<len(value) {
		if value[offset]=='\n' {
			if line!="" {line_number+=1;line=""}
			offset+=1
			continue
		}
		if value[offset]=='\r' || value[offset]==' ' {offset+=1;continue}
		end:=offset
		for end<len(value) && value[end]!=' ' && value[end]!='\n' && value[end]!='\r' {end+=1}
		word:=value[offset:end]
		candidate:=word if line=="" else fmt.tprintf("%s %s",line,word)
		if line!="" && campaign_text_width(object,candidate)>max_width {
			line_number+=1;line=word
		} else {line=candidate}
		offset=end
	}
	if line!="" {line_number+=1}
	return line_number
}

draw_campaign_mission_button :: proc(r: ^sdl.Renderer, mission: int, x,y,w,h: f32, selected, hovered: bool) {
	// Keep locked future missions visible, but dim and disable their hover state.
	prefix:=campaign_texts[fmt.tprintf("levelprefix_%d",mission)]
	if prefix=="" {prefix=fmt.tprintf("%02d.",mission)}
	mission_name:=campaign_texts[fmt.tprintf("%s_%d_title",race_name(campaign_race),mission)]
	caption:=fmt.tprintf("%s %s",prefix,mission_name)
	clip:=frontend_clip_push(r,{x,y,w,h});defer frontend_clip_pop(r,clip)
	text_w,text_h:=campaign_text_width(menu_text,caption),campaign_text_height(menu_text,caption)
	locked := !campaign_mission_unlocked(campaign_race, mission)
	draw_campaign_text(r,menu_text,x+max(0,(w-text_w)*0.5),y+max(0,(h-text_h)*0.5),caption,locked,hovered && !locked)
}

draw_campaign_menu :: proc(r: ^sdl.Renderer) {
	load_campaign_selection_art(game_renderer)
	set_color(r,12,18,29); _ = sdl.RenderClear(r)
	draw_frontend_background(r,frontend_background)
	s:=campaign_ui_scale()
	// FUN_0047cfb0 centers 1600px and 1400px columns with a 50px gap.
	left_x:=(CAMPAIGN_CANVAS_W-(1600+50+1400))*0.5
	left_y,right_y:=f32(450),f32(440)
	right_x:=left_x+1600+50
	left_screen_x,left_screen_y:=campaign_ui_point(left_x,left_y)
	right_screen_x,right_screen_y:=campaign_ui_point(right_x,right_y)
	left_w,left_h,right_w,right_h:=f32(1600)*s,f32(1480)*s,f32(1400)*s,f32(1480)*s
	// FUN_004d47e0 passes fe_small_01 for the mission column and
	// fe_paper_01 for the details column; use each skin's shipped frame and
	// nine-slice borders from skins.json.
	draw_ui_frame(r,frontend_sprites,"frame_small01",left_screen_x,left_screen_y,left_w,left_h,75,s)
	// FUN_004d47e0 passes the localized faction campaign name as this group's
	// heading ("Human Campaign" or "Orc Campaign").
	campaign_heading:=custom_ui_label("oneplay_orc","Orc Campaign") if campaign_race==1 else custom_ui_label("oneplay_human","Human Campaign")
	heading_x,heading_y:=left_screen_x+80*s,left_screen_y+80*s
	heading_w,heading_h:=campaign_text_width(menu_text,campaign_heading),campaign_text_height(menu_text,campaign_heading)
	heading_x+=max(0,(1440*s-heading_w)*0.5)
	heading_y+=max(0,(120*s-heading_h)*0.5)
	draw_campaign_text(r,menu_text,heading_x,heading_y,campaign_heading)
	// Native padding is 80px on each side, followed by a 120px list heading.
	list_x,list_y:=left_x+80,left_y+80+120
	list_w,list_h:=f32(1440),f32(1200)
	list_screen_x,list_screen_y:=campaign_ui_point(list_x,list_y)
	clip:=sdl.Rect{i32(list_screen_x),i32(list_screen_y),i32(list_w*s),i32(list_h*s)}
	_ = sdl.SetRenderClipRect(r,&clip)
	for mission in 1..=12 {
		x,y:=list_screen_x,list_screen_y+f32(mission-1)*92*s
		hovered:=ui_mouse_x>=x && ui_mouse_x<x+list_w*s && ui_mouse_y>=y && ui_mouse_y<y+92*s
		draw_campaign_mission_button(r,mission,x,y,list_w*s,92*s,mission==campaign_number,hovered)
	}
	_ = sdl.SetRenderClipRect(r,nil)
	// FUN_0047cfb0 draws the FE logo after the mission list and before the
	// details column. Its native atlas key is logo_main.
	map_key:=fmt.tprintf("%s_m%d",race_name(campaign_race),campaign_number)
	logo_w,logo_h:=f32(1200)*s,f32(800)*s
	// FUN_0047cfb0 computes local_bc=(left_width-logo_width)*scale+left_x,
	// with _DAT_00681244=0.5, then places logo_main at param_27+local_bc.
	logo_design_x:=725+f32(1600-1200)*0.5+left_x
	logo_x,logo_y:=campaign_ui_point(logo_design_x,-200)
	draw_atlas_sprite(r,frontend_sprites,"logo_main",logo_x,logo_y,logo_w,logo_h)
	draw_ui_frame(r,frontend_sprites,"frame_paper01",right_screen_x,right_screen_y,right_w,right_h,100,s)
	// The selected mission image comes from the fe_maps atlas inside the
	// right-hand details panel, at the native 1300x950 rectangle.
	map_x,map_y:=campaign_ui_point(right_x+50,right_y+50)
	map_w,map_h:=f32(1300)*s,f32(950)*s
	draw_ui_frame_borders(r,frontend_sprites,"frame_small03",map_x,map_y,map_w,map_h,90,80,90,100,s)
	if campaign_map_atlas.texture!=nil {
		if src,ok:=campaign_map_atlas.frames[map_key];ok {
			_=sdl.RenderTexture(r,campaign_map_atlas.texture,&src,&sdl.FRect{map_x,map_y,map_w,map_h})
		}
	}
	// The native objectives group is (75, 1029, 1250, 376) with a nested
	// (50, 50, 1150, 276) list and 92px row spacing.
	objective_x:=right_x+75
	objective_y:=right_y+1029
	objective_screen_x,objective_screen_y:=campaign_ui_point(objective_x,objective_y)
	objective_w,objective_h:=f32(1250)*s,f32(376)*s
	// The objective child receives fe_transparent in the native selector, so
	// it has no paper frame of its own.
	objective_1:=campaign_texts[fmt.tprintf("%s_%d_objectives_1",race_name(campaign_race),campaign_number)]
	objective_2:=campaign_texts[fmt.tprintf("%s_%d_objectives_2",race_name(campaign_race),campaign_number)]
	objective_clip:=sdl.Rect{i32(objective_screen_x+50*s),i32(objective_screen_y+50*s),i32(1150*s),i32(276*s)}
	_ = sdl.SetRenderClipRect(r,&objective_clip)
	objective_content_x:=objective_screen_x+50*s
	objective_content_y:=objective_screen_y+50*s
	objective_title:=custom_ui_label("menu_objectives_title","Objectives")
	objective_text_width:=1150*s
	objective_row_height:=92*s
	objective_line_count_1:=campaign_wrapped_line_count(menu_text,objective_text_width,objective_1)
	objective_line_count_2:=campaign_wrapped_line_count(menu_text,objective_text_width,objective_2)
	show_objective_title:=objective_line_count_1+objective_line_count_2<3
	// FUN_004d4270 adds a plain label only when the total wrapped objective
	// text is shorter than three rows, then renders each localized objective.
	row_y:=objective_content_y
	if show_objective_title {
		draw_campaign_text(r,menu_text,objective_content_x+4*s,row_y+2*s,objective_title)
		row_y+=objective_row_height
	}
	objective_rows:=[2]string{objective_1,objective_2}
	objective_line_counts:=[2]int{objective_line_count_1,objective_line_count_2}
	for objective,row_index in objective_rows {
		if objective=="" {continue}
		line_count:=objective_line_counts[row_index]
		row_h:=f32(max(1,line_count))*objective_row_height
		visible_h:=min(row_h,objective_content_y+276*s-row_y)
		if visible_h<=0 {row_y+=row_h;continue}
		row_clip:=sdl.Rect{i32(objective_content_x),i32(row_y),i32(objective_text_width),i32(visible_h)}
		_ = sdl.SetRenderClipRect(r,&row_clip)
		_=draw_campaign_wrapped_text(r,menu_text,objective_content_x+4*s,row_y+2*s,objective_text_width-8*s,objective_row_height,objective)
		row_y+=row_h
	}
	_ = sdl.SetRenderClipRect(r,nil)
	button_y:=(CAMPAIGN_CANVAS_H-100-120)*s
	button_x1:=(CAMPAIGN_CANVAS_W-2*800-600)*0.5*s
	button_x2:=(CAMPAIGN_CANVAS_W-2*800-600)*0.5*s+800*s+600*s
	ui_button(r,button_x1,button_y,800*s,120*s,custom_ui_label("oneplay_cancel","Cancel"),false)
	ui_button(r,button_x2,button_y,800*s,120*s,custom_ui_label("oneplay_startgame","Start Game"),false)
	if campaign_error!="" {set_color(r,255,130,110);text_at(r,button_x2,button_y-22,campaign_error)}
}

campaign_click :: proc(x,y: f32) {
	if menu_page==6 {net_lobby_click(x,y);return}
	if startup_splash_screen {advance_startup_splash();return}
	if briefing_screen {
		button:=campaign_briefing_continue_bounds()
		if x>=button.x && x<button.x+button.w && y>=button.y && y<button.y+button.h {finish_campaign_briefing()}
		return
	}
	if menu_page==0 {
		if x>=f32(1520)*campaign_ui_scale() && x<f32(2320)*campaign_ui_scale() {
			if y>=350 && y<390 {menu_page=1}
			if y>=390 && y<430 {_ = load_game()}
			if y>=430 && y<470 {menu_page=3;custom_menu_show_map();campaign_error=""}
			if y>=470 && y<510 {net_lobby_enter()}
			if y>=510 && y<550 {menu_page=5}
			if y>=550 && y<590 {app_quit_requested=true}
		}
		return
	}
	if menu_page==1 {
		if y>=155 && y<600 {
			if x>=210 && x<560 {select_campaign(0)}
			if x>=720 && x<1070 {select_campaign(1)}
		}
		if x>=510 && x<770 && y>=670 && y<710 {menu_page=0}
		return
	}
	if menu_page==3 {custom_menu_click(x,y);return}
	if menu_page==5 {options_menu_click(x,y);return}

	s:=campaign_ui_scale()
	left_x:=(CAMPAIGN_CANVAS_W-(1600+50+1400))*0.5
	list_x,list_y:=left_x+80,f32(450+80+120)
	button_y:=(CAMPAIGN_CANVAS_H-100-120)*s
	button_x1:=(CAMPAIGN_CANVAS_W-2*800-600)*0.5*s
	button_x2:=button_x1+800*s+600*s
	if x>=button_x1 && x<button_x1+800*s && y>=button_y && y<button_y+120*s {menu_page=1;campaign_error="";return}
	if x>=button_x2 && x<button_x2+800*s && y>=button_y && y<button_y+120*s {
		if !campaign_mission_unlocked(campaign_race,campaign_number) {campaign_error="Complete the previous mission to unlock this one.";return}
		_ = open_mission(campaign_race,campaign_number,"",true);return
	}
	if x>=list_x*s && x<(list_x+1440)*s && y>=list_y*s && y<(list_y+1200)*s {
		mission:=int((y/s-list_y)/92)+1
		if mission>=1 && mission<=12 {
			if campaign_mission_unlocked(campaign_race,mission) {
				campaign_number=mission;campaign_error=""
				now:=sdl.GetTicks()
				if campaign_last_mission_clicked==mission && now-campaign_last_mission_click<=500 {
					campaign_last_mission_clicked=-1
					_ = open_mission(campaign_race,mission,"",true)
				} else {campaign_last_mission_clicked=mission;campaign_last_mission_click=now}
			}
			else {campaign_error="Complete the previous mission to unlock this one."}
		}
		return
	}
}

move_window_to_display :: proc(index: int) {
	if game_window==nil {return}
	display_count:i32
	displays:=sdl.GetDisplays(&display_count)
	if displays==nil || display_count<=0 {return}
	display_screen_index=clamp(index,0,int(display_count)-1)
	was_fullscreen:=.FULLSCREEN in sdl.GetWindowFlags(game_window)
	if was_fullscreen {_=sdl.SetWindowFullscreen(game_window,false)}
	bounds:sdl.Rect
	if sdl.GetDisplayBounds(displays[display_screen_index],&bounds) {
		width,height:i32
		_=sdl.GetWindowSize(game_window,&width,&height)
		_=sdl.SetWindowPosition(game_window,bounds.x+(bounds.w-width)/2,bounds.y+(bounds.h-height)/2)
	}
	if was_fullscreen {window_fullscreen=sdl.SetWindowFullscreen(game_window,true)}
	sdl.free(rawptr(displays))
}

options_change_display :: proc(delta: int) {
	if game_window==nil {return}
	display_count:i32
	displays:=sdl.GetDisplays(&display_count)
	if displays==nil || display_count<=0 {return}
	count:=int(display_count)
	display_screen_index=((display_screen_index+delta)%count+count)%count
	was_fullscreen:=.FULLSCREEN in sdl.GetWindowFlags(game_window)
	if was_fullscreen {_=sdl.SetWindowFullscreen(game_window,false)}
	bounds:sdl.Rect
	if sdl.GetDisplayBounds(displays[display_screen_index],&bounds) {
		width,height:i32
		_=sdl.GetWindowSize(game_window,&width,&height)
		_=sdl.SetWindowPosition(game_window,bounds.x+(bounds.w-width)/2,bounds.y+(bounds.h-height)/2)
	}
	if was_fullscreen {window_fullscreen=sdl.SetWindowFullscreen(game_window,true)}
	sdl.free(rawptr(displays))
}

draw_session_overlay :: proc(r: ^sdl.Renderer) {
	if !paused && mission_result == 0 { return }
	if mission_result!=0 {draw_native_scoreboard(r);return}
	if pause_menu_options_open && menu_page==5 {draw_options_menu(r);return}
 draw_pause_menu(r)
}

draw_native_scoreboard :: proc(r: ^sdl.Renderer) {
	key:=fmt.tprintf("FE_scorebg_%s_%s",race_name(native_result_player_race()),"victory" if mission_result==1 else "defeat")
	if result_background_texture==nil || result_background_key!=key {
		if result_background_texture!=nil {sdl.DestroyTexture(result_background_texture)}
		path,_:=strings.clone_to_cstring(fmt.tprintf("%shd/backgrounds/%s.png",DATA_DIR,key),context.temp_allocator)
		result_background_texture=sdlimg.LoadTexture(r,path)
		result_background_key=key
	}
	set_color(r,0,0,0);_ = sdl.RenderClear(r)
	if result_background_texture!=nil {_ = sdl.RenderTexture(r,result_background_texture,nil,&sdl.FRect{0,0,WINDOW_W,WINDOW_H})}
	stats:=native_scoreboard_stats()
	set_color(r,242,222,177)
	draw_font_object(r,menu_text,150,482,custom_ui_label("gameover_text_victory","Victory") if mission_result==1 else custom_ui_label("gameover_text_defeat","Defeat"))
	// FUN_004d99e0 draws rank and score beneath the left ribbon. Its 3840x2160
	// UI coordinates are scaled by 1/3 into the score background's 1280x720 view.
	draw_font_object(r,body_text,67,573,custom_ui_label("gameover_text_rank","Rank"))
	draw_font_object(r,menu_text,67,598,stats.rank)
	draw_font_object(r,body_text,217,573,custom_ui_label("gameover_text_score","Score"))
	draw_font_object(r,menu_text,217,598,fmt.tprintf("%d",stats.score))
	draw_font_object(r,ui_text,925,181,custom_ui_label("gameover_text_you","You"))
	draw_font_object(r,ui_text,1110,181,custom_ui_label("gameover_text_enemy","Enemy"))
	labels:=[6]string{
		custom_ui_label("gameover_text_enemy_units_destroyed","Enemy Units Destroyed"),
		custom_ui_label("gameover_text_units_trained","Units Trained"),
		custom_ui_label("gameover_text_gold_mined","Gold Mined"),
		custom_ui_label("gameover_text_lumber_harvested","Lumber Harvested"),
		custom_ui_label("gameover_text_structures_destroyed","Structures Destroyed"),
		custom_ui_label("gameover_text_structures_built","Structures Built"),
	}
	you:=[6]int{stats.units_destroyed_you,stats.units_trained_you,stats.gold_mined_you,stats.lumber_harvested_you,stats.structures_destroyed_you,stats.structures_built_you}
	enemy:=[6]int{stats.units_destroyed_enemy,stats.units_trained_enemy,stats.gold_mined_enemy,stats.lumber_harvested_enemy,stats.structures_destroyed_enemy,stats.structures_built_enemy}
	for index in 0..<6 {
		y:=f32(218+index*57)
		text_at(r,550,y,labels[index])
		draw_font_object(r,body_text,945,y,fmt.tprintf("%d",you[index]))
		draw_font_object(r,body_text,1135,y,fmt.tprintf("%d",enemy[index]))
	}
	draw_ranked_result(r)
}
