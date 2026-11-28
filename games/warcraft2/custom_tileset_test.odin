package warcraft2

import "core:testing"

@(test)
custom_scenario_tileset_conversion :: proc(t: ^testing.T) {
	world:=Pud{width=2,height=2,era=0,tiles=make([]u16,4),terrain_flags=make([]u16,4),region_ids=make([]u16,4)}
	defer destroy_pud(&world)
	world.tiles[1]=16;world.tiles[3]=16
	for &flag in world.terrain_flags {flag=0x120}
	cv4:=make([]u8,84);defer delete(cv4)
	cv4[40]=1;cv4[82]=0x40
	testing.expect(t,custom_scenario_convert_tileset(&world,1,cv4)=="")
	testing.expect(t,world.era==1 && world.terrain_flags[0]==0x120 && world.terrain_flags[1]==0x120)
	testing.expect(t,world.region_ids[0]==0 && world.region_ids[1]==0 && world.region_ids[2]==0 && world.region_ids[3]==0)
	world.tiles[3]=32
	old_flags:=world.terrain_flags;old_regions:=world.region_ids
	testing.expect(t,custom_scenario_convert_tileset(&world,2,cv4)!="")
	testing.expect(t,world.era==1 && &world.terrain_flags[0]==&old_flags[0] && &world.region_ids[0]==&old_regions[0])
	testing.expect(t,world.terrain_flags[0]==0x120 && world.terrain_flags[1]==0x120)
	testing.expect(t,native_terrain_tile_index(3,cv4,0)==0x153 && native_terrain_tile_index(1,cv4,0)==0)
}
