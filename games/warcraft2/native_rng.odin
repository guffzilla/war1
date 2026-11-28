package warcraft2

// Warcraft II.exe SHA256 1a396a77...162:
// 004a0200 advances the state at 00916b58; 004a0230 scales to an inclusive range.
native_random :: proc(state: ^u32) -> u32 {
    state^=state^*0x015a4e35+1
    return (state^>>16)&0x7fff
}
native_random_range :: proc(state: ^u32,low,high: u32) -> u32 {
    sample:=native_random(state)
    return (((high-low+1)*sample)>>15)+low
}
