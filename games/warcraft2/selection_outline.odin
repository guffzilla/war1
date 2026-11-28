package warcraft2

import sdl "vendor:sdl3"

Selection_Outline :: struct {left,top,right,bottom:int}

// 004efec0 uses the separate pixel extents at 00917c88 (unitdata +2886),
// not the movement footprint at 00917ad0. Native motion is top-left based;
// Arena already includes the footprint*16 offset in its motion center.
unit_selection_outline :: proc(assets:^Unit_Assets,kind:u8,motion:Native_Motion) -> Selection_Outline {
    base:=unit_base_kind(kind)
    w,h:=unit_footprint(assets,kind)
    w,h=w*32-1,h*32-1
    if int(base)<len(assets.rules) {
        rule:=assets.rules[base]
        w,h=rule.selection_w,rule.selection_h
    }
    left,top:=int(motion.x)-w/2-1,int(motion.y)-h/2-1
    return {left,top,left+w,top+h}
}

// 004f0d10 and target feedback 004dcdd0 use these palette indices.
// Indices 249..251 are identical in all four installed terrain palettes.
selection_outline_palette_index :: proc(owner,local:int,relationship:u8) -> u8 {
    if owner==local {return 250}
    return 251 if relationship!=0 else 249
}

selection_outline_color :: proc(index:u8) -> sdl.Color {
    switch index {
    case 249:return {252,0,0,255}
    case 250:return {0,252,0,255}
    case: return {252,252,0,255}
    }
}

selection_outline_relationship :: proc(world:^Pud,rows:[16][8]u8,owner,local:int,online:bool) -> u8 {
    // Reserved/neutral slots retain the native secondary row's default 1.
    if owner<0 || owner>=8 || local<0 || local>=8 {return 1}
    if online && world.arena_teams_configured {return 1 if world.arena_teams[owner]==world.arena_teams[local] else 0}
    return rows[local][owner]
}

draw_selection_outline :: proc(renderer:^sdl.Renderer,assets:^Unit_Assets,kind:u8,motion:Native_Motion,color:sdl.Color,cam_x,cam_y,zoom:f32) {
    box:=unit_selection_outline(assets,kind,motion)
    scale:=zoom/32
    x1,y1:=(f32(box.left)-cam_x*32)*scale,(f32(box.top)-cam_y*32)*scale
    x2,y2:=(f32(box.right)-cam_x*32)*scale,(f32(box.bottom)-cam_y*32)*scale
    _=sdl.SetRenderDrawColor(renderer,color.r,color.g,color.b,color.a)
    // Preserve both original endpoints. SDL_RenderRect subtracts a pixel from
    // its right/bottom dimensions, which shifts the edge at fractional zoom.
    _=sdl.RenderLine(renderer,x1,y1,x2,y1)
    _=sdl.RenderLine(renderer,x2,y1,x2,y2)
    _=sdl.RenderLine(renderer,x2,y2,x1,y2)
    _=sdl.RenderLine(renderer,x1,y2,x1,y1)
}
