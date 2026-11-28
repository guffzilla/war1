package warcraft1

import "core:fmt"
import "core:os"
import "core:strings"
import editor "../../shared/editor"
import maps "../../shared/maps"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

Editor_Assets :: struct {tiles: [dynamic]editor.Tile,kinds: [dynamic]editor.Kind,settings_owner: int}
editor_tile_category :: proc(data: rawptr,tile: editor.Tile) -> int {
 if tile.flags&12!=0 {return 6}
 if tile.flags&0x80!=0 {return 2}
 if tile.flags&0x40!=0 && current_scenario.era!="dung" {return 4}
 return 1 if tile.flags==0 else 7
}
editor_can_place :: proc(data: rawptr,d: ^maps.Document,e: maps.Entity,skip: int) -> string {
 width,height:=1,1
 blocked:=u16(0x3cc)
 if e.kind>=32 && e.kind<=50 {width,height=original_building_size(e.kind);blocked=0x3dc}
 if e.x<0 || e.y<0 || e.x+width>d.width || e.y+height>d.height {return "Object footprint extends beyond the map."}
 for y in e.y..<e.y+height {for x in e.x..<e.x+width {
  if d.flags[y*d.width+x]&blocked!=0 {return "This object cannot be placed on the selected Warcraft I terrain."}
 }}
 return ""
}
editor_structure :: proc(data: rawptr,d: ^maps.Document,x,y,mode,owner: int) -> string {
 old_width,old_height:=MAP_W,MAP_H;MAP_W,MAP_H=d.width,d.height;defer {MAP_W,MAP_H=old_width,old_height}

 if mode!=0 && owner>=4 {return "Assign roads and walls to a player before placing them."}
 if mode!=0 && (len(d.roads)>=4096 || len(d.walls)>=4096) {return "Road/wall segment limit reached."}
 old_tiles,old_flags,old_health:=terrain_tiles,terrain_flags,wall_health
 defer {terrain_tiles=old_tiles;terrain_flags=old_flags;wall_health=old_health}
 copy(terrain_tiles[:],d.tiles);copy(terrain_flags[:],d.flags)
 if mode==0 {
  cell:=y*d.width+x
  if terrain_flags[cell]&15==0 {return "No road or wall at that tile."}
  a:=cast(^Editor_Assets)data
  ground:=u16(0)
  for tile in a.tiles {if tile.flags==0 && tile.id&0x7ff<10 {ground=tile.id;break}}
  terrain_tiles[cell]=ground;terrain_flags[cell]&=~u16(15)
  for lines in ([](^[dynamic]maps.Line){&d.roads,&d.walls}) {
   owners:=make([]int,d.width*d.height,context.temp_allocator);for &o in owners {o=-1}
   for line in lines^ {
    xx,yy:=line.x1,line.y1
    dx:=1 if line.y2<=line.y1 else 0;dy:=1 if line.y2>line.y1 else 0
    for {
     if xx>=0 && yy>=0 && xx<d.width && yy<d.height && !(xx==x && yy==y) {owners[yy*d.width+xx]=line.owner}
     xx+=dx;yy+=dy;if xx>line.x2 || yy>line.y2 {break}
    }
   }
   clear(lines)
   for own,i in owners {if own>=0 {append(lines,maps.Line{i%d.width,i/d.width,i%d.width,i/d.width,own})}}
  }
  for yy in max(0,y-1)..=min(d.height-1,y+1) {for xx in max(0,x-1)..=min(d.width-1,x+1) {native_connection_cell(xx,yy,false);native_connection_cell(xx,yy,true)}}
 } else {
  wall:=mode==2;flags:=scenario_line_flags(u8(owner),wall)
  if d.flags[y*d.width+x]&15==flags {return "That connection is already present."}
  line:=maps.Line{x,y,x,y,owner}
  if wall {append(&d.walls,line)} else {append(&d.roads,line)}
  apply_native_scenario_line(Scenario_Line{x,y,x,y,u8(owner)},wall)
 }
 copy(d.tiles,terrain_tiles[:]);copy(d.flags,terrain_flags[:]);return ""
}
editor_faction_kind :: proc(kind,race: int) -> int {if kind<14 || kind>=32 && kind<=49 || kind>=52 && kind<=55 {return (kind&~1)|race};return kind}
editor_region_repair :: proc(data: rawptr,d: ^maps.Document,x,y,width,height: int) -> string {
 old_width,old_height:=MAP_W,MAP_H;MAP_W,MAP_H=d.width,d.height;defer {MAP_W,MAP_H=old_width,old_height}

 old_tiles,old_flags:=terrain_tiles,terrain_flags;defer {terrain_tiles=old_tiles;terrain_flags=old_flags}
 copy(terrain_tiles[:],d.tiles);copy(terrain_flags[:],d.flags)
 for yy in max(0,y-1)..=min(d.height-1,y+height) {for xx in max(0,x-1)..=min(d.width-1,x+width) {native_connection_cell(xx,yy,false);native_connection_cell(xx,yy,true)}}
 copy(d.tiles,terrain_tiles[:]);return ""
}
editor_import_scenario :: proc(data: rawptr,path: string) -> (maps.Document,string) {
 old_width,old_height:=MAP_W,MAP_H;defer {MAP_W,MAP_H=old_width,old_height}
 info,err:=os.stat(path,context.temp_allocator);if err!=nil || info.size>1024*1024 {return {},"Scenario is missing or exceeds 1 MiB."}
 bytes,read_error:=os.read_entire_file(path,context.allocator);if read_error!=nil {return {},"Could not read scenario."};defer delete(bytes)
 // The one_* files are randomized custom-map templates, not authored scenario
 // records. Let the same generator used by the game resolve their block lists.
 lower_path:=strings.to_lower(path,context.temp_allocator)
 if strings.contains(lower_path,"one_") {
  old_scenario,old_tiles,old_flags,old_health:=current_scenario,terrain_tiles,terrain_flags,wall_health
  old_rng_state,old_rng_seeded,old_selection_pending:=custom_map_rng_state,custom_map_rng_seeded,custom_map_selection_pending
  old_army_counts,old_legacy_reading:=custom_army_counts,net_reading_legacy_map
  defer {
   current_scenario=old_scenario;terrain_tiles=old_tiles;terrain_flags=old_flags;wall_health=old_health
   custom_map_rng_state,custom_map_rng_seeded,custom_map_selection_pending=old_rng_state,old_rng_seeded,old_selection_pending
   custom_army_counts=old_army_counts;net_reading_legacy_map=old_legacy_reading
  }
  net_reading_legacy_map=true
  seed:u32=0x57434131
  scenario,error:=make_custom_scenario(path,0,1,1,&seed)
  if error!="" {release_scenario(&scenario);return {},error}
  defer release_scenario(&scenario)
  old_tables:=editor_detach_tables();defer editor_restore_tables(old_tables)
  current_scenario=scenario
  if !load_terrain_cells() {return {},"Could not load the custom map's terrain data."}
  return editor_document_from_scenario(&scenario),""
 }
 scenario,error:=decode_scenario(bytes,0,1);if error!="" {release_scenario(&scenario);return {},error};defer release_scenario(&scenario)
 old_scenario,old_tiles,old_flags,old_health:=current_scenario,terrain_tiles,terrain_flags,wall_health
 defer {current_scenario=old_scenario;terrain_tiles=old_tiles;terrain_flags=old_flags;wall_health=old_health}
 old_tables:=editor_detach_tables();defer editor_restore_tables(old_tables)
 current_scenario=scenario
 if !load_terrain_cells() {return {},"Could not load the scenario's terrain data."}
 d:=editor_document_from_scenario(&scenario)
 return d,""
}
editor_document_from_scenario :: proc(s: ^Scenario) -> maps.Document {
 era:=0;if s.era=="swamp" {era=1};if s.era=="dung" {era=2}
 width,height:=scenario_dimensions(s)
 d:=maps.Document{version=1,game_id=strings.clone("warcraft1"),name=strings.clone("Untitled Warcraft I Map"),era=era,width=width,height=height,tiles=make([]u16,width*height),flags=make([]u16,width*height)}
 copy(d.tiles,terrain_tiles[:]);copy(d.flags,terrain_flags[:])
 for e in s.entities {append(&d.units,maps.Entity{int(e.x),int(e.y),e.kind,int(e.owner),max(0,e.gold)})}
 for line in s.roads {append(&d.roads,maps.Line{line.x1,line.y1,line.x2,line.y2,int(line.owner)})}
 for line in s.walls {append(&d.walls,maps.Line{line.x1,line.y1,line.x2,line.y2,int(line.owner)})}
 for i in 0..<5 {d.resources[i]={s.gold[i],s.wood[i],0}}
 maps.Configure_Players(&d)
 d.warcraft1.present=true;d.warcraft1.allowed=s.allowed
 for upgrade in 0..<10 {for player in 0..<5 {d.warcraft1.upgrades[upgrade][player]=s.upgrades[upgrade][player]}}
 for player in 0..<5 {d.warcraft1.training_targets[player]=s.worker_training_targets[player]}
 d.warcraft1.production_periods=s.ai_production_periods
 append(&d.warcraft1.routes,..s.ai_route_words[:])
 d.warcraft1.recruit_threshold=s.ai_recruit_threshold;d.warcraft1.recruit_interval=s.ai_recruit_interval
 d.warcraft1.recruit_departures=s.ai_recruit_departures;d.warcraft1.recruit_limit=s.ai_recruit_limit
 for player in 0..<4 {if s.control_types[player]==2 {d.players[player].control=2}}
 return d
}
editor_draw_tile :: proc(data: rawptr,r: ^sdl.Renderer,tile: u16,dst: sdl.FRect) {
 index:=int(tile&0x7ff);if index>=len(terrain_frames) {return}
 src:=terrain_frames[index];target:=dst;_=sdl.RenderTexture(r,terrain_atlas,&src,&target)
}
editor_draw_unit :: proc(data: rawptr,r: ^sdl.Renderer,e: maps.Entity,dst: sdl.FRect) {
 key:=sprite_for_kind(e.kind);if e.kind==50 {key="other/mine.grp/mine_0"}
 atlas:=atlas_for_sprite(key,e.kind>=32 && e.kind<=50)
 src,ok:=atlas.frames[key];if !ok || atlas.texture==nil {return}
 scale:=min(dst.w/src.w,dst.h/src.h)
 target:=sdl.FRect{dst.x+(dst.w-src.w*scale)/2,dst.y+dst.h-src.h*scale,src.w*scale,src.h*scale}
 owner:=u8(e.owner);if e.owner==4 || e.kind==50 {owner=255}
 graphics_draw_team_sprite(r,atlas,key,owner,target,.NONE,true)
}
editor_validate :: proc(data: rawptr,d: ^maps.Document) -> string {
 a:=cast(^Editor_Assets)data
 for tile in d.tiles {if int(tile&0x7ff)>=len(terrain_frames) || terrain_frames[int(tile&0x7ff)].w==0 {return "Map contains an invalid Warcraft I terrain tile."}}
 for e in d.units {
  found:=false
  for k in a.kinds {if k.id==e.kind {found=true;if e.x+k.w>d.width || e.y+k.h>d.height {return "An object footprint extends beyond the map."};if placement_error:=editor_can_place(data,d,e,-1);placement_error!="" {return placement_error};break}}
  if !found {return "Map contains an unsupported Warcraft I object."}
 }
 return ""
}
Run_Editor :: proc(window: ^sdl.Window,initial_path: string="") -> (play_path,error: string) {
 Arena_Reset();game_window=window
 if !configure_data_directory() {return "","Warcraft I installation selection was cancelled."}
 _=load_preferences();init_native_cursor();defer destroy_native_cursor()
 if !ttf.Init() {return "","Could not initialize editor fonts."};defer ttf.Quit()
 r:=sdl.CreateRenderer(window,nil);if r==nil {return "","Could not create editor renderer."};defer sdl.DestroyRenderer(r)
 _=sdl.SetRenderVSync(r,1);game_renderer=r
 font_path,_:=strings.clone_to_cstring(fmt.tprintf("%sfonts/BLQ55.ttf",DATA_DIR),context.temp_allocator)
 font:=ttf.OpenFont(font_path,16);if font==nil {return "","Could not load editor font."};defer ttf.CloseFont(font)
 resumed: maps.Document;defer maps.Destroy(&resumed)
 selected_era: int
 if initial_path!="" {
  load_error: string;resumed,load_error=maps.Load(initial_path,"warcraft1");if load_error!="" {return "",load_error}
  selected_era=resumed.era
 } else {selected_era=editor.Choose_Tileset(window,r,font,"Warcraft I Map Editor",[]string{"Forest","Swamp","Dungeon"})}
 if selected_era<0 {return "",""}
 current_scenario,error=load_scenario(0,1)
 if error!="" {return "",error};defer release_scenario(&current_scenario)
 era_names:=[3]string{"forest","swamp","dung"}
 found:=current_scenario.era==era_names[selected_era]
 for race in 0..<2 {if found {break};for mission in 1..=12 {
  candidate,load_error:=load_scenario(race,mission)
  if load_error!="" {continue}
  if candidate.era==era_names[selected_era] {release_scenario(&current_scenario);current_scenario=candidate;found=true;break}
  release_scenario(&candidate)
 }}
 if !found {return "","The selected Warcraft I tileset has no installed map template."}
 load_game_art(r);load_terrain(r)
 unit_era:="swamp" if selected_era==1 else "forest"
 building_sprites=load_sprite_atlas(r,fmt.tprintf("%shd/units/units_%s_sprites.png",DATA_DIR,unit_era),fmt.tprintf("%shd/units/units_%s_sprites.json",DATA_DIR,unit_era),"other/mine.grp/mine_0")
 defer destroy_game_textures()
 if terrain_atlas==nil || human_sprites.texture==nil || building_sprites.texture==nil {return "","Could not load Warcraft I editor graphics."}
 a: Editor_Assets
 defer {for k in a.kinds {delete(k.name)};delete(a.kinds);delete(a.tiles)}
 for kind in 0..<56 {
  key:=sprite_for_kind(kind);if kind==50 {key="other/mine.grp/mine_0"}
  atlas:=atlas_for_sprite(key,kind>=32 && kind<=50)
  if _,ok:=atlas.frames[key];!ok {continue}
  w,h:=1,1;if kind>=32 && kind<=50 {w,h=original_building_size(kind)}
  append(&a.kinds,editor.Kind{kind,w,h,strings.clone(key)})
 }
 a.tiles=editor_tiles_for_era(era_names[selected_era],terrain_frames[:])
 if len(a.tiles)==0 || len(a.kinds)==0 {return "","No valid Warcraft I editor palette was found."}
 d:=editor_document_from_scenario(&current_scenario)
 if initial_path!="" {maps.Destroy(&d);d=resumed;resumed={}} else {d.warcraft1.allowed=0x7fffff}
 defer maps.Destroy(&d)
 feature_names:=[23]string{"Footman / Grunt","Peasant / Peon","Catapult","Knight / Raider","Archer / Spearman","Conjurer / Warlock","Cleric / Necrolyte","Farm","Barracks","Church / Temple","Tower","Town Hall","Lumber Mill","Stable / Kennel","Blacksmith","Healing / Raise Dead","Vision","Protection","Creature summoning","Rain spell","Elemental summoning","Roads","Walls"}
 feature_items: [23]editor.Kind;for name,i in feature_names {feature_items[i]={i,1,1,name}}
 level_items:=[4]editor.Kind{{0,1,1,"Ranged weapons"},{1,1,1,"Melee weapons"},{2,1,1,"Mounted unit training"},{9,1,1,"Armor"}}
 spell_items:=[6]editor.Kind{{3,1,1,"Creature summoning"},{4,1,1,"Rain spell"},{5,1,1,"Elemental summoning"},{6,1,1,"Healing / Raise Dead"},{7,1,1,"Vision"},{8,1,1,"Protection"}}
 bool_field:=[1]editor.Property{{"Enabled (0 = no, 1 = yes)",0,1,1}};level_field:=[1]editor.Property{{"Starting level",0,2,1}}
 settings:=[3]editor.Settings_Page{
  {title="Available units, buildings and spells",help="Warcraft I availability is global for the map. Faction pairs share each flag.",footer="Normal building and research prerequisites still apply.",reset_label="Allow all map features",items=feature_items[:],properties=bool_field[:],value=editor_feature_value,change=editor_feature_change,reset=editor_reset_features},
  {title="Starting weapon and armor upgrades",help="Starting research applies to the selected player.",footer="Levels range from 0 to 2 and are saved in the Warcraft I Arena map.",reset_label="Reset player's upgrade levels",items=level_items[:],properties=level_field[:],value=editor_upgrade_value,change=editor_upgrade_change,reset=editor_reset_upgrades},
  {title="Starting spells",help="Choose which spell research the selected player starts with.",footer="0 means unresearched; 1 means researched. Availability is edited separately.",reset_label="Reset player's spell research",items=spell_items[:],properties=bool_field[:],value=editor_upgrade_value,change=editor_upgrade_change,reset=editor_reset_spells},
 }
 b:=editor.Backend{data=&a,game_id="warcraft1",tiles=a.tiles[:],kinds=a.kinds[:],draw_tile=editor_draw_tile,draw_unit=editor_draw_unit,validate=editor_validate,native_pattern="wcamap;bin",import_native=editor_import_scenario,faction_kind=editor_faction_kind,structure=editor_structure,can_place=editor_can_place,paint_terrain=editor_paint_terrain,tile_category=editor_tile_category}
 b.settings=settings[:];b.settings_prepare=editor_settings_prepare
 b.region_repair=editor_region_repair
 tilesets:=[3]string{"Forest","Swamp","Dungeon"};b.tilesets=tilesets[:];b.load_tileset=editor_load_tileset
 if initial_path!="" {if validation_error:=editor_validate(&a,&d);validation_error!="" {return "",validation_error}}
 return editor.Run(window,r,font,b,&d,initial_path),""
}

