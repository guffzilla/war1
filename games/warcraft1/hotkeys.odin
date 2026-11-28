package warcraft1

import "core:strings"
import hk "../../shared/hotkeys"
import sdl "vendor:sdl3"

command_hotkeys: hk.Profile
command_hotkey_editor: hk.Editor

hotkeys_ensure :: proc(load_saved: bool=true) {
 if command_hotkeys.ready {return}
 hk.Init(&command_hotkeys,"war1-hotkeys.json")
 for profile,card in NATIVE_COMMAND_PROFILES {
  for i in 0..<int(profile.count) {
   record:=NATIVE_COMMAND_RECORDS[profile.records[i]]
   key:=sdl.Scancode.UNKNOWN
   for scan in 0..<512 {if native_hotkey_matches(record.hotkey,sdl.Scancode(scan)) {key=sdl.Scancode(scan);break}}
   label,_:=strings.replace_all(record.label_key,"_"," ",context.temp_allocator)
   category:="Unit Orders"
   if strings.has_prefix(record.label_key,"train_") {category="Train Units"}
   else if strings.has_prefix(record.label_key,"build_") {category="Build Structures"}
   else if strings.has_prefix(record.label_key,"research_") || strings.has_prefix(record.label_key,"upgrade_") {category="Research / Upgrades"}
   else if strings.has_prefix(record.label_key,"spell_") || strings.has_prefix(record.label_key,"summon_") {category="Spells"}
   grid:=hk.Grid_Key(int(record.slot));if record.hotkey==1 {grid=.ESCAPE}
   hk.Add(&command_hotkeys,record.label_key,label,category,key,grid,card,int(record.slot))
  }
 }
 hk.Complete_Defaults(&command_hotkeys)
 if load_saved {
  if qwerty_hotkeys {hk.Preset(&command_hotkeys,true)}
  hk.Load(&command_hotkeys)
 }
}
hotkeys_open :: proc() {hotkeys_ensure();hk.Open(&command_hotkeys,&command_hotkey_editor)}
hotkeys_preset :: proc(grid: bool) {hotkeys_ensure();hk.Preset(&command_hotkeys,grid);_=hk.Save(&command_hotkeys)}
hotkeys_event :: proc(r: ^sdl.Renderer,e: sdl.Event) -> bool {return hk.Event(&command_hotkeys,&command_hotkey_editor,r,e)}
hotkeys_draw :: proc(r: ^sdl.Renderer) {hk.Draw(&command_hotkeys,&command_hotkey_editor,r,ui_font,"Warcraft I")}
hotkeys_shutdown :: proc() {hk.Destroy(&command_hotkeys);command_hotkey_editor={}}
command_binding_id :: proc(command: Command) -> string {
 for record in NATIVE_COMMAND_RECORDS {
  if record.portrait==u16(command.portrait) && record.argument==u16(command.native_argument) && record.action_callback==command.native_action_callback && record.visibility_callback==command.native_visibility_callback {return record.label_key}
 }
 return ""
}
command_hotkey_matches :: proc(command: Command,key: sdl.Scancode,mod: sdl.Keymod) -> bool {
 hotkeys_ensure();return hk.Matches(&command_hotkeys,command_binding_id(command),key,mod)
}
command_hotkey_hint :: proc(command: Command) -> string {hotkeys_ensure();return hk.Hint(&command_hotkeys,command_binding_id(command))}
