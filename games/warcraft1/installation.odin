package warcraft1

import "base:runtime"
import "core:c"
import "core:crypto/sha2"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:sync"
import sdl "vendor:sdl3"

// This embedded document contains filenames, lengths and fingerprints only.
// It contains no artwork, sound, maps, scripts, executables or purchase evidence.
INSTALLATION_PROFILE :: #load("../../content/remastered-profile.json", string)
Installation_File :: struct {path: string,bytes: i64,simulation: bool,sha256: string}
Installation_Profile :: struct {schema: int,id,simulation_id,edition,build: string,files: []Installation_File}
Installation_Settings :: struct {version: int,data_path,profile: string}
installation_profile_id: string
installation_simulation_id: string
installation_options_dialog: Installation_Dialog
installation_options_location: [32768]u8
installation_options_choosing: bool
installation_options_default: string
installation_options_status: string

installation_options_label :: proc() -> string {
 if installation_options_default=="" {
  saved:=installation_load_path()
  installation_options_default=strings.clone(saved if saved!="" else DATA_DIR)
 }
 path:=installation_options_default
 // Keep the drive and the last portion of long paths visible in the menu.
 if len(path)>72 {
  start:=len(path)-66
  for start<len(path) && path[start]&0xc0==0x80 {start+=1}
  prefix:=path[:3] if len(path)>2 && path[1]==':' else ""
  return fmt.tprintf("%s...%s",prefix,path[start:])
 }
 return path
}
installation_options_browse :: proc() {
 if installation_options_choosing {return}
 _=installation_options_label()
 sync.lock(&installation_options_dialog.mutex)
 installation_options_dialog.done=false;installation_options_dialog.failed=false;installation_options_dialog.path={}
 sync.unlock(&installation_options_dialog.mutex)
 installation_options_choosing=true;installation_options_status=""
 installation_options_location={}
 copy(installation_options_location[:len(installation_options_location)-1],installation_options_default)
 sdl.ShowOpenFolderDialog(installation_dialog_callback,&installation_options_dialog,game_window,cast(cstring)&installation_options_location[0],false)
}
installation_options_poll :: proc() {
 if !installation_options_choosing {return}
 sync.lock(&installation_options_dialog.mutex)
 done:=installation_options_dialog.done;failed:=installation_options_dialog.failed
 selected:=""
 if done {selected=strings.clone(net_buffer_string(installation_options_dialog.path[:]),context.temp_allocator)}
 sync.unlock(&installation_options_dialog.mutex)
 if !done {return}
 installation_options_choosing=false
 if failed {installation_options_status="Folder chooser unavailable. Please try again.";return}
 if selected=="" {return}
 profile: Installation_Profile
 if json.unmarshal(transmute([]u8)INSTALLATION_PROFILE,&profile,allocator=context.temp_allocator)!=nil || !installation_profile_valid(profile) {installation_options_status="Could not read the compatibility profile.";return}
 candidate:=installation_root(selected)
 ok,details:=installation_validate(candidate,profile,false)
 if !ok {
  installation_options_status="That folder is incomplete or incompatible."
  text,_:=strings.clone_to_cstring(fmt.tprintf("The installation folder was not changed.\n\n%s\nChoose the Remastered installation folder, x86 folder, or data folder.",details),context.temp_allocator)
  _=sdl.ShowSimpleMessageBox({.WARNING},"War1Arena - Game Installation",text,game_window)
  return
 }
 if !installation_save_path(candidate,profile.id) {installation_options_status="Could not save this folder. Please try again.";return}
 delete(installation_options_default);installation_options_default=strings.clone(candidate)
 installation_options_status="Saved. Restart to use this installation."
 // Keep this process on its validated active installation; loaded textures,
 // audio, simulation tables and any multiplayer worker share that identity.
}

