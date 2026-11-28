package warcraft2

import "core:crypto/sha2"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import network "../../shared/network"
import maps "../../shared/maps"
import editor "../../shared/editor"

// Private gateway pipe, using the same envelope and command numbers as W1.
// Entity IDs are stable array slots plus one; zero is never a valid entity.
Worker_Player :: struct {occupied,ready: bool,name: string,race,team: u8}
Worker_Order :: struct {slot,command: u8,flags: u16,entity: u32,x,y: i32,argument: u32}
Worker_Request :: struct {
    op: string,
    map_id,map_path: string,
    players: [8]Worker_Player,
    map_index: u32,speed,resources,army: u8,
    seed: u32,
    shared_vision,snapshot: bool,
    orders: []Worker_Order,
    surrenders: []u8,
}
Worker_Map :: struct {path,format: string,id: string,preview: maps.Strategic_Preview,index: int,name: string,slots,start_slots: [8]bool,races: [8]u8}
Worker_Passenger :: struct {id:u32,kind:u8,hp,max_hp:int}
Worker_Entity :: struct {
    id: u32,
    kind,owner: u8,
    motion: Native_Motion,
    mine_entry_tile:[2]u16 `json:"mine_entry_tile,omitempty"`,
    hp,max_hp,mana: int,
    construction: Construction_State,
    training: Training_Order,
    research: Research_Order,
    cargo: u8,
    passengers:[]Worker_Passenger `json:"passengers,omitempty"`,
    transport_order:u8 `json:"transport_order,omitempty"`,
}
Worker_Sound :: struct {sequence: u64,id,x,y: int}
Worker_Sound_Event :: struct {sound: Worker_Sound,tick: int,recipients: u8}
Worker_View :: struct {
    slot: u8,
    width,height,era: int,
    resources: Player_Resources,
    food: Hud_Food_Count,
    has_food: bool,
    upgrades: [11]u8,
    upgrade_flags,scenario_actions,upgrade_availability,upgrade_in_progress,tech_availability,pending_upgrades: u32,
    native_variant: bool,
    visible,explored: []bool,
    visible_shade,explored_shade: []u8,
    tiles,terrain_flags: []u16,
    entities: [dynamic]Worker_Entity,
    projectiles: [dynamic]Projectile,
    effects: [dynamic]Death_Effect,
    sounds: [dynamic]Worker_Sound,
}
Worker_Response :: struct {
 warnings: []string,
 skipped_maps: int,
 map_id: string,
    ok: bool,
    error: string,
    game_id,content_profile,simulation_id: string,
    protocol,tick,next_ms: int,
    finished: bool,
    winner_team: int,
    teams_alive: [8]bool,
    teams_status: bool,
    accepted: [dynamic]bool,
    views: [dynamic]Worker_View,
    observer_view: ^Worker_View `json:"-"`,
    maps: []Worker_Map,
}
Worker_State :: struct {
 warnings: [dynamic]string,
 skipped_maps: int,
 active_map_id: string,
    match: Match_State,
    maps: [dynamic]Frontend_Scenario_Map,
    catalog: [dynamic]Worker_Map,
    players: [8]Worker_Player,
    fog: [8]Fog_Of_War,
    known_tiles,known_flags: [8][]u16,
    raw_visible: [8][]bool,
    raw_shade: [8][]u8,
    data_dir,simulation_id: string,
    speed: int,
    shared_vision,started,failed,finished: bool,
    winner_team: int,
    sound_sequence: u64,
    sounds: [dynamic]Worker_Sound_Event,
}

worker_hash_file :: proc(hash: ^sha2.Context_256,path,identity: string) -> bool {
    bytes,err:=os.read_entire_file(path,context.allocator)
    if err!=nil {return false};defer delete(bytes)
    // Length-delimit names and payloads, independent of installation paths.
    sha2.update(hash,transmute([]u8)fmt.tprintf("%d:%s:%d:",len(identity),identity,len(bytes)))
    sha2.update(hash,bytes)
    return true
}

worker_relative_map_path :: proc(state: ^Worker_State,path: string) -> string {
    normalized,_:=strings.replace_all(strings.trim_prefix(path,state.data_dir),"\\","/",context.temp_allocator)
    return normalized
}

