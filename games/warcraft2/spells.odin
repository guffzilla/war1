package warcraft2

import "core:fmt"

Spell_Target_Mode :: enum u8 { NONE, HOLY_VISION, HEAL, SLOW, HASTE, RAISE_DEAD, EXORCISM, BLOODLUST, UNHOLY_ARMOR, POLYMORPH, FLAME_SHIELD, INVISIBILITY, BLIZZARD, EYE_OF_KILROGG, DEATH_COIL, WHIRLWIND, RUNES, DEATH_AND_DECAY }

HOLY_VISION_SPELL_ID :: 0
HOLY_VISION_MANA_COST :: 25
HOLY_VISION_DURATION_TICKS :: 15
HEAL_SPELL_ID :: 1
HEAL_UPGRADE_ID :: 35
PALADIN_TRAINING_UPGRADE_ID :: 33
HEAL_MANA_PER_HP :: 5
HEAL_MAX_HP_PER_CAST :: 40
SLOW_SPELL_ID :: 6
SLOW_UPGRADE_ID :: 39
HASTE_SPELL_ID :: 16
HASTE_UPGRADE_ID :: 48
RAISE_DEAD_SPELL_ID :: 13
RAISE_DEAD_UPGRADE_ID :: 45
RAISE_DEAD_UNIT_KIND :: 55
NATIVE_RAISE_DEAD_MANA_COST :: 50 // Per skeleton.
NATIVE_RAISE_DEAD_RANGE_SQUARED :: 36
EXORCISM_UPGRADE_ID :: 36
EXORCISM_SPELL_ID :: 3
EXORCISM_MANA_PER_HP :: 4
EXORCISM_AREA_RADIUS :: 3
EXORCISM_EFFECT_KIND :: 8
BLOODLUST_SPELL_ID :: 11
BLOODLUST_UPGRADE_ID :: 44
OGRE_MAGE_TRAINING_UPGRADE_ID :: 32
BLOODLUST_MANA_COST :: 60
BLOODLUST_DURATION_TICKS :: 750
BLOODLUST_EFFECT_KIND :: 0x16
EYE_OF_KILROGG_SPELL_ID :: 10
EYE_OF_KILROGG_UPGRADE_ID :: 38
EYE_OF_KILROGG_UNIT_KIND :: 45
EYE_OF_KILROGG_MANA_COST :: 70
DEATH_COIL_SPELL_ID :: 14
DEATH_COIL_UPGRADE_ID :: 46
DEATH_COIL_PROJECTILE_CLASS :: 10
DEATH_COIL_MANA_COST :: 100
DEATH_COIL_TOTAL_DAMAGE :: 50
WHIRLWIND_SPELL_ID :: 15
WHIRLWIND_UPGRADE_ID :: 47
WHIRLWIND_MANA_COST :: 100
WHIRLWIND_PROJECTILE_CLASS :: 12
WHIRLWIND_DURATION_TICKS :: 800
WHIRLWIND_DAMAGE_PAYLOAD :: 4
RUNES_SPELL_ID :: 18
RUNES_UPGRADE_ID :: 50
RUNES_MANA_COST :: 200
RUNE_TRAP_CAPACITY :: 50
RUNES_PER_CAST :: 5
RUNE_TRAP_DURATION_TICKS :: 0x800
RUNE_TRAP_DAMAGE :: 50
RUNE_TRAP_VISUAL_KIND :: 0x0b
RUNE_TRAP_EXPLOSION_KIND :: 0x17
DEATH_AND_DECAY_SPELL_ID :: 19
DEATH_AND_DECAY_UPGRADE_ID :: 51
DEATH_AND_DECAY_MANA_COST :: 30
DEATH_AND_DECAY_PROJECTILE_CLASS :: 6
DEATH_AND_DECAY_FIELDS_PER_CAST :: 5
DEATH_AND_DECAY_DURATION_TICKS :: 10
DEATH_AND_DECAY_DAMAGE_PAYLOAD :: 10
UNHOLY_ARMOR_SPELL_ID :: 17
UNHOLY_ARMOR_UPGRADE_ID :: 49
UNHOLY_ARMOR_MANA_COST :: 200
UNHOLY_ARMOR_DURATION_TICKS :: 500
UNHOLY_ARMOR_EFFECT_KIND :: 0x16
POLYMORPH_SPELL_ID :: 8
POLYMORPH_UPGRADE_ID :: 41
POLYMORPH_MANA_COST :: 200
POLYMORPH_UNIT_KIND :: 57
POLYMORPH_EFFECT_KIND :: 0x16
FLAME_SHIELD_SPELL_ID :: 4
FLAME_SHIELD_UPGRADE_ID :: 37
FLAME_SHIELD_MANA_COST :: 80
FLAME_SHIELD_DURATION_TICKS :: 500
FLAME_SHIELD_EFFECT_KIND :: 3 // low byte of native effect type 0x203
FLAME_SHIELD_RING_CLASS :: 4
FLAME_SHIELD_RING_COUNT :: 5
FLAME_SHIELD_RING_PHASES := [5]int{0,10,20,30,40}
FLAME_SHIELD_RING_FRAMES := [5]int{0,4,2,3,5}
FLAME_SHIELD_EFFECT_START_DELAY :: 2
Flame_Shield_Pending :: struct { target, updates_left: int }
INVISIBILITY_SPELL_ID :: 7
INVISIBILITY_UPGRADE_ID :: 40
INVISIBILITY_MANA_COST :: 200
INVISIBILITY_DURATION_TICKS :: 2000
BLIZZARD_SPELL_ID :: 9
BLIZZARD_UPGRADE_ID :: 42
BLIZZARD_MANA_COST :: 25
BLIZZARD_ORDER_ID :: 47
BLIZZARD_PROJECTILE_CLASS :: 5
BLIZZARD_PROJECTILES_PER_CAST :: 5
BLIZZARD_TAIL_IMPACTS :: 10
BLIZZARD_DAMAGE_PAYLOAD :: 10
NATIVE_SLOW_MANA_COST :: 50
NATIVE_HASTE_MANA_COST :: 50
NATIVE_SPEED_MODIFIER_DURATION :: 1000
NATIVE_MANA_REGEN_FIRST_TICK :: 60
NATIVE_MANA_REGEN_INTERVAL :: 40

// Spell costs use Blizzard's published Warcraft II spell statistics, updated
// by Remastered 1.0.1 balance notes. The executable's runtime initializer for
// its zero-filled 008c5eb8 cost table remains unidentified.

native_heal_caster_kind :: proc(kind: u8) -> bool {
	// Base Paladins plus the two campaign Paladin heroes, Turalyon and Uther.
	return kind == 12 || kind == 44 || kind == 52
}

native_heal_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_heal_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || HEAL_UPGRADE_ID >= len(assets.upgrades) || PALADIN_TRAINING_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_tech_mask := u32(0x10) << HEAL_SPELL_ID
	if world.player_tech_availability[owner]&spell_tech_mask == 0 { return false }
	heal_mask := assets.upgrades[HEAL_UPGRADE_ID].completion_mask
	training_mask := assets.upgrades[PALADIN_TRAINING_UPGRADE_ID].completion_mask
	return heal_mask != 0 && training_mask != 0 && world.player_upgrade_flags[owner]&heal_mask != 0 && world.player_upgrade_flags[owner]&training_mask != 0
}

native_spell_for_caster :: proc(kind: u8) -> Spell_Target_Mode {
	if native_heal_caster_kind(kind) { return .HEAL }
	if kind == 10 || kind == 24 { return .SLOW } // Mage and Khadgar.
	if kind == 11 || kind == 21 { return .HASTE } // Death Knight and Teron Gorefiend.
	if kind == 13 || kind == 23 { return .BLOODLUST } // Ogre-Mage and Dentarg.
	return .NONE
}

native_raise_dead_caster_kind :: proc(kind: u8) -> bool {
	return kind == 11 || kind == 21 // Death Knight and Teron Gorefiend.
}

native_polymorph_caster_kind :: proc(kind: u8) -> bool {
	return kind == 10 || kind == 24 // Mage and Khadgar.
}

native_flame_shield_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_polymorph_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || FLAME_SHIELD_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << FLAME_SHIELD_SPELL_ID
	upgrade_mask := assets.upgrades[FLAME_SHIELD_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0
}

native_invisibility_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_polymorph_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || INVISIBILITY_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << INVISIBILITY_SPELL_ID
	upgrade_mask := assets.upgrades[INVISIBILITY_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0
}

native_blizzard_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_polymorph_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || BLIZZARD_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << BLIZZARD_SPELL_ID
	upgrade_mask := assets.upgrades[BLIZZARD_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0
}

native_raise_dead_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_raise_dead_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || RAISE_DEAD_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << RAISE_DEAD_SPELL_ID
	upgrade_mask := assets.upgrades[RAISE_DEAD_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0
}

native_exorcism_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_heal_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || EXORCISM_UPGRADE_ID >= len(assets.upgrades) || PALADIN_TRAINING_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << EXORCISM_SPELL_ID
	upgrade_mask := assets.upgrades[EXORCISM_UPGRADE_ID].completion_mask
	training_mask := assets.upgrades[PALADIN_TRAINING_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && training_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0 && world.player_upgrade_flags[owner]&training_mask != 0
}

native_bloodlust_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if (caster.kind != 13 && caster.kind != 23) || owner < 0 || owner >= len(world.player_resources) || BLOODLUST_UPGRADE_ID >= len(assets.upgrades) || OGRE_MAGE_TRAINING_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << BLOODLUST_SPELL_ID
	upgrade_mask := assets.upgrades[BLOODLUST_UPGRADE_ID].completion_mask
	training_mask := assets.upgrades[OGRE_MAGE_TRAINING_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && training_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0 && world.player_upgrade_flags[owner]&training_mask != 0
}

native_eye_of_kilrogg_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if (caster.kind != 13 && caster.kind != 23) || owner < 0 || owner >= len(world.player_resources) || EYE_OF_KILROGG_UPGRADE_ID >= len(assets.upgrades) || OGRE_MAGE_TRAINING_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << EYE_OF_KILROGG_SPELL_ID
	eye_mask := assets.upgrades[EYE_OF_KILROGG_UPGRADE_ID].completion_mask
	training_mask := assets.upgrades[OGRE_MAGE_TRAINING_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && eye_mask != 0 && training_mask != 0 && world.player_upgrade_flags[owner]&eye_mask != 0 && world.player_upgrade_flags[owner]&training_mask != 0
}

native_death_coil_caster_kind :: proc(kind: u8) -> bool {
	return kind == 11 || kind == 21 // Death Knight and Teron Gorefiend.
}

native_death_coil_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_death_coil_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || DEATH_COIL_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << DEATH_COIL_SPELL_ID
	upgrade_mask := assets.upgrades[DEATH_COIL_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0
}

native_whirlwind_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_death_coil_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || WHIRLWIND_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << WHIRLWIND_SPELL_ID
	upgrade_mask := assets.upgrades[WHIRLWIND_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0
}

native_death_and_decay_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_death_coil_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || DEATH_AND_DECAY_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << DEATH_AND_DECAY_SPELL_ID
	upgrade_mask := assets.upgrades[DEATH_AND_DECAY_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0
}

native_runes_caster_kind :: proc(kind: u8) -> bool {
	return kind == 13 || kind == 23 // Ogre-Mage and Dentarg.
}

native_runes_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_runes_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || RUNES_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << RUNES_SPELL_ID
	upgrade_mask := assets.upgrades[RUNES_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0
}

native_unholy_armor_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_raise_dead_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || UNHOLY_ARMOR_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << UNHOLY_ARMOR_SPELL_ID
	upgrade_mask := assets.upgrades[UNHOLY_ARMOR_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0
}

native_polymorph_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit) -> bool {
	owner := int(caster.owner)
	if !native_polymorph_caster_kind(caster.kind) || owner < 0 || owner >= len(world.player_resources) || POLYMORPH_UPGRADE_ID >= len(assets.upgrades) { return false }
	spell_mask := u32(0x10) << POLYMORPH_SPELL_ID
	upgrade_mask := assets.upgrades[POLYMORPH_UPGRADE_ID].completion_mask
	return world.player_tech_availability[owner]&spell_mask != 0 && upgrade_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0
}

native_spell_available :: proc(world: ^Pud, assets: ^Unit_Assets, caster: Placed_Unit, spell: Spell_Target_Mode) -> bool {
	if spell == .HEAL { return native_heal_spell_available(world, assets, caster) }
	if spell == .RAISE_DEAD { return native_raise_dead_spell_available(world, assets, caster) }
	if spell == .EXORCISM { return native_exorcism_spell_available(world, assets, caster) }
	if spell == .BLOODLUST { return native_bloodlust_spell_available(world, assets, caster) }
	if spell == .EYE_OF_KILROGG { return native_eye_of_kilrogg_spell_available(world, assets, caster) }
	if spell == .DEATH_COIL { return native_death_coil_spell_available(world, assets, caster) }
	if spell == .WHIRLWIND { return native_whirlwind_spell_available(world, assets, caster) }
	if spell == .DEATH_AND_DECAY { return native_death_and_decay_spell_available(world, assets, caster) }
	if spell == .RUNES { return native_runes_spell_available(world, assets, caster) }
	if spell == .UNHOLY_ARMOR { return native_unholy_armor_spell_available(world, assets, caster) }
	if spell == .POLYMORPH { return native_polymorph_spell_available(world, assets, caster) }
	if spell == .FLAME_SHIELD { return native_flame_shield_spell_available(world, assets, caster) }
	if spell == .INVISIBILITY { return native_invisibility_spell_available(world, assets, caster) }
	if spell == .BLIZZARD { return native_blizzard_spell_available(world, assets, caster) }
	owner := int(caster.owner)
	spell_id := SLOW_SPELL_ID
	upgrade_id := SLOW_UPGRADE_ID
	if spell == .HASTE { spell_id = HASTE_SPELL_ID; upgrade_id = HASTE_UPGRADE_ID }
	else if spell == .HOLY_VISION { spell_id = HOLY_VISION_SPELL_ID; upgrade_id = PALADIN_TRAINING_UPGRADE_ID }
	else if spell != .SLOW { return false }
	if (spell != .HOLY_VISION && native_spell_for_caster(caster.kind) != spell) || owner < 0 || owner >= len(world.player_resources) || upgrade_id >= len(assets.upgrades) { return false }
	if spell == .HOLY_VISION && !native_heal_caster_kind(caster.kind) { return false }
	tech_mask := u32(0x10) << u32(spell_id)
	upgrade_mask := assets.upgrades[upgrade_id].completion_mask
	return world.player_tech_availability[owner]&tech_mask != 0 && upgrade_mask != 0 && world.player_upgrade_flags[owner]&upgrade_mask != 0
}

initialize_spell_mana :: proc(assets: ^Unit_Assets, units: []Placed_Unit, mana: []int, regen_timer: []int) {
	for unit, index in units {
		if index >= len(mana) || index >= len(regen_timer) { continue }
		if int(unit.kind) >= len(assets.rules) { mana[index] = 0; regen_timer[index] = 0; continue }
		rule := assets.rules[unit.kind]
		mana[index] = max(0, min(255, rule.initial_mana))
		if rule.flags&0x20000 != 0 { regen_timer[index] = NATIVE_MANA_REGEN_FIRST_TICK }
	}
}

advance_spell_mana :: proc(assets: ^Unit_Assets, units: []Placed_Unit, alive: []bool, mana: []int, regen_timer: []int) {
	for unit, index in units {
		if index >= len(mana) || index >= len(regen_timer) || index < len(alive) && !alive[index] || int(unit.kind) >= len(assets.rules) { continue }
		if assets.rules[unit.kind].flags&0x20000 == 0 || mana[index] >= 255 { continue }
		regen_timer[index] -= 1
		if regen_timer[index] <= 0 {
			mana[index] += 1
			regen_timer[index] = NATIVE_MANA_REGEN_INTERVAL
		}
	}
}

cast_native_heal :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, hit_points, mana: []int, caster_index, target_index: int) -> (int, bool) {
	if caster_index < 0 || caster_index >= len(world.units) || target_index < 0 || target_index >= len(world.units) || caster_index >= len(alive) || target_index >= len(alive) || !alive[caster_index] || !alive[target_index] || caster_index >= len(mana) || target_index >= len(hit_points) { return 0, false }
	caster := world.units[caster_index]
	target := world.units[target_index]
	if caster.owner != target.owner || !native_heal_spell_available(world, assets, caster) { return 0, false }
	if int(target.kind) >= len(assets.rules) || assets.rules[target.kind].flags&0x08000000 == 0 { return 0, false }
	if mana[caster_index] < HEAL_MANA_PER_HP { return 0, false }
	max_hp := max(1, assets.rules[target.kind].max_hp)
	missing_hp := max_hp-hit_points[target_index]
	if missing_hp <= 0 { return 0, false }
	healed := min(HEAL_MAX_HP_PER_CAST, min(missing_hp, mana[caster_index]/HEAL_MANA_PER_HP))
	if healed <= 0 { return 0, false }
	hit_points[target_index] += healed
	mana[caster_index] -= healed*HEAL_MANA_PER_HP
	return healed, true
}

advance_spell_speed_modifiers :: proc(modifiers: []int, alive: []bool) {
	for &modifier, index in modifiers {
		if index < len(alive) && !alive[index] { continue }
		if modifier > 0 { modifier -= 1 }
		else if modifier < 0 { modifier += 1 }
	}
}

advance_spell_bloodlust :: proc(durations: []int, alive: []bool) {
	for &duration, index in durations {
		if index < len(alive) && !alive[index] { continue }
		if duration > 0 { duration -= 1 }
	}
}

advance_spell_unholy_armor :: proc(durations: []int, alive: []bool) {
	for &duration, index in durations {
		if index < len(alive) && !alive[index] { continue }
		if duration > 0 { duration -= 1 }
	}
}

advance_spell_flame_shield :: proc(durations: []int, alive: []bool) {
	for &duration, index in durations {
		if index < len(alive) && !alive[index] { continue }
		if duration > 0 { duration -= 1 }
	}
}

advance_spell_invisibility :: proc(durations: []int, alive: []bool) {
	for &duration, index in durations {
		if index < len(alive) && !alive[index] { continue }
		if duration > 0 { duration -= 1 }
	}
}

