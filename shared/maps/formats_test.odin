package maps

import "core:os"
import "core:strings"
import "core:testing"

test_map_path :: proc(t: ^testing.T) -> string {
 file,error:=os.create_temp_file("","arena-map-check-*")
 if error!=nil {testing.fail_now(t,"Could not allocate a temporary map file")}
 path:=strings.clone(os.name(file));_=os.close(file)
 return path
}

test_chunk :: proc(d: ^Document,tag: string,bytes: []u8) {
 data:=make([]u8,len(bytes));copy(data,bytes)
 append(&d.native_chunks,Native_Chunk{strings.clone(tag),data})
}

@(test)
pud_arena_pud_preserves_native_data :: proc(t: ^testing.T) {
 d:=Document{version=1,game_id=strings.clone("warcraft2"),name=strings.clone("Round trip map"),era=3,width=16,height=16,tiles=make([]u16,256),flags=make([]u16,256),wall_owners=make([]u8,256),players_configured=true}
 defer Destroy(&d)
 for &tile,i in d.tiles {tile=u16(i);d.flags[i]=0x40}
 d.wall_owners[17]=3
 for &p,i in d.players {p={control=i%4,race=i%2,team=i,ai=42+i};d.resources[i]={65535-i,1200+i,700+i}}
 append(&d.units,Entity{2,4,0,0,77},Entity{10,10,94,1,0})
 masks: [384]u8;for &v,i in masks {v=u8(i&255)}
 test_chunk(&d,"ALOW",masks[:]);test_chunk(&d,"UDTA",[]u8{1,0});test_chunk(&d,"UGRD",[]u8{1,0})
 test_chunk(&d,"TEST",[]u8{5,17,33,255})
 path:=test_map_path(t);defer {_=os.remove(path);delete(path)}
 save_error:=Save(&d,path);if !testing.expect(t,save_error=="",save_error) {return}
 arena,error:=Load(path,"warcraft2");if !testing.expect(t,error=="",error) {return};defer Destroy(&arena)
 testing.expect(t,arena.wall_owners[17]==3 && arena.players==d.players && arena.resources==d.resources,"Arena format must retain teams, wall owners and resources")
 wrong_game,wrong_game_error:=Load(path,"warcraft1");defer Destroy(&wrong_game)
 testing.expect(t,wrong_game_error!="","Warcraft I must reject Warcraft II files")
 regions:=make([]u16,256);defer delete(regions)
 if !testing.expect(t,PUD_Export(&arena,path,regions)=="") {return}
 pud,pud_error:=Read_PUD(path);if !testing.expect(t,pud_error=="",pud_error) {return};defer Destroy(&pud)
 testing.expect(t,pud.era==3 && pud.name==d.name && pud.resources==d.resources)
 for tag in ([]string{"ALOW","UDTA","UGRD","TEST"}) {testing.expect(t,string(Native_Section(&pud,tag))==string(Native_Section(&d,tag)),"Native custom settings and unknown sections must survive the round trip")}
 for e,i in d.units {testing.expect(t,pud.units[i]==e)}
 for p,i in d.players {testing.expect(t,pud.players[i].control==p.control && pud.players[i].race==p.race && pud.players[i].ai==p.ai,"PUD player settings must retain their native meaning")}
}

@(test)
pud_resize_keeps_oil_at_original_coordinates :: proc(t: ^testing.T) {
 d:=Document{version=1,game_id=strings.clone("warcraft2"),name=strings.clone("Resize"),width=32,height=32,tiles=make([]u16,1024),flags=make([]u16,1024),players_configured=true}
 defer Destroy(&d)
 test_chunk(&d,"DIM ",[]u8{16,0,16,0})
 oil: [256]u8;oil[5*16+3]=0x71;oil[15*16+15]=0xa9
 test_chunk(&d,"OILM",oil[:])
 path:=test_map_path(t);defer {_=os.remove(path);delete(path)}
 regions:=make([]u16,1024);defer delete(regions)
 if !testing.expect(t,PUD_Export(&d,path,regions)=="") {return}
 read,error:=Read_PUD(path);if !testing.expect(t,error=="",error) {return};defer Destroy(&read)
 out:=Native_Section(&read,"OILM")
 testing.expect(t,out[5*32+3]==0x71 && out[15*32+15]==0xa9 && out[5*16+3]==0 && out[20*32+20]==0,"Oil metadata must keep its coordinates, with cleared new terrain")
}

@(test)
warcraft1_arena_map_keeps_its_own_settings :: proc(t: ^testing.T) {
 d:=Document{version=1,game_id=strings.clone("warcraft1"),name=strings.clone("Warcraft I map"),width=64,height=64,tiles=make([]u16,4096),flags=make([]u16,4096),warcraft1={present=true,allowed=0x123456}}
 defer Destroy(&d)
 d.warcraft1.upgrades[2][1]=2;append(&d.warcraft1.routes,0x1234,0x5678)
 append(&d.roads,Line{2,3,5,3,0});append(&d.walls,Line{8,9,8,12,1});append(&d.units,Entity{4,4,0,0,0})
 path:=test_map_path(t);defer {_=os.remove(path);delete(path)}
 save_error:=Save(&d,path);if !testing.expect(t,save_error=="",save_error) {return}
 read,error:=Load(path,"warcraft1");if !testing.expect(t,error=="",error) {return};defer Destroy(&read)
 testing.expect(t,read.warcraft1.allowed==d.warcraft1.allowed && read.warcraft1.upgrades[2][1]==2 && read.warcraft1.routes[1]==0x5678 && read.roads[0]==d.roads[0] && read.walls[0]==d.walls[0])
 wrong,error2:=Load(path,"warcraft2");defer Destroy(&wrong)
 testing.expect(t,error2!="","Warcraft II must reject Warcraft I's tile and object IDs")
 regions:=make([]u16,4096);defer delete(regions)
 testing.expect(t,PUD_Export(&d,path,regions)!="","PUD export must reject Warcraft I maps")
}

@(test)
malformed_native_rule_sections_are_rejected :: proc(t: ^testing.T) {
 d:=Document{version=1,game_id=strings.clone("warcraft2"),name=strings.clone("Invalid rules"),width=16,height=16,tiles=make([]u16,256),flags=make([]u16,256)}
 defer Destroy(&d)
 Set_Native_Section(&d,"UGRD",[]u8{0,0})
 testing.expect(t,Validate(&d,"warcraft2")!="","A custom research table must have its complete native payload")
 Set_Native_Section(&d,"UGRD",nil);Set_Native_Section(&d,"ALOW",[]u8{1,2,3})
 testing.expect(t,Validate(&d,"warcraft2")!="","Truncated player permissions must be rejected")
 Set_Native_Section(&d,"ALOW",nil);Set_Native_Section(&d,"UDTA",[]u8{1,0})
 testing.expect(t,Validate(&d,"warcraft2")=="","Native default-rule markers must remain supported")
}
