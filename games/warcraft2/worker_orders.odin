package warcraft2

// The gateway supplies slot; clients cannot choose another issuer. Validate
// every entity/target against current authoritative state before changing it.
worker_apply_order :: proc(state: ^Worker_State,order: Worker_Order) -> bool {
 accepted:=worker_apply_order_inner(state,order)
 if accepted && order.command!=18 && order.command!=19 {
  match_lumber_reconcile(&state.match)
  index:=int(order.entity)-1
  if !(order.command==1 && transport_kind(state.match.world.units[index].kind)) {match_transport_clear_intention(&state.match,index)}
 }
 return accepted
}

worker_apply_order_inner :: proc(state: ^Worker_State,order: Worker_Order) -> bool {
    m:=&state.match
    if order.slot>=8 || !state.players[order.slot].occupied || order.command!=9 && order.flags!=0 || order.entity==0 || int(order.entity)>len(m.world.units) {return false}
    index:=int(order.entity)-1
    unit:=m.world.units[index]
    if !m.alive[index] || m.motions[index].mine_entry_stage!=0 || unit.owner!=order.slot || int(unit.kind)>=len(m.assets.rules) {return false}
    x,y:=int(order.x),int(order.y)
    target:=int(order.argument)-1
    in_map:=x>=0 && y>=0 && x<m.world.width && y<m.world.height
    target_visible:=worker_entity_visible(state,order.slot,target)
    mobile:=m.assets.rules[unit.kind].flags&0x20==0
    switch order.command {
    case 1: // Move, tile coordinates.
        if !mobile || !in_map || m.construction[index].active && !m.construction[index].complete {return false}
        if transport_kind(unit.kind) {return match_start_transport_move(m,index,x,y)}
        route,reachable:=player_point_move_route(&m.world,&m.assets,m.motions,m.alive,index,x,y)
        if !reachable {move_order_clear(&route);return false}
        move_order_clear(&m.orders[index]);m.orders[index]=route
        m.attacks[index]={};m.build_orders[index]={};worker_harvest_cancel(&m.harvest_orders[index])
        return true
    case 2: // Attack a visible entity, or attack-move with argument zero.
        if order.argument==0 {
            if !mobile || !in_map || m.construction[index].active && !m.construction[index].complete {return false}
            return start_attack_coordinate(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,index,x,y)
        }
        if !target_visible || target==index || m.assets.rules[unit.kind].basic_damage+m.assets.rules[unit.kind].piercing_damage<=0 {return false}
        owner:=m.world.units[target].owner
        if owner==unit.owner || owner<8 && state.players[owner].occupied && state.players[owner].team==state.players[unit.owner].team {return false}
        if mobile {
            route,reachable:=plan_attack_approach(&m.world,&m.assets,m.motions,m.alive,index,target)
            if !reachable && !unit_in_ground_target_attack_range(&m.world,&m.assets,unit,m.motions[index],m.world.units[target],m.motions[target]) {move_order_clear(&route);return false}
            move_order_clear(&m.orders[index]);m.orders[index]=route
        }
        tx,ty:=motion_tile_anchor(m.motions[target],m.world.units[target],&m.assets)
        m.attacks[index]={target=target,active=true,target_x=i16(tx),target_y=i16(ty)}
        m.build_orders[index]={};worker_harvest_cancel(&m.harvest_orders[index])
        return true
    case 3: // Stop; production cancellation has separate resource semantics.
        if !mobile {return false}
        queued_tanker_stop:=tanker_queue_stop(&m.world,&m.assets,m.motions,m.orders,index)
        queued_repair_stop:=native_repair_queue_stop(&m.harvest_orders[index])
        move_order_clear(&m.orders[index]);m.attacks[index]={};m.build_orders[index]={}
        if !queued_repair_stop {worker_harvest_cancel(&m.harvest_orders[index])}
        if !queued_tanker_stop && !queued_repair_stop && !m.motions[index].ground_step {_=native_motion_start(m.assets.script,&m.motions[index],unit.kind,2)}
        return true
    case 4: // Harvest; never probe hidden targets or unseen forest cells.
        if target_visible {
            if m.world.units[target].kind==92 {return start_gold_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.gold_mine_stock,m.orders,m.attacks,m.build_orders,m.harvest_orders,index,target)}
            if oil_platform_kind(m.world.units[target].kind) {return start_oil_harvest_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,index,target)}
        }
        if order.argument==0 && in_map && fog_tile_visible(&state.fog[order.slot],x,y) && m.tree_table_ok {
            return start_lumber_harvest_order(&m.world,m.tree_table,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,index,x,y)
        }
    case 5:
        if !target_visible {return false}
        return start_worker_repair(&m.world,&m.assets,m.motions,m.alive,m.hit_points,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,index,target)
    case 6: // Build; argument is the native building kind.
        if !worker_kind(unit.kind) && !oil_tanker_kind(unit.kind) || !in_map || order.argument>=u32(len(m.assets.rules)) {return false}
        kind:=u8(order.argument)
        build_context:=hud_build_context(&m.world,m.alive,m.construction,int(order.slot),true)
        enabled:=false
        for page in 1..=2 {for slot in 0..<8 {
            item,_,valid:=hud_build_item(unit.kind,page,slot)
            if valid && item==kind {_,available:=hud_build_state(build_context,page,slot);enabled=enabled || available}
        }}
        if !enabled || !native_player_can_afford(m.world.player_resources[order.slot],m.assets.rules[kind]) {return false}
        w,h:=unit_footprint(&m.assets,kind)
        for fy in y..<y+h {for fx in x..<x+w {if !fog_tile_explored(&state.fog[order.slot],fx,fy) {return false}}}
        if !start_build_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,index,kind,x,y) {return false}
        worker_harvest_cancel(&m.harvest_orders[index]);return true
    case 7,8: // Train/research: require an actual, currently enabled card item.
        card:=hud_building_card(&m.world,&m.assets,m.alive,m.construction,m.training_orders,m.research_orders,index)
        for command,slot in card.commands {
            if !card.present[slot] || u32(command.item)!=order.argument {continue}
            if order.command==7 && command.action!=.TRAIN || order.command==8 && command.action!=.RESEARCH {continue}
            return building_command_start(&m.world,&m.assets,m.alive,m.construction,m.training_orders,m.research_orders,index,int(order.slot),slot,native_food_for_match(m,int(order.slot)))
        }
    case 9:
        if order.flags==0 || order.flags>u16(Spell_Target_Mode.DEATH_AND_DECAY) {return false}
        return worker_cast_spell(state,index,Spell_Target_Mode(order.flags),target,x,y)
    case 10:
        return start_worker_return_cargo(&m.world,&m.assets,m.motions,m.alive,m.construction,m.orders,m.attacks,m.build_orders,m.harvest_orders,index)
    case 11:
        return match_cancel_construction(m,index,int(order.slot),true)
    case 12:
        if !m.training_orders[index].active {return false}
        return building_command_cancel(&m.world,&m.assets,m.alive,m.training_orders,m.research_orders,index,int(order.slot))
    case 15,16: // Patrol / Stand Ground, original orders 5 / 13.
        if order.argument!=0 || !mobile || m.construction[index].active && !m.construction[index].complete {return false}
        return start_tactical_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,index,x,y,.PATROL if order.command==15 else .STAND_GROUND)
    case 18: // Board an owned visible transport; the worker owns all cargo state.
        if !target_visible || order.argument==0 {return false}
        return match_start_board(m,index,target)
    case 19: // Unload All at a known coast, or one of this carrier's passengers.
        if !in_map || !transport_kind(unit.kind) {return false}
        if order.argument!=0 {return match_start_unload_current(m,index,order.argument)}
        if !fog_tile_explored(&state.fog[order.slot],x,y) {return false}
        return match_start_transport_move(m,index,x,y,true)
    case 17: // Demolish: original input 19, persistent orders 20/21.
        if !in_map || order.argument!=0 && !target_visible {return false}
        return start_demolition(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,index,target,x,y)
    case 14: // Original order 17; target is a coordinate, never a hidden entity.
        if !in_map || order.argument!=0 {return false}
        return start_ground_attack(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,index,x,y)
    case 13:
        if !m.research_orders[index].active {return false}
        return building_command_cancel(&m.world,&m.assets,m.alive,m.training_orders,m.research_orders,index,int(order.slot))
    }
    // Unsupported intentions fail explicitly; never simulate them on clients.
    return false
}
