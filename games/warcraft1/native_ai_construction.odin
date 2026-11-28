package warcraft1

// DAT_0070f370, indexed by kind. The adjacent damaged-building table is
// intentionally separate: a lost Hall outranks a damaged Castle.
ORIGINAL_AI_RESERVED_BUILDING_PRIORITY := [51]u8{
	0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
	0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
	50,50,40,40,40,40,40,40,120,120,20,20,20,20,20,20,0,0,0,
}

// A pre-38 save lacks unit request eligibility and the new release phase.
// Only recover eligibility tied to an identifiable surviving authored unit.
native_ai_migrate_unit_requests :: proc() {
	for &unit in units {
		if !native_unit_alive(unit) || !native_ai_loaded_rebuild_eligible(unit.kind,unit.team) {continue}
		for entity in current_scenario.entities {
			if entity.owner==unit.team && entity.kind==unit.kind && entity.x==f32(unit.native_ai_anchor.x) && entity.y==f32(unit.native_ai_anchor.y) {unit.native_ai_rebuild=true;break}
		}
	}
}

// Normalize request eligibility on every load, including saves made before
// the loader's worker/monster/guard exits were represented correctly.
native_ai_correct_unit_rebuild_metadata :: proc() {
	for &unit in units {
		if native_ai_loaded_rebuild_eligible(unit.kind,unit.team) {continue}
		unit.native_ai_rebuild=false
		if unit.native_ai_reserved {unit.native_ai_reserved=false;unit.team=native_neutral_owner()}
	}
}

// 0050a2f0: reserved entities decrement +0x4c once per simulation tick;
// they never run the ordinary animation, production or death callbacks.
native_ai_reserved_building_tick :: proc(b: ^Building,dt: f32) {
	b.native_ai_reserve_clock+=dt
	for b.native_ai_reserve_clock>=ANIMATION_TICK-0.00001 {
		b.native_ai_reserve_clock=max(0,b.native_ai_reserve_clock-ANIMATION_TICK)
		if b.native_ai_reserve_timer>0 {b.native_ai_reserve_timer-=1}
	}
}

// Older saves lack reservation eligibility. Recover authored survivors and
// current worker roles; already released proposals cannot be reconstructed.
native_ai_migrate_rebuild_metadata :: proc() {
	for &b in buildings {
		if b.health<=0 || native_player_control(b.team)!=1 {continue}
		if b.constructing {b.native_ai_rebuild=true;continue}
		for entity in current_scenario.entities {
			if entity.owner==b.team && entity.kind==b.kind && entity.x==b.x && entity.y==b.y && b.kind<48 {b.native_ai_rebuild=true;break}
		}
	}
	for &unit in units {
		if !native_unit_alive(unit) || native_player_control(unit.team)!=1 || !is_worker(unit) {continue}
		unit.native_ai_flags&=~u16(3)
		if unit.construction_target>=0 || unit.repair_target>=0 {unit.native_ai_flags|=2} else if unit.mining {unit.native_ai_flags|=1}
	}
}

// 005057b0 scans all 200 shared records, rejects status +0x10 bits 0..2,
// then keeps the first slot on equal priority. Records without a native slot
// are outside the modeled pool. The Odin death lifecycle maps +0x10 bit 1 to
// the dying phase and bit 2 to the released/cleanup phase; AI-reserved
// structures have the native 0x200 state after cleanup and remain eligible.
// A zero-HP structure with no death status is still a native candidate.
native_ai_building_selector_status :: proc(b: Building) -> u16 {
	if b.native_ai_reserved {return 0x0200}
	if b.death.phase==1 {return 0x0002}
	if b.death.phase>=2 {return 0x0004}
	return 0
}

