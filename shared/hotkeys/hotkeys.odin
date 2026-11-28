package hotkeys

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

CAPACITY :: 256
Chord :: struct {key: sdl.Scancode, ctrl,alt,shift: bool}
Entry :: struct {
 id,label,category: string,
 original,grid,current: Chord,
 // A slot is exclusive within a card. Variants occupying the same slot
 // (for example Archer/Ranger) may safely share a binding.
 slots: [256]u8,
}
Profile :: struct {entries: [CAPACITY]Entry,count: int,path: string,ready: bool}
Saved :: struct {version: int,bindings: map[string]Chord}
Editor :: struct {active,capturing: bool,selected,offset: int,before: [CAPACITY]Chord,status: string,status_buffer: [512]u8}
Status :: proc(e: ^Editor,value: string) {n:=copy(e.status_buffer[:],transmute([]u8)value);e.status=string(e.status_buffer[:n])}

Init :: proc(p: ^Profile,filename: string) {
 if p.ready {return}
 root:=sdl.GetPrefPath("wcarena","Warcraft Arena")
 if root!=nil {p.path=fmt.aprintf("%s%s",root,filename);sdl.free(root)} else {p.path=strings.clone(filename)}
 p.ready=true
}
Find :: proc(p: ^Profile,id: string) -> int {for i in 0..<p.count {if p.entries[i].id==id {return i}};return -1}
Add :: proc(p: ^Profile,id,label,category: string,key,grid: sdl.Scancode,card,slot: int) -> int {
 i:=Find(p,id)
 if i<0 {
  if p.count>=CAPACITY {return -1}
  i=p.count;p.count+=1
  p.entries[i]=Entry{id=strings.clone(id),label=strings.clone(label),category=strings.clone(category),original=Chord{key=key},grid=Chord{key=grid},current=Chord{key=key}}
 }
 if card>=0 && card<256 {p.entries[i].slots[card]=u8(slot+1)}
 return i
}
Destroy :: proc(p: ^Profile) {for i in 0..<p.count {e:=p.entries[i];delete(e.id);delete(e.label);delete(e.category)};delete(p.path);p^={}}
Valid :: proc(c: Chord) -> bool {return int(c.key)>=0 && int(c.key)<512}
Reserved :: proc(key: sdl.Scancode) -> bool {
 if key>=._1 && key<=._0 || key>=.KP_1 && key<=.KP_0 {return true}
 #partial switch key {case .ESCAPE,.F10,.RETURN,.KP_ENTER,.LGUI,.RGUI,.F5,.F8,.F9,.LEFT,.RIGHT,.UP,.DOWN,.PAGEUP,.PAGEDOWN,.MINUS,.EQUALS:return true}
 return false
}
Load :: proc(p: ^Profile) {
 bytes,err:=os.read_entire_file(p.path,context.allocator);if err!=nil {return};defer delete(bytes)
 saved: Saved
 defer {for id in saved.bindings {delete(id)};delete(saved.bindings)}
 if json.unmarshal(bytes,&saved)!=nil {return}
 if saved.version!=1 {return}
 for id,c in saved.bindings {i:=Find(p,id);if i>=0 && Valid(c) {p.entries[i].current=c}}
}
Save :: proc(p: ^Profile) -> bool {
 saved:=Saved{version=1,bindings=make(map[string]Chord,context.temp_allocator)}
 for i in 0..<p.count {saved.bindings[p.entries[i].id]=p.entries[i].current}
 bytes,err:=json.marshal(saved);if err!=nil {return false};defer delete(bytes)
 tmp:=fmt.tprintf("%s.tmp",p.path)
 if os.write_entire_file(tmp,bytes)!=nil {return false}
 return os.rename(tmp,p.path)==nil
}
Mods :: proc(mod: sdl.Keymod) -> (ctrl,alt,shift: bool) {
 return mod&sdl.KMOD_CTRL!={},mod&sdl.KMOD_ALT!={},mod&sdl.KMOD_SHIFT!={}
}
Matches :: proc(p: ^Profile,id: string,key: sdl.Scancode,mod: sdl.Keymod) -> bool {
 i:=Find(p,id);if i<0 {return false}
 c:=p.entries[i].current;ctrl,alt,shift:=Mods(mod)
 return c.key!=.UNKNOWN && c.key==key && c.ctrl==ctrl && c.alt==alt && c.shift==shift
}
Name :: proc(c: Chord) -> string {
 if c.key==.UNKNOWN {return "Unbound"}
 return fmt.tprintf("%s%s%s%s","Ctrl+" if c.ctrl else "","Alt+" if c.alt else "","Shift+" if c.shift else "",string(sdl.GetScancodeName(c.key)))
}
Hint :: proc(p: ^Profile,id: string) -> string {i:=Find(p,id);return Name(p.entries[i].current) if i>=0 else ""}
Grid_Key :: proc(slot: int) -> sdl.Scancode {keys:=[9]sdl.Scancode{.Q,.W,.E,.A,.S,.D,.Z,.X,.C};return keys[clamp(slot,0,8)]}
Overlap :: proc(a,b: Entry) -> bool {
 for slot,i in a.slots {if slot!=0 && b.slots[i]!=0 && slot!=b.slots[i] {return true}}
 return false
}
Conflict :: proc(p: ^Profile,index: int,c: Chord) -> int {
 if c.key==.UNKNOWN {return -1}
 for i in 0..<p.count {if i!=index && p.entries[i].current==c && Overlap(p.entries[index],p.entries[i]) {return i}}
 return -1
}
// Preserve native letters when available; fill missing descriptor keys with
// an unused letter. All executable commands start with an assigned shortcut.
Complete_Defaults :: proc(p: ^Profile) {
 for i in 0..<p.count {
  if p.entries[i].original.key!=.UNKNOWN {continue}
  for key:=int(sdl.Scancode.A);key<=int(sdl.Scancode.Z);key+=1 {
   c:=Chord{key=sdl.Scancode(key)}
   if Conflict(p,i,c)<0 {p.entries[i].original=c;p.entries[i].current=c;break}
  }
 }
}
Open :: proc(p: ^Profile,e: ^Editor) {e^=Editor{active=true,selected=-1};for i in 0..<p.count {e.before[i]=p.entries[i].current}}
Cancel :: proc(p: ^Profile,e: ^Editor) {for i in 0..<p.count {p.entries[i].current=e.before[i]};e.active=false;e.capturing=false}
Preset :: proc(p: ^Profile,grid: bool) {for i in 0..<p.count {p.entries[i].current=p.entries[i].grid if grid else p.entries[i].original}}

