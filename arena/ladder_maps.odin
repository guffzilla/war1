package main
import "core:fmt"
import "core:strings"
import maps "../shared/maps"
import sdl "vendor:sdl3"

LADDER_PLAYER_COUNTS := [5]int{2,4,6,8,8}
Ladder_Map :: struct {id,name: string,max_players: int,preview: maps.Strategic_Preview}
ladder_maps: [dynamic]Ladder_Map
ladder_map_selected: int = -1
ladder_gold,ladder_oil,ladder_starts: bool = true,true,true
ladder_map_id :: proc() -> string {if ladder_map_selected>=0 && ladder_map_selected<len(ladder_maps) {return ladder_maps[ladder_map_selected].id};return ""}
ladder_clear_maps :: proc() {
 for &m in ladder_maps {delete(m.id);delete(m.name);maps.Destroy_Preview(&m.preview)}
 clear(&ladder_maps);ladder_map_selected=-1
}
ladder_accept_maps :: proc(reply: Account_Reply) {
 wanted:=strings.clone(reply.ladder.map_id);defer delete(wanted)
 ladder_clear_maps()
 for item in reply.ladder.maps {
  if item.max_players<LADDER_PLAYER_COUNTS[ladder_mode] {continue}
  if item.preview.width<=0 || item.preview.height<=0 || len(item.preview.terrain)!=4096 {continue}
  m:=Ladder_Map{id=strings.clone(item.id),name=strings.clone(item.name),max_players=item.max_players}
  m.preview.width=item.preview.width;m.preview.height=item.preview.height;m.preview.era=item.preview.era;m.preview.terrain=strings.clone(item.preview.terrain)
  for point in item.preview.markers {marker:=point;marker.kind="gold" if point.kind=="gold" else "oil" if point.kind=="oil" else "start";append(&m.preview.markers,marker)}
  append(&ladder_maps,m);if m.id==wanted {ladder_map_selected=len(ladder_maps)-1}
 }
}
ladder_map_click :: proc(x,y:f32,window:^sdl.Window) -> bool {
 if !account_busy && contains({145,280,550,40},x,y) {ladder_map_picker=true;ladder_map_search={};ladder_map_search_len=0;ladder_map_page=0;_=sdl.StartTextInput(window);return true}
 if account_busy {return false}
 if contains({65,280,75,40},x,y) || contains({700,280,75,40},x,y) {
  if len(ladder_maps)==0 {account_request("ladder_info");return true}
  delta:=1 if x>=700 else -1
  ladder_map_selected=((ladder_map_selected+1+delta+len(ladder_maps)+1)%(len(ladder_maps)+1))-1
  ladder_count=0;ladder_rating_available=false;account_request("ladder_info");return true
 }
 for i in 0..<3 {if contains({800+f32(i)*135,280,125,40},x,y) {if i==0 {ladder_gold=!ladder_gold};if i==1 {ladder_oil=!ladder_oil};if i==2 {ladder_starts=!ladder_starts};return true}}
 return false
}
ladder_draw_maps :: proc() {
 box({65,280,710,40},{20,29,39});border({65,280,710,40},gold)
 label("< Map",102,290,0,ivory,true);label("Map >",737,290,0,ivory,true)
 title:="All maps - overall ladder"
 if ladder_map_selected>=0 && ladder_map_selected<len(ladder_maps) {title=ladder_maps[ladder_map_selected].name}
 clip:=sdl.Rect{148,281,542,38};_=sdl.SetRenderClipRect(renderer,&clip);label(title,420,290,0,ivory,true);_=sdl.SetRenderClipRect(renderer,nil)
 labels:=[3]string{"Gold Mines","Oil","Starts"};enabled:=[3]bool{ladder_gold,ladder_oil,ladder_starts}
 for text,i in labels {rect:=sdl.FRect{800+f32(i)*135,280,125,40};box(rect,{67,58,40} if enabled[i] else {25,32,40});border(rect,{83,88,92});label(text,rect.x+62,rect.y+10,0,ivory,true)}
 bounds:=sdl.FRect{854,344,288,288};box({800,337,395,305},{14,22,31})
 if len(ladder_maps)==0 {label("Waiting for ranked map catalog",997,460,0,muted,true);return}
 index:=max(0,ladder_map_selected);m:=&ladder_maps[index];p:=&m.preview
 palette:=[8]Color{{30,36,40},{69,104,54},{24,64,34},{114,112,106},{27,65,114},{181,153,91},{124,113,92},{96,91,73}}
 if ladder_game==0 {
  if p.era==1 {palette[1]={78,89,42};palette[2]={34,58,24};palette[4]={30,65,69}}
  if p.era==2 {palette[1]={95,88,80};palette[2]={59,57,55};palette[3]={59,57,55}}
 } else {
  if p.era==1 {palette[1]={169,183,178};palette[2]={47,83,71}} else if p.era==2 {palette[1]={112,83,61};palette[2]={72,65,43}} else if p.era==3 {palette[1]={71,93,63};palette[4]={36,69,69}}
 }
 for y in 0..<64 {for x in 0..<64 {
  kind:=int(p.terrain[y*64+x]-'0');color:=palette[clamp(kind,0,7)]
  left,top:=int(f32(x)*bounds.w/64),int(f32(y)*bounds.h/64)
  right,bottom:=int(f32(x+1)*bounds.w/64),int(f32(y+1)*bounds.h/64)
  box({bounds.x+f32(left),bounds.y+f32(top),f32(right-left),f32(bottom-top)},color)
 }}
 colors:=[8]Color{{220,50,50},{60,125,240},{45,200,170},{166,93,210},{244,150,45},{145,145,158},{235,235,235},{245,231,65}}
 mines,oil,starts:=0,0,0
 mx,my:f32;_=sdl.GetMouseState(&mx,&my);_=sdl.RenderCoordinatesFromWindow(renderer,mx,my,&mx,&my)
 hovered:=-1
 for marker,i in p.markers {
  if marker.kind=="gold" {mines+=1;if !ladder_gold {continue}} else if marker.kind=="oil" {oil+=1;if !ladder_oil {continue}} else {starts+=1;if !ladder_starts {continue}}
  center:=f32(1.5) if marker.kind!="start" else 0.5
  x:=bounds.x+(f32(marker.x)+center)/f32(p.width)*bounds.w;y:=bounds.y+(f32(marker.y)+center)/f32(p.height)*bounds.h
  color:=Color{246,199,64} if marker.kind=="gold" else Color{70,210,235} if marker.kind=="oil" else colors[clamp(marker.owner,0,7)]
  if marker.kind=="start" {box({x-10,y-10,20,20},{8,12,16});box({x-8,y-8,16,16},color);label(fmt.tprintf("%d",marker.owner+1),x,y-10,0,Color{10,14,18} if int(color[0])+int(color[1])+int(color[2])>450 else ivory,true)
  } else {box({x-5,y-5,10,10},{8,12,16});box({x-3,y-3,6,6},color)}
  if contains({x-7,y-7,14,14},mx,my) {hovered=i}
 }
 border(bounds,{175,156,106})
 name_clip:=sdl.Rect{800,322,395,21};_=sdl.SetRenderClipRect(renderer,&name_clip);label(fmt.tprintf("Preview: %s",m.name),997,324,0,muted,true);_=sdl.SetRenderClipRect(renderer,nil)
 label(fmt.tprintf("%dx%d | Gold %d | Oil %d | Starts %d",p.width,p.height,mines,oil,starts),997,644,0,muted,true)
 if hovered>=0 {
  point:=p.markers[hovered]
  info:=fmt.tprintf("Player %d start (%d, %d)",point.owner+1,point.x,point.y)
  if point.kind!="start" {info=fmt.tprintf("%s: %d (%d, %d)","Gold" if point.kind=="gold" else "Oil",point.amount,point.x,point.y)}
  box({810,592,375,35},{8,14,22});border({810,592,375,35},gold);label(info,997,600,0,ivory,true)
 }
}

