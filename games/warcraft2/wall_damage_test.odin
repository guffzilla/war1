package warcraft2
import "core:testing"
import "core:sync"
import sdl "vendor:sdl3"

wall_test_table :: proc(entries:[]u16) -> Native_Demolition_Tables {
 entries[3]=37;entries[3+36*2]=73
 return {wall=entries}
}

@(test)
wall_damage_accumulates_resets_and_clears_pathing :: proc(t:^testing.T) {
 entries:[174]u16;tables:=wall_test_table(entries[:]);tiles,flags,regions:[25]u16
 for &f in flags {f=1};for &r in regions {r=0x4000}
 tiles[12]=NATIVE_TERRAIN_TILE_TAG|16;flags[12]=0x95;regions[12]=0xfffb
 tiles[13]=NATIVE_TERRAIN_TILE_TAG|16;flags[13]=0x95;regions[13]=0xfffb
 world:=Pud{width=5,height=5,tiles=tiles[:],terrain_flags=flags[:],region_ids=regions[:]};defer delete(world.wall_damage)
 for _ in 0..<19 {testing.expect(t,native_map_wall_damage(&world,{},tables,2,2,0))}
 testing.expect(t,world.wall_damage[12]==19 && world.tiles[12]==(NATIVE_TERRAIN_TILE_TAG|16),"Even a zero payload chips a wall, without advancing its visual stage before threshold 20")
 _=native_map_wall_damage(&world,{},tables,2,2,0)
 testing.expect(t,world.wall_damage[12]==0 && world.tiles[12]==(NATIVE_TERRAIN_TILE_TAG|52) && flags[12]&12!=0)
 world.wall_damage[13]=19
 _=native_map_wall_damage(&world,{},tables,2,2,255)
 testing.expect(t,world.wall_damage[12]==0 && world.tiles[12]==(NATIVE_TERRAIN_TILE_TAG|88) && flags[12]==1 && regions[12]==0x4000,"Threshold overflow advances one stage, discards excess and opens the ground region")
 testing.expect(t,world.wall_damage[13]==0 && world.tiles[13]==(NATIVE_TERRAIN_TILE_TAG|52),"Original neighbor propagation resets that wall's accumulator too")
 testing.expect(t,!native_map_wall_damage(&world,{},tables,2,2,255),"A rubble tile must not take further wall hits")
}

@(test)
wall_splash_is_a_cross_with_native_double_quarter_attenuation :: proc(t:^testing.T) {
 entries:[174]u16;tables:=wall_test_table(entries[:]);tiles,flags,regions:[25]u16
 for &f in flags {f=1};for &r in regions {r=0x4000}
 for y in 1..=3 {for x in 1..=3 {i:=y*5+x;tiles[i]=NATIVE_TERRAIN_TILE_TAG|16;flags[i]=0x95;regions[i]=0xfffb}}
 world:=Pud{width=5,height=5,tiles=tiles[:],terrain_flags=flags[:],region_ids=regions[:]};defer delete(world.wall_damage)
 testing.expect(t,native_map_wall_damage(&world,{},tables,2*32+16,2*32+16,64,true))
 testing.expect(t,world.wall_damage[12]==16 && world.wall_damage[11]==4 && world.wall_damage[13]==4 && world.wall_damage[7]==4 && world.wall_damage[17]==4)
 testing.expect(t,world.wall_damage[6]==0 && world.wall_damage[8]==0 && world.wall_damage[16]==0 && world.wall_damage[18]==0,"Diagonal cells are not wall splash contacts")
 flags[12]=0x81;world.wall_damage[12]=0
 testing.expect(t,!native_map_wall_damage(&world,{},tables,2,2,255),"Ordinary hits must not turn forest into wall rubble")
}

@(test)
wall_attack_dispatches_from_attack_and_ends_after_wall_is_gone :: proc(t:^testing.T) {
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 tiles,regions:[1024]u16;for &r in regions {r=0x4000};f.m.world.tiles=tiles[:];f.m.world.region_ids=regions[:]
 cell:=4*32+3;tiles[cell]=NATIVE_TERRAIN_TILE_TAG|16;f.terrain[cell]=0x95;regions[cell]=0xfffb
 entries:[174]u16;f.m.demolition_tables=wall_test_table(entries[:]);defer delete(f.m.world.wall_damage)
 f.rules[0].basic_damage=4
 testing.expect(t,start_attack_coordinate(&f.m.world,&f.m.assets,f.motions[:],f.alive[:],f.orders[:],f.attacks[:],f.builds[:],f.harvest[:],0,3,4))
 testing.expect(t,f.attacks[0].wall && f.attacks[0].target==-1 && f.attacks[0].tactical==.NONE,"A wall is persistent order 11, distinct from attack-move")
 for _ in 0..<40 {wall_attack_action(&f.m,0)}
 testing.expect(t,f.terrain[cell]&12==0)
 prepare_wall_attack(&f.m,0)
 testing.expect(t,!f.attacks[0].active && !f.orders[0].active && f.motions[0].state==2,"Wall attacks stop when the wall predicate clears")
}

@(test)
wall_mouse_and_attack_targeting_wait_for_the_connected_simulation :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 f:Tactical_Test_Fixture;tactical_test_init(&f);defer tactical_test_destroy(&f)
 f.rules[0].context_action=1;f.m.fog=f.fog[0];f.terrain[4*32+3]=0x95
 selected:=[4]bool{true,false,false,false};f.m.selected_flags=selected[:];f.m.selected=0
 old_active,old_seat,old_chat,old_orders:=online_active,online_seat,online_chat_open,online_orders
 online_active=true;online_seat=0;online_chat_open=false;online_orders=nil
 defer {delete(online_orders);online_active=old_active;online_seat=old_seat;online_chat_open=old_chat;online_orders=old_orders}
 cam_x,cam_y,zoom:=f32(0),f32(0),f32(24);choice,page:=0,0;placing:=false;spell:Spell_Target_Mode;mode:=Hud_Order_Target.ATTACK
 event:sdl.Event;event.button.type=.MOUSE_BUTTON_DOWN;event.button.button=sdl.BUTTON_LEFT;event.button.x=HUD_WIDTH+3*24+1;event.button.y=4*24+1
 _=online_match_input(&f.m,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&mode)
 testing.expect(t,len(online_orders)==1 && online_orders[0].command==2 && online_orders[0].argument==0 && !f.attacks[0].active)
 event.button.button=sdl.BUTTON_RIGHT
 _=online_match_input(&f.m,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&mode)
 testing.expect(t,len(online_orders)==2 && online_orders[1].command==2 && online_orders[1].argument==0,"The original fighter context classifier chooses wall attack")
 f.rules[0].context_action=3
 _=online_match_input(&f.m,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell,&mode)
 testing.expect(t,len(online_orders)==3 && online_orders[2].command==1,"The worker context classifier does not replace explicit Attack with wall attack")
}
