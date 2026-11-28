package warcraft2

import "core:fmt"
import "core:strings"
import hk "../../shared/hotkeys"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

command_hotkeys: hk.Profile
command_hotkey_editor: hk.Editor
Spell_Hotkey :: struct {id,label: string,spell: Spell_Target_Mode,key: sdl.Scancode,slot,card: int}
SPELL_HOTKEYS :: [17]Spell_Hotkey{
 {"holy_vision","Holy Vision",.HOLY_VISION,.V,5,12},
 {"heal","Heal",.HEAL,.H,4,12},
 {"slow","Slow",.SLOW,.O,4,10},
 {"haste","Haste",.HASTE,.H,4,11},
 {"raise_dead","Raise Dead",.RAISE_DEAD,.R,5,11},
 {"exorcism","Exorcism",.EXORCISM,.E,1,12},
 {"bloodlust","Bloodlust",.BLOODLUST,.B,4,13},
 {"unholy_armor","Unholy Armor",.UNHOLY_ARMOR,.U,1,11},
 {"polymorph","Polymorph",.POLYMORPH,.P,1,10},
 {"flame_shield","Flame Shield",.FLAME_SHIELD,.F,0,10},
 {"invisibility","Invisibility",.INVISIBILITY,.I,2,10},
 {"blizzard","Blizzard",.BLIZZARD,.B,5,10},
 {"eye_of_kilrogg","Eye of Kilrogg",.EYE_OF_KILROGG,.E,5,13},
 {"death_coil","Death Coil",.DEATH_COIL,.C,0,11},
 {"whirlwind","Whirlwind",.WHIRLWIND,.W,2,11},
 {"runes","Runes",.RUNES,.R,2,13},
 {"death_and_decay","Death and Decay",.DEATH_AND_DECAY,.D,3,11},
}
hotkey_text :: proc(value: string) -> (string,sdl.Scancode) {
 key:=sdl.Scancode.UNKNOWN
 for i in 0..<max(0,len(value)-2) {
  if value[i]=='~' && value[i+1]=='!' {
   letter:=value[i+2];if letter>='a' && letter<='z' {letter-=32}
   if letter>='A' && letter<='Z' {key=sdl.Scancode(int(sdl.Scancode.A)+int(letter-'A'))}
   break
  }
 }
 text,_:=strings.replace_all(value,"~!","",context.temp_allocator)
 return text,key
}
hotkey_building_id :: proc(c: Building_Command_Descriptor) -> string {return fmt.tprintf("%s.%d","train" if c.action==.TRAIN else "research",c.item)}
hotkey_production_default :: proc(c: Building_Command_Descriptor) -> sdl.Scancode {
 if c.action==.TRAIN {
  switch c.item {
  case 0:return .F
  case 1:return .G
  case 2,3:return .P
  case 4:return .B
  case 5:return .C
  case 6:return .K
  case 7:return .O
  case 8,9:return .A
  case 10,13:return .M
  case 11,14:return .D
  case 12:return .P
  case 15,38:return .S
  case 18:return .R
  case 19,32:return .B
  case 26,27:return .O
  case 28,29:return .T
  case 30,31,43:return .D
  case 33:return .J
  case 39,42:return .G
  case 40:return .F
  case 41:return .Z
  }
 } else {
  switch c.item {
  case 0,1,2,3:return .W
  case 4,5,6,7:return .U
  case 8,9,10,11,16,17,18,19:return .S
  case 12,13,14,15,20,21:return .C
  case 22,23:return .B
  case 24,28:return .R
  case 25,29:return .L
  case 26,30:return .S
  case 27:return .M
  case 31:return .B
  case 32:return .M
  case 33:return .P
  case 35,48:return .H
  case 36:return .E
  case 37:return .F
  case 39:return .O
  case 40:return .I
  case 41:return .P
  case 42,44:return .B
  case 45,50:return .R
  case 47:return .W
  case 49:return .U
  case 51:return .C
  }
 }
 return .UNKNOWN
}
hotkeys_ensure :: proc(data_dir: string,load_saved: bool=true) {
 if command_hotkeys.ready {return}
 hk.Init(&command_hotkeys,"war2-hotkeys.json")
 locale: map[string]string;if data_dir!="" {_=read_json(fmt.tprintf("%s/Strings/enUS.json",data_dir),&locale)}
 defer {for k,v in locale {delete(k);delete(v)};delete(locale)}
 ids:=[8]string{"move","stop","attack","repair","harvest","return","basic","advanced"}
 names:=[8]string{"Move","Stop","Attack","Repair","Harvest","Return Resources","Basic Buildings","Advanced Buildings"}
 keys:=[8]sdl.Scancode{.M,.S,.A,.R,.H,.G,.B,.V}
 for id,slot in ids {
  hk.Add(&command_hotkeys,id,names[slot],"Unit / Worker Orders",keys[slot],hk.Grid_Key(slot),1,slot)
  if slot<3 {hk.Add(&command_hotkeys,id,names[slot],"Unit Orders",keys[slot],hk.Grid_Key(slot),0,slot)}
  if slot<3 {for card in 10..=13 {hk.Add(&command_hotkeys,id,names[slot],"Unit Orders",keys[slot],hk.Grid_Key(slot),card,slot)}}
 }
 hk.Add(&command_hotkeys,"move","Move","Transport Orders",.M,hk.Grid_Key(0),14,0)
 hk.Add(&command_hotkeys,"stop","Stop","Transport Orders",.S,hk.Grid_Key(1),14,1)
 hk.Add(&command_hotkeys,"unload","Unload Transport","Transport Orders",.U,hk.Grid_Key(2),14,2)
 hk.Add(&command_hotkeys,"demolish","Demolish","Unit Orders",.D,hk.Grid_Key(8),0,8)
 hk.Add(&command_hotkeys,"patrol","Patrol","Unit Orders",.P,hk.Grid_Key(3),0,3)
 hk.Add(&command_hotkeys,"stand_ground","Stand Ground","Unit Orders",.T,hk.Grid_Key(4),0,4)
 hk.Add(&command_hotkeys,"attack_ground","Attack Ground","Unit Orders",.G,hk.Grid_Key(5),0,5)
 ranks: [14]int
 for spell in SPELL_HOTKEYS {
  grid_slot:=3+ranks[spell.card];ranks[spell.card]+=1
  hk.Add(&command_hotkeys,spell.id,spell.label,"Spells",spell.key,hk.Grid_Key(grid_slot),spell.card,grid_slot)
 }
 for worker in ([2]u8{2,3}) {
  for page in 1..=2 {
   card:=2+(page-1)*2+int(worker-2)
   for slot in 0..<8 {
    kind,_,ok:=hud_build_item(worker,page,slot);if !ok {continue}
    label,key:=hotkey_text(frontend_locale_text(locale,fmt.tprintf("stat_txt_%d",int(kind)+2),fmt.tprintf("Build structure %d",kind)))
    if key==.UNKNOWN {
     basic:=[8]sdl.Scancode{.F,.B,.H,.L,.S,.UNKNOWN,.T,.W}
     advanced:=[8]sdl.Scancode{.S,.F,.R,.I,.A,.C,.M,.G}
     key=basic[slot] if page==1 else advanced[slot]
    }
    hk.Add(&command_hotkeys,fmt.tprintf("build.%d",kind),label,"Build Structures",key,hk.Grid_Key(slot),card,slot)
   }
  }
 }
 for c in NATIVE_BUILDING_COMMANDS {
  label,key:=hotkey_text(frontend_locale_text(locale,fmt.tprintf("stat_txt_%d",c.label_id),fmt.tprintf("%s %d","Train unit" if c.action==.TRAIN else "Research",c.item)))
  if c.action==.RESEARCH && c.item<24 {label=fmt.tprintf("%s - Level %d",label,1+c.item%2)}
  if key==.UNKNOWN {key=hotkey_production_default(c)}
  hk.Add(&command_hotkeys,hotkey_building_id(c),label,"Train Units" if c.action==.TRAIN else "Research / Upgrades",key,hk.Grid_Key(int(c.slot)),32+int(c.building),int(c.slot))
 }
 for card in 0..<160 {hk.Add(&command_hotkeys,"cancel","Cancel / Refund","Orders",.ESCAPE,.ESCAPE,card,8)}
 hk.Complete_Defaults(&command_hotkeys)
 if load_saved {
  if game_settings_load(game_settings_path()).qwerty_hotkeys {hk.Preset(&command_hotkeys,true)}
  hk.Load(&command_hotkeys)
 }
}
hotkeys_shutdown :: proc() {hk.Destroy(&command_hotkeys);command_hotkey_editor={}}
hotkeys_open :: proc() {hk.Open(&command_hotkeys,&command_hotkey_editor)}
hotkeys_preset :: proc(grid: bool) {hk.Preset(&command_hotkeys,grid);_=hk.Save(&command_hotkeys)}
hotkeys_event :: proc(r: ^sdl.Renderer,e: sdl.Event) -> bool {return hk.Event(&command_hotkeys,&command_hotkey_editor,r,e)}
hotkeys_draw :: proc(r: ^sdl.Renderer,font: ^ttf.Font) {hk.Draw(&command_hotkeys,&command_hotkey_editor,r,font,"Warcraft II")}
hotkey_matches :: proc(id: string,e: sdl.Event) -> bool {return hk.Matches(&command_hotkeys,id,e.key.scancode,e.key.mod)}
hotkey_hint :: proc(id: string) -> string {return hk.Hint(&command_hotkeys,id)}
hotkey_spell_card :: proc(kind: u8) -> int {
 if native_polymorph_caster_kind(kind) {return 10}
 if native_raise_dead_caster_kind(kind) {return 11}
 if native_heal_caster_kind(kind) {return 12}
 if kind==13 || kind==23 {return 13}
 return -1
}