ladder_map_picker: bool
ladder_map_search: [96]u8
ladder_map_search_len,ladder_map_page: int
ladder_map_choices :: proc() -> [dynamic]int {
 choices:=make([dynamic]int,0,0,context.temp_allocator)
 query:=strings.to_lower(string(ladder_map_search[:ladder_map_search_len]),context.temp_allocator)
 if query=="" {append(&choices,-1)}
 for m,i in ladder_maps {if query=="" || strings.contains(strings.to_lower(m.name,context.temp_allocator),query) {append(&choices,i)}}
 return choices
}
ladder_picker_select :: proc(index:int,window:^sdl.Window) {
 ladder_map_selected=index;ladder_map_picker=false;_=sdl.StopTextInput(window)
 ladder_count=0;ladder_rating_available=false;account_request("ladder_info")
}
ladder_picker_click :: proc(x,y:f32,window:^sdl.Window) {
 if contains({1010,150,95,32},x,y) || !contains({170,135,940,520},x,y) {ladder_map_picker=false;_=sdl.StopTextInput(window);return}
 choices:=ladder_map_choices();ladder_map_page=clamp(ladder_map_page,0,max(0,(len(choices)-1)/9))
 if contains({195,608,110,32},x,y) {ladder_map_page=max(0,ladder_map_page-1);return}
 if contains({975,608,110,32},x,y) {ladder_map_page=min(max(0,(len(choices)-1)/9),ladder_map_page+1);return}
 for row in 0..<min(9,max(0,len(choices)-ladder_map_page*9)) {if contains({195,245+f32(row)*38,890,35},x,y) {ladder_picker_select(choices[ladder_map_page*9+row],window);return}}
}
ladder_picker_text :: proc(text:string) {
 for c in transmute([]u8)text {if c>=32 && ladder_map_search_len<len(ladder_map_search)-1 {ladder_map_search[ladder_map_search_len]=c;ladder_map_search_len+=1}}
 ladder_map_page=0
}
ladder_picker_key :: proc(key:sdl.Scancode,window:^sdl.Window) {
 if key==.ESCAPE {ladder_map_picker=false;_=sdl.StopTextInput(window)}
 if key==.BACKSPACE && ladder_map_search_len>0 {ladder_map_search_len-=1;for ladder_map_search_len>0 && ladder_map_search[ladder_map_search_len]&0xc0==0x80 {ladder_map_search_len-=1};ladder_map_page=0}
 if key==.RETURN {choices:=ladder_map_choices();if len(choices)>0 {ladder_picker_select(choices[0],window)}}
}
ladder_draw_picker :: proc() {
 box({170,135,940,520},{12,20,29});border({170,135,940,520},gold)
 label("CHOOSE A MAP",195,151,1,ivory);box({1010,150,95,32},{32,40,49});label("Close",1057,157,0,ivory,true)
 box({195,195,890,36},{6,12,19});border({195,195,890,36},{83,88,92});label(fmt.tprintf("Search maps: %s_",string(ladder_map_search[:ladder_map_search_len])),207,203,0,ivory)
 choices:=ladder_map_choices();ladder_map_page=clamp(ladder_map_page,0,max(0,(len(choices)-1)/9))
 for row in 0..<min(9,max(0,len(choices)-ladder_map_page*9)) {
  index:=choices[ladder_map_page*9+row];y:=245+f32(row)*38
  box({195,y,890,35},{67,58,40} if index==ladder_map_selected else {23,33,44})
  name:="All maps - overall ladder";details:=""
  if index>=0 {m:=&ladder_maps[index];name=m.name;details=fmt.tprintf("%dx%d | Up to %d players",m.preview.width,m.preview.height,m.max_players)}
  clip:=sdl.Rect{200,i32(y),630,35};_=sdl.SetRenderClipRect(renderer,&clip);label(name,207,y+8,0,ivory);_=sdl.SetRenderClipRect(renderer,nil);label(details,845,y+8,0,muted)
 }
 if len(choices)==0 {label("No maps match your search.",640,340,0,muted,true)}
 box({195,608,110,32},{32,40,49});label("Previous",250,615,0,ivory,true);box({975,608,110,32},{32,40,49});label("Next",1030,615,0,ivory,true)
 label(fmt.tprintf("Page %d / %d | %d choices",ladder_map_page+1,max(1,(len(choices)+8)/9),len(choices)),640,615,0,muted,true)
}
