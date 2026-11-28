package warcraft2

Native_Food_Count :: struct {used,capacity:int}

// Entity accounting in 004b52d0, 004b50e0 and 004b5160. Capacity is raw
// here; the enhanced training gate and HUD independently cap it at 200.
native_food_contribution :: proc(assets:^Unit_Assets,kind:u8,ready:bool) -> Native_Food_Count {
 if int(kind)>=len(assets.rules) {return {}}
 result:Native_Food_Count
 if assets.rules[kind].flags&0x20==0 {result.used=1}
 if ready {
  if kind==55 || kind==56 || kind==57 {result.used-=1}
  if kind==58 || kind==59 {result.capacity=4}
  if kind==74 || kind==75 || kind==88 || kind==89 || kind==90 || kind==91 {result.capacity=1}
 }
 return result
}

native_food_for_units :: proc(world:^Pud,assets:^Unit_Assets,living:[]bool,construction:[]Construction_State,owner:int,match:^Match_State=nil) -> Native_Food_Count {
 result:Native_Food_Count
 if owner<0 || owner>=16 {return result}
 for unit,i in world.units {
  if int(unit.owner)!=owner || unit_is_start_location_marker(unit.kind) {continue}
  present:=i>=len(living) || living[i]
  if match!=nil {present=match_unit_living(match,i)}
  if !present {continue}
  ready:=i>=len(construction) || !construction[i].active || construction[i].complete
  part:=native_food_contribution(assets,unit.kind,ready)
  result.used+=part.used;result.capacity+=part.capacity
 }
 return result
}

native_food_for_match :: proc(m:^Match_State,owner:int) -> Native_Food_Count {
 return native_food_for_units(&m.world,&m.assets,m.alive,m.construction,owner,m)
}

// 004ac610 tests food before affordability, only for products below 58.
// Queued products are not reservations. 004ad250 ignores this callback's
// warning on completion, so capacity loss never blocks an accepted product.
native_training_food_allowed :: proc(item:u8,food:Native_Food_Count,enhanced:bool=true) -> bool {
 if item>=58 {return true}
 capacity:=min(food.capacity,200) if enhanced else food.capacity
 return food.used<capacity
}
