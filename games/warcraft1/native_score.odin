package warcraft1

import "core:fmt"

NATIVE_SCORE_WEIGHTS :: [5]int{40,40,40,40,90}
NATIVE_SCORE_RANK_THRESHOLDS :: [19]int{200,300,400,800,1600,2400,3200,4000,4800,5200,5600,6000,6400,6800,7200,9600,11400,11880,12000}
NATIVE_HUMAN_SCORE_RANKS :: [19]string{"Slave","Peasant","Squire","Footman","Corporal","Sergeant","Lieutenant","Captain","Major","Knight","General","Brigadier","Marshall","Lord","Duke","War Leader","Demigod","God","Designer"}
NATIVE_ORC_SCORE_RANKS :: [19]string{"Slave","Peon","Rogue","Grunt","Slasher","Sergeant","Commander","Captain","Major","Raider","General","Master","Marshall","Slayer","Dictator","War Chief","Demigod","God","Designer"}
native_score_enabled: bool = true
native_score_units_lost: [OWNER_CAPACITY]int
native_score_buildings_lost: [OWNER_CAPACITY]int

Native_Scoreboard_Stats :: struct {
	units_destroyed_you, units_destroyed_enemy: int,
	units_trained_you, units_trained_enemy: int,
	gold_mined_you, gold_mined_enemy: int,
	lumber_harvested_you, lumber_harvested_enemy: int,
	structures_destroyed_you, structures_destroyed_enemy: int,
	structures_built_you, structures_built_enemy: int,
	score: int,
	rank: string,
}

reset_native_score_stats :: proc() {
	native_score_units_lost={}
	native_score_buildings_lost={}
}

native_score_is_unit_kind :: proc(kind: int) -> bool {
	// Native raw unit counters include kinds outside the structure interval.
	// 51 is the temporary corpse; 52..55 are worker cargo display variants.
	return kind>=0 && kind<=31 || kind>=51 && kind<=55
}

native_score_forces :: proc(buildings_only: bool) -> [OWNER_CAPACITY]int {
	forces: [OWNER_CAPACITY]int
	if buildings_only {
		for b in buildings {
			if b.native_score_registered && !b.constructing && b.kind>=32 && b.kind<=50 && int(b.team)<native_owner_count() {forces[b.team]+=1}
		}
	} else {
		for u in units {
			if u.native_score_registered && native_score_is_unit_kind(u.kind) && int(u.team)<native_owner_count() {forces[u.team]+=1}
		}
	}
	return forces
}

native_score_other_force :: proc(forces: [OWNER_CAPACITY]int,team: int) -> int {
	total:=0
	// 004f19b0/004f1a70/004f1b40/004f1bf0/004f1d00/004f1e10
	// load four 16-bit counters with MOVQ. Neutral owner 4 is stored
	// separately but is absent from their opposing-force sum.
	for owner in 0..<native_playable_owners() {total+=forces[owner]}
	return total-forces[team]
}

native_score_increase :: proc(team: u8,buildings_only: bool) {
	if !native_score_enabled || int(team)>=native_owner_count() {return}
	forces:=native_score_forces(buildings_only)
	own,others:=forces[team],native_score_other_force(forces,int(team))
	if own==0 {own=1};if others==0 {others=1}
	amount:=native_score_owner_weight(team)
	if others<own {amount=amount*others/own}
	if buildings_only {amount/=2} else {amount/=4}
	amount=min(amount,native_score_pool)
	amount=min(amount,max(0,native_score_cap-team_score[team]))
	native_score_pool-=amount
	team_score[team]+=amount
}

native_score_decrease :: proc(team: u8,buildings_only: bool) {
	if !native_score_enabled || int(team)>=native_owner_count() {return}
	// The original removal helpers 004f1bf0/004f1b40 both scale against the
	// unit-force array. Building creation and building-kill awards use the
	// separate building-force array.
	forces:=native_score_forces(false)
	own,others:=forces[team],native_score_other_force(forces,int(team))
	if own==0 {return}
	if others==0 {others=1}
	amount:=native_score_owner_weight(team)
	if others>own {amount=amount*own/others}
	if buildings_only {amount/=2} else {amount/=4}
	amount=min(amount,team_score[team])
	team_score[team]-=amount
	native_score_pool+=amount
}

