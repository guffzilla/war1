package warcraft1

import "core:net"
import "core:sync"
import "core:thread"

// Multiplayer wire format. Commands are sequenced by the host and attached
// to a simulation tick; peers must apply the same ordered command stream.

NET_PACKET_MAGIC :: u32(0x31415257) // "WRA1" on the wire
NET_PROTOCOL_VERSION :: u16(9)
NET_MAX_ACTIONS :: 12 // Native player selection groups contain at most twelve units.
NET_ACTION_SIZE :: 20
NET_PACKET_HEADER_SIZE :: 40
NET_PAYLOAD_OFFSET :: NET_PACKET_HEADER_SIZE + NET_MAX_ACTIONS*NET_ACTION_SIZE
NET_PACKET_SIZE :: NET_PAYLOAD_OFFSET + 512
// FUN_004dda20 caps the native queue at seven unacknowledged packets. A group
// gesture is one native order packet, so expanded per-entity outcomes travel
// together in one sequenced frame and consume one outstanding slot.
NET_OUTSTANDING_ACTION_LIMIT :: 7
NET_COMMAND_FLAGS_MASK :: u16(0x00ff)
NET_REPLACE_ORDER :: u16(4)
NET_TARGET_IS_BUILDING :: u16(1)
NET_ACTOR_IS_BUILDING :: u16(2)
// Explicit Harvest spreads coordinates before clipping them. Keep its clicked
// tree cell in argument, separately from each unit's resolved x/y destination.
NET_FOREST_GROUP_TARGET :: u16(8)
NET_BUILD_ROAD :: u32(100)
NET_BUILD_WALL :: u32(101)

Net_Message_Kind :: enum u16 {
	Hello = 1,
	Welcome,
	Command,
	Reject,
	Keepalive,
	Lobby_State,
	Lobby_Change,
	Start_Game,
	Loaded,
	Chat,
	Peer_Joined, // Internal reader events, never accepted from a remote client.
	Peer_Left,
}

Net_Command_Kind :: enum u8 {
	Move = 1,
	Attack,
	Stop,
	Harvest,
	Repair,
	Build,
	Train,
	Research,
	Cast_Spell,
	Return_Goods,
	Cancel_Construction,
	Cancel_Training,
	Cancel_Research,
	Cancel_Wall,
	Wall_Approach,
}

Net_Action :: struct {
	command: Net_Command_Kind,
	flags: u16,
	entity: u32,
	x, y: i32,
	argument: u32,
}

Net_Packet :: struct {
	kind: Net_Message_Kind,
	sequence: u32,
	tick: u32,
	player: u8,
	command: Net_Command_Kind,
	flags: u16,
	entity: u32,
	x, y: i32,
	argument: u32,
	action_count: u8,
	actions: [NET_MAX_ACTIONS]Net_Action,
	payload: [512]u8,
}

Net_Received :: struct {packet: Net_Packet, source: u8}
Net_Peer :: struct {
 socket: net.TCP_Socket,
 reader: ^thread.Thread,
 connected: bool,
 ready_tick: u32,
 loaded: bool,
}
Net_Runtime :: struct {
 listener: net.TCP_Socket,
 socket: net.TCP_Socket,
 mutex: sync.Mutex,
 peers: [NET_MAX_PLAYERS]Net_Peer,
 received: [dynamic]Net_Received,
 pending: [dynamic]Net_Packet,
 local_outstanding: int,
 local_unacknowledged_ticks: [dynamic]u32,
 connected, failed, stopping: bool,
 map_code: u32,
 next_sequence, simulation_tick, released_tick, ready_sent_tick, client_ready_tick: u32,
 host_ready_tick: u32,
 endpoint: [128]u8,
 player_name: [32]u8,
}
net_runtime: Net_Runtime
net_reader: ^thread.Thread
net_host_mode: bool
net_connection_announced, net_failure_announced: bool

