package warcraft1

// FUN_004e5a70 alternates the two intervals for each speed, rather than
// treating the pair as two game modes. 0070c1f8 defaults to speed five.
ORIGINAL_SPEED_MS := [7][2]int{{70,70},{50,60},{40,40},{30,30},{20,20},{10,20},{10,10}}
// DAT_0070be30: original camera movement increments at indices 0 through 6.
ORIGINAL_SCROLL_SPEED :: [7]int{1,2,3,4,6,8,16}
game_speed: int = 5
game_tick_phase: int
native_tick_seconds :: proc() -> f32 {return f32(ORIGINAL_SPEED_MS[clamp(game_speed,0,6)][game_tick_phase&1])/1000}
