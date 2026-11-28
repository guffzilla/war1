package warcraft1

// The native event dispatcher indexes the active sound bank by event_id - 1.
// FUN_004e8350 selects one of these banks with DAT_0070e85c; their terminated
// resource lists begin at 00708da8 and 00708e08. These rows preserve the
// executable's entries for scenario event IDs 16 through 23. IDs 24-26 map
// to bldexpl1-3.wav and reuse the already-loaded destruction samples.
NATIVE_SCENARIO_EVENT_SOUND_PATHS := [2][8]string{
	{
		"sound/sfx/hwrkdone.wav", "sound/sfx/hready.wav", "sound/sfx/hhelp1.wav",
		"sound/sfx/hhelp2.wav", "sound/sfx/hnear1.wav", "sound/sfx/hnear2.wav",
		"sound/sfx/hdead.wav", "sound/sfx/odead.wav",
	},
	{
		"sound/sfx/owrkdone.wav", "sound/sfx/oready.wav", "sound/sfx/ohelp1.wav",
		"sound/sfx/ohelp2.wav", "sound/sfx/onear1.wav", "sound/sfx/onear2.wav",
		"sound/sfx/hdead.wav", "sound/sfx/odead.wav",
	},
}

// FUN_004e80a0 selects one of four order acknowledgments with the same
// race-indexed cue banks. Human entries 2/4 intentionally repeat; the Orc bank
// has four distinct responses.
NATIVE_ORDER_ACK_SOUND_PATHS := [2][4]string{
	{
		"sound/sfx/hyessir1.wav", "sound/sfx/hyessir2.wav",
		"sound/sfx/hyessir1.wav", "sound/sfx/hyessir2.wav",
	},
	{
		"sound/sfx/oyessir1.wav", "sound/sfx/oyessir2.wav",
		"sound/sfx/oyessir3.wav", "sound/sfx/oyessir4.wav",
	},
}

// FUN_0050b770 selects sample slots 2..9 from the active race bank before
// FUN_004da1a0 enters the result loop. Slots 2..6 are the five "what" replies;
// 7..9 are the three annoyed replies.
NATIVE_RESULT_VOICE_SOUND_PATHS := [2][8]string{
	{
		"sound/sfx/hwhat1.wav", "sound/sfx/hwhat2.wav", "sound/sfx/hwhat3.wav",
		"sound/sfx/hwhat4.wav", "sound/sfx/hwhat5.wav", "sound/sfx/hpissed1.wav",
		"sound/sfx/hpissed2.wav", "sound/sfx/hpissed3.wav",
	},
	{
		"sound/sfx/owhat1.wav", "sound/sfx/owhat2.wav", "sound/sfx/owhat3.wav",
		"sound/sfx/owhat4.wav", "sound/sfx/owhat5.wav", "sound/sfx/opissed1.wav",
		"sound/sfx/opissed2.wav", "sound/sfx/opissed3.wav",
	},
}

Native_Scenario_Alert_State :: struct {
	frame_delay: int,
	enemy_present: bool,
	event_toggle: int,
}

native_scenario_alert_state: Native_Scenario_Alert_State

// 004e82d0 selects the unit death cue from the native unit kind.
native_unit_death_sound_event :: proc(kind: int) -> int {
	if kind<0 || kind>31 || kind==4 || kind==5 {return 0}
	if kind>=19 {
		switch kind {
		case 19: return 23
		case 23: return 11
		case 25: return 22
		case: return 43
		}
	}
	return 22 | (kind & 1)
}

// FUN_004e8350 initializes these UI-loop globals for each mission.
reset_native_scenario_alerts :: proc() {
	native_scenario_alert_state=Native_Scenario_Alert_State{frame_delay=400,event_toggle=1}
}

native_scenario_event_sound_path :: proc(race,event_id: int) -> string {
	if event_id<16 || event_id>23 {return ""}
	return NATIVE_SCENARIO_EVENT_SOUND_PATHS[clamp(race,0,1)][event_id-16]
}

