package warcraft2

// Reuses the installed-rule spell handlers. This adapter does not establish
// original multiplayer spell-range/order parity; those handlers still need
// the same native-order tracing as the local engine.
worker_cast_spell :: proc(state: ^Worker_State,index: int,spell: Spell_Target_Mode,target,x,y: int) -> bool {
    m:=&state.match;owner:=m.world.units[index].owner
    if !native_spell_available(&m.world,&m.assets,m.world.units[index],spell) {return false}
    if x<0 || y<0 || x>=m.world.width || y>=m.world.height {return false}
    targeted:=spell==.HEAL || spell==.SLOW || spell==.HASTE || spell==.BLOODLUST || spell==.UNHOLY_ARMOR || spell==.POLYMORPH || spell==.FLAME_SHIELD || spell==.INVISIBILITY
    if targeted && !worker_entity_visible(state,owner,target) {return false}
    ok:=false
    #partial switch spell {
    case .HOLY_VISION:
        ok=cast_native_holy_vision(&m.world,&m.assets,m.alive,m.mana,&state.fog[owner],index,x,y)
    case .HEAL:
        _,ok=cast_native_heal(&m.world,&m.assets,m.alive,m.hit_points,m.mana,index,target)
    case .SLOW,.HASTE:
        ok=cast_native_speed_spell(&m.world,&m.assets,m.alive,m.mana,m.speed_modifiers,index,target,spell)
    case .BLOODLUST:
        ok=cast_native_bloodlust(&m.world,&m.assets,m.alive,m.mana,m.bloodlust_ticks,index,target)
    case .UNHOLY_ARMOR:
        ok=cast_native_unholy_armor(&m.world,&m.assets,m.alive,m.hit_points,m.mana,m.unholy_armor_ticks,index,target)
    case .POLYMORPH:
        if m.world.units[target].owner<8 && state.players[m.world.units[target].owner].occupied && state.players[m.world.units[target].owner].team==state.players[owner].team {return false}
        ok=cast_native_polymorph(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.mana,m.speed_modifiers,m.bloodlust_ticks,m.unholy_armor_ticks,m.flame_shield_ticks,m.invisibility_ticks,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.projectiles,index,target)
    case .FLAME_SHIELD:
        ok=cast_native_flame_shield(&m.world,&m.assets,m.motions,m.alive,m.mana,m.flame_shield_ticks,&m.flame_shield_pending,m.projectiles,m.death_effects,m.impact_effects,index,target)
    case .INVISIBILITY:
        ok=cast_native_invisibility(&m.world,&m.assets,m.alive,m.mana,m.invisibility_ticks,index,target)
    case .BLIZZARD:
        ok=cast_native_blizzard(&m.world,&m.assets,m.alive,m.mana,m.projectiles,m.death_effects,m.impact_effects,index,x,y,&m.combat_rng)
    case .EYE_OF_KILROGG:
        ok,_=cast_native_eye_of_kilrogg(&m.world,&m.assets,&m.motions,&m.alive,&m.hit_points,m.mana,&m.orders,&m.attacks,&m.construction,&m.build_orders,&m.harvest_orders,&m.gold_mine_stock,&m.training_orders,&m.render_order,&m.render_order_count,index,x,y)
    case .DEATH_COIL:
        ok,_,_=cast_native_death_coil(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.mana,m.projectiles,m.death_effects,m.impact_effects,index,x,y,&m.combat_rng)
    case .WHIRLWIND:
        ok,_=cast_native_whirlwind(&m.world,&m.assets,m.alive,m.mana,m.projectiles,m.death_effects,m.impact_effects,index,x,y,&m.combat_rng)
    case .RUNES:
        ok,_=cast_native_runes(&m.world,&m.assets,m.motions,m.alive,m.mana,m.rune_traps,m.assets.script,m.projectiles,m.death_effects,m.impact_effects,index,x,y)
    case .DEATH_AND_DECAY:
        ok,_=cast_native_death_and_decay(&m.world,&m.assets,m.alive,m.mana,m.projectiles,m.death_effects,m.impact_effects,index,x,y,&m.combat_rng)
    case .RAISE_DEAD:
        _,ok=cast_native_raise_dead(&m.world,&m.assets,&m.motions,&m.alive,&m.hit_points,m.mana,&m.orders,&m.attacks,&m.construction,&m.build_orders,&m.harvest_orders,&m.gold_mine_stock,&m.training_orders,&m.render_order,&m.render_order_count,&m.raised_corpse_used,index,x,y)
    case .EXORCISM:
        affected: []int
        _,affected,ok=cast_native_exorcism(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.mana,m.unholy_armor_ticks,index,x,y)
        for dead in affected {
            spawn_native_effect(m.assets.script,m.impact_effects,m.death_effects,m.projectiles,m.motions[dead],u8(EXORCISM_EFFECT_KIND))
            if m.hit_points[dead]==0 {remove_dead_unit(&m.world,&m.assets,dead,m.alive,m.hit_points,m.motions,m.assets.script,m.death_effects,m.impact_effects,m.attacks,m.orders,m.projectiles,&m.selected)}
        }
        delete(affected)
    }
    if ok {
        if spell!=.INVISIBILITY {native_spell_break_invisibility(m.invisibility_ticks,index)}
        effect:=u8(0)
        #partial switch spell {
        case .POLYMORPH,.INVISIBILITY: effect=u8(POLYMORPH_EFFECT_KIND)
        case .UNHOLY_ARMOR: effect=u8(UNHOLY_ARMOR_EFFECT_KIND)
        case .BLOODLUST: effect=u8(BLOODLUST_EFFECT_KIND)
        }
        if effect!=0 {spawn_native_effect(m.assets.script,m.impact_effects,m.death_effects,m.projectiles,m.motions[target],effect)}
        match_grow_entity_state(m)
    }
    return ok
}