net_set_failure :: proc() {
 sync.lock(&net_runtime.mutex)
 net_runtime.failed=true
 socket:=net_runtime.socket;peers:=net_runtime.peers
 sync.unlock(&net_runtime.mutex)
 // Close the session's stream direction so every remaining peer also
 // stops, rather than waiting forever for a failed client's next tick.
 if socket!=0 {_=net.shutdown(socket,.Both)}
 for peer in peers {if peer.socket!=0 {_=net.shutdown(peer.socket,.Both)}}
}
net_queue_received :: proc(packet: Net_Packet,source: u8=0) {
 sync.lock(&net_runtime.mutex)
 if !net_runtime.stopping {append(&net_runtime.received,Net_Received{packet,source})}
 sync.unlock(&net_runtime.mutex)
}
net_peer_reader_thread :: proc(t: ^thread.Thread) {
 slot:=t.user_index
 sync.lock(&net_runtime.mutex)
 socket:=net_runtime.peers[slot].socket
 sync.unlock(&net_runtime.mutex)
 hello,ok:=net_receive_packet(socket)
 if ok && hello.kind==.Hello {
  ok=net_send_packet(socket,Net_Packet{kind=.Welcome,player=u8(slot)})
 } else {ok=false}
 if ok {
  sync.lock(&net_runtime.mutex)
  net_runtime.peers[slot].connected=true
  sync.unlock(&net_runtime.mutex)
  hello.kind=.Peer_Joined;net_queue_received(hello,u8(slot))
  for {
   packet,received:=net_receive_packet(socket)
   if !received {break}
   if packet.kind!=.Command && packet.kind!=.Keepalive && packet.kind!=.Lobby_Change && packet.kind!=.Loaded && packet.kind!=.Chat {break}
   packet.player=u8(slot) // Identity is bound to the socket, never the wire claim.
   net_queue_received(packet,u8(slot))
  }
 }
 net_queue_received(Net_Packet{kind=.Peer_Left},u8(slot))
}
net_host_accept_thread :: proc(raw_data: rawptr) {
 for {
  sync.lock(&net_runtime.mutex)
  stopping:=net_runtime.stopping;listener:=net_runtime.listener
  sync.unlock(&net_runtime.mutex)
  if stopping || listener==0 {return}
  socket,_,err:=net.accept_tcp(listener)
  if err!=nil {return}
  slot:=-1
  sync.lock(&net_runtime.mutex)
  if !net_runtime.stopping {
   for i in 1..<NET_MAX_PLAYERS {if net_runtime.peers[i].socket==0 {slot=i;break}}
   if slot>=0 {net_runtime.peers[slot].socket=socket}
  }
  sync.unlock(&net_runtime.mutex)
  if slot<0 {_=net_send_packet(socket,Net_Packet{kind=.Reject});net.close(socket);continue}
  reader:=thread.create(net_peer_reader_thread,name="war1arena peer")
  if reader!=nil {reader.user_index=slot}
  sync.lock(&net_runtime.mutex)
  net_runtime.peers[slot].reader=reader
  sync.unlock(&net_runtime.mutex)
  if reader==nil {net_queue_received(Net_Packet{kind=.Peer_Left},u8(slot))} else {thread.start(reader)}
 }
}
net_client_reader_thread :: proc(raw_data: rawptr) {
 socket,err:=net.dial_tcp_from_hostname_and_port_string(net_buffer_string(net_runtime.endpoint[:]))
 if err!=nil {net_set_failure();return}
 sync.lock(&net_runtime.mutex)
 if net_runtime.stopping {sync.unlock(&net_runtime.mutex);net.close(socket);return}
 net_runtime.socket=socket
 sync.unlock(&net_runtime.mutex)
 hello:=Net_Packet{kind=.Hello};copy(hello.payload[:32],net_runtime.player_name[:])
 if !net_send_packet(socket,hello) {net_set_failure();return}
 welcome,ok:=net_receive_packet(socket)
 if !ok || welcome.kind!=.Welcome || welcome.player<1 || welcome.player>=NET_MAX_PLAYERS {net_set_failure();return}
 sync.lock(&net_runtime.mutex)
 net_runtime.connected=true
 sync.unlock(&net_runtime.mutex)
 net_queue_received(welcome)
 for {
  packet,received:=net_receive_packet(socket)
  if !received {break}
  net_queue_received(packet)
 }
 net_set_failure()
}
net_initialize_runtime :: proc() {
 net_runtime=Net_Runtime{next_sequence=1}
 net_runtime.received=make([dynamic]Net_Received,0,context.allocator)
 net_runtime.pending=make([dynamic]Net_Packet,0,context.allocator)
 net_runtime.local_unacknowledged_ticks=make([dynamic]u32,0,context.allocator)
 net_connection_announced,net_failure_announced=false,false
}
net_start_host :: proc(port: int,map_code: u32) -> bool {
 if !thread.IS_SUPPORTED {return false}
 net_initialize_runtime();net_host_mode=true
 listener,err:=net.listen_tcp(net.Endpoint{address=net.IP4_Any,port=port},NET_MAX_PLAYERS-1)
 if err!=nil {net_set_failure();return false}
 net_runtime.listener=listener;net_runtime.connected=true
 net_reader=thread.create_and_start_with_data(nil,net_host_accept_thread,name="war1arena accept")
 if net_reader==nil {net.close(listener);net_runtime.listener=0;net_set_failure();return false}
 return true
}
net_start_client :: proc(endpoint: string,map_code: u32) -> bool {
 if !thread.IS_SUPPORTED {return false}
 net_initialize_runtime();net_host_mode=false
 net_buffer_set(net_runtime.endpoint[:],endpoint)
 copy(net_runtime.player_name[:],net_player_name[:])
 net_reader=thread.create_and_start_with_data(nil,net_client_reader_thread,name="war1arena receive")
 return net_reader!=nil
}
net_is_connected :: proc() -> bool {
 if online_enabled {return online_joined}
 sync.lock(&net_runtime.mutex)
 connected:=net_runtime.connected && !net_runtime.failed
 sync.unlock(&net_runtime.mutex)
 return connected
}
net_has_failed :: proc() -> bool {
 sync.lock(&net_runtime.mutex);failed:=net_runtime.failed;sync.unlock(&net_runtime.mutex);return failed
}
net_drain_received :: proc() -> [dynamic]Net_Received {
 packets:=make([dynamic]Net_Received,0,context.temp_allocator)
 sync.lock(&net_runtime.mutex)
 for packet in net_runtime.received {append(&packets,packet)}
 clear(&net_runtime.received)
 sync.unlock(&net_runtime.mutex)
 return packets
}
net_schedule :: proc(packet: Net_Packet) {append(&net_runtime.pending,packet)}
net_send_peer :: proc(slot: int,packet: Net_Packet) -> bool {
 sync.lock(&net_runtime.mutex)
 peer:=net_runtime.peers[slot]
 sync.unlock(&net_runtime.mutex)
 if !peer.connected {return false}
 if !net_send_packet(peer.socket,packet) {_=net.shutdown(peer.socket,.Both);return false}
 return true
}
net_broadcast :: proc(packet: Net_Packet) -> bool {
 ok:=true
 for i in 1..<NET_MAX_PLAYERS {if net_lobby.players[i].occupied {if !net_send_peer(i,packet) {ok=false}}}
 return ok
}

