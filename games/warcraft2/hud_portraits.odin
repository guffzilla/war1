package warcraft2

import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"

// First u16 of each 16-byte unit UI descriptor at 008c6308. Both
// 004e8160 and 0052e940 use this field for selection-panel unit icons.
NATIVE_HUD_UNIT_ICONS :: [110]u16{
    2,3,0,1,16,17,8,9,4,5,14,15,10,11,12,13,0,1,6,7,
    187,189,191,194,193,190,18,19,20,21,22,23,24,25,0,192,0,0,
    26,27,28,29,30,31,195,111,188,186,0,36,32,33,34,35,0,114,
    37,115,38,39,42,43,62,63,60,61,56,57,58,59,72,73,48,49,
    40,41,44,45,52,53,64,65,46,47,50,51,54,55,66,67,70,71,
    74,79,0,0,75,77,76,78,81,80,82,92,93,0,0,0,0,0,
}

Hud_Portrait_Atlas :: struct {
    texture, mask: ^sdl.Texture,
    faces, masks: Frontend_Sprite_Metadata,
}

hud_portrait_atlas_load :: proc(renderer: ^sdl.Renderer, data_dir: string, hd: bool) -> Hud_Portrait_Atlas {
    atlas: Hud_Portrait_Atlas
    mode := "hd" if hd else "classic"
    base := fmt.tprintf("%s/Art/%s/HUD/Portrait", data_dir, mode)
    if !read_json(fmt.tprintf("%s-face.json", base), &atlas.faces) || !read_json(fmt.tprintf("%s-mask.json", base), &atlas.masks) {
        hud_portrait_atlas_destroy(&atlas)
        return {}
    }
    face_path, _ := strings.clone_to_cstring(fmt.tprintf("%s-face.png", base), context.temp_allocator)
    mask_path, _ := strings.clone_to_cstring(fmt.tprintf("%s-mask.png", base), context.temp_allocator)
    atlas.texture = img.LoadTexture(renderer, face_path)
    atlas.mask = img.LoadTexture(renderer, mask_path)
    if atlas.texture == nil || atlas.mask == nil {
        fmt.eprintln("Could not load selection icon atlas:", mode)
        hud_portrait_atlas_destroy(&atlas)
        return {}
    }
    _ = sdl.SetTextureScaleMode(atlas.texture, .LINEAR if hd else .NEAREST)
    _ = sdl.SetTextureScaleMode(atlas.mask, .LINEAR if hd else .NEAREST)
    // The mask is opaque grayscale: black contributes no team color.
    // Add it to the face's black team-color regions instead of alpha-covering
    // the face with the mask's opaque black background.
    _ = sdl.SetTextureBlendMode(atlas.mask, sdl.BLENDMODE_ADD)
    return atlas
}

hud_portrait_atlas_destroy :: proc(atlas: ^Hud_Portrait_Atlas) {
    if atlas.texture != nil { sdl.DestroyTexture(atlas.texture) }
    if atlas.mask != nil { sdl.DestroyTexture(atlas.mask) }
    delete(atlas.faces.frames)
    delete(atlas.masks.frames)
    atlas^ = {}
}

hud_unit_icon_draw :: proc(renderer: ^sdl.Renderer, hud: ^Game_Hud, kind, owner: u8, era: int, hd: bool, x,y,width: f32) -> bool {
    if int(kind) >= len(NATIVE_HUD_UNIT_ICONS) { return false }
    icons := NATIVE_HUD_UNIT_ICONS
    return hud_icon_draw(renderer, hud, icons[kind], owner, era, hd, x,y,width)
}

hud_icon_draw :: proc(renderer: ^sdl.Renderer, hud: ^Game_Hud, icon: u16, owner: u8, era: int, hd: bool, x,y,width: f32) -> bool {
    if era < 0 || era >= 4 { return false }
    prefixes := [4]string{"forest", "ice", "swamp", "xswamp"}
    key := fmt.tprintf("%s_%d", prefixes[era], icon)
    mask_key := fmt.tprintf("%s_team", key)
    preferred := 1 if hd else 0
    for pass in 0..<2 {
        index := preferred if pass == 0 else 0
        atlas := &hud.portraits[index]
        if atlas.texture == nil { continue }
        face, found := atlas.faces.frames[key]
        mask, mask_found := atlas.masks.frames[mask_key]
        if !found || face.frame.w <= 0 || face.frame.h <= 0 { continue }
        source := sdl.FRect{f32(face.frame.x), f32(face.frame.y), f32(face.frame.w), f32(face.frame.h)}
        mask_source := sdl.FRect{f32(mask.frame.x), f32(mask.frame.y), f32(mask.frame.w), f32(mask.frame.h)}
        if hud.preferences.portrait_cropped {
            side:=min(source.w,source.h);source.x+=(source.w-side)/2;source.y+=(source.h-side)/2;source.w,source.h=side,side
            mask_side:=min(mask_source.w,mask_source.h);mask_source.x+=(mask_source.w-mask_side)/2;mask_source.y+=(mask_source.h-mask_side)/2;mask_source.w,mask_source.h=mask_side,mask_side
        }
        destination := sdl.FRect{x, y, width, width*source.h/source.w}
        _ = sdl.RenderTexture(renderer, atlas.texture, &source, &destination)
        if mask_found {
            color := native_player_color(owner)
            _ = sdl.SetTextureColorMod(atlas.mask, color.r, color.g, color.b)
            _ = sdl.RenderTexture(renderer, atlas.mask, &mask_source, &destination)
        }
        return true
    }
    return false
}

// 0052e940 uses integer percentages: red below 50, yellow below 75,
// green from 75 upward. Colors use the viewer's existing HUD palette.
hud_health_color :: proc(hp, max_hp: int) -> Player_Color {
    percentage := i64(clamp(hp, 0, max(max_hp,1)))*100/i64(max(max_hp,1))
    if percentage >= 75 { return {86,198,91} }
    if percentage >= 50 { return {238,199,70} }
    return {214,65,53}
}

verify_hud_health_bands :: proc() -> bool {
    cases := [8][3]int{{0,60,0},{29,60,0},{30,60,1},{44,60,1},{45,60,2},{60,60,2},{74,100,1},{75,100,2}}
    colors := [3]Player_Color{{214,65,53},{238,199,70},{86,198,91}}
    for test in cases {
        if hud_health_color(test[0],test[1]) != colors[test[2]] {fmt.eprintln("HUD health band mismatch:",test);return false}
    }
    fmt.println("Selection health colors match native integer 50% and 75% thresholds.")
    return true
}
