package warcraft1
import "core:testing"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import maps "../../shared/maps"
import editor "../../shared/editor"

@(test)
custom_map_sizes_load_navigate_edit_and_snapshot :: proc(t: ^testing.T) {
 old_w,old_h:=MAP_W,MAP_H
 old_tables:=editor_detach_tables();defer editor_restore_tables(old_tables)
 defer {MAP_W,MAP_H=old_w,old_h}
 for size in ([4]int{32,64,96,128}) {
  d:=maps.Document{version=1,game_id=strings.clone("warcraft1"),name=strings.clone("Size regression"),width=size,height=size,tiles=make([]u16,size*size),flags=make([]u16,size*size),wall_owners=make([]u8,size*size)}
  testing.expect(t,maps.Validate(&d,"warcraft1")=="","Every supported size must validate")
  path:=fmt.tprintf("analysis/size-%d.wcamap",size)
  testing.expect(t,maps.Save(&d,path)=="")
  scenario,error:=make_editor_scenario(path,0)
  testing.expect(t,error=="" && scenario.width==size && len(scenario.editor_tiles)==size*size)
  current_scenario=scenario
  testing.expect(t,load_terrain_cells(),"Installed terrain tables must load for extended maps")
  testing.expect(t,MAP_W==size && MAP_H==size)
  native_unit_grid_flags={};native_unit_grid_owner={};native_occupancy_owner_kind={};native_unit_grid_initialized=true
  point:=[2]int{2,2};goal:=[2]int{size-2,size-2}
  for step in 0..<size*2 {
   if point==goal {break}
   path:=native_plan_path(point,goal)
   testing.expect(t,path[0]<8,"Far-corner path must be available")
   if path[0]>=8 {break}
   point=native_step_point(point,int(path[0]))
  }
  testing.expect(t,point==goal,"Movement must reach cells beyond the old 64x64 boundary")
  edge:=size-2
  changes,paint_error:=editor_paint_terrain(nil,&d,[][2]int{{edge,edge}},editor.Tile{0,0},0)
  testing.expect(t,paint_error=="", "Painting near the far edge must succeed")
  _=changes
  a:=Editor_Assets{};append(&a.tiles,editor.Tile{0,0})
  testing.expect(t,editor_structure(&a,&d,edge,edge,2,0)=="" && editor_structure(&a,&d,edge-1,edge,2,0)=="", "Walls must connect at the far map edge")
  testing.expect(t,editor_structure(&a,&d,edge,edge,0,0)=="" && len(d.walls)==1 && d.walls[0].x1==edge-1, "Erasing a wall must preserve its neighbor with the correct row stride")
  delete(a.tiles)
  // Region operations must retain roads beyond coordinate 63.
  lines:=[1]maps.Line{{edge,edge,edge,edge,0}}
  copied:=editor.region_lines(lines[:],edge,edge,1,1,true)
  testing.expect(t,len(copied)==1 && copied[0].x1==0 && copied[0].y1==0)
  delete(copied)
  cells:=size*size
  view:=server_view(0,true)
  testing.expect(t,view.width==size && view.height==size && len(view.tiles)==cells && len(view.fog)==cells)
  // Legacy array JSON remains readable after storage capacity increases.
  legacy: [MAX_MAP_CELLS]u16
  testing.expect(t,json.unmarshal(transmute([]u8)string("[12,34]"),&legacy)==nil && legacy[0]==12 && legacy[1]==34)
  release_scenario(&current_scenario);maps.Destroy(&d);_=os.remove(path)
 }
}


