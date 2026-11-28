package main
import "core:fmt"
import "core:os"
import "core:strings"
import maps "../../shared/maps"
import w "../../games/warcraft2"
main :: proc() {
 if len(os.args)!=2 {fmt.eprintln("Usage: pud_audit <UTF-8 file listing one PUD path per line>");os.exit(2)}
 manifest,err:=os.read_entire_file(os.args[1],context.allocator);if err!=nil {os.exit(2)};defer delete(manifest)
 file,temp_error:=os.create_temp_file("","wca-runtime-audit-*")
 if temp_error!=nil {os.exit(2)}
 original_target:=strings.clone(os.name(file));_=os.close(file)
 target:=fmt.aprintf("%s.wcamap",original_target)
 defer {_=os.remove(original_target);_=os.remove(target);delete(original_target);delete(target)}
 passed,failed:=0,0
 lines:=strings.split(string(manifest),"\n")
 defer delete(lines)
 for line in lines {
  path:=strings.trim_space(line)
  original,ok:=w.load_pud(path);if !ok {fmt.println("DIRECT FAIL",path);failed+=1;continue}
  d,error:=maps.Read_PUD(path)
  if error!="" {fmt.println("IMPORT FAIL",path,error);failed+=1;w.destroy_pud(&original);continue}
  error=maps.Save(&d,target)
  if error!="" {panic(error)}
  converted,loaded:=w.load_pud(target)
  mismatch:=""
  if !loaded {mismatch="Arena load failed"}
  else if original.width!=converted.width || original.height!=converted.height || original.era!=converted.era {mismatch="dimensions/era"}
  else if original.player_resources!=converted.player_resources {mismatch="resources"}
  else if original.player_side!=converted.player_side || original.player_owner_type!=converted.player_owner_type || original.player_ai_profile!=converted.player_ai_profile {mismatch="player settings"}
  else if original.player_scenario_action_flags!=converted.player_scenario_action_flags || original.player_upgrade_flags!=converted.player_upgrade_flags || original.player_upgrade_availability!=converted.player_upgrade_availability || original.player_upgrade_in_progress!=converted.player_upgrade_in_progress || original.player_tech_availability!=converted.player_tech_availability || original.player_pending_upgrades!=converted.player_pending_upgrades {mismatch="availability"}
  else if len(original.units)!=len(converted.units) {mismatch="unit count"}
  else {
   for unit,i in original.units {if unit!=converted.units[i] {mismatch="unit data";break}}
   for tile,i in original.tiles {if tile!=converted.tiles[i] || original.terrain_flags[i]!=converted.terrain_flags[i] || original.region_ids[i]!=converted.region_ids[i] {mismatch="terrain";break}}
   if string(original.unit_data_overrides)!=string(converted.unit_data_overrides) || string(original.upgrade_data_overrides)!=string(converted.upgrade_data_overrides) {mismatch="custom rules"}
  }
  if mismatch!="" {failed+=1;fmt.println("MISMATCH",mismatch,path)} else {passed+=1}
  w.destroy_pud(&original);w.destroy_pud(&converted);maps.Destroy(&d);free_all(context.temp_allocator)
 }
 fmt.printf("Runtime native vs Arena: %d passed, %d failed\n",passed,failed)
 if failed>0 {os.exit(1)}
}

