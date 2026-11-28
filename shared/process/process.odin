package background_process

import "base:runtime"
import "core:os"
import "core:time"

// Runtime helpers must not create or focus a console window. Keep ordinary
// os.Process handles so callers retain their existing pipe/wait/kill behavior.
Start :: proc(desc: os.Process_Desc) -> (os.Process,os.Error) {
 when ODIN_OS==.Windows {return start_windows(desc)} else {return os.process_start(desc)}
}
Exec :: proc(desc: os.Process_Desc,allocator: runtime.Allocator) -> (state: os.Process_State,out,errout: []u8,err: os.Error) {
 stdout_r,stdout_w,pipe_error:=os.pipe();if pipe_error!=nil {return {},nil,nil,pipe_error}
 defer os.close(stdout_r)
 stderr_r,stderr_w,second_error:=os.pipe();if second_error!=nil {os.close(stdout_w);return {},nil,nil,second_error}
 defer os.close(stderr_r)
 child_desc:=desc;child_desc.stdout=stdout_w;child_desc.stderr=stderr_w
 child,start_error:=Start(child_desc)
 os.close(stdout_w);os.close(stderr_w)
 if start_error!=nil {return {},nil,nil,start_error}
 stdout_data,stderr_data: [dynamic]u8
 stdout_data.allocator=allocator;stderr_data.allocator=allocator
 outputs:=[2]^os.File{stdout_r,stderr_r};done:[2]bool
 buffer:[4096]u8
 for !done[0] || !done[1] {
  for stream,i in outputs {
   if done[i] {continue}
   has_data,poll_error:=os.pipe_has_data(stream)
   if poll_error==.EOF || poll_error==.Broken_Pipe {done[i]=true;continue}
   if poll_error!=nil {err=poll_error;break}
   if has_data {
    n,read_error:=os.read(stream,buffer[:])
    if i==0 {append(&stdout_data,..buffer[:n])} else {append(&stderr_data,..buffer[:n])}
    if read_error==.EOF || read_error==.Broken_Pipe {done[i]=true}
    else if read_error!=nil {err=read_error;break}
   }
  }
  if err!=nil {_=os.process_kill(child);break}
  if !done[0] || !done[1] {time.sleep(time.Millisecond)}
 }
 result,wait_error:=os.process_wait(child)
 if err==nil {err=wait_error}
 return result,stdout_data[:],stderr_data[:],err
}
