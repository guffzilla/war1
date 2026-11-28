package warcraft2

import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"
import mixer "vendor:sdl3/mixer"

Unit_Voice_Rule :: struct {
	base_id: u16,
	variant_count: u8,
	selector: u8,
}

VOICE_SELECT_FIXED :: u8(0)
VOICE_SELECT_MASK_1 :: u8(1)
VOICE_SELECT_MASK_3 :: u8(2)
VOICE_SELECT_MOD_3 :: u8(3)
VOICE_SELECT_MOD_5 :: u8(4)
VOICE_SELECT_CONTEXT :: u8(5)
VOICE_SELECT_MOD_6 :: u8(6)
VOICE_SELECT_MOD_1 :: u8(7)

Game_Audio :: struct {
	device: ^mixer.Mixer,
    preferences:Game_Settings,
    voice_track:^mixer.Track,
	sounds: [SOUND_REGISTRY_BANKS][SOUND_REGISTRY_ID_COUNT]^mixer.Audio,
	load_attempted: [SOUND_REGISTRY_BANKS][SOUND_REGISTRY_ID_COUNT]bool,
	data_dir: string,
	sound_rng: u32,
	initialized: bool,
    audio_initialized:bool,
	load_error_reported: bool,
}

game_audio_create :: proc(data_dir: string) -> Game_Audio {
	audio := Game_Audio{data_dir=strings.clone(data_dir), sound_rng=0x57415232,preferences=game_settings_defaults()}
    if !sdl.InitSubSystem({.AUDIO}) {fmt.eprintln("Game audio could not initialize:",sdl.GetError());return audio}
    audio.audio_initialized=true
	if !mixer.Init() {
		fmt.eprintln("Game audio is unavailable:", sdl.GetError())
		return audio
	}
	audio.initialized = true
	audio.device = mixer.CreateMixerDevice(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, nil)
	if audio.device == nil {
		fmt.eprintln("Could not open the game audio device:", sdl.GetError())
	}
    if audio.device!=nil {audio.voice_track=mixer.CreateTrack(audio.device)}
	return audio
}

game_audio_apply_settings :: proc(audio:^Game_Audio,settings:Game_Settings) {
    changed:=audio.preferences.sfx_volume!=settings.sfx_volume
    audio.preferences=settings
    if changed && audio.device!=nil {_=mixer.SetMixerGain(audio.device,f32(settings.sfx_volume)/100)}
}

game_audio_destroy :: proc(audio: ^Game_Audio) {
	if audio.device != nil {
		_ = mixer.StopAllTracks(audio.device, 0)
        if audio.voice_track!=nil {mixer.DestroyTrack(audio.voice_track);audio.voice_track=nil}
		for bank in 0..<SOUND_REGISTRY_BANKS {
			for index in 0..<SOUND_REGISTRY_ID_COUNT {
				if audio.sounds[bank][index] != nil {
					mixer.DestroyAudio(audio.sounds[bank][index])
				}
			}
		}
		mixer.DestroyMixer(audio.device)
	}
	if audio.initialized { mixer.Quit() }
    if audio.audio_initialized {sdl.QuitSubSystem({.AUDIO})}
    delete(audio.data_dir)
	audio^ = {}
}

game_audio_load_sample :: proc(audio:^Game_Audio,bank,sound_id:int) -> ^mixer.Audio {
 if audio.device==nil || bank<0 || bank>=SOUND_REGISTRY_BANKS || sound_id<=0 || sound_id>SOUND_REGISTRY_ID_COUNT {return nil}
 index:=sound_id-1
 if !audio.load_attempted[bank][index] {
  audio.load_attempted[bank][index]=true
  resource_path:=fmt.tprintf("%s/%s",audio.data_dir,SOUND_REGISTRY_PATHS[bank][index])
  path,_:=strings.clone_to_cstring(resource_path);defer delete(path)
  audio.sounds[bank][index]=mixer.LoadAudio(audio.device,path,true)
  if audio.sounds[bank][index]==nil && !audio.load_error_reported {fmt.eprintln("Could not load game sound",resource_path,":",sdl.GetError());audio.load_error_reported=true}
 }
 return audio.sounds[bank][index]
}

