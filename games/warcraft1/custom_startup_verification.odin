package warcraft1

import "core:encoding/json"
import "core:fmt"
import "core:os"

run_custom_startup_parity_check :: proc() -> bool {
	bytes,err:=os.read_entire_file("analysis/custom_startup_matrix.json",context.allocator)
	if err!=nil {fmt.println("FAIL missing original custom startup matrix");return false}
	defer delete(bytes)
	Entity :: struct {slot,status_flags,x,y,kind,command_profile,team,direction,gold: int}
	Case :: struct {map_name: string `json:"map"`,seed: u32,race,enemy_race: int,army_indices: [7]int,entities: [dynamic]Entity,random_state,allowed: u32}
	cases: [dynamic]Case
	if json.unmarshal(bytes,&cases)!=nil || len(cases)==0 {fmt.println("FAIL invalid custom startup matrix");return false}
	defer {for example in cases {delete(example.entities)};delete(cases)}
	failures,entities_checked:=0,0
	for example in cases {
		custom_army_counts=example.army_indices
		custom_map_selection_pending=false
		seed:=example.seed
		scenario,error:=make_custom_scenario(fmt.tprintf("%smaps/%s",DATA_DIR,example.map_name),example.race,example.enemy_race,1,&seed)
		if error!="" {fmt.println("FAIL startup",example.map_name,error);failures+=1;continue}
		expected:=make([dynamic]Entity,context.temp_allocator)
		for entity in example.entities {if entity.status_flags&7==0 {append(&expected,entity)}}
		ok:=len(scenario.entities)==len(expected) && scenario.allowed==example.allowed && scenario.startup_random_state==example.random_state
		if !ok && failures<8 {fmt.printf("FAIL startup %s races %d/%d count %d/%d RNG %d/%d allowed %x/%x\n",example.map_name,example.race,example.enemy_race,len(scenario.entities),len(expected),scenario.startup_random_state,example.random_state,scenario.allowed,example.allowed)}
		for entity,index in scenario.entities {
			if index>=len(expected) {break}
			e:=expected[index]
			if int(entity.x)!=e.x || int(entity.y)!=e.y || entity.kind!=e.kind || int(entity.owner)!=e.team || int(entity.direction)!=e.direction || entity.gold!=e.gold {
				if failures<8 {fmt.printf("FAIL startup entity %s races %d/%d index %d actual %v expected %v\n",example.map_name,example.race,example.enemy_race,index,entity,e)}
				ok=false;break
			}
			entities_checked+=1
		}
		if !ok {failures+=1}
		release_scenario(&scenario)
		free_all(context.temp_allocator)
	}
	fmt.printf("Original custom startup: %d/%d cases matched; %d entity records compared\n",len(cases)-failures,len(cases),entities_checked)
	return failures==0
}
