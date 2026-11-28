package editor

import maps "../maps"

selection_has :: proc(selection: []int,index: int) -> bool {
 for item in selection {if item==index {return true}}
 return false
}

selection_first :: proc(selection: []int) -> int {return selection[0] if len(selection)>0 else -1}

selection_box :: proc(b: Backend,d: ^maps.Document,selection: ^[dynamic]int,a,z: [2]int) {
 left,top:=min(a.x,z.x),min(a.y,z.y)
 right,bottom:=max(a.x,z.x)+1,max(a.y,z.y)+1
 for e,i in d.units {
  k:=kind_for(b,e.kind)
  if e.x<right && e.x+k.w>left && e.y<bottom && e.y+k.h>top && !selection_has(selection^[:],i) {append(selection,i)}
 }
}

selection_copy :: proc(d: ^maps.Document,selection: []int,clipboard: ^[dynamic]maps.Entity) {
 clear(clipboard)
 x,y:=d.width,d.height
 for index in selection {if index>=0 && index<len(d.units) {e:=d.units[index];x=min(x,e.x);y=min(y,e.y);append(clipboard,e)}}
 for &e in clipboard^ {e.x-=x;e.y-=y}
}

// Apply every candidate first, so footprints and native resource spacing are
// checked against the final group position. A rejected move restores all units.
selection_move :: proc(b: Backend,d: ^maps.Document,selection: []int,dx,dy: int) -> bool {
 if dx==0 && dy==0 {return true}
 for index in selection {if index<0 || index>=len(d.units) {return false}}
 for index in selection {d.units[index].x+=dx;d.units[index].y+=dy}
 valid:=true
 for index in selection {if !object_fits(b,d,d.units[index],index) {valid=false;break}}
 if !valid {for index in selection {d.units[index].x-=dx;d.units[index].y-=dy}}
 return valid
}

// Pasting is atomic: the whole group must fit the terrain, native spacing,
// existing objects and object budget. No partial armies are left on failure.
selection_paste :: proc(b: Backend,d: ^maps.Document,clipboard: []maps.Entity,x,y: int) -> string {
 if len(clipboard)==0 {return "Copy objects before pasting."}
 if len(d.units)+len(clipboard)>(200 if b.game_id=="warcraft1" else 10000) {return "This group exceeds the map object limit."}
 start:=len(d.units)
 for object in clipboard {e:=object;e.x+=x;e.y+=y;append(&d.units,e)}
 for index in start..<len(d.units) {
  if !object_fits(b,d,d.units[index],index) {resize(&d.units,start);return "The entire group must fit clear terrain without overlapping objects."}
 }
 return ""
}
