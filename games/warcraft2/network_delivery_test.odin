package warcraft2
import "core:testing"
import "core:sync"
import "core:encoding/json"
@(test)
selected_group_orders_are_batched_and_polls_are_fair :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 old_process,old_active,old_seat:=online_process,online_active,online_seat
 old_requests,old_orders:=online_requests,online_orders
 online_process.pid=123;online_active=true;online_seat=0;online_requests=nil;online_orders=nil
 defer {for queued in online_requests {delete(queued.bytes)};delete(online_requests);delete(online_orders);online_requests=old_requests;online_orders=old_orders;online_process=old_process;online_active=old_active;online_seat=old_seat;online_poll_active=false}
 for unit in 0..<15 {online_send_order(1,unit,0,10,11)}
 online_flush_orders();online_flush_orders()
 testing.expect(t,len(online_requests)==2 && len(online_orders)==0,"Group orders must use batches, not one HTTP request per unit")
 first,second:struct {data:struct {orders:[]Online_Order}}
 testing.expect(t,json.unmarshal(online_requests[0].bytes,&first,allocator=context.temp_allocator)==nil && len(first.data.orders)==12)
 testing.expect(t,json.unmarshal(online_requests[1].bytes,&second,allocator=context.temp_allocator)==nil && len(second.data.orders)==3 && second.data.orders[0].entity==13)
 _=online_enqueue(make([]u8,0),true)
 testing.expect(t,online_next_request_index(false)==2 && online_next_request_index(true)==0,"Queued polls and commands must alternate")
}

@(test)
remote_map_indexes_resolve_by_content_id :: proc(t:^testing.T) {
 sync.lock(&online_test_mutex);defer sync.unlock(&online_test_mutex)
 old_meta,old_state:=online_metadata,online_state;defer {online_metadata=old_meta;online_state=old_state}
 online_metadata={};online_state={}
 append(&online_metadata.catalog,Worker_Map{id="map-b"},Worker_Map{id="map-a"})
 defer delete(online_metadata.catalog)
 online_metadata.maps=make([dynamic]Frontend_Scenario_Map,2);defer delete(online_metadata.maps)
 online_state.lobby.maps=make([]Worker_Map,2,context.temp_allocator)
 online_state.lobby.maps[0].id="map-a";online_state.lobby.maps[1].id="missing-map"
 testing.expect(t,online_local_map_index(0)==1,"Remote catalog order must not choose a different local map")
 testing.expect(t,online_local_map_index(1)==-1,"A missing map must be rejected explicitly")
}
