package warcraft1

import "core:testing"
import editor "../../shared/editor"
import maps "../../shared/maps"

@(test)
forest_clear_uses_native_neighbors_and_restores_runtime_state :: proc(t: ^testing.T) {
 old_table,old_base,old_columns,old_variants:=native_tree_table,native_tree_base,native_tree_columns,native_tree_variants
 old_tiles,old_flags,old_revision:=terrain_tiles,terrain_flags,world_revision
 defer {delete(native_tree_table);native_tree_table=old_table;native_tree_base=old_base;native_tree_columns=old_columns;native_tree_variants=old_variants;terrain_tiles=old_tiles;terrain_flags=old_flags;world_revision=old_revision}
 native_tree_table=make([]u8,64);native_tree_base=100;native_tree_columns=10;native_tree_variants=2
 // Variant 0 remains variant 0 except to the right of a cleared tree, where
 // the original 3x3 table changes it to variant 1. The center becomes clear.
 for column in 0..<10 {native_tree_table[4+(10+column)*2]=1}
 native_tree_table[4+(10+5)*2]=2;native_tree_table[4+(10+5)*2+1]=0x10
 native_tree_table[4+(10+6)*2]=2
 d:=maps.Document{width=64,height=64,tiles=make([]u16,4096),flags=make([]u16,4096),wall_owners=make([]u8,4096)}
 defer {delete(d.tiles);delete(d.flags);delete(d.wall_owners)}
 for yy in 4..=6 {for xx in 4..=6 {d.tiles[yy*64+xx]=100;d.flags[yy*64+xx]=0x80}}
 terrain_tiles[0]=321;terrain_flags[0]=123;world_revision=456
 changes,error:=editor_paint_terrain(nil,&d,[][2]int{{5,5}},editor.Tile{7,0},0)
 testing.expect(t,error=="" && len(changes)==2 && d.tiles[5*64+5]==7 && d.flags[5*64+5]==0 && d.tiles[5*64+6]==101 && d.flags[5*64+6]==0x80,"Clearing a tree must use the native transition table for its neighbor")
 testing.expect(t,terrain_tiles[0]==321 && terrain_flags[0]==123 && world_revision==456,"Editor painting must restore the game's global terrain state")
 stroke:=editor.Edit{};append(&stroke.cells,..changes);defer editor.free_edit(&stroke)
 editor.apply_edit(&d,&stroke,false)
 testing.expect(t,d.tiles[5*64+5]==100 && d.tiles[5*64+6]==100 && d.flags[5*64+5]==0x80,"Undo must restore the tree and its neighboring tile")
}
