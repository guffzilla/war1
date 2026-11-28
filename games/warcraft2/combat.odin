package warcraft2

// The post-roll eligibility checks in 004bd8f0. Splash damage computes its
// random amount before reaching this gate, so callers must invoke it afterward.
native_unit_damage_eligible :: proc(attacker_owner,victim_owner: int, victim_flags: u16, victim_gate: i16, damage: u8, force_damage,scenario_override: bool, game_mode: u16) -> bool {
	if victim_flags&7!=0 || victim_flags&8!=0 || victim_gate!=0 || damage==0 {return false}
	neutral_shield:=(victim_owner==0x65 && attacker_owner!=0x18 && (game_mode==0x53ca || game_mode==0x53cc || game_mode==0x53dc))
	if neutral_shield && !force_damage && !scenario_override {return false}
	return true
}

native_player_upgrade_levels :: proc(world: ^Pud, owner: u8) -> [11]u8 {
	if owner<16 {return world.player_upgrade_levels[int(owner)]}
	return [11]u8{}
}

native_upgraded_basic_damage :: proc(assets: ^Unit_Assets, kind: u8, levels: [11]u8) -> int {
	if int(kind)>=len(assets.rules) {return 0}
	attacker:=assets.rules[kind]
	basic:=attacker.basic_damage
	if kind==18 && levels[10]!=0 {return 0}
	if attacker.damage_upgrade_eligible {
		if attacker.flags&8!=0 {basic+=int(levels[3])*5}
		else if attacker.flags&4!=0 {basic+=int(levels[6])*15}
		else if kind!=8 && kind!=9 && kind!=18 && kind!=19 {basic+=int(levels[1])*2}
	}
	return max(0,basic)
}

native_upgraded_piercing_damage :: proc(assets: ^Unit_Assets, kind: u8, levels: [11]u8) -> int {
	if int(kind)>=len(assets.rules) {return 0}
	attacker:=assets.rules[kind]
	piercing:=attacker.piercing_damage
	if kind==8 || kind==9 || kind==18 || kind==19 {
		piercing+=int(levels[0])*2
		if kind==18 && levels[10]!=0 {piercing+=attacker.basic_damage}
	}
	return max(0,piercing)
}

native_upgraded_armor :: proc(assets: ^Unit_Assets, kind: u8, levels: [11]u8) -> int {
	if int(kind)>=len(assets.rules) {return 0}
	defender:=assets.rules[kind]
	armor:=defender.armor
	if defender.armor_upgrade_eligible {
		if defender.flags&8!=0 {armor+=int(levels[4])*5}
		else {armor+=int(levels[2])*2}
	}
	return max(0,armor)
}

// 004bd770 applies the attacker's weapon upgrades and defender's armor level
// before the native random roll. The caller supplies each owner's effect rows.
native_base_damage_upgraded :: proc(assets: ^Unit_Assets, attacker_kind, defender_kind: u8, attacker_levels,defender_levels: [11]u8, doubled: bool, rng_state: ^u32) -> u8 {
	if int(attacker_kind) >= len(assets.rules) || int(defender_kind) >= len(assets.rules) { return 0 }
	basic := max(0,native_upgraded_basic_damage(assets,attacker_kind,attacker_levels)-native_upgraded_armor(assets,defender_kind,defender_levels))
	piercing := native_upgraded_piercing_damage(assets,attacker_kind,attacker_levels)
	total := basic+piercing
	if doubled { total *= 2 }
	if total == 0 { return 0 }
	minimum := (total+1)/2
	damage := minimum + int(native_random(rng_state)%u32(minimum+1))
	return u8(min(255,damage))
}

// The zero-upgrade fixture path remains a thin wrapper around the complete
// level-aware calculation.
native_base_damage :: proc(assets: ^Unit_Assets, attacker_kind, defender_kind: u8, doubled: bool, rng_state: ^u32) -> u8 {
	return native_base_damage_upgraded(assets,attacker_kind,defender_kind,[11]u8{},[11]u8{},doubled,rng_state)
}

// 004bdbd0's unrolled projectile payload when upgrades are zero. Splash damage
// is attenuated and armor-checked separately by 004afb50 at impact.
native_projectile_payload_upgraded :: proc(assets: ^Unit_Assets, attacker_kind: u8, attacker_levels: [11]u8, doubled: bool) -> int {
	if int(attacker_kind)>=len(assets.rules) {return 0}
	basic:=native_upgraded_basic_damage(assets,attacker_kind,attacker_levels)
	piercing:=native_upgraded_piercing_damage(assets,attacker_kind,attacker_levels)
	if doubled {basic*=2;piercing*=2}
	return min(255,basic+piercing)
}

native_projectile_payload :: proc(assets: ^Unit_Assets, attacker_kind: u8, doubled: bool) -> int {
	return native_projectile_payload_upgraded(assets,attacker_kind,[11]u8{},doubled)
}

// Ports the per-victim part of 004afb50. distance_sq is max(dx*dx,dy*dy),
// measured from the victim's footprint center to the projectile impact point.
native_splash_damage :: proc(payload, armor, distance_sq: int, armor_mode: u8, rng_state: ^u32) -> u8 {
	if distance_sq>=0x700 {return 0}
	damage:=payload
	if distance_sq>=0x200 {damage >>= 2}
	if armor_mode==0 {damage=max(0,damage-armor)}
	if damage<=0 {return 0}
	minimum:=(damage+1)/2
	// The native result is passed to a byte parameter; 256 wraps to zero.
	return u8(minimum+int(native_random(rng_state)%u32(minimum+1)))
}


// 004bd770 with a null +88 target: upgrades/bloodlust apply, armor does not.
native_coordinate_attack_damage :: proc(assets:^Unit_Assets,kind:u8,levels:[11]u8,doubled:bool,rng:^u32) -> u8 {
 total:=native_upgraded_basic_damage(assets,kind,levels)+native_upgraded_piercing_damage(assets,kind,levels)
 if doubled {total*=2}
 if total==0 {return 0}
 minimum:=(total+1)/2
 return u8(min(255,minimum+int(native_random(rng)%u32(minimum+1))))
}
