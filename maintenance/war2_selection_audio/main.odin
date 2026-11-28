package main
import "core:os"
import "core:fmt"
import "core:encoding/json"
import "core:strings"
import w "../../games/warcraft2"
import mixer "vendor:sdl3/mixer"
main :: proc() {
 if len(os.args)!=3 {os.exit(2)}
 raw,e:=os.read_entire_file(os.args[1],context.temp_allocator);if e!=nil {os.exit(1)}
 trace:struct{source_sha256:string,cases:[]struct{kind:u8,ctx:u16,before,after:u32,expected:int},buildings:[]struct{kind,owner:u8,ready,burning:bool,expected:int}}
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.cases)!=14848 {os.exit(1)}
 ids:[355]bool
 for c in trace.cases {rng:=c.before;actual:=w.native_unit_what_sound_id(c.kind,&rng,c.ctx);if actual!=c.expected || rng!=c.after {fmt.eprintln("Selection callback differs",c,actual,rng);os.exit(1)};if actual>0 {ids[actual]=true}}
 if len(trace.buildings)!=468 {os.exit(1)}
 for c in trace.buildings {rng:=u32(1);actual:=w.native_selection_sound_id({kind=c.kind,owner=c.owner},0,&rng,c.ready,c.burning);if actual!=c.expected || rng!=1 {fmt.eprintln("Building selection differs",c,actual);os.exit(1)};if actual>0 {ids[actual]=true}}
 temporary_path:=strings.clone(os.args[2],context.temp_allocator)
 audio:=w.game_audio_create(temporary_path);defer w.game_audio_destroy(&audio)
 free_all(context.temp_allocator)
 if audio.device==nil || audio.voice_track==nil {fmt.eprintln("Audio device/selection track failed");os.exit(1)}
 count:=0
 for bank in 0..<2 {for yes,id in ids {if yes {if w.game_audio_load_sample(&audio,bank,id)==nil {fmt.eprintln("Missing selection sample",bank,id);os.exit(1)};count+=1}}}
 if !w.game_audio_play_selection(&audio,0,{kind=2,owner=0},0) || !mixer.TrackPlaying(audio.voice_track) {fmt.eprintln("Selection playback failed");os.exit(1)}
 fmt.printf("PASS %d original selection callback/RNG cases and %d building/ownership states; %d bank/sample decodes; independent audio initialization and selection track playback.\n",len(trace.cases),len(trace.buildings),count)
}
