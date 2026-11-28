package warcraft1

// VA 0x00708288. Summoned creature lifetime counter interval;
// FUN_005095a0 starts the counter at 255, FUN_0050ae90 spends it.
ORIGINAL_DECAY_TICKS := [32]u8{
	0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
	0,0,0,0,0,45,0,0,45,0,45,0,45,0,0,45,
}

// Original x86 executable table at VA 0x00708390, indexed by scenario type.
// Confirmed by the maximum-health lookup in FUN_004f6870 and FUN_004ceaa0.
ORIGINAL_MAX_HEALTH := [56]u16{
	60,60,40,40,120,120,90,90,60,60,40,40,40,40,150,50,
	40,30,30,60,250,30,150,200,30,40,40,30,300,250,250,250,
	400,400,800,800,700,700,900,900,2500,2500,600,600,500,500,
	800,800,5000,5000,25500,255,0,0,0,0,
}

// Original prices are stored in units of ten resources. FUN_004ec890
// charges 0x0070842c * 10 gold and 0x00708464 * 10 lumber.
ORIGINAL_GOLD_TENS := [56]u8{
	40,40,40,40,90,90,85,85,45,45,90,90,70,70,250,250,
	250,250,250,90,0,20,20,150,20,50,10,40,200,0,0,200,
	50,50,60,60,80,80,140,140,40,40,60,60,100,100,90,90,
	250,250,0,0,5,10,0,0,
}
ORIGINAL_WOOD_TENS := [56]u8{
	0,0,0,0,20,20,0,0,5,5,0,0,0,0,0,0,
	0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
	30,30,50,50,50,50,30,30,40,40,50,50,40,40,40,40,
	200,200,10,0,0,0,0,0,
}

original_cost :: proc(kind: int) -> (gold,wood: int) {
	if kind < 0 || kind >= len(ORIGINAL_GOLD_TENS) { return 0,0 }
	return int(ORIGINAL_GOLD_TENS[kind])*10,int(ORIGINAL_WOOD_TENS[kind])*10
}

// FUN_004de200 reads these dimensions at 0x007084d8 (two u16s/type).
original_building_size :: proc(kind: int) -> (width,height: int) {
	switch kind {
	case 32,33,38,39,46,47: return 2,2
	case 45: return 3,2
	case 48,49: return 4,4
	case 50: return 3,3
	case: return 3,3
	}
}

// FUN_004ddfd0 uses the executable's 0x007084d8 footprint table for target
// classes 32..50; units are one cell and class 50 (mine) is 3x3.
native_distance_to_entity :: proc(from: [2]int,to: [2]int,kind: int) -> int {
	x,y:=to[0],to[1]
	if kind>=32 && kind<=50 {
		width,height:=original_building_size(kind)
		half_w,half_h:=width>>1,height>>1
		if from[0]>x {
			x+=half_w
			if half_w+x<=from[0] {x+=half_w-(1-(width&1))}
		} else {x+=half_w}
		if from[1]>y {
			y+=half_h
			if half_h+y<=from[1] {y+=half_h-(1-(height&1))}
		} else {y+=half_h}
	}
	return max(abs(from[0]-x),abs(from[1]-y))
}

// 00506970 ranks active class-50 mines using 004ddfd0 distances to the team's
// home anchor, the worker, and one quarter of the human home distance.
native_computer_mine_score :: proc(unit_index,mine_index: int) -> int {
	if unit_index<0 || unit_index>=len(units) || mine_index<0 || mine_index>=len(mines) {return 0x7fffffff}
	unit:=units[unit_index];mine:=mines[mine_index]
	worker:=unit_ground_point(unit);mine_point:=[2]int{int(mine.x),int(mine.y)}
	team_home:=native_ai_base_anchor[unit.team]
	human_home:=native_ai_base_anchor[0]
	return native_distance_to_entity(team_home,mine_point,50)+native_distance_to_entity(worker,mine_point,50)+(native_distance_to_entity(human_home,mine_point,50)>>2)
}

// Combat tables used in FUN_004da880 and FUN_004dab70.
ORIGINAL_BASIC_DAMAGE := [32]u8{9,9,0,0,255,255,13,13,0,0,0,0,0,0,0,15,0,0,0,12,0,3,0,40,0,9,4,9,65,0,0,0}
ORIGINAL_PIERCING_DAMAGE := [32]u8{1,1,0,0,0,0,1,1,4,5,6,6,6,6,10,1,0,0,0,1,0,1,1,0,3,1,1,1,0,0,0,40}
ORIGINAL_ARMOR := [56]u8{2,2,0,0,0,0,5,5,1,1,0,0,0,0,0,5,0,0,0,3,0,0,10,0,0,4,1,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0}
ORIGINAL_ATTACK_TYPE := [32]u8{12,12,12,12,1,1,12,12,2,2,0,0,0,0,0,12,12,12,12,12,12,12,12,12,12,12,12,12,12,12,12,10}
ORIGINAL_UPGRADE_BONUS := [4]int{0,2,4,0}
ORIGINAL_RANGE := [32]u8{1,1,1,1,8,8,1,1,5,4,3,2,1,2,5,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,3}
ORIGINAL_BUILD_TICKS := [56]u8{60,60,75,75,100,100,80,80,70,70,90,90,80,80,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,100,100,150,150,200,200,200,200,100,100,150,150,150,150,150,150,200,200,150,0,30,20,30,30}

