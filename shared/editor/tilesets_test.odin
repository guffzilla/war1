package editor

import "core:testing"
import maps "../maps"
import sdl "vendor:sdl3"

@(test)
tileset_conversion_rolls_back_failures_and_supports_undo :: proc(t: ^testing.T) {
 State :: struct {fail: bool}
 state:=State{fail=true}
 b:=Backend{data=&state,tilesets=[]string{"One","Two"},load_tileset=proc(data: rawptr,r: ^sdl.Renderer,d: ^maps.Document,b: ^Backend,convert: bool) -> string {
  state:=cast(^State)data;d.flags[0]=99
  return "Unavailable" if state.fail else ""
 }}
 d:=maps.Document{width=16,height=16,tiles=make([]u16,256),flags=make([]u16,256),wall_owners=make([]u8,256)}
 defer {delete(d.tiles);delete(d.flags);delete(d.wall_owners)}
 d.tiles[0]=17;d.flags[0]=2;d.wall_owners[0]=3
 failed,error:=convert_tileset(&b,&d,nil,1);defer free_edit(&failed)
 testing.expect(t,error!="" && d.era==0 && d.flags[0]==2 && d.tiles[0]==17,"Failed conversion must preserve the original map")
 state.fail=false
 edit,ok:=convert_tileset(&b,&d,nil,1);defer free_edit(&edit)
 testing.expect(t,ok=="" && d.era==1 && d.flags[0]==99 && d.wall_owners[0]==3)
 apply_edit(&d,&edit,false)
 testing.expect(t,d.era==0 && d.flags[0]==2 && d.tiles[0]==17 && d.wall_owners[0]==3,"Undo must restore the original tileset and terrain")
 apply_edit(&d,&edit,true)
 testing.expect(t,d.era==1 && d.flags[0]==99 && d.wall_owners[0]==3,"Redo must restore converted terrain and wall ownership")
}