// FUN_0050a080 rebuilds entity +0x0e's 0x100 bit from the VCM grid each
// update. It remains set only when every in-bounds cell of the entity's
// footprint has low VCM bits equal to 10. Unit kinds occupy one cell; map
// structures use the native footprint table represented by original_building_size.
native_audio_terrain_footprint_suppressed :: proc(x,y,width,height: int) -> bool {
	for yy in y..<y+height {
		for xx in x..<x+width {
			if xx>=0 && yy>=0 && xx<MAP_W && yy<MAP_H && (terrain_flags[yy*MAP_W+xx]&0x1f)!=10 {return false}
		}
	}
	return true
}

native_audio_terrain_suppressed :: proc(unit: ^Unit) -> bool {
	if unit==nil {return false}
	point:=unit_ground_point(unit^)
	width,height:=1,1
	if unit.kind>=32 && unit.kind<=50 {width,height=original_building_size(unit.kind)}
	return native_audio_terrain_footprint_suppressed(point.x,point.y,width,height)
}

native_audio_building_suppressed :: proc(building: ^Building) -> bool {
	if building==nil {return false}
	width,height:=original_building_size(building.kind)
	return native_audio_terrain_footprint_suppressed(int(building.x),int(building.y),width,height)
}

native_audio_source_suppressed :: proc(unit: ^Unit) -> bool {
	if unit==nil {return false}
	// Entity +0x10 bit 8 is the native parent-entity link used while a worker
	// is inside a resource or construction site.
	// The +0x4000 replacement bit is represented while a retained action is
	// explicitly suppressing its old callbacks.
	return unit_is_contained(unit^) || unit.death_hidden || native_audio_terrain_suppressed(unit) ||
		(unit.order_transition.active && unit.order_transition.suppress_attack)
}

// FUN_004e83d0 uses localized messages only when the native sound system is
// unavailable. With audio active, event_id selects a cue in the race bank.
// The message pointer table at 00709028 and cue lists at 00708da8/00708e08
// provide the exact fallback strings and installed WAV mapping.
native_scenario_message :: proc(event_id: int, source: ^Unit = nil) {
	native_record_parity_audio(event_id)
	key, fallback := "", ""
	switch event_id {
	case 16: key, fallback = "message_work_complete", "Work complete"
	case 17: key, fallback = "message_training_complete", "Training complete"
	case 18: key, fallback = "message_under_attack", "We're under attack"
	case 19: key, fallback = "message_village_attack", "Village under attack"
	case 20, 21: key, fallback = "message_enemy_approaching", "Enemy approaching"
	case 24, 25, 26: key, fallback = "message_building_destroyed", "Building destroyed"
	}
	if audio_mixer!=nil {
		source_visible:=true
		if source!=nil {
			point:=unit_ground_point(source^)
			source_visible=audio_position_visible(f32(point.x),f32(point.y)) && !native_audio_source_suppressed(source)
		}
		if source_visible {
			race:=clamp(campaign_race,0,1)
			if event_id==11 {
				play_sound(sfx_explode)
			} else if event_id>=12 && event_id<=15 {
				play_sound(native_order_ack_audio[race][event_id-12])
			} else if event_id==33 {
				play_sound(sfx_button)
			} else if event_id>=16 && event_id<=23 {
				play_sound(native_scenario_audio[race][event_id-16])
			} else if event_id>=24 && event_id<=26 {
				play_sound(sfx_building_explosions[event_id-24])
			} else if event_id==43 {
				play_sound(sfx_slime)
			}
		}
		return
	}
	if network_active || key=="" {return}
	message_for_duration(custom_ui_label(key,fallback),2)
}

