package warcraft1

import feedback "../../shared/feedback"
import sdl "vendor:sdl3"

mine_order_flash: feedback.Target_Flash
mine_order_feedback :: proc(wx,wy: f32) -> bool {
 if build_mode!="" || spell_mode!="" || attack_command || move_command || worker_mode=="repair" {return false}
 worker:=false
 for u in units {if u.selected && friendly(u.team) && is_worker(u) && unit_accepts_orders(u) {worker=true;break}}
 if !worker {return false}
 target:=native_click_hit_test(wx,wy)
 if target.kind!=.Mine || target.index<0 || target.index>=len(mines) {return false}
 mine:=mines[target.index]
 if mine.death.phase>=2 || mine.gold<=0 || !cell_visible(mine.x,mine.y) {return false}
 feedback.Start(&mine_order_flash,mine.entity_id,sdl.GetTicks())
 // Warcraft I has no dedicated mine.wav: use its installed work-impact cue.
 play_sound(sfx_build)
 return true
}
mine_order_flashing :: proc(id: u32) -> bool {return feedback.Active(mine_order_flash,id,sdl.GetTicks())}
