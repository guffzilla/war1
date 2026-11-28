package warcraft1

import "core:testing"
import sdl "vendor:sdl3"

@(test)
team_mask_alignment_and_ownership :: proc(t: ^testing.T) {
 base:=Sprite_Record{frame={0,0,40,30},sourceSize={100,80},spriteSourceSize={10,15,40,30}}
 mask:=Sprite_Record{frame={0,0,10,8},sourceSize={100,80},spriteSourceSize={20,19,10,8}}
 dst:=sdl.FRect{100,200,80,60}
 testing.expect(t,graphics_team_mask_destination(base,mask,dst,.NONE)==sdl.FRect{120,208,20,16})
 testing.expect(t,graphics_team_mask_destination(base,mask,dst,.HORIZONTAL)==sdl.FRect{140,208,20,16},"Mirrored masks must retain source-canvas alignment")
 for owner in 0..<8 {testing.expect(t,graphics_team_index(u8(owner),true)==owner)}
 testing.expect(t,graphics_team_index(255,true)<0 && graphics_team_index(8,true)<0)
 testing.expect(t,!graphics_classic_team_key("common/other/death.grp/death_0"),"Blood/death effects must keep their native colors")
}

@(test)
classic_eight_palettes_preserve_other_pixels :: proc(t: ^testing.T) {
 if !sdl.Init(sdl.INIT_VIDEO) {testing.expect(t,false);return};defer sdl.Quit()
 target:=sdl.CreateSurface(4,1,.RGBA32);defer sdl.DestroySurface(target)
 renderer:=sdl.CreateSoftwareRenderer(target);if renderer==nil {testing.expect(t,false);return};defer sdl.DestroyRenderer(renderer)
 source:=sdl.CreateSurface(4,1,.INDEX8);defer sdl.DestroySurface(source)
 palette:=sdl.CreatePalette(256);defer sdl.DestroyPalette(palette)
 colors:[256]sdl.Color;for &c in colors {c={128,64,32,255}}
 _=sdl.SetPaletteColors(palette,&colors[0],0,256);_=sdl.SetSurfacePalette(source,palette)
 pixels:=cast([^]u8)source.pixels;pixels[0]=0;pixels[1]=200;pixels[2]=207;pixels[3]=50
 atlas: Sprite_Atlas;defer graphics_destroy_team_data(&atlas)
 testing.expect(t,graphics_create_owner_textures(renderer,&atlas,source))
 teams:=PLAYER_TEAM_COLORS
 for owner in 0..<8 {
  _=sdl.SetRenderDrawColor(renderer,1,2,3,255);_=sdl.RenderClear(renderer)
  _=sdl.RenderTexture(renderer,atlas.owner_textures[owner],nil,nil);_=sdl.RenderPresent(renderer)
  r,g,b,a:u8
  _=sdl.ReadSurfacePixel(target,2,0,&r,&g,&b,&a)
  testing.expect(t,[3]u8{r,g,b}==teams[owner],"Team pixels must use the selected player's palette")
  _=sdl.ReadSurfacePixel(target,3,0,&r,&g,&b,&a)
  testing.expect(t,[3]u8{r,g,b}==[3]u8{128,64,32},"Non-team pixels must be unchanged")
  _=sdl.ReadSurfacePixel(target,0,0,&r,&g,&b,&a)
  testing.expect(t,[3]u8{r,g,b}==[3]u8{1,2,3},"Transparent index zero must remain transparent")
 }
}
