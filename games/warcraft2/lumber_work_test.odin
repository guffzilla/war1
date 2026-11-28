package warcraft2
import "core:testing"
import "core:encoding/json"
import "core:sync"

lumber_test_match :: proc() -> Match_State {
 m:=depot_work_test_match(true,true,true)
 m.harvest_orders[1]={active=true,source=.Lumber,native_lumber=true,phase=.Mining,mine=9*128+12,cargo_flags=0x40}
 m.world.units[4].x=40;m.motions[4].x=40*32+48
 m.world.tiles[9*128+12]=NATIVE_TERRAIN_TILE_TAG|102;m.world.terrain_flags[9*128+12]=0x81;m.world.region_ids[9*128+12]=0xfffe
 entries:=make([]u16,40,context.temp_allocator);entries[15]=2;entries[25]=0x1003
 m.tree_table={tile_base=102,columns=10,rows=4,entries=entries};m.tree_table_ok=true
 m.assets.script[24]=60
 _=native_motion_start(m.assets.script,&m.motions[1],2,4);m.motions[1].wait=3
 m.presentation_rng=1
 return m
}

@(test)
lumber_work_counts_checkpoints_and_preserves_the_claim_between_ticks :: proc(t:^testing.T) {
 m:=lumber_test_match();defer transport_test_destroy(&m)
 match_lumber_work_checkpoint(&m,1)
 testing.expect(t,m.motions[1].lumber_claim==9*128+13 && m.harvest_orders[1].cargo_flags==0x4a && m.harvest_orders[1].work_ticks==0)
 testing.expect(t,m.motions[1].sound==35 && m.presentation_rng==1103527590)
 for _ in 0..<100 {advance_lumber_harvest_orders(&m.world,m.tree_table,&m.assets,&m.motions,&m.alive,&m.orders,m.build_orders,&m.harvest_orders,m.construction)}
 testing.expect(t,m.harvest_orders[1].work_ticks==0 && m.world.region_ids[9*128+12]==0xfffc)
 for _ in 0..<50 {match_lumber_work_checkpoint(&m,1)}
 testing.expect(t,m.harvest_orders[1].work_ticks==50 && m.harvest_orders[1].cargo_flags==0x4a)
 match_lumber_work_checkpoint(&m,1)
 testing.expect(t,m.motions[1].lumber_claim==0 && m.harvest_orders[1].cargo_flags==0x68 && m.harvest_orders[1].phase==.To_Depot && m.orders[1].native_order==24)
 testing.expect(t,m.world.tiles[9*128+12]==NATIVE_TERRAIN_TILE_TAG|103)
}

@(test)
lumber_stop_releases_tree_and_death_cannot_leave_a_stale_claim :: proc(t:^testing.T) {
 for died in ([2]bool{false,true}) {
  m:=lumber_test_match();defer transport_test_destroy(&m);match_lumber_work_checkpoint(&m,1)
  if died {remove_dead_unit(&m.world,&m.assets,1,m.alive,m.hit_points,m.motions,m.assets.script,nil,nil,m.attacks,m.orders,nil,&m.selected,false)}
  else {worker_harvest_cancel(&m.harvest_orders[1])}
  match_lumber_reconcile(&m)
  testing.expect(t,m.world.region_ids[9*128+12]==0xfffe && m.motions[1].lumber_claim==0 && m.harvest_orders[1].cargo_flags&2==0)
 }
}

@(test)
lumber_contending_workers_select_an_unclaimed_tree_in_native_order :: proc(t:^testing.T) {
 m:=lumber_test_match();defer transport_test_destroy(&m);match_lumber_work_checkpoint(&m,1)
 m.world.terrain_flags[8*128+11]=0x81;m.world.region_ids[8*128+11]=0xfffe
 // A second worker reaches the first worker's claimed tree.
 m.world.units[3]={kind=2,x=11,y=9};m.motions[3]={x=11*32+16,y=9*32+16};m.alive[3]=true;m.hit_points[3]=30;m.harvest_orders[3]=m.harvest_orders[1]
 m.harvest_orders[3].cargo_flags=0x40
 match_lumber_work_checkpoint(&m,3)
 testing.expect(t,m.harvest_orders[3].phase==.To_Mine && m.harvest_orders[3].mine==8*128+11 && m.orders[3].native_pending)
 testing.expect(t,m.motions[1].lumber_claim==9*128+13 && m.motions[3].lumber_claim==0)
}