worker_clear_metadata :: proc(state: ^Worker_State) {
 for item in state.maps {delete(item.path);delete(item.name)}
 for item in state.catalog {delete(item.id);delete(item.format);preview:=item.preview;maps.Destroy_Preview(&preview)}
 for warning in state.warnings {delete(warning)};delete(state.warnings);state.warnings=nil;state.skipped_maps=0
 delete(state.maps);delete(state.catalog);delete(state.simulation_id);delete(state.data_dir)
 state.maps=nil;state.catalog=nil;state.simulation_id="";state.data_dir=""
}

worker_read_scenario :: proc(entry: Frontend_Scenario_Map,index: int) -> (Worker_Map,string) {
        if len(entry.name)>240 {return {},"Map name exceeds 240 characters."}
        world,ok:=load_pud(entry.path)
        if !ok {return {},"Invalid or unreadable scenario."};defer destroy_pud(&world)
        if world.era<0 || world.era>=4 {return {},"Unsupported tileset."}
        if world.width<16 || world.height<16 {return {},"Map dimensions must be at least 16 by 16."}
        scenario:=Worker_Map{path=entry.path,format=strings.clone(os.ext(entry.path)),index=index,name=entry.name}
        for slot in 0..<8 {scenario.races[slot]=world.player_side[slot]}
        for unit in world.units {
            if unit.owner>=16 || unit.kind>=127 || int(unit.x)>=world.width || int(unit.y)>=world.height {
                return {},"Invalid entity record."
            }
            if unit.owner<8 && world.player_side[unit.owner]<=1 {
                if unit_is_start_location_marker(unit.kind) {scenario.start_slots[unit.owner]=true}
                else {scenario.slots[unit.owner]=true}
            }
        }
        bytes,read_error:=os.read_entire_file(entry.path,context.allocator)
        if read_error!=nil {return {},"Could not identify the map."}
        scenario.id=maps.Content_ID(bytes);delete(bytes)
        categories:=make([]u8,len(world.tiles),context.temp_allocator)
        cv4,cv_error:=os.read_entire_file(fmt.tprintf("analysis/terrain/%d.cv4",world.era),context.temp_allocator)
        if cv_error!=nil {delete(scenario.id);return {},"Native terrain metadata is missing."}
        a:=Editor_Assets{cv4=cv4}
        for tile,i in world.tiles {categories[i]=u8(editor_tile_category(&a,editor.Tile{tile,world.terrain_flags[i]}))}
        entities:=make([]maps.Entity,len(world.units),context.temp_allocator)
        for u,i in world.units {entities[i]={int(u.x),int(u.y),int(u.kind),int(u.owner),native_gold_mine_stock(u.value)}}
        scenario.preview=maps.Build_Preview("warcraft2",world.width,world.height,world.era,categories,entities)
        return scenario,""
}