// FUN_004e80a0 acknowledges the first selected entity. Native +0x1e is its
// owner/team field: nonzero owners are silent. Kinds 4/5 and >18 use event 33;
// normal team-0 units and an empty selection consume one CRT draw for events
// 12-15. It passes a null source to FUN_004e83d0, so the cue is global.
native_order_acknowledgment :: proc() {
	selection:=native_selected_entity_order()
	event_id:=33
	if len(selection)==0 {
		event_id=12+native_sound_rand15()%4
	} else {
		entity:=selection[0]
		switch entity.kind {
		case .Unit:
			if entity.index<0 || entity.index>=len(units) {return}
			unit:=units[entity.index]
			if unit.team!=0 {return}
			if unit.kind!=4 && unit.kind!=5 && unit.kind<=18 {event_id=12+native_sound_rand15()%4}
		case .Building:
			if entity.index<0 || entity.index>=len(buildings) {return}
			if buildings[entity.index].team!=0 {return}
		case .Mine:
			if entity.index<0 || entity.index>=len(mines) {return}
			if mines[entity.index].team!=0 {return}
		case .None:
			return
		}
	}
	native_scenario_message(event_id)
}

// FUN_0050b770 chooses one global voice sample when the original result screen
// opens. State 7 (defeat) consumes one game RNG value, then selects slot 2/3
// by player race. State 6 (victory) chooses one of four six-entry race tables.
native_result_voice_slot :: proc(game_state, player_race, enemy_race: int) -> int {
	race:=clamp(player_race,0,1)
	if game_state==7 {
		_=native_game_rand15()
		return 2+race
	}
	choice:=native_game_rand15()%6
	if race==enemy_race {
		if race==1 {return 4+(choice%2)*2}
		return 7
	}
	if race==1 {return 4+choice%3}
	return 7+choice%3
}

native_play_result_voice :: proc(game_state, enemy_race: int) {
	if audio_mixer==nil {return}
	race:=native_result_player_race()
	slot:=native_result_voice_slot(game_state,race,enemy_race)
	if slot>=2 && slot<=9 {play_sound(native_result_voice_audio[race][slot-2])}
}

// FUN_004e8780 runs once from the UI loop, independent of simulation speed.
// It searches the native unit pointer grid around the player's current depot.
update_native_approach_alert :: proc() {
	state:=&native_scenario_alert_state
	if state.frame_delay>0 {state.frame_delay-=1;return}
	if native_depot_ids[0]==0 {return}
	if !native_unit_grid_initialized {native_unit_grid_rebuild()}

	anchor:=native_depot_anchors[0]
	left,top:=max(0,anchor.x-8),max(0,anchor.y-8)
	right,bottom:=min(MAP_W,anchor.x+9),min(MAP_H,anchor.y+9)
	enemy_found:=false
	for y in top..<bottom {
		for x in left..<right {
			cell:=y*MAP_W+x
			if !native_unit_grid_flags[cell] || native_occupancy_owner_kind[cell]!=NATIVE_OCCUPANT_UNIT {continue}
			unit_index:=native_unit_grid_owner_index(native_unit_grid_owner[cell])
			if unit_index<0 {continue}
			unit:=units[unit_index]
			if !native_unit_alive(unit) || unit.death_hidden || unit.native_ai_reserved || !unit_occupies_ground(unit) || unit.invisible_seconds>0 {continue}
			if int(unit.team)>=native_owner_count() || native_team_relation(0,unit.team)==0 {continue}
			enemy_found=true
			break
		}
		if enemy_found {break}
	}

	if enemy_found && !state.enemy_present {
		player_race:=campaign_race
		enemy_race:=1-campaign_race
		if custom_game_active {enemy_race=custom_enemy_race}
		if player_race==enemy_race {state.event_toggle=0}
		event_id:=20
		if state.event_toggle==0 {event_id=21}
		native_scenario_message(event_id)
		state.enemy_present=true
		state.event_toggle=1-state.event_toggle
		state.frame_delay=1000
		return
	}
	state.enemy_present=enemy_found
	state.frame_delay=200
}
