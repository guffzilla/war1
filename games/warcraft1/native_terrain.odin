package warcraft1

import "core:fmt"
import "core:os"

native_tree_table: []u8
native_wall_table,native_road_table: []u8
native_wall_columns,native_wall_variants,native_road_base,native_road_columns,native_road_variants: int
native_rubble_table: []u8
native_rubble_base,native_rubble_columns,native_rubble_variants: int
native_tree_base, native_tree_columns, native_tree_variants: int

// 00507ac0 builds tile bases from the installed wall, road, rubble and
// tree table headers. These files remain in the user's game installation.
load_native_terrain_tables :: proc() -> bool {
	delete(native_tree_table);native_tree_table=nil
	delete(native_wall_table);native_wall_table=nil
	delete(native_road_table);native_road_table=nil
	delete(native_rubble_table);native_rubble_table=nil
	native_rubble_base=0;native_rubble_columns=0;native_rubble_variants=0
	native_tree_base=0;native_tree_columns=0;native_tree_variants=0
	prefix:="nf";if current_scenario.era=="swamp" {prefix="ns"};if current_scenario.era=="dung" {prefix="nd"}
	base:=10
	names:=[3]string{"wall","rubb","road"}
	for name in names {
		bytes,err:=os.read_entire_file(fmt.tprintf("%sart/bgs/%s_%s.bin",DATA_DIR,prefix,name),context.allocator)
		if err!=nil {return false}
		valid:=len(bytes)>=4
		if valid {valid=read_u16_le(bytes,2)>0}
		if valid && name=="rubb" {
			native_rubble_base=base;native_rubble_columns=int(read_u16_le(bytes,0));native_rubble_variants=int(read_u16_le(bytes,2))-1
			valid=(native_rubble_columns==10 || current_scenario.era=="dung" && native_rubble_columns==2) && len(bytes)==4+native_rubble_columns*(native_rubble_variants+1)*2
			if valid {native_rubble_table=bytes}
		}
		if valid && name=="wall" {
			native_wall_columns=int(read_u16_le(bytes,0));native_wall_variants=int(read_u16_le(bytes,2))-1
			valid=native_wall_columns==4 && len(bytes)==4+native_wall_columns*(native_wall_variants+1)*2
			if valid {native_wall_table=bytes}
		}
		if valid && name=="road" {
			native_road_base=base;native_road_columns=int(read_u16_le(bytes,0));native_road_variants=int(read_u16_le(bytes,2))-1
			valid=native_road_columns==2 && len(bytes)==4+native_road_columns*(native_road_variants+1)*2
			if valid {native_road_table=bytes}
		}
		if valid {base+=int(read_u16_le(bytes,2))-1}
		if !valid {delete(bytes)}
		if !valid {return false}
	}
	if current_scenario.era=="dung" {return true}
	bytes,err:=os.read_entire_file(fmt.tprintf("%sart/bgs/%s_tree.bin",DATA_DIR,prefix),context.allocator)
	if err!=nil {return false}
	if len(bytes)<4 {delete(bytes);return false}
	columns,rows:=int(read_u16_le(bytes,0)),int(read_u16_le(bytes,2))
	if columns!=10 || rows<2 || len(bytes)!=4+columns*rows*2 {delete(bytes);return false}
	native_tree_table=bytes;native_tree_base=base;native_tree_columns=columns;native_tree_variants=rows-1
	return true
}

// 00507d70 uses column zero's high nibble to distinguish harvestable
// forest variants from the cleared variants in the same tile range.
native_tree_harvestable :: proc(cell: int) -> bool {
	variant:=int(terrain_tiles[cell]&0x7ff)-native_tree_base
	if len(native_tree_table)==0 || variant<0 || variant>=native_tree_variants {return false}
	entry:=read_u16_le(native_tree_table,4+(variant+1)*native_tree_columns*2)
	return entry&0xf000==0
}

// 00507a70 -> 00506f80 -> 00507de0, row-major 3x3 template 1..9.
// Preserve the tile's upper bits and clear only the forest occupancy bit.
deplete_native_forest :: proc(x,y: int) {
	for dy in -1..=1 {for dx in -1..=1 {
		xx,yy:=x+dx,y+dy
		if xx<0 || yy<0 || xx>=MAP_W || yy>=MAP_H {continue}
		cell:=yy*MAP_W+xx
		tile:=terrain_tiles[cell];variant:=int(tile&0x7ff)-native_tree_base
		if variant<0 || variant>=native_tree_variants {continue}
		column:=(dy+1)*3+dx+2
		entry:=read_u16_le(native_tree_table,4+((variant+1)*native_tree_columns+column)*2)
		terrain_tiles[cell]=u16(int(entry&0xfff)-1+native_tree_base)|(tile&0xf800)
		if entry&0xf000!=0 {terrain_flags[cell]&=~u16(0x80)}
	}}
	world_revision+=1
}

// 005077a0 selects the footprint template. 00507710 maps each cell
// through the installed rubbish transition table, preserving upper bits.
apply_native_rubble :: proc(x,y,width,height: int) {
	if len(native_rubble_table)==0 || native_rubble_columns<10 {return}
	template: []u16
	small:=[4]u16{1,3,7,9}
	rectangle:=[6]u16{1,2,3,7,8,9}
	medium:=[9]u16{1,2,3,4,5,6,7,8,9}
	large:=[16]u16{1,2,2,3,4,5,5,6,4,5,5,6,7,8,8,9}
	if width==2 && height==2 {template=small[:]
	} else if width==3 && height==2 {template=rectangle[:]
	} else if width==3 && height==3 {template=medium[:]
	} else {template=large[:]}
	// The original centers at anchor+1 (or +2 for the large template).
	for yy in 0..<height {for xx in 0..<width {
		tx,ty:=x+xx,y+yy
		if !native_inside({tx,ty}) || yy*width+xx>=len(template) {continue}
		cell:=ty*MAP_W+tx
		if terrain_flags[cell]&3!=0 {continue}
		tile:=terrain_tiles[cell];variant:=int(tile&0x7ff)-native_rubble_base
		row:=0;if variant>=0 && variant<native_rubble_variants {row=variant+1}
		entry:=read_u16_le(native_rubble_table,4+(row*native_rubble_columns+int(template[yy*width+xx]))*2)
		terrain_tiles[cell]=u16(int(entry&0xfff)-1+native_rubble_base)|(tile&0xf800)
	}}
}
