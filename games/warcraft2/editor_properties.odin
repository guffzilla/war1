package warcraft2

import editor "../../shared/editor"
import maps "../../shared/maps"

editor_properties :: proc() -> [10]editor.Property {
 return { {"Hit points",1,65535,1},{"Armor",0,255,1},{"Basic damage",0,255,1},{"Piercing damage",0,255,1},
  {"Gold cost",0,2550,10},{"Lumber cost",0,2550,10},{"Oil cost",0,2550,10},
  {"Sight range",0,255,1},{"Initial mana",0,255,1},{"Construction rate",1,255,1} }
}

// The offsets are the descriptor-backed fields consumed by
// apply_map_unit_overrides. Prices are byte values multiplied by ten.
editor_property_location :: proc(kind,field: int) -> (offset,width,scale: int) {
 switch field {
 case 0:return 1676+kind*2,2,1
 case 1:return 3656+kind,1,1
 case 2:return 3986+kind,1,1
 case 3:return 4096+kind,1,1
 case 4:return 0x844+kind,1,10
 case 5:return 0x8b2+kind,1,10
 case 6:return 0x920+kind,1,10
 case 7:return 3326+kind,1,1
 case 8:return 1896+kind,1,1
 case 9:return 2006+kind,1,1
 }
 return -1,0,0
}

editor_property_value :: proc(data: rawptr,d: ^maps.Document,kind,field: int) -> int {
 a:=cast(^Editor_Assets)data
 table:=a.base_unit_data[:5694]
 custom:=maps.Native_Section(d,"UDTA")
 if len(custom)==5696 && u16le(custom,0)==0 {table=custom[2:]}
 offset,width,scale:=editor_property_location(kind,field)
 if kind<0 || kind>=110 || offset<0 {return 0}
 value:=int(u16le(table,offset)) if width==2 else int(table[offset])
 return value*scale
}

editor_property_change :: proc(data: rawptr,d: ^maps.Document,kind,field,value: int) -> string {
 a:=cast(^Editor_Assets)data;properties:=editor_properties()
 if d.game_id!="warcraft2" || kind<0 || kind>=110 || kind==94 || kind==95 || field<0 || field>=len(properties) {return "Choose a supported Warcraft II unit or building."}
 property:=properties[field]
 if value<property.min || value>property.max || value%property.step!=0 {return "That value is outside the native unit property's range."}
 source:=maps.Native_Section(d,"UDTA")
 table:=make([]u8,5696,context.temp_allocator)
 if len(source)==5696 && u16le(source,0)==0 {copy(table,source)} else {copy(table[2:],a.base_unit_data[:5694])}
 offset,width,scale:=editor_property_location(kind,field);stored:=value/scale
 table[offset+2]=u8(stored&255);if width==2 {table[offset+3]=u8(stored>>8)}
 maps.Set_Native_Section(d,"UDTA",table)
 return ""
}
