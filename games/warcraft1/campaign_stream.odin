package warcraft1

import background "../../shared/process"

import "core:os"
import "core:sync"
import "core:thread"
import sdl "vendor:sdl3"

campaign_stream_active: bool
campaign_stream_process: os.Process
campaign_stream_pipe: ^os.File
campaign_stream_thread: ^thread.Thread
campaign_stream_mutex: sync.Mutex
campaign_stream_stopping,campaign_stream_ready,campaign_stream_done: bool
campaign_stream_started: bool
campaign_stream_elapsed: f32
campaign_stream_pixels: []u8
CAMPAIGN_STREAM_FRAME_TIME :: f32(1001.0/30000.0)

campaign_stream_reader :: proc(_: rawptr) {
 frame:=make([]u8,1280*720*4);defer delete(frame)
 defer {sync.lock(&campaign_stream_mutex);campaign_stream_done=true;sync.unlock(&campaign_stream_mutex)}
 for {
  sync.lock(&campaign_stream_mutex);stop:=campaign_stream_stopping;ready:=campaign_stream_ready;sync.unlock(&campaign_stream_mutex)
  if stop {return}
  if ready {sdl.Delay(1);continue}
  at:=0
  for at<len(frame) {n,err:=os.read(campaign_stream_pipe,frame[at:]);if err!=nil || n==0 {return};at+=n}
  sync.lock(&campaign_stream_mutex)
  copy(campaign_stream_pixels,frame);campaign_stream_ready=true
  sync.unlock(&campaign_stream_mutex)
 }
}
campaign_stream_start :: proc() -> bool {
 read_end,write_end,err:=os.pipe();if err!=nil {return false}
 process,start_error:=background.Start(os.Process_Desc{command=[]string{"war1-network.exe","stream-media","--data-dir",DATA_DIR},stdout=write_end})
 os.close(write_end)
 if start_error!=nil {os.close(read_end);return false}
 campaign_stream_pipe=read_end;campaign_stream_process=process
 campaign_stream_pixels=make([]u8,1280*720*4)
 campaign_stream_ready,campaign_stream_done,campaign_stream_stopping,campaign_stream_started=false,false,false,false
 campaign_stream_elapsed=0;campaign_stream_active=true
 campaign_briefing_texture=sdl.CreateTexture(game_renderer,.RGBA32,.STREAMING,1280,720)
 if campaign_briefing_texture==nil {campaign_stream_stop();return false}
 // Initialize the first frame instead of displaying uninitialized texture data.
 _=sdl.UpdateTexture(campaign_briefing_texture,nil,raw_data(campaign_stream_pixels),1280*4)
 campaign_stream_thread=thread.create_and_start_with_data(nil,campaign_stream_reader,name="campaign movie")
 if campaign_stream_thread==nil {campaign_stream_stop();return false}
 return true
}
campaign_stream_update :: proc(dt: f32) {
 campaign_stream_elapsed+=dt
 sync.lock(&campaign_stream_mutex)
 if campaign_stream_ready && (!campaign_stream_started || campaign_stream_elapsed>=CAMPAIGN_STREAM_FRAME_TIME) {
  _=sdl.UpdateTexture(campaign_briefing_texture,nil,raw_data(campaign_stream_pixels),1280*4)
  campaign_stream_ready=false
  campaign_stream_elapsed=max(0,campaign_stream_elapsed-CAMPAIGN_STREAM_FRAME_TIME) if campaign_stream_started else 0
  campaign_stream_started=true
 }
 finished:=campaign_stream_done && !campaign_stream_ready
 sync.unlock(&campaign_stream_mutex)
 if finished {campaign_stream_stop();campaign_briefing_video_complete=true}
}
campaign_stream_stop :: proc() {
 if !campaign_stream_active {return}
 sync.lock(&campaign_stream_mutex);campaign_stream_stopping=true;sync.unlock(&campaign_stream_mutex)
 _=os.process_kill(campaign_stream_process)
 if campaign_stream_thread!=nil {thread.join(campaign_stream_thread);thread.destroy(campaign_stream_thread);campaign_stream_thread=nil}
 _,_=os.process_wait(campaign_stream_process)
 os.close(campaign_stream_pipe);campaign_stream_pipe=nil;campaign_stream_process={}
 delete(campaign_stream_pixels);campaign_stream_pixels=nil;campaign_stream_active=false
}