@(test)
lumber_completed_load_waits_without_a_depot_and_can_be_returned_manually :: proc(t:^testing.T) {
 m:=lumber_test_match();defer transport_test_destroy(&m);m.alive[4]=false
 match_lumber_work_checkpoint(&m,1);m.harvest_orders[1].work_ticks=50;match_lumber_work_checkpoint(&m,1)
 testing.expect(t,!m.harvest_orders[1].active && m.harvest_orders[1].cargo_flags==0x68 && m.harvest_orders[1].phase==.Wait_Depot)
 m.alive[4]=true
 advance_lumber_harvest_orders(&m.world,m.tree_table,&m.assets,&m.motions,&m.alive,&m.orders,m.build_orders,&m.harvest_orders,m.construction)
 testing.expect(t,!m.orders[1].active,"A newly built depot does not automatically restart native idle")
 testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
 testing.expect(t,!m.harvest_orders[1].return_only && m.harvest_orders[1].native_lumber && m.orders[1].native_order==24)
 m.harvest_orders[1].cargo_flags&=0xf7;worker_harvest_cancel(&m.harvest_orders[1])
 testing.expect(t,start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,1))
 save:=Game_Save{version=GAME_SAVE_VERSION,world=m.world,motions=m.motions,harvest_orders=m.harvest_orders,alive=m.alive}
 testing.expect(t,m.harvest_orders[1].return_only && m.harvest_orders[1].mine==-1 && game_save_lumber_valid(&save),"An explicit return with no remembered tree remains saveable")
}

@(test)
lumber_depot_exit_preserves_the_queued_remembered_tree :: proc(t:^testing.T) {
 m:=lumber_test_match();defer transport_test_destroy(&m)
 m.harvest_orders[1].phase=.Depositing;m.harvest_orders[1].work_ticks=0;m.harvest_orders[1].depot=4;m.harvest_orders[1].cargo_flags=0x58;m.alive[1]=false
 match_advance_depot_work(&m)
 testing.expect(t,m.harvest_orders[1].phase==.Exiting_Depot && m.orders[1].native_order==23 && m.orders[1].native_pending)
 gx,gy:=m.orders[1].native_goal_x,m.orders[1].native_goal_y
 m.harvest_orders[1].exit_wait=0;match_advance_depot_work(&m)
 testing.expect(t,m.harvest_orders[1].phase==.Returning && m.orders[1].native_pending && m.orders[1].native_goal_x==gx && m.orders[1].native_goal_y==gy)
}