cast_native_invisibility :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, mana, invisibility_durations: []int, caster_index, target_index: int) -> bool {
	if caster_index < 0 || caster_index >= len(world.units) || target_index < 0 || target_index >= len(world.units) || caster_index >= len(alive) || target_index >= len(alive) || !alive[caster_index] || !alive[target_index] || caster_index >= len(mana) || target_index >= len(invisibility_durations) { return false }
	caster := world.units[caster_index]
	target := world.units[target_index]
	if !native_invisibility_spell_available(world, assets, caster) || int(target.kind) >= len(assets.rules) || assets.rules[target.kind].flags&0x20 != 0 || mana[caster_index] < INVISIBILITY_MANA_COST { return false }
	// Order 45 (004e22f0) sets the target's +0x44 timer to 2,000 updates.
	// A self-cast finishes with the target timer active after clearing the
	// caster's old invisibility state; other casts also reveal the Mage.
	if caster_index != target_index { invisibility_durations[caster_index] = 0 }
	invisibility_durations[target_index] = INVISIBILITY_DURATION_TICKS
	mana[caster_index] -= INVISIBILITY_MANA_COST
	return true
}

// Order 47 (004e19a0) launches five class-5 Blizzard projectiles at randomized
// points in a 5x5 tile area. 004aec70 gives each projectile payload 10 and a
// ten-impact tail; the existing class-5 simulation supplies splash and chaining.
cast_native_blizzard :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, mana: []int, projectiles: []Projectile, death_effects, impact_effects: []Death_Effect, caster_index, center_x, center_y: int, rng_state: ^u32) -> bool {
	if caster_index < 0 || caster_index >= len(world.units) || caster_index >= len(alive) || caster_index >= len(mana) || !alive[caster_index] { return false }
	caster := world.units[caster_index]
	if !native_blizzard_spell_available(world, assets, caster) || center_x < 0 || center_y < 0 || center_x >= world.width || center_y >= world.height || mana[caster_index] < BLIZZARD_MANA_COST { return false }
	free_slots: [BLIZZARD_PROJECTILES_PER_CAST]int
	free_count := 0
	for slot in 0..<PROJECTILE_POOL_CAPACITY {
		if slot >= len(projectiles) || slot >= len(death_effects) || slot >= len(impact_effects) { break }
		if !projectiles[slot].active && !death_effects[slot].active && !impact_effects[slot].active {
			free_slots[free_count] = slot
			free_count += 1
			if free_count == BLIZZARD_PROJECTILES_PER_CAST { break }
		}
	}
	if free_count != BLIZZARD_PROJECTILES_PER_CAST { return false }
	mana[caster_index] -= BLIZZARD_MANA_COST
	for shot_index in 0..<BLIZZARD_PROJECTILES_PER_CAST {
		// 004af040 scatters each impact point over five tiles on either axis;
		// 004aec70 starts the projectile above-left with its recovered jitter.
		aim_x := (center_x+int(native_random(rng_state)%5))*32-0x30
		aim_y := (center_y+int(native_random(rng_state)%5))*32-0x30
		x := aim_x-0x6e+int(native_random(rng_state)%3)*0xb-0xb
		y := aim_y-0xaa+int(native_random(rng_state)%3)*0xb-0xb
		travel := max(abs(aim_x-x), abs(aim_y-y))
		projectiles[free_slots[shot_index]] = Projectile{
			x=i16(x), y=i16(y), line=projectile_line_init(x,y,aim_x,aim_y),
			remaining_distance=travel, animation_interval=(travel+4)/5,
			tail_ticks=BLIZZARD_TAIL_IMPACTS, handler_state=2, native_flags=0x20,
			target=caster_index, attacker=caster_index, weapon_type=BLIZZARD_PROJECTILE_CLASS,
			aim_x=i16(aim_x), aim_y=i16(aim_y), damage=u8(BLIZZARD_DAMAGE_PAYLOAD), active=true,
		}
	}
	return true
}

native_spell_invisible_to_player :: proc(invisibility_durations: []int, entity_index: int, unit: Placed_Unit, local_player: int) -> bool {
	return entity_index >= 0 && entity_index < len(invisibility_durations) && invisibility_durations[entity_index] > 0 && int(unit.owner) != local_player
}

native_spell_break_invisibility :: proc(invisibility_durations: []int, entity_index: int) {
	if entity_index >= 0 && entity_index < len(invisibility_durations) { invisibility_durations[entity_index] = 0 }
}

cast_native_flame_shield :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, mana, flame_shield_durations: []int, pending: ^[dynamic]Flame_Shield_Pending, projectiles: []Projectile, death_effects,impact_effects: []Death_Effect, caster_index, target_index: int) -> bool {
	if caster_index < 0 || caster_index >= len(world.units) || target_index < 0 || target_index >= len(world.units) || caster_index >= len(alive) || target_index >= len(alive) || !alive[caster_index] || !alive[target_index] || caster_index >= len(mana) || target_index >= len(flame_shield_durations) { return false }
	caster := world.units[caster_index]
	target := world.units[target_index]
	if !native_flame_shield_spell_available(world, assets, caster) || int(target.kind) >= len(assets.rules) || assets.rules[target.kind].flags&0x20 != 0 || target_index < 0 || target_index >= len(flame_shield_durations) || flame_shield_durations[target_index] != 0 || mana[caster_index] < FLAME_SHIELD_MANA_COST { return false }
	// Order 42 (004e2110) applies the target's +0x4e timer for 500 updates.
	// Native code does not compare caster and target owners. The 0x203 effect
	// reaches its target and emits five owner-orbit effects after two updates.
	flame_shield_durations[target_index] = FLAME_SHIELD_DURATION_TICKS
	append(&pending^, Flame_Shield_Pending{target=target_index,updates_left=FLAME_SHIELD_EFFECT_START_DELAY})
	if target_index < len(motions) { spawn_native_effect(assets.script,impact_effects,death_effects,projectiles,motions[target_index],u8(FLAME_SHIELD_EFFECT_KIND)) }
	mana[caster_index] -= FLAME_SHIELD_MANA_COST
	return true
}

advance_native_flame_shield_effects :: proc(assets: ^Unit_Assets, world: ^Pud, motions: []Native_Motion, alive: []bool, pending: ^[dynamic]Flame_Shield_Pending, projectiles: []Projectile, death_effects,impact_effects: []Death_Effect) {
	for pending_index := 0; pending_index < len(pending^); {
		pending^[pending_index].updates_left -= 1
		if pending^[pending_index].updates_left > 0 { pending_index += 1; continue }
		target := pending^[pending_index].target
		if target >= 0 && target < len(world.units) && target < len(motions) && target < len(alive) && alive[target] {
			owner_motion := motions[target]
			for ring_index in 0..<FLAME_SHIELD_RING_COUNT {
				slot := native_pool_first_free_slot(projectiles,death_effects,impact_effects)
				if slot < 0 { break }
				phase := FLAME_SHIELD_RING_PHASES[ring_index]
				frame := FLAME_SHIELD_RING_FRAMES[ring_index]
				visual := Native_Motion{x=i16(int(owner_motion.x)+PROJECTILE_UPDATE_CLASS9_X[phase]),y=i16(int(owner_motion.y)+PROJECTILE_UPDATE_CLASS9_Y[phase]),frame=u8(frame),direction=owner_motion.direction}
				if !native_effect_motion_start(assets.script,&visual,u8(FLAME_SHIELD_RING_CLASS),PROJECTILE_UPDATE_SCRIPT_STATE[9]) { continue }
				projectiles[slot] = Projectile{
					x=visual.x,y=visual.y,visual=visual,
					remaining_distance=512+3*frame,curve_frame=phase,
					update_class=9,target=target,attacker=target,
					weapon_type=FLAME_SHIELD_RING_CLASS,aim_x=owner_motion.x,aim_y=owner_motion.y,
					damage=4,active=true,
				}
			}
		}
		last := len(pending^)-1
		pending^[pending_index] = pending^[last]
		_ = pop(pending)
	}
}

native_spell_invulnerability_gate :: proc(unholy_armor_durations: []int, target_index: int) -> i16 {
	if target_index >= 0 && target_index < len(unholy_armor_durations) && unholy_armor_durations[target_index] > 0 { return 1 }
	return 0
}

native_spell_damage_doubled :: proc(bloodlust_durations: []int, attacker_index: int) -> bool {
	return attacker_index >= 0 && attacker_index < len(bloodlust_durations) && bloodlust_durations[attacker_index] > 0
}

cast_native_bloodlust :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, mana, bloodlust_durations: []int, caster_index, target_index: int) -> bool {
	if caster_index < 0 || caster_index >= len(world.units) || target_index < 0 || target_index >= len(world.units) || caster_index == target_index || caster_index >= len(alive) || target_index >= len(alive) || !alive[caster_index] || !alive[target_index] || caster_index >= len(mana) || target_index >= len(bloodlust_durations) { return false }
	caster := world.units[caster_index]
	target := world.units[target_index]
	if caster.owner != target.owner || !native_bloodlust_spell_available(world, assets, caster) || int(target.kind) >= len(assets.rules) || assets.rules[target.kind].flags&0x20 != 0 || mana[caster_index] < BLOODLUST_MANA_COST { return false }
	// 004e1a10 sets the target's +0x48 damage-doubling timer to 750 updates.
	bloodlust_durations[target_index] = BLOODLUST_DURATION_TICKS
	mana[caster_index] -= BLOODLUST_MANA_COST
	return true
}

cast_native_unholy_armor :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, hit_points, mana, unholy_armor_durations: []int, caster_index, target_index: int) -> bool {
	if caster_index < 0 || caster_index >= len(world.units) || target_index < 0 || target_index >= len(world.units) || caster_index >= len(alive) || target_index >= len(alive) || !alive[caster_index] || !alive[target_index] || caster_index >= len(mana) || target_index >= len(hit_points) || target_index >= len(unholy_armor_durations) { return false }
	caster := world.units[caster_index]
	target := world.units[target_index]
	if !native_unholy_armor_spell_available(world, assets, caster) || int(target.kind) >= len(assets.rules) || assets.rules[target.kind].flags&0x20 != 0 || hit_points[target_index] <= 0 || mana[caster_index] < UNHOLY_ARMOR_MANA_COST { return false }
	// Native order 54 (004e1910) halves current HP, floors at one, then
	// writes 500 to the target's +0x46 invulnerability timer.
	hit_points[target_index] = max(1, hit_points[target_index]/2)
	unholy_armor_durations[target_index] = UNHOLY_ARMOR_DURATION_TICKS
	mana[caster_index] -= UNHOLY_ARMOR_MANA_COST
	return true
}

cast_native_polymorph :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, hit_points, mana, speed_modifiers, bloodlust_durations, unholy_armor_durations, flame_shield_durations, invisibility_durations: []int, orders: []Move_Order, attacks: []Attack_Order, build_orders: []Build_Order, harvest_orders: []Harvest_Order, projectiles: []Projectile, caster_index, target_index: int) -> bool {
	if caster_index < 0 || caster_index >= len(world.units) || target_index < 0 || target_index >= len(world.units) || caster_index >= len(alive) || target_index >= len(alive) || !alive[caster_index] || !alive[target_index] || target_index >= len(motions) || target_index >= len(hit_points) || caster_index >= len(mana) || target_index >= len(mana) || target_index >= len(speed_modifiers) || target_index >= len(bloodlust_durations) || target_index >= len(unholy_armor_durations) || target_index >= len(flame_shield_durations) || target_index >= len(invisibility_durations) || target_index >= len(orders) || target_index >= len(attacks) || target_index >= len(build_orders) || target_index >= len(harvest_orders) { return false }
	caster := world.units[caster_index]
	target := world.units[target_index]
	if target.owner == caster.owner || !native_polymorph_spell_available(world,assets,caster) || int(target.kind) >= len(assets.rules) || int(POLYMORPH_UNIT_KIND) >= len(assets.rules) || target.kind == POLYMORPH_UNIT_KIND || assets.rules[target.kind].flags&0x20 != 0 || hit_points[target_index] <= 0 || mana[caster_index] < POLYMORPH_MANA_COST { return false }
	// Order 46 (004e2370) removes the selected enemy and creates kind 57,
	// owner 15, at the same tile. Reset the replacement's transient state.
	_ = native_ai_unit_kind_count_apply_unit(world,target,-1)
	_ = native_ai_condition_counter_apply_unit(world,assets,target,-1)
	replacement := Placed_Unit{x=target.x,y=target.y,kind=POLYMORPH_UNIT_KIND,owner=15}
	world.units[target_index] = replacement
	_ = native_ai_unit_kind_count_apply_unit(world,replacement,1)
	_ = native_ai_condition_counter_apply_unit(world,assets,replacement,1)
	hit_points[target_index] = max(1,assets.rules[POLYMORPH_UNIT_KIND].max_hp)
	mana[target_index] = max(0,assets.rules[POLYMORPH_UNIT_KIND].initial_mana)
	speed_modifiers[target_index] = 0
	bloodlust_durations[target_index] = 0
	unholy_armor_durations[target_index] = 0
	flame_shield_durations[target_index] = 0
	invisibility_durations[target_index] = 0
	motions[target_index] = initialize_unit_motion(assets,replacement)
	delete(orders[target_index].path)
	orders[target_index] = {}
	attacks[target_index] = {}
	build_orders[target_index] = {}
	harvest_orders[target_index] = {}
	for &candidate,attacker in attacks {
		if attacker == target_index || candidate.active && candidate.target == target_index {
			candidate = {}
			if attacker < len(orders) { delete(orders[attacker].path);orders[attacker] = {} }
		}
	}
	for &pending in projectiles {
		if pending.target == target_index && pending.weapon_type != 1 && pending.weapon_type != 2 { pending.active = false }
	}
	mana[caster_index] -= POLYMORPH_MANA_COST
	return true
}

native_spell_motion_modifier :: proc(modifier: int) -> i8 {
	if modifier < 0 { return -1 }
	if modifier > 0 { return 1 }
	return 0
}

cast_native_speed_spell :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, mana, modifiers: []int, caster_index, target_index: int, spell: Spell_Target_Mode) -> bool {
	if spell != .SLOW && spell != .HASTE || caster_index < 0 || caster_index >= len(world.units) || target_index < 0 || target_index >= len(world.units) || caster_index >= len(alive) || target_index >= len(alive) || !alive[caster_index] || !alive[target_index] || caster_index >= len(mana) || target_index >= len(modifiers) { return false }
	caster := world.units[caster_index]
	target := world.units[target_index]
	if !native_spell_available(world, assets, caster, spell) || int(target.kind) >= len(assets.rules) || assets.rules[target.kind].flags&0x20 != 0 { return false }
	cost := NATIVE_SLOW_MANA_COST
	if spell == .HASTE { cost = NATIVE_HASTE_MANA_COST }
	if mana[caster_index] < cost { return false }
	// 004e2190 and 004e2690 update the signed entity field at +0x4a,
	// and 004ef480 brings it one step toward zero on each native update.
	if spell == .HASTE {
		if modifiers[target_index] < 1 { modifiers[target_index] += NATIVE_SPEED_MODIFIER_DURATION }
		else { modifiers[target_index] = NATIVE_SPEED_MODIFIER_DURATION }
	} else if modifiers[target_index] >= 0 {
		modifiers[target_index] -= NATIVE_SPEED_MODIFIER_DURATION
	} else {
		modifiers[target_index] = -NATIVE_SPEED_MODIFIER_DURATION
	}
	mana[caster_index] -= cost
	return true
}

cast_native_holy_vision :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, mana: []int, fog: ^Fog_Of_War, caster_index, tile_x, tile_y: int) -> bool {
	if caster_index < 0 || caster_index >= len(world.units) || caster_index >= len(alive) || !alive[caster_index] || caster_index >= len(mana) || tile_x < 0 || tile_y < 0 || tile_x >= world.width || tile_y >= world.height { return false }
	caster := world.units[caster_index]
	if !native_spell_available(world, assets, caster, .HOLY_VISION) || mana[caster_index] < HOLY_VISION_MANA_COST { return false }
	radius := 1
	if int(caster.kind) < len(assets.rules) { radius = max(1, assets.rules[caster.kind].sight_range) }
	if !fog_of_war_reveal_area(fog, tile_x, tile_y, radius, HOLY_VISION_DURATION_TICKS) { return false }
	mana[caster_index] -= HOLY_VISION_MANA_COST
	return true
}

find_native_spell_spawn_tile :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, kind: u8, target_x, target_y: int) -> (int, int, bool) {
	// FUN_004edfa0 delegates to the native placement search with a 12-tile
	// search radius and the spawned unit's movement mask.
	for radius in 0..=12 {
		for dy in -radius..=radius {
			for dx in -radius..=radius {
				if max(abs(dx),abs(dy)) != radius { continue }
				x,y := target_x+dx,target_y+dy
				if training_spawn_tile_clear(world,assets,motions,alive,kind,x,y) { return x,y,true }
			}
		}
	}
	return 0,0,false
}

spawn_eye_of_kilrogg :: proc(world: ^Pud, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, hit_points: ^[]int, move_orders: ^[]Move_Order, attacks: ^[]Attack_Order, construction: ^[]Construction_State, build_orders: ^[]Build_Order, harvest_orders: ^[]Harvest_Order, gold_mine_stock: ^[]int, training_orders: ^[]Training_Order, render_order: ^[]int, render_order_count: ^int, owner: u8, x,y: int) -> bool {
	if EYE_OF_KILROGG_UNIT_KIND >= len(assets.rules) || !training_spawn_tile_clear(world,assets,motions^,alive^,u8(EYE_OF_KILROGG_UNIT_KIND),x,y) { return false }
	created_unit := Placed_Unit{x=u16(x),y=u16(y),kind=u8(EYE_OF_KILROGG_UNIT_KIND),owner=owner}
	world.units = append_value(Placed_Unit,world.units,created_unit)
	_ = native_ai_unit_kind_count_apply_unit(world,created_unit,1)
	_ = native_ai_condition_counter_apply_unit(world,assets,created_unit,1)
	motions^ = append_value(Native_Motion,motions^,initialize_unit_motion(assets,created_unit))
	alive^ = append_value(bool,alive^,true)
	hit_points^ = append_value(int,hit_points^,max(1,assets.rules[EYE_OF_KILROGG_UNIT_KIND].max_hp))
	move_orders^ = append_value(Move_Order,move_orders^,Move_Order{})
	attacks^ = append_value(Attack_Order,attacks^,Attack_Order{})
	construction^ = append_value(Construction_State,construction^,Construction_State{})
	build_orders^ = append_value(Build_Order,build_orders^,Build_Order{})
	harvest_orders^ = append_value(Harvest_Order,harvest_orders^,Harvest_Order{})
	gold_mine_stock^ = append_value(int,gold_mine_stock^,0)
	training_orders^ = append_value(Training_Order,training_orders^,Training_Order{})
	render_order^ = append_value(int,render_order^,0)
	insert_training_draw_order(render_order^,render_order_count,motions^,len(world.units)-1)
	return true
}

