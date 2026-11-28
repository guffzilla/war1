package warcraft2

import "core:testing"
import "core:sync"
import "core:fmt"
import hk "../../shared/hotkeys"
import sdl "vendor:sdl3"

@(test)
complete_command_catalog_and_context_dispatch :: proc(t: ^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 hotkeys_ensure("",false);defer hotkeys_shutdown()
 for c in NATIVE_BUILDING_COMMANDS {testing.expect(t,hk.Find(&command_hotkeys,hotkey_building_id(c))>=0,"Every production/research descriptor needs a binding")}
 for worker in ([2]u8{2,3}) {for page in 1..=2 {for slot in 0..<8 {
  item,_,ok:=hud_build_item(worker,page,slot)
  if ok {testing.expect(t,hk.Find(&command_hotkeys,fmt.tprintf("build.%d",item))>=0,"Every build-menu item needs a binding")}
 }}}
 for spell in SPELL_HOTKEYS {testing.expect(t,hk.Find(&command_hotkeys,spell.id)>=0,"Every supported spell needs a binding")}
 for i in 0..<command_hotkeys.count {
  entry:=command_hotkeys.entries[i]
  testing.expect(t,entry.original.key!=.UNKNOWN,fmt.tprintf("Missing original key: %s",entry.id))
  testing.expect(t,hk.Conflict(&command_hotkeys,i,entry.current)<0,fmt.tprintf("Default conflict: %s",entry.id))
 }
 world_units:=[4]Placed_Unit{{kind=74,owner=0},{kind=10,owner=0},{kind=2,owner=0},{kind=58,owner=0}}
 world:=Pud{units=world_units[:]};initialize_native_player_defaults(&world)
 assets:=Unit_Assets{rules=make([]Unit_Rule,127)};defer delete(assets.rules)
 assets.rules[74].flags=0x20
 assets.rules[58].flags=0x20
 alive:=[4]bool{true,true,true,true};construction:[4]Construction_State;training:[4]Training_Order;research:[4]Research_Order
 event:sdl.Event;event.key.type=.KEY_DOWN;event.key.scancode=.P
 command:=hotkey_command(event,&world,&assets,alive[:],construction[:],training[:],research[:],0,0,0,false)
 testing.expect(t,command.found && command.x<HUD_WIDTH,"Town Hall P must activate the Peasant card slot")
 testing.expect(t,building_command_start(&world,&assets,alive[:],construction[:],training[:],research[:],0,0,hud_build_slot(command.x,command.y)),"The resolved hotkey slot must actually start training")
 testing.expect(t,training[0].active && training[0].item==2)
 training[0]={}
 testing.expect(t,!hotkey_command(event,&world,&assets,alive[:],construction[:],training[:],research[:],0,1,0,false).found,"Enemy buildings must never accept hotkeys")
 i:=hk.Find(&command_hotkeys,"train.2");command_hotkeys.entries[i].current=hk.Chord{key=.J}
 testing.expect(t,!hotkey_command(event,&world,&assets,alive[:],construction[:],training[:],research[:],0,0,0,false).found)
 event.key.scancode=.J
 testing.expect(t,hotkey_command(event,&world,&assets,alive[:],construction[:],training[:],research[:],0,0,0,false).found)
 construction[0]={active=true,complete=false}
 testing.expect(t,!hotkey_command(event,&world,&assets,alive[:],construction[:],training[:],research[:],0,0,0,false).found,"Incomplete buildings must stay gated")
 event.key.scancode=.B
 command=hotkey_command(event,&world,&assets,alive[:],construction[:],training[:],research[:],1,0,0,false)
 testing.expect(t,command.found && command.y>590,"Mage B must select Blizzard through its card")
 construction[0]={}
 harvest:[4]Harvest_Order;selected:=[4]bool{false,false,true,false}
 match:=Match_State{world=world,assets=assets,alive=alive[:],selected=2,selected_flags=selected[:],construction=construction[:],training_orders=training[:],research_orders=research[:],harvest_orders=harvest[:]}
 online_seat=0;online_active=false;online_chat_open=false
 cam_x,cam_y,zoom:=f32(0),f32(0),f32(32);choice,page:=0,0;placing:=false;spell_mode:=Spell_Target_Mode.NONE;order_mode:=Hud_Order_Target.NONE
 _=online_match_input(&match,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell_mode,&order_mode)
 testing.expect(t,page==1 && !placing,"Online B must open the same basic building page")
 event.key.scancode=.F
 _=online_match_input(&match,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell_mode,&order_mode)
 testing.expect(t,placing,"Online F must choose Farm through the building card")
 cancel:=hk.Find(&command_hotkeys,"cancel");command_hotkeys.entries[cancel].current=hk.Chord{key=.K};event.key.scancode=.K;order_mode=.MOVE
 _=online_match_input(&match,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell_mode,&order_mode)
 testing.expect(t,order_mode==.NONE,"A custom Cancel binding must cancel online targeting")
 online_chat_open=true;page=0;event.key.scancode=.B
 _=online_match_input(&match,event,&cam_x,&cam_y,&zoom,&choice,&placing,&page,&spell_mode,&order_mode)
 testing.expect(t,page==0,"Typing in chat must not activate command bindings")
 online_chat_open=false
 hk.Preset(&command_hotkeys,true)
 for i in 0..<command_hotkeys.count {testing.expect(t,hk.Conflict(&command_hotkeys,i,command_hotkeys.entries[i].current)<0,fmt.tprintf("Grid conflict: %s",command_hotkeys.entries[i].id))}
 verify_mine_order_feedback(t)
}

verify_mine_order_feedback :: proc(t: ^testing.T) {
 world_units:=[2]Placed_Unit{{kind=2,owner=0,x=1,y=1},{kind=92,owner=15,x=4,y=4}}
 world:=Pud{width=8,height=8,units=world_units[:]}
 assets:=Unit_Assets{rules=make([]Unit_Rule,127)};defer delete(assets.rules)
 assets.rules[92].footprint_w=3;assets.rules[92].footprint_h=3;assets.rules[92].flags=0x20
 motions:=[2]Native_Motion{initialize_unit_motion(&assets,world_units[0]),initialize_unit_motion(&assets,world_units[1])}
 alive:=[2]bool{true,true};selected:=[2]bool{true,false};invisibility:[2]int
 fog:=fog_of_war_create(8,8);defer fog_of_war_destroy(&fog)
 for &v in fog.visible {v=true}
 e:sdl.Event;e.button.type=.MOUSE_BUTTON_DOWN;e.button.button=sdl.BUTTON_RIGHT;e.button.x=HUD_WIDTH+4.5*32;e.button.y=4.5*32
 testing.expect(t,mine_order_feedback(e,&world,&assets,motions[:],alive[:],selected[:],&fog,invisibility[:],0,0,0,32,nil,0))
 testing.expect(t,mine_order_flash.entity==2 && selected[0] && !selected[1],"Feedback must preserve worker selection")
 testing.expect(t,SOUND_REGISTRY_PATHS[0][GOLD_MINE_SELECTION_SOUND-1]=="Gamesfx/bldg/mine.wav","Use the actual mine selection sample")
 selected[0]=false
 testing.expect(t,!mine_order_feedback(e,&world,&assets,motions[:],alive[:],selected[:],&fog,invisibility[:],0,0,0,32,nil,0))
}
