package warcraft2
import "core:testing"

@(test)
ranged_conversion_requires_advanced_town_hall :: proc(t:^testing.T) {
 units:=[4]Placed_Unit{{kind=8,owner=0},{kind=9,owner=0},{kind=88,owner=1},{kind=90,owner=2}}
 world:=Pud{units=units[:]};world.ai_unit_kind_counts=native_ai_unit_kind_counts_for_world(&world)
 testing.expect(t,!native_player_has_ranged_upgrade_prerequisite(&world,0),"Archers alone do not unlock Rangers")
 testing.expect(t,native_player_has_ranged_upgrade_prerequisite(&world,1),"Keep unlocks upgrade without an existing Archer")
 testing.expect(t,native_player_has_ranged_upgrade_prerequisite(&world,2),"Castle satisfies prerequisite")
 _=native_ai_unit_kind_count_apply_unit(&world,units[2],-1)
 testing.expect(t,!native_player_has_ranged_upgrade_prerequisite(&world,1),"Destroying the only Keep removes its prerequisite")
}
