package main
import "core:encoding/json"
import "core:fmt"
import "core:os"
import w "../../games/warcraft2"

State :: struct {
 goal,origin,memory_origin,memory_goal:[2]int,
 remembered,cooldown,queued,cache_index:u8,target,extra:u32,
}
Admission :: struct {using state:State,kind:u8,enhanced:bool,sx,sy,tx,ty:int,flags,regions:[]u16}
Resume :: struct {using state:State,kind:u8,enhanced:bool,x,y:int,before_cooldown:u8}
Tables :: struct {masks:[4]u16,kind_flags:[110]u32,order_flags:u16,arrival_range:u8}

// Compare the connected command/callback functions as well as the pure helpers.
// Runtime uses the enhanced game initialization; legacy mode stays a pure check.
runtime_case :: proc(tables:Tables,flags,regions:[]u16,kind:u8,x,y,tx,ty:int,admission,arrival:^State,resume:^Resume) -> bool {
 units:=[1]w.Placed_Unit{{kind=kind,x=u16(x),y=u16(y)}}
 rules:[110]w.Unit_Rule;rules[kind]={kind=int(kind),flags=tables.kind_flags[kind],footprint_w=1,footprint_h=1}
 motions:=[1]w.Native_Motion{{x=i16(x*32+16),y=i16(y*32+16)}}
 alive:=[1]bool{true};orders:[1]w.Move_Order;attacks:[1]w.Attack_Order;build:[1]w.Build_Order;harvest:[1]w.Harvest_Order
 masks:=tables.masks
 m:=w.Match_State{world=w.Pud{width=32,height=32,units=units[:],terrain_flags=flags,region_ids=regions},assets=w.Unit_Assets{rules=rules[:],movement_masks=masks[:]},motions=motions[:],alive=alive[:],orders=orders[:],attacks=attacks[:],build_orders=build[:],harvest_orders=harvest[:]}
 defer w.move_order_clear(&orders[0])
 matches :: proc(m:^w.Match_State,s:State) -> bool {
  a,o:=m.attacks[0],m.orders[0]
  return o.native_point && o.native_order==5 && o.native_goal_x==i16(s.goal[0]) && o.native_goal_y==i16(s.goal[1]) && a.native_patrol && a.origin_x==i16(s.memory_origin[0]) && a.origin_y==i16(s.memory_origin[1]) && a.goal_x==i16(s.memory_goal[0]) && a.goal_y==i16(s.memory_goal[1]) && a.resume_cooldown==s.cooldown && !a.point_idle && !a.resume_pending
 }
 if admission!=nil {
  if !w.start_tactical_order(&m.world,&m.assets,m.motions,m.alive,m.orders,m.attacks,m.build_orders,m.harvest_orders,0,tx,ty,.PATROL) || !matches(&m,admission^) {return false}
  motions[0].x,motions[0].y=i16(admission.goal[0]*32+16),i16(admission.goal[1]*32+16)
  w.match_patrol_arrive(&m,0)
  return matches(&m,arrival^)
 }
 c:=resume^
 attacks[0]={target=-1,tactical=.PATROL,native_patrol=true,origin_x=6,origin_y=8,goal_x=28,goal_y=20,point_idle=true,resume_pending=true,resume_cooldown=c.before_cooldown}
 w.match_patrol_resume(&m,0)
 if c.before_cooldown==0 {return matches(&m,c.state)}
 return !orders[0].active && attacks[0].point_idle && !attacks[0].resume_pending && attacks[0].resume_cooldown==c.before_cooldown && attacks[0].origin_x==6 && attacks[0].origin_y==8 && attacks[0].goal_x==28 && attacks[0].goal_y==20
}