worker_prepare :: proc(state: ^Worker_State,override_dir: string="") -> string {
    state.data_dir=strings.clone("Warcraft II Remastered/x86/Data")
    if path,ok:=os.lookup_env("WAR2ARENA_DATA",context.temp_allocator);ok {delete(state.data_dir);state.data_dir=strings.clone(path)}
    for arg,i in os.args {
        if strings.has_prefix(arg,"--data-dir=") {delete(state.data_dir);state.data_dir=strings.clone(arg[len("--data-dir="):])}
        if arg=="--data-dir" && i+1<len(os.args) {delete(state.data_dir);state.data_dir=strings.clone(os.args[i+1])}
    }
    if override_dir!="" {delete(state.data_dir);state.data_dir=strings.clone(override_dir)}
    frontend_collect_scenario_maps(fmt.tprintf("%s/Maps",state.data_dir),&state.maps)
    custom_root:=maps.Custom_Directory(network.WARCRAFT2)
    defer delete(custom_root)
    if custom_root!="" {frontend_collect_scenario_maps(custom_root,&state.maps)}
    // Sort by relative path, including duplicate display names. Directory
    // enumeration order must not change the meaning of a scenario index.
    for i in 1..<len(state.maps) {
        j:=i
        for j>0 && strings.compare(worker_relative_map_path(state,state.maps[j].path),worker_relative_map_path(state,state.maps[j-1].path))<0 {state.maps[j],state.maps[j-1]=state.maps[j-1],state.maps[j];j-=1}
    }
    hash: sha2.Context_256;sha2.init_256(&hash)
    // Bump this revision whenever authoritative state or command semantics change.
    sha2.update(&hash,transmute([]u8)string("warcraft2-arena-simulation-51"))
    for name in ([]string{"rules.json","movement-masks.json","movement-flags.json"}) {
        if !worker_hash_file(&hash,fmt.tprintf("analysis/units/%s",name),name) {return "Warcraft II generated simulation metadata is missing."}
    }
    for name in ([]string{"unitdata.dat","script.bin","upgrades.dat"}) {
        if !worker_hash_file(&hash,fmt.tprintf("%s/Rez/%s",state.data_dir,name),name) {return "Warcraft II installed simulation data is missing."}
    }
    candidates:=state.maps;state.maps=nil
    for entry in candidates {
        if len(state.maps)>=4096 {
            state.skipped_maps+=1
            if len(state.warnings)<64 {append(&state.warnings,fmt.aprintf("%s: catalog limit of 4096 maps reached.",entry.name))}
            delete(entry.name);delete(entry.path);continue
        }
        scenario,error:=worker_read_scenario(entry,len(state.catalog))
        if error!="" {
            state.skipped_maps+=1
            if len(state.warnings)<64 {append(&state.warnings,fmt.aprintf("%s: %s",entry.name,error))}
            delete(entry.name);delete(entry.path);continue
        }
        append(&state.maps,entry);append(&state.catalog,scenario)
    }
    delete(candidates)
    if len(state.maps)==0 {return "No valid Warcraft II multiplayer maps were found in the installation or My Maps."}
    for era in 0..<4 {
        if !worker_hash_file(&hash,fmt.tprintf("analysis/terrain/%d.cv4",era),fmt.tprintf("terrain-%d",era)) {return "Warcraft II terrain rules are missing."}
        if !worker_hash_file(&hash,fmt.tprintf("analysis/units/%d-definitions.json",era),fmt.tprintf("definitions-%d",era)) {return "Warcraft II sprite definitions are missing."}
        cv4_relative:=fmt.tprintf("Art/bgs/%s/%s.cv4",TREE_TILESET_FOLDER[era],TREE_TILESET_NAME[era])
        if !worker_hash_file(&hash,fmt.tprintf("%s/%s",state.data_dir,cv4_relative),cv4_relative) {return "Warcraft II installed terrain conversion data is missing."}
        for suffix in ([]string{"tree","wall","rock"}) {
            relative:=fmt.tprintf("Art/bgs/%s/%s_%s.bin",TREE_TILESET_FOLDER[era],TREE_TILESET_PREFIX[era],suffix)
            if !worker_hash_file(&hash,fmt.tprintf("%s/%s",state.data_dir,relative),relative) {return "Warcraft II terrain simulation tables are missing."}
        }
    }
    digest: [32]u8;sha2.final(&hash,digest[:])
    hex:=make([]u8,64)
    alphabet:=string("0123456789abcdef")
    for byte,i in digest {hex[i*2]=alphabet[byte>>4];hex[i*2+1]=alphabet[byte&15]}
    state.simulation_id=string(hex)
    return ""
}

worker_respond :: proc(state: ^Worker_State,response: Worker_Response) {
    result:=response
 result.map_id=state.active_map_id
 result.warnings=state.warnings[:];result.skipped_maps=state.skipped_maps
    result.game_id=network.WARCRAFT2;result.protocol=network.PROTOCOL
    result.content_profile="warcraft2-remastered-pud-v1";result.simulation_id=state.simulation_id
    bytes,err:=json.marshal(result,allocator=context.temp_allocator)
    if err!=nil {fmt.eprintln("Worker response serialization failed:",err);fmt.println("@arena {\"ok\":false,\"error\":\"serialization failed\"}");return}
    if result.observer_view != nil {
        observer,observer_err:=json.marshal(result.observer_view^,allocator=context.temp_allocator)
        if observer_err!=nil {fmt.eprintln("Observer view serialization failed:",observer_err);fmt.println("@arena {\"ok\":false,\"error\":\"serialization failed\"}");return}
        fmt.printf("@arena %s,\"observer_view\":%s}\n",string(bytes[:len(bytes)-1]),string(observer))
    } else {fmt.printf("@arena %s\n",string(bytes))}
}

