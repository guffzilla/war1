package warcraft2

// Construction_State is the timer/health subset of native unit fields used by
// 004ed4e0. It deliberately omits worker links, occupancy, and completion UI.
Construction_State :: struct {
    timer, hp, hp_credit, hp_step: i16,
    repair_credit: int,
    progress, render_offset: u8,
    flags: u16,
    active, complete, completion_callbacks_done: bool,
}

// A worker keeps this link while approaching a site and while its building is
// under construction. building is -1 until placement creates the entity.
Build_Order :: struct {
    kind: u8,
    x,y: i16,
    building: int,
    active: bool,
}

Construction_Trace_State :: struct {timer, hp, hp_credit: i16, progress, render_offset: u8, flags: u16}
Construction_Case :: struct {kind: u8, max_hp, rate: int, fast: bool, snapshots: []Construction_Trace_State}

native_player_can_afford :: proc(resources: Player_Resources, rule: Unit_Rule) -> bool {
    return resources.gold>=rule.gold_cost && resources.lumber>=rule.lumber_cost && resources.oil>=rule.oil_cost
}

native_player_pay_building_cost :: proc(resources: ^Player_Resources, rule: Unit_Rule) {
    resources.gold-=rule.gold_cost
    resources.lumber-=rule.lumber_cost
    resources.oil-=rule.oil_cost
}

native_construction_initialize :: proc(max_hp, rate: int) -> Construction_State {
    seed_hp := min(40, max(1, max_hp)/10)
    return Construction_State{
        hp=i16(seed_hp), hp_credit=i16(rate), hp_step=i16(max_hp-seed_hp),
        flags=0x100, active=true,
    }
}

// Ports the timing, HP growth, and progress-byte portion of 004ed4e0 for an
// ordinary live building. A true return marks its first native completion
// transition; callers own worker callbacks and the resulting order changes.
native_construction_tick :: proc(state: ^Construction_State, max_hp, rate: int, fast_update: bool) -> bool {
    if !state.active || state.complete || state.flags&7!=0 {return state.complete}
    tick_step := 1
    if fast_update {tick_step=12}
    state.timer=i16(u16(state.timer)+u16(tick_step))
    if !fast_update && int(state.timer)%12!=0 {return false}

    safe_rate:=max(1,rate)
    completion_tick:=(safe_rate+1)*12
    if int(state.timer)<completion_tick {
        credit:=i16(u16(state.hp_credit)-u16(state.hp_step))
        if credit<1 {
            for credit<1 {
                credit=i16(u16(credit)+u16(safe_rate))
                state.hp=i16(u16(state.hp)+1)
            }
            state.hp_credit=credit
        } else {
            state.hp_credit=credit
        }

        max_hp_or_one:=max(1,max_hp)
        health_progress:=(int(state.hp)*0xff)/max_hp_or_one
        time_progress:=(int(state.timer)*0xff)/completion_tick
        state.progress=u8(max(health_progress,time_progress))
        if int(state.hp)>=max_hp {
            state.hp=i16(max_hp)
            state.timer=i16(completion_tick)
        }

        if state.progress<0x40 {
            state.render_offset=0
        } else {
            if state.progress>0x7f {
                if state.flags&0x100==0 {return false}
                state.flags&=~u16(0x100)
            }
            state.render_offset=1
        }
        return false
    }

    state.progress=0xff
    if int(state.timer)!=completion_tick {
        state.render_offset=0
        state.flags|=0x80
        state.flags&=~u16(0x100)
        state.progress+=1 // native byte increment wraps 0xff to zero
        state.complete=true
    }
    return state.complete
}
