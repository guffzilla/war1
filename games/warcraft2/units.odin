package warcraft2

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"

Unit_Rule :: struct { kind,footprint_w,footprint_h,selection_w,selection_h,max_hp,armor,basic_damage,piercing_damage,movement_class,weapon_type,sight_range,vision_range,construction_rate,gold_cost,lumber_cost,oil_cost,initial_mana,acquire_computer,acquire_human,target_priority,target_mask,context_action: int, flags: u32, damage_upgrade_eligible,armor_upgrade_eligible: bool }
Upgrade_Rule :: struct { duration: int, gold_cost,lumber_cost,oil_cost: int, icon,effect_group: int, completion_mask: u32 }
Unit_Sprite :: struct {kind,frames,width,height: int, sprite: string}
Pixel_Rect :: struct {x,y,w,h: int}
Unit_Frame :: struct {frame: Pixel_Rect,offset_x,offset_y,width,height: f32}
Unit_Metadata :: struct {frames: map[string]Unit_Frame}
Unit_Atlas :: struct {
    texture: ^sdl.Texture,
    team_texture: ^sdl.Texture,
    indexed_textures: [8]^sdl.Texture,
    team_palette: ^sdl.Palette,
    palettes: [8]^sdl.Palette,
    metadata: Unit_Metadata,
}
Player_Color :: struct {r,g,b:u8}
NATIVE_PLAYER_COLORS :: [8]Player_Color{
    {164,0,0},{12,72,204},{44,180,148},{152,72,176},
    {248,140,20},{128,128,144},{224,224,224},{252,252,72},
}

native_player_color :: proc(owner: u8) -> Player_Color {
    colors:=NATIVE_PLAYER_COLORS
    if owner==15 {return colors[7]}
    if owner<8 {return colors[int(owner)]}
    return colors[0]
}

// Keep the native owner slot, but lift its four Classic shades so the gray
// remains readable against dark terrain just like the HD team-color mask.
classic_player_shade :: proc(owner,shade: int,native: sdl.Color) -> sdl.Color {
    if owner!=5 {return native}
    shades:=[4]sdl.Color{{128,128,144,255},{96,96,112,255},{68,68,84,255},{44,44,60,255}}
    return shades[clamp(shade,0,3)]
}
Unit_Assets :: struct {rules: []Unit_Rule,upgrades: []Upgrade_Rule,movement_masks,movement_flags: []u16,sprites: []Unit_Sprite,classic,hd: Unit_Atlas,script: []u8,ai_spatial_profile: Ai_Spatial_Profile}

unit_is_start_location_marker :: proc(kind: u8) -> bool {
	return kind == 94 || kind == 95
}