// Native order 48 spends mana before trying to place unit kind 45. If the
// clicked tile and the 12-tile placement search are blocked, the cast still
// consumes mana, matching the order handler's call sequence.
cast_native_eye_of_kilrogg :: proc(world: ^Pud, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, hit_points: ^[]int, mana: []int, move_orders: ^[]Move_Order, attacks: ^[]Attack_Order, construction: ^[]Construction_State, build_orders: ^[]Build_Order, harvest_orders: ^[]Harvest_Order, gold_mine_stock: ^[]int, training_orders: ^[]Training_Order, render_order: ^[]int, render_order_count: ^int, caster_index,tile_x,tile_y: int) -> (bool,bool) {
	if caster_index < 0 || caster_index >= len(world.units) || caster_index >= len(alive^) || !alive^[caster_index] || caster_index >= len(mana) || tile_x < 0 || tile_y < 0 || tile_x >= world.width || tile_y >= world.height { return false,false }
	caster := world.units[caster_index]
	if !native_spell_available(world,assets,caster,.EYE_OF_KILROGG) || mana[caster_index] < EYE_OF_KILROGG_MANA_COST { return false,false }
	mana[caster_index] -= EYE_OF_KILROGG_MANA_COST
	x,y,found := find_native_spell_spawn_tile(world,assets,motions^,alive^,u8(EYE_OF_KILROGG_UNIT_KIND),tile_x,tile_y)
	if !found { return true,false }
	return true,spawn_eye_of_kilrogg(world,assets,motions,alive,hit_points,move_orders,attacks,construction,build_orders,harvest_orders,gold_mine_stock,training_orders,render_order,render_order_count,caster.owner,x,y)
}

Death_Coil_Target :: struct { unit, x, y, hp: int }

// Order 51 scans a 5x5 tile square, sorts organic non-owner units by current
// HP, and assigns a shared 50-point payload from the lowest HP upward. The
// caster heals by the assigned payload total; the cast costs 100 mana.
cast_native_death_coil :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, hit_points,mana: []int, projectiles: []Projectile, death_effects,impact_effects: []Death_Effect, caster_index,tile_x,tile_y: int, rng_state: ^u32) -> (bool,int,int) {
	if caster_index < 0 || caster_index >= len(world.units) || caster_index >= len(alive) || !alive[caster_index] || caster_index >= len(hit_points) || caster_index >= len(mana) || caster_index >= len(motions) || tile_x < 0 || tile_y < 0 || tile_x >= world.width || tile_y >= world.height { return false,0,0 }
	caster := world.units[caster_index]
	if !native_death_coil_spell_available(world,assets,caster) || mana[caster_index] < DEATH_COIL_MANA_COST { return false,0,0 }
	mana[caster_index] -= DEATH_COIL_MANA_COST
	targets := make([]Death_Coil_Target,len(world.units))
	defer delete(targets)
	target_count := 0
	for unit,index in world.units {
		if target_count >= len(targets) || index == caster_index || index >= len(alive) || !alive[index] || index >= len(hit_points) || index >= len(motions) || hit_points[index] <= 0 || int(unit.kind) >= len(assets.rules) || unit.owner == caster.owner { continue }
		if assets.rules[unit.kind].flags&0x08000000 == 0 { continue }
		ux,uy := motion_tile_anchor(motions[index],unit,assets)
		w,h := unit_footprint(assets,unit.kind)
		if ux > tile_x+2 || ux+w-1 < tile_x-2 || uy > tile_y+2 || uy+h-1 < tile_y-2 { continue }
		targets[target_count] = Death_Coil_Target{unit=index,x=ux,y=uy,hp=hit_points[index]}
		target_count += 1
	}
	// The native order uses an ascending-HP bubble sort before allocating its
	// damage pool, so low-health targets receive lethal portions first.
	for i in 1..<target_count {
		for j:=i; j>0 && targets[j].hp < targets[j-1].hp; j-=1 { targets[j],targets[j-1]=targets[j-1],targets[j] }
	}
	attacker_motion := motions[caster_index]
	remaining_damage := DEATH_COIL_TOTAL_DAMAGE
	launched := 0
	for i in 0..<target_count {
		if remaining_damage <= 0 { break }
		target := targets[i]
		payload := min(target.hp,remaining_damage)
		remaining_damage -= payload
		slot := native_pool_first_free_slot(projectiles,death_effects,impact_effects)
		if slot < 0 { continue }
		target_motion := motions[target.unit]
		aim_x := int(target_motion.x)+int(native_random(rng_state)&7)-3
		aim_y := int(target_motion.y)+int(native_random(rng_state)&7)-3
		line := projectile_line_init(int(attacker_motion.x),int(attacker_motion.y),aim_x,aim_y)
		travel := max(line.major,0)
		travel = max(travel,projectile_minimum_travel_pixels(DEATH_COIL_PROJECTILE_CLASS,projectile_goal_sqm_flags(world,target.x,target.y),true))
		projectiles[slot] = Projectile{x=attacker_motion.x,y=attacker_motion.y,line=line,remaining_distance=travel,animation_interval=(travel+4)/5,handler_state=2,native_flags=0x20,target=target.unit,attacker=caster_index,weapon_type=DEATH_COIL_PROJECTILE_CLASS,aim_x=i16(aim_x),aim_y=i16(aim_y),damage=u8(payload),active=true}
		launched += 1
	}
	damage_assigned := DEATH_COIL_TOTAL_DAMAGE-remaining_damage
	max_hp := 1
	if int(caster.kind) < len(assets.rules) { max_hp = max(1,assets.rules[caster.kind].max_hp) }
	old_hp := hit_points[caster_index]
	hit_points[caster_index] = min(max_hp,old_hp+damage_assigned)
	return true,launched,hit_points[caster_index]-old_hp
}

// Order 52 creates a roaming class-12 area projectile centered on the clicked
// tile. Its 4-point splash pulses on alternate updates for 800 native ticks.
cast_native_whirlwind :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, mana: []int, projectiles: []Projectile, death_effects,impact_effects: []Death_Effect, caster_index,tile_x,tile_y: int, rng_state: ^u32) -> (bool,bool) {
	if caster_index < 0 || caster_index >= len(world.units) || caster_index >= len(alive) || !alive[caster_index] || caster_index >= len(mana) || tile_x < 0 || tile_y < 0 || tile_x >= world.width || tile_y >= world.height { return false,false }
	caster := world.units[caster_index]
	if !native_whirlwind_spell_available(world,assets,caster) || mana[caster_index] < WHIRLWIND_MANA_COST { return false,false }
	mana[caster_index] -= WHIRLWIND_MANA_COST
	slot := native_pool_first_free_slot(projectiles,death_effects,impact_effects)
	if slot < 0 { return true,false }
	center_x,center_y := tile_x*32+16,tile_y*32+16
	x := center_x+int(native_random(rng_state)&0x7f)-0x40
	y := center_y+int(native_random(rng_state)&0x7f)-0x40
	travel := max(abs(center_x-x),abs(center_y-y))
	projectiles[slot] = Projectile{x=i16(x),y=i16(y),line=projectile_line_init(x,y,center_x,center_y),remaining_distance=travel,animation_interval=(travel+4)/5,tail_ticks=WHIRLWIND_DURATION_TICKS,update_class=12,handler_state=2,native_flags=0x20,target=caster_index,attacker=caster_index,weapon_type=WHIRLWIND_PROJECTILE_CLASS,aim_x=i16(center_x),aim_y=i16(center_y),damage=WHIRLWIND_DAMAGE_PAYLOAD,active=true}
	return true,true
}

// Order 56 drops five stationary rot fields at independently randomized
// offsets within two tiles of the clicked tile. Each field splashes for ten
// native updates; the existing class-11 projectile update supplies the timer.
cast_native_death_and_decay :: proc(world: ^Pud, assets: ^Unit_Assets, alive: []bool, mana: []int, projectiles: []Projectile, death_effects,impact_effects: []Death_Effect, caster_index,tile_x,tile_y: int, rng_state: ^u32) -> (bool,int) {
	if caster_index < 0 || caster_index >= len(world.units) || caster_index >= len(alive) || !alive[caster_index] || caster_index >= len(mana) || tile_x < 0 || tile_y < 0 || tile_x >= world.width || tile_y >= world.height { return false,0 }
	caster := world.units[caster_index]
	if !native_death_and_decay_spell_available(world,assets,caster) || mana[caster_index] < DEATH_AND_DECAY_MANA_COST { return false,0 }
	mana[caster_index] -= DEATH_AND_DECAY_MANA_COST
	center_x,center_y := tile_x*32+16,tile_y*32+16
	launched := 0
	for _ in 0..<DEATH_AND_DECAY_FIELDS_PER_CAST {
		slot := native_pool_first_free_slot(projectiles,death_effects,impact_effects)
		if slot < 0 { break }
		x := center_x+int(native_random(rng_state)%5)*32-64
		y := center_y+int(native_random(rng_state)%5)*32-64
		projectiles[slot] = Projectile{x=i16(x),y=i16(y),tail_ticks=DEATH_AND_DECAY_DURATION_TICKS,handler_state=2,native_flags=0x20,update_class=11,target=caster_index,attacker=caster_index,weapon_type=DEATH_AND_DECAY_PROJECTILE_CLASS,aim_x=i16(center_x),aim_y=i16(center_y),damage=DEATH_AND_DECAY_DAMAGE_PAYLOAD,active=true}
		launched += 1
	}
	return true,launched
}

Rune_Trap :: struct { x,y,timer: int, active: bool }

// Order 55 lays a cross of five 2,048-tick traps. Each failed tile refunds a
// fifth of the 200-mana cost; a live unit stepping onto a trap takes 50.
cast_native_runes :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, mana: []int, traps: []Rune_Trap, script: []u8, projectiles: []Projectile, death_effects,impact_effects: []Death_Effect, caster_index,tile_x,tile_y: int) -> (bool,int) {
	if caster_index < 0 || caster_index >= len(world.units) || caster_index >= len(alive) || !alive[caster_index] || caster_index >= len(mana) || tile_x < 0 || tile_y < 0 || tile_x >= world.width || tile_y >= world.height { return false,0 }
	caster := world.units[caster_index]
	if !native_runes_spell_available(world,assets,caster) || mana[caster_index] < RUNES_MANA_COST { return false,0 }
	mana[caster_index] -= RUNES_MANA_COST
	xs := [5]int{tile_x,tile_x,tile_x+1,tile_x,tile_x-1}
	ys := [5]int{tile_y,tile_y-1,tile_y,tile_y+1,tile_y}
	placed := 0
	for candidate in 0..<RUNES_PER_CAST {
		x,y := xs[candidate],ys[candidate]
		if x < 0 || y < 0 || x >= world.width || y >= world.height || unit_at_tile(world,assets,motions,alive,x,y) >= 0 { continue }
		trap_slot := -1
		for trap,index in traps {
			if trap.active && trap.x == x && trap.y == y { trap_slot = -1; break }
			if !trap.active && trap_slot < 0 { trap_slot = index }
		}
		if trap_slot < 0 { continue }
		traps[trap_slot] = Rune_Trap{x=x,y=y,timer=RUNE_TRAP_DURATION_TICKS,active=true}
		placed += 1
		spawn_native_effect(script,death_effects,impact_effects,projectiles,Native_Motion{x=i16(x*32+16),y=i16(y*32+16)},u8(RUNE_TRAP_VISUAL_KIND))
	}
	mana[caster_index] += (RUNES_MANA_COST/5)*(RUNES_PER_CAST-placed)
	return true,placed
}

advance_native_rune_traps :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, hit_points,unholy_armor_ticks: []int, traps: []Rune_Trap, script: []u8, projectiles: []Projectile, death_effects,impact_effects: []Death_Effect) -> []int {
	dead := make([]int,0)
	for &trap in traps {
		if !trap.active || trap.timer <= 0 { trap.active=false; continue }
		trap.timer -= 1
		anchor := Native_Motion{x=i16(trap.x*32+16),y=i16(trap.y*32+16)}
		if trap.timer == 1 { spawn_native_effect(script,death_effects,impact_effects,projectiles,anchor,u8(RUNE_TRAP_VISUAL_KIND)) }
		target := unit_at_tile(world,assets,motions,alive,trap.x,trap.y)
		if target < 0 { if trap.timer == 0 { trap.active=false }; continue }
		trap.active=false
		spawn_native_effect(script,impact_effects,death_effects,projectiles,anchor,u8(RUNE_TRAP_EXPLOSION_KIND))
		if target >= len(hit_points) || hit_points[target] <= 0 || native_spell_invulnerability_gate(unholy_armor_ticks,target) != 0 { continue }
		if hit_points[target] < 0x33 {
			hit_points[target] = 0
			dead = append_value(int,dead,target)
		} else { hit_points[target] -= RUNE_TRAP_DAMAGE }
	}
	return dead
}

spawn_raised_skeleton :: proc(world: ^Pud, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, hit_points: ^[]int, move_orders: ^[]Move_Order, attacks: ^[]Attack_Order, construction: ^[]Construction_State, build_orders: ^[]Build_Order, harvest_orders: ^[]Harvest_Order, gold_mine_stock: ^[]int, training_orders: ^[]Training_Order, render_order: ^[]int, render_order_count: ^int, raised_corpse_used: ^[]bool, owner: u8, x, y: int) -> bool {
	if RAISE_DEAD_UNIT_KIND >= len(assets.rules) || !training_spawn_tile_clear(world, assets, motions^, alive^, RAISE_DEAD_UNIT_KIND, x, y) { return false }
	created_unit := Placed_Unit{x=u16(x),y=u16(y),kind=RAISE_DEAD_UNIT_KIND,owner=owner}
	world.units = append_value(Placed_Unit, world.units, created_unit)
	_ = native_ai_unit_kind_count_apply_unit(world, created_unit, 1)
	_ = native_ai_condition_counter_apply_unit(world, assets, created_unit, 1)
	motions^ = append_value(Native_Motion, motions^, initialize_unit_motion(assets, created_unit))
	alive^ = append_value(bool, alive^, true)
	hit_points^ = append_value(int, hit_points^, max(1, assets.rules[RAISE_DEAD_UNIT_KIND].max_hp))
	move_orders^ = append_value(Move_Order, move_orders^, Move_Order{})
	attacks^ = append_value(Attack_Order, attacks^, Attack_Order{})
	construction^ = append_value(Construction_State, construction^, Construction_State{})
	build_orders^ = append_value(Build_Order, build_orders^, Build_Order{})
	harvest_orders^ = append_value(Harvest_Order, harvest_orders^, Harvest_Order{})
	gold_mine_stock^ = append_value(int, gold_mine_stock^, 0)
	training_orders^ = append_value(Training_Order, training_orders^, Training_Order{})
	raised_corpse_used^ = append_value(bool, raised_corpse_used^, false)
	render_order^ = append_value(int, render_order^, 0)
	new_unit := len(world.units)-1
	insert_training_draw_order(render_order^, render_order_count, motions^, new_unit)
	return true
}

// Native order 50 scans original corpse entities within six tiles of its map target.
// Each eligible corpse consumes 50 mana; successful creation marks
// the corpse as spent and places kind 55 at its former footprint.
cast_native_raise_dead :: proc(world: ^Pud, assets: ^Unit_Assets, motions: ^[]Native_Motion, alive: ^[]bool, hit_points: ^[]int, mana: []int, move_orders: ^[]Move_Order, attacks: ^[]Attack_Order, construction: ^[]Construction_State, build_orders: ^[]Build_Order, harvest_orders: ^[]Harvest_Order, gold_mine_stock: ^[]int, training_orders: ^[]Training_Order, render_order: ^[]int, render_order_count: ^int, raised_corpse_used: ^[]bool, caster_index, tile_x, tile_y: int) -> (int, bool) {
	if caster_index < 0 || caster_index >= len(world.units) || caster_index >= len(alive^) || !alive^[caster_index] || caster_index >= len(mana) || tile_x < 0 || tile_y < 0 || tile_x >= world.width || tile_y >= world.height { return 0, false }
	caster := world.units[caster_index]
	if !native_spell_available(world, assets, caster, .RAISE_DEAD) { return 0, false }
	if RAISE_DEAD_UNIT_KIND >= len(assets.rules) { return 0, false }
	corpse_count := len(world.units)
	raised_count := 0
	processed := false
	for corpse_index in 0..<corpse_count {
		if corpse_index >= len(alive^) || alive^[corpse_index] || corpse_index < len(hit_points^) && hit_points^[corpse_index]>0 || corpse_index >= len(raised_corpse_used^) || raised_corpse_used^[corpse_index] { continue }
		corpse := world.units[corpse_index]
		if int(corpse.kind) >= len(assets.rules) || assets.rules[corpse.kind].flags&0x20 != 0 || assets.rules[corpse.kind].max_hp <= 0 { continue }
		corpse_x,corpse_y := motion_tile_anchor(motions^[corpse_index], corpse, assets)
		dx,dy := tile_x-corpse_x,tile_y-corpse_y
		if dx*dx+dy*dy > NATIVE_RAISE_DEAD_RANGE_SQUARED { continue }
		if mana[caster_index] < NATIVE_RAISE_DEAD_MANA_COST { break }
		mana[caster_index] -= NATIVE_RAISE_DEAD_MANA_COST
		processed = true
		if spawn_raised_skeleton(world, assets, motions, alive, hit_points, move_orders, attacks, construction, build_orders, harvest_orders, gold_mine_stock, training_orders, render_order, render_order_count, raised_corpse_used, caster.owner, corpse_x, corpse_y) {
			raised_corpse_used^[corpse_index] = true
			raised_count += 1
		}
	}
	return raised_count, processed
}

Exorcism_Tile :: struct { x, y: int }

native_exorcism_first_unit_at_tile :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, hit_points: []int, alive: []bool, tile_x, tile_y: int) -> int {
	for unit,index in world.units {
		if index >= len(alive) || !alive[index] || index >= len(hit_points) || hit_points[index] <= 0 || index >= len(motions) { continue }
		w,h := unit_footprint(assets,unit.kind)
		ux,uy := motion_tile_anchor(motions[index],unit,assets)
		if tile_x >= ux && tile_y >= uy && tile_x < ux+w && tile_y < uy+h { return index }
	}
	return -1
}

