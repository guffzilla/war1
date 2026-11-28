package warcraft2
import "core:testing"

@(test)
wall_stamping_connects_factions_and_resets_redrawn_damage :: proc(t:^testing.T) {
 tiles,flags,regions:[25]u16;damage:[25]u8
 for &f in flags {f=1};for &r in regions {r=0x4000}
 tiles[7]=NATIVE_TERRAIN_TILE_TAG|17;flags[7]=0x95;damage[7]=19
 tiles[13]=NATIVE_TERRAIN_TILE_TAG|70;flags[13]=0x99;damage[13]=19
 world:=Pud{width=5,height=5,tiles=tiles[:],terrain_flags=flags[:],region_ids=regions[:],wall_damage=damage[:]}
 testing.expect(t,native_place_map_wall(&world,{},2,2,0,0))
 testing.expect(t,tiles[12]==(NATIVE_TERRAIN_TILE_TAG|23) && flags[12]==0x95,"Center connects north/east using the original skipped shape slots")
 testing.expect(t,tiles[7]==(NATIVE_TERRAIN_TILE_TAG|17) && tiles[13]==(NATIVE_TERRAIN_TILE_TAG|43),"Existing neighbors retain their own faction artwork, including damaged Orc walls")
 testing.expect(t,damage[7]==0 && damage[13]==0,"A redraw resets packed native wall damage even when its visual shape is unchanged")
 for r in regions {testing.expect(t,r==0x4000,"Original wall stamping leaves REGM unchanged")}
 testing.expect(t,!native_place_map_wall(&world,{},-1,2,0,0) && !native_place_map_wall(&world,{},5,2,0,0))
 for side in ([2]u8{0,1}) {for status in ([3]u8{0,1,2}) {
  isolated_tiles,isolated_flags:[9]u16;isolated_flags[4]=1
  isolated:=Pud{width=3,height=3,tiles=isolated_tiles[:],terrain_flags=isolated_flags[:]}
  testing.expect(t,native_place_wall(&isolated,1,1,side,status))
  testing.expect(t,isolated_tiles[4]==(34 if side==1 else 16) && isolated_flags[4]==(0x95 if status==0 else 0x99),"Faction artwork and control-status wall bits are independent")
 }}
}

@(test)
completed_wall_releases_builder_and_retires_only_once :: proc(t:^testing.T) {
 for kind in ([2]u8{103,104}) {for callbacks_done in ([2]bool{false,true}) {
  units:=[2]Placed_Unit{{x=2,y=1,kind=2,owner=0},{x=2,y=2,kind=kind,owner=0}}
  tiles,flags,regions:[25]u16;for &f in flags {f=1};for &r in regions {r=0x4000}
  rules:[110]Unit_Rule;rules[2]={kind=2,flags=0x101,footprint_w=1,footprint_h=1};rules[kind]={kind=int(kind),flags=0x20,footprint_w=1,footprint_h=1}
  script:[512]u8;movement_masks,movement_flags:[1]u16
  alive:=[2]bool{true,true};hp:=[2]int{30,40};selected:=[2]bool{false,true}
  motions:=[2]Native_Motion{{x=80,y=48,state=4},{x=80,y=80}}
  states:=[2]Construction_State{{},{active=true,complete=false,completion_callbacks_done=callbacks_done}}
  orders:[2]Move_Order;attacks:[2]Attack_Order;build:[2]Build_Order
  if !callbacks_done {build[0]={kind=kind,building=1,active=true}}
  shots:[4]Projectile;deaths,impacts:[4]Death_Effect
  m:=Match_State{world=Pud{width=5,height=5,units=units[:],tiles=tiles[:],terrain_flags=flags[:],region_ids=regions[:]},assets=Unit_Assets{rules=rules[:],script=script[:],movement_masks=movement_masks[:],movement_flags=movement_flags[:]},alive=alive[:],hit_points=hp[:],selected_flags=selected[:],selected=1,motions=motions[:],construction=states[:],orders=orders[:],attacks=attacks[:],build_orders=build[:],projectiles=shots[:],death_effects=deaths[:],impact_effects=impacts[:]}
  m.world.player_resources[0]={500,500,0};m.world.player_side[0]=1 // Owner side, not the temporary entity kind, selects artwork.
  _=native_ai_condition_counter_apply_unit(&m.world,&m.assets,units[1],1)
  testing.expect(t,!match_complete_wall(&m,1) && alive[1] && flags[12]==1,"Unfinished walls cannot stamp terrain")
  states[1].complete=true
  testing.expect(t,match_complete_wall(&m,1))
  testing.expect(t,!alive[1] && hp[1]==0 && !selected[1] && m.selected<0 && flags[12]==0x95 && tiles[12]==(NATIVE_TERRAIN_TILE_TAG|34))
  testing.expect(t,!build[0].active,"A normally linked builder must be released before retirement")
  if !callbacks_done {testing.expect(t,motions[0].state==2 && states[1].completion_callbacks_done)}
  testing.expect(t,!deaths[0].active && !impacts[0].active && m.world.ai_condition_counters[0].b9ec==0,"The temporary wall leaves entity counters without an ordinary building death effect")
  testing.expect(t,m.world.player_resources[0]==(Player_Resources{500,500,0}),"Completion/migration cannot charge the construction cost twice")
  flags[12]=1;tiles[12]=NATIVE_TERRAIN_TILE_TAG|88
  testing.expect(t,!match_complete_wall(&m,1) && flags[12]==1 && tiles[12]==(NATIVE_TERRAIN_TILE_TAG|88),"A retired wall must never rebuild itself after being destroyed")
 }}
}
