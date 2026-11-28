package warcraft2

import "core:fmt"
import "core:strings"
import editor "../../shared/editor"
import maps "../../shared/maps"

editor_settings_prepare :: proc(data: rawptr,owner: int) {a:=cast(^Editor_Assets)data;a.settings_owner=clamp(owner,0,7)}
editor_upgrade_fields :: proc() -> [4]editor.Property {return {{"Research time (simulation ticks)",2,510,2},{"Gold cost",0,65535,1},{"Lumber cost",0,65535,1},{"Oil cost",0,65535,1}}}
editor_upgrade_table :: proc(a: ^Editor_Assets,d: ^maps.Document) -> []u8 {
 table:=maps.Native_Section(d,"UGRD")
 return table[2:] if len(table)==782 && u16le(table,0)==0 else a.base_upgrade_data
}
editor_upgrade_value :: proc(data: rawptr,d: ^maps.Document,item,field: int) -> int {
 a:=cast(^Editor_Assets)data;table:=editor_upgrade_table(a,d)
 if item<0 || item>=52 || field<0 || field>3 || len(table)!=780 {return 0}
 return max(1,int(table[item]))*2 if field==0 else int(u16le(table,52+(field-1)*104+item*2))
}
editor_upgrade_change :: proc(data: rawptr,d: ^maps.Document,item,field,value: int) -> string {
 a:=cast(^Editor_Assets)data;fields:=editor_upgrade_fields()
 if item<0 || item>=52 || field<0 || field>=len(fields) {return "Choose a valid research item."}
 f:=fields[field];if value<f.min || value>f.max || value%f.step!=0 {return "That value cannot be represented in a native research record."}
 table:=make([]u8,782,context.temp_allocator);copy(table[2:],editor_upgrade_table(a,d))
 if field==0 {table[2+item]=u8(value/2)} else {offset:=2+52+(field-1)*104+item*2;table[offset]=u8(value&255);table[offset+1]=u8(value>>8)}
 maps.Set_Native_Section(d,"UGRD",table);return ""
}
editor_reset_upgrade_costs :: proc(data: rawptr,d: ^maps.Document) {maps.Set_Native_Section(d,"UGRD",nil)}