// Order 41 sweeps the 7x7 tile square around its target on each update. In
// offline play, 004e2a70 filters by the native undead type flag (0x8000), then
// spends four caster mana for each point of direct damage dealt.
cast_native_exorcism :: proc(world: ^Pud, assets: ^Unit_Assets, motions: []Native_Motion, alive: []bool, hit_points, mana, unholy_armor_durations: []int, caster_index, tile_x, tile_y: int) -> (int, []int, bool) {
	if caster_index < 0 || caster_index >= len(world.units) || caster_index >= len(alive) || !alive[caster_index] || caster_index >= len(mana) || tile_x < 0 || tile_y < 0 || tile_x >= world.width || tile_y >= world.height { return 0, nil, false }
	caster := world.units[caster_index]
	if !native_spell_available(world,assets,caster,.EXORCISM) || mana[caster_index] < EXORCISM_MANA_PER_HP { return 0, nil, false }
	tiles: [50]Exorcism_Tile
	tile_count := 0
	tiles[tile_count] = Exorcism_Tile{x=tile_x,y=tile_y}; tile_count += 1
	tiles[tile_count] = Exorcism_Tile{x=tile_x,y=tile_y}; tile_count += 1 // Native loop visits the center twice.
	for radius in 1..=EXORCISM_AREA_RADIUS {
		for dx in -radius..=radius {
			tiles[tile_count] = Exorcism_Tile{x=tile_x+dx,y=tile_y+radius}; tile_count += 1
			tiles[tile_count] = Exorcism_Tile{x=tile_x+dx,y=tile_y-radius}; tile_count += 1
		}
		for dy in -radius+1..<radius {
			tiles[tile_count] = Exorcism_Tile{x=tile_x+radius,y=tile_y+dy}; tile_count += 1
			tiles[tile_count] = Exorcism_Tile{x=tile_x-radius,y=tile_y+dy}; tile_count += 1
		}
	}
	damaged := make([]bool,len(world.units)); defer delete(damaged)
	affected_targets := make([]int,0)
	total_damage := 0
	for tile in tiles[:tile_count] {
		if mana[caster_index] < EXORCISM_MANA_PER_HP { break }
		if tile.x < 0 || tile.y < 0 || tile.x >= world.width || tile.y >= world.height { continue }
		target_index := native_exorcism_first_unit_at_tile(world,assets,motions,hit_points,alive,tile.x,tile.y)
		if target_index < 0 || target_index >= len(assets.rules) || native_spell_invulnerability_gate(unholy_armor_durations,target_index) != 0 || assets.rules[world.units[target_index].kind].flags&0x8000 == 0 { continue }
		damage := min(mana[caster_index]/EXORCISM_MANA_PER_HP,hit_points[target_index])
		if damage <= 0 { continue }
		hit_points[target_index] -= damage
		mana[caster_index] -= damage*EXORCISM_MANA_PER_HP
		total_damage += damage
		if !damaged[target_index] { damaged[target_index] = true; affected_targets = append_value(int,affected_targets,target_index) }
	}
	return total_damage,affected_targets,total_damage>0
}