installation_hex :: proc(hash: [32]u8) -> string {
 hex: [64]u8;alphabet:="0123456789abcdef"
 for byte,i in hash {hex[i*2]=alphabet[byte>>4];hex[i*2+1]=alphabet[byte&15]}
 return strings.clone(string(hex[:]),context.temp_allocator)
}
installation_profile_valid :: proc(profile: Installation_Profile) -> bool {
 if profile.schema!=1 || len(profile.id)<1 || len(profile.id)>96 || len(profile.files)==0 || len(profile.simulation_id)!=64 {return false}
 for ch in profile.id {if !(ch>='a' && ch<='z' || ch>='0' && ch<='9' || ch=='-' || ch=='_') {return false}}
 files:=make([]Installation_File,len(profile.files),context.temp_allocator);copy(files,profile.files)
 slice.sort_by(files,proc(a,b: Installation_File) -> bool {return a.path<b.path})
 state: sha2.Context_256;sha2.init_256(&state);count:=0
 for file,i in files {
  if file.path=="" || file.bytes<0 || strings.has_prefix(file.path,"/") || strings.contains(file.path,"\\") || strings.contains(file.path,":") || strings.contains(file.path,"..") || strings.contains(file.path,"\x00") || (i>0 && files[i-1].path==file.path) {return false}
  if !file.simulation {continue}
  if len(file.sha256)!=64 {return false}
  for ch in file.sha256 {if !(ch>='0' && ch<='9' || ch>='a' && ch<='f') {return false}}
  record:=fmt.tprintf("%s\x00%d\x00%s\n",file.path,file.bytes,file.sha256)
  sha2.update(&state,transmute([]u8)record);count+=1
 }
 hash: [32]u8;sha2.final(&state,hash[:])
 return count>0 && installation_hex(hash)==profile.simulation_id
}

