package editor

import "core:c"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import maps "../maps"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

Tile :: struct {id,flags: u16}
Kind :: struct {id,w,h: int,name: string}
Property :: struct {label: string,min,max,step: int}
TERRAIN_CATEGORIES :: [8]string{"All terrain","Ground","Forest","Rock","Water","Shore","Walls","Other"}
kind_for :: proc(b: Backend,id: int) -> Kind {for k in b.kinds {if k.id==id {return k}};return {id,1,1,"Unknown"}}
object_at :: proc(b: Backend,d: ^maps.Document,x,y: int) -> int {
 for i:=len(d.units)-1;i>=0;i-=1 {e:=d.units[i];k:=kind_for(b,e.kind);if x>=e.x && y>=e.y && x<e.x+k.w && y<e.y+k.h {return i}}
 return -1
}
object_fits :: proc(b: Backend,d: ^maps.Document,e: maps.Entity,skip: int=-1) -> bool {
 k:=kind_for(b,e.kind)
 if e.x<0 || e.y<0 || e.x+k.w>d.width || e.y+k.h>d.height {return false}
 for other,i in d.units {if i!=skip {o:=kind_for(b,other.kind);if e.x<other.x+o.w && e.x+k.w>other.x && e.y<other.y+o.h && e.y+k.h>other.y {return false}}}
 if b.can_place!=nil && b.can_place(b.data,d,e,skip)!="" {return false}
 return true
}
Backend :: struct {
 data: rawptr,
 game_id: string,
 tiles: []Tile,
 kinds: []Kind,
 draw_tile: proc(rawptr,^sdl.Renderer,u16,sdl.FRect),
 draw_unit: proc(rawptr,^sdl.Renderer,maps.Entity,sdl.FRect),
 validate: proc(rawptr,^maps.Document) -> string,
 native_pattern: cstring,
 import_native: proc(rawptr,string) -> (maps.Document,string),
 export_native: proc(^maps.Document,string) -> string,
 faction_kind: proc(int,int) -> int,
 structure: proc(rawptr,^maps.Document,int,int,int,int) -> string,
 can_place: proc(rawptr,^maps.Document,maps.Entity,int) -> string,
 paint_terrain: proc(rawptr,^maps.Document,[][2]int,Tile,int) -> ([]Cell_Change,string),
 tile_category: proc(rawptr,Tile) -> int,
 properties: []Property,
 property_value: proc(rawptr,^maps.Document,int,int) -> int,
 property_change: proc(rawptr,^maps.Document,int,int,int) -> string,
 settings: []Settings_Page,
 settings_prepare: proc(rawptr,int),
 region_repair: proc(rawptr,^maps.Document,int,int,int,int) -> string,
 tilesets: []string,
 load_tileset: proc(rawptr,^sdl.Renderer,^maps.Document,^Backend,bool) -> string,
}
Dialog :: struct {mutex: sync.Mutex,done,failed: bool,path: [32768]u8}
dialog_callback :: proc "c" (data: rawptr,files: [^]cstring,filter: c.int) {
 d:=cast(^Dialog)data
 sync.lock(&d.mutex);defer sync.unlock(&d.mutex)
 d.failed=files==nil
 if files!=nil && files[0]!=nil {
  p:=string(files[0]);copy(d.path[:len(d.path)-1],p)
 }
 d.done=true
}
buffer :: proc(bytes: []u8) -> string {for b,i in bytes {if b==0 {return string(bytes[:i])}};return string(bytes)}
inside :: proc(r: sdl.FRect,x,y: f32) -> bool {return x>=r.x && y>=r.y && x<r.x+r.w && y<r.y+r.h}
fill :: proc(r: ^sdl.Renderer,b: sdl.FRect,c: [3]u8) {_=sdl.SetRenderDrawColor(r,c[0],c[1],c[2],255);rect:=b;_=sdl.RenderFillRect(r,&rect)}
text :: proc(r: ^sdl.Renderer,font: ^ttf.Font,x,y: f32,value: string) {
 c,_:=strings.clone_to_cstring(value,context.temp_allocator)
 surface:=ttf.RenderText_Blended(font,c,len(value),{235,225,205,255});if surface==nil {return};defer sdl.DestroySurface(surface)
 texture:=sdl.CreateTextureFromSurface(r,surface);if texture==nil {return};defer sdl.DestroyTexture(texture)
 dst:=sdl.FRect{x,y,f32(surface.w),f32(surface.h)};_=sdl.RenderTexture(r,texture,nil,&dst)
}
button :: proc(r: ^sdl.Renderer,font: ^ttf.Font,b: sdl.FRect,value: string,active: bool=false) {
 fill(r,b,{73,64,43} if active else {36,46,59});rect:=b
 _=sdl.SetRenderDrawColor(r,137,119,80,255);_=sdl.RenderRect(r,&rect)
 old_clip: sdl.Rect;_=sdl.GetRenderClipRect(r,&old_clip);clipped:=sdl.RenderClipEnabled(r)
 clip:=sdl.Rect{i32(b.x+4),i32(b.y+2),i32(max(0,b.w-8)),i32(max(0,b.h-4))}
 if clipped {right,bottom:=min(clip.x+clip.w,old_clip.x+old_clip.w),min(clip.y+clip.h,old_clip.y+old_clip.h);clip.x=max(clip.x,old_clip.x);clip.y=max(clip.y,old_clip.y);clip.w=max(0,right-clip.x);clip.h=max(0,bottom-clip.y)}
 _=sdl.SetRenderClipRect(r,&clip);text(r,font,b.x+8,b.y+6,value)
 _=sdl.SetRenderClipRect(r,&old_clip if clipped else nil)
}
Choose_Tileset :: proc(window: ^sdl.Window,r: ^sdl.Renderer,font: ^ttf.Font,game: string,names: []string) -> int {
 _=sdl.SetRenderLogicalPresentation(r,1280,800,.LETTERBOX)
 _=sdl.SetWindowTitle(window,"Warcraft Arena - Map Editor")
 _=sdl.SetWindowMouseGrab(window,false);_=sdl.SetWindowRelativeMouseMode(window,false)
 for {
  event: sdl.Event
  for sdl.PollEvent(&event) {
   _=sdl.ConvertEventToRenderCoordinates(r,&event)
   if event.type==.QUIT || event.type==.WINDOW_CLOSE_REQUESTED || event.type==.KEY_DOWN && event.key.scancode==.ESCAPE {return -1}
   if event.type==.MOUSE_BUTTON_DOWN && event.button.button==sdl.BUTTON_LEFT {
    for _,i in names {if inside({420,220+f32(i)*65,440,48},event.button.x,event.button.y) {return i}}
   }
  }
  fill(r,{0,0,1280,800},{12,19,29})
  text(r,font,420,110,game);text(r,font,420,155,"Choose the map tileset")
  for name,i in names {button(r,font,{420,220+f32(i)*65,440,48},name)}
  text(r,font,420,560,"Escape returns to Warcraft Arena")
  _=sdl.RenderPresent(r);sdl.Delay(16);free_all(context.temp_allocator)
 }
}
// Each edit stores one stroke's prior state. Bounded history avoids a full
// document copy on every painted cell and supports both undo and redo.
Cell_Change :: struct {index: int,before,after: Tile,before_wall_owner,after_wall_owner: u8}
Edit :: struct {cells: [dynamic]Cell_Change,before,after: [dynamic]maps.Entity,objects: bool,structures: bool,before_roads,after_roads,before_walls,after_walls: [dynamic]maps.Line,metadata: bool,before_players,after_players: [8]maps.Player,before_resources,after_resources: [8]maps.Resources,dimensions: bool,before_width,before_height,after_width,after_height: int,before_tiles,after_tiles,before_flags,after_flags: [dynamic]u16,before_wall_owners,after_wall_owners: [dynamic]u8,renamed: bool,before_name,after_name: string,rules: bool,before_rules,after_rules: []u8,settings: bool,before_settings,after_settings: Settings_State,tileset: bool,before_era,after_era: int}
free_edit :: proc(e: ^Edit) {delete(e.cells);delete(e.before);delete(e.after);delete(e.before_roads);delete(e.after_roads);delete(e.before_walls);delete(e.after_walls);delete(e.before_tiles);delete(e.after_tiles);delete(e.before_flags);delete(e.after_flags);delete(e.before_wall_owners);delete(e.after_wall_owners);delete(e.before_name);delete(e.after_name);delete(e.before_rules);delete(e.after_rules);free_settings(&e.before_settings);free_settings(&e.after_settings);e^={}}
copy_units :: proc(src: []maps.Entity) -> [dynamic]maps.Entity {dst:=make([dynamic]maps.Entity);append(&dst,..src);return dst}
copy_lines :: proc(src: []maps.Line) -> [dynamic]maps.Line {dst:=make([dynamic]maps.Line);append(&dst,..src);return dst}
copy_u16 :: proc(src: []u16) -> [dynamic]u16 {dst:=make([dynamic]u16);append(&dst,..src);return dst}
copy_u8 :: proc(src: []u8) -> [dynamic]u8 {dst:=make([dynamic]u8);append(&dst,..src);return dst}
apply_edit :: proc(d: ^maps.Document,e: ^Edit,redo: bool) {
 if redo {for cell in e.cells {d.tiles[cell.index]=cell.after.id;d.flags[cell.index]=cell.after.flags;if len(d.wall_owners)==len(d.tiles) {d.wall_owners[cell.index]=cell.after_wall_owner}}}
 else {for i:=len(e.cells)-1;i>=0;i-=1 {cell:=e.cells[i];d.tiles[cell.index]=cell.before.id;d.flags[cell.index]=cell.before.flags;if len(d.wall_owners)==len(d.tiles) {d.wall_owners[cell.index]=cell.before_wall_owner}}}
 if e.objects {clear(&d.units);append(&d.units,..(e.after[:] if redo else e.before[:]))}
 if e.structures {clear(&d.roads);clear(&d.walls);append(&d.roads,..(e.after_roads[:] if redo else e.before_roads[:]));append(&d.walls,..(e.after_walls[:] if redo else e.before_walls[:]))}
 if e.metadata {d.players=e.after_players if redo else e.before_players;d.resources=e.after_resources if redo else e.before_resources}
 if e.renamed {delete(d.name);d.name=strings.clone(e.after_name if redo else e.before_name)}
 if e.rules {maps.Set_Native_Section(d,"UDTA",e.after_rules if redo else e.before_rules)}
 if e.settings {restore_settings(d,e.after_settings if redo else e.before_settings)}
 if e.tileset {d.era=e.after_era if redo else e.before_era}
 if e.dimensions {
  tiles:=e.after_tiles[:] if redo else e.before_tiles[:]
  flags:=e.after_flags[:] if redo else e.before_flags[:]
  replacement_tiles:=make([]u16,len(tiles));replacement_flags:=make([]u16,len(flags))
  copy(replacement_tiles,tiles);copy(replacement_flags,flags)
  delete(d.tiles);delete(d.flags);d.tiles=replacement_tiles;d.flags=replacement_flags
  owners:=e.after_wall_owners[:] if redo else e.before_wall_owners[:]
  if len(owners)>0 {replacement_owners:=make([]u8,len(owners));copy(replacement_owners,owners);delete(d.wall_owners);d.wall_owners=replacement_owners}
  d.width=e.after_width if redo else e.before_width;d.height=e.after_height if redo else e.before_height
 }
}
commit_edit :: proc(history: ^[dynamic]Edit,cursor: ^int,stroke: ^Edit,saved_cursor: ^int) {
 if stroke.objects && len(stroke.before)==len(stroke.after) {
  same:=true;for e,i in stroke.before {if e!=stroke.after[i] {same=false;break}}
  if same {stroke.objects=false;delete(stroke.before);delete(stroke.after);stroke.before=nil;stroke.after=nil}
 }
 if len(stroke.cells)==0 && !stroke.objects && !stroke.metadata && !stroke.structures && !stroke.dimensions && !stroke.renamed && !stroke.rules && !stroke.settings && !stroke.tileset {return}
 if saved_cursor^>cursor^ {saved_cursor^=-1}
 for i in cursor^..<len(history^) {free_edit(&history^[i])}
 resize(history,cursor^);append(history,stroke^);stroke^={};cursor^+=1
 if len(history^)>100 {free_edit(&history^[0]);ordered_remove(history,0);cursor^-=1;if saved_cursor^>=0 {saved_cursor^-=1}}
}

