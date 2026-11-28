package background_process

import "core:os"
import "core:strings"
import win32 "core:sys/windows"

// Apply the Windows argv escaping rules, including empty arguments and
// backslashes immediately preceding a quote or the final delimiter.
command_line :: proc(args: []string) -> string {
 b:=strings.builder_make(context.temp_allocator)
 for arg,i in args {
  if i>0 {strings.write_byte(&b,' ')}
  strings.write_byte(&b,'"');slashes:=0
  for ch in transmute([]u8)arg {
   if ch=='\\' {slashes+=1;continue}
   repeats:=slashes
   if ch=='"' {repeats=slashes*2+1}
   for _ in 0..<repeats {strings.write_byte(&b,'\\')}
   strings.write_byte(&b,ch);slashes=0
  }
  for _ in 0..<slashes*2 {strings.write_byte(&b,'\\')}
  strings.write_byte(&b,'"')
 }
 return strings.to_string(b)
}
start_windows :: proc(desc: os.Process_Desc) -> (os.Process,os.Error) {
 if len(desc.command)==0 {return {},os.Platform_Error(87)}
 null:=win32.CreateFileW(win32.L("NUL"),win32.GENERIC_READ|win32.GENERIC_WRITE,win32.FILE_SHARE_READ|win32.FILE_SHARE_WRITE,nil,win32.OPEN_EXISTING,win32.FILE_ATTRIBUTE_NORMAL,nil)
 if null==win32.INVALID_HANDLE_VALUE {return {},os.Platform_Error(win32.GetLastError())}
 defer win32.CloseHandle(null)
 handles:[3]win32.HANDLE
 defer {for handle in handles {if handle!=nil {win32.CloseHandle(handle)}}}
 streams:=[3]^os.File{desc.stdin,desc.stdout,desc.stderr}
 current:=win32.GetCurrentProcess()
 for file,i in streams {
  source:=null;if file!=nil {source=win32.HANDLE(os.fd(file))}
  if !win32.DuplicateHandle(current,source,current,&handles[i],0,true,win32.DUPLICATE_SAME_ACCESS) {return {},os.Platform_Error(win32.GetLastError())}
 }
 environment: rawptr
 if desc.env!=nil {
  b:=strings.builder_make(context.temp_allocator)
  for entry in desc.env {strings.write_string(&b,entry);strings.write_byte(&b,0)}
  strings.write_byte(&b,0)
  environment=raw_data(win32.utf8_to_utf16(strings.to_string(b)))
 }
 cwd:=win32.utf8_to_wstring(desc.working_dir) if desc.working_dir!="" else nil
 startup:=win32.STARTUPINFOW{cb=size_of(win32.STARTUPINFOW),dwFlags=win32.STARTF_USESTDHANDLES|win32.STARTF_USESHOWWINDOW,wShowWindow=u16(win32.SW_HIDE),hStdInput=handles[0],hStdOutput=handles[1],hStdError=handles[2]}
 info:win32.PROCESS_INFORMATION
 flags:u32=win32.CREATE_UNICODE_ENVIRONMENT|win32.NORMAL_PRIORITY_CLASS|win32.CREATE_NO_WINDOW
 if !win32.CreateProcessW(nil,win32.utf8_to_wstring(command_line(desc.command)),nil,nil,true,flags,environment,cwd,&startup,&info) {return {},os.Platform_Error(win32.GetLastError())}
 win32.CloseHandle(info.hThread)
 return os.Process{pid=int(info.dwProcessId),handle=uintptr(info.hProcess)},nil
}
