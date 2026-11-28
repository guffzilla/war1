package warcraft1

import "core:fmt"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"
import sdlimg "vendor:sdl3/image"

// Presentation preference only. Never enters gameplay saves, snapshots,
// commands or simulation hashes.
graphics_classic: bool
qwerty_hotkeys: bool
classic_world: Sprite_Atlas
classic_world_era: string
classic_portraits,classic_widgets: Sprite_Atlas
classic_faction_hud: [2]Sprite_Atlas
classic_terrain_frames: [dynamic]sdl.FRect
classic_terrain_texture: ^sdl.Texture

set_graphics_classic :: proc(value: bool) {
 if graphics_classic==value {return}
 if value && game_renderer!=nil && !graphics_load_classic(game_renderer) {
  campaign_error="The installed classic graphics could not be loaded."
  if game_started {message(campaign_error)}
  return
 }
 graphics_classic=value
 save_preferences()
}

graphics_load_classic :: proc(r: ^sdl.Renderer) -> bool {
 if classic_widgets.texture==nil {
  classic_widgets=load_sprite_atlas(r,fmt.tprintf("%sskins/Classic_HUD_Widgets.png",DATA_DIR),fmt.tprintf("%sskins/Classic_HUD_Widgets.json",DATA_DIR),"f5")
  classic_portraits=load_sprite_atlas(r,fmt.tprintf("%sclassic/Portrait-face.png",DATA_DIR),fmt.tprintf("%sclassic/Portrait-face.json",DATA_DIR),"forest_0")
  for name,i in ([2]string{"Human","Orc"}) {
   classic_faction_hud[i]=load_sprite_atlas(r,fmt.tprintf("%sclassic/%s.png",DATA_DIR,name),fmt.tprintf("%sclassic/%s.json",DATA_DIR,name),"TopLeft")
  }
  _=sdl.SetTextureScaleMode(classic_widgets.texture,.NEAREST)
  _=sdl.SetTextureScaleMode(classic_portraits.texture,.NEAREST)
  for atlas in classic_faction_hud {_=sdl.SetTextureScaleMode(atlas.texture,.NEAREST)}
 }
 era:=current_scenario.era
 if era=="" {era="forest"}
 if classic_world.texture==nil || classic_world_era!=era {
  filename:="dungeon" if era=="dung" else era
  prefix:="Dung" if era=="dung" else "Swamp" if era=="swamp" else "Forest"
  source:=load_sprite_atlas(r,fmt.tprintf("%shd/classic/classic_%s.png",DATA_DIR,filename),fmt.tprintf("%shd/classic/classic_%s.json",DATA_DIR,filename),fmt.tprintf("%s/%s_0",prefix,era))
  if source.texture==nil || len(source.frames)==0 {destroy_sprite_atlas(&source);return false}
  // Build aliases matching the HD group names; the original 00513a20 resolves
  // classic art/unit groups through /indexed_ and /indexed_r_ atlas entries.
  // The palette PNG intentionally has no alpha: index zero is transparent
  // for GRP sprites, but must stay opaque for black terrain/shroud cells.
  image_path,_:=strings.clone_to_cstring(fmt.tprintf("%shd/classic/classic_%s.png",DATA_DIR,filename),context.temp_allocator)
  surface:=sdlimg.Load(image_path)
  if surface==nil {destroy_sprite_atlas(&source);return false}
  defer sdl.DestroySurface(surface)
  _=sdl.SetSurfaceColorKey(surface,true,0)
  sprite_texture:=sdl.CreateTextureFromSurface(r,surface)
  if sprite_texture==nil {destroy_sprite_atlas(&source);return false}
  _=sdl.SetTextureBlendMode(sprite_texture,sdl.BLENDMODE_BLEND)
  next:=Sprite_Atlas{texture=sprite_texture,frames=make(map[string]sdl.FRect),records=make(map[string]Sprite_Record)}
  if !graphics_create_owner_textures(r,&next,surface) {destroy_sprite_atlas(&next);destroy_sprite_atlas(&source);return false}
  groups:=make(map[string][]u8,context.temp_allocator)
  for key,frame in source.frames {
   divider:=strings.index(key,"/indexed_")
   if divider<0 {continue}
   group:=key[:divider];suffix:=key[divider+len("/indexed_"):]
   red:=strings.has_prefix(suffix,"r_");if red {suffix=suffix[2:]}
   index:=0;for digit in suffix {index=index*10+int(digit-'0')}
   data,loaded:=groups[group]
   if !loaded {data,_=os.read_entire_file(fmt.tprintf("%sart/unit/%s",DATA_DIR,group),context.temp_allocator);groups[group]=data}
   record:=source.records[key]
   entry:=4+index*8
   if len(data)<4 || index>=int(read_u16_le(data,0)) || entry+8>len(data) {continue}
   // Warcraft I GRP: u16 frame count, u8 canvas width/height, then
   // u8 x/y/width/height and u32 data offset per frame. Atlas JSON omits
   // these original canvas offsets, so recover them from the installed GRP.
   record.sourceSize={int(data[2]),int(data[3])}
   record.spriteSourceSize={int(data[entry]),int(data[entry+1]),int(data[entry+2]),int(data[entry+3])}
   name:=group[strings.last_index(group,"/")+1:];name=name[:len(name)-4]
   path:=group
   if strings.has_prefix(path,"monster/") {path=path[len("monster/"):]}
   if strings.has_prefix(path,"other/") && name!="mine" {path=fmt.tprintf("common/%s",path)}
   alias:=strings.clone(fmt.tprintf("%s/%s_%d%s",path,name,index,"#red" if red else ""))
   next.frames[alias]=frame;next.records[alias]=record
  }
  delete(classic_terrain_frames)
  classic_terrain_frames=make([dynamic]sdl.FRect,len(terrain_frames))
  // Frontend selection can precede terrain loading. Reserve all shipped tiles.
  if len(classic_terrain_frames)==0 {resize(&classic_terrain_frames,2048)}
  for i in 0..<len(classic_terrain_frames) {classic_terrain_frames[i]=source.frames[fmt.tprintf("%s/%s_%d",prefix,era,i)]}
  if classic_terrain_texture!=nil {sdl.DestroyTexture(classic_terrain_texture)}
  classic_terrain_texture=source.texture
  _=sdl.SetTextureScaleMode(classic_terrain_texture,.NEAREST)
  source.texture=nil;destroy_sprite_atlas(&source)
  destroy_sprite_atlas(&classic_world);classic_world=next
  delete(classic_world_era);classic_world_era=strings.clone(era)
  _=sdl.SetTextureScaleMode(classic_world.texture,.NEAREST)
 }
 return classic_world.texture!=nil && classic_widgets.texture!=nil && classic_portraits.texture!=nil && classic_faction_hud[0].texture!=nil && classic_faction_hud[1].texture!=nil
}

