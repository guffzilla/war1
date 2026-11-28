package editor

import "core:testing"
import "core:strings"
import maps "../maps"

@(test)
group_move_and_paste_are_atomic :: proc(t: ^testing.T) {
 d:=maps.Document{width=16,height=16,game_id="warcraft2"}
 defer delete(d.units)
 append(&d.units,maps.Entity{1,1,0,0,17},maps.Entity{2,1,0,1,23},maps.Entity{6,1,0,2,31})
 b:=Backend{game_id="warcraft2",kinds=[]Kind{{0,1,1,"Unit"}}}
 group:=[]int{0,1}
 testing.expect(t,selection_move(b,&d,group,1,0),"Moving a group into its previous footprint should succeed")
 testing.expect(t,d.units[0].x==2 && d.units[1].x==3)
 testing.expect(t,!selection_move(b,&d,group,3,0),"One blocked object must reject the whole group move")
 testing.expect(t,d.units[0].x==2 && d.units[1].x==3 && d.units[2].x==6,"Rejected movement must preserve every position")
 clipboard:=make([dynamic]maps.Entity);defer delete(clipboard)
 selection_copy(&d,group,&clipboard)
 testing.expect(t,clipboard[0].x==0 && clipboard[1].x==1 && clipboard[0].owner==0 && clipboard[1].value==23)
 testing.expect(t,selection_paste(b,&d,clipboard[:],5,1)!="" && len(d.units)==3,"A partially blocked paste must add no objects")
 testing.expect(t,selection_paste(b,&d,clipboard[:],14,15)=="" && len(d.units)==5,"A group ending exactly at the map edge should fit")
 testing.expect(t,selection_paste(b,&d,clipboard[:],15,4)!="" && len(d.units)==5,"An out-of-bounds group must add no objects")
}

@(test)
box_selection_uses_footprints_and_preserves_additions :: proc(t: ^testing.T) {
 d:=maps.Document{width=16,height=16};defer delete(d.units)
 append(&d.units,maps.Entity{2,2,0,0,0},maps.Entity{8,8,0,0,0},maps.Entity{12,12,0,0,0})
 b:=Backend{kinds=[]Kind{{0,3,3,"Building"}}}
 selection:=make([dynamic]int);defer delete(selection)
 selection_box(b,&d,&selection,{5,5},{4,4})
 testing.expect(t,len(selection)==1 && selection[0]==0,"A reversed rectangle should select a footprint intersected at its edge")
 selection_box(b,&d,&selection,{8,8},{8,8})
 selection_box(b,&d,&selection,{4,4},{2,2})
 testing.expect(t,len(selection)==2 && selection[0]==0 && selection[1]==1,"Adding boxes should preserve existing selections without duplicates")
}

@(test)
group_native_placement_and_object_limit :: proc(t: ^testing.T) {
 d:=maps.Document{width=16,height=16,game_id="warcraft1"};defer delete(d.units)
 b:=Backend{game_id="warcraft1",kinds=[]Kind{{0,1,1,"Unit"}},can_place=proc(data: rawptr,d: ^maps.Document,e: maps.Entity,skip: int) -> string {return "Blocked terrain" if e.y==4 else ""}}
 clipboard:=[]maps.Entity{{0,0,0,0,1},{1,0,0,0,2}}
 testing.expect(t,selection_paste(b,&d,clipboard,2,4)!="" && len(d.units)==0,"Native terrain checks must reject the whole paste")
 append(&d.units,maps.Entity{0,2,0,0,0},maps.Entity{1,3,0,0,0})
 testing.expect(t,!selection_move(b,&d,[]int{0,1},0,1) && d.units[0].y==2 && d.units[1].y==3,"Native placement failure must restore the group")
 resize(&d.units,199)
 testing.expect(t,selection_paste(b,&d,clipboard,2,8)!="" && len(d.units)==199,"Warcraft I's object limit applies to the whole paste")
}

