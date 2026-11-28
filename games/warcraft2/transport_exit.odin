package warcraft2

NATIVE_TRANSPORT_CAPACITY :: 6

// 004ee600 only reserves a slot while the carrier is in order 32. Keep
// indices here, not owners or kinds: eligibility belongs to the order caller.
native_transport_reserve_slot :: proc(slots:^[NATIVE_TRANSPORT_CAPACITY]int,passenger:int,order:u8) -> bool {
 if order!=32 {return false}
 for value,i in slots {if value==-1 {slots[i]=passenger;return true}}
 return false
}

// 004be360 gates Unload All on the carrier anchor's shoreline flag 2.
// It visits the six slots from last to first, then returns to carrier order 32.
native_transport_unload_all_allowed :: proc(sqm:u16) -> bool {return sqm&2!=0}
native_transport_unload_sequence :: proc(slots:[NATIVE_TRANSPORT_CAPACITY]int) -> ([NATIVE_TRANSPORT_CAPACITY]int,int) {
 result:[NATIVE_TRANSPORT_CAPACITY]int;count:=0
 for i:=NATIVE_TRANSPORT_CAPACITY-1;i>=0;i-=1 {if slots[i]>=0 {result[count]=slots[i];count+=1}}
 return result,count
}

// 004ee820 calls 004e2e40 with size 1x1, limit 6 and a required REGM value
// taken from the carrier anchor. A failed search retains its passenger.
// The candidate callback checks one anchor SQM, not a new footprint planner.
native_transport_unload_tile :: proc(world:^Pud,assets:^Unit_Assets,motions:[]Native_Motion,alive:[]bool,passenger,carrier:int) -> (int,int,bool) {
 if passenger<0 || passenger>=len(world.units) || carrier<0 || carrier>=len(world.units) || passenger>=len(motions) || carrier>=len(motions) || len(world.region_ids)!=world.width*world.height {return 0,0,false}
 kind:=int(unit_base_kind(world.units[passenger].kind))
 if kind>=len(assets.rules) {return 0,0,false}
 x,y:=motion_tile_anchor(motions[carrier],world.units[carrier],assets)
 if x<0 || y<0 || x>=world.width || y>=world.height {return 0,0,false}
 region:=int(world.region_ids[y*world.width+x])
 return native_builder_reposition_tile(world,assets,assets.rules[kind].movement_class,x,y,x,y,1,1,passenger,motions,alive,6,region)
}