net_command_valid :: proc(packet: Net_Packet) -> bool {
	if packet.kind!=.Command || int(packet.player)>=native_playable_owners() {return false}
	if packet.command!=.Cast_Spell && packet.flags&NET_ACTOR_IS_BUILDING!=0 {
		if packet.flags!=NET_ACTOR_IS_BUILDING {return false}
		building_index:=net_building_index(packet.entity)
		if building_index<0 {return false}
		b:=buildings[building_index]
		if b.team!=packet.player || b.health<=0 {return false}
		#partial switch packet.command {
		case .Train: return network_training_valid(packet.player,building_index,int(packet.argument))
		case .Build: return network_townhall_connection_valid(packet.player,building_index,int(packet.x),int(packet.y),int(packet.argument))
		case .Research:
			_,_,valid:=network_research_details(packet.player,building_index,int(packet.argument));return valid
		case .Cancel_Construction: return b.constructing
		case .Cancel_Training: return !b.constructing && len(b.queue)>0
		case .Cancel_Research: return !b.constructing && b.research!=""
		case .Cancel_Wall: return !b.constructing && b.wall_construction.active
		}
		return false
	}
	unit_index:=net_unit_index(packet.entity)
	if unit_index<0 || units[unit_index].team!=packet.player || !native_unit_alive(units[unit_index]) {return false}
	unit:=units[unit_index]
	#partial switch packet.command {
	case .Move:
		if !native_unit_has_action_callback(unit,0x004ecaa0) {return false}
	case .Harvest:
		if !native_unit_has_action_callback(unit,0x004eca00) {return false}
	case .Return_Goods:
		if !native_unit_has_action_callback(unit,0x004ecc20) {return false}
	case .Repair:
		if !native_unit_has_action_callback(unit,0x004ecbe0) {return false}
	case .Wall_Approach, .Attack:
		if !native_unit_has_action_callback(unit,0x004ec860) {return false}
	}
	#partial switch packet.command {
	case .Stop:
		return packet.flags==0 || packet.flags==NET_REPLACE_ORDER
	case .Wall_Approach:
		return packet.flags==0 && packet.x>=0 && packet.y>=0 && packet.x<i32(MAP_W) && packet.y<i32(MAP_H) && wall_health[int(packet.y)*MAP_W+int(packet.x)]>0 && (!net_session_active || net_enemy_wall(packet.player,int(packet.y)*MAP_W+int(packet.x)))
	case .Move:
		return packet.flags==0 && packet.x>=0 && packet.y>=0 && packet.x<i32(MAP_W) && packet.y<i32(MAP_H)
	case .Harvest:
		if !is_worker(units[unit_index]) || packet.x<0 || packet.y<0 || packet.x>=i32(MAP_W) || packet.y>=i32(MAP_H) {return false}
		if packet.flags==NET_FOREST_GROUP_TARGET {
			if packet.argument>=u32(MAP_W*MAP_H) {return false}
			cell:=int(packet.argument)
			return is_tree_tile(cell%MAP_W,cell/MAP_W)
		}
		if packet.flags!=0 {return false}
		if packet.argument==0 {
			return is_tree_tile(int(packet.x),int(packet.y))
		}
		mine_index:=net_mine_index(packet.argument)
		if mine_index<0 || !native_mine_occupies(mines[mine_index]) {return false}
		mine:=mines[mine_index]
		// x/y are map-cell coordinates on the wire. Accept a picked mine sprite
		// cell or one of its occupied 3x3 cells, matching the native click and
		// occupancy lookup despite the packet's integer coordinate precision.
		return int(packet.x)>=int(mine.x) && int(packet.x)<int(mine.x)+3 && int(packet.y)>=int(mine.y) && int(packet.y)<int(mine.y)+3
	case .Repair:
		if packet.flags!=NET_TARGET_IS_BUILDING || !is_worker(units[unit_index]) {return false}
		target_index:=net_building_index(packet.argument)
		return target_index>=0 && buildings[target_index].team==packet.player && buildings[target_index].health>0 && (buildings[target_index].constructing || buildings[target_index].health<buildings[target_index].max_health)
	case .Cast_Spell:
		order:=u8(packet.flags)
		if packet.flags!=u16(order) || !native_ai_spell_order_valid(int(units[unit_index].kind),order) || packet.x<0 || packet.y<0 || packet.x>=i32(MAP_W) || packet.y>=i32(MAP_H) {return false}
		feature:=net_spell_feature(order)
		slot:=net_spell_upgrade_slot(order)
		if feature<0 || slot<0 || !feature_allowed(feature) || current_scenario.upgrades[slot][packet.player]==0 || int(units[unit_index].mana)<native_spell_command_cost(order) {return false}
		if net_spell_has_entity_target(order) {
			if packet.argument==0 {return false}
			_,_,building,valid:=native_spell_checkpoint_target_point(packet.argument)
			return valid && (order==17 || !building)
		}
		return packet.argument==0
	case .Return_Goods:
		unit:=units[unit_index]
		return packet.flags==0 && is_worker(unit) && (unit.carried_gold>0 || unit.carried_wood>0)
	case .Build:
		if packet.flags!=0 || !is_worker(units[unit_index]) || packet.x<0 || packet.y<0 || packet.x>=i32(MAP_W) || packet.y>=i32(MAP_H) {return false}
		kind:=int(packet.argument)
		return kind>=32 && kind<=49 && kind%2==team_race(packet.player)
	case .Attack:
		if packet.x<0 || packet.y<0 || packet.x>=i32(MAP_W) || packet.y>=i32(MAP_H) || !network_cell_visible(packet.player,f32(packet.x),f32(packet.y)) {return false}
		if packet.flags==NET_TARGET_IS_BUILDING {
			target_index:=net_building_index(packet.argument)
			if target_index<0 {return false}
			target:=buildings[target_index]
			return target.health>0 && int(target.team)<native_playable_owners() && !net_teams_allied(target.team,packet.player) && network_cell_visible(packet.player,target.x,target.y)
		} else if packet.flags==0 {
			target_index:=net_unit_index(packet.argument)
			if target_index<0 {return false}
			target:=units[target_index]
			return native_unit_alive(target) && int(target.team)<native_playable_owners() && !net_teams_allied(target.team,packet.player) && target.invisible_seconds<=0 && network_cell_visible(packet.player,target.x,target.y)
		}
	}
	return false
}

net_host_authorize :: proc(packet: Net_Packet) -> bool {
	if packet.kind!=.Command || (packet.player<1 || int(packet.player)>=native_playable_owners()) || packet.action_count==0 || int(packet.action_count)>NET_MAX_ACTIONS {return false}
	for index in 0..<int(packet.action_count) {
		action:=packet.actions[index]
		if action.flags&~NET_COMMAND_FLAGS_MASK!=0 {return false}
		validated:=packet
		validated.command=action.command
		validated.flags=action.flags
		validated.entity=action.entity
		validated.x,validated.y=action.x,action.y
		validated.argument=action.argument
		validated.action_count=0
		if !net_command_valid(validated) {return false}
	}
	return true
}

net_host_forward :: proc(packet: Net_Packet, local_origin: bool=false) -> bool {
	if !net_is_connected() {return false}
	forwarded:=packet
	forwarded.sequence=net_runtime.next_sequence
	net_runtime.next_sequence+=1
	forwarded.tick=max(net_runtime.simulation_tick,net_runtime.released_tick)+1
	if !net_broadcast(forwarded) {net_set_failure();return false}
	net_schedule(forwarded)
	if local_origin {append(&net_runtime.local_unacknowledged_ticks,forwarded.tick)}
	return true
}

net_ack_host_local_commands :: proc(through_tick: u32) {
	index:=0
	for index<len(net_runtime.local_unacknowledged_ticks) {
		if net_runtime.local_unacknowledged_ticks[index]<=through_tick {
			ordered_remove(&net_runtime.local_unacknowledged_ticks,index)
		} else {index+=1}
	}
}

net_host_release_ready_ticks :: proc() {
 if !net_lobby.match_started || !net_runtime.peers[0].loaded || net_has_failed() {return}
 ready:=net_runtime.host_ready_tick
 for i in 1..<NET_MAX_PLAYERS {
  if !net_lobby.players[i].occupied {continue}
  if !net_runtime.peers[i].loaded {return}
  ready=min(ready,net_runtime.peers[i].ready_tick)
 }
 for net_runtime.released_tick<ready {
  net_runtime.released_tick+=1
  if !net_broadcast(Net_Packet{kind=.Keepalive,tick=net_runtime.released_tick}) {net_set_failure();return}
  net_ack_host_local_commands(net_runtime.released_tick)
 }
}

