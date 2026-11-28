package editor

import "core:testing"
import maps "../maps"

@(test)
fast_terrain_drags_remain_continuous :: proc(t: ^testing.T) {
 d:=maps.Document{width=16,height=16,tiles=make([]u16,256)};defer delete(d.tiles)
 diagonal:=terrain_stroke(&d,{1,1},{8,8},1,false)
 testing.expect(t,len(diagonal)==8 && diagonal[0]==[2]int{1,1} && diagonal[7]==[2]int{8,8},"A fast diagonal mouse movement must include every tile along the drag")
 reverse:=terrain_stroke(&d,{8,3},{1,3},1,false)
 testing.expect(t,len(reverse)==8 && reverse[7]==[2]int{1,3},"Dragging left must remain continuous")
 broad:=terrain_stroke(&d,{0,0},{3,0},3,true)
 seen: [256]bool;valid:=true
 for p in broad {if p.x<0 || p.y<0 || p.x>=16 || p.y>=16 || seen[p.y*16+p.x] {valid=false;break};seen[p.y*16+p.x]=true}
 testing.expect(t,valid && len(broad)>0,"Wide mirrored strokes must clip at map edges and avoid duplicate cells")
}

@(test)
flood_fill_terrain_class_and_connectivity :: proc(t: ^testing.T) {
 d:=maps.Document{width=16,height=16,game_id="warcraft1",tiles=make([]u16,256),flags=make([]u16,256)}
 defer {delete(d.tiles);delete(d.flags)}
 for &tile,i in d.tiles {tile=32;d.flags[i]=1}
 d.tiles[1*16+1]=16;d.tiles[1*16+2]=17;d.tiles[2*16+2]=18;d.tiles[3*16+3]=19
 d.flags[17]=0;d.flags[18]=0;d.flags[34]=0;d.flags[51]=0
 points:=terrain_flood(&d,1,1,false)
 testing.expect(t,len(points)==3,"Fill must include connected tiles of the same terrain class without crossing diagonal gaps")
 mirrored:=terrain_flood(&d,1,1,true)
 testing.expect(t,len(mirrored)==6 && mirrored[3].x==14,"Mirroring must reproduce the connected area on the opposite side")
 rectangle:=terrain_rectangle(&d,{3,4},{1,2},false)
 testing.expect(t,len(rectangle)==9,"Reversed rectangle drags must include both endpoints")
 clipped:=terrain_rectangle(&d,{-2,-2},{1,1},false)
 testing.expect(t,len(clipped)==4,"Rectangles must clip to map bounds")
}

@(test)
terrain_edits_keep_history_and_protect_warcraft1_connections :: proc(t: ^testing.T) {
 d:=maps.Document{width=16,height=16,game_id="warcraft1",tiles=make([]u16,256),flags=make([]u16,256),wall_owners=make([]u8,256)}
 defer {delete(d.tiles);delete(d.flags);delete(d.wall_owners)}
 b:=Backend{game_id="warcraft1"}
 stroke: Edit;defer free_edit(&stroke)
 d.flags[1]=1
 error:=paint_terrain_points(b,&d,[][2]int{{0,0},{1,0}},{2,0},0,false,&stroke)
 testing.expect(t,error!="" && d.tiles[0]==0 && d.flags[1]==1 && len(stroke.cells)==0,"A rectangle crossing roads must fail before changing any terrain")
 error=paint_terrain_points(b,&d,[][2]int{{0,1},{1,1}},{2,0},0,false,&stroke)
 testing.expect(t,error=="" && len(stroke.cells)==2 && d.tiles[16]==2)
 apply_edit(&d,&stroke,false)
 testing.expect(t,d.tiles[16]==0 && d.tiles[17]==0,"One undo must restore the whole terrain operation")
 apply_edit(&d,&stroke,true)
 testing.expect(t,d.tiles[16]==2 && d.tiles[17]==2,"Redo must restore the complete terrain operation")
}
