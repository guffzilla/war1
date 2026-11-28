package warcraft2

import "core:fmt"
import "core:os"
import "core:strings"
import editor "../../shared/editor"
import maps "../../shared/maps"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"
import ttf "vendor:sdl3/ttf"

Editor_Assets :: struct {terrain: ^sdl.Texture,cv4: []u8,units: Unit_Assets,base_rules: []Unit_Rule,base_unit_data,base_upgrade_data: []u8,settings_owner: int,data_dir: string,catalog: []Frontend_Scenario_Map,research_items,spell_items,training_items: [dynamic]editor.Kind,tiles: [dynamic]editor.Tile,kinds: [dynamic]editor.Kind,terrain_rng: u32}
editor_draw_tile :: proc(data: rawptr,r: ^sdl.Renderer,tile: u16,dst: sdl.FRect) {
 a:=cast(^Editor_Assets)data;offset:=int(tile>>4)*42+int(tile&15)*2
 if offset+2>len(a.cv4) {return}
 index:=int(u16le(a.cv4,offset));src:=sdl.FRect{f32(index%16)*32,f32(index/16)*32,32,32};target:=dst
 _=sdl.RenderTexture(r,a.terrain,&src,&target)
}
editor_draw_unit :: proc(data: rawptr,r: ^sdl.Renderer,e: maps.Entity,dst: sdl.FRect) {
 a:=cast(^Editor_Assets)data
 if e.kind==94 || e.kind==95 {rect:=dst;_=sdl.SetRenderDrawColor(r,255,205,75,255);_=sdl.RenderRect(r,&rect);_=sdl.RenderLine(r,dst.x,dst.y,dst.x+dst.w,dst.y+dst.h);return}
 unit:=Placed_Unit{kind=u8(e.kind),owner=u8(e.owner)}
 w,_:=unit_footprint(&a.units,unit.kind);scale:=dst.w/f32(max(1,w))
 motion:=initialize_unit_motion(&a.units,unit)
 _=draw_unit(r,&a.units,unit,motion,true,-dst.x/scale,-dst.y/scale,scale)
}
editor_validate :: proc(data: rawptr,d: ^maps.Document) -> string {
 a:=cast(^Editor_Assets)data
 old:=make([]Unit_Rule,len(a.units.rules),context.temp_allocator);copy(old,a.units.rules)
 success:=false;defer {if !success {copy(a.units.rules,old)}}
 copy(a.units.rules,a.base_rules)
 unit_data:=maps.Native_Section(d,"UDTA")
 if len(unit_data)>0 {
  if len(unit_data)<2 {return "Invalid native unit-rule section."}
  if u16le(unit_data,0)==0 && !apply_map_unit_overrides(&a.units,unit_data[2:]) {return "Invalid native unit-rule overrides."}
 }
 for tile in d.tiles {if int(tile>>4)*42+int(tile&15)*2+2>len(a.cv4) {return "Map contains an invalid terrain tile."}}
 starts: [8]bool
 for e in d.units {
  if e.kind==94 || e.kind==95 {
   if e.owner>=8 {return "Starting locations must belong to Players 1 through 8."}
   if starts[e.owner] {return "Each player can have only one starting location."};starts[e.owner]=true
  }
  found:=false
  for k in a.kinds {if k.id==e.kind {found=true;w,h:=unit_footprint(&a.units,u8(e.kind));if w>16 || h>16 || e.x+w>d.width || e.y+h>d.height {return "An object footprint extends beyond the map."};break}}
  if !found {return "Map contains an unsupported Warcraft II object."}
 }
 for &k in a.kinds {k.w,k.h=unit_footprint(&a.units,u8(k.id))}
 success=true;return ""
}
editor_import_pud :: proc(data: rawptr,path: string) -> (maps.Document,string) {return maps.Read_PUD(path)}
editor_faction_kind :: proc(kind,race: int) -> int {if kind==94 || kind==95 {return 94+race};return int(worker_faction_kind(u8(kind),u8(race)))}
// Original editor 0040f8a0: native anchor alignment, terrain masks,
// coastline coverage, and resource/depot spacing. Other object overlap is
// handled by the shared editor, separately from these recovered rules.
editor_can_place :: proc(data: rawptr,d: ^maps.Document,e: maps.Entity,skip: int) -> string {
 a:=cast(^Editor_Assets)data;k:=e.kind
 w,h:=unit_footprint(&a.units,u8(k))
 if e.x<0 || e.y<0 || e.x+w>d.width || e.y+h>d.height {return "Object footprint extends beyond the map."}
 if k==94 || k==95 {
  if e.owner>=8 {return "Starting locations must belong to Players 1 through 8."}
  for other,i in d.units {if i!=skip && other.owner==e.owner && (other.kind==94 || other.kind==95) {return "Each player can have only one starting location. Move the existing marker or assign a different owner."}}
 }
 if (k>25 && k<44 || k==56 || k==22 || k==35) && (e.x|e.y)&1!=0 {return "This unit requires an even tile anchor."}
 if (k==86 || k==87 || k==93) && e.x&e.y&1==0 {return "Oil resources and platforms require an odd tile anchor."}
 mask:=u16(0);spacing,spacing_kind:=0,0
 if (k<26 || k>39) || k==35 {
  if (k<40 || k>43) && k!=56 && k!=22 && k!=35 {
   if k<58 || k==94 || k==95 {mask=0xc2}
   else if k>57 && k<105 {
    coast:=k==72 || k==73 || k==84 || k==85 || k==78 || k==79
    if coast {
     mask=0x11;coverage:=u16(0)
     for yy in 0..<h {for xx in 0..<w {
      flags:=d.flags[(e.y+yy)*d.width+e.x+xx];coverage|=flags&0x42
      if flags&0x11!=0 {return "This structure requires a clear coastline footprint."}
     }}
     if coverage!=0x42 {return "This structure must span both water and shore."}
    } else if k==86 || k==87 || k==93 {mask=3}
    else {mask=0xd2}
    if k==74 || k==75 || k>=88 && k<=91 {spacing=3;spacing_kind=1}
    if k==92 {spacing=3;spacing_kind=2}
    if k==72 || k==73 || k==84 || k==85 {spacing=4;spacing_kind=3}
    if k==86 || k==87 || k==93 {spacing=4;spacing_kind=4}
   }
  }
 } else {mask=3}
 if spacing>0 {for other,i in d.units {if i==skip {continue}
  o:=other.kind
  relevant:=o==92 if spacing_kind==1 else o==74 || o==75 || o>=88 && o<=91 if spacing_kind==2 else o==86 || o==87 || o==93 if spacing_kind==3 else o==72 || o==73 || o==84 || o==85
  if !relevant {continue}
  ow,oh:=unit_footprint(&a.units,u8(o))
  if e.x-spacing<other.x+ow && e.x+w+spacing>other.x && e.y-spacing<other.y+oh && e.y+h+spacing>other.y {return "That depot or resource is inside the native spacing limit."}
 }}
 for yy in 0..<h {for xx in 0..<w {if d.flags[(e.y+yy)*d.width+e.x+xx]&mask!=0 {return "This object cannot be placed on that terrain."}}}
 return ""
}
editor_export_pud :: proc(d: ^maps.Document,path: string) -> string {
 cv4,err:=os.read_entire_file(fmt.tprintf("analysis/terrain/%d.cv4",d.era),context.allocator)
 if err!=nil {return "Could not load native terrain metadata."};defer delete(cv4)
 regions,error:=maps.Warcraft2_Regions(d,cv4);if error!="" {return error};defer delete(regions)
 return maps.PUD_Export(d,path,regions)
}
Run_Editor :: proc(window: ^sdl.Window,initial_path: string="") -> (play_path,error: string) {
 Arena_Reset()
 data_dir:="Warcraft II Remastered/x86/Data"
 if env,ok:=os.lookup_env("WAR2ARENA_DATA",context.temp_allocator);ok {data_dir=env}
 for arg,i in os.args {if strings.has_prefix(arg,"--data-dir=") {data_dir=arg[len("--data-dir="):]} else if arg=="--data-dir" && i+1<len(os.args) {data_dir=os.args[i+1]}}
 data_dir=strings.clone(data_dir);defer delete(data_dir)
 init_game_cursors(window,data_dir);defer destroy_game_cursors()
 entries:=make([dynamic]Frontend_Scenario_Map)
 // The existing collector owns cloned names and paths.
 frontend_collect_scenario_maps(fmt.tprintf("%s/Maps",data_dir),&entries)
 frontend_sort_scenario_maps(entries[:])
 defer {for entry in entries {delete(entry.name);delete(entry.path)};delete(entries)}
 if len(entries)==0 {return "","Warcraft II maps are missing from the configured installation."}
 world,ok:=load_pud(entries[0].path);if !ok {return "","Could not read the Warcraft II editor template."};defer destroy_pud(&world)
 if !ttf.Init() {return "","Could not initialize editor fonts."};defer ttf.Quit()
 r:=sdl.CreateRenderer(window,nil);if r==nil {return "","Could not create editor renderer."};defer sdl.DestroyRenderer(r)
 _=sdl.SetRenderVSync(r,1)
 font_path,_:=strings.clone_to_cstring(fmt.tprintf("%s/Font/BLQ55.ttf",data_dir),context.temp_allocator)
 font:=ttf.OpenFont(font_path,16)
 if font==nil {return "","Could not load editor font."};defer ttf.CloseFont(font)
 resumed: maps.Document;defer maps.Destroy(&resumed)
 selected_era: int
 if initial_path!="" {
  load_error: string;resumed,load_error=maps.Load(initial_path,"warcraft2");if load_error!="" {return "",load_error}
  selected_era=resumed.era
 } else {selected_era=editor.Choose_Tileset(window,r,font,"Warcraft II Map Editor",[]string{"Forest","Winter","Wasteland","Swamp"})}
 if selected_era<0 {return "",""}
 found:=false;source_path:=""
 for entry in entries {candidate,loaded:=load_pud(entry.path);if loaded && candidate.era==selected_era {destroy_pud(&world);world=candidate;found=true;source_path=entry.path;break};if loaded {destroy_pud(&candidate)}}
 if !found {return "","The selected Warcraft II tileset has no installed map template."}
 a:=Editor_Assets{terrain_rng=1,data_dir=data_dir,catalog=entries[:]}
 a.cv4,_=os.read_entire_file(fmt.tprintf("analysis/terrain/%d.cv4",world.era),context.allocator);defer {delete(a.cv4)}
 if len(a.cv4)==0 || len(a.cv4)%42!=0 {return "","Warcraft II generated terrain is unavailable."}
 image,_:=strings.clone_to_cstring(fmt.tprintf("analysis/terrain/%d.png",world.era),context.temp_allocator)
 a.terrain=img.LoadTexture(r,image);if a.terrain==nil {return "","Could not load Warcraft II terrain graphics."};defer {if a.terrain!=nil {sdl.DestroyTexture(a.terrain)}}
 a.units,ok=load_unit_assets(r,world.era,data_dir);defer destroy_unit_assets(&a.units)
 if !ok {return "","Could not load Warcraft II editor unit graphics."}
 a.base_unit_data,_=os.read_entire_file(fmt.tprintf("%s/Rez/unitdata.dat",data_dir),context.allocator);defer delete(a.base_unit_data)
 if len(a.base_unit_data)!=5948 {return "","Could not load native Warcraft II unit-property defaults."}
 a.base_upgrade_data,_=os.read_entire_file(fmt.tprintf("%s/Rez/upgrades.dat",data_dir),context.allocator);defer delete(a.base_upgrade_data)
 if len(a.base_upgrade_data)!=780 {return "","Could not load native Warcraft II research defaults."}
 a.base_rules=make([]Unit_Rule,len(a.units.rules));copy(a.base_rules,a.units.rules);defer delete(a.base_rules)
 defer {for k in a.kinds {delete(k.name)};delete(a.kinds);delete(a.tiles)}
 for kind in 0..<127 {
  if kind!=94 && kind!=95 && a.units.sprites[kind].sprite=="" {continue}
  w,h:=unit_footprint(&a.units,u8(kind))
  append(&a.kinds,editor.Kind{kind,max(1,w),max(1,h),strings.clone("Starting Location" if kind==94 || kind==95 else hud_unit_name(&a.units,u8(kind)))})
 }
 editor_settings_items(&a,data_dir)
 defer {for k in a.research_items {delete(k.name)};for k in a.training_items {delete(k.name)};delete(a.research_items);delete(a.spell_items);delete(a.training_items)}
 a.tiles=editor_tiles_for_era(&a,world.era,a.cv4)
 if len(a.tiles)==0 {return "","No valid Warcraft II terrain palette was found."}
 d,document_error:=maps.Read_PUD(source_path)
 if document_error!="" {return "",document_error}
 if initial_path!="" {maps.Destroy(&d);d=resumed;resumed={}}
 defer maps.Destroy(&d)
 if validation_error:=editor_validate(&a,&d);validation_error!="" {return "",validation_error}
 properties:=editor_properties()
 upgrade_fields:=editor_upgrade_fields();allowed_field:=[1]editor.Property{{"Allowed (0 = disabled, 1 = enabled)",0,1,1}};researched_field:=[1]editor.Property{{"Researched at start (0 = no, 1 = yes)",0,1,1}}
 settings:=[4]editor.Settings_Page{
  {title="Research costs and time",help="Costs and time apply to every player. Other native upgrade fields are retained.",footer="Research time uses simulation ticks; the native time byte is doubled by the game.",reset_label="Reset all research costs",items=a.research_items[:],properties=upgrade_fields[:],value=editor_upgrade_value,change=editor_upgrade_change,reset=editor_reset_upgrade_costs},
  {title="Available research",help="Research permissions apply to the selected player. Paired upgrades may share a flag.",footer="0 disables research; 1 allows it when normal prerequisites are met.",reset_label="Allow all research for player",items=a.research_items[:],properties=allowed_field[:],value=editor_research_allowed,change=editor_research_allowed_change,reset=editor_reset_research_allowed},
  {title="Starting spells and special training",help="Choose which spells and special training the selected player starts with.",footer="This changes completed-research flags; normal weapon upgrade levels are separate.",reset_label="Reset player's starting spells",items=a.spell_items[:],properties=researched_field[:],value=editor_starting_spell,change=editor_starting_spell_change,reset=editor_reset_starting_spells},
  {title="Trainable units",help="Unit permissions apply to the selected player and use native faction-paired flags.",footer="0 blocks training; 1 allows it when normal prerequisites are met.",reset_label="Allow all units for player",items=a.training_items[:],properties=allowed_field[:],value=editor_training_allowed,change=editor_training_allowed_change,reset=editor_reset_training_allowed},
 }
 b:=editor.Backend{data=&a,game_id="warcraft2",tiles=a.tiles[:],kinds=a.kinds[:],draw_tile=editor_draw_tile,draw_unit=editor_draw_unit,validate=editor_validate,native_pattern="wcamap;pud",import_native=editor_import_pud,export_native=editor_export_pud,faction_kind=editor_faction_kind,can_place=editor_can_place,paint_terrain=editor_paint_terrain,tile_category=editor_tile_category,properties=properties[:],property_value=editor_property_value,property_change=editor_property_change}
 b.settings=settings[:];b.settings_prepare=editor_settings_prepare
 tilesets:=[4]string{"Forest","Winter","Wasteland","Swamp"};b.tilesets=tilesets[:];b.load_tileset=editor_load_tileset
 return editor.Run(window,r,font,b,&d,initial_path),""
}

