package warcraft2

// 004a9510/004a9810/004b4730/004a8e00. Inputs model the original entity
// bytes explicitly so the decision rules can be checked without a renderer.
Native_Target :: struct {kind,owner: u8, x,y: int, runtime_flags,status,visible,excluded: u8}
NATIVE_TARGET_ORDER_FLAGS :: [18]u16{0,0,5258,4,518,526,4,5262,0,268,8197,300,2894,130,2,2306,6402,284}

native_target_mask :: proc(attacker,victim: Unit_Rule,runtime_flags: u8,terrain: u16) -> u32 {
 if runtime_flags&4!=0 {return u32(attacker.target_mask&4)}
 if attacker.flags&0x40!=0 {return victim.flags&0x10808}
 if victim.flags&0x400!=0 && terrain&2!=0 {return u32(attacker.target_mask&3)}
 return u32(attacker.target_mask&2) if runtime_flags&8!=0 else u32(attacker.target_mask&1)
}
native_target_distance :: proc(x,y: int,target: Native_Target,rule: Unit_Rule) -> int {
 tx,ty:=target.x,target.y
 if rule.flags&0x20!=0 {
  half_w,half_h:=rule.footprint_w>>1,rule.footprint_h>>1
  if tx<x {tx+=half_w;if tx+half_w<=x {tx+=half_w-((~rule.footprint_w)&1)}}
  if ty<y {ty+=half_h;if ty+half_h<=y {ty+=half_h-((~rule.footprint_h)&1)}}
 }
 return max(abs(tx-x),abs(ty-y))&0xffff
}
native_target_priority :: proc(assets:^Unit_Assets,attacker,target:Native_Target,hostile:bool,weapon_range,minimum:int,terrain:u16,enhanced:bool) -> int {
 if !hostile || int(attacker.kind)>=len(assets.rules) || int(target.kind)>=len(assets.rules) || target.status&15!=0 {return 0}
 bit:=u8((u32(1)<<u32(attacker.owner&31))&255)
 if target.excluded&bit!=0 {return 0}
 if enhanced && attacker.owner>7 {if target.visible==0 {return 0}}
 else if target.visible&bit==0 {return 0}
 ar,tr:=assets.rules[attacker.kind],assets.rules[target.kind]
 if native_target_mask(ar,tr,target.runtime_flags,terrain)==0 || ar.flags&2!=0 && tr.flags&0x80002==2 {return 0}
 distance:=native_target_distance(attacker.x,attacker.y,target,tr)&255
 if distance<minimum {return 0}
 score:=0
 if tr.flags&0x80000!=0 {
  score=0x10000
  if distance<=weapon_range {score=0x30000 if tr.flags&0x42!=0 else 0x20000}
 }
 return max(1,score+tr.target_priority-((distance*distance)>>2))
}
native_target_weapon_range :: proc(rule:Unit_Rule,range_upgrade:bool) -> int {
 range:=rule.sight_range
 if (rule.kind==18 || rule.kind==19) && range_upgrade {range+=1}
 return range&255
}
native_acquire_target :: proc(assets:^Unit_Assets,attacker:Native_Target,targets:[]Native_Target,hostile:[16]bool,terrain:[]u16,width,height,order,prior:int,computer,range_upgrade,restricted,enhanced:bool) -> int {
 if int(attacker.kind)>=len(assets.rules) || order<0 || order>=len(NATIVE_TARGET_ORDER_FLAGS) {return -1}
 rule:=assets.rules[attacker.kind];order_flags:=NATIVE_TARGET_ORDER_FLAGS;flags:=order_flags[order]
 special:=enhanced && flags&0x2000!=0
 previous:=prior>=0 && prior<len(targets) && rule.flags&0x1f!=0 && targets[prior].status&15==0
 if !previous && flags&2==0 && !special {return -1}
 range:=native_target_weapon_range(rule,range_upgrade)
 minimum:=0
 if rule.weapon_type!=0x1d && rule.weapon_type>=0 && rule.weapon_type<len(PROJECTILE_CLASS_MIN_TRAVEL) {minimum=max(0,int(PROJECTILE_CLASS_MIN_TRAVEL[rule.weapon_type])-1)}
 radius:=range
 if !restricted {if computer {radius=rule.acquire_computer} else if flags&0x404==4 {radius=rule.acquire_human}}
 extra:=1 if rule.flags&0x100000!=0 else 0
 left,right:=max(0,attacker.x-radius),min(width-1,attacker.x+radius+extra)
 top,bottom:=max(0,attacker.y-radius),min(height-1,attacker.y+radius+extra)
 // 004a9610 searches an anchor-Y-sorted list starting at top-3. Preserve
 // the caller's order for equal scores; equal-Y list upkeep is separate.
 has_candidates:=false
 for target in targets {if target.status&7==0 && target.y>=max(0,top-3) && target.y<=bottom {has_candidates=true;break}}
 if !has_candidates {return -1}
 best,score:=-1,0
 if prior>=0 && prior<len(targets) && !restricted {
  target:=targets[prior]
  if int(target.kind)<len(assets.rules) && target.owner<16 {
   cell:=target.y*width+target.x;tile:u16
   if target.x>=0 && target.x<width && target.y>=0 && target.y<height && cell<len(terrain) {tile=terrain[cell]}
   score=native_target_priority(assets,attacker,target,hostile[target.owner],range,minimum,tile,enhanced)
   if score>0 {best=prior}
  }
 }
 for target,index in targets {
  if int(target.kind)>=len(assets.rules) || target.owner>=16 {continue}
  tr:=assets.rules[target.kind]
  if target.x+tr.footprint_w-1<left || target.x>right || target.y+tr.footprint_h-1<top || target.y>bottom || target.y<max(0,top-3) {continue}
  cell:=target.y*width+target.x;tile:u16
  if target.x>=0 && target.x<width && target.y>=0 && target.y<height && cell<len(terrain) {tile=terrain[cell]}
  candidate:=native_target_priority(assets,attacker,target,hostile[target.owner],range,minimum,tile,enhanced)
  if candidate>score && (!special || rule.flags&8==0 || tr.flags&0x10808!=0) {best,score=index,candidate}
 }
 return best
}
