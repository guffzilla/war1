package warcraft2

import sdl "vendor:sdl3"

Online_Selection :: struct {
 dragging,additive,moved: bool,
 x,y,last_x,last_y: f32,
 groups: Control_Groups,
 voice_pending:bool,
 voice_unit:int,
}
online_selection: Online_Selection

online_selection_reset :: proc() {
 for &group in online_selection.groups {delete(group)}
 online_selection={}
}

online_selection_eligible :: proc(m:^Match_State,index:int,owned:bool) -> bool {
 if index<0 || index>=len(m.world.units) || index>=len(m.alive) || !m.alive[index] || index>=len(m.motions) {return false}
 unit:=m.world.units[index]
 if unit_is_start_location_marker(unit.kind) || owned && (online_seat>=8 || int(unit.owner)!=online_seat) {return false}
 if online_seat>=8 {return true} // The observer snapshot is already server-filtered.
 return fog_entity_visible_with_invisibility(&m.fog,unit,m.motions[index],&m.assets,m.invisibility_ticks,index,online_seat if online_seat<8 else 0)
}

online_selection_group_key :: proc(m:^Match_State,event:sdl.Event) -> bool {
 if event.type!=.KEY_DOWN || online_chat_open {return false}
 index:=-1
 #partial switch event.key.scancode {
 case ._1:index=0;case ._2:index=1;case ._3:index=2;case ._4:index=3;case ._5:index=4
 case ._6:index=5;case ._7:index=6;case ._8:index=7;case ._9:index=8;case ._0:index=9
 }
 if index<0 {return false}
 if event.key.mod&sdl.KMOD_CTRL!={} {
  hits:=make([]bool,len(m.selected_flags),context.temp_allocator)
  for selected,i in m.selected_flags {hits[i]=selected && online_selection_eligible(m,i,true)}
  _=gameplay_control_group_assign(&online_selection.groups,index,hits,m.alive)
 } else {
  hits:=make([]bool,len(m.selected_flags),context.temp_allocator)
  _=gameplay_control_group_collect(&online_selection.groups,index,hits,m.alive)
  count:=0;for &hit,i in hits {hit=hit && online_selection_eligible(m,i,true);if hit {count+=1}}
  if count>0 {m.selected,_=gameplay_selection_combine(m.selected_flags,hits,event.key.mod&sdl.KMOD_SHIFT!={},false);online_selection.voice_pending=true;online_selection.voice_unit=m.selected}
 }
 return true
}

online_selection_event :: proc(m:^Match_State,event:sdl.Event,cam_x,cam_y,zoom:f32,targeting:bool) -> bool {
 s:=&online_selection
 if targeting {s.dragging=false;return false}
 if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT && event.button.x>=HUD_WIDTH && event.button.y<698 {
  s.dragging=true;s.moved=false;s.x=event.button.x;s.y=event.button.y;s.last_x=s.x;s.last_y=s.y
  s.additive=sdl.GetModState()&sdl.KMOD_SHIFT!={}
  return true
 }
 if !s.dragging {return false}
 if event.type==.MOUSE_MOTION {s.last_x=event.motion.x;s.last_y=event.motion.y;s.moved=s.moved || (s.last_x-s.x)*(s.last_x-s.x)+(s.last_y-s.y)*(s.last_y-s.y)>=25;return true}
 if event.type!=.MOUSE_BUTTON_UP || event.button.button!=sdl.BUTTON_LEFT {return false}
 s.dragging=false;s.last_x=event.button.x;s.last_y=event.button.y
 s.moved=s.moved || (s.last_x-s.x)*(s.last_x-s.x)+(s.last_y-s.y)*(s.last_y-s.y)>=25
 hits:=make([]bool,len(m.selected_flags),context.temp_allocator)
 if s.moved {
  left,right:=(max(f32(HUD_WIDTH),min(s.x,s.last_x))-HUD_WIDTH)/zoom+cam_x,(max(f32(HUD_WIDTH),max(s.x,s.last_x))-HUD_WIDTH)/zoom+cam_x
  top,bottom:=min(s.y,s.last_y)/zoom+cam_y,max(s.y,s.last_y)/zoom+cam_y
  for unit,i in m.world.units {
   if !online_selection_eligible(m,i,true) || int(unit.kind)>=len(m.assets.rules) || m.assets.rules[unit.kind].flags&0x20!=0 {continue}
   w,h:=unit_footprint(&m.assets,unit.kind);x,y:=motion_tile_anchor(m.motions[i],unit,&m.assets)
   hits[i]=f32(x)<right && f32(x+w)>left && f32(y)<bottom && f32(y+h)>top
  }
 } else {
  x,y:=(s.last_x-HUD_WIDTH)/zoom+cam_x,s.last_y/zoom+cam_y
  for at:=m.render_order_count-1;at>=0;at-=1 {
   i:=m.render_order[at];if !online_selection_eligible(m,i,false) {continue}
   unit:=m.world.units[i];w,h:=unit_footprint(&m.assets,unit.kind)
   left,top:=f32(m.motions[i].x)/32-f32(w)/2,f32(m.motions[i].y)/32-f32(h)/2
   if x>=left && x<left+f32(w) && y>=top && y<top+f32(h) {hits[i]=true;break}
  }
 }
 // Group selection contains only owned units. A single foreign entity can
 // still be inspected, but never mixed into an owned control group.
 if s.additive {for &hit,i in hits {hit=hit && online_selection_eligible(m,i,true)};for &chosen,i in m.selected_flags {chosen=chosen && online_selection_eligible(m,i,true)}}
 m.selected,_=gameplay_selection_combine(m.selected_flags,hits,s.additive,!s.moved)
 for hit,i in hits {if hit && m.selected_flags[i] && online_seat<8 && (m.world.units[i].owner==15 || online_selection_eligible(m,i,true)) {s.voice_pending=true;s.voice_unit=i;break}}
 return true
}

online_selection_draw :: proc(renderer:^sdl.Renderer) {
 s:=&online_selection;if !s.dragging || !s.moved {return}
 left,right:=max(f32(HUD_WIDTH),min(s.x,s.last_x)),max(s.x,s.last_x)
 rect:=sdl.FRect{left,min(s.y,s.last_y),max(0,right-left),abs(s.last_y-s.y)}
 _=sdl.SetRenderDrawColor(renderer,175,220,255,240);_=sdl.RenderRect(renderer,&rect)
}