@(test)
edit_history_preserves_saved_state_and_group_undo :: proc(t: ^testing.T) {
 d:=maps.Document{width=16,height=16,name=strings.clone("Before")};defer {delete(d.name);delete(d.units)}
 append(&d.units,maps.Entity{1,1,0,0,17},maps.Entity{2,1,0,1,23})
 history:=make([dynamic]Edit);defer {for &e in history {free_edit(&e)};delete(history)}
 cursor,saved:=0,0
 unchanged:=Edit{objects=true,before=copy_units(d.units[:]),after=copy_units(d.units[:])}
 commit_edit(&history,&cursor,&unchanged,&saved)
 testing.expect(t,cursor==0 && len(history)==0 && cursor==saved,"Selecting without changing objects must leave history and saved state untouched")
 move:=Edit{objects=true,before=copy_units(d.units[:])}
 b:=Backend{kinds=[]Kind{{0,1,1,"Unit"}}}
 _=selection_move(b,&d,[]int{0,1},2,3)
 move.after=copy_units(d.units[:]);commit_edit(&history,&cursor,&move,&saved)
 saved=cursor
 cursor-=1;apply_edit(&d,&history[cursor],false)
 testing.expect(t,d.units[0].x==1 && d.units[1].y==1 && cursor!=saved,"Undo must restore all group members and mark the saved result as changed")
 apply_edit(&d,&history[cursor],true);cursor+=1
 testing.expect(t,d.units[0].x==3 && d.units[1].y==4 && d.units[1].value==23 && cursor==saved,"Redo must restore group data and return to the saved state")
 rename:=Edit{renamed=true,before_name=strings.clone("Before"),after_name=strings.clone("After")}
 apply_edit(&d,&rename,true);commit_edit(&history,&cursor,&rename,&saved);saved=cursor
 cursor-=1;apply_edit(&d,&history[cursor],false)
 testing.expect(t,d.name=="Before","Map names must participate in undo")
 replacement:=Edit{renamed=true,before_name=strings.clone("Before"),after_name=strings.clone("New branch")}
 apply_edit(&d,&replacement,true);commit_edit(&history,&cursor,&replacement,&saved)
 testing.expect(t,saved==-1 && d.name=="New branch","Replacing redo history must invalidate an unreachable saved state")
}

@(test)
native_rule_undo_restores_absent_and_custom_sections :: proc(t: ^testing.T) {
 d:=maps.Document{game_id=strings.clone("warcraft2")};defer maps.Destroy(&d)
 changed:=Edit{rules=true,after_rules=make([]u8,4)};defer free_edit(&changed)
 changed.after_rules[2]=17
 apply_edit(&d,&changed,true)
 testing.expect(t,len(maps.Native_Section(&d,"UDTA"))==4 && maps.Native_Section(&d,"UDTA")[2]==17)
 // Updating from the section itself must copy before releasing owned bytes.
 maps.Set_Native_Section(&d,"UDTA",maps.Native_Section(&d,"UDTA"))
 testing.expect(t,maps.Native_Section(&d,"UDTA")[2]==17)
 apply_edit(&d,&changed,false)
 testing.expect(t,len(maps.Native_Section(&d,"UDTA"))==0,"Undo must restore the absence of a native override")
 apply_edit(&d,&changed,true)
 testing.expect(t,maps.Native_Section(&d,"UDTA")[2]==17,"Redo must restore custom properties")
}

@(test)
scenario_settings_undo_preserves_independent_sections :: proc(t: ^testing.T) {
 d:=maps.Document{game_id=strings.clone("warcraft2")};defer maps.Destroy(&d)
 maps.Set_Native_Section(&d,"UDTA",[]u8{1,0})
 change:=Edit{settings=true,before_settings=capture_settings(&d)};defer free_edit(&change)
 maps.Set_Native_Section(&d,"UGRD",[]u8{1,0});maps.Set_Native_Section(&d,"ALOW",[]u8{4,5,6})
 change.after_settings=capture_settings(&d)
 apply_edit(&d,&change,false)
 testing.expect(t,len(maps.Native_Section(&d,"UGRD"))==0 && len(maps.Native_Section(&d,"ALOW"))==0 && len(maps.Native_Section(&d,"UDTA"))==2)
 apply_edit(&d,&change,true)
 testing.expect(t,len(maps.Native_Section(&d,"UGRD"))==2 && maps.Native_Section(&d,"ALOW")[1]==5,"Redo must restore both technology sections without replacing unit properties")
}