native_score_register_unit :: proc(unit: ^Unit) {
	if unit.native_score_registered || int(unit.team)>=native_owner_count() || !native_score_is_unit_kind(unit.kind) {return}
	unit.native_score_registered=true
	// 005095a0 enables the per-kind registration callback only for kinds <32.
	// Corpse and cargo-display variants still affect unit counts, but do not
	// receive that creation-score award.
	if unit.kind<32 {native_score_increase(unit.team,false)}
}

native_score_register_building :: proc(building: ^Building) {
	// 004de9c0's type callback requires the completed-entity bit 0x80.
	// 0050acc0 sets it and re-registers only at construction completion.
	if building.native_score_registered || building.constructing || int(building.team)>=native_owner_count() || building.kind<32 || building.kind>49 {return}
	building.native_score_registered=true
	native_score_increase(building.team,true)
}

native_score_register_mine :: proc(mine: ^Mine) {
	if mine.native_score_registered || int(mine.team)>=native_owner_count() {return}
	mine.native_score_registered=true
}

native_score_remove_unit :: proc(unit: ^Unit) {
	if !unit.native_score_registered {return}
	unit.native_score_registered=false
	// Only logical kinds 0..31 have FUN_004de800's trained/lost counter hook.
	if unit.kind>=0 && unit.kind<32 && int(unit.team)<native_owner_count() {
		native_score_units_lost[unit.team]+=1
		native_score_decrease(unit.team,false)
	}
}

// FUN_004df6f0 re-registers a raisable type-51 corpse under neutral owner 4.
// That entry affects force counts until the corpse animation releases, but it
// does not award/debit score or count as another unit loss.
native_score_register_corpse :: proc(unit: ^Unit) {
	if unit.native_score_registered {return}
	unit.native_score_registered=true
}

native_score_remove_corpse :: proc(unit: ^Unit) {
	unit.native_score_registered=false
}

native_score_remove_building :: proc(building: ^Building) {
	if !building.native_score_registered {return}
	building.native_score_registered=false
	// Older recreation saves may already have credited an unfinished site.
	// Its destruction still must not run a completed-building loss callback.
	if building.constructing {return}
	if building.kind>=32 && building.kind<=49 && int(building.team)<native_owner_count() {
		native_score_buildings_lost[building.team]+=1
		native_score_decrease(building.team,true)
	}
}

native_score_remove_mine :: proc(mine: ^Mine) {
	if !mine.native_score_registered {return}
	// Kind 50 decrements the shared structure count in 004deb10 but has no
	// per-kind score/loss callback. Call this at death start with that counter.
	mine.native_score_registered=false
}

// FUN_004f1d00 / FUN_004f1e10 award the destroyed owner's score from the
// shared pool, scaled by the force opposing that owner. Same-team kills
// subtract the native flat penalty and leave the pool unchanged.
native_score_award_kill :: proc(attacker,victim: u8,building: bool) {
	if !native_score_enabled || int(attacker)>=native_owner_count() || int(victim)>=native_owner_count() {return}
	weight:=native_score_owner_weight(victim)
	if attacker==victim {
		if !building {weight/=2}
		team_score[victim]-=min(team_score[victim],weight)
		return
	}
	forces:=native_score_forces(building)
	own,others:=forces[attacker],native_score_other_force(forces,int(attacker))
	if own==0 {own=1};if others==0 {others=1}
	if others<own {weight=weight*others/own}
	if building {weight/=4} else {weight/=8}
	weight=min(weight,native_score_pool)
	weight=min(weight,max(0,native_score_cap-team_score[victim]))
	native_score_pool-=weight
	team_score[victim]+=weight
}

// FUN_004f1ca0 runs while the native game-over scoreboard is assembled.
// The mission's bonus is always awarded to player 0; victories add 500.
native_score_finalize_mission :: proc(victory: bool) {
	if net_session_active {return}
	if !native_score_enabled {return}
	bonus:=native_score_victory_bonus
	if victory {bonus+=500}
	award:=min(bonus,max(0,native_score_cap-team_score[0]))
	native_score_pool=(native_score_pool-award)&0xffff
	team_score[0]+=award
}

