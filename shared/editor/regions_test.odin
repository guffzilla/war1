package editor

import "core:testing"
import maps "../maps"

@(test)
area_paste_is_atomic_and_undoable :: proc(t: ^testing.T) {
 d:=maps.Document{game_id="warcraft1",width=16,height=16,tiles=make([]u16,256),flags=make([]u16,256),wall_owners=make([]u8,256)}
 defer {delete(d.tiles);delete(d.flags);delete(d.wall_owners);delete(d.units)}
 d.tiles[0]=17;d.wall_owners[0]=3
 append(&d.units,maps.Entity{1,1,0,0,42},maps.Entity{9,9,0,1,99})
 b:=Backend{game_id="warcraft1",kinds=[]Kind{{0,2,2,"Building"}}}
 partial,error:=copy_region(b,&d,{2,2},{3,3});defer free_region(&partial)
 testing.expect(t,error!="","Copy must reject an area cutting through a building")
 region,copy_error:=copy_region(b,&d,{0,0},{3,3});if !testing.expect(t,copy_error=="",copy_error) {return};defer free_region(&region)
 stroke: Edit;defer free_edit(&stroke)
 before:=d.tiles[8*16+8]
 testing.expect(t,paste_region(b,&d,&region,8,8,&stroke)!="" && d.tiles[8*16+8]==before && len(d.units)==2,"Blocked area paste must leave terrain and objects unchanged")
 ordered_remove(&d.units,1)
 testing.expect(t,paste_region(b,&d,&region,8,8,&stroke)=="" && d.tiles[8*16+8]==17 && d.wall_owners[8*16+8]==3 && len(d.units)==2)
 apply_edit(&d,&stroke,false)
 testing.expect(t,d.tiles[8*16+8]==before && len(d.units)==1,"Undo must restore terrain and remove pasted objects")
 apply_edit(&d,&stroke,true)
 testing.expect(t,d.tiles[8*16+8]==17 && d.units[1].x==9 && d.units[1].value==42,"Redo must restore the copied area and object properties")
}

@(test)
warcraft1_area_copy_and_cut_keep_connection_records :: proc(t: ^testing.T) {
 d:=maps.Document{game_id="warcraft1",width=64,height=64,tiles=make([]u16,4096),flags=make([]u16,4096),wall_owners=make([]u8,4096)}
 defer {delete(d.tiles);delete(d.flags);delete(d.wall_owners);delete(d.units);delete(d.roads);delete(d.walls)}
 append(&d.roads,maps.Line{0,2,8,2,0})
 for x in 0..=8 {d.tiles[2*64+x]=7;d.flags[2*64+x]=1}
 b:=Backend{game_id="warcraft1"}
 region,error:=copy_region(b,&d,{2,1},{4,3});if !testing.expect(t,error=="",error) {return};defer free_region(&region)
 testing.expect(t,len(region.roads)==3,"A copied area must retain the clipped road cells")
 paste: Edit;defer free_edit(&paste)
 testing.expect(t,paste_region(b,&d,&region,10,10,&paste)=="" && len(d.roads)==12 && d.flags[11*64+10]==1)
 blank:=Region_Clipboard{width=3,height=3,tiles=make([]u16,9),flags=make([]u16,9),wall_owners=make([]u8,9)};defer free_region(&blank)
 cut: Edit;defer free_edit(&cut)
 testing.expect(t,paste_region(b,&d,&blank,2,1,&cut,true)=="" && len(d.roads)==9 && d.flags[2*64+2]==0)
 apply_edit(&d,&cut,false)
 testing.expect(t,len(d.roads)==12 && d.flags[2*64+2]==1,"Undoing a cut must restore the original connection records")
}
