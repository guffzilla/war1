package main

import "core:encoding/json"
import "core:c"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import background "../shared/process"
import warcraft1 "../games/warcraft1"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

War2_Installation :: struct {data_dir,runtime_dir: string}
war2_installation: War2_Installation

war2_installation_apply :: proc(value:War2_Installation) {
 war2_installation=value
 games[1].working_directory=strings.clone(value.runtime_dir)
 arguments:=make([]string,2)
 arguments[0]="--data-dir";arguments[1]=strings.clone(value.data_dir)
 games[1].arguments=arguments
}

war2_installation_file :: proc() -> string {
 if configured:=os.get_env("WRA_WAR2_CONFIG",context.temp_allocator);configured!="" {return resolve(configured)}
 pref:=sdl.GetPrefPath("wcarena","Warcraft Arena");if pref==nil {return ""};defer sdl.free(pref)
 return filepath.join([]string{string(cstring(pref)),"war2-installation.json"},context.temp_allocator) or_else ""
}
war2_installation_load :: proc() {
 path:=war2_installation_file();if path=="" {return}
 raw,err:=os.read_entire_file(path,context.temp_allocator)
 if err==nil {_=json.unmarshal(raw,&war2_installation)}
 if war2_installation.runtime_dir!="" {war2_installation_apply(war2_installation)}
}
war2_installed_runtime :: proc(path:string) -> bool {
 return os.is_file(fmt.tprintf("%s/analysis/units/rules.json",path)) && os.is_file(fmt.tprintf("%s/analysis/units/0-hd.json",path)) && os.is_file(fmt.tprintf("%s/analysis/terrain/0.cv4",path))
}
war2_setup_prompt :: proc(message:string,found:bool) -> int {
 text,_:=strings.clone_to_cstring(message,context.temp_allocator)
 buttons:=[3]sdl.MessageBoxButtonData{{flags={.ESCAPEKEY_DEFAULT},buttonID=0,text="Cancel"},{buttonID=1,text="Choose Folder"},{flags={.RETURNKEY_DEFAULT},buttonID=2,text="Use Installation" if found else "Scan"}}
 box:=sdl.MessageBoxData{flags={.INFORMATION},window=arena_window,title="Warcraft Arena - Warcraft II Installation",message=text,numbuttons=3,buttons=&buttons[0]}
 answer:c.int;if !sdl.ShowMessageBox(box,&answer) {return 0};return int(answer)
}

// Keep the window responsive while the isolated helper prepares installed art.
// Both streams are drained and bounded; cancelling terminates the helper's
// process job, including its Python child, and releases the preparation lock.
war2_prepare_content :: proc(command:[]string) -> (result:War2_Installation,error:string) {
 out_r,out_w,e:=os.pipe();if e!=nil {return {},"Could not create preparation output pipe."};defer os.close(out_r)
 err_r,err_w,e2:=os.pipe();if e2!=nil {os.close(out_w);return {},"Could not create preparation error pipe."};defer os.close(err_r)
 child,start_error:=background.Start(os.Process_Desc{command=command,stdout=out_w,stderr=err_w})
 os.close(out_w);os.close(err_w)
 if start_error!=nil {return {},"Could not start the content preparation helper."}
 if !ttf.Init() {_=os.process_kill(child);_,_=os.process_wait(child);return {},"Could not initialize preparation display."};defer ttf.Quit()
 renderer=sdl.CreateRenderer(arena_window,nil)
 if renderer==nil {_=os.process_kill(child);_,_=os.process_wait(child);return {},"Could not initialize preparation renderer."};defer sdl.DestroyRenderer(renderer)
 _=sdl.SetRenderLogicalPresentation(renderer,1280,800,.LETTERBOX)
 path,_:=strings.clone_to_cstring(account_font_path(false),context.temp_allocator)
 fonts[1]=ttf.OpenFont(path,20);defer {if fonts[1]!=nil {ttf.CloseFont(fonts[1])}}
 engine=ttf.CreateRendererTextEngine(renderer);defer {if engine!=nil {ttf.DestroyRendererTextEngine(engine)}}
 outputs:=[2]^os.File{out_r,err_r};done:[2]bool;data:[2][dynamic]u8;defer {for bytes in data {delete(bytes)}}
 buffer:[4096]u8;cancelled:=false;start:=sdl.GetTicks()
 for !done[0] || !done[1] {
  event:sdl.Event
  for sdl.PollEvent(&event) {if event.type==.QUIT || event.type==.KEY_DOWN && event.key.scancode==.ESCAPE {cancelled=true}}
  if sdl.GetTicks()-start>16*60*1000 {cancelled=true}
  if cancelled {_=os.process_kill(child);break}
  for stream,i in outputs {
   if done[i] {continue}
   available,poll_error:=os.pipe_has_data(stream)
   if poll_error==.EOF || poll_error==.Broken_Pipe {done[i]=true;continue}
   if poll_error!=nil {cancelled=true;break}
   if available {
    n,read_error:=os.read(stream,buffer[:]);if len(data[i])+n<=65536 {append(&data[i],..buffer[:n])}
    if read_error!=nil {done[i]=true}
   }
  }
  _=sdl.SetRenderDrawColor(renderer,12,18,29,255);_=sdl.RenderClear(renderer)
  if engine!=nil && fonts[1]!=nil {
   label("Preparing Warcraft II",640,280,1,ivory,true)
   label("Reading graphics and rules from your installed game.",640,330,1,gold,true)
   label(fmt.tprintf("%d seconds elapsed - Escape to cancel",(sdl.GetTicks()-start)/1000),640,380,1,muted,true)
  }
  box({390,430,500,4},{35,43,51});box({390+f32((sdl.GetTicks()-start)%2000)/2000*400,430,100,4},gold)
  _=sdl.RenderPresent(renderer);sdl.Delay(16)
 }
 if cancelled {_=os.process_kill(child)}
 state,wait_error:=os.process_wait(child)
 if cancelled {return {},"Warcraft II preparation cancelled. Choose Warcraft II to retry."}
 if wait_error!=nil || state.exit_code!=0 {return {},fmt.aprintf("Preparation failed: %s",strings.trim_space(string(data[1][:])))}
 if json.unmarshal(data[0][:],&result)!=nil {return {},"Preparation returned an invalid result."}
 return result,""
}