Run :: proc(window: ^sdl.Window,r: ^sdl.Renderer,font: ^ttf.Font,initial_backend: Backend,d: ^maps.Document,initial_path: string="") -> (play_path: string) {
 b:=initial_backend
 _=sdl.SetRenderLogicalPresentation(r,1280,800,.LETTERBOX)
 _=sdl.SetWindowTitle(window,"Warcraft Arena - Map Editor")
 _=sdl.SetWindowMouseGrab(window,false);_=sdl.SetWindowRelativeMouseMode(window,false)
 _=sdl.StartTextInput(window);defer { _=sdl.StopTextInput(window) }
 tool,choice,owner,page:=0,0,0,0
 selected:=-1;drag_x,drag_y:=0,0
 selection:=make([dynamic]int);defer delete(selection)
 box_selecting:=false;box_start,box_end: [2]int
 grid:=false
 terrain_shape:=0;terrain_selecting,sampling:=false,false
 terrain_start,terrain_end: [2]int
 last_terrain: [2]int;has_last_terrain:=false
 area_start,area_end: [2]int;area_ready,area_selecting:=false,false
 region_clipboard: Region_Clipboard;defer free_region(&region_clipboard)
 clipboard_region:=false
 brush:=1;mirror:=false
 auto_edges:=true
 category:=0
 visible_tiles:=make([dynamic]int);defer delete(visible_tiles)
 clipboard:=make([dynamic]maps.Entity);defer delete(clipboard)
 maps.Configure_Players(d)
 if len(d.wall_owners)!=len(d.tiles) {delete(d.wall_owners);d.wall_owners=make([]u8,len(d.tiles))}
 zoom:=f32(24);cx,cy:=f32(0),f32(0)
 dirty,painting,dialog_open,save_dialog,play_after_save,confirm_exit:=false,false,false,false,false,false
 name_edit:=false
 export_dialog:=false
 path:=strings.clone(initial_path);defer delete(path)
 message: string
 status_text: [512]u8
 dialog: Dialog
 custom_directory := maps.Custom_Directory(b.game_id)
 defer delete(custom_directory)
 default_directory, _ := strings.clone_to_cstring(custom_directory)
 defer delete(default_directory)
 filters:=[1]sdl.DialogFileFilter{{"Warcraft Arena Map","wcamap"}}
 open_filters:=[1]sdl.DialogFileFilter{{"Supported Maps",b.native_pattern if b.native_pattern!=nil else "wcamap"}}
 export_filters:=[1]sdl.DialogFileFilter{{"Warcraft II PUD","pud"}}
 history:=make([dynamic]Edit);defer {for &e in history {free_edit(&e)};delete(history)}
 cursor,saved_cursor:=0,0;stroke: Edit
 defer free_edit(&stroke)
 viewport:=sdl.FRect{300,100,968,632}
 minimap_bounds:=sdl.FRect{24,430,252,232}
 minimap:=sdl.CreateTexture(r,.RGBA8888,.TARGET,256,256)
 defer {if minimap!=nil {sdl.DestroyTexture(minimap)}}
 minimap_dirty:=true;minimap_time:=u64(0);minimap_cursor:=-1;minimap_cells:=-1
 palette_changed:=false

 for {
  clear(&visible_tiles)
  selected_visible:=false
  for tile,i in b.tiles {
   if category==0 || b.tile_category!=nil && b.tile_category(b.data,tile)==category {append(&visible_tiles,i);selected_visible=selected_visible || choice==i}
  }
  if tool==0 && !selected_visible && len(visible_tiles)>0 {choice=visible_tiles[0]}
  if dialog_open {
   sync.lock(&dialog.mutex)
   done,failed:=dialog.done,dialog.failed
   chosen:=strings.clone(buffer(dialog.path[:]),context.temp_allocator)
   sync.unlock(&dialog.mutex)
   if done {
    dialog_open=false
    if failed {message="File chooser unavailable."}
    if chosen!="" {
     if save_dialog {
      target:=chosen
      extension:=".pud" if export_dialog else ".wcamap"
      if !strings.has_suffix(strings.to_lower(target,context.temp_allocator),extension) {target=fmt.tprintf("%s%s",target,extension)}
      message=b.validate(b.data,d)
      if message=="" {message=b.export_native(d,target) if export_dialog else maps.Save(d,target)}
      if message=="" {
       if !export_dialog {delete(path);path=strings.clone(target);dirty=false;saved_cursor=cursor}
       message="Native map exported." if export_dialog else "Map saved."
       if play_after_save {return strings.clone(path)}
      }
     } else {
      native:=!strings.has_suffix(strings.to_lower(chosen,context.temp_allocator),".wcamap")
      loaded: maps.Document;error: string
      if native && b.import_native!=nil {loaded,error=b.import_native(b.data,chosen)} else {loaded,error=maps.Load(chosen,b.game_id)}
      switched:=false
      if error=="" && loaded.era!=d.era {
       if b.load_tileset!=nil {error=b.load_tileset(b.data,r,&loaded,&b,false);switched=error==""} else {error="This map uses an unavailable tileset."}
      }
      if error=="" && !switched {error=b.validate(b.data,&loaded)}
      if error!="" {maps.Destroy(&loaded);message=error} else {
       maps.Destroy(d);d^=loaded
       if len(d.wall_owners)!=len(d.tiles) {delete(d.wall_owners);d.wall_owners=make([]u8,len(d.tiles))}
       delete(path);path="" if native else strings.clone(chosen);dirty=native;cx,cy=0,0
       maps.Configure_Players(d);selected=-1;clear(&selection);box_selecting=false;area_ready=false;area_selecting=false
       if switched {palette_changed=true;free_region(&region_clipboard);clipboard_region=false}
       minimap_dirty=true
       for &e in history {free_edit(&e)};clear(&history);cursor=0;saved_cursor=-1 if native else 0;message="Map opened."
      }
     }
    }
    play_after_save=false
   }
  }
  event: sdl.Event
  for sdl.PollEvent(&event) {
   _=sdl.ConvertEventToRenderCoordinates(r,&event)
   if dialog_open {continue}
   action:=0
   if event.type==.QUIT || event.type==.WINDOW_CLOSE_REQUESTED {action=6}
   if event.type==.KEY_DOWN && !event.key.repeat {
    key:=event.key.scancode
    if key==.ESCAPE {if name_edit {name_edit=false} else if sampling || terrain_selecting {sampling=false;terrain_selecting=false;painting=false} else if tool==6 || tool==8 || box_selecting || area_selecting {tool=3;box_selecting=false;area_selecting=false;painting=false} else {action=6}}
    if key==.F5 {action=2};if key==.F6 {action=3}
    if key==.F7 && b.export_native!=nil {action=10}
    if key==.F8 && b.property_change!=nil {action=15}
    if key==.F9 && len(b.settings)>0 {action=16}
    if key==.F10 && b.load_tileset!=nil {action=17}
    if key==.S && event.key.mod & {.LCTRL,.RCTRL} != {} {action=2}
    if key==.Z && event.key.mod & {.LCTRL,.RCTRL} != {} {action=7;name_edit=false}
    if key==.Y && event.key.mod & {.LCTRL,.RCTRL} != {} {action=8;name_edit=false}
    if name_edit {
     if key==.BACKSPACE && len(d.name)>0 {
      n:=len(d.name)-1;for n>0 && d.name[n]&0xc0==0x80 {n-=1}
      commit_edit(&history,&cursor,&stroke,&saved_cursor)
      rename:=Edit{renamed=true,before_name=strings.clone(d.name),after_name=strings.clone(d.name[:n])}
      delete(d.name);d.name=strings.clone(rename.after_name);commit_edit(&history,&cursor,&rename,&saved_cursor);dirty=true
     }
     if key==.RETURN {name_edit=false}
    } else {
     if key==.LEFT {cx-=4};if key==.RIGHT {cx+=4};if key==.UP {cy-=4};if key==.DOWN {cy+=4}
     if key==.T {tool=0;choice=0;page=0};if key==.U {tool=1;choice=0;page=0};if key==.E {tool=2}
     if key==.V && event.key.mod & {.LCTRL,.RCTRL}=={} {tool=3}
     if key==.R && b.structure!=nil {tool=4}
     if key==.W && b.structure!=nil {tool=5}
     if key==.G {grid=!grid}
     if key==.H {tool=7;area_ready=false;area_selecting=false;selected=-1;clear(&selection)}
     if key==.B && tool==0 {terrain_shape=(terrain_shape+1)%3;terrain_selecting=false}
     if key==.I {tool=0;sampling=!sampling;terrain_selecting=false}
     if key==.A {
      if event.key.mod & {.LCTRL,.RCTRL}!={} {
       tool=3;clear(&selection);for _,i in d.units {append(&selection,i)};selected=selection_first(selection[:])
      } else if b.paint_terrain!=nil {auto_edges=!auto_edges}
     }
     if key==.C && event.key.mod & {.LCTRL,.RCTRL}!={} {action=11}
     if key==.X && event.key.mod & {.LCTRL,.RCTRL}!={} {action=12}
     if key==.V && event.key.mod & {.LCTRL,.RCTRL}!={} {action=13}
     if key==.DELETE {action=14}
     if key==.Z && event.key.mod & {.LCTRL,.RCTRL} != {} {action=7}
     if key==.Y && event.key.mod & {.LCTRL,.RCTRL} != {} {action=8}
    }
   }
   if event.type==.TEXT_INPUT && name_edit && len(d.name)+len(string(event.text.text))<=120 {
    commit_edit(&history,&cursor,&stroke,&saved_cursor)
    rename:=Edit{renamed=true,before_name=strings.clone(d.name),after_name=fmt.aprintf("%s%s",d.name,string(event.text.text))}
    delete(d.name);d.name=strings.clone(rename.after_name);commit_edit(&history,&cursor,&rename,&saved_cursor);dirty=true
   }
   if event.type==.MOUSE_WHEEL {zoom=clamp(zoom+event.wheel.y*2,8,48)}
   if event.type==.MOUSE_BUTTON_UP && event.button.button==sdl.BUTTON_LEFT {
    if area_selecting {area_selecting=false;area_ready=true;message="Area selected. Ctrl+C copies terrain and objects; Ctrl+X cuts; Ctrl+V pastes."}
    if terrain_selecting && tool==0 && choice<len(b.tiles) {
     points:=terrain_rectangle(d,terrain_start,terrain_end,mirror)
     message=paint_terrain_points(b,d,points[:],b.tiles[choice],owner,auto_edges,&stroke)
     terrain_selecting=false
    }
    terrain_selecting=false
    if box_selecting {
     selection_box(b,d,&selection,box_start,box_end);selected=selection_first(selection[:]);box_selecting=false
     message=fmt.tprintf("%d objects selected. Drag to move; Ctrl+C copies; Delete removes.",len(selection))
    }
    if painting && b.can_place!=nil && len(stroke.cells)>0 {
     touched:=make([]bool,len(d.tiles),context.temp_allocator)
     for cell in stroke.cells {touched[cell.index]=true}
     for i:=len(d.units)-1;i>=0;i-=1 {
      e:=d.units[i];kind:=kind_for(b,e.kind);intersects:=false
      for yy in e.y..<min(d.height,e.y+kind.h) {for xx in e.x..<min(d.width,e.x+kind.w) {if touched[yy*d.width+xx] {intersects=true;break}};if intersects {break}}
      if intersects && b.can_place(b.data,d,e,i)!="" {
       if !stroke.objects {stroke.objects=true;stroke.before=copy_units(d.units[:])}
       ordered_remove(&d.units,i);selected=-1;clear(&selection)
      }
     }
     if stroke.objects {delete(stroke.after);stroke.after=copy_units(d.units[:])}
    }
    painting=false;commit_edit(&history,&cursor,&stroke,&saved_cursor)
   }
   if event.type==.MOUSE_BUTTON_DOWN {
    x,y:=event.button.x,event.button.y
    if tool>=2 && inside(minimap_bounds,x,y) && event.button.button==sdl.BUTTON_LEFT {
     cx=(x-minimap_bounds.x)/minimap_bounds.w*f32(d.width)-viewport.w/zoom/2
     cy=(y-minimap_bounds.y)/minimap_bounds.h*f32(d.height)-viewport.h/zoom/2
     painting=false;continue
    }
     if event.button.button==sdl.BUTTON_RIGHT {tool=3 if tool==6 || tool==8 else 2;box_selecting=false;area_selecting=false;painting=false}
    if event.button.button==sdl.BUTTON_LEFT {
     previous_players,previous_resources:=d.players,d.resources
     for i in 0..<6 {if inside({12+f32(i)*126,12,118,36},x,y) {action=i+1}}
     if inside({775,12,105,36},x,y) {action=7};if inside({890,12,105,36},x,y) {action=8}
     if inside({1010,12,258,36},x,y) {action=9}
     if inside({1090,740,178,32},x,y) && b.export_native!=nil {action=10}
     if inside({938,740,140,32},x,y) {grid=!grid}
     if tool!=0 && inside({310,740,180,32},x,y) {tool=7;area_ready=false;area_selecting=false;selected=-1;clear(&selection)}
     if inside({555,58,108,32},x,y) && b.property_change!=nil {action=15}
     if inside({670,58,110,32},x,y) && len(b.settings)>0 {action=16}
     if inside({310,58,225,32},x,y) && b.load_tileset!=nil {action=17}
     if tool==0 {
      if inside({310,740,180,32},x,y) {terrain_shape=(terrain_shape+1)%3;terrain_selecting=false}
      if inside({502,740,160,32},x,y) {sampling=!sampling}
     }
     if tool==3 {
      if inside({12,370,84,32},x,y) {action=11}
      if inside({104,370,84,32},x,y) {action=12}
      if inside({196,370,84,32},x,y) {action=13}
     }
     if tool==6 && inside({12,330,276,32},x,y) {tool=3}
     if inside({12,58,276,32},x,y) {name_edit=!name_edit}
     if inside({12,104,62,32},x,y) {tool=0;choice=0;page=0}
     if inside({82,104,62,32},x,y) {tool=1;choice=0;page=0}
     if inside({152,104,62,32},x,y) {tool=3}
     if inside({222,104,62,32},x,y) {tool=2}
     if inside({12,148,276,32},x,y) {owner=(owner+1)%5 if b.game_id=="warcraft1" else 0 if owner==15 else 15 if owner==7 else owner+1}
     playable_owner:=owner<(4 if b.game_id=="warcraft1" else 8)
     if tool==0 && inside({12,188,276,32},x,y) && b.tile_category!=nil {category=(category+1)%8;page=0}
     if tool==0 && category==6 && b.game_id=="warcraft2" && (inside({12,228,132,32},x,y) || inside({152,228,132,32},x,y)) {
      wanted_group:=11 if x<148 else 12
      for tile,i in b.tiles {if int(tile.id>>4)==wanted_group {choice=i;for visible,j in visible_tiles {if visible==i {page=j/20;break}};break}}
     }
     if playable_owner && tool!=0 {
      p:=&d.players[owner]
      if inside({12,188,132,32},x,y) {p.control=(p.control+1)%(4 if b.game_id=="warcraft2" else 3);dirty=true}
      if inside({152,188,132,32},x,y) {
       p.race=1-p.race;dirty=true
       if b.faction_kind!=nil {
        stroke.objects=true;stroke.before=copy_units(d.units[:])
        for &e in d.units {if e.owner==owner {e.kind=b.faction_kind(e.kind,p.race)}}
        stroke.after=copy_units(d.units[:])
       }
      }
      if inside({12,228,132,32},x,y) {p.team=(p.team+1)%8;dirty=true}
      if inside({152,228,132,32},x,y) && b.game_id=="warcraft2" {p.ai=(p.ai+1)%256;dirty=true}
     }
     if tool==3 && selected>=0 && selected<len(d.units) {
      if inside({12,290,276,32},x,y) || inside({12,330,276,32},x,y) {
       stroke.objects=true;stroke.before=copy_units(d.units[:])
       if y<325 {for index in selection {d.units[index].owner=owner}} else {
        delta:=1 if b.game_id=="warcraft2" else 1000;if sdl.GetModState() & {.LSHIFT,.RSHIFT}!={} {delta=-delta}
        for index in selection {
         if b.game_id=="warcraft2" {d.units[index].value=(d.units[index].value&0xff00)|clamp((d.units[index].value&255)+delta,0,255)}
         else {d.units[index].value=clamp(d.units[index].value+delta,0,65535)}
        }
       }
       stroke.after=copy_units(d.units[:]);commit_edit(&history,&cursor,&stroke,&saved_cursor);dirty=true
      }
     }
     if tool==0 {
      if inside({12,656,276,24},x,y) && b.paint_terrain!=nil {auto_edges=!auto_edges}
      if inside({12,728,132,32},x,y) {brush=3 if brush==1 else 5 if brush==3 else 9 if brush==5 else 1}
      if inside({152,728,132,32},x,y) {mirror=!mirror}
     } else if b.structure!=nil {
      if inside({12,728,132,32},x,y) {tool=4}
      if inside({152,728,132,32},x,y) {tool=5}
     }
     if owner<8 {for resource in 0..<3 {if inside({800+f32(resource)*156,58,148,32},x,y) {
      delta:=1000;if sdl.GetModState() & {.LSHIFT,.RSHIFT}!={} {delta=-1000}
      if resource==0 {d.resources[owner].gold=clamp(d.resources[owner].gold+delta,0,1000000)}
      if resource==1 {d.resources[owner].lumber=clamp(d.resources[owner].lumber+delta,0,1000000)}
      if resource==2 && b.game_id=="warcraft2" {d.resources[owner].oil=clamp(d.resources[owner].oil+delta,0,1000000)}
      dirty=true
     }}}
     if inside({12,684,124,32},x,y) {page=max(0,page-1)}
     if inside({148,684,124,32},x,y) {page+=1}
     count:=len(visible_tiles) if tool==0 else len(b.kinds)
     if tool<2 {for i in 0..<20 {if inside({12+f32(i%4)*68,272+f32(i/4)*78,62,70},x,y) && page*20+i<count {choice=visible_tiles[page*20+i] if tool==0 else page*20+i}}}
     if previous_players!=d.players || previous_resources!=d.resources {
      stroke.metadata=true;stroke.before_players=previous_players;stroke.after_players=d.players;stroke.before_resources=previous_resources;stroke.after_resources=d.resources
      commit_edit(&history,&cursor,&stroke,&saved_cursor)
     }
    }
    if inside(viewport,x,y) && event.button.button==sdl.BUTTON_LEFT {painting=true;name_edit=false;has_last_terrain=false}
   }
   if action==0 && (event.type==.MOUSE_BUTTON_DOWN || event.type==.KEY_DOWN || event.type==.TEXT_INPUT) {confirm_exit=false}
   if action==6 {
    if dirty && !confirm_exit {confirm_exit=true;message="Unsaved changes. Click Back again to discard, or Save."} else {return ""}
   } else if action!=0 {confirm_exit=false}
   if action>=11 && action<=14 {
    painting=false;box_selecting=false;terrain_selecting=false;commit_edit(&history,&cursor,&stroke,&saved_cursor)
    if (action==11 || action==12 || action==14) && tool==7 && area_ready {
     captured,error:=copy_region(b,d,area_start,area_end)
     message=error
     if error=="" {
      if action!=14 {free_region(&region_clipboard);region_clipboard=captured;clipboard_region=true}
      if action==12 || action==14 {
       width,height:=captured.width,captured.height
       blank:=Region_Clipboard{era=d.era,width=width,height=height,tiles=make([]u16,width*height),flags=make([]u16,width*height),wall_owners=make([]u8,width*height)}
       ground:=b.tiles[0];if b.tile_category!=nil {for tile in b.tiles {if b.tile_category(b.data,tile)==1 {ground=tile;break}}}
       for &tile,i in blank.tiles {tile=ground.id;blank.flags[i]=ground.flags}
       message=paste_region(b,d,&blank,min(area_start.x,area_end.x),min(area_start.y,area_end.y),&stroke,true)
       free_region(&blank);if message=="" {commit_edit(&history,&cursor,&stroke,&saved_cursor);selected=-1;clear(&selection);minimap_dirty=true}
      }
      if action==14 {free_region(&captured)}
      if message=="" {message="Area copied." if action==11 else "Area cleared. Ctrl+Z restores terrain, objects and connections."}
     }
    } else if action==11 || action==12 {
     if len(selection)>0 {selection_copy(d,selection[:],&clipboard);message=fmt.tprintf("Copied %d objects. Ctrl+V places the group; Escape cancels.",len(clipboard))}
     else {message="Select objects to copy or cut."}
     clipboard_region=false
    }
    if action==13 {
     if clipboard_region && len(region_clipboard.tiles)>0 {tool=8;message="Click the map to paste terrain and objects. Escape cancels."}
     else if len(clipboard)>0 {tool=6;message="Click the map to paste the group. Escape cancels."} else {message="Select and copy objects before pasting."}
    }
    if (action==12 || action==14) && tool!=7 && len(selection)>0 {
     stroke.objects=true;stroke.before=copy_units(d.units[:])
     for i:=len(d.units)-1;i>=0;i-=1 {if selection_has(selection[:],i) {ordered_remove(&d.units,i)}}
     stroke.after=copy_units(d.units[:]);commit_edit(&history,&cursor,&stroke,&saved_cursor);selected=-1;clear(&selection);dirty=true
    }
   }
   if action==1 {
    if tool==0 && len(visible_tiles)==0 {message="Choose a terrain tile before creating a new map.";continue}
    if dirty {message="Save or undo changes before creating a new map."} else {
     stroke.objects=true;stroke.before=copy_units(d.units[:]);clear(&d.units);stroke.after=copy_units(d.units[:])
     stroke.structures=true;stroke.before_roads=copy_lines(d.roads[:]);stroke.before_walls=copy_lines(d.walls[:]);clear(&d.roads);clear(&d.walls);selected=-1;clear(&selection)
     minimap_dirty=true
     tile:=b.tiles[choice] if tool==0 && choice<len(b.tiles) else b.tiles[0]
     if tool!=0 && b.tile_category!=nil {for candidate in b.tiles {if b.tile_category(b.data,candidate)==1 {tile=candidate;break}}}
     for old,i in d.tiles {append(&stroke.cells,Cell_Change{i,{old,d.flags[i]},tile,d.wall_owners[i],0});d.tiles[i]=tile.id;d.flags[i]=tile.flags;d.wall_owners[i]=0}
     commit_edit(&history,&cursor,&stroke,&saved_cursor);dirty=true;message="New map created using the selected terrain."
    }
   }
   if action==7 || action==8 {
    painting=false;commit_edit(&history,&cursor,&stroke,&saved_cursor)
    message=""
    if action==7 && cursor>0 {
     change:=&history[cursor-1];apply_edit(d,change,false)
     if change.tileset && b.load_tileset!=nil {message=b.load_tileset(b.data,r,d,&b,false)}
     if message=="" {cursor-=1;if change.tileset {palette_changed=true}} else {apply_edit(d,change,true)}
    }
    if action==8 && cursor<len(history) {
     change:=&history[cursor];apply_edit(d,change,true)
     if change.tileset && b.load_tileset!=nil {message=b.load_tileset(b.data,r,d,&b,false)}
     if message=="" {cursor+=1;if change.tileset {palette_changed=true}} else {apply_edit(d,change,false)}
    }
    selected=-1;clear(&selection);box_selecting=false;terrain_selecting=false
    minimap_dirty=true
    if message=="" && b.property_change!=nil {message=b.validate(b.data,d)}
   }
   if action==15 && b.property_change!=nil {
    painting=false;terrain_selecting=false;box_selecting=false;name_edit=false;commit_edit(&history,&cursor,&stroke,&saved_cursor)
    rules_edit:=Edit{rules=true}
    original:=maps.Native_Section(d,"UDTA");rules_edit.before_rules=make([]u8,len(original));copy(rules_edit.before_rules,original)
    initial:=b.kinds[choice].id if tool==1 && choice<len(b.kinds) else d.units[selected].kind if selected>=0 && selected<len(d.units) else 0
    accepted:=edit_properties(window,r,font,b,d,initial)
    if accepted {
     current:=maps.Native_Section(d,"UDTA");rules_edit.after_rules=make([]u8,len(current));copy(rules_edit.after_rules,current)
     if string(rules_edit.before_rules)!=string(rules_edit.after_rules) {commit_edit(&history,&cursor,&rules_edit,&saved_cursor);message="Unit properties updated. Ctrl+Z restores the previous rules."} else {free_edit(&rules_edit)}
    } else {maps.Set_Native_Section(d,"UDTA",rules_edit.before_rules);free_edit(&rules_edit)}
    validation:=b.validate(b.data,d);if validation!="" {message=validation}
   }
   if action==16 && len(b.settings)>0 {
    painting=false;terrain_selecting=false;box_selecting=false;name_edit=false;commit_edit(&history,&cursor,&stroke,&saved_cursor)
    player:=owner if owner<(4 if b.game_id=="warcraft1" else 8) else 0
    if b.settings_prepare!=nil {b.settings_prepare(b.data,player)}
    page_index:=choose_settings(r,font,b,player)
    message="Settings closed."
    if page_index>=0 {
     page:=b.settings[page_index];settings_edit:=Edit{settings=true,before_settings=capture_settings(d)}
     dialog_backend:=b;dialog_backend.kinds=page.items;dialog_backend.properties=page.properties;dialog_backend.property_value=page.value;dialog_backend.property_change=page.change
     accepted:=edit_properties(window,r,font,dialog_backend,d,page.items[0].id,page)
     if accepted {
      settings_edit.after_settings=capture_settings(d)
      if !same_settings(settings_edit.before_settings,settings_edit.after_settings) {commit_edit(&history,&cursor,&settings_edit,&saved_cursor);message="Scenario settings updated. Ctrl+Z restores the previous settings."} else {free_edit(&settings_edit)}
     } else {restore_settings(d,settings_edit.before_settings);free_edit(&settings_edit)}
     validation:=b.validate(b.data,d);if validation!="" {message=validation}
    }
   }
   if action==17 && b.load_tileset!=nil {
    painting=false;terrain_selecting=false;box_selecting=false;area_selecting=false;name_edit=false;commit_edit(&history,&cursor,&stroke,&saved_cursor)
    era:=Choose_Tileset(window,r,font,"Choose a map tileset",b.tilesets)
    message="Tileset unchanged."
    if era>=0 && era!=d.era {
     change,error:=convert_tileset(&b,d,r,era);message=error
     if error=="" {
      commit_edit(&history,&cursor,&change,&saved_cursor);palette_changed=true;minimap_dirty=true
      selected=-1;clear(&selection);area_ready=false;free_region(&region_clipboard);clipboard_region=false
      message="Tileset changed. Ctrl+Z restores the previous terrain."
     }
    }
   }
   if action==9 {
    painting=false;commit_edit(&history,&cursor,&stroke,&saved_cursor)
    decrement:=sdl.GetModState() & {.LSHIFT,.RSHIFT}!={}
    size:=d.width+((32 if !decrement else -32) if b.game_id=="warcraft1" else (16 if !decrement else -16))
    if d.width!=d.height {size=min(128,max(d.width,d.height)) if !decrement else min(128,max(16,min(d.width,d.height)))}
    if size<(32 if b.game_id=="warcraft1" else 16) || size>128 {message="Choose 32, 64, 96 or 128 tiles square." if b.game_id=="warcraft1" else "Native Warcraft II maps range from 16 to 128 tiles square.";continue}
    fits:=true
    for e in d.units {for k in b.kinds {if k.id==e.kind && (e.x+k.w>size || e.y+k.h>size) {fits=false}}}
    for lines in ([]([]maps.Line){d.roads[:],d.walls[:]}) {for line in lines {if max(line.x1,line.x2)>=size || max(line.y1,line.y2)>=size {fits=false}}}
    if !fits {message="Objects, roads or walls extend outside that size. Erase them before shrinking.";continue}
    tiles:=make([]u16,size*size);flags:=make([]u16,size*size)
    fill_tile:=b.tiles[0]
    if b.tile_category!=nil {for candidate in b.tiles {if b.tile_category(b.data,candidate)==1 {fill_tile=candidate;break}}}
    for y in 0..<size {for x in 0..<size {
     if x<d.width && y<d.height {tiles[y*size+x]=d.tiles[y*d.width+x];flags[y*size+x]=d.flags[y*d.width+x]}
     else {tiles[y*size+x]=fill_tile.id;flags[y*size+x]=fill_tile.flags}
    }}
    resize_edit:=Edit{dimensions=true,before_width=d.width,before_height=d.height,after_width=size,after_height=size}
    resize_edit.before_tiles=copy_u16(d.tiles);resize_edit.before_flags=copy_u16(d.flags);resize_edit.before_wall_owners=copy_u8(d.wall_owners)
    resize_edit.after_tiles=copy_u16(tiles);resize_edit.after_flags=copy_u16(flags)
    resized_owners:=make([]u8,size*size)
    for y in 0..<size {for x in 0..<size {if x<d.width && y<d.height {resized_owners[y*size+x]=d.wall_owners[y*d.width+x]}}}
    resize_edit.after_wall_owners=copy_u8(resized_owners)
    delete(d.tiles);delete(d.flags);d.tiles=tiles;d.flags=flags;d.width=size;d.height=size;dirty=true
    delete(d.wall_owners);d.wall_owners=resized_owners
    commit_edit(&history,&cursor,&resize_edit,&saved_cursor)
    message=fmt.tprintf("Square map resized to %d x %d. Ctrl+Z restores the previous size.",size,size)
    minimap_dirty=true
   }
   if action==2 || action==3 || action==4 || action==5 || action==10 {
    painting=false;commit_edit(&history,&cursor,&stroke,&saved_cursor)
    if action==3 {message=maps.Playable(d);if message!="" {continue}}
    if action==4 && dirty {message="Save changes before opening another map.";continue}
    save_dialog=action!=4;play_after_save=action==3;export_dialog=action==10
    if save_dialog && path!="" && action!=5 && !export_dialog {
     message=b.validate(b.data,d);if message=="" {message=maps.Save(d,path)}
     if message=="" {dirty=false;saved_cursor=cursor;message="Map saved.";if play_after_save {return strings.clone(path)}}
    } else {
     sync.lock(&dialog.mutex);dialog.done=false;dialog.failed=false;dialog.path={};sync.unlock(&dialog.mutex)
     dialog_open=true
     if save_dialog {sdl.ShowSaveFileDialog(dialog_callback,&dialog,window,raw_data(export_filters[:] if export_dialog else filters[:]),1,default_directory)}
     else {sdl.ShowOpenFileDialog(dialog_callback,&dialog,window,raw_data(open_filters[:]),1,default_directory,false)}
    }
   }
   if painting && (event.type==.MOUSE_MOTION || event.type==.MOUSE_BUTTON_DOWN) {
    x:=event.motion.x if event.type==.MOUSE_MOTION else event.button.x
    y:=event.motion.y if event.type==.MOUSE_MOTION else event.button.y
    if !inside(viewport,x,y) {continue}
    tx,ty:=int((x-viewport.x)/zoom+cx),int((y-viewport.y)/zoom+cy)
    if tx<0 || ty<0 || tx>=d.width || ty>=d.height {continue}
    hit_before:=object_at(b,d,tx,ty)
    if tool==0 && choice<len(b.tiles) && len(visible_tiles)>0 {
     if sampling {
      found:=false
      for tile,i in b.tiles {if tile.id==d.tiles[ty*d.width+tx] && tile.flags==d.flags[ty*d.width+tx] {choice=i;category=0;page=i/20;found=true;break}}
      message="Terrain sampled." if found else "That native tile is not in the current palette."
      sampling=false;painting=false;continue
     }
     if terrain_shape==1 {
      if event.type==.MOUSE_BUTTON_DOWN {terrain_start={tx,ty};terrain_end=terrain_start;terrain_selecting=true}
      else {terrain_end={tx,ty}}
      continue
     }
     if terrain_shape==2 {
      if event.type==.MOUSE_BUTTON_DOWN {
       points:=terrain_flood(d,tx,ty,mirror)
       message=paint_terrain_points(b,d,points[:],b.tiles[choice],owner,auto_edges,&stroke)
       dirty=dirty || len(stroke.cells)>0
      }
      continue
     }
     tile:=b.tiles[choice]
     if has_last_terrain && last_terrain.x==tx && last_terrain.y==ty {continue}
     points:=terrain_stroke(d,last_terrain if has_last_terrain else [2]int{tx,ty},{tx,ty},brush,mirror)
     message=paint_terrain_points(b,d,points[:],tile,owner,auto_edges,&stroke)
     if message=="" {last_terrain={tx,ty};has_last_terrain=true}
    } else if tool==1 && choice<len(b.kinds) && event.type==.MOUSE_BUTTON_DOWN {
     kind:=b.kinds[choice]
     if tx+kind.w>d.width || ty+kind.h>d.height {message="Object footprint extends beyond the map.";continue}
     if b.can_place!=nil {message=b.can_place(b.data,d,maps.Entity{tx,ty,kind.id,owner,0},-1);if message!="" {continue}}
     overlap:=false
     for e in d.units {for existing in b.kinds {if existing.id==e.kind && tx<e.x+existing.w && tx+kind.w>e.x && ty<e.y+existing.h && ty+kind.h>e.y {overlap=true;break}}}
     if overlap {message="Object footprints overlap. Erase the existing object first.";continue}
     if len(d.units)>=(200 if b.game_id=="warcraft1" else 10000) {message="Map object limit reached.";continue}
     value:=30000 if b.game_id=="warcraft1" && kind.id==50 else 0
     stroke.objects=true;stroke.before=copy_units(d.units[:]);append(&d.units,maps.Entity{tx,ty,kind.id,owner,value});stroke.after=copy_units(d.units[:]);dirty=true
    } else if tool==2 && event.type==.MOUSE_BUTTON_DOWN {
     for e,i in d.units {for kind in b.kinds {if kind.id==e.kind && tx>=e.x && tx<e.x+kind.w && ty>=e.y && ty<e.y+kind.h {
      stroke.objects=true;stroke.before=copy_units(d.units[:]);ordered_remove(&d.units,i);stroke.after=copy_units(d.units[:]);dirty=true;break
     }};if stroke.objects {break}}
     selected=-1;clear(&selection)
    } else if tool==3 {
     if event.type==.MOUSE_BUTTON_DOWN {
      hit:=object_at(b,d,tx,ty);shift:=sdl.GetModState() & {.LSHIFT,.RSHIFT}!={}
      if hit<0 {
       if !shift {clear(&selection)}
       box_selecting=true;box_start={tx,ty};box_end=box_start
      } else if shift {
       if selection_has(selection[:],hit) {for index,i in selection {if index==hit {ordered_remove(&selection,i);break}}} else {append(&selection,hit)}
       painting=false
      } else {
       if !selection_has(selection[:],hit) {clear(&selection);append(&selection,hit)}
       drag_x,drag_y=tx,ty;stroke.objects=true;stroke.before=copy_units(d.units[:]);stroke.after=copy_units(d.units[:])
      }
      selected=selection_first(selection[:])
     } else if box_selecting {box_end={tx,ty}
     } else if len(selection)>0 && stroke.objects && (tx!=drag_x || ty!=drag_y) {
      if selection_move(b,d,selection[:],tx-drag_x,ty-drag_y) {
       drag_x,drag_y=tx,ty;delete(stroke.after);stroke.after=copy_units(d.units[:]);dirty=true
      } else {message="The entire group must fit clear terrain without overlapping objects."}
     }
    } else if tool==6 && event.type==.MOUSE_BUTTON_DOWN {
     start:=len(d.units);before:=copy_units(d.units[:])
     message=selection_paste(b,d,clipboard[:],tx,ty)
     if message=="" {
      stroke.objects=true;stroke.before=before;stroke.after=copy_units(d.units[:]);dirty=true
      clear(&selection);for i in start..<len(d.units) {append(&selection,i)};selected=selection_first(selection[:])
      message=fmt.tprintf("Pasted %d objects. Click to paste again; Escape finishes.",len(clipboard))
     } else {delete(before)}
    } else if tool==7 {
     if event.type==.MOUSE_BUTTON_DOWN {area_start={tx,ty};area_end=area_start;area_selecting=true;area_ready=false}
     else if area_selecting {area_end={tx,ty}}
    } else if tool==8 && event.type==.MOUSE_BUTTON_DOWN {
     message=paste_region(b,d,&region_clipboard,tx,ty,&stroke)
     if message=="" {selected=-1;clear(&selection);message="Area pasted. Click to paste again; Escape finishes."}
    }
    erase_structure:=tool==2 && event.type==.MOUSE_BUTTON_DOWN && hit_before<0
    if b.structure!=nil && (tool==4 || tool==5 || erase_structure) {
     before:=make([dynamic]Cell_Change,0,9,context.temp_allocator)
     for yy in max(0,ty-1)..=min(d.height-1,ty+1) {for xx in max(0,tx-1)..=min(d.width-1,tx+1) {
      i:=yy*d.width+xx;append(&before,Cell_Change{index=i,before={d.tiles[i],d.flags[i]}})
     }}
     new_structure:=!stroke.structures
     before_roads,before_walls: [dynamic]maps.Line
     if new_structure {before_roads=copy_lines(d.roads[:]);before_walls=copy_lines(d.walls[:])}
     message=b.structure(b.data,d,tx,ty,0 if erase_structure else 1 if tool==4 else 2,owner)
     if message=="" {
      if new_structure {stroke.structures=true;stroke.before_roads=before_roads;stroke.before_walls=before_walls}
      for change in before {i:=change.index;if d.tiles[i]!=change.before.id || d.flags[i]!=change.before.flags {c:=change;c.after={d.tiles[i],d.flags[i]};append(&stroke.cells,c)}}
      delete(stroke.after_roads);delete(stroke.after_walls);stroke.after_roads=copy_lines(d.roads[:]);stroke.after_walls=copy_lines(d.walls[:]);dirty=true
     } else if new_structure {delete(before_roads);delete(before_walls)}
    }
   }
   dirty=cursor!=saved_cursor || len(stroke.cells)>0 || stroke.objects || stroke.structures
  }
  if palette_changed {
   clear(&visible_tiles);for _,i in b.tiles {append(&visible_tiles,i)}
   category=0;page=0;choice=0;palette_changed=false
  }
  cx=clamp(cx,0,max(0,f32(d.width)-viewport.w/zoom));cy=clamp(cy,0,max(0,f32(d.height)-viewport.h/zoom))
  if cursor!=minimap_cursor || len(stroke.cells)!=minimap_cells {minimap_dirty=true}
  if minimap!=nil && minimap_dirty && (minimap_time==0 || sdl.GetTicks()-minimap_time>=150) {
   if sdl.SetRenderTarget(r,minimap) {
    _=sdl.SetRenderLogicalPresentation(r,256,256,.DISABLED)
    _=sdl.SetRenderClipRect(r,nil);fill(r,{0,0,256,256},{0,0,0})
    for y in 0..<d.height {for x in 0..<d.width {
     b.draw_tile(b.data,r,d.tiles[y*d.width+x],{f32(x)*256/f32(d.width),f32(y)*256/f32(d.height),256/f32(d.width),256/f32(d.height)})
    }}
    _=sdl.SetRenderTarget(r,nil)
    minimap_dirty=false;minimap_time=sdl.GetTicks();minimap_cursor=cursor;minimap_cells=len(stroke.cells)
   }
  }
  fill(r,{0,0,1280,800},{12,19,29})
  labels:=[6]string{"New","Save (F5)","Play (F6)","Open","Save As","Back"}
  for value,i in labels {button(r,font,{12+f32(i)*126,12,118,36},value)}
  button(r,font,{775,12,105,36},"Undo");button(r,font,{890,12,105,36},"Redo")
  button(r,font,{1010,12,258,36},fmt.tprintf("%d x %d  %s",d.width,d.height,"+16 / Shift-click -16" if b.game_id=="warcraft2" else "+32 / Shift-click -32"))
  button(r,font,{12,58,276,32},fmt.tprintf("%s%s",d.name,"_" if name_edit else " *" if dirty else ""),name_edit)
  if b.load_tileset!=nil {button(r,font,{310,58,225,32},fmt.tprintf("%s (F10)",b.tilesets[d.era]))} else {text(r,font,310,66,fmt.tprintf("Tileset %d",d.era))}
  if b.property_change!=nil {button(r,font,{555,58,108,32},"Units (F8)")}
  if len(b.settings)>0 {button(r,font,{670,58,110,32},"Tech (F9)")}
  if owner<8 {
   resource:=d.resources[owner]
   button(r,font,{800,58,148,32},fmt.tprintf("Gold: %d",resource.gold))
   button(r,font,{956,58,148,32},fmt.tprintf("Wood: %d",resource.lumber))
   if b.game_id=="warcraft2" {button(r,font,{1112,58,148,32},fmt.tprintf("Oil: %d",resource.oil))}
  }
  sidebar_clip:=sdl.Rect{0,100,288,672};_=sdl.SetRenderClipRect(r,&sidebar_clip)
  button(r,font,{12,104,62,32},"Tiles",tool==0);button(r,font,{82,104,62,32},"Units",tool==1);button(r,font,{152,104,62,32},"Select",tool==3);button(r,font,{222,104,62,32},"Erase",tool==2)
  neutral:=owner==(4 if b.game_id=="warcraft1" else 15)
  button(r,font,{12,148,276,32},"Owner: Neutral (click to change)" if neutral else fmt.tprintf("Owner: Player %d (click to change)",owner+1))
  if tool==0 {
   categories:=TERRAIN_CATEGORIES
   button(r,font,{12,188,276,32},categories[category])
   if category==6 && b.game_id=="warcraft2" {
    button(r,font,{12,228,132,32},"Human Wall",choice<len(b.tiles) && b.tiles[choice].id>>4==11)
    button(r,font,{152,228,132,32},"Orc Wall",choice<len(b.tiles) && b.tiles[choice].id>>4==12)
   } else {text(r,font,12,234,fmt.tprintf("%d native tiles",len(visible_tiles)))}
  } else if owner<(4 if b.game_id=="warcraft1" else 8) {
   p:=d.players[owner]
   button(r,font,{12,188,132,32},"Human" if p.control==0 else "Computer" if p.control==1 else "Closed" if p.control==2 else "Neutral")
   button(r,font,{152,188,132,32},"Human race" if p.race==0 else "Orc race")
   button(r,font,{12,228,132,32},fmt.tprintf("Team %d",p.team+1))
   if b.game_id=="warcraft2" {button(r,font,{152,228,132,32},fmt.tprintf("AI %d",p.ai))}
  }
  count:=len(visible_tiles) if tool==0 else len(b.kinds)
  page=clamp(page,0,max(0,(count-1)/20))
  if tool<2 {for i in 0..<20 {
   item:=page*20+i;if item>=count {break}
   index:=visible_tiles[item] if tool==0 else item
   rect:=sdl.FRect{12+f32(i%4)*68,272+f32(i/4)*78,62,70}
   fill(r,rect,{73,64,43} if index==choice else {31,39,49})
   image:=sdl.FRect{rect.x+7,rect.y+3,48,48}
   if tool==0 {b.draw_tile(b.data,r,b.tiles[index].id,image)} else {b.draw_unit(b.data,r,maps.Entity{kind=b.kinds[index].id,owner=owner},image)}
   text(r,font,rect.x+6,rect.y+51,fmt.tprintf("%d",b.tiles[index].id if tool==0 else u16(b.kinds[index].id)))
  }}
  if tool==1 && choice<len(b.kinds) {text(r,font,12,740,b.kinds[choice].name)}
  if tool==3 {
   if selected>=0 && selected<len(d.units) {
    e:=d.units[selected];text(r,font,12,270,kind_for(b,e.kind).name if len(selection)==1 else fmt.tprintf("%d objects selected",len(selection)))
    button(r,font,{12,290,276,32},fmt.tprintf("Assign selection to Player %d",owner+1) if !neutral else "Assign selection to Neutral")
    button(r,font,{12,330,276,32},fmt.tprintf("Value: %d (+ / Shift -)",e.value&255) if b.game_id=="warcraft2" else fmt.tprintf("Value: %d (+ / Shift -)",e.value))
   } else {text(r,font,12,280,"Drag empty ground to select a box");text(r,font,12,310,"Shift-click adds or removes objects");text(r,font,12,340,"Ctrl+A selects all objects")}
   button(r,font,{12,370,84,32},"Copy");button(r,font,{104,370,84,32},"Cut");button(r,font,{196,370,84,32},"Paste")
   text(r,font,12,410,"Drag selection / Delete removes")
  }
  if tool==6 {
   text(r,font,12,278,fmt.tprintf("Paste %d copied objects",len(clipboard)))
   text(r,font,12,308,"Click to place; Escape cancels")
   button(r,font,{12,330,276,32},"Finish pasting")
  }
  if tool==7 || tool==8 {
   text(r,font,12,280,"Terrain and object area tool")
   text(r,font,12,312,"H selects an area / Ctrl+C copies")
   text(r,font,12,344,"Ctrl+X cuts / Ctrl+V pastes")
   text(r,font,12,376,"Include complete object footprints")
  }
  if tool>=2 && minimap!=nil {
   dst:=minimap_bounds;_=sdl.RenderTexture(r,minimap,nil,&dst)
   colors:=[8][3]u8{{164,0,0},{12,72,204},{44,180,148},{152,72,176},{248,140,20},{128,128,144},{224,224,224},{252,252,72}}
   for e in d.units {
    k:=kind_for(b,e.kind);color:=[3]u8{180,180,160};if e.owner<8 {color=colors[e.owner]}
    fill(r,{dst.x+f32(e.x)*dst.w/f32(d.width),dst.y+f32(e.y)*dst.h/f32(d.height),max(2,f32(k.w)*dst.w/f32(d.width)),max(2,f32(k.h)*dst.h/f32(d.height))},color)
   }
   view:=sdl.FRect{dst.x+cx*dst.w/f32(d.width),dst.y+cy*dst.h/f32(d.height),min(dst.w,viewport.w/zoom*dst.w/f32(d.width)),min(dst.h,viewport.h/zoom*dst.h/f32(d.height))}
   _=sdl.SetRenderDrawColor(r,255,255,255,255);_=sdl.RenderRect(r,&view)
  }
  if tool==0 {
   if b.paint_terrain!=nil {
    label:="Forest clearing: Native (A)" if b.game_id=="warcraft1" && auto_edges else "Forest clearing: Raw (A)" if b.game_id=="warcraft1" else "Edges: Automatic (A)" if auto_edges else "Edges: Raw tiles (A)"
    button(r,font,{12,656,276,24},label,auto_edges)
   }
   button(r,font,{12,728,132,32},fmt.tprintf("Brush: %d",brush))
   button(r,font,{152,728,132,32},"Mirror: On" if mirror else "Mirror: Off")
  } else if b.structure!=nil {
   button(r,font,{12,728,132,32},"Road (R)",tool==4)
   button(r,font,{152,728,132,32},"Wall (W)",tool==5)
  }
  button(r,font,{12,684,124,32},"Previous");button(r,font,{148,684,124,32},"Next")
  clip:=sdl.Rect{300,100,968,632};_=sdl.SetRenderClipRect(r,&clip)
  for y in int(cy)..<min(d.height,int(cy+viewport.h/zoom)+1) {for x in int(cx)..<min(d.width,int(cx+viewport.w/zoom)+1) {
   b.draw_tile(b.data,r,d.tiles[y*d.width+x],{viewport.x+(f32(x)-cx)*zoom,viewport.y+(f32(y)-cy)*zoom,zoom,zoom})
  }}
  if grid && zoom>=12 {
   _=sdl.SetRenderDrawColor(r,60,65,70,255)
   for x in int(cx)..=min(d.width,int(cx+viewport.w/zoom)+1) {px:=viewport.x+(f32(x)-cx)*zoom;_=sdl.RenderLine(r,px,viewport.y,px,viewport.y+viewport.h)}
   for y in int(cy)..=min(d.height,int(cy+viewport.h/zoom)+1) {py:=viewport.y+(f32(y)-cy)*zoom;_=sdl.RenderLine(r,viewport.x,py,viewport.x+viewport.w,py)}
  }
  for e,i in d.units {for k in b.kinds {if k.id==e.kind {
   dst:=sdl.FRect{viewport.x+(f32(e.x)-cx)*zoom,viewport.y+(f32(e.y)-cy)*zoom,f32(k.w)*zoom,f32(k.h)*zoom}
   b.draw_unit(b.data,r,e,dst)
   highlighted:=selection_has(selection[:],i)
   _=sdl.SetRenderDrawColor(r,80 if highlighted else 210,255 if highlighted else 181,140 if highlighted else 100,255);_=sdl.RenderRect(r,&dst)
   if highlighted {inner:=sdl.FRect{dst.x+1,dst.y+1,max(1,dst.w-2),max(1,dst.h-2)};_=sdl.RenderRect(r,&inner)}
   break
  }}}
  if box_selecting {
   box:=sdl.FRect{viewport.x+(f32(min(box_start.x,box_end.x))-cx)*zoom,viewport.y+(f32(min(box_start.y,box_end.y))-cy)*zoom,f32(abs(box_end.x-box_start.x)+1)*zoom,f32(abs(box_end.y-box_start.y)+1)*zoom}
   _=sdl.SetRenderDrawColor(r,100,255,160,255);_=sdl.RenderRect(r,&box)
  }
  if terrain_selecting {
   box:=sdl.FRect{viewport.x+(f32(min(terrain_start.x,terrain_end.x))-cx)*zoom,viewport.y+(f32(min(terrain_start.y,terrain_end.y))-cy)*zoom,f32(abs(terrain_end.x-terrain_start.x)+1)*zoom,f32(abs(terrain_end.y-terrain_start.y)+1)*zoom}
   _=sdl.SetRenderDrawColor(r,255,230,130,255);_=sdl.RenderRect(r,&box)
  }
  if tool==7 && (area_ready || area_selecting) {
   box:=sdl.FRect{viewport.x+(f32(min(area_start.x,area_end.x))-cx)*zoom,viewport.y+(f32(min(area_start.y,area_end.y))-cy)*zoom,f32(abs(area_end.x-area_start.x)+1)*zoom,f32(abs(area_end.y-area_start.y)+1)*zoom}
   _=sdl.SetRenderDrawColor(r,100,220,255,255);_=sdl.RenderRect(r,&box)
  }
  mx,my: f32;_=sdl.GetMouseState(&mx,&my);_=sdl.RenderCoordinatesFromWindow(r,mx,my,&mx,&my)
  if inside(viewport,mx,my) && !dialog_open {
   tx,ty:=int((mx-viewport.x)/zoom+cx),int((my-viewport.y)/zoom+cy)
   if tx>=0 && ty>=0 && tx<d.width && ty<d.height {
    if tool==0 && !terrain_selecting {
     for side in 0..<(2 if mirror else 1) {
      px:=d.width-1-tx if side==1 else tx
      size:=1 if sampling || terrain_shape!=0 else brush
      outline:=sdl.FRect{viewport.x+(f32(px-size/2)-cx)*zoom,viewport.y+(f32(ty-size/2)-cy)*zoom,f32(size)*zoom,f32(size)*zoom}
      _=sdl.SetRenderDrawColor(r,255,230,130,255);_=sdl.RenderRect(r,&outline)
     }
    } else if tool==8 {
     c:=&region_clipboard
     for yy in max(0,int(cy)-ty)..<min(c.height,int(cy+viewport.h/zoom)+1-ty) {for xx in max(0,int(cx)-tx)..<min(c.width,int(cx+viewport.w/zoom)+1-tx) {
      b.draw_tile(b.data,r,c.tiles[yy*c.width+xx],{viewport.x+(f32(tx+xx)-cx)*zoom,viewport.y+(f32(ty+yy)-cy)*zoom,zoom,zoom})
     }}
     for object in c.units {e:=object;e.x+=tx;e.y+=ty;k:=kind_for(b,e.kind);b.draw_unit(b.data,r,e,{viewport.x+(f32(e.x)-cx)*zoom,viewport.y+(f32(e.y)-cy)*zoom,f32(k.w)*zoom,f32(k.h)*zoom})}
     outline:=sdl.FRect{viewport.x+(f32(tx)-cx)*zoom,viewport.y+(f32(ty)-cy)*zoom,f32(c.width)*zoom,f32(c.height)*zoom}
     _=sdl.SetRenderDrawColor(r,100,220,255,255);_=sdl.RenderRect(r,&outline)
    } else if tool==1 && choice<len(b.kinds) || tool==6 {
     preview:=clipboard[:] if tool==6 else []maps.Entity{{kind=b.kinds[choice].id,owner=owner}}
     for object in preview {
      e:=object;e.x+=tx;e.y+=ty;k:=kind_for(b,e.kind)
      outline:=sdl.FRect{viewport.x+(f32(e.x)-cx)*zoom,viewport.y+(f32(e.y)-cy)*zoom,f32(k.w)*zoom,f32(k.h)*zoom}
      b.draw_unit(b.data,r,e,outline)
      _=sdl.SetRenderDrawColor(r,100,220,255,255);_=sdl.RenderRect(r,&outline)
     }
    }
   }
  }
  _=sdl.SetRenderClipRect(r,nil)
  if tool==0 {
   shapes:=[3]string{"Paint (B)","Rectangle (B)","Flood fill (B)"}
   button(r,font,{310,740,180,32},shapes[terrain_shape])
   button(r,font,{502,740,160,32},"Pick terrain (I)",sampling)
   text(r,font,678,747,"Arrows pan / Wheel zoom")
  } else {button(r,font,{310,740,180,32},"Area copy (H)",tool==7 || tool==8);text(r,font,502,747,"Ctrl+C/X/V / G grid")}
  button(r,font,{938,740,140,32},"Grid: On (G)" if grid else "Grid: Off (G)",grid)
  if b.export_native!=nil {button(r,font,{1090,740,178,32},"Export PUD (F7)")}
  text(r,font,12,776,message)
  // Status messages often come from the frame's temporary allocator. Retain
  // their bytes before resetting it so the next frame never reads freed text.
  next_status: [512]u8;copy(next_status[:len(next_status)-1],message);status_text=next_status;message=buffer(status_text[:])
  _=sdl.RenderPresent(r);sdl.Delay(16);free_all(context.temp_allocator)
 }
}
