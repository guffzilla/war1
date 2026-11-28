package warcraft2
import "core:testing"

@(test)
custom_scenario_race_and_resources :: proc(t: ^testing.T) {
	seed:=u32(12345)
	testing.expect(t,custom_scenario_resolve_race(1,&seed)==0 && seed==12345)
	testing.expect(t,custom_scenario_resolve_race(2,&seed)==1 && seed==12345)
	_,override:=custom_scenario_resolve_resources(0,&seed)
	testing.expect(t,!override && seed==12345)
	for expected,i in ([3]Player_Resources{{2100,1100,1000},{5000,2000,2000},{10000,5000,5000}}) {
		actual,ok:=custom_scenario_resolve_resources(i+2,&seed)
		testing.expect(t,ok && actual==expected && seed==12345)
	}
	testing.expect(t,custom_scenario_resolve_race(0,&seed)==0)
	chosen,ok:=custom_scenario_resolve_resources(1,&seed)
	testing.expect(t,ok && chosen==(Player_Resources{10000,5000,5000}))
}

@(test)
custom_scenario_resource_broadcast :: proc(t: ^testing.T) {
	world:=Pud{}
	for &resources,slot in world.player_resources {resources={100+slot,200+slot,300+slot}}
	seed:=u32(1)
	custom_scenario_apply_resources(&world,0,false,&seed)
	testing.expect(t,world.player_resources[0]==(Player_Resources{100,200,300}) && world.player_resources[7]==(Player_Resources{107,207,307}))
	custom_scenario_apply_resources(&world,0,true,&seed)
	for slot in 0..<8 {testing.expect(t,world.player_resources[slot]==(Player_Resources{2100,1100,1000}))}
	testing.expect(t,world.player_resources[8]==(Player_Resources{108,208,308}))
	world.player_resources[0]={2500,500,3000}
	custom_scenario_apply_resources(&world,0,true,&seed)
	for slot in 0..<8 {testing.expect(t,world.player_resources[slot]==(Player_Resources{2500,1100,3000}))}
	custom_scenario_apply_resources(&world,4,false,&seed)
	for slot in 0..<8 {testing.expect(t,world.player_resources[slot]==(Player_Resources{10000,5000,5000}))}
	testing.expect(t,world.player_resources[8]==(Player_Resources{108,208,308}))
}

@(test)
custom_scenario_one_worker_keeps_start_markers :: proc(t: ^testing.T) {
	world:=Pud{units=make([]Placed_Unit,6)}
	defer destroy_pud(&world)
	world.player_side[0]=0;world.player_side[1]=1
	world.units[0]={x=1,y=1,kind=94,owner=0}
	world.units[1]={x=2,y=2,kind=0,owner=0}
	world.units[2]={x=3,y=3,kind=2,owner=0}
	world.units[3]={x=7,y=7,kind=95,owner=1}
	world.units[4]={x=8,y=8,kind=1,owner=1}
	world.units[5]={x=5,y=5,kind=92,owner=15}
	statuses: [16]u8
	statuses[1]=1;statuses[15]=2
	custom_scenario_prepare_units(&world,statuses,true)
	testing.expect(t,len(world.units)==3)
	if len(world.units)==3 {
		testing.expect(t,world.units[0]==(Placed_Unit{x=1,y=1,kind=2,owner=0}))
		testing.expect(t,world.units[1]==(Placed_Unit{x=7,y=7,kind=3,owner=1}))
		testing.expect(t,world.units[2]==(Placed_Unit{x=5,y=5,kind=92,owner=15}))
	}
}

@(test)
native_custom_opponent_slots :: proc(t: ^testing.T) {
	statuses: [16]u8
	for &status in statuses {status=3}
	statuses[0]=0
	for slot in 1..=5 {statuses[slot]=5}
	seed:=u32(12345)
	native_custom_assign_ai_slots(&statuses,2,true,&seed)
	// Direct 004d60e0 trace: 05555533 -> 01551533, including the
	// random draw that discovers no preferred computer slots.
	testing.expect(t,statuses[1]==1 && statuses[2]==5 && statuses[3]==5 && statuses[4]==1 && statuses[5]==5 && seed==2863258516)
	for &status in statuses {status=3}
	for slot in 0..<6 {statuses[slot]=5}
	seed=12345
	setup,ok:=native_custom_player_setup(statuses,2,false,&seed)
	testing.expect(t,ok && setup.human_slot==0 && setup.statuses[1]==1 && setup.statuses[2]==1 && setup.statuses[3]==3 && setup.statuses[4]==3 && setup.statuses[5]==3 && seed==12345)
	for slot in 0..<8 {statuses[slot]=3}
	_,missing:=native_custom_player_setup(statuses,1,false,&seed)
	testing.expect(t,!missing)
}

@(test)
native_custom_start_markers_and_closed_players :: proc(t: ^testing.T) {
	w:=Pud{units=make([]Placed_Unit,5)};defer destroy_pud(&w)
	w.units[0]={kind=94,owner=0};w.units[1]={kind=0,owner=0};w.units[2]={kind=2,owner=1};w.units[3]={kind=92,owner=15};w.units[4]={kind=2,owner=2}
	statuses: [16]u8;statuses[1]=1;statuses[2]=3;statuses[15]=2
	custom_scenario_prepare_units(&w,statuses,true)
	// A slot without a marker gets no replacement worker, as in 004d1d60.
	testing.expect(t,len(w.units)==2)
	if len(w.units)==2 {testing.expect(t,w.units[0].kind==2 && w.units[0].owner==0 && w.units[1].kind==92 && w.units[1].owner==15)}
}
