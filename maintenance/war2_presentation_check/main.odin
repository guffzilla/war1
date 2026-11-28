package main
import "core:os"
import "core:fmt"
import "core:mem"
import w "../../games/warcraft2"
import sdl "vendor:sdl3"
import mixer "vendor:sdl3/mixer"
import img "vendor:sdl3/image"
import "core:strings"
main :: proc() {
 if len(os.args)!=3 {fmt.eprintln("runtime-dir data-dir");os.exit(2)}
 if os.change_directory(os.args[1])!=nil {os.exit(1)}
 backing:=context.allocator;tracker:mem.Tracking_Allocator;mem.tracking_allocator_init(&tracker,backing)
 context.allocator=mem.tracking_allocator(&tracker)
 defer {context.allocator=backing;for address,_ in tracker.allocation_map {_=mem.free(address,backing)};mem.tracking_allocator_destroy(&tracker)}
 audio:=w.frontend_audio_create(os.args[2]);defer w.frontend_audio_destroy(&audio)
 if audio.music==nil || audio.music_track==nil {fmt.eprintln("Menu music missing");os.exit(1)}
 w.frontend_audio_music(&audio,true)
 if !mixer.TrackPlaying(audio.music_track) || mixer.GetTrackLoops(audio.music_track)!=-1 {fmt.eprintln("Menu music did not loop");os.exit(1)}
 if !w.frontend_audio_click(&audio) || !mixer.TrackPlaying(audio.audio.voice_track) {fmt.eprintln("Menu click failed");os.exit(1)}
 w.frontend_audio_music(&audio,false)
 if !mixer.TrackPaused(audio.music_track) {fmt.eprintln("Movie/briefing music pause failed");os.exit(1)}
 w.frontend_audio_music(&audio,true)
 if mixer.TrackPaused(audio.music_track) || !mixer.TrackPlaying(audio.music_track) {fmt.eprintln("Menu music resume failed");os.exit(1)}
 fmt.println("PASS installed menu music loop, button playback, movie/briefing pause and menu resume")
 settings:=w.game_settings_defaults();settings.sfx_volume=0
 w.game_audio_apply_settings(&audio.audio,settings);w.frontend_audio_set_music_gain(&audio,25)
 if mixer.GetMixerGain(audio.audio.device)!=0 || mixer.GetTrackGain(audio.music_track)!=0.25 || audio.music_device==audio.audio.device || !mixer.TrackPlaying(audio.music_track) {fmt.eprintln("SFX mute leaked into music volume");os.exit(1)}
 w.frontend_audio_music_version(&audio,true)
 if !audio.classic_music || audio.music==nil || !mixer.TrackPlaying(audio.music_track) || mixer.GetTrackLoops(audio.music_track)!=-1 {fmt.eprintln("Classic music switch failed");os.exit(1)}
 settings.unit_speech=false;w.game_audio_apply_settings(&audio.audio,settings)
 if w.game_audio_play_selection(&audio.audio,0,{kind=0,owner=0},0) {fmt.eprintln("Unit Speech mute failed");os.exit(1)}
 w.frontend_audio_music_version(&audio,false);w.game_audio_apply_settings(&audio.audio,w.game_settings_defaults())
 fmt.println("PASS independent music/SFX gain, Classic/Remastered music switching and Unit Speech mute")

 if !sdl.InitSubSystem({.VIDEO}) {os.exit(1)};defer sdl.QuitSubSystem({.VIDEO})
 window:=sdl.CreateWindow("Move indicator check",640,240,{.HIDDEN});if window==nil {os.exit(1)};defer sdl.DestroyWindow(window)
 renderer:=sdl.CreateRenderer(window,nil);if renderer==nil {os.exit(1)};defer sdl.DestroyRenderer(renderer)
 assets,ok:=w.load_unit_assets(renderer,0,os.args[2]);if !ok {os.exit(1)};defer w.destroy_unit_assets(&assets)
 _=sdl.SetRenderDrawColor(renderer,24,32,24,255);_=sdl.RenderClear(renderer)
 for row in 0..<2 {for frame in 0..<4 {
  effect:=w.Death_Effect{active=true,kind=28,motion=w.Native_Motion{x=i16(80+frame*150),y=i16(60+row*120),frame=u8(frame)}}
  if !w.draw_death_effect(renderer,&assets,effect,row==1,0,0,32) {fmt.eprintln("Move indicator artwork missing",row,frame);os.exit(1)}
 }}
 surface:=sdl.RenderReadPixels(renderer,nil);if surface==nil {os.exit(1)};defer sdl.DestroySurface(surface)
 preview,_:=strings.clone_to_cstring("analysis/move-marker-preview.png");defer delete(preview)
 if !img.SavePNG(surface,preview) {os.exit(1)}
 fmt.println("PASS all four move marker frames rendered from both installed Classic and HD atlases")
 w.move_feedback_start(assets.script,640,320,100)
 frames:[256]bool;ticks:=0
 for w.move_feedback.effect.active && ticks<1000 {
  frames[w.move_feedback.effect.motion.frame]=true;ticks+=1
  w.move_feedback_update(assets.script,100+u64(ticks)*20)
 }
 if ticks>=1000 || ticks==0 || !frames[0] || !frames[1] || !frames[2] || !frames[3] {fmt.eprintln("Move marker did not animate and expire",ticks,frames);os.exit(1)}
 w.move_feedback_start(assets.script,800,400,1000)
 if w.move_feedback.effect.motion.x!=800 || w.move_feedback.effect.motion.y!=400 {os.exit(1)}
 fmt.printf("PASS original blackx effect: four frames, expires after %d native script visits, subsequent click replaces location\n",ticks)
 m:=w.Match_State{assets=assets,campaign_kind=-1,campaign_mission=-1,campaign_local_player=0,selected=-1}
 m.world=w.Pud{width=64,height=64,tiles=make([]u16,4096),terrain_flags=make([]u16,4096),region_ids=make([]u16,4096),units=make([]w.Placed_Unit,9)}
 for &flag in m.world.terrain_flags {flag=1};for &region in m.world.region_ids {region=0x4000}
 for &unit,i in m.world.units {unit={kind=0,owner=0,x=u16(8+i%3*2),y=u16(8+i/3*2)}}
 w.match_grow_entity_state(&m)
 for unit,i in m.world.units {m.alive[i]=true;m.hit_points[i]=assets.rules[unit.kind].max_hp;m.motions[i]={x=i16(unit.x*32+16),y=i16(unit.y*32+16)};_=w.native_motion_start(assets.script,&m.motions[i],unit.kind,2);m.selected_flags[i]=true}
 for i in 0..<8 {m.offline_relationships[i][i]=1}
 issued:=w.hud_target_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,24,20,-1,.MOVE,-1,-1)
 if issued!=9 {fmt.eprintln("Group did not receive nine orders",issued);os.exit(1)}
 for order in m.orders {if !order.native_point || order.native_goal_x!=24 || order.native_goal_y!=20 {os.exit(1)}}
 for _ in 0..<2000 {w.match_step(&m)}
 for motion,i in m.motions {
  x,y:=int(motion.x)/32,int(motion.y)/32
  fmt.printf("Unit %d arrived %d,%d active=%v\n",i,x,y,m.orders[i].active)
  if abs(x-24)>3 || abs(y-20)>3 || m.orders[i].active {fmt.eprintln("Group did not settle near clicked point");os.exit(1)}
  for other,j in m.motions {if i!=j && int(other.x)/32==x && int(other.y)/32==y {fmt.eprintln("Group arrival overlap",i,j);os.exit(1)}}
 }
 fmt.println("PASS nine actual footmen shared one goal, walked and settled into distinct nearby cells")
}
