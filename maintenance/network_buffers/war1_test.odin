package network_buffers

import "core:testing"
import "core:mem"
import "core:os"
import "core:thread"
import "core:sync"
import "core:time"
import "core:strings"
import game "../../games/warcraft1"

// Exercise the actual network I/O thread under the allocator used by the
// embedded launcher. Both successful and broken-pipe replies cross back to
// the UI; all requests/replies must be freed through their owning allocator.
@(test)
warcraft1_network_buffer_ownership :: proc(t: ^testing.T) {

 for broken_pipe in ([]bool{false,true}) {
  backing:=context.allocator
  tracker:mem.Tracking_Allocator
  mem.tracking_allocator_init(&tracker,backing)
  context.allocator=mem.tracking_allocator(&tracker)
  game.online_allocator=context.allocator
  input_read,input_write,e:=os.pipe();testing.expect(t,e==nil)
  output_read,output_write,e2:=os.pipe();testing.expect(t,e2==nil)
  if e!=nil || e2!=nil {return}
  game.online_input=input_write;game.online_output=output_read
  game.online_requests=make([dynamic]game.Online_Queued_Request)
  game.online_replies=make([dynamic][]u8)
  game.online_stopping=false;game.online_busy=false;game.online_poll_active=false
  append(&game.online_requests,game.Online_Queued_Request{bytes=transmute([]u8)strings.clone("{}")})
  if !broken_pipe {_,_=os.write(output_write,transmute([]u8)string("{\"op\":\"browse\",\"ok\":true}\n"))}
  _=os.close(output_write)
  worker:=thread.create_and_start_with_data(nil,game.online_io)
  started:=time.tick_now()
  received:=false
  for time.tick_since(started)<2*time.Second {
   sync.lock(&game.online_mutex);received=len(game.online_replies)>0;sync.unlock(&game.online_mutex)
   if received {break}
   time.sleep(time.Millisecond)
  }
  sync.lock(&game.online_mutex);game.online_stopping=true;sync.unlock(&game.online_mutex)
  thread.join(worker);thread.destroy(worker)
  testing.expect(t,received,"Network reply must reach the UI")
  for bytes in game.online_replies {
   testing.expect(t,strings.contains(string(bytes),"Network helper stopped") if broken_pipe else strings.contains(string(bytes),"browse"))
   delete(bytes)
  }
  delete(game.online_requests);delete(game.online_replies)
  game.online_requests=nil;game.online_replies=nil
  _=os.close(input_read);_=os.close(input_write);_=os.close(output_read)
  testing.expect(t,len(tracker.allocation_map)==0,"Cross-thread buffers must be freed without leaking tracked requests")
  game.online_allocator={};game.online_input=nil;game.online_output=nil
  context.allocator=backing
  mem.tracking_allocator_destroy(&tracker)
 }
}
