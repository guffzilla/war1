package warcraft2

import "core:testing"

@(test)
group_move_uses_one_requested_point_and_keeps_foreign_units_unchanged :: proc(t:^testing.T) {
    m:=point_test_match();defer transport_test_destroy(&m)
    for i in 0..<9 {
        m.world.units[i]={kind=2,owner=0,x=u16(4+i%3*2),y=u16(4+i/3*2)}
        m.motions[i]={x=i16(m.world.units[i].x*32+16),y=i16(m.world.units[i].y*32+16)}
        m.alive[i]=true;m.selected_flags[i]=true
    }
    m.world.units[9]={kind=2,owner=1,x=3,y=3};m.alive[9]=true;m.selected_flags[9]=true
    issued:=hud_target_selection(&m.world,&m.assets,m.alive,m.selected_flags,m.motions,m.orders,m.attacks,m.build_orders,m.harvest_orders,m.capture_targets,0,24,12,-1,.MOVE,-1,-1)
    testing.expect(t,issued==9 && !m.orders[9].active)
    for i in 0..<9 {
        testing.expect(t,m.orders[i].active && m.orders[i].native_point && m.orders[i].native_goal_x==24 && m.orders[i].native_goal_y==12,"A group Move must not invent a separate grid destination for each unit")
    }
    // A unit that has arrived occupies the goal. A following unit must choose
    // another waypoint or stop; it cannot enter the occupied surface cell.
    m.motions[0].x=24*32+16;m.motions[0].y=12*32+16;move_order_clear(&m.orders[0])
    m.motions[1].x=23*32+16;m.motions[1].y=12*32+16
    admitted:=match_point_prepare_motion(&m,1)
    if admitted && len(m.orders[1].path)>0 {testing.expect(t,m.orders[1].path[0]!=(Move_Point{24,12}))}
}