verify_native_spells :: proc() -> bool {
	if HOLY_VISION_MANA_COST != 25 || HEAL_MANA_PER_HP != 5 || EXORCISM_MANA_PER_HP != 4 ||
	   NATIVE_SLOW_MANA_COST != 50 || NATIVE_HASTE_MANA_COST != 50 || NATIVE_RAISE_DEAD_MANA_COST != 50 ||
	   BLOODLUST_MANA_COST != 60 || EYE_OF_KILROGG_MANA_COST != 70 || DEATH_COIL_MANA_COST != 100 ||
	   WHIRLWIND_MANA_COST != 100 || RUNES_MANA_COST != 200 || DEATH_AND_DECAY_MANA_COST != 30 ||
	   UNHOLY_ARMOR_MANA_COST != 200 || POLYMORPH_MANA_COST != 200 || FLAME_SHIELD_MANA_COST != 80 ||
	   INVISIBILITY_MANA_COST != 200 || BLIZZARD_MANA_COST != 25 {
		fmt.eprintln("Published Remastered spell mana-cost matrix mismatch.")
		return false
	}
	rules := make([]Unit_Rule, 82)
	defer delete(rules)
	rules[12] = Unit_Rule{max_hp=90, flags=0x080a0001, initial_mana=0}
	rules[44] = Unit_Rule{max_hp=180, flags=0x080a0001, initial_mana=1}
	rules[52] = Unit_Rule{max_hp=90, flags=0x080a0001, initial_mana=0}
	rules[10] = Unit_Rule{max_hp=90, flags=0x080a0001|0x20000, initial_mana=100, basic_damage=10, piercing_damage=10}
	rules[11] = Unit_Rule{max_hp=90, flags=0x080a0001|0x20000, initial_mana=100}
	rules[21] = Unit_Rule{max_hp=150, flags=0x080a0001|0x20000, initial_mana=100}
	rules[24] = Unit_Rule{max_hp=150, flags=0x080a0001|0x20000, initial_mana=100}
	rules[0] = Unit_Rule{max_hp=90, flags=0x080a0001}
	rules[55] = Unit_Rule{footprint_w=1,footprint_h=1,max_hp=60,flags=0x080a0001}
	rules[57] = Unit_Rule{footprint_w=1,footprint_h=1,max_hp=5,flags=0x08000011}
	rules[EYE_OF_KILROGG_UNIT_KIND] = Unit_Rule{footprint_w=1,footprint_h=1,max_hp=100,flags=130,movement_class=1,sight_range=1}
	rules[63] = Unit_Rule{footprint_w=1,footprint_h=1,max_hp=500,flags=0x20}
	rules[62] = Unit_Rule{max_hp=500, flags=0x20}
	rules[80] = Unit_Rule{max_hp=500, flags=0x20}
	rules[81] = Unit_Rule{max_hp=500, flags=0x20}
	assets := Unit_Assets{rules=rules}
	assets.upgrades = make([]Upgrade_Rule, 52)
	defer delete(assets.upgrades)
	assets.upgrades[PALADIN_TRAINING_UPGRADE_ID] = Upgrade_Rule{duration=2, gold_cost=10, effect_group=20, completion_mask=0x100000}
	assets.upgrades[HEAL_UPGRADE_ID] = Upgrade_Rule{duration=3, gold_cost=20, effect_group=1, completion_mask=2}
	assets.upgrades[SLOW_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=6, completion_mask=0x40}
	assets.upgrades[HASTE_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=16, completion_mask=0x10000}
	assets.upgrades[RAISE_DEAD_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=12, completion_mask=0x1000}
	assets.upgrades[DEATH_COIL_UPGRADE_ID] = Upgrade_Rule{duration=100, gold_cost=0, effect_group=14, completion_mask=0x4000}
	assets.upgrades[WHIRLWIND_UPGRADE_ID] = Upgrade_Rule{duration=150, gold_cost=1500, effect_group=15, completion_mask=0x8000}
	assets.upgrades[RUNES_UPGRADE_ID] = Upgrade_Rule{duration=150, gold_cost=1000, effect_group=18, completion_mask=0x40000}
	assets.upgrades[EXORCISM_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=2, completion_mask=4}
	assets.upgrades[OGRE_MAGE_TRAINING_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=3, completion_mask=0x80000}
	assets.upgrades[EYE_OF_KILROGG_UPGRADE_ID] = Upgrade_Rule{duration=0, gold_cost=0, effect_group=5, completion_mask=0x20}
	assets.upgrades[BLOODLUST_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=4, completion_mask=0x200000}
	assets.upgrades[UNHOLY_ARMOR_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=17, completion_mask=0x20000}
	assets.upgrades[DEATH_AND_DECAY_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=19, completion_mask=0x80000}
	assets.upgrades[POLYMORPH_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=8, completion_mask=0x100}
	assets.upgrades[FLAME_SHIELD_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=4, completion_mask=0x10}
	assets.upgrades[INVISIBILITY_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=7, completion_mask=0x80}
	assets.upgrades[BLIZZARD_UPGRADE_ID] = Upgrade_Rule{duration=1, gold_cost=50, effect_group=9, completion_mask=0x200}
	world := Pud{}
	initialize_native_player_defaults(&world)
	world.width = 12
	world.height = 8
	world.player_side[0] = 0
	world.player_resources[0] = Player_Resources{gold=5000,lumber=100,oil=100}
	world.units = make([]Placed_Unit, 7)
	defer delete(world.units)
	world.units[0] = Placed_Unit{kind=12,owner=0}
	world.units[1] = Placed_Unit{kind=62,owner=0}
	world.units[2] = Placed_Unit{kind=0,owner=0}
	world.units[3] = Placed_Unit{kind=80,owner=0}
	world.units[4] = Placed_Unit{kind=10,owner=0}
	world.units[5] = Placed_Unit{kind=81,owner=0}
	world.units[6] = Placed_Unit{kind=11,owner=0}
	alive := []bool{true,true,true,true,true,true,true}
	world.player_upgrade_availability[0] |= (u32(1)<<4)|(u32(1)<<6)|(u32(1)<<7)|(u32(1)<<9)|(u32(1)<<12)|(u32(1)<<16)|(u32(1)<<17)|(u32(1)<<18)|(u32(1)<<19)
	world.player_tech_availability[0] |= (u32(0x10)<<FLAME_SHIELD_SPELL_ID)|(u32(0x10)<<INVISIBILITY_SPELL_ID)|(u32(0x10)<<BLIZZARD_SPELL_ID)|(u32(0x10)<<SLOW_SPELL_ID)|(u32(0x10)<<HASTE_SPELL_ID)|(u32(0x10)<<RAISE_DEAD_SPELL_ID)|(u32(0x10)<<EXORCISM_SPELL_ID)|(u32(0x10)<<UNHOLY_ARMOR_SPELL_ID)|(u32(0x10)<<DEATH_COIL_SPELL_ID)|(u32(0x10)<<WHIRLWIND_SPELL_ID)|(u32(0x10)<<DEATH_AND_DECAY_SPELL_ID)
	if native_spell_available(&world, &assets, world.units[0], .HOLY_VISION) { fmt.eprintln("Holy Vision unlocked before Paladin Training."); return false }
	starting_mana := []int{0}
	starting_regen := []int{0}
	initialize_spell_mana(&assets, world.units[:1], starting_mana, starting_regen)
	if starting_mana[0] != 0 || starting_regen[0] != NATIVE_MANA_REGEN_FIRST_TICK { fmt.eprintln("Native starting caster mana initialization failed."); return false }
	override_data := make([]u8,5694)
	defer delete(override_data)
	override_data[1896+12] = 7
	override_rules := make([]Unit_Rule,110)
	defer delete(override_rules)
	override_assets := Unit_Assets{rules=override_rules}
	if !apply_map_unit_overrides(&override_assets,override_data) || override_assets.rules[12].initial_mana != 7 { fmt.eprintln("PUD unit-data mana override failed."); return false }
	constructions := make([]Construction_State, 7)
	defer delete(constructions)
	orders := make([]Research_Order, 7)
	defer delete(orders)
	training := make([]Training_Order, 7)
	defer delete(training)
	choices, count := native_research_choices_for_building(&world, &assets, alive, constructions, 1)
	if count != 1 || choices[0] != PALADIN_TRAINING_UPGRADE_ID || !start_research_order(&world, &assets, orders, training, alive, constructions, 1, PALADIN_TRAINING_UPGRADE_ID) { fmt.eprintln("Native Paladin Training research path failed."); return false }
	if world.player_upgrade_in_progress[0]&0x100000 == 0 { fmt.eprintln("Category-1 spell upgrade pending mask failed."); return false }
	orders[1].progress = orders[1].duration
	hp := []int{90,500,50,500,90,500,90}
	mana := []int{0,0,0,0,0,0,0}
	motions := make([]Native_Motion, 7)
	defer delete(motions)
	advance_research_orders(&world, &assets, alive, hp, motions, orders)
	if world.player_upgrade_flags[0]&0x100000 == 0 || world.player_upgrade_in_progress[0]&0x100000 != 0 { fmt.eprintln("Paladin Training completion did not set its native upgrade flag."); return false }
	if !native_spell_available(&world, &assets, world.units[0], .HOLY_VISION) { fmt.eprintln("Paladin Training did not unlock Holy Vision."); return false }
	if native_spell_available(&world, &assets, world.units[0], .EXORCISM) { fmt.eprintln("Exorcism unlocked before Learn Exorcism research."); return false }
	vision_fog := fog_of_war_create(world.width, world.height)
	defer fog_of_war_destroy(&vision_fog)
	vision_motions := make([]Native_Motion, len(world.units))
	defer delete(vision_motions)
	vision_mana := []int{HOLY_VISION_MANA_COST}
	if !cast_native_holy_vision(&world, &assets, alive, vision_mana, &vision_fog, 0, 8, 2) || vision_mana[0] != 0 { fmt.eprintln("Holy Vision cast/mana behavior mismatch."); return false }
	fog_of_war_update(&vision_fog, &world, &assets, vision_motions, alive, 0)
	if !fog_tile_visible(&vision_fog, 8, 2) || fog_tile_explored(&vision_fog, 8, 2) { fmt.eprintln("Holy Vision did not temporarily reveal unexplored terrain."); return false }
	for _ in 0..<HOLY_VISION_DURATION_TICKS { fog_of_war_advance_temporary_vision(&vision_fog) }
	fog_of_war_update(&vision_fog, &world, &assets, vision_motions, alive, 0)
	if fog_tile_visible(&vision_fog, 8, 2) { fmt.eprintln("Holy Vision outlasted its 1.5-second reveal."); return false }
	choices, count = native_research_choices_for_building(&world, &assets, alive, constructions, 1)
	if count != 2 || choices[0] != HEAL_UPGRADE_ID || choices[1] != EXORCISM_UPGRADE_ID || !start_research_order(&world, &assets, orders, training, alive, constructions, 1, HEAL_UPGRADE_ID) { fmt.eprintln("Learn Heal research path failed."); return false }
	orders[1].progress = orders[1].duration
	advance_research_orders(&world, &assets, alive, hp, motions, orders)
	if !native_heal_spell_available(&world, &assets, world.units[0]) { fmt.eprintln("Learn Heal did not unlock the Heal order."); return false }
	mana[0] = 25
	hp[2] = 50
	healed, cast_ok := cast_native_heal(&world, &assets, alive, hp, mana, 0, 2)
	if !cast_ok || healed != 5 || hp[2] != 55 || mana[0] != 0 { fmt.eprintln("Native Heal mana/HP application mismatch."); return false }
	mana[0] = 255
	hp[2] = 55
	healed, cast_ok = cast_native_heal(&world, &assets, alive, hp, mana, 0, 2)
	if !cast_ok || healed != 35 || hp[2] != 90 || mana[0] != 80 { fmt.eprintln("Native Heal missing-HP cap mismatch."); return false }
	world.units[2].kind = 62
	_, cast_ok = cast_native_heal(&world, &assets, alive, hp, mana, 0, 2)
	if cast_ok { fmt.eprintln("Native Heal accepted a non-organic target."); return false }
	world.units[2] = Placed_Unit{kind=0,owner=1}
	_, cast_ok = cast_native_heal(&world, &assets, alive, hp, mana, 0, 2)
	if cast_ok { fmt.eprintln("Native Heal accepted a hostile target."); return false }
	choices, count = native_research_choices_for_building(&world, &assets, alive, constructions, 1)
	if count != 1 || choices[0] != EXORCISM_UPGRADE_ID || !start_research_order(&world, &assets, orders, training, alive, constructions, 1, EXORCISM_UPGRADE_ID) { fmt.eprintln("Learn Exorcism Church research path failed."); return false }
	orders[1].progress = orders[1].duration
	advance_research_orders(&world, &assets, alive, hp, motions, orders)
	if !native_spell_available(&world, &assets, world.units[0], .EXORCISM) { fmt.eprintln("Learn Exorcism did not unlock the Paladin spell order."); return false }
	regen_mana := []int{0}
	regen_timer := []int{1}
	advance_spell_mana(&assets, world.units[:1], []bool{true}, regen_mana, regen_timer)
	if regen_mana[0] != 1 || regen_timer[0] != NATIVE_MANA_REGEN_INTERVAL { fmt.eprintln("Native caster mana regeneration mismatch."); return false }
	choices, count = native_research_choices_for_building(&world, &assets, alive, constructions, 3)
	if count != 5 || choices[0] != FLAME_SHIELD_UPGRADE_ID || choices[1] != SLOW_UPGRADE_ID || choices[2] != INVISIBILITY_UPGRADE_ID || choices[3] != POLYMORPH_UPGRADE_ID || choices[4] != BLIZZARD_UPGRADE_ID || !start_research_order(&world, &assets, orders, training, alive, constructions, 3, FLAME_SHIELD_UPGRADE_ID) { fmt.eprintln("Mage Tower spell research choices failed."); return false }
	orders[3].progress = orders[3].duration
	advance_research_orders(&world, &assets, alive, hp, motions, orders)
	if !native_spell_available(&world,&assets,world.units[4],.FLAME_SHIELD) { fmt.eprintln("Learn Flame Shield did not unlock the Mage spell order."); return false }
	if native_spell_available(&world,&assets,world.units[4],.INVISIBILITY) { fmt.eprintln("Invisibility unlocked before Learn Invisibility research."); return false }
	choices, count = native_research_choices_for_building(&world, &assets, alive, constructions, 3)
	if count != 4 || choices[0] != SLOW_UPGRADE_ID || choices[1] != INVISIBILITY_UPGRADE_ID || choices[2] != POLYMORPH_UPGRADE_ID || choices[3] != BLIZZARD_UPGRADE_ID || !start_research_order(&world, &assets, orders, training, alive, constructions, 3, INVISIBILITY_UPGRADE_ID) { fmt.eprintln("Learn Invisibility Mage Tower research path failed."); return false }
	orders[3].progress = orders[3].duration
	advance_research_orders(&world, &assets, alive, hp, motions, orders)
	if !native_spell_available(&world,&assets,world.units[4],.INVISIBILITY) { fmt.eprintln("Learn Invisibility did not unlock the Mage spell order."); return false }
	choices, count = native_research_choices_for_building(&world, &assets, alive, constructions, 3)
	if count != 3 || choices[0] != SLOW_UPGRADE_ID || choices[1] != POLYMORPH_UPGRADE_ID || choices[2] != BLIZZARD_UPGRADE_ID || !start_research_order(&world, &assets, orders, training, alive, constructions, 3, SLOW_UPGRADE_ID) { fmt.eprintln("Learn Slow Mage Tower research path failed."); return false }
	orders[3].progress = orders[3].duration
	advance_research_orders(&world, &assets, alive, hp, motions, orders)
	if !native_spell_available(&world, &assets, world.units[4], .SLOW) { fmt.eprintln("Learn Slow did not unlock the Mage spell order."); return false }
	if native_spell_available(&world,&assets,world.units[4],.POLYMORPH) { fmt.eprintln("Polymorph unlocked before Learn Polymorph research."); return false }
	world.player_upgrade_availability[0] |= u32(1)<<8
	world.player_tech_availability[0] |= u32(0x10)<<POLYMORPH_SPELL_ID
	choices, count = native_research_choices_for_building(&world, &assets, alive, constructions, 3)
	if count != 2 || choices[0] != POLYMORPH_UPGRADE_ID || choices[1] != BLIZZARD_UPGRADE_ID || !start_research_order(&world,&assets,orders,training,alive,constructions,3,POLYMORPH_UPGRADE_ID) { fmt.eprintln("Learn Polymorph Mage Tower research path failed."); return false }
	orders[3].progress = orders[3].duration
	advance_research_orders(&world,&assets,alive,hp,motions,orders)
	if !native_spell_available(&world,&assets,world.units[4],.POLYMORPH) { fmt.eprintln("Learn Polymorph did not unlock the Mage spell order."); return false }
	if native_spell_available(&world,&assets,world.units[4],.BLIZZARD) { fmt.eprintln("Blizzard unlocked before Learn Blizzard research."); return false }
	choices, count = native_research_choices_for_building(&world, &assets, alive, constructions, 3)
	if count != 1 || choices[0] != BLIZZARD_UPGRADE_ID || !start_research_order(&world,&assets,orders,training,alive,constructions,3,BLIZZARD_UPGRADE_ID) { fmt.eprintln("Learn Blizzard Mage Tower research path failed."); return false }
	orders[3].progress = orders[3].duration
	advance_research_orders(&world,&assets,alive,hp,motions,orders)
	if !native_spell_available(&world,&assets,world.units[4],.BLIZZARD) { fmt.eprintln("Learn Blizzard did not unlock native order 47."); return false }
	blizzard_projectiles := make([]Projectile,PROJECTILE_POOL_CAPACITY); defer delete(blizzard_projectiles)
	blizzard_death_effects := make([]Death_Effect,PROJECTILE_POOL_CAPACITY); defer delete(blizzard_death_effects)
	blizzard_impact_effects := make([]Death_Effect,PROJECTILE_POOL_CAPACITY); defer delete(blizzard_impact_effects)
	blizzard_rng := u32(7)
	blizzard_mana := []int{0,0,0,0,BLIZZARD_MANA_COST-1,0,0}
	if cast_native_blizzard(&world,&assets,alive,blizzard_mana,blizzard_projectiles,blizzard_death_effects,blizzard_impact_effects,4,5,3,&blizzard_rng) || blizzard_mana[4] != BLIZZARD_MANA_COST-1 { fmt.eprintln("Blizzard cast succeeded without enough mana."); return false }
	blizzard_mana[4] = BLIZZARD_MANA_COST
	if !cast_native_blizzard(&world,&assets,alive,blizzard_mana,blizzard_projectiles,blizzard_death_effects,blizzard_impact_effects,4,5,3,&blizzard_rng) || blizzard_mana[4] != 0 { fmt.eprintln("Blizzard did not spend mana and launch its native area projectiles."); return false }
	for shot_index in 0..<BLIZZARD_PROJECTILES_PER_CAST {
		shot := blizzard_projectiles[shot_index]
		if !shot.active || shot.weapon_type != BLIZZARD_PROJECTILE_CLASS || shot.attacker != 4 || shot.target != 4 || shot.tail_ticks != BLIZZARD_TAIL_IMPACTS || int(shot.damage) != BLIZZARD_DAMAGE_PAYLOAD || int(shot.aim_x) < 5*32-0x30 || int(shot.aim_x) > 9*32-0x30 || int(shot.aim_y) < 3*32-0x30 || int(shot.aim_y) > 7*32-0x30 { fmt.eprintln("Blizzard projectile scatter, payload, or tail-impact state mismatch."); return false }
	}
	expected_blizzard_rng := u32(7)
	for _ in 0..<BLIZZARD_PROJECTILES_PER_CAST*4 { _ = native_random(&expected_blizzard_rng) }
	if blizzard_rng != expected_blizzard_rng { fmt.eprintln("Blizzard did not consume the native scatter and launch-jitter RNG draws."); return false }
	blizzard_mana[4] = BLIZZARD_MANA_COST
	bad_blizzard_rng := blizzard_rng
	if cast_native_blizzard(&world,&assets,alive,blizzard_mana,blizzard_projectiles,blizzard_death_effects,blizzard_impact_effects,4,world.width,3,&bad_blizzard_rng) || blizzard_mana[4] != BLIZZARD_MANA_COST || bad_blizzard_rng != blizzard_rng { fmt.eprintln("Blizzard accepted an off-map area or consumed mana/RNG on rejection."); return false }
	polymorph_world := Pud{width=8,height=6,units=make([]Placed_Unit,3)}
	defer delete(polymorph_world.units)
	initialize_native_player_defaults(&polymorph_world)
	polymorph_world.units[0] = Placed_Unit{x=1,y=1,kind=10,owner=0}
	polymorph_world.units[1] = Placed_Unit{x=3,y=3,kind=0,owner=1}
	polymorph_world.units[2] = Placed_Unit{x=5,y=3,kind=62,owner=1}
	polymorph_world.player_tech_availability[0] |= u32(0x10)<<POLYMORPH_SPELL_ID
	polymorph_world.player_upgrade_flags[0] |= assets.upgrades[POLYMORPH_UPGRADE_ID].completion_mask
	polymorph_alive := []bool{true,true,true}
	polymorph_hp := []int{90,61,500}
	polymorph_mana := []int{POLYMORPH_MANA_COST-1,0,0}
	polymorph_speed := []int{0,100,-100}
	polymorph_bloodlust := []int{0,BLOODLUST_DURATION_TICKS,0}
	polymorph_unholy := []int{0,UNHOLY_ARMOR_DURATION_TICKS,0}
	polymorph_motions := make([]Native_Motion,3); defer delete(polymorph_motions)
	polymorph_motions[1] = Native_Motion{x=3*32+16,y=3*32+16}
	polymorph_orders := make([]Move_Order,3); defer delete(polymorph_orders)
	polymorph_attacks := make([]Attack_Order,3); defer delete(polymorph_attacks)
	polymorph_attacks[0] = Attack_Order{target=1,active=true}
	polymorph_attacks[2] = Attack_Order{target=1,active=true}
	polymorph_builds := make([]Build_Order,3); defer delete(polymorph_builds)
	polymorph_harvests := make([]Harvest_Order,3); defer delete(polymorph_harvests)
	polymorph_projectiles := []Projectile{{target=1,weapon_type=7,active=true}}
	polymorph_flame := []int{0,FLAME_SHIELD_DURATION_TICKS,0}
	polymorph_invisible := []int{0,INVISIBILITY_DURATION_TICKS,0}
	if cast_native_polymorph(&polymorph_world,&assets,polymorph_motions,polymorph_alive,polymorph_hp,polymorph_mana,polymorph_speed,polymorph_bloodlust,polymorph_unholy,polymorph_flame,polymorph_invisible,polymorph_orders,polymorph_attacks,polymorph_builds,polymorph_harvests,polymorph_projectiles,0,1) || polymorph_mana[0] != POLYMORPH_MANA_COST-1 || polymorph_world.units[1].kind != 0 { fmt.eprintln("Polymorph succeeded without enough mana."); return false }
	polymorph_mana[0] = POLYMORPH_MANA_COST
	if cast_native_polymorph(&polymorph_world,&assets,polymorph_motions,polymorph_alive,polymorph_hp,polymorph_mana,polymorph_speed,polymorph_bloodlust,polymorph_unholy,polymorph_flame,polymorph_invisible,polymorph_orders,polymorph_attacks,polymorph_builds,polymorph_harvests,polymorph_projectiles,0,2) || polymorph_mana[0] != POLYMORPH_MANA_COST { fmt.eprintln("Polymorph accepted a building or charged mana on a rejected cast."); return false }
	if !cast_native_polymorph(&polymorph_world,&assets,polymorph_motions,polymorph_alive,polymorph_hp,polymorph_mana,polymorph_speed,polymorph_bloodlust,polymorph_unholy,polymorph_flame,polymorph_invisible,polymorph_orders,polymorph_attacks,polymorph_builds,polymorph_harvests,polymorph_projectiles,0,1) || polymorph_world.units[1].kind != POLYMORPH_UNIT_KIND || polymorph_world.units[1].owner != 15 || polymorph_hp[1] != assets.rules[POLYMORPH_UNIT_KIND].max_hp || polymorph_mana[0] != 0 || polymorph_speed[1] != 0 || polymorph_bloodlust[1] != 0 || polymorph_unholy[1] != 0 || polymorph_flame[1] != 0 || polymorph_invisible[1] != 0 || polymorph_attacks[0].active || polymorph_attacks[2].active || polymorph_projectiles[0].active { fmt.eprintln("Polymorph did not create a neutral critter and clear target state."); return false }

	flame_world := Pud{width=8,height=8,units=make([]Placed_Unit,5)}
	defer delete(flame_world.units)
	initialize_native_player_defaults(&flame_world)
	flame_world.units[0] = Placed_Unit{x=1,y=1,kind=10,owner=0}
	flame_world.units[1] = Placed_Unit{x=3,y=3,kind=0,owner=1}
	flame_world.units[2] = Placed_Unit{x=4,y=3,kind=0,owner=0}
	flame_world.units[3] = Placed_Unit{x=4,y=4,kind=0,owner=1}
	flame_world.units[4] = Placed_Unit{x=6,y=6,kind=62,owner=1}
	flame_world.player_tech_availability[0] |= (u32(0x10)<<FLAME_SHIELD_SPELL_ID)|(u32(0x10)<<INVISIBILITY_SPELL_ID)
	flame_world.player_upgrade_flags[0] |= assets.upgrades[FLAME_SHIELD_UPGRADE_ID].completion_mask
	flame_assets := assets
	flame_rules := make([]Unit_Rule,len(assets.rules)); defer delete(flame_rules)
	copy(flame_rules,assets.rules)
	flame_assets.rules=flame_rules
	if len(flame_assets.rules)==0 { fmt.eprintln("No unit rules are available for the Flame Shield splash check."); return false }
	flame_assets.rules[0].armor=4
	flame_script := make([]u8,256); defer delete(flame_script)
	flame_script[226]=64
	flame_script[228]=64
	flame_script[66]=240
	flame_assets.script=flame_script
	flame_alive := []bool{true,true,true,true,true}
	flame_hp := []int{90,30,30,30,500}
	flame_mana := []int{FLAME_SHIELD_MANA_COST-1,0,0,0,0}
	flame_durations := make([]int,5); defer delete(flame_durations)
	flame_unholy := make([]int,5); defer delete(flame_unholy)
	flame_motions := make([]Native_Motion,5); defer delete(flame_motions)
	flame_pending := make([dynamic]Flame_Shield_Pending,0); defer delete(flame_pending)
	flame_projectiles := make([]Projectile,12); defer delete(flame_projectiles)
	flame_death_effects := make([]Death_Effect,12); defer delete(flame_death_effects)
	flame_impact_effects := make([]Death_Effect,12); defer delete(flame_impact_effects)
	flame_attacks := make([]Attack_Order,5); defer delete(flame_attacks)
	flame_orders := make([]Move_Order,5); defer delete(flame_orders)
	for unit,index in flame_world.units { flame_motions[index] = Native_Motion{x=i16(int(unit.x)*32+16),y=i16(int(unit.y)*32+16)} }
	armored_flame_victim := 0
	if native_spell_available(&flame_world,&assets,flame_world.units[0],.FLAME_SHIELD) == false { fmt.eprintln("Learn Flame Shield flag did not unlock the Mage spell."); return false }
	if cast_native_flame_shield(&flame_world,&flame_assets,flame_motions,flame_alive,flame_mana,flame_durations,&flame_pending,flame_projectiles,flame_death_effects,flame_impact_effects,0,1) || flame_durations[1] != 0 || flame_mana[0] != FLAME_SHIELD_MANA_COST-1 || len(flame_pending)!=0 { fmt.eprintln("Flame Shield succeeded without enough mana."); return false }
	flame_mana[0] = FLAME_SHIELD_MANA_COST
	if !cast_native_flame_shield(&flame_world,&flame_assets,flame_motions,flame_alive,flame_mana,flame_durations,&flame_pending,flame_projectiles,flame_death_effects,flame_impact_effects,0,1) || flame_durations[1] != FLAME_SHIELD_DURATION_TICKS || flame_mana[0] != 0 || len(flame_pending)!=1 || !flame_impact_effects[0].active || flame_impact_effects[0].kind!=u8(FLAME_SHIELD_EFFECT_KIND) { fmt.eprintln("Flame Shield did not set its native duration, queue its effect, show its startup visual, or spend mana."); return false }
	if cast_native_flame_shield(&flame_world,&flame_assets,flame_motions,flame_alive,flame_mana,flame_durations,&flame_pending,flame_projectiles,flame_death_effects,flame_impact_effects,0,1) { fmt.eprintln("Flame Shield recast on a unit with an active shield."); return false }
	advance_native_flame_shield_effects(&flame_assets,&flame_world,flame_motions,flame_alive,&flame_pending,flame_projectiles,flame_death_effects,flame_impact_effects)
	tick_native_effect(flame_assets.script,&flame_impact_effects[0])
	if len(flame_pending)!=1 || len(flame_projectiles)!=12 || flame_projectiles[0].active || !flame_impact_effects[0].active { fmt.eprintln("Flame Shield rings spawned before the native effect reached its target."); return false }
	advance_native_flame_shield_effects(&flame_assets,&flame_world,flame_motions,flame_alive,&flame_pending,flame_projectiles,flame_death_effects,flame_impact_effects)
	tick_native_effect(flame_assets.script,&flame_impact_effects[0])
	if len(flame_pending)!=0 || flame_impact_effects[0].active { fmt.eprintln("Flame Shield startup effect did not hand off to the orbiting rings."); return false }
	first_pulses := [5]int{}
	for ring_index in 0..<FLAME_SHIELD_RING_COUNT {
		shot := flame_projectiles[ring_index+1]
		if !shot.active || shot.weapon_type!=FLAME_SHIELD_RING_CLASS || shot.update_class!=9 || shot.target!=1 || shot.attacker!=1 || shot.damage!=4 || shot.curve_frame!=FLAME_SHIELD_RING_PHASES[ring_index] || shot.remaining_distance!=512+3*FLAME_SHIELD_RING_FRAMES[ring_index] || int(shot.visual.frame)!=FLAME_SHIELD_RING_FRAMES[ring_index] { fmt.eprintln("Flame Shield ring state mismatch:",ring_index,shot.active,shot.weapon_type,shot.update_class,shot.target,shot.attacker,shot.damage,shot.curve_frame,shot.remaining_distance,shot.visual.frame,FLAME_SHIELD_RING_PHASES[ring_index],512+3*FLAME_SHIELD_RING_FRAMES[ring_index],len(assets.script)); return false }
		for update in 1..=32 {
			_,pulse:=projectile_update_class9_step(&shot,int(flame_motions[1].x),int(flame_motions[1].y),0)
			if pulse { first_pulses[ring_index]=update; break }
		}
	}
	if first_pulses[0]!=15 || first_pulses[1]!=11 || first_pulses[2]!=5 || first_pulses[3]!=8 || first_pulses[4]!=14 { fmt.eprintln("Flame Shield ring pulse phase mismatch:",first_pulses); return false }
	for ltfire_index in 0..<2 {
		kind:=FLAME_SHIELD_RING_CLASS
		if ltfire_index==1 {kind=19}
		for frame in 0..<6 {
			for direction in 0..<8 {
				if projectile_visual_frame_index(kind,u8(frame),u8(direction))!=frame { fmt.eprintln("Non-directional ltfire animation frame changed with facing:",kind,frame,direction,projectile_visual_frame_index(kind,u8(frame),u8(direction))); return false }
			}
		}
	}
	if projectile_visual_frame_index(3,0,4)!=4 { fmt.eprintln("Directional fireball frame selection lost its facing offset."); return false }
	flame_splash := flame_projectiles[1]
	flame_splash.x=flame_motions[2].x;flame_splash.y=flame_motions[2].y
	flame_rng:=u32(0x12345678)
	flame_selected:=-1
	apply_projectile_splash(&flame_world,&flame_assets,flame_motions,flame_alive,flame_hp,flame_unholy,flame_death_effects,flame_impact_effects,flame_attacks,flame_orders,flame_projectiles,&flame_selected,flame_splash,&flame_rng)
	if flame_hp[2]<26 || flame_hp[2]>28 || flame_hp[3]!=29 || flame_hp[1]!=30 { fmt.eprintln("Flame Shield native payload, outer-band, armor-bypass, or owner-exclusion check mismatch:",flame_hp[1],flame_hp[2],flame_hp[3],flame_assets.rules[armored_flame_victim].armor); return false }
	flame_hp[2]=30;flame_hp[3]=30;flame_unholy[3]=20;flame_rng=u32(0x87654321)
	apply_projectile_splash(&flame_world,&flame_assets,flame_motions,flame_alive,flame_hp,flame_unholy,flame_death_effects,flame_impact_effects,flame_attacks,flame_orders,flame_projectiles,&flame_selected,flame_splash,&flame_rng)
	if flame_hp[2]<26 || flame_hp[2]>28 || flame_hp[3]!=30 || flame_hp[1]!=30 { fmt.eprintln("Flame Shield native splash, invulnerability, or owner-exclusion check mismatch:",flame_hp[1],flame_hp[2],flame_hp[3]); return false }
	for _ in 0..<FLAME_SHIELD_DURATION_TICKS { advance_spell_flame_shield(flame_durations,flame_alive) }
	if flame_durations[1] != 0 { fmt.eprintln("Flame Shield did not expire after 500 native updates."); return false }

	if native_spell_available(&flame_world,&assets,flame_world.units[0],.INVISIBILITY) { fmt.eprintln("Invisibility unlocked without Learn Invisibility."); return false }
	flame_world.player_upgrade_flags[0] |= assets.upgrades[INVISIBILITY_UPGRADE_ID].completion_mask
	invisibility_mana := []int{INVISIBILITY_MANA_COST,0,0,0,0}
	invisibility_ticks := make([]int,5); defer delete(invisibility_ticks)
	if !native_spell_available(&flame_world,&assets,flame_world.units[0],.INVISIBILITY) { fmt.eprintln("Learn Invisibility did not unlock the Mage order."); return false }
	if !cast_native_invisibility(&flame_world,&assets,flame_alive,invisibility_mana,invisibility_ticks,0,1) || invisibility_ticks[1] != INVISIBILITY_DURATION_TICKS || invisibility_mana[0] != 0 { fmt.eprintln("Invisibility did not set its native duration or spend mana."); return false }
	invisibility_fog := fog_of_war_create(flame_world.width,flame_world.height); defer fog_of_war_destroy(&invisibility_fog)
	for &tile in invisibility_fog.visible { tile = true }
	if fog_entity_visible_with_invisibility(&invisibility_fog,flame_world.units[1],flame_motions[1],&assets,invisibility_ticks,1,0) || !fog_entity_visible_with_invisibility(&invisibility_fog,flame_world.units[0],flame_motions[0],&assets,invisibility_ticks,0,0) { fmt.eprintln("Invisibility visibility gate hid the owner or showed an enemy."); return false }
	for _ in 0..<INVISIBILITY_DURATION_TICKS-1 { advance_spell_invisibility(invisibility_ticks,flame_alive) }
	if invisibility_ticks[1] != 1 || !native_spell_invisible_to_player(invisibility_ticks,1,flame_world.units[1],0) { fmt.eprintln("Invisibility expired before 2,000 updates."); return false }
	advance_spell_invisibility(invisibility_ticks,flame_alive)
	if invisibility_ticks[1] != 0 || native_spell_invisible_to_player(invisibility_ticks,1,flame_world.units[1],0) { fmt.eprintln("Invisibility did not expire after 2,000 updates."); return false }
	invisibility_mana[0] = INVISIBILITY_MANA_COST
	if !cast_native_invisibility(&flame_world,&assets,flame_alive,invisibility_mana,invisibility_ticks,0,1) { fmt.eprintln("Invisibility could not be applied again after expiration."); return false }
	native_spell_break_invisibility(invisibility_ticks,1)
	if invisibility_ticks[1] != 0 { fmt.eprintln("An attack/spell action did not break Invisibility."); return false }
	invisibility_mana[0] = INVISIBILITY_MANA_COST
	if !cast_native_invisibility(&flame_world,&assets,flame_alive,invisibility_mana,invisibility_ticks,0,0) || invisibility_ticks[0] != INVISIBILITY_DURATION_TICKS || !native_spell_invisible_to_player(invisibility_ticks,0,flame_world.units[0],1) { fmt.eprintln("Invisibility self-cast did not leave the caster hidden from enemies."); return false }
	invisibility_mana[0] = INVISIBILITY_MANA_COST
	if cast_native_invisibility(&flame_world,&assets,flame_alive,invisibility_mana,invisibility_ticks,0,4) || invisibility_mana[0] != INVISIBILITY_MANA_COST { fmt.eprintln("Invisibility accepted a building or spent mana on rejection."); return false }
	// Native non-campaign defaults include Death Coil's completion bit; clear
	// it here so the Temple research path starts in its locked state.
	world.player_upgrade_flags[0] &= ~assets.upgrades[DEATH_COIL_UPGRADE_ID].completion_mask
	if native_spell_available(&world, &assets, world.units[6], .RAISE_DEAD) { fmt.eprintln("Raise Dead unlocked before research."); return false }
	if native_spell_available(&world,&assets,world.units[6],.DEATH_COIL) { fmt.eprintln("Death Coil unlocked before Learn Death Coil research.");return false }
	if native_spell_available(&world,&assets,world.units[6],.WHIRLWIND) { fmt.eprintln("Whirlwind unlocked before Learn Whirlwind research.");return false }
	if native_spell_available(&world,&assets,world.units[6],.DEATH_AND_DECAY) { fmt.eprintln("Death and Decay unlocked before its Temple research.");return false }
	choices, count = native_research_choices_for_building(&world, &assets, alive, constructions, 5)
	haste_started := start_research_order(&world, &assets, orders, training, alive, constructions, 5, HASTE_UPGRADE_ID)
	if count != 6 || choices[0] != RAISE_DEAD_UPGRADE_ID || choices[1] != DEATH_COIL_UPGRADE_ID || choices[2] != WHIRLWIND_UPGRADE_ID || choices[3] != HASTE_UPGRADE_ID || choices[4] != UNHOLY_ARMOR_UPGRADE_ID || choices[5] != DEATH_AND_DECAY_UPGRADE_ID || !haste_started { fmt.eprintln("Learn Haste Temple research path failed."); return false }
	orders[5].progress = orders[5].duration
	advance_research_orders(&world, &assets, alive, hp, motions, orders)
	if !native_spell_available(&world, &assets, world.units[6], .HASTE) { fmt.eprintln("Learn Haste did not unlock the Death Knight spell order."); return false }
	choices, count = native_research_choices_for_building(&world, &assets, alive, constructions, 5)
	if count != 5 || choices[0] != RAISE_DEAD_UPGRADE_ID || choices[1] != DEATH_COIL_UPGRADE_ID || choices[2] != WHIRLWIND_UPGRADE_ID || choices[3] != UNHOLY_ARMOR_UPGRADE_ID || choices[4] != DEATH_AND_DECAY_UPGRADE_ID || !start_research_order(&world, &assets, orders, training, alive, constructions, 5, RAISE_DEAD_UPGRADE_ID) { fmt.eprintln("Learn Raise Dead Temple research path failed."); return false }
	orders[5].progress = orders[5].duration
	advance_research_orders(&world, &assets, alive, hp, motions, orders)
	if !native_spell_available(&world, &assets, world.units[6], .RAISE_DEAD) { fmt.eprintln("Learn Raise Dead did not unlock the Death Knight spell order."); return false }
	choices, count = native_research_choices_for_building(&world, &assets, alive, constructions, 5)
	if count != 4 || choices[0] != DEATH_COIL_UPGRADE_ID || choices[1] != WHIRLWIND_UPGRADE_ID || choices[2] != UNHOLY_ARMOR_UPGRADE_ID || choices[3] != DEATH_AND_DECAY_UPGRADE_ID || !start_research_order(&world, &assets, orders, training, alive, constructions, 5, UNHOLY_ARMOR_UPGRADE_ID) { fmt.eprintln("Learn Unholy Armor Temple research path failed."); return false }
	orders[5].progress = orders[5].duration
	advance_research_orders(&world, &assets, alive, hp, motions, orders)
	if !native_spell_available(&world, &assets, world.units[6], .UNHOLY_ARMOR) { fmt.eprintln("Learn Unholy Armor did not unlock the Death Knight spell order."); return false }
	choices,count=native_research_choices_for_building(&world,&assets,alive,constructions,5)
	if count!=3 || choices[0]!=DEATH_COIL_UPGRADE_ID || choices[1]!=WHIRLWIND_UPGRADE_ID || choices[2]!=DEATH_AND_DECAY_UPGRADE_ID || !start_research_order(&world,&assets,orders,training,alive,constructions,5,DEATH_COIL_UPGRADE_ID) { fmt.eprintln("Learn Death Coil Temple research path failed.");return false }
	orders[5].progress=orders[5].duration
	advance_research_orders(&world,&assets,alive,hp,motions,orders)
	if !native_spell_available(&world,&assets,world.units[6],.DEATH_COIL) { fmt.eprintln("Learn Death Coil did not unlock native order 51.");return false }
	choices,count=native_research_choices_for_building(&world,&assets,alive,constructions,5)
	if count!=2 || choices[0]!=WHIRLWIND_UPGRADE_ID || choices[1]!=DEATH_AND_DECAY_UPGRADE_ID || native_spell_available(&world,&assets,world.units[6],.WHIRLWIND) || !start_research_order(&world,&assets,orders,training,alive,constructions,5,WHIRLWIND_UPGRADE_ID) { fmt.eprintln("Learn Whirlwind Temple research path failed.");return false }
	orders[5].progress=orders[5].duration
	advance_research_orders(&world,&assets,alive,hp,motions,orders)
	if !native_spell_available(&world,&assets,world.units[6],.WHIRLWIND) { fmt.eprintln("Learn Whirlwind did not unlock native order 52.");return false }
	choices,count=native_research_choices_for_building(&world,&assets,alive,constructions,5)
	if count!=1 || choices[0]!=DEATH_AND_DECAY_UPGRADE_ID || !start_research_order(&world,&assets,orders,training,alive,constructions,5,DEATH_AND_DECAY_UPGRADE_ID) { fmt.eprintln("Learn Death and Decay Temple research path failed.");return false }
	orders[5].progress=orders[5].duration
	advance_research_orders(&world,&assets,alive,hp,motions,orders)
	if !native_spell_available(&world,&assets,world.units[6],.DEATH_AND_DECAY) { fmt.eprintln("Learn Death and Decay did not unlock native order 56.");return false }
	choices,count=native_research_choices_for_building(&world,&assets,alive,constructions,5)
	if count!=0 { fmt.eprintln("Learn Death and Decay remained in Temple choices after completion.");return false }
	unholy_world := Pud{width=8,height=6,units=make([]Placed_Unit,4)}
	defer delete(unholy_world.units)
	initialize_native_player_defaults(&unholy_world)
	unholy_world.units[0] = Placed_Unit{kind=11,owner=0}
	unholy_world.units[1] = Placed_Unit{kind=0,owner=0}
	unholy_world.units[2] = Placed_Unit{kind=0,owner=1}
	unholy_world.units[3] = Placed_Unit{kind=62,owner=1}
	unholy_world.player_tech_availability[0] |= u32(0x10)<<UNHOLY_ARMOR_SPELL_ID
	unholy_alive := []bool{true,true,true,true}
	unholy_hp := []int{1,90,61,500}
	unholy_mana := []int{UNHOLY_ARMOR_MANA_COST-1,0,0,0}
	unholy_durations := make([]int,4); defer delete(unholy_durations)
	if native_spell_available(&unholy_world,&assets,unholy_world.units[0],.UNHOLY_ARMOR) || cast_native_unholy_armor(&unholy_world,&assets,unholy_alive,unholy_hp,unholy_mana,unholy_durations,0,2) { fmt.eprintln("Unholy Armor unlocked before Temple research."); return false }
	if unholy_mana[0] != UNHOLY_ARMOR_MANA_COST-1 || unholy_hp[2] != 61 { fmt.eprintln("Rejected Unholy Armor cast changed mana or health."); return false }
	unholy_world.player_upgrade_flags[0] |= assets.upgrades[UNHOLY_ARMOR_UPGRADE_ID].completion_mask
	if !native_spell_available(&unholy_world,&assets,unholy_world.units[0],.UNHOLY_ARMOR) { fmt.eprintln("Unholy Armor did not unlock after Learn Unholy Armor."); return false }
	unholy_mana[0] = UNHOLY_ARMOR_MANA_COST
	if !cast_native_unholy_armor(&unholy_world,&assets,unholy_alive,unholy_hp,unholy_mana,unholy_durations,0,2) || unholy_hp[2] != 30 || unholy_durations[2] != UNHOLY_ARMOR_DURATION_TICKS || unholy_mana[0] != 0 || native_spell_invulnerability_gate(unholy_durations,2) == 0 { fmt.eprintln("Unholy Armor did not halve target HP, charge mana, and set invulnerability."); return false }
	unholy_mana[0] = UNHOLY_ARMOR_MANA_COST
	if cast_native_unholy_armor(&unholy_world,&assets,unholy_alive,unholy_hp,unholy_mana,unholy_durations,0,3) || unholy_mana[0] != UNHOLY_ARMOR_MANA_COST { fmt.eprintln("Unholy Armor accepted a building or charged for a rejected cast."); return false }
	if !cast_native_unholy_armor(&unholy_world,&assets,unholy_alive,unholy_hp,unholy_mana,unholy_durations,0,0) || unholy_hp[0] != 1 || unholy_durations[0] != UNHOLY_ARMOR_DURATION_TICKS { fmt.eprintln("Unholy Armor did not preserve the one-HP floor on self-targeting."); return false }
	for _ in 0..<UNHOLY_ARMOR_DURATION_TICKS-1 { advance_spell_unholy_armor(unholy_durations,unholy_alive) }
	if unholy_durations[2] != 1 || native_spell_invulnerability_gate(unholy_durations,2) == 0 { fmt.eprintln("Unholy Armor expired before 500 native updates."); return false }
	advance_spell_unholy_armor(unholy_durations,unholy_alive)
	if unholy_durations[2] != 0 || native_spell_invulnerability_gate(unholy_durations,2) != 0 { fmt.eprintln("Unholy Armor did not expire after 500 native updates."); return false }
	spell_mana := []int{0,0,0,100,100,0,100}
	speed_modifiers := make([]int, 7)
	if !cast_native_speed_spell(&world, &assets, alive, spell_mana, speed_modifiers, 4, 2, .SLOW) || speed_modifiers[2] != -NATIVE_SPEED_MODIFIER_DURATION || spell_mana[4] != 50 { fmt.eprintln("Native Slow application or mana spending mismatch."); return false }
	if cast_native_speed_spell(&world, &assets, alive, spell_mana, speed_modifiers, 4, 3, .SLOW) || spell_mana[4] != 50 { fmt.eprintln("Native Slow accepted a building or spent mana on an invalid target."); return false }
	if !cast_native_speed_spell(&world, &assets, alive, spell_mana, speed_modifiers, 6, 2, .HASTE) || speed_modifiers[2] != 0 || spell_mana[6] != 50 { fmt.eprintln("Native Haste did not cancel an equal Slow modifier."); return false }
	if !cast_native_speed_spell(&world, &assets, alive, spell_mana, speed_modifiers, 6, 2, .HASTE) || speed_modifiers[2] != NATIVE_SPEED_MODIFIER_DURATION || spell_mana[6] != 0 { fmt.eprintln("Native Haste application or mana spending mismatch."); return false }
	if cast_native_speed_spell(&world, &assets, alive, spell_mana, speed_modifiers, 6, 2, .HASTE) || speed_modifiers[2] != NATIVE_SPEED_MODIFIER_DURATION { fmt.eprintln("Native Haste cast succeeded without mana."); return false }
	spell_mana[4] = 100
	if !cast_native_speed_spell(&world, &assets, alive, spell_mana, speed_modifiers, 4, 2, .SLOW) || speed_modifiers[2] != 0 { fmt.eprintln("Native Slow did not cancel an equal Haste modifier."); return false }
	if !cast_native_speed_spell(&world, &assets, alive, spell_mana, speed_modifiers, 4, 2, .SLOW) || speed_modifiers[2] != -NATIVE_SPEED_MODIFIER_DURATION { fmt.eprintln("Native Slow refresh mismatch."); return false }
	decay := []int{-NATIVE_SPEED_MODIFIER_DURATION,NATIVE_SPEED_MODIFIER_DURATION}
	for _ in 0..<NATIVE_SPEED_MODIFIER_DURATION-1 { advance_spell_speed_modifiers(decay, []bool{true,true}) }
	if decay[0] != -1 || decay[1] != 1 || native_spell_motion_modifier(decay[0]) != -1 || native_spell_motion_modifier(decay[1]) != 1 { fmt.eprintln("Native speed modifier duration/sign mismatch."); return false }
	advance_spell_speed_modifiers(decay, []bool{true,true})
	if decay[0] != 0 || decay[1] != 0 { fmt.eprintln("Native speed modifier did not expire after 1,000 updates."); return false }
	raise_alive := make([]bool,len(world.units)); defer delete(raise_alive)
	raise_hp := make([]int,len(world.units)); defer delete(raise_hp)
	raise_motions := make([]Native_Motion,len(world.units)); defer delete(raise_motions)
	raise_corpse_used := make([]bool,len(world.units)); defer delete(raise_corpse_used)
	raise_moves := make([]Move_Order,len(world.units)); defer delete(raise_moves)
	raise_attacks := make([]Attack_Order,len(world.units)); defer delete(raise_attacks)
	raise_construction := make([]Construction_State,len(world.units)); defer delete(raise_construction)
	raise_builds := make([]Build_Order,len(world.units)); defer delete(raise_builds)
	raise_harvests := make([]Harvest_Order,len(world.units)); defer delete(raise_harvests)
	raise_mines := make([]int,len(world.units)); defer delete(raise_mines)
	raise_training := make([]Training_Order,len(world.units)); defer delete(raise_training)
	raise_draw_order := make([]int,len(world.units)); defer delete(raise_draw_order)
	raise_draw_count := 0
	for unit,index in world.units {
		raise_alive[index] = alive[index]
		raise_hp[index] = hp[index]
		w,h := unit_footprint(&assets,unit.kind)
		raise_motions[index] = Native_Motion{x=i16(int(unit.x)*32+w*16),y=i16(int(unit.y)*32+h*16)}
	}
	world.units[2] = Placed_Unit{x=4,y=3,kind=0,owner=1}
	world.units[4] = Placed_Unit{x=3,y=4,kind=10,owner=1}
	world.units[6] = Placed_Unit{x=2,y=3,kind=11,owner=0}
	raise_alive[2] = false
	raise_alive[4] = false
	raise_alive[6] = true
	raise_motions[2] = Native_Motion{x=4*32+16,y=3*32+16}
	raise_motions[4] = Native_Motion{x=3*32+16,y=4*32+16}
	raise_motions[6] = Native_Motion{x=2*32+16,y=3*32+16}
	raise_hp[2] = 0
	raise_hp[4] = 0
	raise_draw_count = initialize_native_draw_order(raise_draw_order,raise_motions)
	spell_mana[6] = 100
	raised_count,raise_cast := cast_native_raise_dead(&world,&assets,&raise_motions,&raise_alive,&raise_hp,spell_mana,&raise_moves,&raise_attacks,&raise_construction,&raise_builds,&raise_harvests,&raise_mines,&raise_training,&raise_draw_order,&raise_draw_count,&raise_corpse_used,6,4,3)
	if !raise_cast || raised_count != 2 || len(world.units) != 9 || spell_mana[6] != 0 || !raise_corpse_used[2] || !raise_corpse_used[4] || world.units[7].kind != RAISE_DEAD_UNIT_KIND || world.units[8].kind != RAISE_DEAD_UNIT_KIND || world.units[7].owner != 0 || world.units[8].owner != 0 || raise_hp[7] != assets.rules[RAISE_DEAD_UNIT_KIND].max_hp || raise_draw_count != 9 {
		fmt.eprintln("Native Raise Dead did not consume nearby corpses and create owned Skeleton units.")
		return false
	}
	spell_mana[6] = 100
	raised_count,raise_cast = cast_native_raise_dead(&world,&assets,&raise_motions,&raise_alive,&raise_hp,spell_mana,&raise_moves,&raise_attacks,&raise_construction,&raise_builds,&raise_harvests,&raise_mines,&raise_training,&raise_draw_order,&raise_draw_count,&raise_corpse_used,6,4,3)
	if raise_cast || raised_count != 0 || spell_mana[6] != 100 { fmt.eprintln("Raise Dead reused a corpse or charged mana without a fresh target."); return false }
	exorcism_world := Pud{width=12,height=8,units=make([]Placed_Unit,5)}
	defer delete(exorcism_world.units)
	initialize_native_player_defaults(&exorcism_world)
	exorcism_world.units[0] = Placed_Unit{x=2,y=2,kind=12,owner=0}
	exorcism_world.units[1] = Placed_Unit{x=3,y=2,kind=55,owner=1}
	exorcism_world.units[2] = Placed_Unit{x=4,y=2,kind=55,owner=0}
	exorcism_world.units[3] = Placed_Unit{x=3,y=3,kind=0,owner=1}
	exorcism_world.units[4] = Placed_Unit{x=6,y=2,kind=55,owner=1}
	exorcism_world.player_upgrade_flags[0] |= assets.upgrades[EXORCISM_UPGRADE_ID].completion_mask|assets.upgrades[PALADIN_TRAINING_UPGRADE_ID].completion_mask
	exorcism_alive := make([]bool,5); defer delete(exorcism_alive)
	exorcism_hp := make([]int,5); defer delete(exorcism_hp)
	exorcism_mana := make([]int,5); defer delete(exorcism_mana)
	exorcism_unholy_armor := make([]int,5); defer delete(exorcism_unholy_armor)
	exorcism_motions := make([]Native_Motion,5); defer delete(exorcism_motions)
	for &alive in exorcism_alive { alive = true }
	exorcism_hp[0],exorcism_hp[1],exorcism_hp[2],exorcism_hp[3],exorcism_hp[4] = 90,5,10,40,40
	exorcism_mana[0] = 255
	exorcism_unholy_armor[1] = UNHOLY_ARMOR_DURATION_TICKS
	exorcism_motions[0] = Native_Motion{x=2*32+16,y=2*32+16}
	exorcism_motions[1] = Native_Motion{x=3*32+16,y=2*32+16}
	exorcism_motions[2] = Native_Motion{x=4*32+16,y=2*32+16}
	exorcism_motions[3] = Native_Motion{x=3*32+16,y=3*32+16}
	exorcism_motions[4] = Native_Motion{x=6*32+16,y=2*32+16}
	assets.rules[RAISE_DEAD_UNIT_KIND].flags |= 0x8000
	damage_dealt,affected_targets,exorcism_cast := cast_native_exorcism(&exorcism_world,&assets,exorcism_motions,exorcism_alive,exorcism_hp,exorcism_mana,exorcism_unholy_armor,0,2,2)
	if !exorcism_cast || damage_dealt != 10 || len(affected_targets) != 1 || exorcism_hp[1] != 5 || exorcism_hp[2] != 0 || exorcism_hp[3] != 40 || exorcism_hp[4] != 40 || exorcism_mana[0] != 215 {
		delete(affected_targets)
		fmt.eprintln("Native Exorcism did not spend four mana per HP against nearby undead only.")
		return false
	}
	delete(affected_targets)
	bloodlust_world := Pud{width=8,height=6,units=make([]Placed_Unit,3)}
	defer delete(bloodlust_world.units)
	initialize_native_player_defaults(&bloodlust_world)
	// The native non-campaign defaults include this completion bit; clear it
	// here to exercise the Altar's locked spell-research path.
	bloodlust_world.player_upgrade_flags[0] &= ~assets.upgrades[EYE_OF_KILROGG_UPGRADE_ID].completion_mask
	bloodlust_world.units[0] = Placed_Unit{x=1,y=1,kind=63,owner=0}
	bloodlust_world.units[1] = Placed_Unit{x=3,y=1,kind=7,owner=0}
	bloodlust_world.units[2] = Placed_Unit{x=4,y=1,kind=7,owner=1}
	bloodlust_world.player_tech_availability[0] |= (u32(0x10)<<BLOODLUST_SPELL_ID)|(u32(0x10)<<EYE_OF_KILROGG_SPELL_ID)
	bloodlust_alive := make([]bool,3); defer delete(bloodlust_alive)
	for &alive in bloodlust_alive { alive = true }
	bloodlust_mana := make([]int,3); defer delete(bloodlust_mana)
	bloodlust_mana[0] = BLOODLUST_MANA_COST
	bloodlust_durations := make([]int,3); defer delete(bloodlust_durations)
	bloodlust_storage := [3]bool{true,true,true}
	bloodlust_construction_storage := [3]Construction_State{}
	bloodlust_caster := Placed_Unit{kind=13,owner=0}
	bloodlust_choices,bloodlust_choice_count:=native_research_choices_for_building(&bloodlust_world,&assets,bloodlust_alive,bloodlust_construction_storage[:],0)
	if bloodlust_choice_count!=2 || bloodlust_choices[0]!=OGRE_MAGE_TRAINING_UPGRADE_ID || bloodlust_choices[1]!=RUNES_UPGRADE_ID { fmt.eprintln("Ogre-Mage Training and Learn Runes were not offered before Bloodlust.");return false }
	if native_spell_available(&bloodlust_world,&assets,bloodlust_caster,.BLOODLUST) { fmt.eprintln("Bloodlust unlocked before its research.");return false }
	if native_spell_available(&bloodlust_world,&assets,bloodlust_caster,.RUNES) { fmt.eprintln("Runes unlocked before Learn Runes research.");return false }
	bloodlust_world.player_upgrade_flags[0] |= assets.upgrades[BLOODLUST_UPGRADE_ID].completion_mask
	if native_spell_available(&bloodlust_world,&assets,bloodlust_caster,.BLOODLUST) { fmt.eprintln("Bloodlust unlocked before Ogre-Mage Training.");return false }
	bloodlust_world.player_upgrade_flags[0] &= ~assets.upgrades[BLOODLUST_UPGRADE_ID].completion_mask
	bloodlust_world.units[0].kind = 63
	bloodlust_choices,bloodlust_choice_count=native_research_choices_for_building(&bloodlust_world,&assets,bloodlust_alive,bloodlust_construction_storage[:],0)
	if bloodlust_choice_count!=2 || bloodlust_choices[0]!=OGRE_MAGE_TRAINING_UPGRADE_ID || bloodlust_choices[1]!=RUNES_UPGRADE_ID { fmt.eprintln("Ogre-Mage Training and Learn Runes were not offered at the Altar of Storms.");return false }
	bloodlust_world.player_upgrade_flags[0] |= assets.upgrades[OGRE_MAGE_TRAINING_UPGRADE_ID].completion_mask
	bloodlust_choices,bloodlust_choice_count=native_research_choices_for_building(&bloodlust_world,&assets,bloodlust_alive,bloodlust_construction_storage[:],0)
	if bloodlust_choice_count!=3 || bloodlust_choices[0]!=EYE_OF_KILROGG_UPGRADE_ID || bloodlust_choices[1]!=BLOODLUST_UPGRADE_ID || bloodlust_choices[2]!=RUNES_UPGRADE_ID { fmt.eprintln("The Altar of Storms did not offer Eye of Kilrogg, Bloodlust, and Runes after Ogre-Mage Training.");return false }
	if native_spell_available(&bloodlust_world,&assets,bloodlust_caster,.EYE_OF_KILROGG) { fmt.eprintln("Eye of Kilrogg unlocked before its research.");return false }
	eye_research_orders:=make([]Research_Order,3); defer delete(eye_research_orders)
	eye_research_training:=make([]Training_Order,3); defer delete(eye_research_training)
	eye_research_hp:=make([]int,3); defer delete(eye_research_hp)
	eye_research_hp[0],eye_research_hp[1],eye_research_hp[2]=500,40,40
	eye_research_motions:=make([]Native_Motion,3); defer delete(eye_research_motions)
	for unit,index in bloodlust_world.units { eye_research_motions[index]=initialize_unit_motion(&assets,unit) }
	if !start_research_order(&bloodlust_world,&assets,eye_research_orders,eye_research_training,bloodlust_alive,bloodlust_construction_storage[:],0,EYE_OF_KILROGG_UPGRADE_ID) { fmt.eprintln("The Altar of Storms could not start Eye of Kilrogg research.");return false }
	eye_research_orders[0].progress=eye_research_orders[0].duration
	advance_research_orders(&bloodlust_world,&assets,bloodlust_alive,eye_research_hp,eye_research_motions,eye_research_orders)
	if bloodlust_world.player_upgrade_flags[0]&assets.upgrades[EYE_OF_KILROGG_UPGRADE_ID].completion_mask==0 { fmt.eprintln("Eye of Kilrogg research did not complete.");return false }
	if !native_spell_available(&bloodlust_world,&assets,bloodlust_caster,.EYE_OF_KILROGG) { fmt.eprintln("Researching Eye of Kilrogg did not unlock Ogre-Mage order 48.");return false }
	bloodlust_choices,bloodlust_choice_count=native_research_choices_for_building(&bloodlust_world,&assets,bloodlust_alive,bloodlust_construction_storage[:],0)
	if bloodlust_choice_count!=2 || bloodlust_choices[0]!=BLOODLUST_UPGRADE_ID || bloodlust_choices[1]!=RUNES_UPGRADE_ID { fmt.eprintln("Eye of Kilrogg remained researchable or Runes was not offered after completion.");return false }
	bloodlust_world.units[0].kind = 13
	bloodlust_world.player_upgrade_flags[0] |= assets.upgrades[BLOODLUST_UPGRADE_ID].completion_mask
	if !native_spell_available(&bloodlust_world,&assets,bloodlust_world.units[0],.BLOODLUST) { fmt.eprintln("Learn Bloodlust did not unlock the Ogre-Mage spell.");return false }
	if cast_native_bloodlust(&bloodlust_world,&assets,bloodlust_alive,bloodlust_mana,bloodlust_durations,0,0) || bloodlust_mana[0]!=BLOODLUST_MANA_COST { fmt.eprintln("Bloodlust accepted self-targeting or spent mana on the rejected cast.");return false }
	if cast_native_bloodlust(&bloodlust_world,&assets,bloodlust_alive,bloodlust_mana,bloodlust_durations,0,2) || bloodlust_mana[0]!=BLOODLUST_MANA_COST { fmt.eprintln("Bloodlust accepted an enemy target or charged for a rejected cast.");return false }
	if !cast_native_bloodlust(&bloodlust_world,&assets,bloodlust_alive,bloodlust_mana,bloodlust_durations,0,1) || bloodlust_mana[0]!=0 || bloodlust_durations[1]!=BLOODLUST_DURATION_TICKS { fmt.eprintln("Bloodlust failed to buff a friendly target for 750 ticks at 60 mana.");return false }
	if !native_spell_damage_doubled(bloodlust_durations,1) || native_spell_damage_doubled(bloodlust_durations,0) || native_spell_damage_doubled(bloodlust_durations,2) { fmt.eprintln("Bloodlust damage-doubling ownership/target gate mismatch.");return false }
	if !native_spell_available(&bloodlust_world,&assets,Placed_Unit{kind=23,owner=0},.BLOODLUST) { fmt.eprintln("Bloodlust did not accept Dentarg as an Ogre-Mage caster.");return false }
	bloodlust_world.player_resources[0].gold=2000
	bloodlust_world.units[0].kind=63
	rune_research_orders:=make([]Research_Order,3); defer delete(rune_research_orders)
	rune_research_training:=make([]Training_Order,3); defer delete(rune_research_training)
	if !start_research_order(&bloodlust_world,&assets,rune_research_orders,rune_research_training,bloodlust_alive,bloodlust_construction_storage[:],0,RUNES_UPGRADE_ID) { fmt.eprintln("The Altar of Storms could not start Learn Runes research.");return false }
	rune_research_orders[0].progress=rune_research_orders[0].duration
	advance_research_orders(&bloodlust_world,&assets,bloodlust_alive,eye_research_hp,eye_research_motions,rune_research_orders)
	bloodlust_world.units[0].kind=13
	if !native_spell_available(&bloodlust_world,&assets,bloodlust_world.units[0],.RUNES) { fmt.eprintln("Learn Runes did not unlock Ogre-Mage order 55.");return false }
	bloodlust_choices,bloodlust_choice_count=native_research_choices_for_building(&bloodlust_world,&assets,bloodlust_alive,bloodlust_construction_storage[:],0)
	if bloodlust_choice_count!=0 { fmt.eprintln("Learn Runes remained available after completion.");return false }
	eye_mana:=make([]int,3); defer delete(eye_mana)
	eye_mana[0]=EYE_OF_KILROGG_MANA_COST-1
	eye_spawn_hp:=make([]int,3); defer delete(eye_spawn_hp)
	eye_spawn_hp[0],eye_spawn_hp[1],eye_spawn_hp[2]=500,40,40
	eye_move_orders:=make([]Move_Order,3); defer delete(eye_move_orders)
	eye_attacks:=make([]Attack_Order,3); defer delete(eye_attacks)
	eye_construction:=make([]Construction_State,3); defer delete(eye_construction)
	eye_build_orders:=make([]Build_Order,3); defer delete(eye_build_orders)
	eye_harvest_orders:=make([]Harvest_Order,3); defer delete(eye_harvest_orders)
	eye_mines:=make([]int,3); defer delete(eye_mines)
	eye_training_orders:=make([]Training_Order,3); defer delete(eye_training_orders)
	eye_draw_order:=make([]int,3); defer delete(eye_draw_order)
	eye_draw_order[0],eye_draw_order[1],eye_draw_order[2]=0,1,2
	eye_draw_count:=3
	eye_cast,eye_spawned:=cast_native_eye_of_kilrogg(&bloodlust_world,&assets,&eye_research_motions,&bloodlust_alive,&eye_spawn_hp,eye_mana,&eye_move_orders,&eye_attacks,&eye_construction,&eye_build_orders,&eye_harvest_orders,&eye_mines,&eye_training_orders,&eye_draw_order,&eye_draw_count,0,6,4)
	if eye_cast || eye_spawned || eye_mana[0]!=EYE_OF_KILROGG_MANA_COST-1 || len(bloodlust_world.units)!=3 { fmt.eprintln("Eye of Kilrogg accepted a cast without enough mana.");return false }
	eye_mana[0]=EYE_OF_KILROGG_MANA_COST
	eye_cast,eye_spawned=cast_native_eye_of_kilrogg(&bloodlust_world,&assets,&eye_research_motions,&bloodlust_alive,&eye_spawn_hp,eye_mana,&eye_move_orders,&eye_attacks,&eye_construction,&eye_build_orders,&eye_harvest_orders,&eye_mines,&eye_training_orders,&eye_draw_order,&eye_draw_count,0,6,4)
	if !eye_cast || !eye_spawned || eye_mana[0]!=0 || len(bloodlust_world.units)!=4 || len(bloodlust_alive)!=4 || eye_draw_count!=4 || bloodlust_world.units[3].kind!=EYE_OF_KILROGG_UNIT_KIND || bloodlust_world.units[3].owner!=0 || bloodlust_world.units[3].x!=6 || bloodlust_world.units[3].y!=4 || eye_spawn_hp[3]!=assets.rules[EYE_OF_KILROGG_UNIT_KIND].max_hp { fmt.eprintln("Eye of Kilrogg did not spend mana and summon a fully initialized owned scout at the target tile.");return false }
	eye_blocked_world:=Pud{width=1,height=1,units=make([]Placed_Unit,1)}
	defer delete(eye_blocked_world.units)
	eye_blocked_world.units[0]=Placed_Unit{x=0,y=0,kind=13,owner=0}
	initialize_native_player_defaults(&eye_blocked_world)
	eye_blocked_world.player_tech_availability[0] |= u32(0x10)<<EYE_OF_KILROGG_SPELL_ID
	eye_blocked_world.player_upgrade_flags[0] |= assets.upgrades[OGRE_MAGE_TRAINING_UPGRADE_ID].completion_mask|assets.upgrades[EYE_OF_KILROGG_UPGRADE_ID].completion_mask
	eye_blocked_alive:=make([]bool,1); defer delete(eye_blocked_alive); eye_blocked_alive[0]=true
	eye_blocked_hp:=make([]int,1); defer delete(eye_blocked_hp); eye_blocked_hp[0]=90
	eye_blocked_motions:=make([]Native_Motion,1); defer delete(eye_blocked_motions); eye_blocked_motions[0]=initialize_unit_motion(&assets,eye_blocked_world.units[0])
	eye_blocked_mana:=make([]int,1); defer delete(eye_blocked_mana); eye_blocked_mana[0]=EYE_OF_KILROGG_MANA_COST
	eye_blocked_moves:=make([]Move_Order,1); defer delete(eye_blocked_moves)
	eye_blocked_attacks:=make([]Attack_Order,1); defer delete(eye_blocked_attacks)
	eye_blocked_construction:=make([]Construction_State,1); defer delete(eye_blocked_construction)
	eye_blocked_builds:=make([]Build_Order,1); defer delete(eye_blocked_builds)
	eye_blocked_harvests:=make([]Harvest_Order,1); defer delete(eye_blocked_harvests)
	eye_blocked_mines:=make([]int,1); defer delete(eye_blocked_mines)
	eye_blocked_training:=make([]Training_Order,1); defer delete(eye_blocked_training)
	eye_blocked_draw:=make([]int,1); defer delete(eye_blocked_draw); eye_blocked_draw[0]=0
	eye_blocked_draw_count:=1
	eye_cast,eye_spawned=cast_native_eye_of_kilrogg(&eye_blocked_world,&assets,&eye_blocked_motions,&eye_blocked_alive,&eye_blocked_hp,eye_blocked_mana,&eye_blocked_moves,&eye_blocked_attacks,&eye_blocked_construction,&eye_blocked_builds,&eye_blocked_harvests,&eye_blocked_mines,&eye_blocked_training,&eye_blocked_draw,&eye_blocked_draw_count,0,0,0)
	if !eye_cast || eye_spawned || eye_blocked_mana[0]!=0 || len(eye_blocked_world.units)!=1 { fmt.eprintln("Eye of Kilrogg did not preserve the native mana charge when every spawn tile is blocked.");return false }
	for _ in 0..<BLOODLUST_DURATION_TICKS-1 { advance_spell_bloodlust(bloodlust_durations,bloodlust_storage[:]) }
	if bloodlust_durations[1]!=1 || !native_spell_damage_doubled(bloodlust_durations,1) { fmt.eprintln("Bloodlust expired before 750 native updates.");return false }
	advance_spell_bloodlust(bloodlust_durations,bloodlust_storage[:])
	if bloodlust_durations[1]!=0 || native_spell_damage_doubled(bloodlust_durations,1) { fmt.eprintln("Bloodlust did not expire after 750 native updates.");return false }
	death_coil_world:=Pud{width=12,height=10,units=make([]Placed_Unit,6)}; defer delete(death_coil_world.units)
	initialize_native_player_defaults(&death_coil_world)
	death_coil_world.units[0]=Placed_Unit{x=5,y=5,kind=11,owner=0}
	death_coil_world.units[1]=Placed_Unit{x=4,y=4,kind=0,owner=1}
	death_coil_world.units[2]=Placed_Unit{x=6,y=5,kind=0,owner=1}
	death_coil_world.units[3]=Placed_Unit{x=5,y=6,kind=0,owner=0}
	death_coil_world.units[4]=Placed_Unit{x=7,y=5,kind=62,owner=1}
	death_coil_world.units[5]=Placed_Unit{x=9,y=8,kind=0,owner=1}
	death_coil_world.player_tech_availability[0] |= u32(0x10)<<DEATH_COIL_SPELL_ID
	death_coil_world.player_upgrade_flags[0] |= assets.upgrades[DEATH_COIL_UPGRADE_ID].completion_mask
	death_coil_alive:=make([]bool,6); defer delete(death_coil_alive)
	for &unit_alive in death_coil_alive { unit_alive=true }
	death_coil_hp:=make([]int,6); defer delete(death_coil_hp)
	death_coil_hp[0],death_coil_hp[1],death_coil_hp[2],death_coil_hp[3],death_coil_hp[4],death_coil_hp[5]=20,20,40,30,500,90
	death_coil_mana:=make([]int,6); defer delete(death_coil_mana); death_coil_mana[0]=DEATH_COIL_MANA_COST-1
	death_coil_motions:=make([]Native_Motion,6); defer delete(death_coil_motions)
	for unit,index in death_coil_world.units { death_coil_motions[index]=Native_Motion{x=i16(int(unit.x)*32+16),y=i16(int(unit.y)*32+16)} }
	death_coil_projectiles:=make([]Projectile,PROJECTILE_POOL_CAPACITY); defer delete(death_coil_projectiles)
	death_coil_death_effects:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY); defer delete(death_coil_death_effects)
	death_coil_impact_effects:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY); defer delete(death_coil_impact_effects)
	death_coil_rng:=u32(0x87654321)
	death_cast,death_shots,death_heal:=cast_native_death_coil(&death_coil_world,&assets,death_coil_motions,death_coil_alive,death_coil_hp,death_coil_mana,death_coil_projectiles,death_coil_death_effects,death_coil_impact_effects,0,5,5,&death_coil_rng)
	if death_cast || death_shots!=0 || death_heal!=0 || death_coil_mana[0]!=DEATH_COIL_MANA_COST-1 { fmt.eprintln("Death Coil cast without enough mana was not rejected cleanly.");return false }
	death_coil_mana[0]=DEATH_COIL_MANA_COST
	death_cast,death_shots,death_heal=cast_native_death_coil(&death_coil_world,&assets,death_coil_motions,death_coil_alive,death_coil_hp,death_coil_mana,death_coil_projectiles,death_coil_death_effects,death_coil_impact_effects,0,5,5,&death_coil_rng)
	if !death_cast || death_shots!=2 || death_heal!=DEATH_COIL_TOTAL_DAMAGE || death_coil_mana[0]!=0 || death_coil_hp[0]!=70 { fmt.eprintln("Death Coil did not charge mana, allocate 50 damage, and heal its caster by the assigned total.");return false }
	shot_count:=0
	for shot in death_coil_projectiles {
		if !shot.active { continue }
		shot_count+=1
		if shot.weapon_type!=DEATH_COIL_PROJECTILE_CLASS || shot.attacker!=0 || shot.target<1 || shot.target>2 || shot.damage!=20 && shot.damage!=30 { fmt.eprintln("Death Coil created a projectile with the wrong class, victim, or split payload.");return false }
		if shot.target==1 && shot.damage!=20 || shot.target==2 && shot.damage!=30 { fmt.eprintln("Death Coil did not allocate the lowest-HP target's lethal share first.");return false }
	}
	if shot_count!=2 || death_coil_hp[1]!=20 || death_coil_hp[2]!=40 || death_coil_hp[3]!=30 { fmt.eprintln("Death Coil targeted an ally/building/out-of-area unit or applied damage before projectile impact.");return false }
	death_coil_mana[0]=DEATH_COIL_MANA_COST
	death_cast,death_shots,death_heal=cast_native_death_coil(&death_coil_world,&assets,death_coil_motions,death_coil_alive,death_coil_hp,death_coil_mana,death_coil_projectiles,death_coil_death_effects,death_coil_impact_effects,0,0,0,&death_coil_rng)
	if !death_cast || death_shots!=0 || death_heal!=0 || death_coil_mana[0]!=0 || death_coil_hp[0]!=70 { fmt.eprintln("Death Coil did not consume mana without targets while leaving health unchanged.");return false }
	whirlwind_world:=Pud{width=12,height=10,units=make([]Placed_Unit,2)}; defer delete(whirlwind_world.units)
	initialize_native_player_defaults(&whirlwind_world)
	whirlwind_world.units[0]=Placed_Unit{x=2,y=2,kind=11,owner=0}
	whirlwind_world.units[1]=Placed_Unit{x=5,y=5,kind=0,owner=1}
	whirlwind_world.player_tech_availability[0] |= u32(0x10)<<WHIRLWIND_SPELL_ID
	whirlwind_world.player_upgrade_flags[0] |= assets.upgrades[WHIRLWIND_UPGRADE_ID].completion_mask
	whirlwind_alive:=[]bool{true,true}
	whirlwind_mana:=[]int{WHIRLWIND_MANA_COST-1,0}
	whirlwind_projectiles:=make([]Projectile,PROJECTILE_POOL_CAPACITY); defer delete(whirlwind_projectiles)
	whirlwind_death_effects:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY); defer delete(whirlwind_death_effects)
	whirlwind_impact_effects:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY); defer delete(whirlwind_impact_effects)
	whirlwind_rng:=u32(0x13579bdf)
	if native_spell_available(&whirlwind_world,&assets,Placed_Unit{kind=10,owner=0},.WHIRLWIND) { fmt.eprintln("Whirlwind accepted a Mage caster.");return false }
	whirlwind_cast_ok,whirlwind_spawned:=cast_native_whirlwind(&whirlwind_world,&assets,whirlwind_alive,whirlwind_mana,whirlwind_projectiles,whirlwind_death_effects,whirlwind_impact_effects,0,5,5,&whirlwind_rng)
	if whirlwind_cast_ok || whirlwind_spawned || whirlwind_mana[0]!=WHIRLWIND_MANA_COST-1 || whirlwind_rng!=0x13579bdf { fmt.eprintln("Whirlwind cast succeeded without enough mana or mutated state on rejection.");return false }
	whirlwind_mana[0]=WHIRLWIND_MANA_COST
	whirlwind_cast_ok,whirlwind_spawned=cast_native_whirlwind(&whirlwind_world,&assets,whirlwind_alive,whirlwind_mana,whirlwind_projectiles,whirlwind_death_effects,whirlwind_impact_effects,0,5,5,&whirlwind_rng)
	whirlwind_shot:=whirlwind_projectiles[0]
	expected_whirlwind_rng:=u32(0x13579bdf); _=native_random(&expected_whirlwind_rng); _=native_random(&expected_whirlwind_rng)
	if !whirlwind_cast_ok || !whirlwind_spawned || whirlwind_mana[0]!=0 || whirlwind_rng!=expected_whirlwind_rng || !whirlwind_shot.active || whirlwind_shot.weapon_type!=WHIRLWIND_PROJECTILE_CLASS || whirlwind_shot.attacker!=0 || whirlwind_shot.target!=0 || whirlwind_shot.damage!=WHIRLWIND_DAMAGE_PAYLOAD || whirlwind_shot.tail_ticks!=WHIRLWIND_DURATION_TICKS || whirlwind_shot.update_class!=12 || whirlwind_shot.aim_x!=176 || whirlwind_shot.aim_y!=176 || int(whirlwind_shot.x)<112 || int(whirlwind_shot.x)>239 || int(whirlwind_shot.y)<112 || int(whirlwind_shot.y)>239 { fmt.eprintln("Whirlwind did not create the native roaming class-12 area effect.");return false }
	decay_world:=Pud{width=12,height=10,units=make([]Placed_Unit,1)}; defer delete(decay_world.units)
	initialize_native_player_defaults(&decay_world)
	decay_world.units[0]=Placed_Unit{x=2,y=2,kind=11,owner=0}
	decay_world.player_tech_availability[0] |= u32(0x10)<<DEATH_AND_DECAY_SPELL_ID
	decay_world.player_upgrade_flags[0] |= assets.upgrades[DEATH_AND_DECAY_UPGRADE_ID].completion_mask
	decay_alive:=[]bool{true}
	decay_mana:=[]int{DEATH_AND_DECAY_MANA_COST-1}
	decay_projectiles:=make([]Projectile,DEATH_AND_DECAY_FIELDS_PER_CAST); defer delete(decay_projectiles)
	decay_death_effects:=make([]Death_Effect,DEATH_AND_DECAY_FIELDS_PER_CAST); defer delete(decay_death_effects)
	decay_impact_effects:=make([]Death_Effect,DEATH_AND_DECAY_FIELDS_PER_CAST); defer delete(decay_impact_effects)
	decay_rng:=u32(0x2468ace1)
	if !native_spell_available(&decay_world,&assets,decay_world.units[0],.DEATH_AND_DECAY) || native_spell_available(&decay_world,&assets,Placed_Unit{kind=10,owner=0},.DEATH_AND_DECAY) { fmt.eprintln("Death and Decay research gate accepted the wrong caster or remained locked.");return false }
	decay_cast,decay_fields:=cast_native_death_and_decay(&decay_world,&assets,decay_alive,decay_mana,decay_projectiles,decay_death_effects,decay_impact_effects,0,6,5,&decay_rng)
	if decay_cast || decay_fields!=0 || decay_mana[0]!=DEATH_AND_DECAY_MANA_COST-1 || decay_rng!=0x2468ace1 { fmt.eprintln("Death and Decay cast without enough mana or changed state on rejection.");return false }
	decay_mana[0]=DEATH_AND_DECAY_MANA_COST
	decay_expected_rng:=u32(0x2468ace1)
	decay_expected_x,decay_expected_y:=[5]int{},[5]int{}
	for i in 0..<DEATH_AND_DECAY_FIELDS_PER_CAST {
		decay_expected_x[i]=6*32+16+int(native_random(&decay_expected_rng)%5)*32-64
		decay_expected_y[i]=5*32+16+int(native_random(&decay_expected_rng)%5)*32-64
	}
	decay_cast,decay_fields=cast_native_death_and_decay(&decay_world,&assets,decay_alive,decay_mana,decay_projectiles,decay_death_effects,decay_impact_effects,0,6,5,&decay_rng)
	if !decay_cast || decay_fields!=DEATH_AND_DECAY_FIELDS_PER_CAST || decay_mana[0]!=0 || decay_rng!=decay_expected_rng { fmt.eprintln("Death and Decay did not spend mana and place five fields with the native random sequence.");return false }
	for field,index in decay_projectiles {
		if !field.active || field.weapon_type!=DEATH_AND_DECAY_PROJECTILE_CLASS || field.update_class!=11 || field.target!=0 || field.attacker!=0 || field.damage!=DEATH_AND_DECAY_DAMAGE_PAYLOAD || field.tail_ticks!=DEATH_AND_DECAY_DURATION_TICKS || int(field.x)!=decay_expected_x[index] || int(field.y)!=decay_expected_y[index] { fmt.eprintln("Death and Decay field class, splash payload, timer, or scatter mismatch.");return false }
	}
	field:=&decay_projectiles[0]
	for _ in 0..<DEATH_AND_DECAY_DURATION_TICKS {
		terminal,pulse:=projectile_update_class11_step(field)
		if terminal || !pulse { fmt.eprintln("Death and Decay field ended before all ten damage updates.");return false }
	}
	terminal,pulse:=projectile_update_class11_step(field)
	if !terminal || pulse || field.update_class!=6 { fmt.eprintln("Death and Decay field did not expire after its tenth splash update.");return false }
	rune_world:=Pud{width=12,height=10,units=make([]Placed_Unit,2)}; defer delete(rune_world.units)
	initialize_native_player_defaults(&rune_world)
	rune_world.units[0]=Placed_Unit{x=2,y=2,kind=13,owner=0}
	rune_world.units[1]=Placed_Unit{x=6,y=5,kind=0,owner=1}
	rune_world.player_tech_availability[0] |= u32(0x10)<<RUNES_SPELL_ID
	rune_world.player_upgrade_flags[0] |= assets.upgrades[RUNES_UPGRADE_ID].completion_mask
	rune_alive:=[]bool{true,true}
	rune_hp:=[]int{100,40}
	rune_mana:=[]int{RUNES_MANA_COST-1,0}
	rune_motions:=make([]Native_Motion,2); defer delete(rune_motions)
	for unit,index in rune_world.units { rune_motions[index]=Native_Motion{x=i16(int(unit.x)*32+16),y=i16(int(unit.y)*32+16)} }
	rune_traps:=make([]Rune_Trap,RUNE_TRAP_CAPACITY); defer delete(rune_traps)
	rune_projectiles:=make([]Projectile,PROJECTILE_POOL_CAPACITY); defer delete(rune_projectiles)
	rune_death_effects:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY); defer delete(rune_death_effects)
	rune_impact_effects:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY); defer delete(rune_impact_effects)
	rune_cast,rune_placed:=cast_native_runes(&rune_world,&assets,rune_motions,rune_alive,rune_mana,rune_traps,assets.script,rune_projectiles,rune_death_effects,rune_impact_effects,0,5,5)
	if rune_cast || rune_placed!=0 || rune_mana[0]!=RUNES_MANA_COST-1 { fmt.eprintln("Runes cast succeeded without mana or spent on rejection.");return false }
	rune_mana[0]=RUNES_MANA_COST
	rune_cast,rune_placed=cast_native_runes(&rune_world,&assets,rune_motions,rune_alive,rune_mana,rune_traps,assets.script,rune_projectiles,rune_death_effects,rune_impact_effects,0,5,5)
	rune_active_count:=0
	for trap in rune_traps { if trap.active { rune_active_count+=1 } }
	if !rune_cast || rune_placed!=4 || rune_active_count!=4 || rune_mana[0]!=RUNES_MANA_COST/5 { fmt.eprintln("Runes did not place the four open tiles and refund the blocked fifth tile.");return false }
	rune_mana[0]=RUNES_MANA_COST
	rune_cast,rune_placed=cast_native_runes(&rune_world,&assets,rune_motions,rune_alive,rune_mana,rune_traps,assets.script,rune_projectiles,rune_death_effects,rune_impact_effects,0,5,5)
	if !rune_cast || rune_placed!=0 || rune_mana[0]!=RUNES_MANA_COST { fmt.eprintln("Runes did not refund mana when all five destinations were unavailable.");return false }
	rune_world.units[1].x,rune_world.units[1].y=5,5
	rune_motions[1]=Native_Motion{x=5*32+16,y=5*32+16}
	rune_unholy:=[]int{0,0}
	rune_dead:=advance_native_rune_traps(&rune_world,&assets,rune_motions,rune_alive,rune_hp,rune_unholy,rune_traps,assets.script,rune_projectiles,rune_death_effects,rune_impact_effects)
	if len(rune_dead)!=1 || rune_dead[0]!=1 || rune_hp[1]!=0 || rune_traps[0].active { delete(rune_dead);fmt.eprintln("A Runes trap did not trigger, deal lethal raw damage, and consume itself.");return false }
	delete(rune_dead)
	rune_traps[1].timer=2
	rune_dead=advance_native_rune_traps(&rune_world,&assets,rune_motions,rune_alive,rune_hp,rune_unholy,rune_traps,assets.script,rune_projectiles,rune_death_effects,rune_impact_effects)
	delete(rune_dead)
	if !rune_traps[1].active || rune_traps[1].timer!=1 { fmt.eprintln("A Runes marker did not remain armed through its final timer tick.");return false }
	rune_dead=advance_native_rune_traps(&rune_world,&assets,rune_motions,rune_alive,rune_hp,rune_unholy,rune_traps,assets.script,rune_projectiles,rune_death_effects,rune_impact_effects)
	delete(rune_dead)
	if rune_traps[1].active || rune_traps[1].timer!=0 { fmt.eprintln("An untriggered Runes trap did not expire after its native timer.");return false }
	motion := Native_Motion{pc=0,wait=1,direction=0}
	_ = native_motion_tick([]u8{7,8,0}, &motion, -1, false)
	if motion.wait != 16 { fmt.eprintln("Slow did not double the native motion-script wait."); return false }
	motion = Native_Motion{pc=0,wait=1,direction=0}
	_ = native_motion_tick([]u8{7,8,0}, &motion, 1, false)
	if motion.wait != 4 { fmt.eprintln("Haste did not halve the native motion-script wait."); return false }
	fmt.println("Native Holy Vision, Heal, Exorcism, Eye of Kilrogg, Bloodlust, Runes, Death Coil, Whirlwind, Death and Decay, Blizzard, Flame Shield, Invisibility, Slow, Polymorph, Haste, Raise Dead, and Unholy Armor research, targeting, mana, duration, cancellation, and movement timing passed.")
	return true
}
