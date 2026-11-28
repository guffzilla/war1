package warcraft1

import "core:fmt"
import "core:os"

// 004e76f0 loads 128 terrain colors at 00735d38 and 128 faction
// colors at 00735eb8. 0050c180/0050bbd0 expand their six-bit RGB
// channels by shifting left two, into the runtime palette at 00747c88.
// That runtime address is not a palette stored in the executable image.
NATIVE_MINIMAP_PALETTE: [256][3]u8

load_minimap_palette :: proc() -> bool {
 NATIVE_MINIMAP_PALETTE = {}
 faction := "h" if team_race(local_player_team)==0 else "o"
 names := [2]string{current_scenario.era, fmt.tprintf("%s_game",faction)}
 for name,half in names {
  bytes,err := os.read_entire_file(fmt.tprintf("%sart/game/%s.ppl",DATA_DIR,name),context.temp_allocator)
  if err!=nil || len(bytes)!=128*3 {
   campaign_error=fmt.tprintf("Could not load minimap palette: art/game/%s.ppl",name)
   return false
  }
  for i in 0..<128 {
   for channel in 0..<3 {
    NATIVE_MINIMAP_PALETTE[half*128+i][channel]=u8(min(int(bytes[i*3+channel])*4,255))
   }
  }
 }
 return true
}

// 00514a90 draws the viewport into the same 64x64 buffer as terrain
// and markers, after truncating the camera rectangle to whole map cells.
draw_minimap_viewport :: proc() {
 left:=clamp(int(camera_x/TILE),0,MAP_W-1)
 top:=clamp(int(camera_y/TILE),0,MAP_H-1)
 right:=clamp(left+int(f32(WORLD_W)/TILE),left+1,MAP_W)
 bottom:=clamp(top+int(f32(WINDOW_H-HUD_H)/TILE),top+1,MAP_H)
 color:=NATIVE_MINIMAP_PALETTE[int(NATIVE_MINIMAP_VIEWPORT_COLOR)]
 pixel:=Minimap_Pixel{color[0],color[1],color[2],255}
 for y in top..<bottom {
  minimap_pixels[y*MAP_W+left]=pixel
  minimap_pixels[y*MAP_W+right-1]=pixel
 }
 for x in left..<right {
  minimap_pixels[top*MAP_W+x]=pixel
  minimap_pixels[(bottom-1)*MAP_W+x]=pixel
 }
}

// Native minimap marker extents indexed by entity kind (007084d8).
NATIVE_MINIMAP_ENTITY_SIZES := [56][2]u8{
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{1, 1},
	{2, 2},
	{2, 2},
	{3, 3},
	{3, 3},
	{3, 3},
	{3, 3},
	{2, 2},
	{2, 2},
	{3, 3},
	{3, 3},
	{3, 3},
	{3, 3},
	{3, 3},
	{3, 2},
	{2, 2},
	{2, 2},
	{4, 4},
	{4, 4},
	{3, 3},
	{1, 1},
	{1, 1},
	{1, 1},
	{3, 1},
	{1, 3},
}
// Native palette indices for owner markers (007087a8).
NATIVE_MINIMAP_OWNER_COLORS := [5]u8{223, 222, 222, 222, 219}
NATIVE_MINIMAP_PRIMARY_DEPOT_COLOR: u8 = 0xdd
NATIVE_MINIMAP_VIEWPORT_COLOR: u8 = 0xdb
