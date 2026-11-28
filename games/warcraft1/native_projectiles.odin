package warcraft1

ORIGINAL_PROJECTILE_STAGE := [12]int{1,2,1,3,4,5,5,5,5,5,1,1}
ORIGINAL_PROJECTILE_STEP := [12]int{4,2,5,0,0,0,0,0,0,0,4,4}
ORIGINAL_PROJECTILE_SPREAD_MISS := [12]int{15,31,15,0,0,0,0,0,0,0,15,15}
ORIGINAL_PROJECTILE_SPREAD_HIT := [12]int{7,15,7,0,0,0,0,0,0,0,7,7}
ORIGINAL_PROJECTILE_ARC := [5]int{0,5,10,5,0}
ORIGINAL_PROJECTILE_ANIMATION := [7]int{0,1,1,1,1,1,2}

Native_Projectile :: struct {
	initialized,active: bool,
	kind,state,flags,x,y,target_x,target_y,distance,arc_step,arc_height,damage: int,
	line: Native_Line,
	animation: Native_Motion,
}

native_random :: proc(seed: ^u32) -> int {
	seed^=0x015a4e35*seed^+1
	return int((seed^>>16)&0x7fff)
}

native_projectile_animation :: proc(kind,state: int) -> Native_Motion {
	if kind<0 || kind>=12 || state<0 || state>=7 || len(animation_script)<128 {return {}}
	root:=int(read_u16_le(animation_script,0x68+kind*2))
	entry:=root+ORIGINAL_PROJECTILE_ANIMATION[state]*2
	if entry+2>len(animation_script) {return {}}
	pc:=int(read_u16_le(animation_script,entry))
	return {pc,1,0,pc>=0 && pc<len(animation_script)}
}

// FUN_004dce50, given original-pixel sprite centers and the resolved damage.
native_projectile_begin :: proc(kind: int,start,target: [2]int,damage: int,has_target: bool,seed: ^u32) -> Native_Projectile {
	if kind<0 || kind>=12 {return {}}
	p:=Native_Projectile{initialized=true,active=true,kind=kind,flags=2,x=start.x,y=start.y,damage=damage}
	spread:=ORIGINAL_PROJECTILE_SPREAD_MISS[kind]
	if damage!=0 {spread=ORIGINAL_PROJECTILE_SPREAD_HIT[kind]}
	spread=min(spread,max(abs(start.x-target.x),abs(start.y-target.y))/2)
	point:=target
	point.x+=(native_random(seed)&spread)-spread/2
	point.y+=(native_random(seed)&spread)-spread/2
	p.target_x,p.target_y=point.x,point.y
	p.line=native_line_begin(start,point)
	p.distance=max(abs(start.x-point.x),abs(start.y-point.y))
	if has_target && kind==1 {p.distance=max(p.distance,48)}
	p.arc_step=(p.distance/5)&255
	p.animation=native_projectile_animation(kind,0)
	return p
}

// A checkpoint dispatches the native projectile's current stage. Returns
// true exactly when FUN_004dcbf0 would apply the impact.
native_projectile_tick :: proc(p: ^Native_Projectile,seed: ^u32) -> bool {
	if !p.active {return false}
	events:=native_animation_tick(&p.animation,0,false)
	if !events.checkpoint {return false}
	switch p.state {
	case 0:
		p.flags &= ~int(2)
		p.state=ORIGINAL_PROJECTILE_STAGE[p.kind]
		frame:=p.animation.frame
		p.animation=native_projectile_animation(p.kind,p.state);p.animation.frame=frame
	case 1,2:
		direction:=native_line_step(&p.line);step:=ORIGINAL_PROJECTILE_STEP[p.kind]
		p.x+=NATIVE_DX[direction]*step;p.y+=NATIVE_DY[direction]*step
		remaining:=p.distance-step
		if remaining<0 {
			p.state=6;frame:=p.animation.frame
			p.animation=native_projectile_animation(p.kind,6);p.animation.frame=frame
		} else {p.distance=remaining}
		_ = native_random(seed)
		if p.kind==1 {
			arc_remaining:=p.distance-p.arc_step
			for height in ORIGINAL_PROJECTILE_ARC {
				if arc_remaining<0 {p.arc_height=height;p.animation.frame=height;_ = native_random(seed);break}
				arc_remaining-=p.arc_step
			}
		}
	case 5:p.active=false;p.flags=1
	case 6:p.active=false;p.flags=1;return true
	case:p.active=false;p.flags=1 // Non-attack area-effect stages are separate work.
	}
	return false
}

native_wall_damage :: proc(damage: int) -> int {return min(20,(clamp(damage,0,255)>>1)+1)}

native_splash_cell_damage :: proc(center,cell: [2]int,building: bool) -> int {
	if max(abs(center.x-cell.x),abs(center.y-cell.y))>1 {return 0}
	damage:=255
	if center!=cell {damage=damage>>2}
	if building {damage=damage>>2}
	return damage
}

