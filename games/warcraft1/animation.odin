package warcraft1

import "core:fmt"
import "core:os"

animation_script: []u8
ANIMATION_TICK :: f32(0.07)

load_animation_script :: proc() {
	if len(animation_script)>0 {return}
	data,err:=os.read_entire_file(fmt.tprintf("%sscripts/script.bin",DATA_DIR),context.allocator)
	if err==nil && len(data)>=112 {animation_script=data}
}

animation_start :: proc(kind,state: int) -> int {
	if kind<0 || kind>55 || state<0 || state>5 || len(animation_script)<112 {return -1}
	root:=int(read_u16_le(animation_script,kind*2))
	if root+state*2+2>len(animation_script) {return -1}
	return int(read_u16_le(animation_script,root+state*2))
}

// Visual interpretation of the original bytecode in FUN_004f3500.
// Walking and attacking use native_motion.odin. This visual-only runner
// remains for death/corpse frames until their state transitions are ported.
script_animation_frame :: proc(kind,state: int,elapsed: f32) -> int {
	position:=animation_start(kind,state)
	if position<0 {return 0}
	frame:=0;remaining:=int(max(0,elapsed)/ANIMATION_TICK)
	for budget in 0..<2048 {
		if position<0 || position>=len(animation_script) {return frame}
		op:=animation_script[position];position+=1
		switch op {
		case 0,8,9: // checkpoint, sound, attack event
		case 2: return frame
		case 3:
			if position+2>len(animation_script) {return frame}
			position=int(read_u16_le(animation_script,position))
		case 1,7,10:
			if position>=len(animation_script) {return frame}
			wait:=max(1,int(animation_script[position]));position+=1
			if remaining<wait {return frame};remaining-=wait
		case 4:
			if position>=len(animation_script) {return frame}
			frame=int(animation_script[position]);position+=1
		case 5: position+=1
		case 6:
			if position+2>len(animation_script) {return frame}
			frame=int(animation_script[position+1]);position+=2
		case: return frame
		}
	}
	return frame
}