main :: proc() {
 if len(os.args)!=2 {os.exit(2)}
 raw,err:=os.read_entire_file(os.args[1],context.temp_allocator);if err!=nil {os.exit(1)}
 trace:struct {
  source_sha256:string,tables:Tables,
  flags,regions:[]u16,admissions:[]Admission,arrivals:[]State,resumes:[]Resume,
 }
 if json.unmarshal(raw,&trace,allocator=context.temp_allocator)!=nil || trace.source_sha256!="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162" || len(trace.admissions)!=576 || len(trace.arrivals)!=576 || len(trace.resumes)!=288 || trace.tables.order_flags!=0x20e || trace.tables.arrival_range!=0 {os.exit(1)}
 clipped,connected_admissions,connected_resumes:=0,0,0
 for &c,i in trace.admissions {
  world:=w.Pud{width=32,height=32,terrain_flags=c.flags,region_ids=c.regions}
  flags:=trace.tables.kind_flags[c.kind]
  x,y:=w.native_point_move_goal(&world,trace.tables.masks[0],flags,c.sx,c.sy,c.tx,c.ty)
  remember:=w.native_patrol_remembers(flags,c.tx-c.sx,c.ty-c.sy,c.enhanced)
  expected:=State{goal={x,y},origin={c.sx,c.sy},remembered=60,queued=5,cache_index=20}
  if remember {expected.memory_origin={c.sx,c.sy};expected.memory_goal={c.tx,c.ty};expected.remembered=5}
  if c.state!=expected {fmt.eprintln("Patrol admission differs",i,c.state,expected);os.exit(1)}
  if x!=c.tx || y!=c.ty {clipped+=1}
  a:=trace.arrivals[i]
  ax,ay:=w.native_point_move_goal(&world,trace.tables.masks[0],flags,x,y,c.sx,c.sy)
  expected.goal={ax,ay};expected.origin={x,y}
  if w.native_patrol_remembers(flags,c.sx-x,c.sy-y,c.enhanced) {
   expected.memory_origin={x,y};expected.memory_goal={c.sx,c.sy};expected.remembered=5
  }
  if a!=expected {fmt.eprintln("Patrol supplied arrival differs",i,a,expected);os.exit(1)}
  if c.enhanced && w.hud_combat_card_kind(c.kind) {
   connected_admissions+=1
   if !runtime_case(trace.tables,c.flags,c.regions,c.kind,c.sx,c.sy,c.tx,c.ty,&c.state,&a,nil) {fmt.eprintln("Connected Patrol admission/arrival differs",i);os.exit(1)}
  }
 }
 world:=w.Pud{width=32,height=32,terrain_flags=trace.flags,region_ids=trace.regions}
 for &c,i in trace.resumes {
  resume:=w.native_patrol_resume(c.before_cooldown,c.enhanced)
  expected:=State{goal={16,16},origin={3,4},memory_origin={6,8},memory_goal={28,20},remembered=5,cooldown=resume.cooldown,queued=2,cache_index=7,extra=0x12345678}
  if resume.resume {
   expected.goal[0],expected.goal[1]=w.native_point_move_goal(&world,trace.tables.masks[0],trace.tables.kind_flags[c.kind],c.x,c.y,28,20)
   expected.origin={6,8};expected.queued=5;expected.cache_index=20;expected.extra=0
  }
  if c.state!=expected {fmt.eprintln("Patrol remembered resume differs",i,c.state,expected);os.exit(1)}
  if c.enhanced {
   connected_resumes+=1
   if !runtime_case(trace.tables,trace.flags,trace.regions,c.kind,c.x,c.y,0,0,nil,nil,&c) {fmt.eprintln("Connected Patrol resume differs",i);os.exit(1)}
  }
 }
 if clipped==0 || connected_admissions!=192 || connected_resumes!=144 {os.exit(1)}
 fmt.println("PASS 576 Patrol admissions/clips, 576 supplied arrival swaps (no captures), 288 remembered resume paths (script initialization captured); not full dispatcher")
 fmt.println("PASS connected enhanced-mode Odin paths: 192 card-supported admissions, 192 supplied arrivals, 144 supplied resume/cooldown cases")
}
