package warcraft1

import "core:testing"
import hk "../../shared/hotkeys"
import sdl "vendor:sdl3"

@(test)
native_command_bindings_and_peasant_selection :: proc(t: ^testing.T) {
 hotkeys_ensure(false);defer hotkeys_shutdown()
 for i in 0..<command_hotkeys.count {testing.expect(t,hk.Conflict(&command_hotkeys,i,command_hotkeys.entries[i].current)<0,"Native default keys must not conflict within a card")}
 for record in NATIVE_COMMAND_RECORDS {
  i:=hk.Find(&command_hotkeys,record.label_key)
  testing.expect(t,i>=0,"Every extracted command must appear in the editor")
  if i>=0 {testing.expect(t,command_hotkeys.entries[i].original.key!=.UNKNOWN,"Every command must have a default key")}
 }
 buildings=make([dynamic]Building);defer {for b in buildings {delete(b.queue)};delete(buildings);buildings=nil}
 append(&buildings,Building{kind=40,team=0,health=800,selected=true,native_selection_order=1,native_slot=1})
 current_scenario.allowed=0x7fffff;local_player_team=0
 found:=false
 for command in selection_commands() {
  if command.action!="train" || command.kind!=2 {continue}
  found=true
  testing.expect(t,command_hotkey_matches(command,.P,{}),"Peasant must use P on a selected Town Hall")
  i:=hk.Find(&command_hotkeys,command_binding_id(command));command_hotkeys.entries[i].current=hk.Chord{key=.J,ctrl=true}
  testing.expect(t,command_hotkey_matches(command,.J,sdl.KMOD_LCTRL))
  testing.expect(t,!command_hotkey_matches(command,.P,{}),"Remapping must remove the old shortcut")
  command_hotkeys.entries[i].current={}
  testing.expect(t,!command_hotkey_matches(command,.P,{}),"Unbinding must remove the shortcut without a P fallback")
 }
 testing.expect(t,found,"A completed Town Hall must expose its Peasant command")
 hk.Preset(&command_hotkeys,true)
 i:=hk.Find(&command_hotkeys,"train_peasant")
 testing.expect(t,i>=0 && command_hotkeys.entries[i].current.key==.Q,"QWERTY Grid must bind the first Town Hall slot to Q")
 hk.Preset(&command_hotkeys,false)
 game_started=true;player_gold=2000;player_wood=2000;native_local_command_pending=false
 _=handle_game_key(.P,{})
 testing.expect(t,len(buildings[0].queue)==1 && buildings[0].queue[0]==2,"Pressing P must actually queue a Peasant")
 testing.expect(t,player_gold==1600,"The hotkey must use the normal production cost")
 verify_mine_order_feedback(t)
}

verify_mine_order_feedback :: proc(t: ^testing.T) {
 units=make([dynamic]Unit);defer {delete(units);units=nil}
 mines=make([dynamic]Mine);defer {delete(mines);mines=nil}
 append(&units,Unit{entity_id=41,native_slot=2,kind=2,team=0,x=1,y=1,health=30,selected=true})
 append(&mines,Mine{entity_id=42,native_slot=3,x=10,y=10,health=100,gold=1000})
 visible[10*MAP_W+10]=true
 testing.expect(t,mine_order_feedback(10.5,10.5),"Right-clicking a visible mine with a worker must flash it")
 testing.expect(t,mine_order_flash.entity==42 && units[0].selected && !mines[0].selected,"Feedback must preserve worker selection")
 visible[10*MAP_W+10]=false
 testing.expect(t,!mine_order_feedback(10.5,10.5),"Hidden mines cannot receive selection feedback")
 visible[10*MAP_W+10]=true;units[0].kind=0
 testing.expect(t,!mine_order_feedback(10.5,10.5),"Combat units must not trigger mining feedback")
 visible[10*MAP_W+10]=false
}