editor_alow_word :: proc(table: []u8,row,owner: int) -> u32 {return u32le(table,row*64+owner*4)}
editor_alow_put :: proc(table: []u8,row,owner: int,value: u32) {
 offset:=row*64+owner*4
 for i in 0..<4 {table[offset+i]=u8((value>>u32(i*8))&255)}
}
editor_alow_table :: proc(d: ^maps.Document) -> []u8 {
 table:=make([]u8,384,context.temp_allocator);source:=maps.Native_Section(d,"ALOW")
 if len(source)==384 {copy(table,source)} else {
  // Match initialize_native_player_defaults, including the two built-in spell flags.
  defaults:=[6]u32{0xffffffff,0x4020,0xffffffff,0,0xffffffff,0}
  for value,row in defaults {for owner in 0..<16 {editor_alow_put(table,row,owner,value)}}
 }
 return table
}
editor_research_mask :: proc(a: ^Editor_Assets,d: ^maps.Document,item: int) -> (row: int,mask: u32) {
 if item<0 || item>=52 {return -1,0}
 table:=editor_upgrade_table(a,d);if len(table)!=780 {return -1,0}
 if item<32 {return 4,u32le(table,572+item*4)}
 group:=int(u16le(table,468+item*2));if group>=32 {return -1,0}
 return 2,u32(1)<<u32(group)
}
editor_research_allowed :: proc(data: rawptr,d: ^maps.Document,item,field: int) -> int {
 a:=cast(^Editor_Assets)data;row,mask:=editor_research_mask(a,d,item)
 if row<0 || mask==0 {return 0}
 return 1 if editor_alow_word(editor_alow_table(d),row,a.settings_owner)&mask!=0 else 0
}
editor_research_allowed_change :: proc(data: rawptr,d: ^maps.Document,item,field,value: int) -> string {
 a:=cast(^Editor_Assets)data;row,mask:=editor_research_mask(a,d,item)
 if row<0 || mask==0 || value<0 || value>1 {return "That research item has no supported availability flag."}
 table:=editor_alow_table(d);word:=editor_alow_word(table,row,a.settings_owner)
 editor_alow_put(table,row,a.settings_owner,word|mask if value==1 else word&~mask)
 maps.Set_Native_Section(d,"ALOW",table);return ""
}
editor_reset_research_allowed :: proc(data: rawptr,d: ^maps.Document) {
 a:=cast(^Editor_Assets)data;table:=editor_alow_table(d)
 editor_alow_put(table,2,a.settings_owner,0xffffffff);editor_alow_put(table,4,a.settings_owner,0xffffffff)
 maps.Set_Native_Section(d,"ALOW",table)
}
editor_starting_spell :: proc(data: rawptr,d: ^maps.Document,item,field: int) -> int {
 a:=cast(^Editor_Assets)data;upgrade:=editor_upgrade_table(a,d)
 if item<32 || item>=52 || len(upgrade)!=780 {return 0}
 mask:=u32le(upgrade,572+item*4)
 return 1 if mask!=0 && editor_alow_word(editor_alow_table(d),1,a.settings_owner)&mask!=0 else 0
}
editor_starting_spell_change :: proc(data: rawptr,d: ^maps.Document,item,field,value: int) -> string {
 a:=cast(^Editor_Assets)data;upgrade:=editor_upgrade_table(a,d)
 if item<32 || item>=52 || len(upgrade)!=780 || value<0 || value>1 {return "Choose a supported spell or special training item."}
 mask:=u32le(upgrade,572+item*4);if mask==0 {return "This item has no native completed-research flag."}
 table:=editor_alow_table(d);word:=editor_alow_word(table,1,a.settings_owner)
 editor_alow_put(table,1,a.settings_owner,word|mask if value==1 else word&~mask)
 editor_alow_put(table,3,a.settings_owner,editor_alow_word(table,3,a.settings_owner)&~mask)
 maps.Set_Native_Section(d,"ALOW",table);return ""
}
editor_reset_starting_spells :: proc(data: rawptr,d: ^maps.Document) {
 a:=cast(^Editor_Assets)data;table:=editor_alow_table(d)
 editor_alow_put(table,1,a.settings_owner,0x4020);editor_alow_put(table,3,a.settings_owner,0)
 maps.Set_Native_Section(d,"ALOW",table)
}
editor_training_mask :: proc(kind: int) -> u32 {mask:=u32(0);for command in NATIVE_BUILDING_COMMANDS {if command.action==.TRAIN && int(command.item)==kind {mask|=command.scenario_mask}};return mask}
editor_training_allowed :: proc(data: rawptr,d: ^maps.Document,item,field: int) -> int {
 a:=cast(^Editor_Assets)data;mask:=editor_training_mask(item)
 return 1 if mask!=0 && editor_alow_word(editor_alow_table(d),0,a.settings_owner)&mask!=0 else 0
}
editor_training_allowed_change :: proc(data: rawptr,d: ^maps.Document,item,field,value: int) -> string {
 a:=cast(^Editor_Assets)data;mask:=editor_training_mask(item)
 if mask==0 || value<0 || value>1 {return "Choose a trainable unit."}
 table:=editor_alow_table(d);word:=editor_alow_word(table,0,a.settings_owner)
 editor_alow_put(table,0,a.settings_owner,word|mask if value==1 else word&~mask)
 maps.Set_Native_Section(d,"ALOW",table);return ""
}
editor_reset_training_allowed :: proc(data: rawptr,d: ^maps.Document) {a:=cast(^Editor_Assets)data;table:=editor_alow_table(d);editor_alow_put(table,0,a.settings_owner,0xffffffff);maps.Set_Native_Section(d,"ALOW",table)}

editor_settings_items :: proc(a: ^Editor_Assets,data_dir: string) {
 locale: map[string]string;_=read_json(fmt.tprintf("%s/Strings/enUS.json",data_dir),&locale)
 defer {for key,value in locale {delete(key);delete(value)};delete(locale)}
 for item in 0..<52 {
  for command in NATIVE_BUILDING_COMMANDS {if command.action==.RESEARCH && int(command.item)==item {
   name:=frontend_locale_text(locale,fmt.tprintf("stat_txt_%d",command.label_id),fmt.tprintf("Research %d",item+1))
   name,_=strings.replace_all(name,"~!","",context.temp_allocator)
   entry:=editor.Kind{item,1,1,strings.clone(name)};append(&a.research_items,entry)
   if item>=32 {append(&a.spell_items,entry)}
   break
  }}
 }
 for kind in a.kinds {if editor_training_mask(kind.id)!=0 {append(&a.training_items,editor.Kind{kind.id,1,1,strings.clone(kind.name)})}}
}
