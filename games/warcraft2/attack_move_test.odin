package warcraft2
import "core:testing"
import "core:sync"
import sdl "vendor:sdl3"

@(test)
attack_move_acquires_resumes_and_finishes_without_patrolling :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 testing.expect(t,start_attack_move(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,9,4))
 testing.expect(t,match_acquire_combat_targets(&f.m)==1 && f.attacks[0].target==1 && f.attacks[0].resume_pending,"Attack-move must use native order-10 acquisition in offline sessions too")
 testing.expect(t,f.attacks[0].goal_x==9 && f.attacks[0].goal_y==4 && !f.orders[0].active)
 // Death removal can clear active before the next acquisition visit.
 f.orders[0]={path=make([]Move_Point,1),active=true};f.orders[0].path[0]={6,4}
 f.alive[1]=false;f.attacks[0].active=false;f.motions[0].x=6*32+16
 _=match_acquire_combat_targets(&f.m)
 testing.expect(t,f.orders[0].active && f.orders[0].path[len(f.orders[0].path)-1]==(Move_Point{9,4}) && !f.attacks[0].resume_pending && f.attacks[0].resume_cooldown==20,"Combat completion must restore the remembered destination with native resume cooldown")
 move_order_clear(&f.orders[0]);f.motions[0].x=9*32+16
 _=match_acquire_combat_targets(&f.m)
 testing.expect(t,f.attacks[0].tactical==.NONE && !f.orders[0].active,"Attack-move has one destination and must not reverse as Patrol does")
}

@(test)
attack_move_preserves_hidden_destination_and_ends_near_goal_after_combat :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 flags:=[4]bool{true,false,false,false};captures:[4]int
 for &seen in f.fog[0].visible {seen=false}
 issued:=hud_target_selection(&f.m.world,&f.m.assets,f.alive[:],flags[:],f.motions[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],captures[:],0,9,4,-1,.ATTACK,-1,-1)
 testing.expect(t,issued==1 && f.attacks[0].tactical==.ATTACK_MOVE,"Attack click on an unseen coordinate must not require a visible entity")
 testing.expect(t,match_acquire_combat_targets(&f.m)==0 && f.orders[0].active,"Authoritative hidden entities must not interrupt the route")
 f.fog[0].visible[4*32+5]=true
 testing.expect(t,match_acquire_combat_targets(&f.m)==1 && f.attacks[0].active)
 f.alive[1]=false;f.attacks[0].active=false;f.motions[0].x=8*32+16
 _=match_acquire_combat_targets(&f.m)
 testing.expect(t,f.attacks[0].tactical==.NONE && !f.orders[0].active,"The original resume setter ends a remembered attack-move within one tile of its goal")
}

@(test)
ordinary_move_does_not_acquire_and_stop_cancels_attack_move :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 flags:=[4]bool{true,false,false,false};captures:[4]int
 testing.expect(t,hud_target_selection(&f.m.world,&f.m.assets,f.alive[:],flags[:],f.motions[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],captures[:],0,9,4,-1,.MOVE,-1,-1)==1)
 testing.expect(t,match_acquire_combat_targets(&f.m)==0 && f.orders[0].active && f.attacks[0].tactical==.NONE,"Move must remain distinct from attack-move while enemies are visible")
 testing.expect(t,start_attack_move(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,9,4))
 _=match_acquire_combat_targets(&f.m)
 testing.expect(t,hud_stop_selection(&f.m.world,&f.m.assets,f.alive[:],flags[:],f.motions[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],captures[:],0)==1 && f.attacks[0].tactical==.NONE && !f.attacks[0].resume_pending && !f.orders[0].active)
 // An unsupported terrain/coordinate must not replace an existing command.
 f.terrain[4*32+9]=4
 testing.expect(t,!start_attack_move(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,9,4),"Walls use native order 11, not attack-move")
 testing.expect(t,!start_attack_move(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,-1,4))
}

@(test)
online_attack_move_sends_only_coordinates_and_keeps_entity_attack_distinct :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 selected:=[4]bool{true,false,false,false};f.m.selected_flags=selected[:];f.m.selected=0;f.m.fog=f.fog[0]
 old_active,old_seat,old_chat,old_orders:=online_active,online_seat,online_chat_open,online_orders
 online_active=true;online_seat=0;online_chat_open=false;online_orders=nil
 defer {delete(online_orders);online_active=old_active;online_seat=old_seat;online_chat_open=old_chat;online_orders=old_orders}
 cam_x,cam_y,zoom:=f32(0),f32(0),f32(24);choice,page:=0,0;placing:=false;spell:Spell_Target_Mode;order:=Hud_Order_Target.ATTACK
 click:sdl.Event;click.button.type=.MOUSE_BUTTON_DOWN;click.button.button=sdl.BUTTON_LEFT;click.button.x=HUD_WIDTH+9*24+3;click.button.y=4*24+3
 _=online_match_input(&f.m,click,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,len(online_orders)==1 && online_orders[0].command==2 && online_orders[0].argument==0 && online_orders[0].x==9 && online_orders[0].y==4 && f.attacks[0].tactical==.NONE)
 order=.ATTACK;click.button.x=HUD_WIDTH+5*24+3
 _=online_match_input(&f.m,click,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&order)
 testing.expect(t,len(online_orders)==2 && online_orders[1].command==2 && online_orders[1].argument==2,"Clicking a visible enemy must keep the explicit entity intention")
}

@(test)
enhanced_effect_pool_uses_slots_beyond_the_old_200_limit :: proc(t:^testing.T) {
 shots:=make([]Projectile,PROJECTILE_POOL_CAPACITY);defer delete(shots)
 deaths,impacts:=make([]Death_Effect,PROJECTILE_POOL_CAPACITY),make([]Death_Effect,PROJECTILE_POOL_CAPACITY);defer delete(deaths);defer delete(impacts)
 for &shot,i in shots {shot.active=i<200}
 testing.expect(t,native_pool_first_free_slot(shots,deaths,impacts)==200,"Enhanced startup has capacity beyond the legacy 200-slot ceiling")
 for &effect,i in deaths {effect.active=i>=200}
 testing.expect(t,!native_pool_has_capacity(shots,deaths,impacts),"Projectiles and effects share all 400 slots")
 deaths[399].active=false
 testing.expect(t,native_pool_first_free_slot(shots,deaths,impacts)==399,"The final native slot must be usable")
 legacy:=make([]Projectile,PROJECTILE_POOL_LEGACY_CAPACITY);legacy[199]={active=true,damage=77,target=12,ground=true}
 expanded:=game_save_expand_effect_pool(legacy);defer delete(expanded)
 testing.expect(t,len(expanded)==400 && expanded[199].active && expanded[199].damage==77 && expanded[199].target==12 && expanded[199].ground && !expanded[200].active && !expanded[399].active,"Legacy save migration preserves active slots and clears newly added slots")
}