read_json :: proc(path: string,target: ^$T) -> bool {
    bytes,err:=os.read_entire_file(path,context.allocator);if err!=nil {fmt.eprintln("Cannot read",path);return false};defer delete(bytes)
    if json.unmarshal(bytes,target)!=nil {fmt.eprintln("Invalid JSON:",path);return false}
    return true
}
load_unit_atlas :: proc(renderer: ^sdl.Renderer,era: int,name: string) -> (Unit_Atlas,bool) {
    atlas:Unit_Atlas
    if !read_json(fmt.tprintf("analysis/units/%d-%s.json",era,name),&atlas.metadata) {return atlas,false}
    if name=="classic" {
        pixel_path:=fmt.tprintf("analysis/units/%d-classic-indexed.bin",era)
        palette_path:=fmt.tprintf("analysis/units/%d-classic-palette.bin",era)
        pixels,err:=os.read_entire_file(pixel_path,context.allocator)
        if err!=nil {fmt.eprintln("Cannot read",pixel_path,"(run tools/prepare_units.py)");return atlas,false}
        defer delete(pixels)
        palette_bytes,palette_err:=os.read_entire_file(palette_path,context.allocator)
        if palette_err!=nil {fmt.eprintln("Cannot read",palette_path,"(run tools/prepare_units.py)");return atlas,false}
        defer delete(palette_bytes)
        if len(pixels)!=4096*2368 || len(palette_bytes)!=256*4 {fmt.eprintln("Invalid indexed classic atlas size");return atlas,false}
        owner_bases:=[8]int{208,212,216,220,224,228,232,12}
        variant:=make([]u8,len(palette_bytes),context.allocator)
        defer delete(variant)
        for owner in 0..<8 {
            copy(variant,palette_bytes)
            for shade in 0..<4 {
                source:=(owner_bases[owner]+shade)*4
                destination:=(208+shade)*4
                for channel in 0..<4 {variant[destination+channel]=palette_bytes[source+channel]}
                color:=classic_player_shade(owner,shade,sdl.Color{variant[destination],variant[destination+1],variant[destination+2],variant[destination+3]})
                variant[destination]=color.r;variant[destination+1]=color.g;variant[destination+2]=color.b;variant[destination+3]=color.a
            }
            palette:=sdl.CreatePalette(256)
            if palette==nil {fmt.eprintln(sdl.GetError());destroy_unit_atlas(&atlas);return atlas,false}
            colors:=transmute([^]sdl.Color)&variant[0]
            if !sdl.SetPaletteColors(palette,colors,0,256) {
                fmt.eprintln(sdl.GetError());sdl.DestroyPalette(palette);destroy_unit_atlas(&atlas);return atlas,false
            }
            texture:=sdl.CreateTexture(renderer,.INDEX8,.STATIC,4096,2368)
            if texture==nil {
                fmt.eprintln(sdl.GetError());sdl.DestroyPalette(palette);destroy_unit_atlas(&atlas);return atlas,false
            }
            atlas.palettes[owner]=palette
            atlas.indexed_textures[owner]=texture
            if !sdl.UpdateTexture(texture,nil,&pixels[0],4096) || !sdl.SetTexturePalette(texture,palette) {
                fmt.eprintln(sdl.GetError());destroy_unit_atlas(&atlas);return atlas,false
            }
            _=sdl.SetTextureScaleMode(texture,.NEAREST)
            _=sdl.SetTextureBlendMode(texture,sdl.BLENDMODE_BLEND)
        }
        return atlas,true
    }
    path,_:=strings.clone_to_cstring(fmt.tprintf("analysis/units/%d-%s.png",era,name));defer delete(path)
    atlas.texture=img.LoadTexture(renderer,path)
    if atlas.texture==nil {fmt.eprintln(sdl.GetError());return atlas,false}
    _=sdl.SetTextureScaleMode(atlas.texture,.NEAREST if name=="classic" else .LINEAR)
    if name=="hd" {
        mask_path:=fmt.tprintf("analysis/units/%d-hd-team-indexed.bin",era)
        palette_path:=fmt.tprintf("analysis/units/%d-hd-team-palette.bin",era)
        mask_bytes,mask_err:=os.read_entire_file(mask_path,context.allocator)
        if mask_err!=nil {fmt.eprintln("Cannot read",mask_path,"(run tools/prepare_units.py)");destroy_unit_atlas(&atlas);return atlas,false}
        defer delete(mask_bytes)
        palette_bytes,palette_err:=os.read_entire_file(palette_path,context.allocator)
        if palette_err!=nil {fmt.eprintln("Cannot read",palette_path,"(run tools/prepare_units.py)");destroy_unit_atlas(&atlas);return atlas,false}
        defer delete(palette_bytes)
        if len(mask_bytes)<8 || len(palette_bytes)!=256*4 {fmt.eprintln("Invalid HD team-mask atlas");destroy_unit_atlas(&atlas);return atlas,false}
        width:=int(u32le(mask_bytes,0));height:=int(u32le(mask_bytes,4))
        if width<=0 || height<=0 || len(mask_bytes)!=8+width*height {fmt.eprintln("Invalid HD team-mask dimensions");destroy_unit_atlas(&atlas);return atlas,false}
        atlas.team_palette=sdl.CreatePalette(256)
        if atlas.team_palette==nil {fmt.eprintln(sdl.GetError());destroy_unit_atlas(&atlas);return atlas,false}
        colors:=transmute([^]sdl.Color)&palette_bytes[0]
        if !sdl.SetPaletteColors(atlas.team_palette,colors,0,256) {
            fmt.eprintln(sdl.GetError());destroy_unit_atlas(&atlas);return atlas,false
        }
        atlas.team_texture=sdl.CreateTexture(renderer,.INDEX8,.STATIC,i32(width),i32(height))
        if atlas.team_texture==nil {fmt.eprintln(sdl.GetError());destroy_unit_atlas(&atlas);return atlas,false}
        if !sdl.UpdateTexture(atlas.team_texture,nil,&mask_bytes[8],i32(width)) || !sdl.SetTexturePalette(atlas.team_texture,atlas.team_palette) {
            fmt.eprintln(sdl.GetError());destroy_unit_atlas(&atlas);return atlas,false
        }
        _=sdl.SetTextureBlendMode(atlas.team_texture,sdl.BLENDMODE_BLEND)
        _=sdl.SetTextureScaleMode(atlas.team_texture,.LINEAR)
    }
    return atlas,true
}
destroy_unit_atlas :: proc(atlas: ^Unit_Atlas) {
    if atlas.texture!=nil {sdl.DestroyTexture(atlas.texture)}
    if atlas.team_texture!=nil {sdl.DestroyTexture(atlas.team_texture)}
    for texture in atlas.indexed_textures {if texture!=nil {sdl.DestroyTexture(texture)}}
    if atlas.team_palette!=nil {sdl.DestroyPalette(atlas.team_palette)}
    for palette in atlas.palettes {if palette!=nil {sdl.DestroyPalette(palette)}}
    for key in atlas.metadata.frames {delete(key)}
    delete(atlas.metadata.frames);atlas^={}
}
classic_texture_for_owner :: proc(atlas: ^Unit_Atlas,owner: u8) -> ^sdl.Texture {
    index:=int(owner)
    if index==15 {index=7}
    else if index>=8 {index=0}
    return atlas.indexed_textures[index]
}
destroy_unit_assets :: proc(assets: ^Unit_Assets) {
    for sprite in assets.sprites {delete(sprite.sprite)}
    delete(assets.sprites);delete(assets.rules);delete(assets.upgrades);delete(assets.movement_masks);delete(assets.movement_flags);delete(assets.script)
    destroy_unit_atlas(&assets.classic);destroy_unit_atlas(&assets.hd);assets^={}
}
load_unit_assets :: proc(renderer: ^sdl.Renderer,era: int,data_dir: string) -> (Unit_Assets,bool) {
    a:Unit_Assets
    if !read_json("analysis/units/rules.json",&a.rules) || !read_json("analysis/units/movement-masks.json",&a.movement_masks) || !read_json("analysis/units/movement-flags.json",&a.movement_flags) || !read_json(fmt.tprintf("analysis/units/%d-definitions.json",era),&a.sprites) {return a,false}
    if len(a.movement_masks)!=64 || len(a.movement_flags)!=64 {return a,false}
    if len(a.rules)!=110 || len(a.sprites)!=127 {return a,false}
	unitdata,unitdata_err:=os.read_entire_file(fmt.tprintf("%s/Rez/unitdata.dat",data_dir),context.allocator)
	if unitdata_err!=nil || len(unitdata)!=5694+254 {delete(unitdata);fmt.eprintln("Invalid unitdata.dat; cannot initialize native construction rates.");return a,false}
	for &rule,kind in a.rules {
        rule.selection_w=int(u16le(unitdata,2886+kind*4))
        rule.selection_h=int(u16le(unitdata,2888+kind*4))
		// 004c4ba0 translates these indices into sight-stencil callbacks at
		// 008c1e28. The separate byte at 3326 is used for attack range.
		rule.vision_range=int(u32le(unitdata,1236+kind*4))
		rule.acquire_computer=int(unitdata[3436+kind])
		rule.acquire_human=int(unitdata[3546+kind])
		rule.target_priority=int(unitdata[3876+kind])
		rule.target_mask=int(unitdata[5144+kind])
        rule.context_action=int(unitdata[4866+kind])
		rule.construction_rate=max(1,int(unitdata[2006+kind]))
		rule.initial_mana=int(unitdata[1896+kind])
		rule.gold_cost=int(unitdata[0x844+kind])*10
		rule.lumber_cost=int(unitdata[0x8b2+kind])*10
		rule.oil_cost=int(unitdata[0x920+kind])*10
		rule.damage_upgrade_eligible=unitdata[4206+kind]!=0
		rule.armor_upgrade_eligible=unitdata[4316+kind]!=0
	}
	script_err: os.Error
	a.script,script_err=os.read_entire_file(fmt.tprintf("%s/Rez/script.bin",data_dir),context.allocator)
	if script_err!=nil {delete(unitdata);return a,false}
	profile_ok: bool
	a.ai_spatial_profile,profile_ok=native_ai_spatial_profile_from_data(unitdata[:5694],a.script)
	if !profile_ok {delete(unitdata);fmt.eprintln("Could not initialize native AI territory weights from unitdata.dat and script.bin.");return a,false}
	delete(unitdata)
	upgrade_data,upgrade_data_err:=os.read_entire_file(fmt.tprintf("%s/Rez/upgrades.dat",data_dir),context.allocator)
	if upgrade_data_err!=nil || len(upgrade_data)!=780 {delete(upgrade_data);fmt.eprintln("Invalid upgrades.dat; cannot initialize native research rules.");return a,false}
	a.upgrades=make([]Upgrade_Rule,52)
	for &upgrade,index in a.upgrades {
		upgrade={
			duration=int(upgrade_data[index]),
			gold_cost=int(u16le(upgrade_data,52+index*2)),
			lumber_cost=int(u16le(upgrade_data,156+index*2)),
			oil_cost=int(u16le(upgrade_data,260+index*2)),
			icon=int(u16le(upgrade_data,364+index*2)),
			effect_group=int(u16le(upgrade_data,468+index*2)),
			completion_mask=u32le(upgrade_data,572+index*4),
		}
	}
	delete(upgrade_data)
    ok:bool
    if renderer==nil {return a,true}
    a.classic,ok=load_unit_atlas(renderer,era,"classic");if !ok {return a,false}
    a.hd,ok=load_unit_atlas(renderer,era,"hd");if !ok {return a,false}
    for frame in 0..<16 {
        key:=fmt.tprintf("art/unit/other/boom.grp/%d",frame)
        if _,exists:=a.classic.metadata.frames[key];!exists {fmt.eprintln("Missing classic effect frame:",key);return a,false}
        if _,exists:=a.hd.metadata.frames[key];!exists {fmt.eprintln("Missing HD effect frame:",key);return a,false}
    }
    return a,true
}
// PUD UDTA flag 0 carries the legacy 5,694-byte unitdata payload. The offsets
// below are descriptor-backed fields shared with the installed unitdata table.
apply_map_unit_overrides :: proc(assets: ^Unit_Assets, data: []u8) -> bool {
    if len(data)==0 {return true}
    if len(data)!=5694 || len(assets.rules)<110 {return false}
    for kind in 0..<110 {
        rule:=&assets.rules[kind]
        rule.max_hp=int(u16le(data,1676+kind*2))
        rule.initial_mana=int(data[1896+kind])
        rule.construction_rate=max(1,int(data[2006+kind]))
        rule.gold_cost=int(data[0x844+kind])*10
        rule.lumber_cost=int(data[0x8b2+kind])*10
        rule.oil_cost=int(data[0x920+kind])*10
        rule.footprint_w=int(u16le(data,2446+kind*4))
        rule.footprint_h=int(u16le(data,2448+kind*4))
        rule.selection_w=int(u16le(data,2886+kind*4))
        rule.selection_h=int(u16le(data,2888+kind*4))
        rule.armor=int(data[3656+kind])
        rule.basic_damage=int(data[3986+kind])
        rule.piercing_damage=int(data[4096+kind])
        rule.movement_class=int(data[4536+kind])
        rule.weapon_type=int(data[4426+kind])
        rule.sight_range=int(data[3326+kind])
        rule.acquire_computer=int(data[3436+kind])
        rule.acquire_human=int(data[3546+kind])
        rule.target_priority=int(data[3876+kind])
        rule.target_mask=int(data[5144+kind])
        rule.context_action=int(data[4866+kind])
        rule.vision_range=int(u32le(data,1236+kind*4))
        rule.flags=u32le(data,5254+kind*4)
        rule.damage_upgrade_eligible=data[4206+kind]!=0
        rule.armor_upgrade_eligible=data[4316+kind]!=0
    }
    return true
}

