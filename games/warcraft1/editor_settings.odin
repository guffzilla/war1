package warcraft1

import maps "../../shared/maps"

editor_settings_prepare :: proc(data: rawptr,owner: int) {a:=cast(^Editor_Assets)data;a.settings_owner=clamp(owner,0,3)}
editor_enable_settings :: proc(d: ^maps.Document) {if !d.warcraft1.present {d.warcraft1.allowed=0x7fffff;d.warcraft1.present=true}}
editor_feature_value :: proc(data: rawptr,d: ^maps.Document,item,field: int) -> int {
 if item<0 || item>=23 {return 0}
 return 1 if !d.warcraft1.present || d.warcraft1.allowed&(u32(1)<<u32(item))!=0 else 0
}
editor_feature_change :: proc(data: rawptr,d: ^maps.Document,item,field,value: int) -> string {
 if item<0 || item>=23 || value<0 || value>1 {return "Choose a valid Warcraft I availability setting."}
 editor_enable_settings(d);mask:=u32(1)<<u32(item)
 if value==1 {d.warcraft1.allowed|=mask} else {d.warcraft1.allowed&=~mask}
 return ""
}
editor_reset_features :: proc(data: rawptr,d: ^maps.Document) {editor_enable_settings(d);d.warcraft1.allowed=0x7fffff}
editor_upgrade_value :: proc(data: rawptr,d: ^maps.Document,item,field: int) -> int {
 a:=cast(^Editor_Assets)data
 if item<0 || item>=10 || !d.warcraft1.present {return 0}
 return int(d.warcraft1.upgrades[item][a.settings_owner])
}
editor_upgrade_change :: proc(data: rawptr,d: ^maps.Document,item,field,value: int) -> string {
 a:=cast(^Editor_Assets)data;maximum:=1 if item>=3 && item<=8 else 2
 if item<0 || item>=10 || value<0 || value>maximum {return "Choose a supported starting upgrade level."}
 editor_enable_settings(d);d.warcraft1.upgrades[item][a.settings_owner]=u8(value);return ""
}
editor_reset_upgrades :: proc(data: rawptr,d: ^maps.Document) {a:=cast(^Editor_Assets)data;editor_enable_settings(d);for slot in ([]int{0,1,2,9}) {d.warcraft1.upgrades[slot][a.settings_owner]=0}}
editor_reset_spells :: proc(data: rawptr,d: ^maps.Document) {a:=cast(^Editor_Assets)data;editor_enable_settings(d);for slot in 3..=8 {d.warcraft1.upgrades[slot][a.settings_owner]=0}}
