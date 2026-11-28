package warcraft2
import "core:testing"
import "core:os"

@(test)
chopping_resolves_authored_tiles_and_preserves_runtime_stages :: proc(t:^testing.T) {
 entries:[40]u16;entries[15]=2;entries[25]=0x1003
 cv4:[84]u8;cv4[42]=102
 table:=Native_Tree_Table{tile_base=102,columns=10,rows=4,entries=entries[:],cv4=cv4[:]}
 tiles,flags,regions:[25]u16
 for &r in regions {r=0x4000}
 tiles[12]=16;flags[12]=0x81;regions[12]=0xfffe
 world:=Pud{width=5,height=5,tiles=tiles[:],terrain_flags=flags[:],region_ids=regions[:]}
 testing.expect(t,native_forest_cell(&world,table,2,2),"An authored CV4 reference must resolve to its native forest index")
 testing.expect(t,native_chop_tree_patch(&world,table,2,2,1,2)==1 && tiles[12]==(NATIVE_TERRAIN_TILE_TAG|103) && flags[12]==0x81)
 testing.expect(t,native_forest_cell(&world,table,2,2),"A partially chopped runtime tile remains harvestable")
 testing.expect(t,native_terrain_tile_index(0,cv4[:],tiles[12])==103,"Runtime stages can reference graphics absent from authored CV4 entries")
 testing.expect(t,native_chop_tree_patch(&world,table,2,2,1,2)==1 && tiles[12]==(NATIVE_TERRAIN_TILE_TAG|104) && flags[12]==1 && regions[12]==0x4000)
 testing.expect(t,!native_forest_cell(&world,table,2,2),"A cleared tree must stop being harvestable")
}

@(test)
demolition_terrain_preserves_region_connections_and_rejects_incomplete_layers :: proc(t:^testing.T) {
 regions:=[25]u16{0x4000,0x4000,0x4001,0x4001,0x4001,0x4000,0xfffa,0xfffa,0x4001,0x4001,0x4000,0xfffa,0x4000,0x4001,0x4001,0x4000,0x4000,0x4001,0x4001,0x4001,0x4000,0x4000,0x4001,0x4001,0x4001}
 world:=Pud{width=5,height=5,region_ids=regions[:]}
 native_terrain_merge_regions(&world,2,2,0x4000)
 for region in regions {testing.expect(t,region==0x4000,"Opening terrain joins distinct nearby land regions and shore sentinels")}
 testing.expect(t,native_demolish_map_terrain(&world,{}, {},2,2)==0,"Incomplete map layers must not mutate or index missing memory")
}


@(test)
authored_pud_rejects_runtime_only_terrain_encoding :: proc(t:^testing.T) {
 path:="analysis/war2-rejected-terrain-tag.pud"
 bytes:=make([dynamic]u8);defer delete(bytes)
 append_section :: proc(bytes:^[dynamic]u8,name:string,payload:[]u8) {
  for b in transmute([]u8)name {append(bytes,b)}
  size:=u32(len(payload));append(bytes,u8(size),u8(size>>8),u8(size>>16),u8(size>>24));for b in payload {append(bytes,b)}
 }
 append_section(&bytes,"TYPE",transmute([]u8)string("WAR2 MAP"))
 append_section(&bytes,"DIM ",[]u8{1,0,1,0});append_section(&bytes,"ERA ",[]u8{0,0})
 append_section(&bytes,"MTXM",[]u8{0,0x80})
 if !testing.expect(t,os.write_entire_file(path,bytes[:])==nil) {return}
 defer _=os.remove(path)
 world,ok:=load_pud(path);defer destroy_pud(&world)
 testing.expect(t,!ok,"Internal native-index tags belong to runtime state and saves, not authored map files")
 destroy_pud(&world);bytes[len(bytes)-1]=0
 if !testing.expect(t,os.write_entire_file(path,bytes[:])==nil) {return}
 world,ok=load_pud(path)
 testing.expect(t,ok,"The same authored PUD with an ordinary tile reference remains valid")
}