net_submit_local_batch :: proc(packets: []Net_Packet) -> bool {
	if online_enabled {return online_submit(packets)}
	if len(packets)==0 || len(packets)>NET_MAX_ACTIONS {return false}
	if !net_is_connected() {message("Waiting for the other player to join");return false}
	request:=packets[0]
	request.action_count=u8(len(packets))
	for packet,index in packets {
		request.actions[index]=Net_Action{
			command=packet.command,
			flags=packet.flags&NET_COMMAND_FLAGS_MASK,
			entity=packet.entity,
			x=packet.x,
			y=packet.y,
			argument=packet.argument,
		}
	}
	if net_host_mode {
		if len(net_runtime.local_unacknowledged_ticks)>=NET_OUTSTANDING_ACTION_LIMIT {return false}
		return net_host_forward(request,true)
	}
	if net_runtime.local_outstanding>=NET_OUTSTANDING_ACTION_LIMIT {return false}
	request.sequence=0
	request.tick=0
	if !net_send_packet(net_runtime.socket,request) {net_set_failure();return false}
	net_runtime.local_outstanding+=1
	return true
}

net_submit_local :: proc(packet: Net_Packet) -> bool {
	one: [1]Net_Packet={packet}
	return net_submit_local_batch(one[:])
}

net_pump :: proc() {
 if !net_failure_announced && net_has_failed() {
  net_lobby_error="Connection lost. The match is stopped; leave to create or join another game."
  message(net_lobby_error);net_failure_announced=true
 }
 packets:=net_drain_received();defer delete(packets)
 for received in packets {
  packet:=received.packet;source:=received.source
  if net_lobby_handle_packet(packet,source) {continue}
  if !net_lobby.match_started {continue}
  if net_host_mode {
   if packet.kind==.Keepalive {
    if packet.tick==net_runtime.released_tick+1 {net_runtime.peers[source].ready_tick=max(net_runtime.peers[source].ready_tick,packet.tick)}
   } else if packet.kind==.Command {
    if !net_host_authorize(packet) {_=net_send_peer(int(source),Net_Packet{kind=.Reject,player=source});continue}
    if !net_host_forward(packet) {net_set_failure()}
   }
  } else if packet.kind==.Command && packet.sequence!=0 {
   if packet.sequence!=net_runtime.next_sequence {net_set_failure();continue}
   net_runtime.next_sequence+=1
   if packet.player==local_player_team && net_runtime.local_outstanding>0 {net_runtime.local_outstanding-=1}
   net_schedule(packet)
  } else if packet.kind==.Reject {
   if packet.player==local_player_team && net_runtime.local_outstanding>0 {net_runtime.local_outstanding-=1}
  } else if packet.kind==.Keepalive {
   if packet.tick==net_runtime.simulation_tick+1 {net_runtime.released_tick=packet.tick}
  }
 }
 if net_host_mode {net_host_release_ready_ticks()}
}
net_request_tick :: proc() {
 if !network_active || !net_lobby.match_started || !net_is_connected() {return}
 target_tick:=net_runtime.simulation_tick+1
 if net_host_mode {net_runtime.host_ready_tick=target_tick;net_host_release_ready_ticks();return}
 if target_tick<=net_runtime.ready_sent_tick {return}
 if net_send_packet(net_runtime.socket,Net_Packet{kind=.Keepalive,tick=target_tick}) {net_runtime.ready_sent_tick=target_tick
 } else {net_set_failure()}
}

net_can_advance_tick :: proc() -> bool {
	if online_enabled {return false}
	if !network_active {return true}
	return net_is_connected() && net_runtime.released_tick>net_runtime.simulation_tick
}

net_apply_due_commands :: proc() {
	net_runtime.simulation_tick+=1
	index:=0
	for index<len(net_runtime.pending) {
		if net_runtime.pending[index].tick>net_runtime.simulation_tick {index+=1;continue}
		packet:=net_runtime.pending[index]
		if packet.action_count==0 {
			_ = net_apply_command(packet)
		} else {
			for action in packet.actions[:int(packet.action_count)] {
				command:=packet
				command.command=action.command
				command.flags=action.flags
				command.entity=action.entity
				command.x,command.y=action.x,action.y
				command.argument=action.argument
				command.action_count=0
				_ = net_apply_command(command)
			}
		}
		ordered_remove(&net_runtime.pending,index)
	}
}

net_submit_selected_stop :: proc() {
	if !network_active {return}
	orders:=make([dynamic]Net_Packet,0,context.temp_allocator)
	for index in native_selected_unit_order() {
		unit:=units[index]
		if friendly(unit.team) && native_unit_alive(unit) {
			append(&orders,Net_Packet{kind=.Command,player=local_player_team,command=.Stop,entity=unit.entity_id})
		}
	}
	_ = net_submit_local_batch(orders[:])
}

net_submit_return_goods :: proc() {
	orders:=make([dynamic]Net_Packet,0,context.temp_allocator)
	for index in native_selected_unit_order() {
		unit:=units[index]
		if friendly(unit.team) && native_unit_alive(unit) && is_worker(unit) && (unit.carried_gold>0 || unit.carried_wood>0) {
			append(&orders,Net_Packet{kind=.Command,player=local_player_team,command=.Return_Goods,entity=unit.entity_id})
		}
	}
	_ = net_submit_local_batch(orders[:])
}

net_shutdown :: proc() {
 sync.lock(&net_runtime.mutex)
 net_runtime.stopping=true
 listener,socket:=net_runtime.listener,net_runtime.socket
 net_runtime.listener=0;net_runtime.connected=false
 peers:=net_runtime.peers
 sync.unlock(&net_runtime.mutex)
 if listener!=0 {net.close(listener)}
 if socket!=0 {_=net.shutdown(socket,.Both)}
 for peer in peers {if peer.socket!=0 {_=net.shutdown(peer.socket,.Both)}}
 if net_reader!=nil {thread.join(net_reader);thread.destroy(net_reader);net_reader=nil}
 for i in 1..<NET_MAX_PLAYERS {
  peer:=net_runtime.peers[i]
  if peer.socket!=0 {_=net.shutdown(peer.socket,.Both)}
  if peer.reader!=nil {thread.join(peer.reader);thread.destroy(peer.reader)}
  if peer.socket!=0 {net.close(peer.socket)}
 }
 if net_runtime.socket!=0 {net.close(net_runtime.socket)}
 delete(net_runtime.received);delete(net_runtime.pending);delete(net_runtime.local_unacknowledged_ticks)
 net_runtime=Net_Runtime{}
}

