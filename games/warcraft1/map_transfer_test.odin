package warcraft1
import "core:testing"

@(test)
authored_lobby_map_indices_remain_wide :: proc(t:^testing.T) {
 old_catalog,old_index,old_lobby:=online_catalog,online_map_index,net_lobby
 defer {online_set_catalog(nil);delete(online_catalog);online_catalog=old_catalog;online_map_index=old_index;net_lobby=old_lobby}
 online_catalog=nil;online_map_index=5;net_lobby={map_index=5}
 catalog:=[2]Server_Map{{index=5,id="builtin",name="Template",slots={true,true,false,false,false,false,false,false}},{index=300,id="custom",name="Authored map",format=".wcamap",slots={true,true,false,false,false,false,false,false}}}
 online_set_catalog(catalog[:]);online_cycle_map()
 testing.expect(t,online_map_index==300 && net_lobby.map_index==5,"Authoritative custom indices must not be truncated into legacy packet bytes")
 testing.expect(t,online_map_name()=="Authored map")
 testing.expect(t,net_lobby.resources==0 && net_lobby.army==0,"Authored armies and resources use Map Default")
}
