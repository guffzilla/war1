package warcraft2
import "core:testing"

@(test)
invisible_fighters_preserve_their_route_without_automatic_attacks :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 testing.expect(t,start_attack_move(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,9,4))
 f.invisibility[0]=2000
 testing.expect(t,match_acquire_combat_targets(&f.m)==0 && !f.attacks[0].active && f.orders[0].active && f.invisibility[0]==2000,"Invisibility blocks automatic acquisition without cancelling movement")
 f.invisibility[0]=0
 testing.expect(t,match_acquire_combat_targets(&f.m)==1 && f.attacks[0].target==1,"Ordinary acquisition resumes after invisibility expires")
 f.invisibility[0]=2000;f.attacks[0]={active=true,target=1}
 _=match_acquire_combat_targets(&f.m)
 testing.expect(t,f.attacks[0].active && f.attacks[0].target==1,"An explicit attack is not suppressed by the automatic-acquisition gate")
}

@(test)
caster_attack_move_filters_the_native_selected_candidate :: proc(t:^testing.T) {
 for kind in ([4]int{10,11,21,24}) {
  f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
  f.units[0].kind=u8(kind);f.units[1].kind=3;f.alive[3]=false
  f.rules[kind]={kind=kind,flags=0xc0a0001,footprint_w=1,footprint_h=1,sight_range=2,acquire_human=4,target_mask=1,vision_range=5}
  f.rules[3]={kind=3,flags=0x8080101,footprint_w=1,footprint_h=1,target_priority=64}
  testing.expect(t,start_attack_move(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,9,4))
  testing.expect(t,match_acquire_combat_targets(&f.m)==1 && f.attacks[0].target==1,"The four native caster kinds may engage a selected worker")
  // A military candidate outranks the worker. Native code rejects the chosen
  // military candidate; it does not rescan to seek the lower-priority worker.
  f.units[2].owner=1;f.rules[1].target_priority=240
  testing.expect(t,start_attack_move(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,9,4))
  testing.expect(t,match_acquire_combat_targets(&f.m)==0 && !f.attacks[0].active && f.orders[0].active,"Caster filtering applies after priority selection")
 }
}

@(test)
worker_attack_move_reacts_to_a_worker_aggressor_without_scanning :: proc(t:^testing.T) {
 for threat_kind in ([2]u8{1,3}) {
  f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
  f.units[0].kind=2;f.units[1].kind=threat_kind
  f.rules[2]={kind=2,flags=0x8080101,footprint_w=1,footprint_h=1,sight_range=1,target_mask=1,weapon_type=0x1d}
  f.rules[3]=f.rules[2];f.rules[3].kind=3
  testing.expect(t,start_attack_move(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,9,4))
  testing.expect(t,match_acquire_combat_targets(&f.m)==0 && f.orders[0].active,"Unattacked workers do not scan like infantry")
  record_combat_aggressor(&f.m.world,&f.m.assets,f.alive[:],f.attacks[:],f.m.offline_setup.statuses,f.m.offline_relationships,0,1)
  acquired:=match_acquire_combat_targets(&f.m)
  testing.expect(t,(acquired==1)==(threat_kind==3) && f.attacks[0].active==(threat_kind==3),"Native order 10 retaliates against worker aggressors and continues moving past other threats")
  if threat_kind==3 {
   f.alive[1]=false;f.attacks[0].active=false
   _=match_acquire_combat_targets(&f.m)
   testing.expect(t,f.attacks[0].aggressor_id==0 && f.orders[0].active && f.orders[0].path[len(f.orders[0].path)-1]==(Move_Point{9,4}),"After retaliation the worker must resume its coordinate order")
  }
 }
}

@(test)
first_living_aggressor_is_preserved_and_allied_building_hits_are_filtered :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 record_combat_aggressor(&f.m.world,&f.m.assets,f.alive[:],f.attacks[:],f.m.offline_setup.statuses,f.m.offline_relationships,0,2)
 testing.expect(t,f.attacks[0].aggressor_id==0,"An allied hit must not become a hostile threat")
 record_combat_aggressor(&f.m.world,&f.m.assets,f.alive[:],f.attacks[:],f.m.offline_setup.statuses,f.m.offline_relationships,0,1)
 record_combat_aggressor(&f.m.world,&f.m.assets,f.alive[:],f.attacks[:],f.m.offline_setup.statuses,f.m.offline_relationships,0,3)
 testing.expect(t,f.attacks[0].aggressor_id==2,"A later attacker must not replace a living first aggressor")
 f.alive[1]=false;f.rules[30].flags=0x80020
 record_combat_aggressor(&f.m.world,&f.m.assets,f.alive[:],f.attacks[:],f.m.offline_setup.statuses,f.m.offline_relationships,0,3)
 testing.expect(t,f.attacks[0].aggressor_id==0,"Human units do not record a building aggressor")
 f.m.offline_setup.statuses[0]=1
 record_combat_aggressor(&f.m.world,&f.m.assets,f.alive[:],f.attacks[:],f.m.offline_setup.statuses,f.m.offline_relationships,0,3)
 testing.expect(t,f.attacks[0].aggressor_id==4,"The native computer-player gate allows building aggressors")
}

@(test)
idle_worker_flee_uses_native_direction_random_draws_and_clears_threat :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 f.units[0].kind=2;f.rules[2]={kind=2,flags=0x8080101,footprint_w=1,footprint_h=1,weapon_type=0x1d,target_mask=1}
 f.motions[1].direction=6;f.m.combat_rng=22695478
 for &seen in f.fog[0].visible {seen=false} // A real hit can originate outside vision.
 record_combat_aggressor(&f.m.world,&f.m.assets,f.alive[:],f.attacks[:],f.m.offline_setup.statuses,f.m.offline_relationships,0,1)
 testing.expect(t,match_acquire_combat_targets(&f.m)==0 && f.orders[0].active && f.orders[0].path[len(f.orders[0].path)-1]==(Move_Point{0,8}),"An idle worker flees in the aggressor's native direction with the original two random draws")
 testing.expect(t,f.m.combat_rng==2867233980 && f.attacks[0].aggressor_id==0 && !f.attacks[0].active,"Fleeing consumes exactly two draws and clears the first aggressor")
}