native_ai_worker_building :: proc(team: u8) -> int {
	candidate:=-1;priority:=0
	focus_hall:=team_gold[team]<200 && team_wood[team]<100
	for slot in 1..=200 {
		for b,index in buildings {
			if b.native_slot!=u16(slot) {continue}
			// Released Odin records stay in the history array after the native
			// slot becomes free. A later structure can reuse that slot, so the
			// stale record must not shadow the current pool occupant.
			if b.health<=0 && b.death.phase>=2 && !b.death.release_pending && !b.native_ai_reserved {continue}
			if (native_ai_building_selector_status(b)&0x0007)!=0 {break}
			if b.team!=team || b.kind<32 || b.kind>50 || focus_hall && b.kind!=40 && b.kind!=41 {break}
			value:=0
			if b.native_ai_reserved {
				if b.native_ai_reserve_timer==0 {value=int(ORIGINAL_AI_RESERVED_BUILDING_PRIORITY[b.kind])}
			} else if int(b.health)<int(original_max_health(b.kind))*3/4 {
				value=int(ORIGINAL_AI_DAMAGED_BUILDING_PRIORITY[b.kind])
			}
			if value>priority {candidate,priority=index,value}
			break
		}
	}
	return candidate
}

// 004de5f0: placement uses mask 0x3dc for structures, with no road,
// settlement-distance, exploration, race or technology prerequisite.
native_ai_rebuild_site_open :: proc(b: Building) -> bool {
	x,y:=int(b.x),int(b.y);w,h:=original_building_size(b.kind)
	if x<0 || y<0 || x+w>MAP_W || y+h>MAP_H {return false}
	for yy in y..<y+h {for xx in x..<x+w {
		cell:=yy*MAP_W+xx
		if terrain_flags[cell]&0x3dc!=0 {return false}
		for unit in units {if native_unit_alive(unit) && unit_occupies_ground(unit) && unit_ground_cell(unit)==cell {return false}}
		for other in buildings {if (other.health>0 || other.death.phase<2) && xx>=int(other.x) && yy>=int(other.y) && xx<int(other.x)+other.footprint && yy<int(other.y)+building_height(other) {return false}}
		for mine in mines {if native_mine_occupies(mine) && xx>=int(mine.x) && yy>=int(mine.y) && xx<int(mine.x)+3 && yy<int(mine.y)+3 {return false}}
	}}
	return true
}

// 00506970 frees the proposal before first-free allocation, then assigns
// callback 004ec760. Failed proposals receive the original 255-tick delay.
native_ai_worker_rebuild :: proc(worker,index: int) -> bool {
	old:=buildings[index];team:=old.team
	gold,wood,size,seconds:=building_cost(old.kind)
	paid:=old.kind!=40 && old.kind!=41
	if paid && (team_gold[team]<gold || team_wood[team]<wood) {
		buildings[index].native_ai_reserve_timer=255;return false
	}
	if paid {team_gold[team]-=gold;team_wood[team]-=wood}
	if !native_ai_rebuild_site_open(old) {
		// The original refunds even a Hall whose initial purchase was skipped.
		team_gold[team]+=gold;team_wood[team]+=wood
		buildings[index].native_ai_reserve_timer=255;return false
	}
	buildings[index].native_ai_reserved=false
	slot:=native_allocate_entity_slot()
	if slot==0 {
		buildings[index].native_ai_reserved=true;buildings[index].native_ai_reserve_timer=255
		if paid {team_gold[team]+=gold;team_wood[team]+=wood}
		return false
	}
	_,height:=original_building_size(old.kind)
	append(&buildings,Building{entity_id=allocate_entity_id(),native_slot=slot,x=old.x,y=old.y,team=team,kind=old.kind,sprite_name=sprite_for_kind(old.kind),health=original_max_health(old.kind),max_health=original_max_health(old.kind),footprint=size,height=height,constructing=true,build_wait=10,build_remaining=seconds,build_duration=seconds,builder=worker,native_ai_rebuild=true,native_ai_idle=native_animation_begin(old.kind,2)})
	native_structure_grid_register(NATIVE_OCCUPANT_BUILDING,buildings[len(buildings)-1].native_slot,team,int(old.x),int(old.y),size,height)
	native_score_register_building(&buildings[len(buildings)-1])
	// 005095a0 consumes an initial animation-delay draw for buildings too.
	buildings[len(buildings)-1].native_startup_delay=u8(native_game_rand15()&7)
	stop_unit(&units[worker],true)
	units[worker].native_ai_flags|=2
	units[worker].construction_target=len(buildings)-1
	units[worker].native_callback_order,units[worker].native_callback_suborder=3,14
	world_revision+=1
	return true
}