net_put_u16 :: proc(out: []u8, at: int, value: u16) {
	out[at+0] = u8(value)
	out[at+1] = u8(value >> 8)
}

net_put_u32 :: proc(out: []u8, at: int, value: u32) {
	out[at+0] = u8(value)
	out[at+1] = u8(value >> 8)
	out[at+2] = u8(value >> 16)
	out[at+3] = u8(value >> 24)
}

net_get_u16 :: proc(data: []u8, at: int) -> u16 {
	return u16(data[at]) | u16(data[at+1]) << 8
}

net_get_u32 :: proc(data: []u8, at: int) -> u32 {
	return u32(data[at]) | u32(data[at+1]) << 8 | u32(data[at+2]) << 16 | u32(data[at+3]) << 24
}

net_encode_packet :: proc(incoming: Net_Packet) -> (out: [NET_PACKET_SIZE]u8, ok: bool) {
 packet:=incoming
	if packet.kind < .Hello || packet.kind > .Peer_Left { return out, false }
	if packet.kind == .Command && (packet.command < .Move || packet.command > .Wall_Approach) { return out, false }
	net_put_u32(out[:], 0, NET_PACKET_MAGIC)
	net_put_u16(out[:], 4, NET_PROTOCOL_VERSION)
	net_put_u16(out[:], 6, u16(packet.kind))
	net_put_u32(out[:], 8, packet.sequence)
	net_put_u32(out[:], 12, packet.tick)
	out[16] = packet.player
	out[17] = u8(packet.command)
	net_put_u16(out[:], 18, packet.flags)
	net_put_u32(out[:], 20, packet.entity)
	net_put_u32(out[:], 24, transmute(u32)packet.x)
	net_put_u32(out[:], 28, transmute(u32)packet.y)
	net_put_u32(out[:], 32, packet.argument)
	if packet.action_count>NET_MAX_ACTIONS || packet.action_count>0 && packet.kind!=.Command {return out,false}
	out[36]=packet.action_count
	for index in 0..<int(packet.action_count) {
		action:=packet.actions[index]
		if action.command < .Move || action.command > .Wall_Approach {return out,false}
		at:=NET_PACKET_HEADER_SIZE+index*NET_ACTION_SIZE
		out[at]=u8(action.command)
		net_put_u16(out[:],at+2,action.flags)
		net_put_u32(out[:],at+4,action.entity)
		net_put_u32(out[:],at+8,transmute(u32)action.x)
		net_put_u32(out[:],at+12,transmute(u32)action.y)
		net_put_u32(out[:],at+16,action.argument)
	}
	copy(out[NET_PAYLOAD_OFFSET:],packet.payload[:])
	return out, true
}

net_decode_packet :: proc(data: []u8) -> (packet: Net_Packet, ok: bool) {
	if len(data) != NET_PACKET_SIZE || net_get_u32(data, 0) != NET_PACKET_MAGIC || net_get_u16(data, 4) != NET_PROTOCOL_VERSION { return packet, false }
	kind := Net_Message_Kind(net_get_u16(data, 6))
	if kind < .Hello || kind > .Peer_Left { return packet, false }
	command := Net_Command_Kind(data[17])
	if kind == .Command && (command < .Move || command > .Wall_Approach) { return packet, false }
	packet = Net_Packet{
		kind = kind,
		sequence = net_get_u32(data, 8),
		tick = net_get_u32(data, 12),
		player = data[16],
		command = command,
		flags = net_get_u16(data, 18),
		entity = net_get_u32(data, 20),
		x = transmute(i32)net_get_u32(data, 24),
		y = transmute(i32)net_get_u32(data, 28),
		argument = net_get_u32(data, 32),
		action_count = data[36],
	}
	if packet.action_count>NET_MAX_ACTIONS || packet.action_count>0 && packet.kind!=.Command {return packet,false}
	for index in 0..<int(packet.action_count) {
		at:=NET_PACKET_HEADER_SIZE+index*NET_ACTION_SIZE
		command:=Net_Command_Kind(data[at])
		if command < .Move || command > .Wall_Approach {return packet,false}
		packet.actions[index]=Net_Action{
			command=command,
			flags=net_get_u16(data,at+2),
			entity=net_get_u32(data,at+4),
			x=transmute(i32)net_get_u32(data,at+8),
			y=transmute(i32)net_get_u32(data,at+12),
			argument=net_get_u32(data,at+16),
		}
	}
	if packet.action_count>0 {
		first:=packet.actions[0]
		packet.command,packet.flags,packet.entity=first.command,first.flags,first.entity
		packet.x,packet.y,packet.argument=first.x,first.y,first.argument
	}
	copy(packet.payload[:],data[NET_PAYLOAD_OFFSET:])
	return packet, true
}

// TCP is a byte stream, so these helpers handle partial reads/writes and keep
// message boundaries independent from operating-system packet boundaries.
net_send_packet :: proc(socket: net.TCP_Socket, packet: Net_Packet) -> bool {
	bytes, ok := net_encode_packet(packet)
	if !ok { return false }
	sent := 0
	for sent < len(bytes) {
		count, err := net.send_tcp(socket, bytes[sent:])
		if err != nil || count <= 0 { return false }
		sent += count
	}
	return true
}

net_receive_packet :: proc(socket: net.TCP_Socket) -> (packet: Net_Packet, ok: bool) {
	bytes: [NET_PACKET_SIZE]u8
	received := 0
	// Reject an incompatible peer from its prefix before waiting for the
	// remainder of a differently sized packet from an older protocol.
	for received<6 {
		count,err:=net.recv_tcp(socket,bytes[received:6])
		if err!=nil || count<=0 {return packet,false}
		received+=count
	}
	if net_get_u32(bytes[:],0)!=NET_PACKET_MAGIC || net_get_u16(bytes[:],4)!=NET_PROTOCOL_VERSION {return packet,false}
	for received < len(bytes) {
		count, err := net.recv_tcp(socket, bytes[received:])
		if err != nil || count <= 0 { return packet, false }
		received += count
	}
	return net_decode_packet(bytes[:])
}

net_unit_index :: proc(entity_id: u32) -> int {
	if entity_id==0 { return -1 }
	for unit,index in units { if unit.entity_id==entity_id { return index } }
	return -1
}

net_building_index :: proc(entity_id: u32) -> int {
	if entity_id==0 { return -1 }
	for building,index in buildings { if building.entity_id==entity_id { return index } }
	return -1
}

