package warcraft1

NATIVE_WALL_MASK_ROWS := [16]int{2,2,9,3,9,1,9,5,12,12,11,6,8,4,10,7}
NATIVE_ROAD_MASK_ROWS := [16]int{13,4,3,7,1,5,13,9,2,6,15,10,12,8,14,11}

// Tables 00708228 / 00708234 used by map line loaders 00508260 / 00507ee0.
scenario_line_flags :: proc(owner: u8,wall: bool) -> u16 {
	if owner==native_neutral_owner() {return 0}
	if wall {return 4 if owner==0 else 8}
	return 1 if owner==0 else 2
}

apply_native_scenario_line :: proc(line: Scenario_Line,wall: bool) {
	x,y:=line.x1,line.y1
	dx:=1 if line.y2<=line.y1 else 0
	dy:=1 if line.y1<line.y2 else 0
	bits:=scenario_line_flags(line.owner,wall)
	for {
		if native_inside({x,y}) {
			cell:=native_cell({x,y})
			if bits!=0 {terrain_flags[cell]=(terrain_flags[cell]&0xfff0)|bits}
			native_connection_cell(x,y,wall)
			native_connection_cell(x-1,y,wall);native_connection_cell(x+1,y,wall)
			native_connection_cell(x,y-1,wall);native_connection_cell(x,y+1,wall)
			if wall {terrain_tiles[cell]=(terrain_tiles[cell]&0x7ff)|0xa000;wall_health[cell]=20}
			if net_session_active {if wall {net_wall_owner[cell]=line.owner} else {net_road_owner[cell]=line.owner}}
		}
		x+=dx;y+=dy
		if x>line.x2 || y>line.y2 {break}
	}
}

// 00508010 uses N/W/E/S bit weights 1/2/4/8 and a table-selected row.
native_connection_cell :: proc(x,y: int,wall: bool,pending: bool=false) {
	if !native_inside({x,y}) {return}
	cell:=y*MAP_W+x
	connection_mask:u16=3;if wall {connection_mask=0x10 if pending else 0xc}
	if terrain_flags[cell]&connection_mask==0 {return}
	mask:=0
	offsets:=[4][2]int{{0,-1},{-1,0},{1,0},{0,1}}
	for offset,bit in offsets {
		point:=[2]int{x+offset.x,y+offset.y}
		if !native_inside(point) {continue}
		connected:=terrain_flags[native_cell(point)]&connection_mask!=0
		if connected {mask|=1<<uint(bit)}
	}
	table:=native_road_table;columns:=native_road_columns;base:=native_road_base;row:=NATIVE_ROAD_MASK_ROWS[mask]
	if wall {table=native_wall_table;columns=native_wall_columns;base=10;row=NATIVE_WALL_MASK_ROWS[mask]}
	column:=3 if pending else 0
	index:=4+(row*columns+column)*2
	if columns<=column || index+2>len(table) {return}
	entry:=read_u16_le(table,index)
	terrain_tiles[cell]=u16(int(entry&0xfff)-1+base)|(terrain_tiles[cell]&0xf800)
}

place_native_connection :: proc(x,y: int,wall: bool,team: u8=0) {
	cell:=y*MAP_W+x
	if net_session_active {if wall {net_wall_owner[cell]=team} else {net_road_owner[cell]=team}}
	if wall {wall_health[cell]=20;terrain_flags[cell]=(terrain_flags[cell]&0xfff0)|0xc
	} else {road_cells[cell]=true;terrain_flags[cell]=(terrain_flags[cell]&0xfff0)|(u16(1) if team==0 else u16(2))}
	native_connection_cell(x,y,wall)
	native_connection_cell(x-1,y,wall);native_connection_cell(x+1,y,wall)
	native_connection_cell(x,y-1,wall);native_connection_cell(x,y+1,wall)
	if wall {terrain_tiles[cell]=(terrain_tiles[cell]&0x7ff)|0xa000;world_revision+=1}
}

