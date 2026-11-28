package warcraft2

import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"
import mixer "vendor:sdl3/mixer"
import ttf "vendor:sdl3/ttf"

// Each localized numbered paragraph corresponds to the numbered speech file.
Frontend_Briefing :: struct {
	labels: [3]Frontend_Label,
	audio: [3]^mixer.Audio,
	durations: [3]u64,
	count, current: int,
	device: ^mixer.Mixer,
	track: ^mixer.Track,
	initialized, playing, finished: bool,
	started, scroll_started: u64,
}

frontend_briefing_speech_path :: proc(data_dir: string, kind, mission, segment: int) -> string {
	race := "Hum" if kind == 0 || kind == 2 else "Orc"
	if kind >= 2 {return fmt.tprintf("%s/Speech/War2x/%s%d_%d.wav", data_dir, race, mission, segment)}
	return fmt.tprintf("%s/Speech/%s_%d_%d.wav", data_dir, race, mission, segment)
}

frontend_briefing_create :: proc(renderer: ^sdl.Renderer, font: ^ttf.Font, locale: map[string]string, data_dir: string, kind, mission: int) -> Frontend_Briefing {
	b: Frontend_Briefing
	b.initialized=mixer.Init()
	if b.initialized {b.device=mixer.CreateMixerDevice(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK,nil)}
	if b.device!=nil {b.track=mixer.CreateTrack(b.device)}
	for i in 0..<len(b.labels) {
		key:=fmt.tprintf("%s_%d_%d",frontend_campaign_prefix(kind),mission,i+1)
		story,found:=locale[key]
		if !found || story=="" {break}
		b.labels[i]=frontend_label_create_wrapped(renderer,font,story,376,{240,240,240,255})
		// Reading-time fallback also keeps text usable when audio is unavailable.
		b.durations[i]=u64(max(4000,len(story)*65))
		if b.device!=nil {
			path,_:=strings.clone_to_cstring(frontend_briefing_speech_path(data_dir,kind,mission,i+1),context.temp_allocator)
			b.audio[i]=mixer.LoadAudio(b.device,path,false)
			if b.audio[i]!=nil {
				frames:=mixer.GetAudioDuration(b.audio[i])
				if frames>0 {duration:=mixer.AudioFramesToMS(b.audio[i],frames);if duration>0 {b.durations[i]=u64(duration)}}
			} else {fmt.eprintln("Campaign narration unavailable:",path)}
		}
		b.count+=1
	}
	b.started=sdl.GetTicks();b.scroll_started=b.started
	return b
}

frontend_briefing_destroy :: proc(b: ^Frontend_Briefing) {
	if b.track!=nil { _=mixer.StopTrack(b.track,0);mixer.DestroyTrack(b.track) }
	for audio in b.audio {if audio!=nil {mixer.DestroyAudio(audio)}}
	if b.device!=nil {mixer.DestroyMixer(b.device)}
	if b.initialized {mixer.Quit()}
	for &label in b.labels {frontend_label_destroy(&label)}
	b^={}
}

frontend_briefing_update :: proc(b: ^Frontend_Briefing) {
	if b.finished || b.count==0 {return}
	if !b.playing {
		b.started=sdl.GetTicks()
		if b.track!=nil && b.audio[b.current]!=nil && mixer.SetTrackAudio(b.track,b.audio[b.current]) {
			if !mixer.PlayTrack(b.track,0) {fmt.eprintln("Could not play campaign narration:",sdl.GetError())}
		}
		b.playing=true
	}
	if sdl.GetTicks()-b.started>=b.durations[b.current] {
		if b.track!=nil && mixer.TrackPlaying(b.track) {return}
		if b.current+1<b.count {b.current+=1;b.playing=false} else {b.finished=true}
	}
}

frontend_briefing_draw :: proc(renderer: ^sdl.Renderer, b: ^Frontend_Briefing) {
	if b.count==0 {return}
	clip:=sdl.Rect{41,55,376,271}
	_=sdl.SetRenderClipRect(renderer,&clip)
	text_height:=f32(0)
	for i in 0..<b.count {text_height+=b.labels[i].h}
	// Reference footage shows one continuous crawl over the complete story;
	// audio segments do not reset the text to a new page.
	scroll:=min(f32(sdl.GetTicks()-b.scroll_started)*0.0075, max(f32(0),text_height+235))
	y:=320-scroll
	for i in 0..<b.count {frontend_draw_label(renderer,b.labels[i],41,y);y+=b.labels[i].h}
	_=sdl.SetRenderClipRect(renderer,nil)
}