net_mine_index :: proc(entity_id: u32) -> int {
	if entity_id==0 { return -1 }
	for mine,index in mines { if mine.entity_id==entity_id { return index } }
	return -1
}

net_selected_orders :: proc(wx,wy: f32) -> [dynamic]Net_Packet {
	orders:=make([dynamic]Net_Packet,0,context.temp_allocator)
	if !network_active { return orders }
	if spell_mode!="" || build_mode!="" || worker_mode!="" && worker_mode!="harvest" && worker_mode!="repair" {
		message("This command is not synchronized in multiplayer yet")
		return orders
	}
	if attack_command && !network_cell_visible(local_player_team,wx,wy) {message("Choose a visible enemy to attack");return orders}
	clicked_target:=native_click_hit_test(wx,wy)
	click_point:=[2]int{clamp(int(wx),0,MAP_W-1),clamp(int(wy),0,MAP_H-1)}
	coordinate_target:=click_point
	wall_click:=wall_health[coordinate_target.y*MAP_W+coordinate_target.x]>0 && (!net_session_active || net_enemy_wall(local_player_team,native_cell(coordinate_target)))
	if clicked_target.kind==.Unit && clicked_target.index>=0 && clicked_target.index<len(units) {
		coordinate_target=unit_ground_point(units[clicked_target.index])
	} else if clicked_target.kind==.Building && clicked_target.index>=0 && clicked_target.index<len(buildings) {
		coordinate_target={int(buildings[clicked_target.index].x),int(buildings[clicked_target.index].y)}
	} else if clicked_target.kind==.Mine && clicked_target.index>=0 && clicked_target.index<len(mines) {
		coordinate_target={int(mines[clicked_target.index].x),int(mines[clicked_target.index].y)}
	}
	selected_order:=native_selected_unit_order()
	group_targets:=make([dynamic]Native_Group_Move_Target,0,0,context.temp_allocator)
	if clicked_target.kind==.None {group_targets=native_group_coordinate_targets(selected_order[:],coordinate_target)}
	command:=Net_Command_Kind.Move
	if worker_mode=="harvest" { command=.Harvest }
	if worker_mode=="repair" { command=.Repair }
	target_id:u32=0
	flags:u16=0
	if worker_mode=="repair" {
		if clicked_target.kind==.Building {
			target:=buildings[clicked_target.index]
			if target.team==local_player_team && target.health>0 && (target.constructing || target.health<target.max_health) {
				target_id=target.entity_id
				flags=NET_TARGET_IS_BUILDING
			}
		}
		if target_id==0 {message("Choose a friendly building to repair");return orders}
	}
	if attack_command {
		command=.Attack
		#partial switch clicked_target.kind {
		case .Unit:
			target:=units[clicked_target.index]
			if native_unit_alive(target) && hostile(target.team) && target.invisible_seconds<=0 && network_cell_visible(local_player_team,target.x,target.y) {target_id=target.entity_id}
		case .Building:
			target:=buildings[clicked_target.index]
			if target.health>0 && hostile(target.team) {target_id=target.entity_id;flags=NET_TARGET_IS_BUILDING}
		case:
		}
		if target_id==0 {
			// The native offline dispatcher routes an attack-mode wall click to
			// wall approach; the wall becomes the attack target after arrival.
			if wall_click {command=.Wall_Approach
			} else {message("Choose a visible enemy to attack");return orders}
		}
	} else if worker_mode=="" && !move_command && network_cell_visible(local_player_team,wx,wy) {
		// Ordinary right-click attacks a visible enemy and otherwise moves.
		#partial switch clicked_target.kind {
		case .Unit:
			target:=units[clicked_target.index]
			if native_unit_alive(target) && hostile(target.team) && target.invisible_seconds<=0 && network_cell_visible(local_player_team,target.x,target.y) {command,target_id=.Attack,target.entity_id}
		case .Building:
			target:=buildings[clicked_target.index]
			if target.health>0 && hostile(target.team) {command,target_id,flags=.Attack,target.entity_id,NET_TARGET_IS_BUILDING}
		case:
		}
	}
	if wall_click && !move_command && worker_mode=="" && network_cell_visible(local_player_team,wx,wy) {
		command=.Wall_Approach
		target_id=0
		flags=0
	}
	for index in selected_order {
		unit:=units[index]
		if clicked_target.kind==.Unit && clicked_target.index==index {continue}
		if !friendly(unit.team) || !native_unit_alive(unit) || !unit_accepts_orders(unit) { continue }
		can_move:=native_unit_has_action_callback(unit,0x004ecaa0)
		can_harvest:=native_unit_has_action_callback(unit,0x004eca00)
		can_return:=native_unit_has_action_callback(unit,0x004ecc20)
		can_repair:=native_unit_has_action_callback(unit,0x004ecbe0)
		can_attack:=native_unit_has_action_callback(unit,0x004ec860)
		if worker_mode=="harvest" && !can_harvest || worker_mode=="repair" && !can_repair {continue}
		unit_command:=command
		unit_target_id:=target_id
		unit_flags:=flags
		if (unit_command==.Attack || unit_command==.Wall_Approach) && !can_attack {
			unit_command=.Move
			unit_target_id=0
			unit_flags=0
		}
		worker_mine_index:=-1
		if can_harvest || can_return {
			if clicked_target.kind==.Mine && native_mine_alive(mines[clicked_target.index]) {
				worker_mine_index=clicked_target.index
			} else if clicked_target.kind==.None && native_player_control(unit.team)==0 {
				worker_mine_index=native_ground_mine_at(click_point.x,click_point.y)
			}
		}
		if worker_mode=="harvest" {
			if worker_mine_index>=0 {unit_target_id=mines[worker_mine_index].entity_id
			} else if is_tree_tile(click_point.x,click_point.y) {unit_target_id=0
			} else {message("Choose a forest or gold mine");return orders}
		}
		generic_worker_dispatch:=is_worker(unit) && worker_mode=="" && !move_command && !attack_command
		if generic_worker_dispatch && can_harvest && unit.carried_gold==0 && unit.carried_wood==0 {
			if worker_mine_index>=0 {unit_command,unit_target_id,unit_flags=.Harvest,mines[worker_mine_index].entity_id,0
			} else if is_tree_tile(click_point.x,click_point.y) {unit_command,unit_target_id,unit_flags=.Harvest,0,0}
		}
		cargo_dispatch:=generic_worker_dispatch && can_return && (unit.carried_gold>0 || unit.carried_wood>0)
		if cargo_dispatch {
			depot_click:=false
			if depot:=native_receiving_building(unit.team);depot>=0 {depot_click=clicked_target.kind==.Building && clicked_target.index==depot}
			if depot_click {
				unit_command,unit_target_id,unit_flags=.Return_Goods,0,0
			} else if worker_mine_index>=0 {
				if unit.carried_wood>0 && can_harvest {unit_command,unit_target_id,unit_flags=.Harvest,mines[worker_mine_index].entity_id,0
				} else {unit_command,unit_target_id,unit_flags=.Return_Goods,0,0}
			} else if is_tree_tile(click_point.x,click_point.y) {
				if unit.carried_gold>0 && can_harvest {unit_command,unit_target_id,unit_flags=.Harvest,0,0
				} else {unit_command,unit_target_id,unit_flags=.Return_Goods,0,0}
			}
		}
		if worker_mode=="" && !move_command && unit_command==.Move && can_repair {
			if clicked_target.kind==.Building {
				target:=buildings[clicked_target.index]
				if target.team==local_player_team && target.health>0 && (target.constructing || target.health<target.max_health) {unit_command,unit_target_id,unit_flags=.Repair,target.entity_id,NET_TARGET_IS_BUILDING}
			}
		}
		if unit_command==.Harvest && unit_target_id==0 && !is_tree_tile(click_point.x,click_point.y) {
			message("Choose a forest or gold mine");return orders
		} else if unit_command==.Harvest && !is_tree_tile(click_point.x,click_point.y) {
			mine_index:=net_mine_index(unit_target_id)
			if mine_index<0 || !native_mine_alive(mines[mine_index]) {message("Choose a forest or gold mine");return orders}
		}
		if unit_command==.Move && !can_move {continue}
		order_target:=click_point
		if unit_command==.Move {order_target=native_group_coordinate_target(group_targets[:],index,coordinate_target)
		} else if unit_command==.Wall_Approach {order_target=coordinate_target}
		if unit_command==.Harvest && unit_target_id==0 && worker_mode=="harvest" {
			order_target=native_group_coordinate_target(group_targets[:],index,coordinate_target)
			unit_flags=NET_FOREST_GROUP_TARGET;unit_target_id=u32(native_cell(click_point))
		}
		append(&orders,Net_Packet{kind=.Command,player=local_player_team,command=unit_command,entity=unit.entity_id,x=i32(order_target.x),y=i32(order_target.y),argument=unit_target_id,flags=unit_flags})
	}
	return orders
}

