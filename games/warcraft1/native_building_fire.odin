package warcraft1

import sdl "vendor:sdl3"

// 00509ba0 allocates two shared, continuously animated effects (types 5/6)
// from the hundred-entry pool. Buildings reference them rather than allocate
// one flame per building; 0050acc0 selects at the integer 3/4 and 1/2 HP marks.
ensure_native_building_fires :: proc() {
	if len(animation_script)<128 {return}
	for kind in 5..=6 {
		found:=false
		for p in projectiles {if p.active && !p.effect && p.kind==kind {found=true;break}}
		if found || !projectile_slot_available() {continue}
		fire:=Projectile{x=-1,y=-1,target_x=-1,target_y=-1,kind=kind,team=native_neutral_owner(),source=-1,target=-1,building=-1,wall=-1,speed=1,active=true}
		fire.native=Native_Projectile{initialized=true,active=true,kind=kind,flags=2,x=-16,y=-16,target_x=-16,target_y=-16,animation=native_projectile_animation(kind,0)}
		launch_projectile(fire)
	}
}

// The original structure renderer places the shared flame at the building's native footprint center,
// one cell above its vertical center, immediately after drawing that building.
draw_native_building_fire :: proc(r: ^sdl.Renderer,b: Building) {
	if b.health<=0 {return}
	kind:=0
	if int(b.health)<int(ORIGINAL_MAX_HEALTH[b.kind])/2 {kind=6
	} else if int(b.health)<int(ORIGINAL_MAX_HEALTH[b.kind])*3/4 {kind=5}
	if kind==0 {return}
	for p in projectiles {
		if !p.active || p.effect || p.kind!=kind || p.native.flags&2!=0 {continue}
		flame:=p
		flame.x=b.x+f32(b.footprint)/2
		flame.y=b.y+f32(building_height(b))/2-1
		draw_projectile_sprite(r,flame)
		return
	}
}