// 004de440 tests terrain mask 0x2df, then checks the four cardinal cells
// against DAT_00708234[team]. It does not reject mobile-unit occupancy.
// 004de510 tests terrain mask 0x3dc (including the 0x100 unit bit), then
// scans a clipped 9x9 region for DAT_00708240[team].
native_connection_placement_open_for_team :: proc(x,y: int,wall: bool,team: u8) -> bool {
	if !native_inside({x,y}) {return false}
	if !native_unit_grid_initialized {native_unit_grid_rebuild()}
	visibility_mask:u16=0
	if team<len(NATIVE_CONNECTION_VISIBILITY_MASKS) {masks:=NATIVE_CONNECTION_VISIBILITY_MASKS;visibility_mask=masks[team]}
	cell:=y*MAP_W+x
	if net_session_active {if !net_owner_sees(team,cell) {return false}} else if native_fog_overlay[cell]&visibility_mask!=0 {return false}
	mask:u16=0x2df;if wall {mask=0x3dc}
	if terrain_flags[cell]&mask!=0 {return false}
	// The native wall mask includes the unit occupancy bit. Road placement's
	// mask does not test units, so its cardinal connection rule remains usable
	// when a worker is standing on an adjacent road.
	if wall && native_unit_grid_flags[cell] {return false}
	if net_session_active {
  if !wall {
   for offset in ([4][2]int{{0,-1},{-1,0},{1,0},{0,1}}) {
    point:=[2]int{x+offset.x,y+offset.y}
    if native_inside(point) {c:=native_cell(point);if road_cells[c] && net_road_owner[c]==team {return true}}
   }
   return false
  }
  for b in buildings {if b.team==team && b.health>0 && abs(b.x-f32(x))<=4+f32(b.footprint) && abs(b.y-f32(y))<=4+f32(building_height(b)) {return true}}
  return false
 }
	if !wall {
		owner:=native_road_owner_mask(team)
		offsets:=[4][2]int{{0,-1},{-1,0},{1,0},{0,1}}
		for offset in offsets {
			point:=[2]int{x+offset.x,y+offset.y}
			if native_inside(point) && terrain_flags[native_cell(point)]&owner!=0 {return true}
		}
		return false
	}
	owner:=native_structure_owner_mask(team)
	for yy in max(0,y-4)..=min(MAP_H-1,y+4) {
		for xx in max(0,x-4)..=min(MAP_W-1,x+4) {
			if terrain_flags[yy*MAP_W+xx]&owner!=0 {return true}
		}
	}
	return false
}

// 00508180 advances the installed wall variant's damage column. A 0x2000
// marker also advances its vertical neighbours once, without recursion.
advance_native_wall_variant :: proc(x,y: int,cascade: bool=true) {
	if !native_inside({x,y}) {return}
	cell:=y*MAP_W+x;tile:=terrain_tiles[cell]
	variant:=int(tile&0x7ff)-10
	if variant<0 || variant>=native_wall_variants || native_wall_columns<2 {return}
	entry:=read_u16_le(native_wall_table,4+((variant+1)*native_wall_columns+1)*2)
	if variant+1==int(entry&0xfff) {return}
	terrain_tiles[cell]=u16(int(entry&0xfff)-1+10)|(tile&0xf800)
	if entry&0x1000==0 {terrain_flags[cell]&=~u16(0x1c);wall_health[cell]=0;world_revision+=1}
	if cascade && entry&0x2000!=0 {advance_native_wall_variant(x,y-1,false);advance_native_wall_variant(x,y+1,false)}
}

// 004dac90 stores a twenty-point durability counter in the upper tile bits.
// Crossing zero advances the graphic/occupancy variant and carries the excess.
damage_native_wall :: proc(cell,loss: int) {
	if cell<0 || cell>=MAP_W*MAP_H || wall_health[cell]<=0 {return}
	remaining:=int(terrain_tiles[cell]>>11)-clamp(loss,1,20)
	if remaining<1 {advance_native_wall_variant(cell%MAP_W,cell/MAP_W);remaining+=20}
	terrain_tiles[cell]=(terrain_tiles[cell]&0x7ff)|u16(remaining<<11)
	if wall_health[cell]>0 {wall_health[cell]=f32(max(1,remaining))}
}