// PUD UGRD flag 0 carries the descriptor-backed 780-byte upgrades table.
// Each map record replaces the corresponding installed research rule.
apply_map_upgrade_overrides :: proc(assets: ^Unit_Assets, data: []u8) -> bool {
	if len(data)==0 {return true}
	if len(data)!=780 || len(assets.upgrades)!=52 {return false}
	for &upgrade,index in assets.upgrades {
		upgrade={
			duration=int(data[index]),
			gold_cost=int(u16le(data,52+index*2)),
			lumber_cost=int(u16le(data,156+index*2)),
			oil_cost=int(u16le(data,260+index*2)),
			icon=int(u16le(data,364+index*2)),
			effect_group=int(u16le(data,468+index*2)),
			completion_mask=u32le(data,572+index*4),
		}
	}
	return true
}
// Supplemental native sprite IDs reuse gameplay rules for placement and
// rendering properties. Their own GRPs and script entries remain active.
unit_base_kind :: proc(kind: u8) -> u8 {
    switch kind {
    case 110,112,114: return 2
    case 111,113,115: return 3
    case 117: return 72
    case 118: return 73
    case 119: return 86
    case 120: return 87
    case 121: return 84
    case 122: return 85
    case 123: return 78
    case 124: return 79
    case 125: return 103
    case 126: return 104
    case: return kind
    }
}