worker_refresh_vision :: proc(state: ^Worker_State) {
    match:=&state.match
    for player,slot in state.players {if player.occupied {
        fog_of_war_update(&state.fog[slot],&match.world,&match.assets,match.motions,match.alive,slot,match.construction,match.harvest_orders)
        copy(state.raw_visible[slot],state.fog[slot].visible)
        copy(state.raw_shade[slot],state.fog[slot].visible_shade)
    }}
    for player,slot in state.players {if player.occupied {
        fog:=&state.fog[slot]
        for other,index in state.players {if state.shared_vision && other.occupied && other.team==player.team {
            for seen,cell in state.raw_visible[index] {fog.visible[cell]=fog.visible[cell] || seen}
            for shade,cell in state.raw_shade[index] {
                fog.visible_shade[cell]=NATIVE_FOG_COMBINE[fog.visible_shade[cell]][shade]
                fog.explored_shade[cell]=NATIVE_FOG_COMBINE[fog.explored_shade[cell]][shade]
            }
        }}
        for seen,cell in fog.visible {if seen {
            fog.explored[cell]=true
            state.known_tiles[slot][cell]=match.world.tiles[cell]
            if cell<len(match.world.terrain_flags) {state.known_flags[slot][cell]=match.world.terrain_flags[cell]}
        }}
    }}
}

worker_entity_visible :: proc(state: ^Worker_State,slot: u8,index: int) -> bool {
    m:=&state.match
    return index>=0 && index<len(m.world.units) && m.alive[index] &&
        fog_entity_visible_with_invisibility(&state.fog[slot],m.world.units[index],m.motions[index],&m.assets,m.invisibility_ticks,index,int(slot))
}

worker_view :: proc(state: ^Worker_State,slot: u8,observer: bool=false) -> Worker_View {
    m:=&state.match;fog:=&state.fog[slot]
    observer_fog: Fog_Of_War
    if observer {
        count:=m.world.width*m.world.height
        observer_fog={width=m.world.width,height=m.world.height,visible=make([]bool,count,context.temp_allocator),explored=make([]bool,count,context.temp_allocator),visible_shade=make([]u8,count,context.temp_allocator),explored_shade=make([]u8,count,context.temp_allocator)}
        for &seen in observer_fog.visible {seen=true};for &seen in observer_fog.explored {seen=true}
        fog=&observer_fog
    }
    view:=Worker_View{slot=slot,width=m.world.width,height=m.world.height,era=m.world.era,
        resources=m.world.player_resources[slot],upgrades=m.world.player_upgrade_levels[slot],
        visible=fog.visible,explored=fog.explored,visible_shade=fog.visible_shade,explored_shade=fog.explored_shade,tiles=state.known_tiles[slot],terrain_flags=state.known_flags[slot]}
    view.upgrade_flags=m.world.player_upgrade_flags[slot];view.scenario_actions=m.world.player_scenario_action_flags[slot]
    view.upgrade_availability=m.world.player_upgrade_availability[slot];view.upgrade_in_progress=m.world.player_upgrade_in_progress[slot]
    view.tech_availability=m.world.player_tech_availability[slot];view.pending_upgrades=m.world.player_pending_upgrades[slot]
    view.native_variant=m.world.player_native_variant[slot]
    view.food=hud_food_for_match(m,int(slot));view.has_food=true
    if observer {view.tiles=m.world.tiles;view.terrain_flags=m.world.terrain_flags}
    view.entities=make([dynamic]Worker_Entity,0,128,context.temp_allocator)
    for unit,index in m.world.units {
        if !m.alive[index] || !observer && !worker_entity_visible(state,slot,index) {continue}
        base:=unit_base_kind(unit.kind)
        entity:=Worker_Entity{id=u32(index+1),kind=unit.kind,owner=unit.owner,motion=m.motions[index],hp=m.hit_points[index],construction=m.construction[index]}
        if entity.motion.mine_entry_stage==2 {entity.mine_entry_tile={unit.x,unit.y}}
        if !observer && unit.owner!=slot {
         entity.motion.lumber_claim=0
         entity.motion.tanker_stop=false;entity.motion.tanker_order=0;entity.motion.tanker_target=0
         entity.motion.tanker_goal_x=0;entity.motion.tanker_goal_y=0
        }
        if int(base)<len(m.assets.rules) {entity.max_hp=m.assets.rules[base].max_hp}
        if unit.owner==slot {entity.mana=m.mana[index];entity.training=m.training_orders[index];entity.research=m.research_orders[index];entity.cargo=m.harvest_orders[index].cargo_flags}
        if (observer || unit.owner==slot) && transport_kind(unit.kind) && index<len(m.transport) {
         entity.transport_order=m.transport[index].native_order
         if transport_cargo_count(m.transport[index])>0 {entity.passengers=make([]Worker_Passenger,6,context.temp_allocator)}
         for id,cargo_slot in m.transport[index].cargo {if id!=0 && id<=u32(len(m.world.units)) {
          passenger:=int(id)-1;kind:=m.world.units[passenger].kind
          if match_transport_loaded(m,passenger) && m.world.units[passenger].owner==unit.owner && int(kind)<len(m.assets.rules) {entity.passengers[cargo_slot]={id=id,kind=kind,hp=m.hit_points[passenger],max_hp=m.assets.rules[kind].max_hp}}
         }}
        }
        append(&view.entities,entity)
    }
    view.projectiles=make([dynamic]Projectile,0,64,context.temp_allocator)
    for shot in m.projectiles {if shot.active && fog_tile_visible(fog,int(shot.x)/32,int(shot.y)/32) {
        // Internal target indices and damage RNG state are not client data.
        visual:=shot;visual.attacker=-1;visual.target=-1;visual.damage=0
        append(&view.projectiles,visual)
    }}
    view.effects=make([dynamic]Death_Effect,0,64,context.temp_allocator)
    for effect in m.death_effects {if effect.active && fog_tile_visible(fog,int(effect.motion.x)/32,int(effect.motion.y)/32) {append(&view.effects,effect)}}
    for effect in m.impact_effects {if effect.active && fog_tile_visible(fog,int(effect.motion.x)/32,int(effect.motion.y)/32) {append(&view.effects,effect)}}
    view.sounds=make([dynamic]Worker_Sound,0,len(state.sounds),context.temp_allocator)
    for event in state.sounds {if observer || event.recipients&(u8(1)<<slot)!=0 {
        append(&view.sounds,event.sound)
    }}
    return view
}

