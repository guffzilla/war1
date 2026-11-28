package maps
import "core:crypto/sha2"

Strategic_Marker :: struct {kind: string,x,y,owner,amount: int}
Strategic_Preview :: struct {width,height,era: int,terrain: string,markers: [dynamic]Strategic_Marker}
Content_ID :: proc(bytes: []u8) -> string {
 hash: sha2.Context_256;sha2.init_256(&hash);sha2.update(&hash,bytes)
 digest: [32]u8;sha2.final(&hash,digest[:]);hex:=make([]u8,64);alphabet:="0123456789abcdef"
 for value,i in digest {hex[i*2]=alphabet[value>>4];hex[i*2+1]=alphabet[value&15]};return string(hex)
}
// Compact strategic terrain, sampled from installed native movement/terrain
// data. No proprietary artwork is copied into ladder service storage.
Build_Preview :: proc(game: string,width,height,era: int,categories: []u8,entities: []Entity) -> Strategic_Preview {
 p:=Strategic_Preview{width=width,height=height,era=era}
 grid:=make([]u8,64*64)
 for y in 0..<64 {for x in 0..<64 {cell:=min(height-1,y*height/64)*width+min(width-1,x*width/64);grid[y*64+x]='0'+clamp(categories[cell],u8(1),u8(7))}}
 p.terrain=string(grid)
 starts: [8]Entity;priorities: [8]int
 for e in entities {
  if e.x<0 || e.y<0 || e.x>=width || e.y>=height {continue}
  if game=="warcraft1" && e.kind==50 || game=="warcraft2" && e.kind==92 {append(&p.markers,Strategic_Marker{"gold",e.x,e.y,e.owner,e.value});continue}
  if game=="warcraft2" && (e.kind==93 || e.kind==86 || e.kind==87) {append(&p.markers,Strategic_Marker{"oil",e.x,e.y,e.owner,e.value});continue}
  if e.owner>=8 {continue}
  priority:=1
  if game=="warcraft2" && (e.kind==94 || e.kind==95) {priority=4}
  if game=="warcraft1" && (e.kind==40 || e.kind==41) || game=="warcraft2" && (e.kind==74 || e.kind==75 || e.kind>=88 && e.kind<=91) {priority=3}
  if e.kind==2 || e.kind==3 {priority=2}
  if priority>priorities[e.owner] {priorities[e.owner]=priority;starts[e.owner]=e}
 }
 for priority,owner in priorities {if priority>0 {e:=starts[owner];append(&p.markers,Strategic_Marker{"start",e.x,e.y,owner,0})}}
 return p
}
Destroy_Preview :: proc(p: ^Strategic_Preview) {delete(p.terrain);delete(p.markers);p^={}}
