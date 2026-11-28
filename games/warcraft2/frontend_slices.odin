package warcraft2

import sdl "vendor:sdl3"

frontend_draw_nine_slice :: proc(renderer:^sdl.Renderer,atlas:Frontend_Sprite_Atlas,key:string,dest:sdl.FRect,source_border,border:f32) {
    source,ok:=atlas.frames[key];if !ok || atlas.texture==nil {return}
    b:=min(border,min(dest.w,dest.h)/2)
    sx:=[4]f32{source.x,source.x+source_border,source.x+source.w-source_border,source.x+source.w}
    sy:=[4]f32{source.y,source.y+source_border,source.y+source.h-source_border,source.y+source.h}
    dx:=[4]f32{dest.x,dest.x+b,dest.x+dest.w-b,dest.x+dest.w}
    dy:=[4]f32{dest.y,dest.y+b,dest.y+dest.h-b,dest.y+dest.h}
    for y in 0..<3 {for x in 0..<3 {
        src:=sdl.FRect{sx[x],sy[y],sx[x+1]-sx[x],sy[y+1]-sy[y]}
        dst:=sdl.FRect{dx[x],dy[y],dx[x+1]-dx[x],dy[y+1]-dy[y]}
        _=sdl.RenderTexture(renderer,atlas.texture,&src,&dst)
    }}
}

// Frontend settings reuse the same draft and navigation model, with the
// parchment presentation and smaller typography observed at 06:00–08:40.
game_menu_transform_rect :: proc(menu:^Game_Menu,r:sdl.FRect) -> sdl.FRect {
    if !menu.transform_scroll {return r}
    p:=GAME_MENU_PANEL
    return {184+(r.x-p.x-50.667)*0.66,60+(r.y-p.y-80)*0.66,r.w*0.66,r.h*0.66}
}
game_menu_draw_sprite :: proc(renderer:^sdl.Renderer,menu:^Game_Menu,atlas:Frontend_Sprite_Atlas,key:string,x,y,w,h:f32) {
    r:=game_menu_transform_rect(menu,{x,y,w,h});frontend_draw_sprite(renderer,atlas,key,r.x,r.y,r.w,r.h)
}
game_menu_fill :: proc(renderer:^sdl.Renderer,menu:^Game_Menu,x,y,w,h:f32,red,green,blue,alpha:u8) {
    r:=game_menu_transform_rect(menu,{x,y,w,h});hud_fill(renderer,r.x,r.y,r.w,r.h,red,green,blue,alpha)
}
