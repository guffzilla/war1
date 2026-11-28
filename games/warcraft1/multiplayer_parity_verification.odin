package warcraft1

import "core:encoding/json"
import "core:fmt"
import "core:os"

native_fog_matches :: proc(expected: [64*64]u16) -> bool {
 if len(expected)!=MAP_W*MAP_H {return false}
 for value,cell in expected {if native_fog_overlay[cell]!=value {return false}}
 return true
}

// Original fog atlas is shared simulation state. Local exploration must be a
// projection of the selected player's field, independent of entity order.
run_multiplayer_visibility_parity_check :: proc() -> bool {
	load_animation_script()
	bytes,err:=os.read_entire_file("analysis/multiplayer_visibility_parity.json",context.allocator)
	if err!=nil {fmt.println("FAIL missing multiplayer visibility fixture");return false}
	defer delete(bytes)
	Frame :: struct {point: [2]int,markers: u16,fog: [64*64]u16}
	Case :: struct {owner: u8,kind,order,target_owner: int,frames: [dynamic]Frame}
	Spell :: struct {owner: u8,point: [2]int,mana,effects: int,fog: [64*64]u16}
	fixture: struct {source_sha256,routine,scope: string,cases: [dynamic]Case,far_sight: [dynamic]Spell}
	if json.unmarshal(bytes,&fixture)!=nil || fixture.routine!="0050a850" || len(fixture.cases)==0 {fmt.println("FAIL invalid multiplayer visibility fixture");return false}
	defer {for example in fixture.cases {delete(example.frames)};delete(fixture.cases);delete(fixture.far_sight)}
	if len(fixture.far_sight)==0 {fmt.println("FAIL missing Far Seeing records; run tools/extend_visibility_spells.py");return false}
	compared,failures,exploration_failures,authorization_failures:=0,0,0,0
	for example,index in fixture.cases {
		for viewer in 0..<2 {
			clear(&units);clear(&buildings);clear(&mines)
			current_scenario={};current_scenario.control_types={0,0,2,2,2,2,2,2,2}
			network_active=true;local_player_team=u8(viewer);visible={};explored={};native_fog_reset()
			u:=Unit{entity_id=1,native_slot=1,kind=example.kind,team=example.owner,health=60,order_target=-1,building_target=-1,
				mine_index=-1,gather_index=-1,repair_target=-1,construction_target=-1,native_callback_order=u8(example.order)}
			if example.target_owner>=0 {u.order_target=1}
			append(&units,u)
			// The primary target only supplies owner identity; it is inactive
			// so its own source does not participate in this isolated dispatch.
			append(&units,Unit{entity_id=2,team=u8(max(0,example.target_owner)),health=0})
			for frame,step in example.frames {
				units[0].x,units[0].y=f32(frame.point.x),f32(frame.point.y)
				units[0].ground_cell=native_cell(frame.point)
				update_visibility()
				atlas_ok:=native_fog_matches(frame.fog) && units[0].native_fog_dispatch_flags==frame.markers
				exploration_ok:=true
				authorization_ok:=true
				for cell in 0..<MAP_W*MAP_H {
					expected_explored:=u8((frame.fog[cell]>>(u32(viewer)*8))&31)!=10
					if explored[cell]!=expected_explored {exploration_ok=false}
					// On the first dispatch there is no exploration history:
					// check both local and remote-owner command visibility against
					// the original's freshly revealed fields, cell by cell.
					if step==0 {
						for owner in 0..<2 {
							expected_visible:=u8((frame.fog[cell]>>(u32(owner)*8))&31)!=10
							if network_cell_visible(u8(owner),f32(cell%MAP_W),f32(cell/MAP_W))!=expected_visible {authorization_ok=false}
						}
					}
				}
				if !atlas_ok {failures+=1;if failures<=5 {fmt.printf("FAIL visibility case %d viewer %d step %d markers %x/%x\n",index,viewer,step,units[0].native_fog_dispatch_flags,frame.markers)}}
				if !exploration_ok {exploration_failures+=1;if exploration_failures<=5 {fmt.printf("FAIL exploration case %d viewer %d step %d\n",index,viewer,step)}}
				if !authorization_ok {authorization_failures+=1;if authorization_failures<=5 {fmt.printf("FAIL owner visibility case %d viewer %d\n",index,viewer)}}
				compared+=1
			}
		}
	}
	spell_failures:=0
	for example in fixture.far_sight {
		for viewer in 0..<2 {
			clear(&units);clear(&buildings);clear(&mines);clear(&projectiles)
			network_active=true;local_player_team=u8(viewer);native_fog_reset();visible={};explored={}
			append(&units,Unit{kind=12,team=example.owner,health=40,mana=50,
				native_ai_spell=Native_AI_Spell{order=18,point=example.point}})
			native_ai_spell_effect(0)
			if !native_fog_matches(example.fog) || int(units[0].mana)!=example.mana || projectile_active_count()!=example.effects {
				spell_failures+=1;fmt.printf("FAIL Far Seeing owner %d viewer %d mana %d/%d effects %d/%d atlas %v\n",example.owner,viewer,int(units[0].mana),example.mana,projectile_active_count(),example.effects,native_fog_matches(example.fog))
			}
		}
	}
	fmt.printf("Multiplayer visibility: %d views; atlas/marker failures %d; exploration failures %d; owner visibility failures %d\n",compared,failures,exploration_failures,authorization_failures)
	fmt.printf("Far Seeing: %d player views; failures %d\n",len(fixture.far_sight)*2,spell_failures)
	return failures==0 && exploration_failures==0 && authorization_failures==0 && spell_failures==0
}
