package hotkeys

import "core:testing"
import "core:os"
import "core:fmt"
import sdl "vendor:sdl3"

@(test)
context_conflicts_and_modifiers :: proc(t: ^testing.T) {
 p: Profile;defer Destroy(&p)
 move:=Add(&p,"move","Move","Orders",.M,.Q,0,0)
 stop:=Add(&p,"stop","Stop","Orders",.S,.W,0,1)
 train:=Add(&p,"train","Train","Production",.M,.Q,1,0)
 variant:=Add(&p,"variant","Variant","Production",.M,.Q,1,0)
 testing.expect(t,Conflict(&p,stop,Chord{key=.M})==move,"Coexisting actions must conflict")
 testing.expect(t,Conflict(&p,train,Chord{key=.M})<0,"Different cards may reuse keys")
 testing.expect(t,Conflict(&p,variant,Chord{key=.M})<0,"Exclusive slot variants may reuse keys")
 p.entries[move].current=Chord{key=.K,ctrl=true}
 testing.expect(t,Matches(&p,"move",.K,sdl.KMOD_RCTRL),"Either Ctrl key must match")
 testing.expect(t,!Matches(&p,"move",.K,{}),"Modifier must be required")
 testing.expect(t,!Matches(&p,"move",.M,{}),"Old binding must stop working")
 p.entries[move].current={}
 testing.expect(t,!Matches(&p,"move",.UNKNOWN,{}),"Unbound actions must never match")
}

@(test)
capture_cancel_and_presets :: proc(t: ^testing.T) {
 p: Profile;defer Destroy(&p)
 i:=Add(&p,"move","Move","Orders",.M,.Q,0,0)
 e: Editor;Open(&p,&e);e.selected=i;e.capturing=true
 event:sdl.Event;event.key.type=.KEY_DOWN;event.key.scancode=.K;event.key.mod=sdl.KMOD_LALT
 _=Event(&p,&e,nil,event)
 testing.expect(t,p.entries[i].current==Chord{key=.K,alt=true} && !e.capturing)
 Cancel(&p,&e)
 testing.expect(t,p.entries[i].current.key==.M && !e.active,"Cancel must restore the original bindings")
 Preset(&p,true);testing.expect(t,p.entries[i].current.key==.Q)
 Preset(&p,false);testing.expect(t,p.entries[i].current.key==.M)
 Open(&p,&e);e.selected=i;e.capturing=true;event.key.scancode=.F10
 _=Event(&p,&e,nil,event)
 testing.expect(t,e.capturing && p.entries[i].current.key==.M,"Reserved keys cannot replace a binding")
 event.key.scancode=.BACKSPACE;_=Event(&p,&e,nil,event)
 testing.expect(t,p.entries[i].current.key==.UNKNOWN,"Backspace must unbind")
}

@(test)
persistent_overrides_and_atomic_replacement :: proc(t: ^testing.T) {
 dir,err:=os.make_directory_temp("","wca-hotkeys-*",context.allocator);testing.expect(t,err==nil);if err!=nil {return}
 defer {_=os.remove(dir);delete(dir)}
 p: Profile;defer Destroy(&p)
 p.path=fmt.aprintf("%s/bindings.json",dir)
 defer {_=os.remove(p.path)}
 i:=Add(&p,"move","Move","Orders",.M,.Q,0,0)
 p.entries[i].current=Chord{key=.K,shift=true}
 testing.expect(t,Save(&p))
 p.entries[i].current={}
 Load(&p);testing.expect(t,p.entries[i].current==Chord{key=.K,shift=true})
 p.entries[i].current={};testing.expect(t,Save(&p),"Saving again must atomically replace the old file")
 p.entries[i].current.key=.M;Load(&p)
 testing.expect(t,p.entries[i].current.key==.UNKNOWN,"Unbound state must survive restart")
}