Hotkey_Command :: struct {found: bool,x,y: f32,order: Hud_Order_Target,stop,return_cargo: bool}
hotkey_slot_click :: proc(slot: int,caster: bool=false) -> Hotkey_Command {
 if caster {return {true,f32(28+(slot%2)*145),f32(486+(slot/2)*58),.NONE,false,false}}
 return {true,f32(28+(slot%3)*96),f32(486+(slot/3)*56),.NONE,false,false}
}
// Resolve against the selected command card, then send the resulting
// activation through the same local mouse-command dispatch as its icon.
hotkey_command :: proc(e: sdl.Event,world: ^Pud,assets: ^Unit_Assets,alive: []bool,construction: []Construction_State,training: []Training_Order,research: []Research_Order,selected,owner,page: int,placing: bool) -> Hotkey_Command {
 if e.type!=.KEY_DOWN || e.key.repeat || !hud_commands_owned(world,alive,selected,owner) {return {}}
 kind:=world.units[selected].kind
 if page>0 && worker_kind(kind) {
  if hotkey_matches("cancel",e) {return hotkey_slot_click(8)}
  if placing {return {}}
  for slot in 0..<8 {item,_,ok:=hud_build_item(kind,page,slot);if ok && hotkey_matches(fmt.tprintf("build.%d",item),e) {return hotkey_slot_click(slot)}}
  return {}
 }
 if int(kind)<len(assets.rules) && assets.rules[kind].flags&0x20!=0 {
  if construction[selected].active && !construction[selected].complete || training[selected].active || research[selected].active {
   if hotkey_matches("cancel",e) {return hotkey_slot_click(8)}
   return {}
  }
  card:=hud_building_card(world,assets,alive,construction,training,research,selected)
  for c,slot in card.commands {if card.present[slot] && hotkey_matches(hotkey_building_id(c),e) {return hotkey_slot_click(slot)}}
  return {}
 }
 if oil_tanker_kind(kind) {
  if hotkey_matches("return",e) {return {found=true,return_cargo=true}}
  if hotkey_matches("harvest",e) {return {found=true,order=.HARVEST}}
 }
 if worker_kind(kind) {
  ids:=[8]string{"move","stop","attack","repair","harvest","return","basic","advanced"}
  for id,slot in ids {if hotkey_matches(id,e) {return hotkey_slot_click(slot)}}
  return {}
 }
 card:=hotkey_spell_card(kind)
 for spell in SPELL_HOTKEYS {if spell.card==card && hotkey_matches(spell.id,e) {return hotkey_slot_click(spell.slot,true)}}
 if transport_kind(kind) {
  if hotkey_matches("unload",e) {return hotkey_slot_click(2)}
  if hotkey_matches("move",e) {return {found=true,order=.MOVE}}
  if hotkey_matches("stop",e) {return {found=true,stop=true}}
  return {}
 }
 if hud_combat_card_kind(kind) && hotkey_matches("patrol",e) {return {found=true,order=.PATROL}}
 if hud_combat_card_kind(kind) && !hud_demolition_card_kind(kind) && hotkey_matches("stand_ground",e) {return {found=true,x=124,y=567}}
 if hud_demolition_card_kind(kind) && hotkey_matches("demolish",e) {return {found=true,order=.DEMOLISH}}
 if native_attack_ground_allowed(assets,kind) && hotkey_matches("attack_ground",e) {return {found=true,order=.ATTACK_GROUND}}
 if hotkey_matches("move",e) {return {found=true,order=.MOVE}}
 if hotkey_matches("stop",e) {return {found=true,stop=true}}
 if hotkey_matches("attack",e) {return {found=true,order=.ATTACK}}
 return {}
}

