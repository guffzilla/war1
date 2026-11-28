package warcraft1

import "core:os"
import "core:strings"
import "core:testing"
import maps "../../shared/maps"

@(test)
authored_starting_research_reaches_warcraft1_scenario :: proc(t: ^testing.T) {
 d:=maps.Document{version=1,game_id=strings.clone("warcraft1"),name=strings.clone("Starting research"),width=64,height=64,tiles=make([]u16,4096),flags=make([]u16,4096)};defer maps.Destroy(&d)
 a: Editor_Assets;editor_settings_prepare(&a,2)
 testing.expect(t,editor_feature_change(&a,&d,0,0,0)=="" && editor_upgrade_change(&a,&d,1,0,2)=="" && editor_upgrade_change(&a,&d,6,0,1)=="")
 testing.expect(t,editor_upgrade_change(&a,&d,6,0,2)!="","Spell research must remain binary")
 testing.expect(t,editor_feature_value(&a,&d,0,0)==0 && editor_feature_value(&a,&d,1,0)==1,"Changing one availability bit must retain default permissions for other features")
 file,error:=os.create_temp_file("","wca-war1-tech-check-*");if error!=nil {testing.fail_now(t,"Could not create map")}
 path:=strings.clone(os.name(file));_=os.close(file);defer {_=os.remove(path);delete(path)}
 if !testing.expect(t,maps.Save(&d,path)=="") {return}
 scenario,load_error:=make_editor_scenario(path,0);if !testing.expect(t,load_error=="",load_error) {return};defer release_scenario(&scenario)
 testing.expect(t,scenario.allowed&1==0 && scenario.allowed&2!=0 && scenario.upgrades[1][2]==2 && scenario.upgrades[6][2]==1 && scenario.upgrades[1][0]==0,"The gameplay scenario must use the saved global availability and selected player's research")
}
