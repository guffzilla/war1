package warcraft1

SPELL_RESEARCH_ACTIONS := [6]string{"summon","rain","elemental","heal","vision","protection"}
SPELL_RESEARCH_COSTS := [6]int{750,1500,3000,750,1500,3000}
SPELL_RESEARCH_TICKS := [6]int{140,140,140,120,120,120}
spell_researched: [6]bool

research_counter_limit :: proc(action: string) -> int {
	i:=spell_research_index(action)
	if i>=0 {return SPELL_RESEARCH_TICKS[i]}
	return 140 if action=="ranged" || action=="mounted" else 120
}

// Equipment occupies the original scenario upgrade slots; spell slots are 3..8.
NET_RESEARCH_ACTIONS := [10]string{"weapon","armor","ranged","mounted","summon","rain","elemental","heal","vision","protection"}
NET_RESEARCH_SLOTS := [10]int{1,9,0,2,3,4,5,6,7,8}

// 004f66b0: cancellation recomputes the price after clearing the busy bit.
// The equipment table at 007082bc is {75,150,0} in units of ten gold.
native_research_price :: proc(team: u8,action: string) -> int {
	if int(team)>=native_owner_count() {return 0}
	spell:=spell_research_index(action)
	if spell>=0 {return SPELL_RESEARCH_COSTS[spell]}
	for name,index in NET_RESEARCH_ACTIONS {
		if name!=action {continue}
		level:=current_scenario.upgrades[NET_RESEARCH_SLOTS[index]][team]
		return 750 if level==0 else 1500 if level==1 else 0
	}
	return 0
}

native_research_slot_pending :: proc(team: u8, slot: int) -> bool {
	for action,index in NET_RESEARCH_ACTIONS {
		if NET_RESEARCH_SLOTS[index]!=slot {continue}
		for building in buildings {
			if building.team==team && building.health>0 && building.research==action {return true}
		}
	}
	return false
}

network_research_details :: proc(team: u8, building_index, action_index: int) -> (cost: int, duration: f32, valid: bool) {
	if int(team)>=native_playable_owners() || building_index<0 || building_index>=len(buildings) || action_index<0 || action_index>=len(NET_RESEARCH_ACTIONS) {return}
	b:=buildings[building_index]
	if b.team!=team || b.health<=0 || b.constructing || b.wall_construction.active || b.research!="" || len(b.queue)>0 {return}
	action:=NET_RESEARCH_ACTIONS[action_index]
	level:=int(current_scenario.upgrades[NET_RESEARCH_SLOTS[action_index]][team])
	race:=team_race(team)
	producer:=46+race
	ticks:=120
	if action_index<4 {
		if level>=2 {return}
		if action_index==2 {producer=42+race;ticks=140}
		if action_index==3 {producer=44+race;ticks=140}
		cost=native_research_price(team,action)
	} else {
		i:=action_index-4
		feature:=18+i;if i>=3 {feature=15+i-3}
		if level>0 || !feature_allowed(feature) {return}
		producer=38+race;if i>=3 {producer=36+race}
		cost=native_research_price(team,action);ticks=SPELL_RESEARCH_TICKS[i]
	}
	if b.kind!=producer || team_gold[team]<cost {return}
	for other in buildings {if other.team==team && other.health>0 && other.research==action {return}}
	duration=native_production_duration(b.kind,ticks,2)
	valid=true
	return
}

network_queue_research :: proc(team: u8, building_index, action_index: int) -> bool {
	cost,duration,valid:=network_research_details(team,building_index,action_index)
	if !valid {return false}
	team_gold[team]-=cost
	b:=&buildings[building_index]
	b.research=NET_RESEARCH_ACTIONS[action_index]
	b.research_cost,b.research_duration,b.research_time=cost,duration,0
	b.research_counter={}
	return true
}

finish_research :: proc(team: u8, action: string) {
	for name,i in NET_RESEARCH_ACTIONS {
		if name==action {current_scenario.upgrades[NET_RESEARCH_SLOTS[i]][team]+=1;break}
	}
	// These globals are a local HUD view. Shared simulation reads the owner slots.
	weapon_level=int(current_scenario.upgrades[1][local_player_team])
	armor_level=int(current_scenario.upgrades[9][local_player_team])
	ranged_level=int(current_scenario.upgrades[0][local_player_team])
	mounted_level=int(current_scenario.upgrades[2][local_player_team])
	for i in 0..<6 {spell_researched[i]=current_scenario.upgrades[i+3][local_player_team]>0}
}

spell_research_index :: proc(action: string) -> int {
	for name,i in SPELL_RESEARCH_ACTIONS {if action==name {return i}}
	if action=="raise" {return 3}
	if action=="invisible" || action=="shield" {return 5}
	return -1
}

spell_available :: proc(action: string) -> bool {
	i:=spell_research_index(action)
	return i>=0 && spell_researched[i]
}

is_research_action :: proc(action: string) -> bool {
	return action=="weapon" || action=="armor" || action=="ranged" || action=="mounted" || spell_research_index(action)>=0
}

queue_spell_research :: proc(index: int) {
	if index<0 || index>=6 || spell_researched[index] {message("This spell is already researched");return}
	feature:=18+index;if index>=3 {feature=15+index-3}
	if !feature_allowed(feature) {message("This spell is unavailable in this mission");return}
	producer:=38+campaign_race;if index>=3 {producer=36+campaign_race}
	action:=SPELL_RESEARCH_ACTIONS[index]
	for b in buildings {if friendly(b.team) && b.health>0 && b.research==action {message("This research is already underway");return}}
	for &b in buildings {
		if !b.selected || !friendly(b.team) || b.health<=0 || b.constructing || b.kind!=producer {continue}
		if b.research!="" || len(b.queue)>0 {message("This building is busy");return}
		cost:=native_research_price(b.team,action)
		if player_gold<cost {message("Not enough gold");return}
		if !native_local_command_begin() {return}
		player_gold-=cost
		b.research,b.research_cost,b.research_time=action,cost,0
		b.research_counter={}
		b.research_duration=native_production_duration(b.kind,SPELL_RESEARCH_TICKS[index],2)
		message("Spell research started");return
	}
	message("Select the appropriate research building")
}

queue_research :: proc(action: string) {
	level:=weapon_level;producer:=46+campaign_race
	if action=="armor" {level=armor_level}
	if action=="ranged" {level=ranged_level;producer=42+campaign_race}
	if action=="mounted" {level=mounted_level;producer=44+campaign_race}
	if level>=2 {message("Upgrade is already complete");return}
	for b in buildings {if friendly(b.team) && b.health>0 && b.research==action {message("This research is already underway");return}}
	index:=-1
	for b,i in buildings {if b.selected && friendly(b.team) && b.health>0 && !b.constructing && b.kind==producer {index=i;break}}
	if index<0 {message("Select the appropriate research building");return}
	b:=&buildings[index]
	if b.research!="" || len(b.queue)>0 {message("This building is busy");return}
	// FUN_004f66b0: 750 / 1500 gold, no lumber for equipment upgrades.
	cost:=native_research_price(b.team,action)
	if player_gold<cost {message("Not enough gold");return}
	if !native_local_command_begin() {return}
	player_gold-=cost
	b.research,b.research_cost,b.research_time=action,cost,0
	b.research_counter={}
	// 0x00708818: missile research 140 counts; weapons / shields 120.
	ticks:=120;if action=="ranged" || action=="mounted" {ticks=140}
	b.research_duration=native_production_duration(b.kind,ticks,2)
	message("Research started")
}