@(test)
lumber_claim_and_sound_rng_roundtrip_and_reject_invalid_saved_claims :: proc(t:^testing.T) {
 for stage in ([3]int{0,17,49}) {
 m:=lumber_test_match();defer transport_test_destroy(&m);match_lumber_work_checkpoint(&m,1)
 for _ in 0..<stage {match_lumber_work_checkpoint(&m,1)}
 shots:=make([]Projectile,PROJECTILE_POOL_CAPACITY);defer delete(shots)
 deaths:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(deaths)
 impacts:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(impacts)
 runes:=make([]Rune_Trap,RUNE_TRAP_CAPACITY);defer delete(runes)
 source:=Game_Save{version=GAME_SAVE_VERSION,map_path="mine-fixture.wcamap",world=m.world,motions=m.motions,speed_modifiers=m.speed_modifiers,bloodlust_ticks=m.bloodlust_ticks,invisibility_ticks=m.invisibility_ticks,flame_shield_ticks=m.flame_shield_ticks,unholy_armor_ticks=m.unholy_armor_ticks,orders=m.orders,attacks=m.attacks,ai_dispatch_states=m.ai_dispatch_states,ai_resume_states=m.ai_resume_states,alive=m.alive,hit_points=m.hit_points,mana=m.mana,mana_regen_timer=m.mana_regen_timer,selected_flags=m.selected_flags,construction=m.construction,build_orders=m.build_orders,harvest_orders=m.harvest_orders,capture_targets=m.capture_targets,transport=m.transport,transport_tasks=m.transport_tasks,passenger_carriers=m.passenger_carriers,passenger_delivered=m.passenger_delivered,training_orders=m.training_orders,research_orders=m.research_orders,raised_corpse_used=m.raised_corpse_used,gold_mine_stock=m.gold_mine_stock,projectiles=shots,death_effects=deaths,impact_effects=impacts,rune_traps=runes,fog=m.fog,selected=m.selected,presentation_rng=m.presentation_rng,zoom=24}
 testing.expect(t,game_save_validate(&source))
 raw,err:=json.marshal(source);if !testing.expect(t,err==nil) {return};defer delete(raw)
 restored:Game_Save;if !testing.expect(t,json.unmarshal(raw,&restored)==nil) {return};defer game_save_destroy(&restored);restored.owns_map_path=true
 testing.expect(t,game_save_validate(&restored) && restored.presentation_rng==m.presentation_rng && restored.harvest_orders[1].work_ticks==stage && restored.motions[1].sound==m.motions[1].sound)
 loaded:=Match_State{world=restored.world,assets=m.assets,motions=restored.motions,harvest_orders=restored.harvest_orders,alive=restored.alive,presentation_rng=restored.presentation_rng}
 match_lumber_work_checkpoint(&m,1);match_lumber_work_checkpoint(&loaded,1)
 testing.expect(t,loaded.presentation_rng==m.presentation_rng && loaded.motions[1].sound==m.motions[1].sound && loaded.harvest_orders[1].work_ticks==stage+1)
 restored.version=25;testing.expect(t,!game_save_lumber_valid(&restored));restored.version=GAME_SAVE_VERSION
 restored.motions[1].lumber_claim=0;testing.expect(t,!game_save_lumber_valid(&restored));restored.motions[1].lumber_claim=u32(restored.harvest_orders[1].mine+1)
 restored.harvest_orders[1].work_ticks=51;testing.expect(t,!game_save_lumber_valid(&restored));restored.harvest_orders[1].work_ticks=stage+1
 restored.harvest_orders[1].active=false;testing.expect(t,!game_save_lumber_valid(&restored))
 }
}

@(test)
lumber_claims_are_private_to_the_owner_and_observer :: proc(t:^testing.T) {
 m:=lumber_test_match();defer transport_test_destroy(&m);match_lumber_work_checkpoint(&m,1)
 for &v in m.fog.visible {v=true};for &v in m.fog.explored {v=true}
 state:=Worker_State{match=m};state.fog[0]=m.fog;state.fog[1]=m.fog
 for slot in 0..<2 {state.known_tiles[slot]=m.world.tiles;state.known_flags[slot]=m.world.terrain_flags}
 for slot in 0..<3 {
  view:=worker_view(&state,u8(slot if slot<2 else 0),slot==2);found:=false
  for e in view.entities {if e.id==2 {found=true;testing.expect(t,e.motion.lumber_claim==(0 if slot==1 else m.motions[1].lumber_claim))}}
  testing.expect(t,found)
 }
}

@(test)
lumber_snapshot_rejects_invalid_claim_before_mutating_the_match :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 previous,seat,has_view,applied:=online_state,online_seat,online_has_view,online_applied_tick
 defer {online_state=previous;online_seat=seat;online_has_view=has_view;online_applied_tick=applied}
 old_error:=online_error;online_error="";defer {delete(online_error);online_error=old_error}
 m:=lumber_test_match();defer transport_test_destroy(&m);match_lumber_work_checkpoint(&m,1)
 before:=m.motions[1]
 entities:=[dynamic]Worker_Entity{};defer delete(entities);append(&entities,Worker_Entity{id=2,kind=2,owner=0,hp=30,motion=before})
 online_seat=0;online_has_view=false;online_applied_tick=0
 online_state={has_view=true,view_tick=1,tick=1,view={slot=0,width=m.world.width,height=m.world.height,era=m.world.era,visible=m.fog.visible,explored=m.fog.explored,tiles=m.world.tiles,terrain_flags=m.world.terrain_flags,entities=entities}}
 entities[0].motion.lumber_claim=u32(m.world.width*m.world.height+1)
 testing.expect(t,!online_project_match(&m) && m.motions[1]==before && m.alive[1])
 entities[0].motion=before;entities[0].kind=0
 testing.expect(t,!online_project_match(&m) && m.motions[1]==before && m.alive[1])
 entities[0].kind=2
 testing.expect(t,online_project_match(&m) && m.motions[1]==before)
}
