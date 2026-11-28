package warcraft1

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"
import img "vendor:sdl3/image"

// Warcraft II owner order, with medium charcoal replacing black for visibility.
PLAYER_TEAM_COLORS :: [8][3]u8{{164,0,0},{12,72,204},{44,180,148},{152,72,176},{248,140,20},{128,128,144},{224,224,224},{252,252,72}}
graphics_team_index :: proc(team: u8,force_player: bool=false) -> int {
 if team>=8 {return -1}
 if force_player || net_session_active || online_enabled && online_loaded {return int(team)}
 if team==native_neutral_owner() {return -1}
 if custom_game_active {return int(team)}
 race:=team_race(team)
 if !friendly(team) && race==campaign_race {race=1-race}
 return 1 if race==0 else 0
}
graphics_classic_team_key :: proc(key: string) -> bool {
 return strings.has_prefix(key,"human/") || strings.has_prefix(key,"orc/") || strings.has_prefix(key,"lothar.grp/") || strings.has_prefix(key,"wounded.grp/") || strings.has_prefix(key,"oskel.grp/")
}
graphics_destroy_team_data :: proc(a: ^Sprite_Atlas) {
 if a.team_texture!=nil {sdl.DestroyTexture(a.team_texture);a.team_texture=nil}
 free_sprite_records(&a.team_records)
 for &texture in a.owner_textures {if texture!=nil {sdl.DestroyTexture(texture);texture=nil}}
 for &palette in a.owner_palettes {if palette!=nil {sdl.DestroyPalette(palette);palette=nil}}
}
graphics_load_team_mask :: proc(r: ^sdl.Renderer,a: ^Sprite_Atlas,image_path,metadata_path: string) {
 mask_image,mask_metadata: string
 if strings.has_suffix(image_path,"_sprites.png") {
  mask_image=fmt.tprintf("%s_masks.png",image_path[:len(image_path)-len("_sprites.png")])
  mask_metadata=fmt.tprintf("%s_masks.json",metadata_path[:len(metadata_path)-len("_sprites.json")])
 } else if strings.has_suffix(image_path,"Portrait-face.png") {
  mask_image=fmt.tprintf("%sPortrait-mask.png",image_path[:len(image_path)-len("Portrait-face.png")])
  mask_metadata=fmt.tprintf("%sPortrait-mask.json",metadata_path[:len(metadata_path)-len("Portrait-face.json")])
 } else {return}
 if !os.is_file(mask_image) || !os.is_file(mask_metadata) {return}
 bytes,err:=os.read_entire_file(mask_metadata,context.allocator);if err!=nil {return};defer delete(bytes)
 metadata: Sprite_Metadata
 if json.unmarshal(bytes,&metadata)!=nil {free_sprite_records(&metadata.frames);return}
 path,_:=strings.clone_to_cstring(mask_image,context.temp_allocator)
 source:=img.Load(path);if source==nil {free_sprite_records(&metadata.frames);return};defer sdl.DestroySurface(source)
 surface:=sdl.ConvertSurface(source,.RGBA32)
 if surface==nil {free_sprite_records(&metadata.frames);return};defer sdl.DestroySurface(surface)
 // The authored masks are luminance images with an opaque black background.
 // Zero means no team color; every other value is a shaded team-color pixel.
 pixels:=cast([^]u8)surface.pixels
 for y in 0..<int(surface.h) {
  row:=cast([^]sdl.Color)(&pixels[int(surface.pitch)*y])
  for x in 0..<int(surface.w) {row[x].a=0 if row[x].r==0 else 255}
 }
 a.team_texture=sdl.CreateTextureFromSurface(r,surface)
 if a.team_texture==nil {free_sprite_records(&metadata.frames);return}
 a.team_records=metadata.frames
 _=sdl.SetTextureBlendMode(a.team_texture,sdl.BLENDMODE_BLEND)
 _=sdl.SetTextureScaleMode(a.team_texture,.NEAREST if strings.contains(image_path,"/classic/") else .LINEAR)
}
graphics_classic_team_shade :: proc(index: int,color: [3]u8) -> sdl.Color {
 shades:=[8]f32{0.18,0.26,0.36,0.48,0.60,0.72,0.88,1}
 amount:=shades[clamp(index,0,7)]
 return {u8(f32(color[0])*amount),u8(f32(color[1])*amount),u8(f32(color[2])*amount),255}
}
graphics_create_owner_textures :: proc(r: ^sdl.Renderer,a: ^Sprite_Atlas,surface: ^sdl.Surface) -> bool {
 source:=sdl.GetSurfacePalette(surface)
 if source==nil || source.ncolors!=256 {return false}
 team_colors:=PLAYER_TEAM_COLORS
 for owner in 0..<8 {
  palette:=sdl.CreatePalette(256);if palette==nil {graphics_destroy_team_data(a);return false}
  a.owner_palettes[owner]=palette
  colors:[256]sdl.Color;copy(colors[:],source.colors[:256]);colors[0].a=0
  for shade in 0..<8 {
   color:=graphics_classic_team_shade(shade,team_colors[owner])
   colors[176+shade]=color;colors[200+shade]=color
  }
  _=sdl.SetPaletteColors(palette,&colors[0],0,256)
  texture:=sdl.CreateTexture(r,.INDEX8,.STATIC,surface.w,surface.h)
  if texture==nil {graphics_destroy_team_data(a);return false}
  a.owner_textures[owner]=texture
  if !sdl.UpdateTexture(texture,nil,surface.pixels,surface.pitch) || !sdl.SetTexturePalette(texture,palette) {graphics_destroy_team_data(a);return false}
  _=sdl.SetTextureBlendMode(texture,sdl.BLENDMODE_BLEND);_=sdl.SetTextureScaleMode(texture,.NEAREST)
 }
 return true
}
// Both atlases can trim a sprite differently. Align their source-canvas
// offsets, including mirrored frames, rather than stretching the mask to fit.
graphics_team_mask_destination :: proc(base,mask: Sprite_Record,dst: sdl.FRect,flip: sdl.FlipMode) -> sdl.FRect {
 sx,sy:=dst.w/f32(max(1,base.frame.w)),dst.h/f32(max(1,base.frame.h))
 bx,mx:=base.spriteSourceSize.x,mask.spriteSourceSize.x
 by,my:=base.spriteSourceSize.y,mask.spriteSourceSize.y
 if flip==.HORIZONTAL {bx=base.sourceSize.w-bx-base.frame.w;mx=mask.sourceSize.w-mx-mask.frame.w}
 if flip==.VERTICAL {by=base.sourceSize.h-by-base.frame.h;my=mask.sourceSize.h-my-mask.frame.h}
 return {dst.x+f32(mx-bx)*sx,dst.y+f32(my-by)*sy,f32(mask.frame.w)*sx,f32(mask.frame.h)*sy}
}
graphics_draw_team_sprite :: proc(r: ^sdl.Renderer,a: Sprite_Atlas,key: string,team: u8,dst: sdl.FRect,flip: sdl.FlipMode=.NONE,force_player: bool=false) {
 frame,ok:=a.frames[key];if !ok || a.texture==nil {return}
 color:=graphics_team_index(team,force_player);texture:=a.texture
 if color>=0 && a.owner_textures[color]!=nil && graphics_classic_team_key(key) {texture=a.owner_textures[color]}
 target:=dst;_=sdl.RenderTextureRotated(r,texture,&frame,&target,0,nil,flip)
 if color<0 || a.team_texture==nil {return}
 mask,found:=a.team_records[fmt.tprintf("%s_team",key)];if !found {return}
 colors:=PLAYER_TEAM_COLORS;rgb:=colors[color];_=sdl.SetTextureColorMod(a.team_texture,rgb[0],rgb[1],rgb[2])
 src:=sdl.FRect{f32(mask.frame.x),f32(mask.frame.y),f32(mask.frame.w),f32(mask.frame.h)}
 target=graphics_team_mask_destination(a.records[key],mask,dst,flip)
 _=sdl.RenderTextureRotated(r,a.team_texture,&src,&target,0,nil,flip)
}
