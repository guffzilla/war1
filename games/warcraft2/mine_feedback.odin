package warcraft2

import feedback "../../shared/feedback"
import sdl "vendor:sdl3"

GOLD_MINE_SELECTION_SOUND :: 52
mine_order_flash: feedback.Target_Flash
mine_order_flashing :: proc(index: int) -> bool {return feedback.Active(mine_order_flash,u32(index+1),sdl.GetTicks())}
mine_order_feedback :: proc(event: sdl.Event,world: ^Pud,assets: ^Unit_Assets,motions: []Native_Motion,alive,selected: []bool,fog: ^Fog_Of_War,invisibility: []int,owner: int,cam_x,cam_y,zoom: f32,audio: ^Game_Audio,bank: int) -> bool {
 if event.type!=.MOUSE_BUTTON_DOWN || event.button.button!=sdl.BUTTON_RIGHT || event.button.x<HUD_WIDTH || zoom<=0 || owner<0 || owner>=8 {return false}
 has_worker:=false
 for u,i in world.units {if i<len(alive) && i<len(selected) && alive[i] && selected[i] && int(u.owner)==owner && worker_kind(u.kind) {has_worker=true;break}}
 if !has_worker {return false}
 x,y:=int((event.button.x-HUD_WIDTH)/zoom+cam_x),int(event.button.y/zoom+cam_y)
 target:=fog_unit_at_tile(world,assets,motions,alive,fog,invisibility,owner,x,y)
 if target<0 || world.units[target].kind!=92 {return false}
 feedback.Start(&mine_order_flash,u32(target+1),sdl.GetTicks())
 if audio!=nil {game_audio_play_unit_sound(audio,bank,GOLD_MINE_SELECTION_SOUND)}
 return true
}
