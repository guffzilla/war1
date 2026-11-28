package warcraft1

import "core:encoding/json"
import "core:fmt"
import "core:os"

Native_Projectile_Record :: struct {
	kind,flags,state,damage,x,y,pc,wait,frame,distance,arc_step,arc_height,target_x,target_y,health: int,
	random_state: u32,
}
Native_Projectile_Case :: struct {
	kind,defender: int,start,target: [2]int,seed: u32,move_target: bool,
	native: struct {initial: Native_Projectile_Record,frames: [dynamic]Native_Projectile_Record},
}

projectile_record_matches :: proc(p: Native_Projectile,seed: u32,health: int,e: Native_Projectile_Record) -> bool {
	return p.kind==e.kind && p.flags==e.flags && p.state==e.state && p.damage==e.damage && (p.x&65535)==e.x && (p.y&65535)==e.y && p.animation.pc==e.pc && p.animation.wait==e.wait && p.animation.frame==e.frame && p.distance==e.distance && p.arc_step==e.arc_step && p.target_x==e.target_x && p.target_y==e.target_y && seed==e.random_state && health==e.health
}

run_native_projectile_check :: proc() -> bool {
	load_animation_script()
	bytes,err:=os.read_entire_file("analysis/native_projectile_cases.json",context.allocator)
	if err!=nil {fmt.println("FAIL reading projectile fixtures");return false};defer delete(bytes)
	cases: [dynamic]Native_Projectile_Case
	if json.unmarshal(bytes,&cases)!=nil {fmt.println("FAIL decoding projectile fixtures");return false}
	defer {for example in cases {delete(example.native.frames)};delete(cases)}
	frames,failures,constructors:=0,0,0
	for example,i in cases {
		seed:=example.seed;damage:=native_damage_roll(example.kind,example.defender,0,0,&seed)
		w,h:=1,1
		if example.defender>=32 {w,h=original_building_size(example.defender)}
		start:=[2]int{example.start.x*16+8,example.start.y*16+8}
		target:=[2]int{example.target.x*16+w*8,example.target.y*16+h*8}
		p:=native_projectile_begin(int(ORIGINAL_ATTACK_TYPE[example.kind]),start,target,damage,true,&seed)
		health:=10000
		if projectile_record_matches(p,seed,health,example.native.initial) {constructors+=1} else {failures+=1;fmt.println("FAIL projectile constructor",i,p,seed,example.native.initial)}
		position:=example.target
		for expected,tick in example.native.frames {
			if example.move_target && tick==30 {position.x+=4}
			impact:=native_projectile_tick(&p,&seed)
			if impact {
				if p.kind==1 {
					center:=[2]int{p.x>>4,p.y>>4}
					for y in position.y..<position.y+h {for x in position.x..<position.x+w {health-=native_splash_cell_damage(center,{x,y},example.defender>=32)}}
				} else {health-=p.damage}
			}
			frames+=1
			if !projectile_record_matches(p,seed,health,expected) {failures+=1;if failures<=5 {fmt.printf("FAIL projectile %d tick %d: actual=%v seed=%d health=%d expected=%v\n",i,tick,p,seed,health,expected)}}
		}
	}
	fmt.printf("Native projectile comparison: %d/%d constructors; %d frames, %d mismatches\n",constructors,len(cases),frames,failures)
	wall_bytes,wall_err:=os.read_entire_file("analysis/native_wall_damage_cases.json",context.allocator)
	if wall_err!=nil {return false};defer delete(wall_bytes)
	walls: [dynamic]struct {levels,damage: int,native: struct{remaining: int,destroyed: bool}}
	if json.unmarshal(wall_bytes,&walls)!=nil {return false};defer delete(walls)
	wall_failures:=0
	for example in walls {
		remaining:=max(0,example.levels-native_wall_damage(example.damage))
		if remaining!=example.native.remaining || (remaining==0)!=example.native.destroyed {wall_failures+=1;if wall_failures<=4 {fmt.println("FAIL wall damage",example,remaining)}}
	}
	fmt.printf("Native wall damage comparison: %d/%d matched\n",len(walls)-wall_failures,len(walls))
	return failures==0 && wall_failures==0
}