// Editor geometry is expressed on a 960x640 canvas and fitted to the current
// game's logical viewport, so both engines use identical input and clipping.
Canvas :: proc(r: ^sdl.Renderer) -> (scale,ox,oy: f32) {
 w,h:i32;_=sdl.GetRenderLogicalPresentation(r,&w,&h,nil)
 if w<=0 || h<=0 {_=sdl.GetRenderOutputSize(r,&w,&h)}
 scale=min(f32(w)/960,f32(h)/640);return scale,(f32(w)-960*scale)/2,(f32(h)-640*scale)/2
}
Contains :: proc(x,y: f32,b: sdl.FRect) -> bool {return x>=b.x && y>=b.y && x<b.x+b.w && y<b.y+b.h}
ROWS :: 12
Event :: proc(p: ^Profile,e: ^Editor,r: ^sdl.Renderer,event: sdl.Event) -> bool {
 if !e.active || event.type==.QUIT || event.type==.WINDOW_CLOSE_REQUESTED {return false}
 if event.type==.KEY_DOWN && !event.key.repeat {
  key:=event.key.scancode
  if e.capturing {
   if key==.ESCAPE {e.capturing=false;return true}
   if key==.LCTRL || key==.RCTRL || key==.LSHIFT || key==.RSHIFT || key==.LALT || key==.RALT {return true}
   c: Chord
   c.key=key;c.ctrl,c.alt,c.shift=Mods(event.key.mod)
   if key==.BACKSPACE || key==.DELETE {c={}}
   if Reserved(key) {
    e.status="This key is reserved for menus, navigation or control groups. Choose another key.";return true
   }
   other:=Conflict(p,e.selected,c)
   if other>=0 {Status(e,fmt.tprintf("Conflicts with %s. Choose another key or unbind that action first.",p.entries[other].label));return true}
   p.entries[e.selected].current=c;e.capturing=false;e.status="Changed. Apply saves your bindings."
   return true
  }
  if key==.ESCAPE {Cancel(p,e);return true}
  if key==.PAGEUP {e.offset=max(0,e.offset-ROWS)}
  if key==.PAGEDOWN {e.offset=min(max(0,p.count-ROWS),e.offset+ROWS)}
 }
 if event.type==.MOUSE_WHEEL && !e.capturing {e.offset=clamp(e.offset-int(event.wheel.y)*3,0,max(0,p.count-ROWS))}
 if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
  s,ox,oy:=Canvas(r);x,y:=(event.button.x-ox)/s,(event.button.y-oy)/s
  if Contains(x,y,{34,570,180,40}) {Preset(p,false);e.capturing=false;e.status="Original defaults selected. Apply to save."}
  else if Contains(x,y,{224,570,190,40}) {Preset(p,true);e.capturing=false;e.status="QWERTY Grid selected. Apply to save."}
  else if Contains(x,y,{650,570,130,40}) {
   if Save(p) {e.active=false;e.capturing=false} else {e.status="Could not save hotkeys. Your changes are still open."}
  } else if Contains(x,y,{794,570,130,40}) {Cancel(p,e)}
  else if Contains(x,y,{34,122,890,ROWS*32}) {
   index:=e.offset+int((y-122)/32)
   if index<p.count {e.selected=index;e.capturing=true;e.status="Press a key or combination. Backspace clears; Escape cancels capture."}
  }
 }
 return true
}
Box :: proc(r: ^sdl.Renderer,s,ox,oy: f32,b: sdl.FRect,color: sdl.Color) {rect:=sdl.FRect{ox+b.x*s,oy+b.y*s,b.w*s,b.h*s};_=sdl.SetRenderDrawColor(r,color.r,color.g,color.b,color.a);_=sdl.RenderFillRect(r,&rect)}
Text :: proc(r: ^sdl.Renderer,font: ^ttf.Font,s,ox,oy,x,y,max_w: f32,value: string,color: sdl.Color) {
 c,_:=strings.clone_to_cstring(value,context.temp_allocator)
 surface:=ttf.RenderText_Blended(font,c,len(value),color);if surface==nil {return}
 texture:=sdl.CreateTextureFromSurface(r,surface);defer sdl.DestroySurface(surface);if texture==nil {return};defer sdl.DestroyTexture(texture)
 factor:=min(20/f32(surface.h),max_w/f32(max(1,surface.w)))
 rect:=sdl.FRect{ox+x*s,oy+y*s,f32(surface.w)*factor*s,f32(surface.h)*factor*s};_=sdl.RenderTexture(r,texture,nil,&rect)
}
Draw :: proc(p: ^Profile,e: ^Editor,r: ^sdl.Renderer,font: ^ttf.Font,title: string) {
 if !e.active {return}
 s,ox,oy:=Canvas(r);_=sdl.SetRenderDrawBlendMode(r,sdl.BLENDMODE_BLEND)
 Box(r,s,ox,oy,{0,0,960,640},{12,17,25,255})
 gold:=sdl.Color{240,218,163,255};white:=sdl.Color{230,233,240,255}
 Text(r,font,s,ox,oy,34,24,890,fmt.tprintf("%s - Hotkeys",title),gold)
 Text(r,font,s,ox,oy,34,56,890,"Click an action, then press its key. Scroll for more actions. Menu, navigation and control group keys stay reserved.",white)
 Text(r,font,s,ox,oy,34,92,250,"Category",gold);Text(r,font,s,ox,oy,260,92,500,"Action",gold);Text(r,font,s,ox,oy,760,92,164,"Binding",gold)
 for row in 0..<min(ROWS,p.count-e.offset) {
  i:=row+e.offset;entry:=p.entries[i];y:=f32(122+row*32)
  Box(r,s,ox,oy,{34,y,890,30},{62,68,85,255} if e.selected==i else sdl.Color{25,33,45,255})
  Text(r,font,s,ox,oy,42,y+5,208,entry.category,gold)
  Text(r,font,s,ox,oy,260,y+5,480,entry.label,white)
  Text(r,font,s,ox,oy,760,y+5,156,"Press key..." if e.capturing && e.selected==i else Name(entry.current),gold)
 }
 Text(r,font,s,ox,oy,34,516,890,fmt.tprintf("Showing %d-%d of %d",e.offset+1,min(p.count,e.offset+ROWS),p.count),white)
 Text(r,font,s,ox,oy,34,544,890,e.status,gold)
 labels:=[4]string{"Original Defaults","QWERTY Grid","Apply","Cancel"}
 boxes:=[4]sdl.FRect{{34,570,180,40},{224,570,190,40},{650,570,130,40},{794,570,130,40}}
 for b,i in boxes {Box(r,s,ox,oy,b,{64,54,82,255});Text(r,font,s,ox,oy,b.x+10,b.y+10,b.w-20,labels[i],white)}
}