unit_footprint :: proc(a: ^Unit_Assets,kind: u8) -> (int,int) {
    base:=unit_base_kind(kind)
    if int(base)<len(a.rules) {rule:=a.rules[base];return max(1,rule.footprint_w),max(1,rule.footprint_h)}
    return 1,1
}
initialize_unit_motion :: proc(a: ^Unit_Assets,u: Placed_Unit) -> Native_Motion {
    w,h:=unit_footprint(a,u.kind)
    m:=Native_Motion{x=i16(int(u.x)*32+w*16),y=i16(int(u.y)*32+h*16),direction=4}
    base:=unit_base_kind(u.kind)
    if int(base)<len(a.rules) && a.rules[base].flags&0x20!=0 {m.direction=0}
    if !native_motion_start(a.script,&m,u.kind,2) {m.wait=0}
    return m
}
native_draw_y_key :: proc(motion: Native_Motion) -> int { return int(u16(motion.y)) }

unit_has_native_shadow :: proc(a: ^Unit_Assets,kind: u8) -> bool {
    base:=unit_base_kind(kind)
    if int(base)>=len(a.rules) {return false}
    movement_class:=a.rules[base].movement_class
    // 004edb10 copies 008c1ac0[movement_class] to the entity render flags;
    // 004ef770 draws shadow.grp frame 2 when bit 0x04 is set.
    return movement_class>=0 && movement_class<len(a.movement_flags) && a.movement_flags[movement_class]&4!=0
}