net_spell_order_for_mode :: proc(kind: int,mode: string) -> u8 {
	switch mode {
	case "heal": return 17
	case "vision": return 18
	case "invisible": return 19
	case "raise": return 20
	case "shield": return 21
	case "elemental": return 22 if kind==10 else 23
	case "summon": return 25 if kind==10 else 24
	case "rain": return 26 if kind==10 else 27
	}
	return 0
}

net_spell_feature :: proc(order: u8) -> int {
	switch order {
	case 17,20: return 15
	case 18: return 16
	case 19,21: return 17
	case 22,23: return 20
	case 24,25: return 18
	case 26,27: return 19
	}
	return -1
}

net_spell_upgrade_slot :: proc(order: u8) -> int {
	switch order {
	case 17,20: return 6
	case 18: return 7
	case 19,21: return 8
	case 22,23: return 5
	case 24,25: return 3
	case 26,27: return 4
	}
	return -1
}

net_spell_has_entity_target :: proc(order: u8) -> bool {
	return order==17 || order==19 || order==21
}

net_selected_spell_orders :: proc(wx,wy: f32,requested_order: u8=0,caster_entity: u32=0) -> (orders: [dynamic]Net_Packet, accepted: bool) {
	orders=make([dynamic]Net_Packet,0,context.temp_allocator)
	if !network_active {return}
	target:=Native_Click_Target{}
	if requested_order==0 && spell_mode!="" && (spell_mode=="heal" || spell_mode=="invisible" || spell_mode=="shield") {
		target=native_click_hit_test(wx,wy)
	}
	target_error_reported:=false
	for index in native_selected_unit_order() {
		unit:=units[index]
		if caster_entity!=0 && unit.entity_id!=caster_entity {continue}
		if !friendly(unit.team) || !native_unit_alive(unit) {continue}
		if requested_order==0 && !unit_accepts_orders(unit) || requested_order!=0 && unit_is_contained(unit) {continue}
		order:=requested_order
		if order==0 {order=net_spell_order_for_mode(int(unit.kind),spell_mode)}
		if !native_ai_spell_order_valid(int(unit.kind),order) {continue}
		feature:=net_spell_feature(order)
		slot:=net_spell_upgrade_slot(order)
		if feature<0 || slot<0 || !feature_allowed(feature) || current_scenario.upgrades[slot][unit.team]==0 || int(unit.mana)<native_spell_command_cost(order) {continue}
		point:=[2]int{clamp(int(wx),0,MAP_W-1),clamp(int(wy),0,MAP_H-1)}
		target_id:u32=0
		if net_spell_has_entity_target(order) {
			target_valid:=true
			switch target.kind {
			case .Unit:
				clicked:=units[target.index]
				if !native_unit_alive(clicked) || clicked.invisible_seconds>0 {target_valid=false
				} else {target_id=clicked.entity_id;point=unit_ground_point(clicked)}
			case .Building:
				clicked:=buildings[target.index]
				if order!=17 || clicked.health<=0 {
					target_valid=false
					if order!=17 && !target_error_reported {message(custom_ui_label("error_cannot_cast_buildings","This spell cannot target buildings"));target_error_reported=true}
				} else {target_id=clicked.entity_id;point={int(clicked.x),int(clicked.y)}}
			case .Mine:
				clicked:=mines[target.index]
				if order!=17 || !native_mine_alive(clicked) {
					target_valid=false
					if order!=17 && !target_error_reported {message(custom_ui_label("error_cannot_cast_buildings","This spell cannot target buildings"));target_error_reported=true}
				} else {target_id=clicked.entity_id;point={int(clicked.x),int(clicked.y)}}
			case .None:
				target_valid=false
			}
			if !target_valid {
				append(&orders,Net_Packet{kind=.Command,player=unit.team,command=.Stop,flags=NET_REPLACE_ORDER,entity=unit.entity_id})
				continue
			}
		}
		append(&orders,Net_Packet{kind=.Command,player=unit.team,command=.Cast_Spell,flags=u16(order),entity=unit.entity_id,x=i32(point.x),y=i32(point.y),argument=target_id})
		accepted=true
	if requested_order!=0 {break}
	}
	return orders,accepted
}

