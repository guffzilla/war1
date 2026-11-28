package warcraft2

import "core:os"
import "core:strings"
import "core:testing"
import maps "../../shared/maps"

@(test)
edited_unit_properties_reach_pud_gameplay_rules :: proc(t: ^testing.T) {
 a:=Editor_Assets{base_unit_data=make([]u8,5948)};defer delete(a.base_unit_data)
 for kind in 0..<110 {
  a.base_unit_data[1676+kind*2]=40
  a.base_unit_data[2446+kind*4]=1;a.base_unit_data[2448+kind*4]=1
  a.base_unit_data[0x844+kind]=6;a.base_unit_data[2006+kind]=1
 }
 d:=maps.Document{version=1,game_id=strings.clone("warcraft2"),name=strings.clone("Custom properties"),width=16,height=16,tiles=make([]u16,256),flags=make([]u16,256)}
 defer maps.Destroy(&d)
 testing.expect(t,editor_property_value(&a,&d,0,0)==40 && editor_property_value(&a,&d,0,4)==60)
 testing.expect(t,editor_property_change(&a,&d,0,0,137)=="" && editor_property_change(&a,&d,0,1,8)=="" && editor_property_change(&a,&d,0,4,90)=="")
 testing.expect(t,editor_property_change(&a,&d,0,4,95)!="" && editor_property_change(&a,&d,94,0,10)!="","Non-native price steps and starting-marker properties must be rejected")
 file,error:=os.create_temp_file("","wca-unit-properties-*")
 if error!=nil {testing.fail_now(t,"Could not create temporary export")}
 path:=strings.clone(os.name(file));_=os.close(file);defer {_=os.remove(path);delete(path)}
 regions:=make([]u16,256);defer delete(regions)
 export_error:=maps.PUD_Export(&d,path,regions);if !testing.expect(t,export_error=="",export_error) {return}
 loaded,load_error:=maps.Read_PUD(path);if !testing.expect(t,load_error=="",load_error) {return};defer maps.Destroy(&loaded)
 assets:=Unit_Assets{rules=make([]Unit_Rule,110)};defer delete(assets.rules)
 section:=maps.Native_Section(&loaded,"UDTA")
 testing.expect(t,len(section)==5696 && apply_map_unit_overrides(&assets,section[2:]),"Exported properties must decode through the game's actual UDTA reader")
 testing.expect(t,assets.rules[0].max_hp==137 && assets.rules[0].armor==8 && assets.rules[0].gold_cost==90,"The game must receive the edited values")
 testing.expect(t,assets.rules[1].max_hp==40 && assets.rules[1].gold_cost==60 && assets.rules[0].footprint_w==1,"Unedited units and descriptor fields must retain their defaults")
 maps.Set_Native_Section(&d,"UDTA",nil)
 testing.expect(t,editor_property_value(&a,&d,0,0)==40 && editor_property_value(&a,&d,0,4)==60,"Reset must restore installed defaults")
}