// Map loading inserts later units before earlier units at the same Y through
// 004f0bc0. Seed that order once, then retain it when per-frame keys tie.
initialize_native_draw_order :: proc(order: []int,motions: []Native_Motion) -> int {
	count:=0
	for unit in 0..<min(len(order),len(motions)) {
		key:=native_draw_y_key(motions[unit])
		insert_at:=count
		for i in 0..<count {
			if key<=native_draw_y_key(motions[order[i]]) {insert_at=i;break}
		}
		for i:=count;i>insert_at;i-=1 {order[i]=order[i-1]}
		order[insert_at]=unit
		count+=1
	}
	return count
}

// 004f0c40's per-frame adjacent swaps use the unit's signed-coordinate word
// as an unsigned Y key and preserve the original first-list boundary behavior.
resort_native_draw_order :: proc(order: []int,count: int,motions: []Native_Motion) {
	for i in 1..<count {
		j:=i
		for j>0 && native_draw_y_key(motions[order[j]])<native_draw_y_key(motions[order[j-1]]) {
			order[j],order[j-1]=order[j-1],order[j]
			if j<=2 {break}
			j-=1
		}
	}
}

compact_native_draw_order :: proc(order: []int,count: int,alive: []bool) -> int {
	live_count:=0
	for i in 0..<count {
		unit:=order[i]
		if unit>=0 && unit<len(alive) && alive[unit] {order[live_count]=unit;live_count+=1}
	}
	return live_count
}

