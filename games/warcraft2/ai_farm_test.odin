package warcraft2

import "core:testing"

@(test)
ai_farm_threshold_accounts_for_pending_capacity :: proc(t: ^testing.T) {
    testing.expect(t, !native_ai_farm_food_needed({used=1,capacity=5},0))
    testing.expect(t, native_ai_farm_food_needed({used=2,capacity=5},0))
    testing.expect(t, !native_ai_farm_food_needed({used=2,capacity=5},1))
    testing.expect(t, native_ai_farm_food_needed({used=6,capacity=5},1))
    testing.expect(t, !native_ai_farm_food_needed({used=200,capacity=200},0))
    testing.expect(t, !native_ai_farm_food_needed({used=200,capacity=250},0))
}

@(test)
ai_builds_farm_and_does_not_duplicate_pending_work :: proc(t: ^testing.T) {
    m := training_food_test_match(); defer transport_test_destroy(&m)
    m.world.units[9].owner = 0
    statuses: [16]u8; statuses[0] = 1
    run :: proc(m: ^Match_State, statuses: [16]u8) {
        _ = native_ai_economy_step(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.construction,m.build_orders,m.harvest_orders,m.training_orders,m.research_orders,m.gold_mine_stock,{},false,statuses,m)
    }
    run(&m,statuses)
    builder := -1
    for job, i in m.build_orders { if job.active && job.kind == 58 { testing.expect(t,builder == -1); builder = i } }
    testing.expect(t,builder >= 0,"An idle worker should be ordered to build a Farm")
    if builder < 0 { return }
    testing.expect(t,native_ai_pending_farms(&m.world,m.alive,m.construction,m.build_orders,0,58)==1)
    run(&m,statuses)
    count:=0; for job in m.build_orders { if job.active && job.kind==58 {count+=1} }
    testing.expect(t,count==1,"A pending Farm must not be ordered twice")
    m.construction[4]={active=true,complete=false}
    testing.expect(t,native_ai_pending_farms(&m.world,m.alive,m.construction,m.build_orders,0,58)==2)
    m.build_orders[builder].building=4
    testing.expect(t,native_ai_pending_farms(&m.world,m.alive,m.construction,m.build_orders,0,58)==1,"An attached worker and its Farm count once")
}

@(test)
orc_ai_orders_a_pig_farm :: proc(t: ^testing.T) {
    m:=training_food_test_match();defer transport_test_destroy(&m)
    for &unit in m.world.units {
        if unit.owner!=0 {continue}
        switch unit.kind {case 74:unit.kind=75;case 58:unit.kind=59;case 2:unit.kind=3;case 0:unit.kind=1}
    }
    m.world.units[9].owner=0
    statuses:[16]u8;statuses[0]=1
    _=native_ai_economy_step(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.construction,m.build_orders,m.harvest_orders,m.training_orders,m.research_orders,m.gold_mine_stock,{},false,statuses,&m)
    count:=0;for order in m.build_orders {if order.active && order.kind==59 {count+=1}}
    testing.expect(t,count==1,"Orc AI should order one Pig Farm")
}
