package warcraft1

import "core:os"
import "core:path/filepath"
import "core:strings"
import sdl "vendor:sdl3"

installation_add_candidate :: proc(candidates: ^[dynamic]string,path: string) {
 clean:=strings.trim(strings.trim_space(path),"\"")
 if clean=="" {return}
 absolute,err:=filepath.abs(clean,context.temp_allocator);if err!=nil {return}
 for existing in candidates^ {if strings.equal_fold(existing,absolute) {return}}
 if len(candidates^)<512 {append(candidates,absolute)}
}
when ODIN_OS!=.Windows {
 installation_platform_candidates :: proc(candidates: ^[dynamic]string) {}
}
installation_scan :: proc(profile: Installation_Profile,selected: string) -> string {
 candidates:=make([dynamic]string,0,64,context.temp_allocator)
 // Registered installs take priority over local development copies.
 installation_platform_candidates(&candidates)
 installation_add_candidate(&candidates,selected)
 installation_add_candidate(&candidates,installation_load_path())
 installation_add_candidate(&candidates,"Warcraft I Remastered")
 for variable in ([4]string{"ProgramFiles(x86)","ProgramFiles","USERPROFILE","HOME"}) {
  base:=os.get_env(variable,context.temp_allocator);if base=="" {continue}
  if variable=="USERPROFILE" || variable=="HOME" {
   installation_add_candidate(&candidates,installation_join(base,"Games/Warcraft I Remastered"))
   installation_add_candidate(&candidates,installation_join(base,"Desktop/Warcraft I Remastered"))
  } else {installation_add_candidate(&candidates,installation_join(base,"Warcraft I Remastered"))}
 }
 checked:=make(map[string]bool,context.temp_allocator)
 for candidate in candidates {
  root:=installation_root(candidate)
  if !os.is_file(installation_join(root,"scripts/script.bin")) {continue}
  key:=strings.to_lower(root,context.temp_allocator)
  if checked[key] {continue};checked[key]=true
  sdl.PumpEvents()
  if ok,_:=installation_validate(root,profile,false);ok {return root}
 }
 return ""
}