worker_handle :: proc(state: ^Worker_State,request: Worker_Request) -> Worker_Response {
    response:=Worker_Response{ok=true,winner_team=-1}
    if request.op=="info" {response.maps=state.catalog[:];return response}
    if request.op=="map_info" {
     item,error:=worker_read_scenario(Frontend_Scenario_Map{path=request.map_path,name="Downloaded map"},0)
     if error!="" {return {error=error}}
     response.maps=make([]Worker_Map,1,context.temp_allocator);response.maps[0]=item;return response
    }
    if request.op=="start" {
        if state.started || state.failed {return {error="worker already used"}}
        resolved:=request
        if request.map_id!="" {
         found:=false
         for item,i in state.catalog {if item.id==request.map_id {resolved.map_index=u32(i);found=true;break}}
         if !found && request.map_path!="" {
          hosted_path,hosted_name:=strings.clone(request.map_path),strings.clone("Hosted map")
          item,error:=worker_read_scenario(Frontend_Scenario_Map{path=hosted_path,name=hosted_name},len(state.catalog))
          if error!="" || item.id!=request.map_id {return {error="The hosted map changed or is invalid."}}
          resolved.map_index=u32(len(state.catalog));append(&state.catalog,item);append(&state.maps,Frontend_Scenario_Map{path=hosted_path,name=hosted_name});found=true
         }
         if !found {return {error="The selected map content is unavailable."}}
        }
        if int(resolved.map_index)>=len(state.maps) || request.speed>6 || request.resources>4 || request.army>1 {return {error="Unsupported Warcraft II match settings."}}
        count:=0;teams: [8]bool
        scenario:=state.catalog[resolved.map_index]
        slots:=scenario.start_slots if request.army==1 else scenario.slots
        for player,slot in request.players {if player.occupied {
            if player.team>=8 || player.race>1 || !slots[slot] {return {error="Player slot is not supported by this scenario and starting-army mode."}}
            count+=1;teams[player.team]=true
        }}
        opposing:=0;for team in teams {if team {opposing+=1}}
        if count<2 || opposing<2 {return {error="At least two opposing players are required."}}
        // Failed initialization cannot be retried over partially owned arrays.
        state.failed=true
        if error:=worker_start_match(state,resolved);error!="" {return {error=error}}
        state.active_map_id=scenario.id
        state.failed=false;state.started=true
    } else if request.op=="tick" {
        if !state.started || state.finished {return {error="match is not running"}}
        for slot in request.surrenders {
            if slot>=8 || !state.players[slot].occupied {return {error="invalid surrendered player"}}
            m:=&state.match
            for unit,index in m.world.units {if unit.owner==slot && (m.alive[index] || match_mine_contained(m,index) || match_depot_contained(m,index) || match_oil_contained(m,index)) {
                contained:=match_mine_contained(m,index) || match_depot_contained(m,index) || match_oil_contained(m,index)
                if contained {m.alive[index]=true;m.harvest_orders[index]={}}
                remove_dead_unit(&m.world,&m.assets,index,m.alive,m.hit_points,m.motions,m.assets.script,m.death_effects,m.impact_effects,m.attacks,m.orders,m.projectiles,&m.selected,!contained)
            }}
        }
        if len(request.orders)>96 {return {error="too many orders"}}
        response.accepted=make([dynamic]bool,len(request.orders),len(request.orders),context.temp_allocator)
        // ProcessNetworkTurn visits mapped slots from 7 down to 0. Preserve
        // each sender's queue order and return acks in request order.
        for slot:=7;slot>=0;slot-=1 {for order,index in request.orders {
            if int(order.slot)==slot {response.accepted[index]=worker_apply_order(state,order)}
        }}
        for player,slot in state.players {if player.occupied {fog_of_war_advance_temporary_vision(&state.fog[slot])}}
        state.match.targeting_fog=state.fog[:]
        match_step(&state.match)
        state.match.targeting_fog=nil
        // An explosion can remove the last source of vision at its own tile.
        // Preserve who could hear that event before refreshing post-death fog.
        position_recipients:=make([]u8,len(state.match.sounds),context.temp_allocator)
        for sound,i in state.match.sounds {if sound.at_position && sound.source>=0 && sound.source<len(state.match.motions) {
            motion:=state.match.motions[sound.source]
            for player,slot in state.players {if player.occupied && fog_tile_visible(&state.fog[slot],int(motion.x)/32,int(motion.y)/32) {position_recipients[i]|=u8(1)<<u8(slot)}}
        }}
        worker_refresh_vision(state)
        for sound,i in state.match.sounds {if sound.source>=0 && sound.source<len(state.match.motions) {
            motion:=state.match.motions[sound.source];state.sound_sequence+=1
            recipients:=position_recipients[i]
            for player,slot in state.players {if player.occupied && !sound.at_position && worker_entity_visible(state,u8(slot),sound.source) {recipients|=u8(1)<<u8(slot)}}
            append(&state.sounds,Worker_Sound_Event{Worker_Sound{state.sound_sequence,sound.id,int(motion.x),int(motion.y)},state.match.simulation_tick,recipients})
        }}
        for len(state.sounds)>0 && (len(state.sounds)>256 || state.match.simulation_tick-state.sounds[0].tick>50) {ordered_remove(&state.sounds,0)}
        remaining: [8]bool
        for unit,index in state.match.world.units {if unit.owner<8 && state.players[unit.owner].occupied && match_unit_living(&state.match,index) {remaining[state.players[unit.owner].team]=true}}
        count:=0;state.winner_team=-1
        for alive,team in remaining {if alive {count+=1;state.winner_team=team}}
        state.finished=count<=1
    } else {return {error="unknown operation"}}
    response.tick=state.match.simulation_tick
    response.next_ms=int(game_speed_interval_ms(state.speed,state.match.simulation_tick%3))
    response.finished=state.finished;response.winner_team=state.winner_team
    response.teams_status=true
    for unit,index in state.match.world.units {if unit.owner<8 && state.players[unit.owner].occupied && match_unit_living(&state.match,index) {response.teams_alive[state.players[unit.owner].team]=true}}
    if request.op=="start" || request.snapshot || state.finished {
        response.views=make([dynamic]Worker_View,0,8,context.temp_allocator)
        for player,slot in state.players {if player.occupied {append(&response.views,worker_view(state,u8(slot)))}}
        response.observer_view=new(Worker_View,context.temp_allocator)
        response.observer_view^=worker_view(state,0,true)
    }
    return response
}

Run_Server_Worker :: proc() {
    state: Worker_State
    if error:=worker_prepare(&state);error!="" {worker_respond(&state,{error=error});return}
    line:=make([dynamic]u8,0,65536);defer delete(line)
    // All match allocations live for this subprocess. Exiting closes its pipe
    // and releases the match; no SDL initialization or window is involved.
    for {
        buffer: [8192]u8
        n,err:=os.read(os.stdin,buffer[:]);if n==0 || err!=nil {return}
        for ch in buffer[:n] {
            if ch!='\n' {if len(line)>=65536 {return};append(&line,ch);continue}
            request: Worker_Request
            if json.unmarshal(line[:],&request,allocator=context.temp_allocator)!=nil {worker_respond(&state,{error="invalid request"})
            } else {worker_respond(&state,worker_handle(&state,request))}
            clear(&line);free_all(context.temp_allocator)
        }
    }
}
