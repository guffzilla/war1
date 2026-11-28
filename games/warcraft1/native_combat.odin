package warcraft1

// FUN_0050ae90: spellcasters initialize at forty ticks, including AI.
// The counter freezes at full mana and resumes when mana is spent.
native_mana_tick :: proc(mana: ^f32,counter: ^int,ai: bool) {
	if mana^>=255 {return}
	counter^=(counter^-1)&255
	if counter^==0 {counter^=60 if ai else 40;mana^+=1}
}

// The original projects building targets onto discrete footprint anchors.
// FUN_004ddfd0 and FUN_004edf70 share this convention.
native_target_axis :: proc(origin,start,width: int) -> int {
	point:=start;half:=width/2
	if origin>start {
		point+=half
		if origin>=point+half {point+=half-(1 if width%2==0 else 0)}
	}
	return point
}

native_target_point :: proc(origin,target: [2]int,kind: int) -> [2]int {
	if kind<32 || kind>50 {return target}
	w,h:=original_building_size(kind)
	return {native_target_axis(origin.x,target.x,w),native_target_axis(origin.y,target.y,h)}
}

native_target_distance :: proc(origin,target: [2]int,kind: int) -> int {
	point:=native_target_point(origin,target,kind)
	return max(abs(origin.x-point.x),abs(origin.y-point.y))
}
