package warcraft2

import "core:os"
import "core:strings"
import "core:testing"
import maps "../../shared/maps"

@(test)
scenario_settings_reach_both_game_loaders :: proc(t: ^testing.T) {
 a:=Editor_Assets{base_upgrade_data=make([]u8,780)};defer delete(a.base_upgrade_data)
 a.base_upgrade_data[0]=20
 a.base_upgrade_data[52]=100;a.base_upgrade_data[156]=200
 a.base_upgrade_data[572]=1
 a.base_upgrade_data[468+35*2]=6
 a.base_upgrade_data[572+35*4+2]=0x20
 d:=maps.Document{version=1,game_id=strings.clone("warcraft2"),name=strings.clone("Scenario settings"),width=16,height=16,tiles=make([]u16,256),flags=make([]u16,256)};defer maps.Destroy(&d)
 editor_settings_prepare(&a,1)
 testing.expect(t,editor_upgrade_change(&a,&d,0,0,80)=="" && editor_upgrade_change(&a,&d,0,1,1500)=="")
 testing.expect(t,editor_research_allowed_change(&a,&d,0,0,0)=="" && editor_research_allowed_change(&a,&d,35,0,0)=="")
 testing.expect(t,editor_starting_spell_change(&a,&d,35,0,1)=="" && editor_training_allowed_change(&a,&d,0,0,0)=="")
 testing.expect(t,editor_research_allowed(&a,&d,0,0)==0 && editor_research_allowed(&a,&d,35,0)==0 && editor_starting_spell(&a,&d,35,0)==1)
 file,error:=os.create_temp_file("","wca-tech-check-*");if error!=nil {testing.fail_now(t,"Could not create export")}
 path:=strings.clone(os.name(file));_=os.close(file);defer {_=os.remove(path);delete(path)}
 regions:=make([]u16,256);defer delete(regions)
 if !testing.expect(t,maps.PUD_Export(&d,path,regions)=="") {return}
 world,ok:=load_pud(path);if !testing.expect(t,ok,"The actual PUD game loader must accept exported technology settings") {return};defer destroy_pud(&world)
 testing.expect(t,world.player_scenario_action_flags[1]&1==0 && world.player_tech_availability[1]&1==0 && world.player_upgrade_availability[1]&(1<<6)==0 && world.player_upgrade_flags[1]&0x200000!=0,"The selected player's training, research and completed spell flags must be applied")
 testing.expect(t,world.player_scenario_action_flags[0]==0xffffffff && world.player_tech_availability[0]==0xffffffff && world.player_upgrade_flags[0]==0x4020,"Other players' permissions and starting spells must remain unchanged")
 assets:=Unit_Assets{upgrades=make([]Upgrade_Rule,52)};defer delete(assets.upgrades)
 testing.expect(t,apply_map_upgrade_overrides(&assets,world.upgrade_data_overrides) && native_research_duration(assets.upgrades[0])==80 && assets.upgrades[0].gold_cost==1500 && assets.upgrades[0].lumber_cost==200,"Research costs and duration must reach the game's actual upgrade reader")
 imported,import_error:=maps.Read_PUD(path);if !testing.expect(t,import_error=="",import_error) {return};defer maps.Destroy(&imported)
 if !testing.expect(t,maps.Save(&imported,path)=="") {return}
 arena,arena_ok:=load_arena_map(path);if !testing.expect(t,arena_ok) {return};defer destroy_pud(&arena)
 testing.expect(t,arena.player_scenario_action_flags==world.player_scenario_action_flags && arena.player_upgrade_flags==world.player_upgrade_flags && arena.player_upgrade_availability==world.player_upgrade_availability && arena.player_tech_availability==world.player_tech_availability,"Arena and PUD game loaders must apply identical scenario settings")
}
