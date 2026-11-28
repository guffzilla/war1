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
}
