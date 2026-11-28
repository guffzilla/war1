package warcraft2
import "core:testing"
import "core:sync"
import hk "../../shared/hotkeys"
import sdl "vendor:sdl3"
@(test)
ground_attack_keeps_a_coordinate_and_rejects_non_siege_units :: proc(t:^testing.T) {
 units:=[2]Placed_Unit{{kind=4,owner=0},{kind=0,owner=0}}
 rules:[110]Unit_Rule;rules[4]={flags=0x4000,footprint_w=1,footprint_h=1,sight_range=8,weapon_type=14,basic_damage=30};rules[0]={flags=1,footprint_w=1,footprint_h=1}
 motions:=[2]Native_Motion{{x=80,y=80},{x=112,y=80}};alive:=[2]bool{true,true}
 world:=Pud{width=16,height=16,units=units[:]};assets:=Unit_Assets{rules=rules[:]}
 orders:[2]Move_Order;attacks:[2]Attack_Order;build:[2]Build_Order;harvest:[2]Harvest_Order
 orders[0]={active=true,path=make([]Move_Point,1)}
 testing.expect(t,start_ground_attack(&world,&assets,motions[:],alive[:],orders[:],attacks[:],build[:],harvest[:],0,5,2))
 testing.expect(t,attacks[0].ground && attacks[0].active && attacks[0].target==-1 && attacks[0].target_x==5 && attacks[0].target_y==2 && len(orders[0].path)==0)
 testing.expect(t,!start_ground_attack(&world,&assets,motions[:],alive[:],orders[:],attacks[:],build[:],harvest[:],1,5,2))
 testing.expect(t,!start_ground_attack(&world,&assets,motions[:],alive[:],orders[:],attacks[:],build[:],harvest[:],0,-1,2))
 shots:[4]Projectile;deaths,impacts:[4]Death_Effect;bloodlust,invisibility:[2]int
 match:=Match_State{world=world,assets=assets,motions=motions[:],alive=alive[:],attacks=attacks[:],orders=orders[:],projectiles=shots[:],death_effects=deaths[:],impact_effects=impacts[:],bloodlust_ticks=bloodlust[:],invisibility_ticks=invisibility[:],combat_rng=1}
 launch_ground_attack(&match,0)
 testing.expect(t,shots[0].ground && shots[0].active && shots[0].target==-1 && shots[0].attacker==0 && shots[0].aim_x>=173 && shots[0].aim_x<=180,"A ground projectile must survive without an entity target")
}

@(test)
ground_attack_original_and_grid_hotkeys_are_contextual :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 hotkeys_ensure("",false);defer hotkeys_shutdown()
 entities:=[2]Placed_Unit{{kind=4,owner=0},{kind=0,owner=0}}
 rules:[110]Unit_Rule;rules[4].flags=0x4000
 world:=Pud{units=entities[:]};assets:=Unit_Assets{rules=rules[:]}
 alive:=[2]bool{true,true};construction:[2]Construction_State;training:[2]Training_Order;research:[2]Research_Order
 event:sdl.Event;event.key.type=.KEY_DOWN;event.key.scancode=.G
 command:=hotkey_command(event,&world,&assets,alive[:],construction[:],training[:],research[:],0,0,0,false)
 testing.expect(t,command.found && command.order==.ATTACK_GROUND)
 command=hotkey_command(event,&world,&assets,alive[:],construction[:],training[:],research[:],1,0,0,false)
 testing.expect(t,!command.found,"Attack Ground must not activate for an ordinary infantry unit")
 hk.Preset(&command_hotkeys,true);event.key.scancode=hk.Grid_Key(5)
 command=hotkey_command(event,&world,&assets,alive[:],construction[:],training[:],research[:],0,0,0,false)
 testing.expect(t,command.found && command.order==.ATTACK_GROUND,"The grid binding must use native card slot 5")
}
