package warcraft2

import "core:os"
import "core:sync"
import "core:thread"
import "core:time"

// A single buffered frame keeps decoder startup and pipe reads off the UI
// thread without decoding an entire movie into memory. The main thread owns
// the state until it stops the decoder process and joins this reader.
Frontend_Movie_Stream :: struct {
 source: ^os.File,
 pixels: []u8,
 mutex: sync.Mutex,
 ready,done,stopping: bool,
}

frontend_movie_reader :: proc(raw: rawptr) {
 stream:=cast(^Frontend_Movie_Stream)raw
 for {
  sync.lock(&stream.mutex)
  stopping,ready:=stream.stopping,stream.ready
  sync.unlock(&stream.mutex)
  if stopping {return}
  if ready {time.sleep(time.Millisecond);continue}
  // Once ready is cleared, the main thread does not touch pixels until
  // this complete frame has been published under the mutex.
  if !frontend_read_video_frame(stream.source,stream.pixels) {
   sync.lock(&stream.mutex);stream.done=true;sync.unlock(&stream.mutex)
   return
  }
  sync.lock(&stream.mutex);stream.ready=true;sync.unlock(&stream.mutex)
 }
}

frontend_movie_start_reader :: proc(stream: ^Frontend_Movie_Stream) -> ^thread.Thread {
 return thread.create_and_start_with_data(stream,frontend_movie_reader,name="Warcraft II movie decoder")
}