net_selected_build_order :: proc(wx,wy: f32) -> [dynamic]Net_Packet {
	orders:=make([dynamic]Net_Packet,0,context.temp_allocator)
	if !network_active || wx<0 || wy<0 || wx>=f32(MAP_W) || wy>=f32(MAP_H) {return orders}
	if build_mode=="road" || build_mode=="wall" {
		_,_,_,building_index:=native_command_actor()
		if building_index<0 {message("Select your Town Hall to construct roads and walls");return orders}
		kind:=int(NET_BUILD_ROAD) if build_mode=="road" else int(NET_BUILD_WALL)
		building:=buildings[building_index]
		packet:=Net_Packet{kind=.Command,player=local_player_team,command=.Build,flags=NET_ACTOR_IS_BUILDING,entity=building.entity_id,x=i32(wx),y=i32(wy),argument=u32(kind)}
		if net_command_valid(packet) {append(&orders,packet)} else {message("The selected Town Hall cannot start construction here")}
		return orders
	}
	worker_index:=-1
	for index in native_selected_unit_order() {unit:=units[index];if friendly(unit.team) && native_unit_alive(unit) && is_worker(unit) {worker_index=index;break}}
	if worker_index<0 {message("Select a worker to construct");return orders}
	kind:=native_build_kind
	if kind<32 || kind>49 {kind=building_kind_for_mode(build_mode)}
	if kind<0 {return orders}
	append(&orders,Net_Packet{kind=.Command,player=local_player_team,command=.Build,entity=units[worker_index].entity_id,x=i32(wx),y=i32(wy),argument=u32(kind)})
	return orders
}

net_submit_selected_train :: proc(kind: int) {
	if !network_active {return}
	for building,index in buildings {
		if !building.selected || !friendly(building.team) {continue}
		packet:=Net_Packet{kind=.Command,player=local_player_team,command=.Train,flags=NET_ACTOR_IS_BUILDING,entity=building.entity_id,argument=u32(kind)}
		if network_training_valid(local_player_team,index,kind) {if net_submit_local(packet) {native_scenario_message(33)}
		} else {message("The selected building cannot train that unit")}
		return
	}
	message("Select a production building")
}

net_submit_selected_building_command :: proc(command: Net_Command_Kind, argument: u32 = 0) {
	for building in buildings {
		if !building.selected || !friendly(building.team) {continue}
		packet:=Net_Packet{kind=.Command,player=local_player_team,command=command,flags=NET_ACTOR_IS_BUILDING,entity=building.entity_id,argument=argument}
		if net_command_valid(packet) {_ = net_submit_local(packet)} else {message("The selected building cannot perform that command")}
		return
	}
	message("Select a building")
}

// Applies the first command classes needed for a shared match. `entity` is
// the issuing unit ID; Attack uses `argument` as the target ID and sets
// NET_TARGET_IS_BUILDING when that ID names a building.
net_apply_command :: proc(packet: Net_Packet) -> bool {
	if !network_active || !net_command_valid(packet) { return false }
	if packet.command==.Train {
		building_index:=net_building_index(packet.entity)
		return network_queue_training(packet.player,building_index,int(packet.argument))
	}
	if packet.flags==NET_ACTOR_IS_BUILDING {
		index:=net_building_index(packet.entity)
		b:=&buildings[index]
		#partial switch packet.command {
		case .Research: return network_queue_research(packet.player,index,int(packet.argument))
		case .Build: return network_place_townhall_connection(packet.player,index,int(packet.x),int(packet.y),int(packet.argument))
		case .Cancel_Research: native_cancel_research(b)
		case .Cancel_Training: native_cancel_training(b)
		case .Cancel_Wall: b.wall_construction.cancel_requested=true
		case .Cancel_Construction:
			for &worker in units {if worker.construction_target==index {stop_unit(&worker)}}
			g,w,_,_:=building_cost(b.kind)
			team_gold[packet.player]+=g*3/4;team_wood[packet.player]+=w*3/4
			b.health=0;world_revision+=1;begin_native_building_death(index)
		case: return false
		}
		return true
	}
	unit_index:=net_unit_index(packet.entity)
	unit:=&units[unit_index]
	if unit.wall_construction.counter.active && packet.command==.Stop {unit.wall_construction.cancel_requested=true;return true}
	if !unit_accepts_orders(unit^) {return true}
	#partial switch packet.command {
	case .Stop:
		stop_unit(unit,packet.flags==NET_REPLACE_ORDER)
	case .Cast_Spell:
		order:=u8(packet.flags)
		native_queue_spell(unit,order,{int(packet.x),int(packet.y)},packet.argument)
	case .Wall_Approach:
		native_set_wall_approach(unit,{int(packet.x),int(packet.y)})
	case .Move:
		if packet.x<0 || packet.y<0 || packet.x>=i32(MAP_W) || packet.y>=i32(MAP_H) { return false }
		refresh_navigation()
		stop_unit(unit,true)
		native_set_coordinate_move(unit,{int(packet.x),int(packet.y)})
		native_group_order_queued(unit)
	case .Harvest:
		if packet.flags==NET_FOREST_GROUP_TARGET || packet.argument==0 {
			native_queue_worker_harvest(unit,int(packet.y)*MAP_W+int(packet.x),-1)
		} else {
			mine_index:=net_mine_index(packet.argument)
			assert(mine_index>=0)
			native_queue_worker_harvest(unit,-1,mine_index)
		}
	case .Repair:
		target_index:=net_building_index(packet.argument)
		assert(target_index>=0)
		native_queue_worker_repair(unit,target_index)
	case .Return_Goods:
		native_queue_worker_return(unit)
	case .Build:
		return network_place_structure(packet.player,unit_index,int(packet.x),int(packet.y),int(packet.argument))
	case .Attack:
		if packet.flags&NET_TARGET_IS_BUILDING!=0 {
			target_index:=net_building_index(packet.argument)
			if target_index<0 || buildings[target_index].health<=0 || int(buildings[target_index].team)>=native_playable_owners() || net_teams_allied(buildings[target_index].team,packet.player) { return false }
			native_queue_entity_attack(unit,-1,target_index)
		} else {
			target_index:=net_unit_index(packet.argument)
			if target_index<0 || !native_unit_alive(units[target_index]) || int(units[target_index].team)>=native_playable_owners() || net_teams_allied(units[target_index].team,packet.player) { return false }
			native_queue_entity_attack(unit,target_index,-1)
		}
		native_group_order_queued(unit)
	case:
		return false
	}
	return true
}
