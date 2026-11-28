package warcraft2

game_save_transport_valid :: proc(save:^Game_Save) -> bool {
 if len(save.transport)==0 {return save.version<10}
 n:=len(save.world.units)
 seen:=make([]bool,n,context.temp_allocator)
 for state,carrier in save.transport {
  if state.action>.UNLOAD || state.target>u32(n) {return false}
  if state.action==.BOARD {
   if state.target==0 || int(state.target)-1==carrier || !save.alive[carrier] {return false}
   ship:=save.world.units[int(state.target)-1]
   if !transport_kind(ship.kind) || ship.owner!=save.world.units[carrier].owner {return false}
  }
  if (state.action==.DOCK || state.action==.UNLOAD) && !transport_kind(save.world.units[carrier].kind) {return false}
  if (state.action==.DOCK || state.action==.UNLOAD) && (state.goal_x<0 || state.goal_y<0 || int(state.goal_x)>=save.world.width || int(state.goal_y)>=save.world.height) {return false}
  if state.native_order!=0 && state.native_order!=2 && state.native_order!=3 && state.native_order!=6 && state.native_order!=29 && state.native_order!=30 && state.native_order!=31 && state.native_order!=32 && state.native_order!=34 && state.native_order!=36 {return false}
  if state.departing && (save.version<11 || state.native_order!=31 || state.action!=.DOCK && state.action!=.UNLOAD) {return false}
  if state.route_step>2 || state.route_step!=0 && (save.version<13 || state.action!=.DOCK && state.action!=.UNLOAD || !save.alive[carrier] || len(save.orders[carrier].path)>NATIVE_WAYPOINT_CAPACITY) {return false}
  if state.route_step>0 {
   for point,i in save.orders[carrier].path {
    if point.x<0 || point.y<0 || int(point.x)>=save.world.width || int(point.y)>=save.world.height {return false}
    if i>0 {
     previous:=save.orders[carrier].path[i-1]
     if max(abs(int(point.x)-int(previous.x)),abs(int(point.y)-int(previous.y)))!=int(state.route_step) {return false}
    }
   }
  }
  if state.route_failures>14 || state.route_wait>15 {return false}
  if state.route_failures!=0 && (save.version<12 || !transport_kind(save.world.units[carrier].kind) || !save.alive[carrier] || state.action==.BOARD) {return false}
  if state.route_pending || state.route_stop || state.route_wait!=0 {
   if save.version<12 || state.action!=.DOCK && state.action!=.UNLOAD || !save.alive[carrier] {return false}
  }
  if state.route_stop && (state.route_wait==0 || state.route_pending || state.route_failures!=0 || save.orders[carrier].active) {return false}
  if state.route_pending && save.orders[carrier].active {return false}
  for id in state.cargo {
   if id==0 {continue}
   if id>u32(n) || int(id)-1==carrier || !transport_kind(save.world.units[carrier].kind) {return false}
   passenger:=int(id)-1
   if seen[passenger] || save.alive[passenger] || save.hit_points[passenger]<=0 || save.passenger_carriers[passenger]!=carrier || save.world.units[passenger].owner!=save.world.units[carrier].owner || transport_kind(save.world.units[passenger].kind) {return false}
   seen[passenger]=true
   if save.transport[passenger].action!=.NONE || save.transport[passenger].native_order!=36 {return false}
  }
  if state.action==.UNLOAD && state.target!=0 {
   found:=false;for id in state.cargo {if id==state.target {found=true}}
   if !found {return false}
  }
 }
 if save.version<10 {return true}
 for carrier,passenger in save.passenger_carriers {
  if carrier<0 {if carrier!=CAMPAIGN_TRANSPORT_TASK_IDLE {return false};continue}
  if carrier>=n || carrier==passenger {return false}
  if !seen[passenger] {
   // Existing Human-10 saves retain their campaign rescue representation.
   // They cannot manufacture generic owned cargo outside a manifest.
   unit:=save.world.units[passenger]
   if !campaign_objective_is_human10_transport(save.campaign_kind,save.campaign_mission) || !campaign_human10_traitor_target(unit) || save.alive[passenger] || !transport_kind(save.world.units[carrier].kind) {return false}
  }
 }
 return true
}