war2_installation_ensure :: proc() -> bool {
 // Existing configured development runtimes remain usable. Fresh packages
 // have neither atlases nor a saved installation and enter discovery below.
 helper:=resolve("war1-network.exe" when ODIN_OS==.Windows else "war1-network");defer delete(helper)
 candidate:=war2_installation.data_dir
 if war2_installed_runtime(games[1].working_directory) {
  candidate=os.get_env("WAR2ARENA_DATA",context.temp_allocator)
  if candidate=="" {candidate=fmt.tprintf("%s/Warcraft II Remastered/x86/Data",games[1].working_directory)}
  for argument,i in games[1].arguments {
   if argument=="--data-dir" && i+1<len(games[1].arguments) {candidate=games[1].arguments[i+1]}
   if strings.has_prefix(argument,"--data-dir=") {candidate=argument[len("--data-dir="):]}
  }
  state,_,_,error:=background.Exec(os.Process_Desc{command=[]string{helper,"locate-war2","-candidate",candidate}},context.temp_allocator)
  if error==nil && state.exit_code==0 {return true}
 }
 message:="Warcraft II requires a compatible Warcraft II Remastered installation. Scan for it or choose its installation folder."
 for {
  args:=make([dynamic]string,0,4,context.temp_allocator);append(&args,helper,"locate-war2")
  if candidate!="" {append(&args,"-candidate",candidate)}
  state,out,errout,err:=background.Exec(os.Process_Desc{command=args[:]},context.temp_allocator)
  found:War2_Installation
  located:=err==nil && state.exit_code==0 && json.unmarshal(out,&found,allocator=context.temp_allocator)==nil && found.data_dir!=""
  if located {message=fmt.tprintf("Found Warcraft II Remastered:\n\n%s\n\nPrepare graphics locally from this installation?",found.data_dir)} else if len(errout)>0 {message=fmt.tprintf("%s\n\nChoose the installation folder, x86, or Data folder.",strings.trim_space(string(errout)))}
  choice:=war2_setup_prompt(message,located)
  if choice==0 {status="Warcraft II installation cancelled.";return false}
  if choice==1 {path,failed:=warcraft1.installation_choose(candidate);if !failed && path!="" {candidate=path};continue}
  if !located {candidate="";continue}
  config_path:=war2_installation_file();if config_path=="" {status="Could not locate your application data folder.";return false}
  if os.make_directory(filepath.dir(config_path))!=nil && !os.is_directory(filepath.dir(config_path)) {status="Could not create the installation settings folder.";return false}
  runtime_dir:=fmt.tprintf("%s/Runtime/warcraft2",filepath.dir(config_path))
  result,error:=war2_prepare_content([]string{helper,"prepare-war2","-data-dir",found.data_dir,"-runtime-dir",runtime_dir})
  if error!="" {status=error;return false}
  raw,encode_error:=json.marshal(result,allocator=context.temp_allocator)
  if encode_error!=nil || os.write_entire_file(config_path,raw)!=nil {status="Prepared Warcraft II, but could not save its installation location.";return false}
  war2_installation_apply(result)
  return true
 }
}