draw_unit :: proc(r: ^sdl.Renderer,a: ^Unit_Assets,u: Placed_Unit,m: Native_Motion,hd: bool,cam_x,cam_y,zoom: f32,construction_frame_offset: int=0) -> bool {
	if unit_is_start_location_marker(u.kind) {return false}
    if int(u.kind)>=len(a.sprites) || a.sprites[u.kind].sprite=="" {return false}
    sprite:=a.sprites[u.kind]
    index:=int(m.frame)+construction_frame_offset
    base:=unit_base_kind(u.kind)
    if sprite.frames>4 && int(base)<len(a.rules) && a.rules[base].flags&0x20==0 {index+=int(DIRECTION_FRAME[m.direction])}
    if index>=sprite.frames {return false}
    key:=fmt.tprintf("%s/%d",sprite.sprite,index)
    atlas:=&a.hd if hd else &a.classic
    frame,ok:=atlas.metadata.frames[key]
    use_hd:=hd && ok
    if !ok && hd {atlas=&a.classic;frame,ok=atlas.metadata.frames[key];use_hd=false}
    if !ok {return false}
    texture:=atlas.texture
    if !use_hd {texture=classic_texture_for_owner(atlas,u.owner)}
    if texture==nil {return false}
    scale:=zoom/32
    offset:=frame.offset_x
    flip:=sdl.FlipMode.NONE
    if m.direction>4 {offset=-offset-frame.width;flip=.HORIZONTAL}
    src:=sdl.FRect{f32(frame.frame.x),f32(frame.frame.y),f32(frame.frame.w),f32(frame.frame.h)}
    dst:=sdl.FRect{(f32(m.x)/32-cam_x)*zoom+offset*scale,(f32(m.y)/32-cam_y)*zoom+frame.offset_y*scale,frame.width*scale,frame.height*scale}
    if unit_has_native_shadow(a,u.kind) {
        shadow_key:="art/unit/other/shadow.grp/2"
        shadow_frame,shadow_ok:=atlas.metadata.frames[shadow_key]
        shadow_atlas:=atlas
        if !shadow_ok && hd {shadow_atlas=&a.classic;shadow_frame,shadow_ok=shadow_atlas.metadata.frames[shadow_key]}
        if shadow_ok {
            shadow_texture:=shadow_atlas.texture
            if shadow_atlas==&a.classic {shadow_texture=classic_texture_for_owner(shadow_atlas,0)}
            if shadow_texture!=nil {
                shadow_src:=sdl.FRect{f32(shadow_frame.frame.x),f32(shadow_frame.frame.y),f32(shadow_frame.frame.w),f32(shadow_frame.frame.h)}
                shadow_dst:=sdl.FRect{(f32(m.x)/32-cam_x)*zoom+shadow_frame.offset_x*scale,(f32(m.y)/32-cam_y)*zoom+(42+shadow_frame.offset_y)*scale,shadow_frame.width*scale,shadow_frame.height*scale}
                _=sdl.RenderTexture(r,shadow_texture,&shadow_src,&shadow_dst)
            }
        }
    }
    drawn:=sdl.RenderTextureRotated(r,texture,&src,&dst,0,nil,flip)
    if drawn && use_hd && a.hd.team_texture!=nil {
        color:=native_player_color(u.owner)
        _=sdl.SetTextureColorMod(a.hd.team_texture,color.r,color.g,color.b)
        drawn=sdl.RenderTextureRotated(r,a.hd.team_texture,&src,&dst,0,nil,flip) && drawn
    }
    return drawn
}

