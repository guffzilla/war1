package warcraft2
import "core:testing"
import "core:sync"
import sdl "vendor:sdl3"

@(test)
selection_uses_what_voices_and_preserves_command_acknowledgements :: proc(t:^testing.T) {
 for kind in ([4]u8{0,1,2,3}) {for seed in ([4]u32{0,1,0x12345678,0xffffffff}) {
  a,b:=seed,seed;what:=native_unit_what_sound_id(kind,&a);ack:=native_unit_selection_sound_id(kind,&b,0)
  if kind==2 {testing.expect(t,what>=232 && what<=235 && ack>=236 && ack<=239)}
  else {testing.expect(t,what>=4 && what<=9 && ack>=18 && ack<=21)}
 }}
}

@(test)
selection_audio_filters_foreign_units_and_resolves_building_and_mine_sounds :: proc(t:^testing.T) {
 rng:=u32(1)
 testing.expect(t,native_selection_sound_id({kind=2,owner=1},0,&rng)==0 && rng==1)
 testing.expect(t,native_selection_sound_id({kind=92,owner=15},0,&rng)==52 && rng==1)
 testing.expect(t,native_selection_sound_id({kind=58,owner=0},0,&rng)==51)
 testing.expect(t,native_selection_sound_id({kind=74,owner=0},0,&rng,false)==3)
 testing.expect(t,native_selection_sound_id({kind=74,owner=0},0,&rng,true,true)==62)
}

@(test)
online_click_reclick_and_group_recall_request_selection_audio :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 previous,seat:=online_selection,online_seat;online_selection={};online_seat=0
 defer {online_selection_reset();online_selection=previous;online_seat=seat}
 units:=[1]Placed_Unit{{kind=2,owner=0}};motions:=[1]Native_Motion{{x=80,y=80}};alive:=[1]bool{true};selected:[1]bool;order:=[1]int{0};rules:[128]Unit_Rule
 fog:=fog_of_war_create(16,16);defer fog_of_war_destroy(&fog);for &v in fog.visible {v=true}
 m:=Match_State{world={width=16,height=16,units=units[:]},assets={rules=rules[:]},motions=motions[:],alive=alive[:],selected_flags=selected[:],render_order=order[:],render_order_count=1,fog=fog}
 e:sdl.Event;e.button.button=sdl.BUTTON_LEFT;e.button.x=HUD_WIDTH+80;e.button.y=80
 for _ in 0..<2 {
  online_selection.voice_pending=false;e.button.type=.MOUSE_BUTTON_DOWN;_=online_selection_event(&m,e,0,0,32,false)
  e.button.type=.MOUSE_BUTTON_UP;_=online_selection_event(&m,e,0,0,32,false)
  testing.expect(t,online_selection.voice_pending && online_selection.voice_unit==0 && selected[0])
 }
 online_selection.voice_pending=false;e.key.type=.KEY_DOWN;e.key.scancode=._1;e.key.mod=sdl.KMOD_CTRL
 _=online_selection_group_key(&m,e);testing.expect(t,!online_selection.voice_pending)
 selected[0]=false;e.key.mod={};_=online_selection_group_key(&m,e)
 testing.expect(t,online_selection.voice_pending && online_selection.voice_unit==0 && selected[0])
 online_selection.voice_pending=false;online_seat=8
 e.button.type=.MOUSE_BUTTON_DOWN;e.button.button=sdl.BUTTON_LEFT;e.button.x=HUD_WIDTH+80;e.button.y=80;_=online_selection_event(&m,e,0,0,32,false)
 e.button.type=.MOUSE_BUTTON_UP;_=online_selection_event(&m,e,0,0,32,false)
 testing.expect(t,!online_selection.voice_pending,"Observers inspect without speaking for a player")
}

@(test)
slow_rendering_does_not_cap_fastest_simulation_at_three_updates_per_frame :: proc(t:^testing.T) {
 for speed in 0..<GAME_SPEED_COUNT {
  now,last,interval:=u64(0),u64(0),u64(0);phase,ticks,skipped:=0,0,0
  for now<5000 {
   updates:=0
   for updates<3 && now-last>=interval {last+=interval;phase=(phase+1)%3;interval=game_speed_interval_ms(speed,phase);ticks+=1;updates+=1}
   if game_speed_needs_catchup(now,last,interval,updates,skipped) {skipped+=1;continue}
   skipped=0;now+=100
  }
  if speed==6 {testing.expect(t,ticks>=245 && ticks<=251,"Fastest must retain its 50 Hz clock under a 10 FPS renderer")}
  if speed==0 {testing.expect(t,ticks>=81 && ticks<=85)}
 }
 testing.expect(t,!game_speed_needs_catchup(100,0,20,3,8) && !game_speed_needs_catchup(100,0,20,0,0))
}
