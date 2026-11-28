package warcraft1

import "core:fmt"
import "core:os"
import "core:strings"
import "core:encoding/json"
import sdl "vendor:sdl3"
import sdlimg "vendor:sdl3/image"

run_selfcheck :: proc() -> bool {
	load_animation_script()
	if len(animation_script)<112 {fmt.println("FAIL self-check requires native animation script");return false}
	init_campaign_texts()
	total_entities,total_roads,total_walls := 0,0,0
	for race in 0..<2 {for number in 1..=12 {
		s,err:=load_scenario(race,number)
		if err!="" {fmt.println("FAIL scenario",race,number,err);return false}
		for e in s.entities {if e.kind!=50 && sprite_for_kind(e.kind)=="" {fmt.println("FAIL unmapped entity",e.kind);return false}}
		total_entities+=len(s.entities);total_roads+=len(s.roads);total_walls+=len(s.walls)
		if !open_mission(race,number) || !load_terrain_cells() {fmt.println("FAIL terrain",race,number);return false}
		if mission_title=="" || mission_intro=="" || mission_objective==" " {fmt.println("FAIL localization",race,number);return false}
		if !validate_save(snapshot_game()) {fmt.println("FAIL initial state validation",race,number);return false}
		fmt.printf("PASS %s %02d: %s, %d entities, %s\n",race_name(race),number,mission_title,len(s.entities),s.layout)
		release_scenario(&s)
	}}
	if !open_mission(0,1) || current_scenario.layout!="forest10" {fmt.println("FAIL original terrain lookup");return false}
	bad,_:=os.read_entire_file(fmt.tprintf("%smaps/human01.bin",DATA_DIR),context.allocator)
	lengths := [6]int{0,20,0xd0,0xda,250,300}
	for length in lengths {
		_,error:=decode_scenario(bad[:length],0,1)
		if error=="" {fmt.println("FAIL truncated scenario accepted",length);return false}
	}
	delete(bad)
	// Test the actual food boundary. Human mission 1 has spare capacity now
	// that native Town Hall food registration is represented; do not assume it
	// starts capped or use a guessed thirteen-second training deadline.
	initial_units,initial_gold,initial_wood:=len(units),player_gold,player_wood
	used,limit:=network_population_used(local_player_team),population_limit()
	if used>=limit {fmt.println("FAIL production fixture requires spare starting food",used,limit);return false}
	for _ in used..<limit {append(&units,Unit{kind=2,team=local_player_team,health=400,max_health=400})}
	queue_training(2)
	if player_gold!=initial_gold || player_wood!=initial_wood {fmt.println("FAIL food cap was ignored");return false}
	resize(&units,initial_units)
	queue_training(2)
	cost_gold,cost_wood,_:=unit_cost(2)
	if player_gold!=initial_gold-cost_gold || player_wood!=initial_wood-cost_wood || len(units)!=initial_units {fmt.println("FAIL production queue reservation");return false}
	producer:=-1
	for building,i in buildings {if len(building.queue)>0 && building.queue[0]==2 {producer=i;break}}
	if producer<0 {fmt.println("FAIL training producer selection");return false}
	deadline:=int(native_production_duration(buildings[producer].kind,int(ORIGINAL_BUILD_TICKS[2]))/ANIMATION_TICK)+256
	for _ in 0..<deadline {update_simulation(ANIMATION_TICK);if len(buildings[producer].queue)==0 {break}}
	if len(units)!=initial_units+1 || len(buildings[producer].queue)!=0 {fmt.println("FAIL timed production",len(units),initial_units,deadline);return false}
	// JSON round trip retains map mutations and queued state; invalid indices are rejected.
	state:=snapshot_game();data,jerr:=json.marshal(state)
	if jerr!=nil {fmt.println("FAIL save encoding");return false}
	decoded:Save_Game
	if json.unmarshal(data,&decoded)!=nil || !validate_save(decoded) || decoded.gold!=state.gold || len(decoded.units)!=len(state.units) || decoded.speed!=state.speed || decoded.tick_phase!=state.tick_phase || decoded.mounted!=state.mounted {fmt.println("FAIL save round trip");return false}
	for tile,i in state.tiles {if decoded.tiles[i]!=tile {fmt.println("FAIL saved map mutation");return false}}
	delete(data)
	decoded.tick_phase=2
	if validate_save(decoded) {fmt.println("FAIL invalid clock phase accepted");return false}
	decoded.tick_phase=state.tick_phase
	decoded.units[0].motion_clock=-1
	if validate_save(decoded) {fmt.println("FAIL invalid movement clock accepted");return false}
	decoded.units[0].motion_clock=state.units[0].motion_clock
	decoded.units[0].order_target=99999
	if validate_save(decoded) {fmt.println("FAIL invalid target index accepted");return false}
	fmt.printf("PASS campaign catalog: 24 scenarios, %d entities, %d roads, %d walls\n",total_entities,total_roads,total_walls)
	fmt.println("PASS malformed scenarios, original terrain mapping, food cap, production timing, save round trip, invalid save rejection")
	return run_movement_integration_check() && run_combat_integration_check() && run_mana_integration_check() && run_projectile_integration_check()
}