installation_headless :: proc() -> bool {
 for arg in os.args[1:] {
  if arg=="--server-worker" || arg=="--selfcheck" || arg=="--check-install" || (strings.has_prefix(arg,"--") && strings.has_suffix(arg,"-check")) {return true}
 }
 return false
}
installation_has_arg :: proc(value: string) -> bool {for arg in os.args[1:] {if arg==value {return true}};return false}
installation_join :: proc(root,relative: string) -> string {path,_:=filepath.join([]string{root,relative},context.temp_allocator);return path}
installation_root :: proc(selected: string) -> string {
 absolute,err:=filepath.abs(selected,context.temp_allocator);if err!=nil {return ""}
 // Normalize a candidate without reading account or launcher databases.
 for suffix in ([3]string{"","x86/data","data"}) {
  candidate:=installation_join(absolute,suffix)
  if os.is_file(installation_join(candidate,"scripts/script.bin")) && os.is_dir(installation_join(candidate,"maps")) {return candidate}
 }
 return absolute
}
installation_validate :: proc(root: string,profile: Installation_Profile,worker: bool) -> (ok: bool,details: string) {
 issues,count:="",0
 for file in profile.files {
  if worker && !file.simulation {continue}
  path:=installation_join(root,file.path)
  info,err:=os.stat(path,context.temp_allocator)
  issue:=""
  if err!=nil || info.type!=.Regular {issue="Missing: "} else if file.simulation && info.size!=file.bytes {issue="Different version or incomplete file: "} else if file.sha256!="" {
   data,read_error:=os.read_entire_file(path,context.allocator)
   if read_error!=nil {issue="Cannot read: "} else {
    hash: [32]u8;state: sha2.Context_256;sha2.init_256(&state);sha2.update(&state,data);sha2.final(&state,hash[:])
    if installation_hex(hash)!=file.sha256 {issue="Unsupported or modified simulation content: "}
   }
   delete(data)
  } else {
   // Check that presentation files are readable too, without reading hundreds
   // of MB of graphics/audio at every startup. SDL decodes them during loading.
   f,open_error:=os.open(path)
   if open_error!=nil {issue="Cannot read: "} else {header: [16]u8;n,read_error:=os.read(f,header[:min(16,int(file.bytes))]);os.close(f);if read_error!=nil && read_error!=.EOF || n==0 {issue="Cannot read: "}}
  }
  if issue!="" {count+=1;if count<=5 {issues=fmt.tprintf("%s%s%s\n",issues,issue,file.path)}}
 }
 if count>5 {issues=fmt.tprintf("%s...and %d other files.\n",issues,count-5)}
 return count==0,issues
}
installation_settings_path :: proc() -> string {
 raw:=sdl.GetPrefPath("wcarena","War1Arena");if raw==nil {return ""};defer sdl.free(raw)
 return installation_join(string(cstring(raw)),"installation.json")
}
installation_load_path :: proc() -> string {
 path:=installation_settings_path();if path=="" {return ""}
 info,stat_error:=os.stat(path,context.temp_allocator);if stat_error!=nil || info.size>32768 {return ""}
 data,err:=os.read_entire_file(path,context.temp_allocator);if err!=nil || len(data)>32768 {return ""}
 settings: Installation_Settings
 if json.unmarshal(data,&settings,allocator=context.temp_allocator)!=nil || settings.version!=1 {return ""}
 return settings.data_path
}
installation_save_path :: proc(path,profile: string) -> bool {
 target:=installation_settings_path();if target=="" {return false}
 bytes,err:=json.marshal(Installation_Settings{1,path,profile},allocator=context.temp_allocator);if err!=nil {return false}
 // A damaged settings file triggers setup again; it never changes game data.
 return os.write_entire_file(target,bytes)==nil
}
Installation_Dialog :: struct {mutex: sync.Mutex,done,failed: bool,path: [32768]u8}
installation_dialog_callback :: proc "c"(userdata: rawptr,files: [^]cstring,filter: c.int) {
 context=runtime.default_context()
 state:=cast(^Installation_Dialog)userdata
 sync.lock(&state.mutex)
 state.failed=files==nil
 if files!=nil && files[0]!=nil {
  selected:=string(files[0])
  if len(selected)>=len(state.path) {state.failed=true} else {copy(state.path[:],selected)}
 }
 state.done=true;sync.unlock(&state.mutex)
}
installation_choose :: proc(default_path: string) -> (path: string,failed: bool) {
 state: Installation_Dialog
 location: cstring
 if default_path!="" {location,_=strings.clone_to_cstring(default_path,context.temp_allocator)}
 sdl.ShowOpenFolderDialog(installation_dialog_callback,&state,nil,location,false)
 for {
  sync.lock(&state.mutex);done:=state.done;sync.unlock(&state.mutex)
  if done {break}
  sdl.PumpEvents();sdl.Delay(16)
 }
 return strings.clone(net_buffer_string(state.path[:]),context.temp_allocator),state.failed
}
installation_prompt :: proc(message: string) -> int {
 text,_:=strings.clone_to_cstring(message,context.temp_allocator)
 buttons:=[3]sdl.MessageBoxButtonData{{flags={.ESCAPEKEY_DEFAULT},buttonID=0,text="Exit"},{buttonID=1,text="Browse"},{flags={.RETURNKEY_DEFAULT},buttonID=2,text="Scan"}}
 box:=sdl.MessageBoxData{flags={.INFORMATION},title="War1Arena - Game Installation",message=text,numbuttons=3,buttons=&buttons[0]}
 selected: c.int
 if !sdl.ShowMessageBox(box,&selected) {return 0};return int(selected)
}
installation_confirm_found :: proc(path: string) -> int {
 text,_:=strings.clone_to_cstring(fmt.tprintf("Found a compatible Warcraft I Remastered installation:\n\n%s\n\nUse this installation, or choose a different folder?",path),context.temp_allocator)
 buttons:=[3]sdl.MessageBoxButtonData{{flags={.ESCAPEKEY_DEFAULT},buttonID=0,text="Exit"},{buttonID=1,text="Choose Folder"},{flags={.RETURNKEY_DEFAULT},buttonID=2,text="Use This Installation"}}
 box:=sdl.MessageBoxData{flags={.INFORMATION},title="War1Arena - Game Installation",message=text,numbuttons=3,buttons=&buttons[0]}
 selected:c.int
 if !sdl.ShowMessageBox(box,&selected) {return 0};return int(selected)
}
installation_use_path :: proc(candidate: string,profile: Installation_Profile,remember: bool) {
 DATA_DIR=strings.clone(fmt.tprintf("%s/",candidate));DATA_ROOT=fmt.aprintf("%shd/units/",DATA_DIR)
 installation_profile_id=strings.clone(profile.id);installation_simulation_id=strings.clone(profile.simulation_id)
 if remember && !installation_save_path(candidate,profile.id) {_=sdl.ShowSimpleMessageBox({.WARNING},"War1Arena", "The installation works, but its location could not be saved.\nYou may need to select it again next time.",nil)}
}
configure_data_directory :: proc() -> bool {
 profile: Installation_Profile
 if json.unmarshal(transmute([]u8)INSTALLATION_PROFILE,&profile,allocator=context.temp_allocator)!=nil || !installation_profile_valid(profile) {fmt.println("Invalid built-in compatibility profile");return false}
 worker:=installation_has_arg("--server-worker")
 headless:=installation_headless()
 requested:=os.get_env("WAR1ARENA_DATA",context.temp_allocator)
 explicit:=requested!=""
 for index:=1;index<len(os.args);index+=1 {
  arg:=os.args[index]
  if strings.has_prefix(arg,"--data-dir=") {requested=arg[len("--data-dir="):];explicit=true}
  else if arg=="--data-dir" {if index+1>=len(os.args) {fmt.println("Missing path after --data-dir");return false};index+=1;requested=os.args[index];explicit=true}
 }
 force_picker:=installation_has_arg("--select-install")
 if headless && force_picker {fmt.println("--select-install requires graphical startup");return false}
 if explicit && requested=="" {fmt.println("Game data path is empty");return false}
 if !explicit {if headless {requested="Warcraft I Remastered/x86/data"} else {requested=installation_load_path()}}
 problem:=""
 if requested!="" && !force_picker {
  candidate:=installation_root(requested);ok,details:=installation_validate(candidate,profile,worker)
  if ok {installation_use_path(candidate,profile,false);return true}
  problem=details
 }
 if headless {fmt.println("Unsupported or incomplete Warcraft I Remastered installation:",requested);fmt.println(problem);fmt.println("Pass --data-dir <installation-root-or-x86/data>. Classic-only content is unsupported. This checks compatibility, not ownership.");return false}
 if !explicit && !force_picker {if found:=installation_scan(profile,requested);found!="" {
  choice:=installation_confirm_found(found)
  if choice==0 {return false}
  if choice==2 {installation_use_path(found,profile,true);return true}
  requested=found;force_picker=true
 }}
 message:="Locate Warcraft I Remastered.\n\nScan common installation folders, or browse to the game's\nmain folder, x86 folder, or data folder.\n\nYour files stay in their installation.\nClassic-only installations are not supported yet."
 if problem!="" {message=fmt.tprintf("This installation needs different or missing game files.\n\n%s\nScan for another installation, or browse to its folder.",problem)}
 for {
  action:=1 if force_picker else installation_prompt(message)
  force_picker=false
  if action==0 {return false}
  if action==2 {
   found:=installation_scan(profile,requested)
   if found!="" {
    choice:=installation_confirm_found(found)
    if choice==0 {return false}
    if choice==2 {installation_use_path(found,profile,true);return true}
    requested=found;force_picker=true;continue
   }
   message="No compatible Warcraft I Remastered installation was found.\n\nThe scan checks registered installs and common game folders\non local drives. Browse if you installed it somewhere else.\n\nClassic-only installations are not supported yet."
   continue
  }
  selected,failed:=installation_choose(requested)
  if failed {message="The folder picker could not open. Try again, or start War1Arena with --data-dir followed by your installation path.";continue}
  if selected=="" {return false}
  candidate:=installation_root(selected);ok,details:=installation_validate(candidate,profile,false)
  if !ok {requested=selected;message=fmt.tprintf("This folder does not contain the required Remastered files.\n\n%s\nScan for the installation, or browse to its main folder.",details);continue}
  installation_use_path(candidate,profile,true)
  return true
 }
}