// Exact DAT_0070f384 bytes used by 005057b0 to rank damaged building classes.
ORIGINAL_AI_DAMAGED_BUILDING_PRIORITY := [51]u8{
	0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
	0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
	45,45,35,35,35,35,35,35,45,45,15,15,15,15,15,15,50,50,0,
}

original_training_seconds :: proc(kind: int) -> f32 {
	if kind<0 || kind>=len(ORIGINAL_BUILD_TICKS) {return 1}
	producer:=34+kind%2
	if kind/2==1 {producer=40+kind%2}
	if kind/2==5 {producer=38+kind%2}
	if kind/2==6 {producer=36+kind%2}
	return native_production_duration(producer,int(ORIGINAL_BUILD_TICKS[kind]))
}
original_construction_seconds :: proc(kind: int) -> f32 {
	if kind<0 || kind>=len(ORIGINAL_BUILD_TICKS) {return 1}
	// FUN_0050acc0 advances construction on every tenth simulation tick.
	return f32(int(ORIGINAL_BUILD_TICKS[kind])+1)*10*ANIMATION_TICK
}

// Legacy recreation save field; live damage and projectile RNG now share
// native_game_random_state, as original FUN_004e5a30 callers do.
combat_random_state: u32 = 1
native_game_random_state: u32 = 1
// FUN_004dab70, target branch. Preserve the original RNG update even on misses.
native_damage_roll :: proc(kind,defender,weapon,armor: int,seed: ^u32) -> int {
	if kind<0 || kind>=32 || defender<0 || defender>=56 {return 0}
	seed^=0x015a4e35*seed^+1
	if (seed^>>16)&0x7fff>=0x6666 {return 0}
	base,piercing:=int(ORIGINAL_BASIC_DAMAGE[kind]),int(ORIGINAL_PIERCING_DAMAGE[kind])
	bonus:=ORIGINAL_UPGRADE_BONUS[clamp(weapon,0,3)]
	if kind==8 || kind==9 {piercing+=bonus} else {base+=bonus}
	protection:=int(ORIGINAL_ARMOR[defender])+ORIGINAL_UPGRADE_BONUS[clamp(armor,0,3)]
	return min(255,max(0,base-protection)+piercing)
}

combat_damage :: proc(attacker: Unit,target,building: int) -> f32 {
	kind:=attacker.kind
	if kind>=52 && kind<=55 {kind=2+kind%2}
	if kind<0 || kind>=32 {return 0}
	level:=0
	if network_active {level=int(current_scenario.upgrades[1][attacker.team])
	} else if friendly(attacker.team) {level=weapon_level} else {level=int(current_scenario.upgrades[1][attacker.team])}
	if kind==8 || kind==9 {
		if network_active {level=int(current_scenario.upgrades[0][attacker.team])
		} else if friendly(attacker.team) {level=ranged_level} else {level=int(current_scenario.upgrades[0][attacker.team])}
	}
	armor:=0
	defender_kind:=-1
	if target>=0 && target<len(units) {
		defender:=units[target]
		defender_kind=defender.kind
		if defender_kind>=52 && defender_kind<=55 {defender_kind=2+defender_kind%2}
		if network_active {armor=int(current_scenario.upgrades[9][defender.team])
		} else if friendly(defender.team) {armor=armor_level} else {armor=int(current_scenario.upgrades[9][defender.team])}
	} else if building>=0 && building<len(buildings) {
		defender:=buildings[building];defender_kind=defender.kind
		if network_active {armor=int(current_scenario.upgrades[9][defender.team])
		} else if friendly(defender.team) {armor=armor_level} else {armor=int(current_scenario.upgrades[9][defender.team])}
	}
	if defender_kind<0 {return f32(min(255,int(ORIGINAL_BASIC_DAMAGE[kind])+int(ORIGINAL_PIERCING_DAMAGE[kind])+ORIGINAL_UPGRADE_BONUS[clamp(level,0,3)]))}
	// Original damage selection shares FUN_004e5a30's gameplay RNG stream;
	// projectile arc randomness is tracked separately by the current port.
	return f32(native_damage_roll(kind,defender_kind,level,armor,&native_game_random_state))
}

original_max_health :: proc(kind: int) -> f32 {
	// Carrying-worker IDs are alternate art states of the worker.
	if kind >= 52 && kind <= 55 { return 40 }
	if kind < 0 || kind >= len(ORIGINAL_MAX_HEALTH) { return 1 }
	return f32(ORIGINAL_MAX_HEALTH[kind])
}

native_mine_alive :: proc(mine: Mine) -> bool {
	return mine.health>0 && mine.gold>0 && mine.death.phase==0
}

// The original mine's 3x3 footprint stays blocked until the death script's
// occupancy-clear checkpoint, even after its HP or gold reaches zero.
native_mine_occupies :: proc(mine: Mine) -> bool {
	return mine.death.phase<2
}