run_mana_integration_check :: proc() -> bool {
	clear(&units)
	u:=Unit{x=2,y=2,target_x=2,target_y=2,kind=10,team=0,order_target=-1,building_target=-1,mine_index=-1,gather_index=-1,sprite_name=sprite_for_kind(10)}
	for &building in buildings {delete(building.queue)}
 clear(&buildings);clear(&mines);clear(&projectiles)
 current_scenario={};current_scenario.control_types={0,1,1,1,2,2,2,2,2};current_scenario.objective_flags=1
 configure_unit(&u);u.entity_id=1;u.native_slot=1;u.native_callback_order=2;u.native_idle_script=native_animation_begin(10,2);u.mana=254;append(&units,u);native_unit_grid_rebuild()
	mission_result=0;paused=false;mission_elapsed=0;campaign_check_ticks=-1000000;ai_clock=0
	bytes,err:=os.read_entire_file("analysis/native_mana_cases.json",context.allocator)
	if err!=nil {return false};defer delete(bytes)
	cases: [dynamic]Native_Mana_Case
	if json.unmarshal(bytes,&cases)!=nil {return false}
	defer {for example in cases {delete(example.frames)};delete(cases)}
	found:=false
	for example in cases {
		if example.kind!=10 || example.ai || example.initial!=254 {continue}
		found=true
		for expected,tick in example.frames {
			if tick==100 {units[0].mana-=40}
			update_simulation(ANIMATION_TICK)
			if units[0].mana!=f32(expected.mana) || units[0].mana_ticks!=expected.counter {fmt.println("FAIL live mana cadence",tick,units[0].mana,units[0].mana_ticks,expected);return false}
		}
	}
	if !found {return false}
	fmt.println("PASS live mana cadence, full-mana counter freeze, regeneration after spending")
	return true
}

// Compare the complete dispatcher, including worker retaliation and pending
// attack checkpoints. The former hand-driven script check assumed the victim
// stayed idle forever and bypassed the native command/idle initialization.
run_combat_integration_check :: proc() -> bool {
 return run_native_interaction_parity_check("battle_multi_","analysis/native_combined_battles_replay.json")
}

