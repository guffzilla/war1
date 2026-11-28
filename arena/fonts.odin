package main

import "core:os"
import "core:path/filepath"

account_font_path :: proc(heading: bool) -> string {
 if path,ok:=os.lookup_env("WRA_ARENA_FONT",context.temp_allocator);ok && os.is_file(path) {return path}
 when ODIN_OS==.Windows {
  windows_dir:=os.lookup_env("WINDIR",context.temp_allocator) or_else "C:/Windows"
  path,_:=filepath.join([]string{windows_dir,"Fonts","georgia.ttf" if heading else "segoeui.ttf"},context.temp_allocator)
  return path
 } else when ODIN_OS==.Darwin {
  return "/System/Library/Fonts/Supplemental/Georgia.ttf" if heading else "/System/Library/Fonts/Supplemental/Arial.ttf"
 } else {
  paths:=[3]string{
   "/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf" if heading else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
   "/usr/share/fonts/truetype/liberation2/LiberationSerif-Regular.ttf" if heading else "/usr/share/fonts/truetype/liberation2/LiberationSans-Regular.ttf",
   "/usr/share/fonts/TTF/DejaVuSerif.ttf" if heading else "/usr/share/fonts/TTF/DejaVuSans.ttf",
  }
  for path in paths {if os.is_file(path) {return path}}
  return ""
 }
}
