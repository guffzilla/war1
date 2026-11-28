package warcraft2

import "core:fmt"
import "core:os"
import "core:strings"

Placed_Unit :: struct { x,y: u16, kind,owner: u8, value: u16 }
Player_Resources :: struct { gold,lumber,oil: int }
Pud :: struct {
    arena_teams_configured: bool,
    arena_teams: [8]u8,
    width,height,era: int,
    description: string,
    tiles,terrain_flags,region_ids: []u16,
    wall_damage: []u8,
    unit_data_overrides,upgrade_data_overrides: []u8,
    player_resources: [16]Player_Resources,
    player_side: [16]u8,
    player_owner_type: [16]u8,
    player_ai_profile: [16]u8,
    player_upgrade_flags: [16]u32,
    player_scenario_action_flags: [16]u32,
    player_upgrade_availability: [16]u32,
    player_upgrade_in_progress: [16]u32, // Native DAT_009192d0.
    player_tech_availability: [16]u32, // Native DAT_00919310.
    player_pending_upgrades: [16]u32,
    player_upgrade_levels: [16][11]u8,
    player_native_variant: [16]bool,
    units: []Placed_Unit,
    ai_condition_counters: [16]Ai_Condition_Unit_Counters,
    ai_unit_kind_counts: Ai_Native_Unit_Kind_Counts, // Native per-player peon, shipyard, keep, and castle counts.
}
u16le :: proc(b: []u8, i: int) -> u16 { return u16(b[i]) | u16(b[i+1])<<8 }
u32le :: proc(b: []u8, i: int) -> u32 { return u32(b[i]) | u32(b[i+1])<<8 | u32(b[i+2])<<16 | u32(b[i+3])<<24 }
initialize_native_player_defaults :: proc(p: ^Pud) {
    // 004d2b40's non-campaign defaults: scenario/action and availability
    // masks are all-enabled, and active research words start clear.
    for player in 0..<len(p^.player_upgrade_flags) {
        p^.player_upgrade_flags[player] = 0x4020
        p^.player_scenario_action_flags[player] = 0xffffffff
        p^.player_upgrade_availability[player] = 0xffffffff
        p^.player_upgrade_in_progress[player] = 0
        p^.player_tech_availability[player] = 0xffffffff
        p^.player_pending_upgrades[player] = 0
    }
}
apply_native_availability :: proc(p: ^Pud,section: []u8) -> bool {
 if len(section)!=384 {return false}
 for i in 0..<16 {
  p.player_scenario_action_flags[i]=u32le(section,i*4);p.player_upgrade_flags[i]=u32le(section,64+i*4)
  p.player_upgrade_availability[i]=u32le(section,128+i*4);p.player_upgrade_in_progress[i]=u32le(section,192+i*4)
  p.player_tech_availability[i]=u32le(section,256+i*4);p.player_pending_upgrades[i]=u32le(section,320+i*4)
 }
 return true
}
destroy_pud :: proc(p: ^Pud) { delete(p.wall_damage); delete(p.tiles); delete(p.terrain_flags); delete(p.region_ids); delete(p.unit_data_overrides); delete(p.upgrade_data_overrides); delete(p.units); delete(p.description); p^={} }
load_pud :: proc(path: string) -> (Pud, bool) {
    if strings.has_suffix(strings.to_lower(path,context.temp_allocator),".wcamap") {return load_arena_map(path)}
    result: Pud
    initialize_native_player_defaults(&result)
    for player in 0..<16 {
        result.player_owner_type[player]=0xff
        result.player_ai_profile[player]=0xff
    }
    info,stat_error:=os.stat(path,context.temp_allocator)
    if stat_error!=nil || info.size<24 || info.size>4*1024*1024 {return {},false}
    bytes,err:=os.read_entire_file(path,context.allocator); if err!=nil {fmt.eprintln("Cannot read map:",path);return {},false};defer delete(bytes)
    tiles,terrain,regions,units,unit_data,upgrade_data: []u8
    type_ok,extended_era: bool
    seen:=make(map[string]bool);defer delete(seen)
    pos:=0
    for pos<len(bytes) {
        if len(bytes)-pos<8 {destroy_pud(&result);return {},false}
        tag:=string(bytes[pos:pos+4]);size:=int(u32le(bytes,pos+4));pos+=8
        if size>len(bytes)-pos || seen[tag] || len(seen)>=128 {destroy_pud(&result);return {},false}
        seen[tag]=true
        section:=bytes[pos:pos+size];pos+=size
        switch tag {
        case "TYPE":type_ok=len(section)>=8 && string(section[:8])=="WAR2 MAP"
        case "DIM ":if size!=4 {destroy_pud(&result);return {},false};result.width=int(u16le(section,0));result.height=int(u16le(section,2))
        case "ERA ","ERAX":
            if size<2 {destroy_pud(&result);return {},false}
            if tag=="ERAX" || !extended_era {result.era=int(u16le(section,0))}
            if tag=="ERAX" {extended_era=true}
        case "DESC":
            end:=0;for end<len(section) && section[end]!=0 {end+=1};result.description=strings.clone(string(section[:end]))
        case "MTXM":tiles=section
        case "SQM ":terrain=section
        case "REGM":regions=section
        case "SGLD", "SLBR", "SOIL":
            if size!=32 {destroy_pud(&result);return {},false}
            for player in 0..<16 {
                value:=int(u16le(section,player*2))
                switch tag {
                case "SGLD":result.player_resources[player].gold=value
                case "SLBR":result.player_resources[player].lumber=value
                case "SOIL":result.player_resources[player].oil=value
                }
            }
        case "SIDE":
            if size!=16 {destroy_pud(&result);return {},false}
            for player in 0..<16 {result.player_side[player]=section[player]}
        case "OWNR":
            if size!=16 {destroy_pud(&result);return {},false}
            for player in 0..<16 {result.player_owner_type[player]=section[player]}
        case "AIPL":
            if size!=16 {destroy_pud(&result);return {},false}
            for player in 0..<16 {result.player_ai_profile[player]=section[player]}
        case "UNIT":if size%8!=0 || size/8>10000 {destroy_pud(&result);return {},false};units=section
        case "UDTA":if size>=2 && u16le(section,0)==0 {unit_data=section[2:]}
        case "UGRD":if size>=2 && u16le(section,0)==0 {upgrade_data=section[2:]}
        case "ALOW":if !apply_native_availability(&result,section) {destroy_pud(&result);return {},false}
        }
    }
    if !type_ok || result.width<1 || result.width>256 || result.height<1 || result.height>256 || result.era<0 || result.era>3 || len(tiles)!=result.width*result.height*2 || (len(terrain)!=0 && len(terrain)!=result.width*result.height*2) || (len(regions)!=0 && len(regions)!=result.width*result.height*2) || (len(unit_data)!=0 && len(unit_data)!=5694) || (len(upgrade_data)!=0 && len(upgrade_data)!=780) || len(units)%8!=0 {
        destroy_pud(&result);return {},false
    }
    result.tiles=make([]u16,len(tiles)/2)
    for &tile,i in result.tiles {tile=u16le(tiles,i*2);if tile&NATIVE_TERRAIN_TILE_TAG!=0 {destroy_pud(&result);return {},false}}
    if len(terrain)!=0 {
        result.terrain_flags=make([]u16,len(terrain)/2)
        for &flags,i in result.terrain_flags {flags=u16le(terrain,i*2)}
    }
    if len(regions)!=0 {
        result.region_ids=make([]u16,len(regions)/2)
        for &region,i in result.region_ids {region=u16le(regions,i*2)}
    }
    if len(unit_data)!=0 {result.unit_data_overrides=make([]u8,len(unit_data));copy(result.unit_data_overrides,unit_data)}
    if len(upgrade_data)!=0 {result.upgrade_data_overrides=make([]u8,len(upgrade_data));copy(result.upgrade_data_overrides,upgrade_data)}
    for n:=0;n<len(units);n+=8 {
        if int(u16le(units,n))>=result.width || int(u16le(units,n+2))>=result.height || units[n+4]>=127 || units[n+5]>=16 {destroy_pud(&result);return {},false}
    }
    result.units=make([]Placed_Unit,len(units)/8)
    for &unit,i in result.units {n:=i*8;unit={u16le(units,n),u16le(units,n+2),units[n+4],units[n+5],u16le(units,n+6)}}
    return result,true
}
