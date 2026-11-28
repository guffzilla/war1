package warcraft1
import "core:fmt"
import "core:os"
import "core:strings"
import maps "../../shared/maps"

server_map_catalog :: proc() -> [dynamic]Server_Map {
 old_lobby,old_w,old_h:=net_lobby,MAP_W,MAP_H
 defer {net_lobby=old_lobby;MAP_W,MAP_H=old_w,old_h}
 backing:=context.allocator;context.allocator=context.temp_allocator;defer {context.allocator=backing}
 out:=make([dynamic]Server_Map,0,21,context.temp_allocator)
 net_lobby.seed=1
 for &p,i in net_lobby.players {p.occupied=true;p.race=u8(i%2);p.team=u8(i)}
 for index in 5..<26 {
  path:=custom_map_path_for_index(index)
  s: Scenario;error: string
  for capacity:=8;capacity>=2;capacity-=1 {
   for &p,slot in net_lobby.players {p.occupied=slot<capacity}
   s,error=make_lobby_scenario(path,index+1)
   if error=="" {break}
  }
  if error!="" {continue}
  tiles,terr:=os.read_entire_file(fmt.tprintf("%sart/bgs/%s.vmp",DATA_DIR,s.layout),context.temp_allocator)
  flags,ferr:=os.read_entire_file(fmt.tprintf("%sart/bgs/%s.vcm",DATA_DIR,s.layout),context.temp_allocator)
  source,serr:=os.read_entire_file(path,context.temp_allocator)
  if terr!=nil || ferr!=nil || serr!=nil || len(tiles)!=8192 || len(flags)!=8192 {release_scenario(&s);continue}
  identity:=make([dynamic]u8,0,0,context.temp_allocator);append(&identity,..source);append(&identity,..tiles);append(&identity,..flags)
  m:=Server_Map{id=maps.Content_ID(identity[:]),name=strings.clone(custom_map_label(index)),index=index}
  categories:=make([]u8,4096,context.temp_allocator)
  for &kind,i in categories {f:=read_u16_le(flags,i*2);kind=3 if s.era=="dung" && f&0xc0!=0 else 2 if f&0x80!=0 else 4 if f&0x40!=0 && s.era!="dung" else 6 if f&12!=0 else 1}
  entities:=make([]maps.Entity,len(s.entities),context.temp_allocator)
  for e,i in s.entities {entities[i]={int(e.x),int(e.y),e.kind,int(e.owner),e.gold};if e.owner<8 && e.kind!=50 {m.slots[e.owner]=true;m.start_slots[e.owner]=true;m.races[e.owner]=u8(e.kind&1)}}
  era:=1 if s.era=="swamp" else 2 if s.era=="dung" else 0
  m.preview=maps.Build_Preview("warcraft1",64,64,era,categories,entities)
  append(&out,m);release_scenario(&s)
 }
 extra:=server_custom_map_catalog();append(&out,..extra[:]);return out
}

server_collect_custom_maps :: proc(directory: string,paths: ^[dynamic]string) {
 entries,error:=os.read_all_directory_by_path(directory,context.temp_allocator);if error!=nil {return}
 defer os.file_info_slice_delete(entries,context.temp_allocator)
 for entry in entries {if entry.type==.Directory && entry.name!=".incoming" {server_collect_custom_maps(entry.fullpath,paths)} else if entry.type==.Regular && strings.equal_fold(os.ext(entry.name),".wcamap") {append(paths,strings.clone(entry.fullpath))}}
}
server_custom_map_info :: proc(path: string,index: int) -> (Server_Map,string) {
 d,error:=maps.Load(path,"warcraft1");if error!="" {return {},error};defer maps.Destroy(&d)
 bytes,read_error:=os.read_entire_file(path,context.temp_allocator);if read_error!=nil {return {},"Could not identify authored map."}
 m:=Server_Map{id=maps.Content_ID(bytes),name=strings.clone(d.name),path=strings.clone(path),format=".wcamap",index=index}
 if m.name=="" {m.name=strings.clone(os.base(path))}
 categories:=make([]u8,len(d.flags),context.temp_allocator)
 for f,i in d.flags {categories[i]=3 if d.era==2 && f&0xc0!=0 else 2 if f&0x80!=0 else 4 if f&0x40!=0 && d.era!=2 else 6 if f&12!=0 else 1}
 for e in d.units {if e.owner<4 && e.kind!=50 && (!d.players_configured || d.players[e.owner].control<2) {m.slots[e.owner]=true;m.start_slots[e.owner]=true;m.races[e.owner]=u8(d.players[e.owner].race) if d.players_configured else u8(e.kind&1)}}
 entities:=make([dynamic]maps.Entity,0,len(d.units),context.temp_allocator)
 for e in d.units {if e.owner<4 && d.players_configured && d.players[e.owner].control>=2 {continue};item:=e;if item.owner==4 {item.owner=8};append(&entities,item)}
 m.preview=maps.Build_Preview("warcraft1",d.width,d.height,d.era,categories,entities[:]);return m,""
}
server_custom_map_catalog :: proc() -> [dynamic]Server_Map {
 root:=maps.Custom_Directory("warcraft1");defer delete(root)
 paths:=make([dynamic]string);defer {for path in paths {delete(path)};delete(paths)}
 server_collect_custom_maps(root,&paths)
 for i in 1..<len(paths) {j:=i;for j>0 && strings.compare(paths[j],paths[j-1])<0 {paths[j],paths[j-1]=paths[j-1],paths[j];j-=1}}
 out:=make([dynamic]Server_Map,0,0,context.temp_allocator)
 for path in paths {if len(out)>=4070 {break};m,error:=server_custom_map_info(path,26+len(out));if error=="" {append(&out,m)}}
 return out
}