native_scoreboard_stats :: proc() -> Native_Scoreboard_Stats {
	if net_session_active {return net_multiplayer_scoreboard()}
	active_units,active_buildings: [OWNER_CAPACITY]int
	for unit in units {if unit.native_score_registered && int(unit.team)<native_owner_count() && native_score_is_unit_kind(unit.kind) {active_units[unit.team]+=1}}
	for building in buildings {if building.native_score_registered && int(building.team)<native_owner_count() && building.kind>=32 && building.kind<=50 {active_buildings[building.team]+=1}}
	for mine in mines {if mine.native_score_registered && int(mine.team)<native_owner_count() {active_buildings[mine.team]+=1}}
	rank_index:=len(NATIVE_SCORE_RANK_THRESHOLDS)
	thresholds:=NATIVE_SCORE_RANK_THRESHOLDS
	for index,threshold in thresholds {if team_score[0]<=threshold {rank_index=index;break}}
	// FUN_00518240 emits the top rank after the final threshold bucket. Keep
	// that result mapped to the last rank name instead of indexing past it.
	if rank_index>=len(NATIVE_HUMAN_SCORE_RANKS) {rank_index=len(NATIVE_HUMAN_SCORE_RANKS)-1}
	ranks:=NATIVE_HUMAN_SCORE_RANKS
	faction:="human"
	if campaign_race==1 {ranks=NATIVE_ORC_SCORE_RANKS;faction="orc"}
	rank_key:=fmt.tprintf("player_rank_%s_%d",faction,rank_index+1)
	stats:=Native_Scoreboard_Stats{score=team_score[0],rank=custom_ui_label(rank_key,ranks[rank_index])}
	for team in 1..<4 {
		stats.units_destroyed_you+=native_score_units_lost[team]
		stats.units_trained_enemy+=active_units[team]+native_score_units_lost[team]
		stats.gold_mined_enemy+=team_gold_harvested[team]
		stats.lumber_harvested_enemy+=team_wood_harvested[team]
		stats.structures_destroyed_you+=native_score_buildings_lost[team]
		stats.structures_built_enemy+=active_buildings[team]+native_score_buildings_lost[team]
	}
	stats.units_destroyed_enemy=native_score_units_lost[0]
	stats.units_trained_you=active_units[0]+native_score_units_lost[0]
	stats.gold_mined_you=team_gold_harvested[0]
	stats.lumber_harvested_you=team_wood_harvested[0]
	stats.structures_destroyed_enemy=native_score_buildings_lost[0]
	stats.structures_built_you=active_buildings[0]+native_score_buildings_lost[0]
	return stats
}

native_score_owner_weight :: proc(owner: u8) -> int {
 if net_session_active && !net_reading_legacy_map {return 90 if owner==native_neutral_owner() else 40}
 weights:=NATIVE_SCORE_WEIGHTS;return weights[owner]
}

net_multiplayer_scoreboard :: proc() -> Native_Scoreboard_Stats {
 owner:=local_player_team
 stats:=Native_Scoreboard_Stats{score=team_score[owner],rank=fmt.tprintf("Team %d",net_lobby.players[owner].team+1)}
 stats.gold_mined_you=team_gold_harvested[owner];stats.lumber_harvested_you=team_wood_harvested[owner]
 stats.units_destroyed_enemy=native_score_units_lost[owner];stats.structures_destroyed_enemy=native_score_buildings_lost[owner]
 stats.units_trained_you=native_score_units_lost[owner];stats.structures_built_you=native_score_buildings_lost[owner]
 for i in 0..<NET_MAX_PLAYERS {
  if !net_lobby.players[i].occupied || net_teams_allied(owner,u8(i)) {continue}
  stats.gold_mined_enemy+=team_gold_harvested[i];stats.lumber_harvested_enemy+=team_wood_harvested[i]
  stats.units_destroyed_you+=native_score_units_lost[i];stats.structures_destroyed_you+=native_score_buildings_lost[i]
  stats.units_trained_enemy+=native_score_units_lost[i];stats.structures_built_enemy+=native_score_buildings_lost[i]
 }
 for u in units {if native_unit_alive(u) && u.team<NET_MAX_PLAYERS {
  if u.team==owner {stats.units_trained_you+=1} else if !net_teams_allied(owner,u.team) {stats.units_trained_enemy+=1}
 }}
 for b in buildings {if b.health>0 && !b.constructing && b.team<NET_MAX_PLAYERS {
  if b.team==owner {stats.structures_built_you+=1} else if !net_teams_allied(owner,b.team) {stats.structures_built_enemy+=1}
 }}
 return stats
}