run_projectile_integration_check :: proc() -> bool {
	// Save checks need a complete mission header and native entity identities.
	if !open_mission(0,1) || !load_terrain_cells() {return false}
	bytes,err:=os.read_entire_file("analysis/native_projectile_cases.json",context.allocator)
	if err!=nil {return false};defer delete(bytes)
	cases: [dynamic]Native_Projectile_Case
	if json.unmarshal(bytes,&cases)!=nil {return false}
	defer {for example in cases {delete(example.native.frames)};delete(cases)}
	for &b in buildings {delete(b.queue)}
	clear(&buildings);clear(&mines)
	for cell in 0..<MAP_W*MAP_H {terrain_flags[cell]=0;wall_health[cell]=0;road_cells[cell]=false}
	for example,i in cases {
		clear(&units);clear(&buildings);clear(&projectiles)
		source:=Unit{x=f32(example.start.x),y=f32(example.start.y),target_x=f32(example.start.x),target_y=f32(example.start.y),kind=example.kind,native_sound_id=native_unit_sound_id(example.kind,i),team=0,order_target=-1,building_target=-1,mine_index=-1,gather_index=-1,sprite_name=sprite_for_kind(example.kind)}
		configure_unit(&source);source.entity_id=1;source.native_slot=1;append(&units,source)
		w,h:=1,1;target_index,building_index:=1,-1
		if example.defender>=32 {
			w,h=original_building_size(example.defender);target_index,building_index=-1,0
			append(&buildings,Building{x=f32(example.target.x),y=f32(example.target.y),team=1,kind=example.defender,sprite_name=sprite_for_kind(example.defender),health=10000,max_health=10000,footprint=w,height=h,builder=-1})
		} else {
			u:=Unit{x=f32(example.target.x),y=f32(example.target.y),target_x=f32(example.target.x),target_y=f32(example.target.y),kind=example.defender,native_sound_id=native_unit_sound_id(example.defender,i+1),team=1,order_target=-1,building_target=-1,mine_index=-1,gather_index=-1,sprite_name=sprite_for_kind(example.defender)}
			configure_unit(&u);u.entity_id=2;u.native_slot=2;u.health,u.max_health=10000,10000;append(&units,u)
		}
		if building_index>=0 {buildings[0].entity_id=2;buildings[0].native_slot=2}
		next_entity_id=3;campaign_check_ticks=0;native_unit_grid_rebuild()
		for &id in native_depot_ids {id=0}
		native_game_random_state=example.seed
		damage:=native_damage_roll(example.kind,example.defender,0,0,&native_game_random_state)
		launch_projectile(Projectile{x=source.x+0.5,y=source.y+0.5,target_x=f32(example.target.x)+f32(w)/2,target_y=f32(example.target.y)+f32(h)/2,damage=f32(damage),speed=1,team=0,target=target_index,building=building_index,wall=-1,kind=int(ORIGINAL_ATTACK_TYPE[example.kind]),source=0,active=true})
		for expected,tick in example.native.frames {
			if example.move_target && tick==30 {units[1].x+=4;units[1].target_x=units[1].x;units[1].ground_cell=navigation_cell(units[1].x,units[1].y);native_unit_grid_rebuild()}
			update_projectiles(ANIMATION_TICK)
			health:=int(units[1].health) if target_index>=0 else int(buildings[0].health)
			if health!=expected.health || native_game_random_state!=expected.random_state {fmt.println("FAIL live projectile impact/RNG",i,tick,health,expected.health,native_game_random_state,expected.random_state);return false}
			if expected.flags&1==0 && !projectile_record_matches(projectiles[0].native,native_game_random_state,health,expected) {fmt.println("FAIL live projectile trajectory",i,tick);return false}
			if tick==20 {
				data,jerr:=json.marshal(snapshot_game());if jerr!=nil {return false}
				restored:Save_Game
				if json.unmarshal(data,&restored)!=nil || !validate_save(restored) {fmt.println("FAIL projectile save validation",i);return false}
				clock:=restored.projectiles[0].native_clock
				restored.projectiles[0].native_clock=-1
				if validate_save(restored) {fmt.println("FAIL invalid projectile clock accepted",i);return false}
				restored.projectiles[0].native_clock=clock
				for p,j in restored.projectiles {projectiles[j]=p}
				for u in restored.units {delete(u.sprite_name)}
				for b in restored.buildings {delete(b.sprite_name);delete(b.queue)}
				delete(restored.units);delete(restored.buildings);delete(restored.mines);delete(restored.projectiles);delete(data)
			}
		}
	}
	clear(&projectiles)
	for count in 0..<101 {
		launch_projectile(Projectile{x=2.5,y=2.5,target_x=8.5,target_y=8.5,speed=1,kind=2,source=-1,target=-1,building=-1,wall=-1,active=true})
	}
	if len(projectiles)!=100 {fmt.println("FAIL native projectile capacity",len(projectiles));return false}
	clear(&projectiles)
	fmt.println("PASS live projectile trajectories/impacts/RNG, moving targets, save resumption, hundred-slot cap")
	// The dispatcher battle oracle in run_combat_integration_check covers real
	// ranged command/launch/flight order, including a reacting defender.
	return true
}