draw_death_effect :: proc(r: ^sdl.Renderer,a: ^Unit_Assets,effect: Death_Effect,hd: bool,cam_x,cam_y,zoom: f32) -> bool {
    if !effect.active {return false}
    if int(effect.kind)>=len(PROJECTILE_GROUP_NAME) {return false}
    key:=fmt.tprintf("art/unit/other/%s.grp/%d",PROJECTILE_GROUP_NAME[effect.kind],effect.motion.frame)
    atlas:=&a.hd if hd else &a.classic
    frame,ok:=atlas.metadata.frames[key]
    if !ok && hd {atlas=&a.classic;frame,ok=atlas.metadata.frames[key]}
    if !ok {return false}
    scale:=zoom/32
    src:=sdl.FRect{f32(frame.frame.x),f32(frame.frame.y),f32(frame.frame.w),f32(frame.frame.h)}
    dst:=sdl.FRect{(f32(effect.motion.x)/32-cam_x)*zoom+frame.offset_x*scale,
        (f32(effect.motion.y)/32-cam_y)*zoom+frame.offset_y*scale,frame.width*scale,frame.height*scale}
    texture:=atlas.texture
    if !hd {texture=classic_texture_for_owner(atlas,0)}
    return sdl.RenderTexture(r,texture,&src,&dst)
}

projectile_visual_frame_index :: proc(weapon_type: int,frame,direction: u8) -> int {
    if weapon_type<0 || weapon_type>=len(PROJECTILE_GROUP_NAME) || direction>=len(DIRECTION_FRAME) {return -1}
    frame_index:=int(frame)
    if PROJECTILE_GROUP_NAME[weapon_type]!="ltfire" {frame_index+=int(DIRECTION_FRAME[direction])}
    return frame_index
}

draw_projectile :: proc(r: ^sdl.Renderer,a: ^Unit_Assets,shot: Projectile,hd: bool,cam_x,cam_y,zoom: f32) -> bool {
    if shot.weapon_type<0 || shot.weapon_type>=len(PROJECTILE_GROUP_NAME) || shot.visual.direction>=8 {return false}
    frame_index:=projectile_visual_frame_index(shot.weapon_type,shot.visual.frame,shot.visual.direction)
    if frame_index<0 {return false}
    key:=fmt.tprintf("art/unit/other/%s.grp/%d",PROJECTILE_GROUP_NAME[shot.weapon_type],frame_index)
    atlas:=&a.hd if hd else &a.classic
    frame,ok:=atlas.metadata.frames[key]
    if !ok && hd {atlas=&a.classic;frame,ok=atlas.metadata.frames[key]}
    if !ok {return false}
    scale:=zoom/32
    directional:=PROJECTILE_GROUP_NAME[shot.weapon_type]!="ltfire"
    flip:=sdl.FlipMode.HORIZONTAL if directional && shot.visual.direction>4 else sdl.FlipMode.NONE
    offset:=frame.offset_x
    if directional && shot.visual.direction>4 {offset=-offset-frame.width}
    src:=sdl.FRect{f32(frame.frame.x),f32(frame.frame.y),f32(frame.frame.w),f32(frame.frame.h)}
    dst:=sdl.FRect{(f32(shot.x)/32-cam_x)*zoom+offset*scale,
        (f32(shot.y)/32-cam_y)*zoom+frame.offset_y*scale,frame.width*scale,frame.height*scale}
    texture:=atlas.texture
    if !hd {texture=classic_texture_for_owner(atlas,0)}
    return sdl.RenderTextureRotated(r,texture,&src,&dst,0,nil,flip)
}