load_arena_map :: proc(path: string) -> (Pud,bool) {
 d,error:=maps.Load(path,"warcraft2");if error!="" {fmt.eprintln(error);return {},false};defer maps.Destroy(&d)
 for tile in d.tiles {if tile&NATIVE_TERRAIN_TILE_TAG!=0 {fmt.eprintln("Authored maps cannot contain runtime terrain cells.");return {},false}}
 w:=Pud{width=d.width,height=d.height,era=d.era,description=strings.clone(d.name),tiles=make([]u16,len(d.tiles)),terrain_flags=make([]u16,len(d.flags)),units=make([]Placed_Unit,len(d.units))}
 initialize_native_player_defaults(&w);copy(w.tiles,d.tiles);copy(w.terrain_flags,d.flags)
 udta,ugrd:=maps.Native_Section(&d,"UDTA"),maps.Native_Section(&d,"UGRD")
 if len(udta)>=2 && u16le(udta,0)==0 {w.unit_data_overrides=make([]u8,len(udta)-2);copy(w.unit_data_overrides,udta[2:])}
 if len(ugrd)>=2 && u16le(ugrd,0)==0 {w.upgrade_data_overrides=make([]u8,len(ugrd)-2);copy(w.upgrade_data_overrides,ugrd[2:])}
 for &owner in w.player_owner_type {owner=3};w.player_owner_type[0]=5;w.player_owner_type[15]=6
 count:=0
 for e in d.units {
  if d.players_configured && e.owner<8 && d.players[e.owner].control==2 {continue}
  w.units[count]={u16(e.x),u16(e.y),u8(e.kind),u8(e.owner),u16(e.value)};count+=1
  if e.owner>0 && e.owner<8 {w.player_owner_type[e.owner]=7}
  if e.owner<8 && (e.kind==2 || e.kind==3 || e.kind==74 || e.kind==75 || e.kind==94 || e.kind==95) {w.player_side[e.owner]=u8(e.kind&1)}
 }
 w.units=w.units[:count]
 // PUD resources include neutral/rescue slots as well as the eight players.
 // Keep those native records when loading an imported Arena map.
 for tag,index in ([]string{"SGLD","SLBR","SOIL"}) {
  values:=maps.Native_Section(&d,tag)
  if len(values)==32 {for slot in 8..<16 {
   value:=int(u16le(values,slot*2))
   if index==0 {w.player_resources[slot].gold=value}
   if index==1 {w.player_resources[slot].lumber=value}
   if index==2 {w.player_resources[slot].oil=value}
  }}
 }
 for i in 0..<8 {p:=d.resources[i];w.player_resources[i]={p.gold,p.lumber,p.oil}}
 if d.players_configured {
  w.arena_teams_configured=true
  for p,i in d.players {w.player_owner_type[i]=5 if p.control==0 && i==0 else 7 if p.control<2 else 3 if p.control==2 else 6;w.player_side[i]=u8(p.race);w.player_ai_profile[i]=u8(p.ai);w.arena_teams[i]=u8(p.team)}
 }
 // Preserve the native control codes (including rescue and neutral slots)
 // when the corresponding editor setting has not changed.
 owners,sides,profiles:=maps.Native_Section(&d,"OWNR"),maps.Native_Section(&d,"SIDE"),maps.Native_Section(&d,"AIPL")
 for slot in 0..<16 {
  if len(owners)==16 {
   control:=0
   if owners[slot]==4 || owners[slot]==7 || owners[slot]==1 {control=1}
   if owners[slot]==3 {control=2}
   if owners[slot]==6 || owners[slot]==2 {control=3}
   if slot>=8 || d.players_configured && d.players[slot].control==control {w.player_owner_type[slot]=owners[slot]}
  }
  if len(sides)==16 {
   race:=int(sides[slot]);if race>1 {race=0}
   if slot>=8 || d.players_configured && d.players[slot].race==race {w.player_side[slot]=sides[slot]}
  }
  if len(profiles)==16 && slot>=8 {w.player_ai_profile[slot]=profiles[slot]}
 }
 alow:=maps.Native_Section(&d,"ALOW")
 if len(alow)>0 && !apply_native_availability(&w,alow) {destroy_pud(&w);return {},false}
 original_tiles,original_flags,regions:=maps.Native_Section(&d,"MTXM"),maps.Native_Section(&d,"SQM "),maps.Native_Section(&d,"REGM")
 dimensions:=maps.Native_Section(&d,"DIM ")
 same:=len(dimensions)==4 && int(u16le(dimensions,0))==d.width && int(u16le(dimensions,2))==d.height && len(original_tiles)==len(d.tiles)*2 && len(original_flags)==len(original_tiles) && len(regions)==len(original_tiles)
 if same {for tile,i in d.tiles {if tile!=u16le(original_tiles,i*2) || d.flags[i]!=u16le(original_flags,i*2) {same=false;break}}}
 if same {w.region_ids=make([]u16,len(d.tiles));for &region,i in w.region_ids {region=u16le(regions,i*2)}}
 else {
  cv4,err:=os.read_entire_file(fmt.tprintf("analysis/terrain/%d.cv4",d.era),context.allocator)
  if err!=nil {destroy_pud(&w);return {},false};defer delete(cv4)
  rebuilt,error:=maps.Warcraft2_Regions(&d,cv4)
  if error!="" {fmt.eprintln(error);destroy_pud(&w);return {},false}
  w.region_ids=rebuilt
 }
 return w,true
}

prepare_arena_singleplayer_starts :: proc(world: ^Pud) {
 // Single-player preview uses authored armies where present; marker-only
 // owners receive one worker using the same marker conversion as multiplayer.
 armies: [16]bool
 for u in world.units {if !unit_is_start_location_marker(u.kind) && u.kind!=92 && u.kind!=93 {armies[u.owner]=true}}
 count:=0
 for u in world.units {
  placed:=u
  if unit_is_start_location_marker(u.kind) {
   if armies[u.owner] {continue}
   placed.kind=2+(u.kind&1)
  }
  world.units[count]=placed;count+=1
 }
 world.units=world.units[:count]
}