game_audio_play_unit_sound :: proc(audio: ^Game_Audio, bank: int, sound_id: int, voice:bool=false) -> bool {
	if audio.device == nil || sound_id <= 0 || bank < 0 || bank >= SOUND_REGISTRY_BANKS { return false }
	resolved_id := sound_id
	// 004c7730 chooses a sword sample using the sound subsystem's LCG.
	if sound_id == 39 {
		resolved_id += int((native_sound_random(&audio.sound_rng) >> 8) % 3)
	}
 sample:=game_audio_load_sample(audio,bank,resolved_id)
	if sample != nil {
        if voice && audio.voice_track!=nil {
            _=mixer.StopTrack(audio.voice_track,0)
            return bool(mixer.SetTrackAudio(audio.voice_track,sample)) && bool(mixer.PlayTrack(audio.voice_track,0))
        }
		return bool(mixer.PlayAudio(audio.device, sample))
	}
    return false
}

// 004f01b0 is the sound subsystem RNG, separate from gameplay's combat RNG.
native_sound_random :: proc(state: ^u32) -> u32 {
	state^ = state^*0x41c64e6d + 0x3039
	return (state^ >> 16) & 0x7fff
}

// Order acknowledgement callbacks at 0x8c36c8 (the historical name is retained).
// Normal selection uses the separate 0x8c3828 table below. Context is the native
// scenario selector read by the special 0x4c6bd0 callback (global 0x9191c0).
native_unit_selection_sound_id :: proc(kind: u8, state: ^u32, ctx: u16) -> int {
	if int(kind) >= len(NATIVE_UNIT_SELECTION_VOICES) { return 0 }
	rule := NATIVE_UNIT_SELECTION_VOICES[kind]
	if rule.base_id == 0 { return 0 }
	if rule.selector == VOICE_SELECT_CONTEXT {
		if ctx == 3 { return 0x158 }
		return int(ctx)*2 + 0xf7
	}
	if rule.selector == VOICE_SELECT_FIXED || rule.variant_count <= 1 {
		return int(rule.base_id)
	}
	sample := native_sound_random(state) >> 8
	variant := u32(0)
	switch rule.selector {
	case VOICE_SELECT_MASK_1: variant = sample & 1
	case VOICE_SELECT_MASK_3: variant = sample & 3
	case VOICE_SELECT_MOD_3: variant = sample % 3
	case VOICE_SELECT_MOD_5: variant = sample % 5
	case: return 0
	}
	if variant >= u32(rule.variant_count) { return 0 }
	return int(rule.base_id) + int(variant)
}

game_audio_play_unit_response :: proc(audio: ^Game_Audio, bank: int, unit: Placed_Unit, local_player: int) {
    if !audio.preferences.unit_acknowledgements {return}
	if int(unit.owner) != local_player { return }
	sound_id := native_unit_selection_sound_id(unit.kind, &audio.sound_rng, 0)
	game_audio_play_unit_sound(audio, bank, sound_id,true)
}

native_unit_what_sound_id :: proc(kind:u8,state:^u32,ctx:u16=0) -> int {
 if kind>=58 && kind<110 {return int(NATIVE_BUILDING_SELECTION_IDS[kind-58])}
 if int(kind)>=len(NATIVE_UNIT_WHAT_VOICES) {return 0}
 rule:=NATIVE_UNIT_WHAT_VOICES[kind]
 if kind==57 {if ctx>=4 {return 0};rule=NATIVE_UNIT_WHAT_CONTEXT[ctx]}
 if rule.selector==VOICE_SELECT_FIXED {return int(rule.base_id)}
 sample:=native_sound_random(state)>>8
 variant:u32
 switch rule.selector {
 case VOICE_SELECT_MASK_1:variant=sample&1
 case VOICE_SELECT_MASK_3:variant=sample&3
 case VOICE_SELECT_MOD_3:variant=sample%3
 case VOICE_SELECT_MOD_5:variant=sample%5
 case VOICE_SELECT_MOD_6:variant=sample%6
 case VOICE_SELECT_MOD_1:variant=0
 case:return 0
 }
 return int(rule.base_id)+int(variant)
}

native_selection_sound_id :: proc(unit:Placed_Unit,local_player:int,state:^u32,ready:bool=true,burning:bool=false) -> int {
 if int(unit.owner)!=local_player && unit.owner!=15 {return 0}
 if burning && unit.kind>=58 && unit.kind<110 && NATIVE_SELECTION_BUILDING_FLAGS[unit.kind-58] {return 62}
 if !ready {return 3}
 return native_unit_what_sound_id(unit.kind,state)
}

game_audio_play_selection :: proc(audio:^Game_Audio,bank:int,unit:Placed_Unit,local_player:int,ready:bool=true,burning:bool=false) -> bool {
 if !audio.preferences.unit_speech || unit_base_kind(unit.kind)>=58 && !audio.preferences.building_sounds {return false}
 id:=native_selection_sound_id(unit,local_player,&audio.sound_rng,ready,burning)
 return game_audio_play_unit_sound(audio,bank,id,true)
}
