package warcraft2

finish_ground_step :: proc(m: ^Native_Motion) {
    m.x, m.y = m.ground_x*32+16, m.ground_y*32+16
    m.ground_step = false
    m.ground_x, m.ground_y = 0, 0
}

ground_step_valid :: proc(m: Native_Motion, width, height: int) -> bool {
    if !m.ground_step {return m.ground_x==0 && m.ground_y==0}
    if m.state!=3 || m.wait==0 || m.direction>=8 || m.tanker_active || m.mine_entry_stage!=0 {return false}
    if m.ground_x<0 || m.ground_y<0 || int(m.ground_x)>=width || int(m.ground_y)>=height {return false}
    dx,dy := int(m.ground_x)*32+16-int(m.x), int(m.ground_y)*32+16-int(m.y)
    vx,vy := int(MOTION_DX[m.direction]),int(MOTION_DY[m.direction])
    return dx==vx*max(abs(dx),abs(dy)) && dy==vy*max(abs(dx),abs(dy)) && max(abs(dx),abs(dy))<=32
}

// Order 3 commits at an animation checkpoint. 004d9bb0 transfers SQM
// occupancy before the walking script displaces the sprite.
match_tick_ground_move :: proc(m: ^Match_State, index: int) -> bool {
    motion, order := &m.motions[index], &m.orders[index]
    unit := m.world.units[index]
    moving := order.active && order.native_point && order.native_order==3 && order.native_target==0
    if !motion.ground_step {
        if !moving || int(unit.kind)>=len(m.assets.rules) || m.assets.rules[unit.kind].movement_class!=0 {return false}
        w,h := unit_footprint(&m.assets,unit.kind)
        x,y := motion_tile_anchor(motion^,unit,&m.assets)
        // Legacy saves can be halfway through a sprite-driven waypoint.
        if w!=1 || h!=1 || int(motion.x)!=x*32+16 || int(motion.y)!=y*32+16 || motion.wait==0 || int(motion.pc)>=len(m.assets.script) {return false}
    }
    result := match_navigation_script_tick(m,index)
    if !result.valid {
        if motion.ground_step {finish_ground_step(motion)}
        move_order_clear(order)
        _=native_motion_start(m.assets.script,motion,unit.kind,2)
        return true
    }
    if !result.checkpoint {return true}
    if motion.ground_step {finish_ground_step(motion)}
    if !moving || order.native_pending || order.native_stop {
        if moving && order.native_stop {move_order_clear(order)} else if moving {order.native_pending=false}
        _=native_motion_start(m.assets.script,motion,unit.kind,2)
        motion.wait=3
        return true
    }
    if order.next>=len(order.path) {
        policy:=match_waypoint_policy(m,index,4)
        navigation,status:=match_waypoint_flags(m)
        defer {delete(navigation);delete(status)}
        player_point_refill(&m.world,&m.assets,m.motions,m.alive,index,order,policy,navigation,status)
        if len(order.path)==0 {
            move_order_clear(order)
            _=native_motion_start(m.assets.script,motion,unit.kind,2)
            motion.wait=3
            return true
        }
    }
    point:=order.path[order.next]
    if !transport_cell_clear(m,index,int(point.x),int(point.y)) {
        retry:=native_transport_blocked_retry(order.native_failures,transport_wait_for_moving_ally(m,index,int(point.x),int(point.y)))
        order.native_failures,order.native_stop=retry.failures,retry.stop
        if retry.invalidate || retry.stop {delete(order.path);order.path=nil;order.next=0}
        _=native_motion_start(m.assets.script,motion,unit.kind,2)
        motion.wait=retry.wait
        return true
    }
    x,y:=motion_tile_anchor(motion^,unit,&m.assets)
    motion.direction=motion_facing_toward(int(point.x)-x,int(point.y)-y)
    motion.ground_step=true
    motion.ground_x,motion.ground_y=point.x,point.y
    m.world.units[index].x,m.world.units[index].y=u16(point.x),u16(point.y)
    order.next+=1
    if motion.state!=3 {
        _=native_motion_start(m.assets.script,motion,unit.kind,3)
        _=match_navigation_script_tick(m,index)
    }
    return true
}