hotkey_badge :: proc(r: ^sdl.Renderer,hud: ^Game_Hud,id: string,slot: int,x,y,w: f32) {
 value:=hotkey_hint(id);cache:=&hud.hotkey_text[slot];hash:=hud_text_hash(value)
 if cache.texture==nil || cache.hash!=hash {
  if cache.texture!=nil {sdl.DestroyTexture(cache.texture)}
  label:=frontend_label_create(r,hud.font,value)
  cache.texture=label.texture;cache.w=label.w;cache.h=label.h;cache.hash=hash
 }
 if cache.texture==nil {return}
 factor:=min(1,(w-6)/max(1,cache.w))
 box:=sdl.FRect{x+w-cache.w*factor-5,y,cache.w*factor+5,14}
 hud_fill(r,box.x,box.y,box.w,box.h,8,10,16,230)
 dst:=sdl.FRect{box.x+2,y,cache.w*factor,min(14,cache.h*factor)};_=sdl.RenderTexture(r,cache.texture,nil,&dst)
}
hotkey_hud_draw :: proc(r: ^sdl.Renderer,hud: ^Game_Hud,world: ^Pud,assets: ^Unit_Assets,alive,selected_flags: []bool,construction: []Construction_State,training: []Training_Order,research: []Research_Order,harvest: []Harvest_Order,selected,owner,page,count: int,placing,expansion: bool,transport:[]Transport_State=nil) {
 if hud.preferences.hide_button_hotkeys || !hud_commands_owned(world,alive,selected,owner) {return}
 kind:=world.units[selected].kind
 if int(kind)>=len(assets.rules) {return}
 ids: [9]string
 caster:=false
 combat:=false
 if page>0 && worker_kind(kind) {
  c:=hud_build_context(world,alive,construction,owner,expansion)
  for slot in 0..<8 {visible,_:=hud_build_state(c,page,slot);item,_,ok:=hud_build_item(kind,page,slot);if visible && ok && !placing {ids[slot]=fmt.tprintf("build.%d",item)}}
  ids[8]="cancel"
 } else if assets.rules[kind].flags&0x20!=0 {
  if construction[selected].active && !construction[selected].complete || training[selected].active || research[selected].active {ids[8]="cancel"}
  else {card:=hud_building_card(world,assets,alive,construction,training,research,selected);for c,slot in card.commands {if card.present[slot] {ids[slot]=hotkey_building_id(c)}}}
 } else if worker_kind(kind) {
  gather,cargo:=hud_worker_cargo_state(world,alive,selected_flags,harvest,owner)
  actions:=[8]string{"move","stop","attack","repair","harvest","return","basic","advanced"}
  for id,slot in actions {if hud_worker_slot_state(slot,count,gather,cargo,world.player_scenario_action_flags[owner],expansion) {ids[slot]=id}}
 } else if transport_kind(kind) {ids[0]="move";ids[1]="stop";if count==1 && selected<len(transport) && transport_cargo_count(transport[selected])>0 {ids[2]="unload"}}
 else if hud_combat_card_kind(kind) {ids[0]="move";ids[1]="stop";ids[2]="attack";ids[3]="patrol";if hud_demolition_card_kind(kind) {ids[8]="demolish"} else {ids[4]="stand_ground"};if native_attack_ground_allowed(assets,kind) {ids[5]="attack_ground"};combat=true}
 else {
  caster=true;card:=hotkey_spell_card(kind)
  for spell in SPELL_HOTKEYS {if spell.card==card {ids[spell.slot]=spell.id}}
 }
 for id,slot in ids {
  if id=="" {continue}
  x,y,w:=f32(20+(slot%3)*96),f32(478+(slot/3)*56),f32(90)
  if caster {x,y,w=f32(20+(slot%2)*145),f32(478+(slot/2)*58),137}
  else if combat && !hud_demolition_card_kind(kind) {y=f32(478+(slot/3)*81)}
  hotkey_badge(r,hud,id,slot,x,y,w)
 }
}
