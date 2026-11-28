package maps

import "core:os"
import "core:strings"

pud_u16 :: proc(bytes: []u8,i: int) -> u16 {return u16(bytes[i])|u16(bytes[i+1])<<8}
pud_u32 :: proc(bytes: []u8,i: int) -> u32 {return u32(bytes[i])|u32(bytes[i+1])<<8|u32(bytes[i+2])<<16|u32(bytes[i+3])<<24}
pud_put16 :: proc(bytes: []u8,i: int,value: int) {bytes[i]=u8(value&255);bytes[i+1]=u8((value>>8)&255)}
Native_Section :: proc(d: ^Document,tag: string) -> []u8 {for c in d.native_chunks {if c.tag==tag {return c.data}};return nil}
// A nil section removes an override; callers retain ownership of the input.
Set_Native_Section :: proc(d: ^Document,tag: string,data: []u8) {
 cloned:=make([]u8,len(data));copy(cloned,data)
 for &chunk,i in d.native_chunks {if chunk.tag==tag {
  delete(chunk.data)
  if len(data)==0 {delete(chunk.tag);ordered_remove(&d.native_chunks,i)}
  else {chunk.data=cloned}
  return
 }}
 if len(data)>0 {append(&d.native_chunks,Native_Chunk{strings.clone(tag),cloned})}
}
Read_PUD :: proc(path: string) -> (Document,string) {
 info,err:=os.stat(path,context.temp_allocator)
 if err!=nil || info.size<24 || info.size>4*1024*1024 {return {},"PUD is missing, truncated or exceeds 4 MiB."}
 bytes,read_error:=os.read_entire_file(path,context.allocator);if read_error!=nil {return {},"Could not read PUD."};defer delete(bytes)
 d:=Document{version=1,game_id=strings.clone("warcraft2"),players_configured=true}
 success:=false;defer {if !success {Destroy(&d)}}
 seen:=make(map[string]bool);defer delete(seen)
 pos:=0
 for pos<len(bytes) {
  if len(bytes)-pos<8 {return {},"Truncated PUD section header."}
  tag:=string(bytes[pos:pos+4]);size:=int(pud_u32(bytes,pos+4));pos+=8
  if size>len(bytes)-pos || len(d.native_chunks)>=128 || seen[tag] {return {},"Invalid, duplicate or excessive PUD sections."}
  data:=make([]u8,size);copy(data,bytes[pos:pos+size]);pos+=size
  cloned:=strings.clone(tag);append(&d.native_chunks,Native_Chunk{cloned,data});seen[cloned]=true
 }
 signature:=Native_Section(&d,"TYPE")
 if len(signature)!=16 || string(signature[:8])!="WAR2 MAP" || signature[8]!=0 {return {},"This is not a Warcraft II PUD map."}
 version:=Native_Section(&d,"VER ")
 if len(version)!=2 || pud_u16(version,0)!=0x11 && pud_u16(version,0)!=0x13 {return {},"Unsupported native PUD version."}
 dim:=Native_Section(&d,"DIM ");if len(dim)!=4 {return {},"PUD dimensions are missing."}
 d.width=int(pud_u16(dim,0));d.height=int(pud_u16(dim,2))
 if d.width<16 || d.width>256 || d.height<16 || d.height>256 {return {},"Invalid PUD dimensions."}
 era:=Native_Section(&d,"ERAX");if len(era)==0 {era=Native_Section(&d,"ERA ")}
 if len(era)!=2 {return {},"PUD tileset is missing."};d.era=int(pud_u16(era,0))
 description:=Native_Section(&d,"DESC");end:=0;for end<len(description) && description[end]!=0 {end+=1}
 if end>120 {end=120};d.name=strings.clone(string(description[:end]))
 tiles,flags:=Native_Section(&d,"MTXM"),Native_Section(&d,"SQM ")
 if len(tiles)!=d.width*d.height*2 || len(flags)!=len(tiles) {return {},"PUD terrain or movement flags are incomplete."}
 if len(Native_Section(&d,"REGM"))!=len(tiles) || len(Native_Section(&d,"OILM"))!=d.width*d.height {return {},"PUD region or oil-map data is incomplete."}
 d.tiles=make([]u16,len(tiles)/2);d.flags=make([]u16,len(flags)/2)
 for &tile,i in d.tiles {tile=pud_u16(tiles,i*2);d.flags[i]=pud_u16(flags,i*2)}
 units:=Native_Section(&d,"UNIT");if len(units)%8!=0 || len(units)/8>10000 {return {},"Invalid PUD unit records."}
 for i:=0;i<len(units);i+=8 {append(&d.units,Entity{int(pud_u16(units,i)),int(pud_u16(units,i+2)),int(units[i+4]),int(units[i+5]),int(pud_u16(units,i+6))})}
 owners,sides,profiles:=Native_Section(&d,"OWNR"),Native_Section(&d,"SIDE"),Native_Section(&d,"AIPL")
 if len(owners)!=16 || len(sides)!=16 || len(profiles)!=0 && len(profiles)!=16 {return {},"Invalid PUD player settings."}
 for slot in 0..<8 {
  p:=&d.players[slot];p.team=slot;p.race=int(sides[slot]);p.control=0
  if p.race>1 {p.race=0}
  if owners[slot]==4 || owners[slot]==7 || owners[slot]==1 {p.control=1}
  if owners[slot]==3 {p.control=2}
  if owners[slot]==6 || owners[slot]==2 {p.control=3}
  if len(profiles)==16 {p.ai=int(profiles[slot])}
 }
 for tag,index in ([]string{"SGLD","SLBR","SOIL"}) {
  values:=Native_Section(&d,tag);if len(values)!=32 {return {},"PUD starting resources are missing."}
  for slot in 0..<8 {value:=int(pud_u16(values,slot*2));if index==0 {d.resources[slot].gold=value};if index==1 {d.resources[slot].lumber=value};if index==2 {d.resources[slot].oil=value}}
 }
 if error:=Validate(&d,"warcraft2");error!="" {return {},error}
 success=true;return d,""
}

