package warcraft2
import "core:testing"
@(test)
cursor_hover_respects_fog_invisibility_allies_and_menus :: proc(t:^testing.T) {
 units:=[2]Placed_Unit{{kind=0,owner=0},{kind=1,owner=1}}
 motions:=[2]Native_Motion{{x=80,y=80},{x=144,y=80}}
 alive:=[2]bool{true,true};invisible:[2]int
 rules:[128]Unit_Rule;rules[0].footprint_w=1;rules[0].footprint_h=1;rules[1]=rules[0]
 world:=Pud{width=16,height=16,units=units[:]};assets:=Unit_Assets{rules=rules[:]}
 fog:=fog_of_war_create(16,16);defer fog_of_war_destroy(&fog)
 x,y:=f32(HUD_WIDTH+144),f32(80)
 testing.expect(t,game_cursor_index(&world,&assets,motions[:],alive[:],&fog,invisible[:],0,0,x,y,0,0,32,.NONE,.NONE,false,true)==0,"Hidden enemies must not change the cursor")
 for &visible in fog.visible {visible=true}
 testing.expect(t,game_cursor_index(&world,&assets,motions[:],alive[:],&fog,invisible[:],0,0,x,y,0,0,32,.NONE,.NONE,false,true)==10,"Visible entity uses selection cursor")
 testing.expect(t,game_cursor_index(&world,&assets,motions[:],alive[:],&fog,invisible[:],0,0,x,y,0,0,32,.ATTACK,.NONE,false,true)==6)
 world.arena_teams_configured=true
 testing.expect(t,game_cursor_index(&world,&assets,motions[:],alive[:],&fog,invisible[:],0,0,x,y,0,0,32,.ATTACK,.NONE,false,true)==2,"Teammates are not valid hostile targets")
 invisible[1]=10
 testing.expect(t,game_cursor_index(&world,&assets,motions[:],alive[:],&fog,invisible[:],0,0,x,y,0,0,32,.NONE,.NONE,false,true)==0,"Invisible enemy uses the empty-ground cursor")
 testing.expect(t,game_cursor_index(&world,&assets,motions[:],alive[:],&fog,invisible[:],0,0,x,y,0,0,32,.MOVE,.NONE,false,false)==0,"Menus suppress order cursors")
 testing.expect(t,game_cursor_index(&world,&assets,motions[:],alive[:],&fog,invisible[:],0,0,x,y,0,0,32,.ATTACK,.NONE,false,true)==4,"A hidden enemy is indistinguishable from empty attack-move terrain")
 world.player_side[0]=1
 testing.expect(t,game_cursor_index(&world,&assets,motions[:],alive[:],&fog,invisible[:],0,0,x,y,0,0,32,.NONE,.NONE,false,false)==1,"Orc player gets the Orc pointer")
}