// Exercises the live order, route cache, reservations, and movement loop.
// This establishes rebuild integration, not full native collision parity.
run_movement_integration_check :: proc() -> bool {
	load_animation_script()
	for &b in buildings {delete(b.queue)}
	clear(&buildings);clear(&mines);clear(&projectiles)
	current_scenario={};current_scenario.objective_flags=1;current_scenario.control_types={0,1,1,1,2,2,2,2,2}
	goals:=[4][2]int{{12,2},{12,12},{52,2},{20,2}}
	for goal,example in goals {
		clear(&units)
		for cell in 0..<MAP_W*MAP_H {terrain_flags[cell]=0;wall_health[cell]=0}
		if example==3 {for y in 0..=12 {terrain_flags[y*MAP_W+8]=64}}
		u:=Unit{x=2,y=2,target_x=f32(goal.x),target_y=f32(goal.y),kind=0,team=0,order_target=-1,building_target=-1,mine_index=-1,gather_index=-1,move_order=true,sprite_name=sprite_for_kind(0)}
		configure_unit(&u);u.entity_id=1;u.native_slot=1;u.native_callback_order=3;u.native_callback_suborder=31;append(&units,u);native_unit_grid_rebuild()
		mission_result=0;paused=false;mission_elapsed=0;campaign_check_ticks=-1000000;mounted_level=0;ai_clock=0;world_revision+=1
		for tick in 0..<5000 {
			update_simulation(ANIMATION_TICK)
			cell:=navigation_cell(units[0].x,units[0].y)
			if !is_walkable_tile(cell%MAP_W,cell/MAP_W) {fmt.println("FAIL movement entered obstacle",example,tick);return false}
			if abs(units[0].x-f32(goal.x))+abs(units[0].y-f32(goal.y))<0.02 {break}
		}
		if abs(units[0].x-f32(goal.x))+abs(units[0].y-f32(goal.y))>=0.02 {fmt.println("FAIL live movement destination",example,units[0].x,units[0].y);return false}
	}
	fmt.println("PASS live horizontal/diagonal movement, twenty-step route replanning, obstacle detour")
	clear(&units)
	for cell in 0..<MAP_W*MAP_H {terrain_flags[cell]=0;wall_health[cell]=0}
	starts:=[4][2]int{{2,2},{2,4},{20,2},{20,4}}
	ends:=[4][2]int{{20,4},{20,2},{2,4},{2,2}}
	for start,i in starts {
		u:=Unit{x=f32(start.x),y=f32(start.y),target_x=f32(ends[i].x),target_y=f32(ends[i].y),kind=0,team=0,order_target=-1,building_target=-1,mine_index=-1,gather_index=-1,move_order=true,sprite_name=sprite_for_kind(0)}
		configure_unit(&u);u.entity_id=u32(i+1);u.native_slot=u16(i+1);u.native_callback_order=3;u.native_callback_suborder=31;append(&units,u)
	}
	native_unit_grid_rebuild();mission_result=0;paused=false;mission_elapsed=0;campaign_check_ticks=-1000000;ai_clock=0;world_revision+=1
	for tick in 0..<5000 {
		if tick==300 {for y in 0..=6 {terrain_flags[y*MAP_W+11]=64};world_revision+=1}
		update_simulation(ANIMATION_TICK)
		arrived:=0
		for u,i in units {
			if abs(u.x-f32(ends[i].x))+abs(u.y-f32(ends[i].y))<0.02 {arrived+=1}
			for v,j in units {if i<j && navigation_cell(u.next_x,u.next_y)==navigation_cell(v.next_x,v.next_y) {fmt.println("FAIL crowded movement overlap",tick,i,j,u.x,u.y,u.next_x,u.next_y,v.x,v.y,v.next_x,v.next_y);return false}}
		}
		if arrived==len(units) {break}
	}
	for u,i in units {if abs(u.x-f32(ends[i].x))+abs(u.y-f32(ends[i].y))>=0.02 {fmt.println("FAIL crowded movement destination",i,u.x,u.y);return false}}
	fmt.println("PASS four crossing orders, occupied destinations, replanning after a new obstacle")
	return true
}

capture_renderer :: proc(renderer: ^sdl.Renderer,path: string) -> bool {
	surface:=sdl.RenderReadPixels(renderer,nil)
	if surface==nil {fmt.println("Capture failed:",sdl.GetError());return false}
	defer sdl.DestroySurface(surface)
	c,err:=strings.clone_to_cstring(path,context.temp_allocator)
	if err!=nil {return false}
	return sdlimg.SavePNG(surface,c)
}

