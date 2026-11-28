package editor

import "core:fmt"
import "core:mem"
import "core:strconv"
import "core:strings"
import maps "../maps"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

edit_properties :: proc(window: ^sdl.Window,r: ^sdl.Renderer,font: ^ttf.Font,b: Backend,d: ^maps.Document,initial: int,config: Settings_Page={}) -> bool {
 scratch: mem.Dynamic_Arena;mem.dynamic_arena_init(&scratch)
 defer mem.dynamic_arena_destroy(&scratch)
 old_temp:=context.temp_allocator;context.temp_allocator=mem.dynamic_arena_allocator(&scratch)
 defer {context.temp_allocator=old_temp}
 kinds:=make([dynamic]int);defer delete(kinds)
 index:=0
 for k,i in b.kinds {if len(config.items)>0 || k.id<110 && k.id!=94 && k.id!=95 {if k.id==initial {index=len(kinds)};append(&kinds,i)}}
 if len(kinds)==0 {return false}
 active:=-1;input: string;defer delete(input)
 message: string
 status_text: [512]u8
 title:=config.title if config.title!="" else "Warcraft II - Unit Properties"
 help:=config.help if config.help!="" else "These map rules affect every unit of the chosen type."
 footer:=config.footer if config.footer!="" else "Map prices use multiples of 10. Construction rate is a native rate, not seconds."
 reset_label:=config.reset_label if config.reset_label!="" else "Reset all unit types to defaults"
 for {
  event: sdl.Event
  for sdl.PollEvent(&event) {
   _=sdl.ConvertEventToRenderCoordinates(r,&event)
   field,delta:=-1,0;apply_input,accept:=false,false
   if event.type==.QUIT || event.type==.WINDOW_CLOSE_REQUESTED {_=sdl.PushEvent(&event);return false}
   if event.type==.KEY_DOWN {
    if event.key.scancode==.ESCAPE {if active>=0 {active=-1} else {return false}}
    if event.key.scancode==.RETURN && active>=0 {apply_input=true}
    if event.key.scancode==.BACKSPACE && active>=0 && len(input)>0 {old:=input;input=strings.clone(input[:len(input)-1]);delete(old)}
    if active<0 {
     if event.key.scancode==.LEFT {index=(index+len(kinds)-1)%len(kinds)}
     if event.key.scancode==.RIGHT {index=(index+1)%len(kinds)}
    }
   }
   if event.type==.TEXT_INPUT && active>=0 {
    incoming:=string(event.text.text);digits:=true
    for byte in incoming {if byte<'0' || byte>'9' {digits=false}}
    if digits && len(input)+len(incoming)<=6 {old:=input;input=fmt.aprintf("%s%s",input,incoming);delete(old)}
   }
   if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
    x,y:=event.button.x,event.button.y
    if inside({250,140,135,36},x,y) {index=(index+len(kinds)-1)%len(kinds);active=-1}
    if inside({895,140,135,36},x,y) {index=(index+1)%len(kinds);active=-1}
    if inside({890,698,140,38},x,y) {return false}
    if inside({735,698,140,38},x,y) {apply_input=active>=0;accept=true}
    if inside({250,698,260,38},x,y) {if config.reset!=nil {config.reset(b.data,d)} else {maps.Set_Native_Section(d,"UDTA",nil)};active=-1;message="Defaults restored. Apply saves this change; Cancel restores the previous settings."}
    for _,i in b.properties {
     top:=218+f32(i)*41
     if inside({650,top,52,32},x,y) {field=i;delta=-1;active=-1}
     if inside({920,top,52,32},x,y) {field=i;delta=1;active=-1}
     if inside({714,top,194,32},x,y) {active=i;delete(input);input=fmt.aprintf("%d",b.property_value(b.data,d,b.kinds[kinds[index]].id,i));message="Type a value and press Enter. Escape cancels the input."}
    }
   }
   kind:=b.kinds[kinds[index]].id
   if apply_input {
    value,valid:=strconv.parse_int(input,10)
    property:=b.properties[active]
    if !valid || value<property.min || value>property.max || value%property.step!=0 {
     message=fmt.tprintf("Enter %d to %d, in increments of %d.",property.min,property.max,property.step);accept=false
    } else {message=b.property_change(b.data,d,kind,active,value);if message=="" {active=-1} else {accept=false}}
   }
   if field>=0 {
    property:=b.properties[field];step:=property.step
    if sdl.GetModState() & {.LSHIFT,.RSHIFT}!={} {step*=10}
    current:=b.property_value(b.data,d,kind,field);value:=clamp(current+delta*step,property.min,property.max)
    if value!=current {message=b.property_change(b.data,d,kind,field,value)}
   }
   if accept {message=b.validate(b.data,d);if message=="" {return true}}
  }
  fill(r,{0,0,1280,800},{12,19,29});fill(r,{218,62,844,696},{24,33,45})
  text(r,font,250,82,title)
  text(r,font,250,112,help)
  button(r,font,{250,140,135,36},"< Previous");button(r,font,{895,140,135,36},"Next >")
  button(r,font,{397,140,486,36},b.kinds[kinds[index]].name)
  text(r,font,250,187,"Click a value to type, or use - / +. Shift changes ten steps.")
  kind:=b.kinds[kinds[index]].id
  for property,i in b.properties {
   top:=218+f32(i)*41;text(r,font,275,top+6,property.label)
   button(r,font,{650,top,52,32},"-")
   button(r,font,{714,top,194,32},fmt.tprintf("%s_",input) if active==i else fmt.tprintf("%d",b.property_value(b.data,d,kind,i)),active==i)
   button(r,font,{920,top,52,32},"+")
  }
  text(r,font,250,644,message)
  text(r,font,250,672,footer)
  button(r,font,{250,698,260,38},reset_label)
  button(r,font,{735,698,140,38},"Apply");button(r,font,{890,698,140,38},"Cancel")
  next_status: [512]u8;copy(next_status[:len(next_status)-1],message);status_text=next_status;message=buffer(status_text[:])
  _=sdl.RenderPresent(r);sdl.Delay(16);free_all(context.temp_allocator)
 }
}
