package warcraft2

import "core:testing"

@(test)
selection_outline_uses_native_pixel_extents_and_integer_half_sizes :: proc(t:^testing.T) {
    rules:[110]Unit_Rule
    rules[4]={footprint_w=1,footprint_h=1,selection_w=63,selection_h=63}
    rules[6]={footprint_w=1,footprint_h=1,selection_w=42,selection_h=42}
    assets:=Unit_Assets{rules=rules[:]}
    testing.expect(t,unit_selection_outline(&assets,4,{x=256,y=320})==(Selection_Outline{224,288,287,351}),"Ballista selection is larger than its one-cell movement footprint")
    testing.expect(t,unit_selection_outline(&assets,6,{x=256,y=320})==(Selection_Outline{234,298,276,340}),"Even extents use integer division and the original minus-one origin")
    data:[5694]u8
    data[2886+4*4]=47;data[2888+4*4]=23
    testing.expect(t,apply_map_unit_overrides(&assets,data[:]))
    testing.expect(t,unit_selection_outline(&assets,4,{x=256,y=320})==(Selection_Outline{232,308,279,331}),"Custom PUD selection extents must reach the renderer")
    testing.expect(t,unit_selection_outline(&assets,34,{x=256,y=320})==(Selection_Outline{255,319,255,319}),"Zero extents from installed/custom data must not invent a footprint box")
}

@(test)
selection_outline_uses_relationship_colors_for_local_and_online_teams :: proc(t:^testing.T) {
    world:Pud;rows:[16][8]u8
    rows[0][1]=2
    testing.expect(t,selection_outline_palette_index(0,0,0)==250)
    testing.expect(t,selection_outline_palette_index(1,0,selection_outline_relationship(&world,rows,1,0,false))==251)
    testing.expect(t,selection_outline_palette_index(2,0,selection_outline_relationship(&world,rows,2,0,false))==249)
    testing.expect(t,selection_outline_palette_index(15,0,selection_outline_relationship(&world,rows,15,0,false))==251)
    world.arena_teams_configured=true;world.arena_teams[0]=1;world.arena_teams[1]=1;world.arena_teams[2]=2
    testing.expect(t,selection_outline_relationship(&world,rows,1,0,true)==1 && selection_outline_relationship(&world,rows,2,0,true)==0)
    testing.expect(t,selection_outline_relationship(&world,rows,2,8,true)==1,"An observer must not inherit player zero's team colors")
    green:=selection_outline_color(250);red:=selection_outline_color(249);yellow:=selection_outline_color(251)
    testing.expect(t,green.r==0 && green.g==252 && green.b==0 && green.a==255)
    testing.expect(t,red.r==252 && red.g==0 && red.b==0 && yellow.r==252 && yellow.g==252 && yellow.b==0)
}
