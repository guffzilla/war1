package warcraft2

import "core:fmt"
import "core:os"
import "core:encoding/json"
import cursors "../../shared/cursors"
import sdl "vendor:sdl3"

// Indices in this bank are Arena's presentation-only roles. Bitmap names and
// hotspots come from the installed Art cursor files, never shipped copies.
game_cursors:cursors.Bank
game_cursor_size:int=30
CURSOR_FILES :: [22]string{"h_arrow","o_arrow","h_arrow2","o_arrow2","htarget","otarget","htarget2","otarget2","htarget3","otarget3","select","cross","watch","arrow_3d","ptr_n","ptr_ne","ptr_e","ptr_se","ptr_s","ptr_sw","ptr_w","ptr_nw"}
init_game_cursors :: proc(window:^sdl.Window,data_dir:string,classic:bool=false) {
 hotspots:map[string]struct{x,y:i32}
 if bytes,e:=os.read_entire_file(fmt.tprintf("%s/Art/cursor_hotspots.json",data_dir),context.temp_allocator);e==nil {_=json.unmarshal(bytes,&hotspots,allocator=context.temp_allocator)}
 palette,_:=os.read_entire_file("analysis/units/0-classic-palette.bin",context.temp_allocator)
 for name,index in CURSOR_FILES {
  hotspot:=cursors.Point{}
  if item,ok:=hotspots[fmt.tprintf("%d",index)];ok {hotspot={item.x,item.y}}
  hd_name:="otarget3" if index==11 else name
  if index!=13 {_=cursors.Load_HD(&game_cursors,index,fmt.tprintf("%s/Art/%s.png",data_dir,hd_name),hotspot)}
  _=cursors.Load_Indexed(&game_cursors,index,fmt.tprintf("%s/Art/%s.cur",data_dir,name),palette)
 }
 game_cursor_size=game_settings_load(game_settings_path()).mouse_size
 cursors.Rebuild(&game_cursors,window,classic,game_cursor_size);cursors.Set(&game_cursors,0)
}
destroy_game_cursors :: proc() {cursors.Destroy(&game_cursors)}
set_game_cursor :: proc(index:int) {cursors.Set(&game_cursors,index)}

// Use only the player's projected fog and visible entity picker. Hovering must
// not reveal an enemy or an invisible unit that the renderer cannot show.
game_cursor_index :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,fog:^Fog_Of_War,invisible:[]int,owner,selected:int,x,y,cam_x,cam_y,zoom:f32,mode:Hud_Order_Target,spell:Spell_Target_Mode,build,interactive:bool) -> int {
 race:=0;if owner>=0 && owner<len(world.player_side) {race=int(world.player_side[owner]&1)}
 if !interactive || x<HUD_WIDTH || x>=1280 || y<0 || y>=800 {return race}
 edge:=cursors.Edge(x,y,HUD_WIDTH,0,1280,800)
 if edge>=0 {return 14+edge}
 tx,ty:=int((x-HUD_WIDTH)/zoom+cam_x),int(y/zoom+cam_y)
 if tx<0 || ty<0 || tx>=world.width || ty>=world.height {return race}
 target:=fog_unit_at_tile(world,assets,motions,alive,fog,invisible,owner,tx,ty)
 if build {return 4+race}
 if mode==.DEMOLISH {return 6+race if target>=0 && target!=selected else 4+race}
 if mode==.ATTACK_GROUND {return 4+race}
 if mode==.MOVE || mode==.PATROL || mode==.UNLOAD {return 4+race}
 if spell!=.NONE {
  if target>=0 && world.units[target].owner==u8(owner) {return 8+race}
  return 4+race
 }
 if mode==.ATTACK {
  if target<0 {return 6+race if fog_tile_visible(fog,tx,ty) && projectile_goal_sqm_flags(world,tx,ty)&0xc!=0 else 4+race}
  if world.units[target].owner==u8(owner) || world.units[target].owner==15 {return 2+race}
  if world.arena_teams_configured && owner>=0 && owner<8 && world.units[target].owner<8 && world.arena_teams[world.units[target].owner]==world.arena_teams[owner] {return 2+race}
  return 6+race
 }
 if mode==.REPAIR {return 8+race if target>=0 && world.units[target].owner==u8(owner) else 2+race}
 if mode==.HARVEST {return 4+race if fog_tile_visible(fog,tx,ty) else 2+race}
 if target>=0 {return 10}
 return race
}

update_menu_cursor :: proc(window:^sdl.Window) {cursors.Rebuild(&game_cursors,window,false,game_cursor_size);set_game_cursor(0)}

// Desktop camera movement never advances the match or sends gameplay orders.
// Scroll-rate equivalence still needs a separate original UI timing check.
game_edge_scroll :: proc(window:^sdl.Window,world:^Pud,x,y,zoom,seconds:f32,cam_x,cam_y:^f32,enabled:bool,speed:int=3) {
 if !enabled || sdl.GetMouseFocus()!=window || zoom<=0 {return}
 edge:=cursors.Edge(x,y,HUD_WIDTH,0,1280,800);if edge<0 {return}
 dx:=[8]f32{0,1,1,1,0,-1,-1,-1};dy:=[8]f32{-1,-1,0,1,1,1,0,-1}
 step:=clamp(seconds,0,0.1)*f32((clamp(speed,0,6)+1)*2)
 cam_x^=clamp(cam_x^+dx[edge]*step,0,max(f32(0),f32(world.width)-(1280-HUD_WIDTH)/zoom))
 cam_y^=clamp(cam_y^+dy[edge]*step,0,max(f32(0),f32(world.height)-800/zoom))
}