graphics_prepare :: proc(r: ^sdl.Renderer) {
 if graphics_classic && !graphics_load_classic(r) {
  graphics_classic=false
  message("Classic graphics unavailable; using HD.")
 }
}
graphics_world_atlas :: proc(hd: Sprite_Atlas) -> Sprite_Atlas {return classic_world if graphics_classic else hd}
graphics_widgets :: proc() -> Sprite_Atlas {return classic_widgets if graphics_classic else hud_sprites}
graphics_portraits :: proc() -> Sprite_Atlas {return classic_portraits if graphics_classic else portrait_sprites}
graphics_faction_hud :: proc(race: int) -> Sprite_Atlas {return classic_faction_hud[race] if graphics_classic else faction_hud[race]}
graphics_terrain :: proc() -> (^sdl.Texture,[]sdl.FRect) {
 if graphics_classic {return classic_terrain_texture,classic_terrain_frames[:]}
 return terrain_atlas,terrain_frames[:]
}
graphics_team_key :: proc(key: string,team: u8) -> string {
 same_race_group:=strings.has_prefix(key,"human/") if campaign_race==0 else strings.has_prefix(key,"orc/")
 if graphics_classic && !friendly(team) && same_race_group {
  red:=fmt.tprintf("%s#red",key)
  if _,ok:=classic_world.frames[red];ok {return red}
 }
 return key
}
graphics_portrait_key :: proc(index: int) -> string {
 era:=current_scenario.era;if era=="" {era="forest"}
 return fmt.tprintf("%s_%d",era,index)
}
graphics_classic_destination :: proc(record: Sprite_Record,cx,cy: f32,flip: sdl.FlipMode=.NONE) -> sdl.FRect {
 scale:=f32(TILE)/16
 offset:=record.spriteSourceSize.x
 if flip==.HORIZONTAL {offset=record.sourceSize.w-offset-record.frame.w}
 return {cx-f32(record.sourceSize.w)*scale/2+f32(offset)*scale,cy-f32(record.sourceSize.h)*scale/2+f32(record.spriteSourceSize.y)*scale,f32(record.frame.w)*scale,f32(record.frame.h)*scale}
}

graphics_toggle_rect :: proc() -> sdl.FRect {return {11*HUD_GRID_SCALE,f32(WINDOW_H)-15*HUD_GRID_SCALE,20*HUD_GRID_SCALE,11*HUD_GRID_SCALE}}
draw_graphics_toggle :: proc(r: ^sdl.Renderer) {
 box:=graphics_toggle_rect();atlas:=graphics_widgets()
 hover:=frontend_hover(r,box)
 key:="f5_hovered" if hover else "f5"
 if _,ok:=atlas.frames[key];!ok {key="f5"}
 draw_atlas_sprite(r,atlas,key,box.x,box.y,box.w,box.h)
}
graphics_destroy :: proc() {
 if classic_terrain_texture!=nil {sdl.DestroyTexture(classic_terrain_texture);classic_terrain_texture=nil}
 destroy_sprite_atlas(&classic_world);destroy_sprite_atlas(&classic_widgets);destroy_sprite_atlas(&classic_portraits)
 for &atlas in classic_faction_hud {destroy_sprite_atlas(&atlas)}
 delete(classic_terrain_frames);classic_terrain_frames=nil
 delete(classic_world_era);classic_world_era=""
}