// Emit the original two-phase section ordering, preserving native rules and
// unknown sections. Callers supply regions rebuilt from the installed CV4.
PUD_Export :: proc(d: ^Document,path: string,regions: []u16) -> string {
 if error:=Validate(d,"warcraft2");error!="" {return error}
 if d.width!=d.height || len(d.tiles)>16384 {return "Original Warcraft II PUD export requires a square map of at most 16,384 terrain cells."}
 if len(regions)!=len(d.tiles) {return "PUD export requires rebuilt region data."}
 replacements:=make(map[string][]u8);defer delete(replacements)
 allocate :: proc(replacements: ^map[string][]u8,tag: string,n: int,original: []u8=nil) -> []u8 {
  out:=make([]u8,n,context.temp_allocator);copy(out,original);replacements^[tag]=out;return out
 }
 signature:=allocate(&replacements,"TYPE",16,Native_Section(d,"TYPE"))
 if len(Native_Section(d,"TYPE"))!=16 {copy(signature,"WAR2 MAP");signature[10]=10;signature[11]=255}
 version:=allocate(&replacements,"VER ",2,Native_Section(d,"VER "))
 if len(Native_Section(d,"VER "))!=2 {pud_put16(version,0,0x13)}
 era:=allocate(&replacements,"ERA ",2);pud_put16(era,0,2 if d.era==3 else d.era)
 if d.era==3 || len(Native_Section(d,"ERAX"))>0 {extended:=allocate(&replacements,"ERAX",2);pud_put16(extended,0,d.era)}
 dim:=allocate(&replacements,"DIM ",4);pud_put16(dim,0,d.width);pud_put16(dim,2,d.height)
 terrain:=allocate(&replacements,"MTXM",len(d.tiles)*2)
 flags:=allocate(&replacements,"SQM ",len(d.flags)*2)
 region_bytes:=allocate(&replacements,"REGM",len(regions)*2)
 for tile,i in d.tiles {pud_put16(terrain,i*2,int(tile));pud_put16(flags,i*2,int(d.flags[i]));pud_put16(region_bytes,i*2,int(regions[i]))}
 // A resize changes row stride. Keep native oil bytes at their map coordinates
 // rather than copying the old array linearly into the new dimensions.
 oil:=allocate(&replacements,"OILM",len(d.tiles))
 old_oil,old_dimensions:=Native_Section(d,"OILM"),Native_Section(d,"DIM ")
 if len(old_dimensions)==4 {
  old_width,old_height:=int(pud_u16(old_dimensions,0)),int(pud_u16(old_dimensions,2))
  if old_width>0 && old_height>0 && len(old_oil)==old_width*old_height {
   for y in 0..<min(d.height,old_height) {for x in 0..<min(d.width,old_width) {oil[y*d.width+x]=old_oil[y*old_width+x]}}
  }
 } else if len(old_oil)==len(oil) {copy(oil,old_oil)}
 description:=allocate(&replacements,"DESC",32);n:=min(31,len(d.name));for n>0 && n<len(d.name) && d.name[n]&0xc0==0x80 {n-=1};copy(description,d.name[:n])
 owners:=allocate(&replacements,"OWNR",16,Native_Section(d,"OWNR"))
 sides:=allocate(&replacements,"SIDE",16,Native_Section(d,"SIDE"))
 profiles:=allocate(&replacements,"AIPL",16,Native_Section(d,"AIPL"))
 if len(Native_Section(d,"OWNR"))!=16 {for slot in 8..<15 {owners[slot]=3};owners[15]=2;sides[15]=2}
 for slot in 0..<8 {if d.players_configured {
  p:=d.players[slot];owners[slot]=5 if p.control==0 else 7 if p.control==1 else 3 if p.control==2 else 6
  sides[slot]=u8(p.race);profiles[slot]=u8(p.ai)
 }}
 for tag,index in ([]string{"SGLD","SLBR","SOIL"}) {
  out:=allocate(&replacements,tag,32,Native_Section(d,tag))
  for slot in 0..<8 {
   r:=d.resources[slot];value:=r.gold if index==0 else r.lumber if index==1 else r.oil
   if value>65535 {return "Native PUD starting resources cannot exceed 65,535."}
   pud_put16(out,slot*2,value)
  }
 }
 units:=allocate(&replacements,"UNIT",len(d.units)*8)
 // Original editor serializer 00410e80 writes the value byte followed by a
 // zero reserved byte; the game UNIT loader also reads only the low byte.
 for e,i in d.units {off:=i*8;pud_put16(units,off,e.x);pud_put16(units,off+2,e.y);units[off+4]=u8(e.kind);units[off+5]=u8(e.owner);units[off+6]=u8(e.value&255);units[off+7]=0}
 bytes:=make([dynamic]u8,0,0,context.temp_allocator)
 append_section :: proc(bytes: ^[dynamic]u8,tag: string,data: []u8) {
  append(bytes,..transmute([]u8)tag)
  n:=len(data);append(bytes,u8(n&255),u8((n>>8)&255),u8((n>>16)&255),u8((n>>24)&255));append(bytes,..data)
 }
 tags:=[]string{"TYPE","VER ","DESC","OWNR","ERA ","ERAX","SIGN","DIM ","UDTA","UGRD","ALOW","SIDE","SGLD","SLBR","SOIL","AIPL","MTXM","SQM ","OILM","REGM","UNIT"}
 for tag in tags {
  if replacement,ok:=replacements[tag];ok {append_section(&bytes,tag,replacement);continue}
  for chunk in d.native_chunks {if chunk.tag==tag {append_section(&bytes,tag,chunk.data);break}}
 }
 for chunk in d.native_chunks {
  known:=false;for tag in tags {if chunk.tag==tag {known=true;break}}
  if !known {append_section(&bytes,chunk.tag,chunk.data)}
 }
 return Write_Atomic(path,bytes[:])
}
