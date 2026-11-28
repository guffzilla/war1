package warcraft2

import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"
import mixer "vendor:sdl3/mixer"

Frontend_Audio :: struct {
    audio: Game_Audio,
    music: ^mixer.Audio,
    music_device:^mixer.Mixer,
    music_track: ^mixer.Track,
    started, paused: bool,
    classic_music:bool,
}

// The original main menu at 00532bf4 requests music ordinal 22. The table
// at 008c8e78 maps that ordinal to OWARROOM (remastered filename at 008c8dd8).
FRONTEND_MENU_MUSIC :: "Music/OWARROOM_r.wav"

frontend_audio_create :: proc(data_dir: string) -> Frontend_Audio {
    result:=Frontend_Audio{audio=game_audio_create(data_dir)}
    if result.audio.device==nil {return result}
    settings:=game_settings_load(game_settings_path());result.classic_music=settings.classic_music;game_audio_apply_settings(&result.audio,settings)
    result.music_device=mixer.CreateMixerDevice(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK,nil)
    if result.music_device==nil {return result}
    path,_:=strings.clone_to_cstring(fmt.tprintf("%s/%s",data_dir,"Music/OWARROOM_opl.wav" if result.classic_music else FRONTEND_MENU_MUSIC));defer delete(path)
    result.music=mixer.LoadAudio(result.music_device,path,false)
    result.music_track=mixer.CreateTrack(result.music_device)
    if result.music==nil || result.music_track==nil {fmt.eprintln("Could not load Warcraft II menu music:",sdl.GetError())}
    else if !mixer.SetTrackAudio(result.music_track,result.music) {fmt.eprintln("Could not attach Warcraft II menu music:",sdl.GetError())}
    if result.music_track!=nil {_=mixer.SetTrackGain(result.music_track,f32(settings.music_volume)/100)}
    return result
}

frontend_audio_music_version :: proc(audio:^Frontend_Audio,classic:bool) {
 if audio.classic_music==classic || audio.music_track==nil || audio.music_device==nil {return}
 was_playing:=audio.started && !audio.paused
 _=mixer.StopTrack(audio.music_track,0)
 _=mixer.SetTrackAudio(audio.music_track,nil)
 if audio.music!=nil {mixer.DestroyAudio(audio.music)}
 name,_:=strings.clone_to_cstring(fmt.tprintf("%s/%s",audio.audio.data_dir,"Music/OWARROOM_opl.wav" if classic else FRONTEND_MENU_MUSIC));defer delete(name)
 audio.music=mixer.LoadAudio(audio.music_device,name,false)
 audio.classic_music=classic;audio.started=false;audio.paused=false
 if audio.music!=nil {_=mixer.SetTrackAudio(audio.music_track,audio.music);frontend_audio_music(audio,was_playing)}
}

frontend_audio_set_music_gain :: proc(audio:^Frontend_Audio,volume:int) {if audio.music_track!=nil {_=mixer.SetTrackGain(audio.music_track,f32(clamp(volume,0,100))/100)}}

frontend_audio_music :: proc(audio: ^Frontend_Audio, audible: bool) {
    if audio.music==nil || audio.music_track==nil {return}
    if !audible {
        if audio.started && !audio.paused {_=mixer.PauseTrack(audio.music_track);audio.paused=true}
    } else if !audio.started {
        options:=sdl.CreateProperties();defer sdl.DestroyProperties(options)
        _=sdl.SetNumberProperty(options,mixer.PROP_PLAY_LOOPS_NUMBER,-1)
        audio.started=bool(mixer.PlayTrack(audio.music_track,options))
        audio.paused=false
    } else if audio.paused {
        _=mixer.ResumeTrack(audio.music_track);audio.paused=false
    }
}

frontend_audio_click :: proc(audio: ^Frontend_Audio) -> bool {
    if audio==nil {return false}
    // Original sound registry ID 38 is Sfx/Button.wav in both banks.
    return game_audio_play_unit_sound(&audio.audio,0,38,true)
}

frontend_audio_destroy :: proc(audio: ^Frontend_Audio) {
    if audio.music_track!=nil {mixer.DestroyTrack(audio.music_track)}
    if audio.music!=nil {mixer.DestroyAudio(audio.music)}
    if audio.music_device!=nil {mixer.DestroyMixer(audio.music_device)}
    game_audio_destroy(&audio.audio)
    audio^={}
}
