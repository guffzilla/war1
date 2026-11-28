package warcraft2

// Retirement is the original 004ee9f0 no-exit branch. Arena's common death
// helper performs entity/counter/selection cleanup; allocator/script death
// scheduling remains separate. A contained builder has no explosion effect.
match_retire_trapped_builder :: proc(m:^Match_State,worker:int) {
 remove_dead_unit(&m.world,&m.assets,worker,m.alive,m.hit_points,m.motions,m.assets.script,m.death_effects,m.impact_effects,m.attacks,m.orders,m.projectiles,&m.selected,false)
 if worker<len(m.selected_flags) {m.selected_flags[worker]=false}
 if worker<len(m.build_orders) {m.build_orders[worker]={}}
 if worker<len(m.harvest_orders) {worker_harvest_cancel(&m.harvest_orders[worker])}
}

match_release_completed_builders_at :: proc(m:^Match_State,index:int) {
 failed:[dynamic]int;defer delete(failed)
 release_completed_builders_at(&m.assets,&m.world,m.alive,m.motions,m.orders,m.attacks,m.construction,m.build_orders,index,&failed)
 for worker in failed {match_retire_trapped_builder(m,worker)}
}

match_release_completed_builders :: proc(m:^Match_State) {
 for _,index in m.construction {match_release_completed_builders_at(m,index)}
}
