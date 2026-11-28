package maps

import "core:encoding/json"
import "core:os"
import "core:path/filepath"
import "core:strings"

// Arena maps contain authored data and native IDs, never installed artwork.
// Game identity is mandatory: unit/tile numbers have different meanings.
Entity :: struct {x,y,kind,owner,value: int}
Resources :: struct {gold,lumber,oil: int}
Player :: struct {control,race,team,ai: int}
Line :: struct {x1,y1,x2,y2,owner: int}
Native_Chunk :: struct {tag: string,data: []u8}
Warcraft1_Settings :: struct {
 present: bool,
 allowed: u32,
 upgrades: [10][8]u8,
 training_targets: [5]u16,
 production_periods: [19]u16,
 routes: [dynamic]u16,
 recruit_threshold,recruit_interval,recruit_departures,recruit_limit: u16,
}
Document :: struct {
 version: int,
 game_id,name: string,
 era,width,height: int,
 tiles,flags: []u16,
 // W2 editor adjacency ownership is transient in native PUD data, but Arena
 // maps retain it so wall strokes continue consistently after reopening.
 wall_owners: []u8,
 units: [dynamic]Entity,
 resources: [8]Resources,
 players_configured: bool,
 players: [8]Player,
 roads,walls: [dynamic]Line,
 // Retain unedited native sections, including custom rules and upgrade masks.
 // A native export must never silently replace these with default rules.
 native_chunks: [dynamic]Native_Chunk,
 warcraft1: Warcraft1_Settings,
}
Validate :: proc(d: ^Document,game: string) -> string {
 if d.version!=1 || d.game_id!=game || (game!="warcraft1" && game!="warcraft2") {return "This map belongs to a different game or unsupported map version."}
 if len(d.name)>120 || strings.contains(d.name,"\x00") {return "Invalid map name."}
 if d.width<16 || d.height<16 || d.width>256 || d.height>256 {return "Invalid map dimensions."}
 if game=="warcraft1" && (d.width!=d.height || (d.width!=32 && d.width!=64 && d.width!=96 && d.width!=128)) {return "Warcraft I maps must be 32, 64, 96 or 128 tiles square."}
 if d.era<0 || d.era>=(3 if game=="warcraft1" else 4) {return "Invalid tileset for this game."}
 if len(d.tiles)!=d.width*d.height || len(d.flags)!=len(d.tiles) {return "Incomplete map terrain."}
 if len(d.wall_owners)!=0 && len(d.wall_owners)!=len(d.tiles) {return "Invalid wall ownership table."}
 for owner in d.wall_owners {if owner>=8 {return "Invalid Warcraft II wall owner."}}
 if len(d.units)>(200 if game=="warcraft1" else 10000) {return "Too many map objects."}
 for e in d.units {
  if e.x<0 || e.y<0 || e.x>=d.width || e.y>=d.height || e.owner<0 || e.owner>=(5 if game=="warcraft1" else 16) || e.kind<0 || e.kind>=(56 if game=="warcraft1" else 127) || e.value<0 || e.value>65535 {return "Invalid map object."}
 }
 for r in d.resources {if r.gold<0 || r.lumber<0 || r.oil<0 || r.gold>1000000 || r.lumber>1000000 || r.oil>1000000 {return "Invalid starting resources."}}
 if d.players_configured {for p in d.players {if p.control<0 || p.control>3 || p.race<0 || p.race>1 || p.team<0 || p.team>7 || p.ai<0 || p.ai>255 {return "Invalid player settings."}}}
 if len(d.roads)>4096 || len(d.walls)>4096 {return "Too many road or wall segments."}
 for lines in ([]([]Line){d.roads[:],d.walls[:]}) {for line in lines {
  if game!="warcraft1" || line.x1<0 || line.y1<0 || line.x2<0 || line.y2<0 || line.x1>=d.width || line.x2>=d.width || line.y1>=d.height || line.y2>=d.height || line.owner<0 || line.owner>=5 {return "Invalid road or wall segment."}
 }}
 total:=0
 seen_chunks:=make(map[string]bool,context.temp_allocator)
 if len(d.native_chunks)>128 {return "Too many native map sections."}
 for chunk in d.native_chunks {
  total+=len(chunk.data)
  if game!="warcraft2" || len(chunk.tag)!=4 || total>4*1024*1024 || seen_chunks[chunk.tag] {return "Invalid native map sections."}
  seen_chunks[chunk.tag]=true
 }
 if game=="warcraft2" {
  for tag in ([]string{"UDTA","UGRD"}) {
   data:=Native_Section(d,tag)
   if len(data)>0 && (len(data)<2 || pud_u16(data,0)==0 && len(data)!=(5696 if tag=="UDTA" else 782)) {return "Invalid native unit or research settings."}
  }
  availability:=Native_Section(d,"ALOW");if len(availability)>0 && len(availability)!=384 {return "Invalid native availability settings."}
 }
 if len(d.warcraft1.routes)>65536 || d.warcraft1.present && game!="warcraft1" {return "Invalid Warcraft I scenario settings."}
 for levels in d.warcraft1.upgrades {for level in levels {if level>2 {return "Invalid Warcraft I upgrade level."}}}
 return ""
}
Playable :: proc(d: ^Document) -> string {
 if d.game_id=="warcraft2" && (d.width!=d.height || d.width>128) {return "The original Warcraft II loader requires square maps no larger than 128 by 128 tiles. Resize this map before playing."}
 if d.players_configured && d.players[0].control!=0 {return "Player 1 must be human-controlled for the local preview."}
 local_army,opponent:=false,false
 for e in d.units {
  if d.game_id=="warcraft1" && e.kind==50 || d.game_id=="warcraft2" && (e.kind==92 || e.kind==93) {continue}
  if e.owner==0 {local_army=true}
  if e.owner>0 && e.owner<(4 if d.game_id=="warcraft1" else 8) && (!d.players_configured || d.players[e.owner].control<2 && d.players[e.owner].team!=d.players[0].team) {opponent=true}
 }
 if !local_army {return "Place a Player 1 starting army before playing."}
 if !opponent {return "Place an opponent's army before playing."}
 return ""
}
Configure_Players :: proc(d: ^Document) {
 if d.players_configured {return}
 for &p,i in d.players {p={control=2,team=i}}
 d.players[0].control=0
 for e in d.units {if e.owner<(4 if d.game_id=="warcraft1" else 8) {
  p:=&d.players[e.owner];if e.owner!=0 {p.control=1}
  if e.kind==2 || e.kind==3 || e.kind>=32 && e.kind<50 && d.game_id=="warcraft1" || d.game_id=="warcraft2" && (e.kind==74 || e.kind==75 || e.kind==94 || e.kind==95) {p.race=e.kind&1}
 }}
 d.players_configured=true
}
Destroy :: proc(d: ^Document) {
 delete(d.game_id);delete(d.name);delete(d.tiles);delete(d.flags);delete(d.wall_owners);delete(d.units);delete(d.roads);delete(d.walls)
 for chunk in d.native_chunks {delete(chunk.tag);delete(chunk.data)};delete(d.native_chunks);delete(d.warcraft1.routes);d^={}
}
Load :: proc(path,game: string) -> (Document,string) {
 info,err:=os.stat(path,context.temp_allocator)
 if err!=nil || info.size<=0 || info.size>8*1024*1024 {return {},"Map is missing or exceeds the 8 MiB size limit."}
 bytes,read_error:=os.read_entire_file(path,context.allocator);if read_error!=nil {return {},"Could not read map."};defer delete(bytes)
 d: Document
 if json.unmarshal(bytes,&d)!=nil {Destroy(&d);return {},"Could not decode Arena map."}
 if error:=Validate(&d,game);error!="" {Destroy(&d);return {},error}
 return d,""
}
Save :: proc(d: ^Document,path: string) -> string {
 if error:=Validate(d,d.game_id);error!="" {return error}
 bytes,err:=json.marshal(d^);if err!=nil {return "Could not encode map."};defer delete(bytes)
 if len(bytes)>8*1024*1024 {return "Encoded map exceeds the 8 MiB Arena map size limit."}
 return Write_Atomic(path,bytes)
}
Write_Atomic :: proc(path: string,bytes: []u8) -> string {
 file,open_error:=os.create_temp_file(filepath.dir(path),".wcamap-*.part")
 if open_error!=nil {return "Could not save map. Choose a writable folder."}
 temporary:=strings.clone(os.name(file));defer delete(temporary)
 defer { _=os.remove(temporary) }
 written,write_error:=os.write(file,bytes)
 sync_error:=os.sync(file);close_error:=os.close(file)
 if write_error!=nil || written!=len(bytes) || sync_error!=nil || close_error!=nil {return "Could not finish writing the map. The previous file was preserved."}
 if os.rename(temporary,path)!=nil {return "Could not replace the map file. The previous file was preserved."}
 return ""
}