make_editor_scenario :: proc(path: string,race: int) -> (Scenario,string) {
 d,error:=maps.Load(path,"warcraft1");if error!="" {return {},error};defer maps.Destroy(&d)
 indices:=[3]int{32,56,80};terrain_index:=indices[d.era]
 era,layout,_:=terrain_reference(terrain_index)
 s:=Scenario{width=d.width,height=d.height,race=race,number=1,allowed=0x7fffff,era=era,layout=layout,terrain_index=terrain_index,terrain_resource_id=terrain_resource_for_index(terrain_index),directive=strings.clone("Defeat your opponents"),editor_tiles=make([]u16,len(d.tiles)),editor_flags=make([]u16,len(d.flags))}
 copy(s.editor_tiles,d.tiles);copy(s.editor_flags,d.flags)
 for i in 0..<5 {s.gold[i]=d.resources[i].gold;s.wood[i]=d.resources[i].lumber;s.control_types[i]=1}
 s.control_types[0]=0;s.control_types[4]=2
 if d.warcraft1.present {
  s.allowed=d.warcraft1.allowed;s.ai_production_periods=d.warcraft1.production_periods
  for upgrade in 0..<10 {for player in 0..<5 {s.upgrades[upgrade][player]=d.warcraft1.upgrades[upgrade][player]}}
  for player in 0..<5 {s.worker_training_targets[player]=d.warcraft1.training_targets[player]}
  append(&s.ai_route_words,..d.warcraft1.routes[:])
  s.ai_recruit_threshold=d.warcraft1.recruit_threshold;s.ai_recruit_interval=d.warcraft1.recruit_interval
  s.ai_recruit_departures=d.warcraft1.recruit_departures;s.ai_recruit_limit=d.warcraft1.recruit_limit
 }
 if d.players_configured {s.editor_teams_configured=true;for p,i in d.players {s.editor_teams[i]=u8(p.team);if i<4 {s.control_types[i]=0 if i==0 else 1}}}
 for e in d.units {
  if d.players_configured && e.owner<4 && d.players[e.owner].control>=2 {continue}
  append(&s.entities,Scenario_Entity{x=f32(e.x),y=f32(e.y),kind=e.kind,owner=u8(e.owner),gold=e.value})
 }
 for line in d.roads {append(&s.roads,Scenario_Line{line.x1,line.y1,line.x2,line.y2,u8(line.owner)})}
 for line in d.walls {append(&s.walls,Scenario_Line{line.x1,line.y1,line.x2,line.y2,u8(line.owner)})}
 if net_session_active && net_lobby.loading {
  s.control_types={2,2,2,2,2,2,2,2,2};s.objective_flags=1
  for p,slot in net_lobby.players {if p.occupied {s.control_types[slot]=0} else {s.gold[slot]=0;s.wood[slot]=0}}
  i:=0
  for i<len(s.entities) {
   e:=&s.entities[i]
   if e.owner==4 || e.kind==50 {e.owner=u8(NET_MAX_PLAYERS)}
   else if e.owner<4 {if !net_lobby.players[e.owner].occupied {ordered_remove(&s.entities,i);continue};e.kind=custom_race_kind(e.kind,int(net_lobby.players[e.owner].race))}
   i+=1
  }
  for &line in s.roads {if line.owner==4 {line.owner=u8(NET_MAX_PLAYERS)}}
  for &line in s.walls {if line.owner==4 {line.owner=u8(NET_MAX_PLAYERS)}}
 }
 return s,""
}

editor_map_race :: proc(path: string) -> int {
 d,error:=maps.Load(path,"warcraft1");if error!="" {return 0};defer maps.Destroy(&d)
 for e in d.units {if e.owner==0 && (e.kind==2 || e.kind==3 || e.kind>=32 && e.kind<=49) {return e.kind&1}}
 return 0
}