run_render_check :: proc(renderer: ^sdl.Renderer) {
	if frontend_sprites.texture==nil || portrait_sprites.texture==nil || faction_hud[0].texture==nil || faction_hud[1].texture==nil || ui_font==nil || menu_font==nil || ui_text==nil {fmt.println("FAIL original UI art/font loading");os.exit(1)}
	draw_main_menu(renderer)
	if !capture_renderer(renderer,"analysis/main_menu_preview.png") {os.exit(1)}
	draw_faction_menu(renderer)
	if !capture_renderer(renderer,"analysis/faction_menu_preview.png") {os.exit(1)}
	select_campaign(0)
	if menu_page!=2 || campaign_race!=0 {fmt.println("FAIL campaign selector transition");os.exit(1)}
	draw_campaign_menu(renderer)
	if !capture_renderer(renderer,"analysis/campaign_menu_preview.png") {os.exit(1)}
	draw_briefing(renderer)
	if !capture_renderer(renderer,"analysis/briefing_preview.png") {os.exit(1)}
	for race in 0..<2 {for number in 1..=12 {
		if !open_mission(race,number) {fmt.println("FAIL render scenario");os.exit(1)}
		if !game_started || briefing_screen {fmt.println("FAIL native campaign start transition",race,number);os.exit(1)}
		if terrain_atlas==nil || building_sprites.texture==nil || len(terrain_frames)==0 {fmt.println("FAIL render assets",race,number);os.exit(1)}
		for e in current_scenario.entities {
			if e.kind==50 {continue}
			key:=sprite_for_kind(e.kind);atlas:=atlas_for_sprite(key,e.kind>=32 && e.kind<=49)
			if _,ok:=atlas.frames[key];!ok || atlas.texture==nil {fmt.println("FAIL sprite frame",key);os.exit(1)}
		}
		projectile_names:=[6]string{"fireball","stone","arrow","cathit","water","water2"}
		projectile_counts:=[6]int{25,15,5,6,10,10}
		for name,i in projectile_names {for frame in 0..<projectile_counts[i] {
			key:=fmt.tprintf("common/other/%s.grp/%s_%d",name,name,frame)
			if _,ok:=building_sprites.frames[key];!ok {fmt.println("FAIL projectile artwork",key);os.exit(1)}
		}}
		game_started=true
		for &u in units {if friendly(u.team) && u.health>0 {u.selected=true;break}}
		camera_x=clamp(camera_x,0,f32(MAP_W*TILE-WORLD_W));camera_y=clamp(camera_y,0,f32(MAP_H*TILE-(WINDOW_H-HUD_H)))
		draw_world(renderer)
		if number==1 || number==4 || number==12 {
			if !capture_renderer(renderer,fmt.tprintf("analysis/%s%02d_preview.png",race_name(race),number)) {os.exit(1)}
		}
		_ = sdl.RenderPresent(renderer)
		fmt.printf("PASS rendered %s %02d (%s)\n",race_name(race),number,current_scenario.layout)
	}}
	if !open_mission(0,1) {os.exit(1)}
	game_started=true
	for &u in units {if friendly(u.team) && u.health>0 {u.selected=true;break}}
	kinds:=[6]int{0,1,2,7,10,11}
	frames:=[6]int{15,5,0,3,5,0}
	for kind,i in kinds {
		x,y:=(camera_x+80+f32(i)*160)/TILE,(camera_y+240)/TILE
		cell:=navigation_cell(x,y)
		for yy in max(0,cell/MAP_W-1)..=min(MAP_H-1,cell/MAP_W+1) {for xx in max(0,cell%MAP_W-1)..=min(MAP_W-1,cell%MAP_W+1) {visible[yy*MAP_W+xx]=true;explored[yy*MAP_W+xx]=true}}
		p:=Projectile{x=x,y=y,kind=kind,direction=2,source=-1,target=-1,building=-1,wall=-1,speed=1,active=true}
		p.native=Native_Projectile{initialized=true,active=true,kind=kind,animation=Native_Motion{frame=frames[i],active=true}}
		append(&projectiles,p)
	}
	draw_world(renderer)
	for kind,i in kinds {text_at(renderer,f32(HUD_W)+50+f32(i)*160,280,projectile_sprite(kind))}
	if !capture_renderer(renderer,"analysis/projectile_preview.png") {os.exit(1)}
	fmt.println("PASS all 24 campaign renders and entity sprite lookups")
	fmt.println("PASS projectile flight/impact artwork lookups and rendered preview")
}
