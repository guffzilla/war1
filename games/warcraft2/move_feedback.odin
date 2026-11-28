package warcraft2

// One local click indicator, independent of unit count, orders and saved state.
// The installed blackx.grp is the original green X; its frames and lifetime
// come from the effect script, rather than a drawn destination rectangle.
Move_Feedback :: struct {
    effect: Death_Effect,
    last_tick: u64,
}

move_feedback: Move_Feedback

move_feedback_start :: proc(script: []u8, x,y: f32, now: u64) {
    move_feedback={effect=start_native_effect(script,{x=i16(x),y=i16(y)},28),last_tick=now}
}

move_feedback_update :: proc(script: []u8, now: u64) {
    // Presentation-only effects run on a 20 ms clock in both local and online
    // clients. They must never add entities or commands to the simulation.
    for move_feedback.effect.active && now>=move_feedback.last_tick && now-move_feedback.last_tick>=20 {
        tick_native_effect(script,&move_feedback.effect)
        move_feedback.last_tick+=20
    }
}
