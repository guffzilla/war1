"""Original wall accumulation, cross splash, terrain stages and null-target rolls.

Point arithmetic and full table/region mutations execute unchanged. The small
accumulator matrix captures wall-transition calls; complete-map cases run those
callees too. Impact routing captures unit damage, effects and sound dependencies.
"""
import argparse,hashlib,json,random,struct
from pathlib import Path
from native_oracle import NativeOracle
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP
IDENTITY="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162"
ERAS=[("Forest","nf"),("Iceland","ni"),("Swamp","ns"),("XSwamp","nx")]

def setup(o):
 tiles,flags,regions,occupancy,air=[o.HEAP+i for i in (0x10000,0x12000,0x14000,0x18000,0x1a000)]
 for at,p in [(0x91ad68,tiles),(0x91ad58,flags),(0x91ad7c,regions),(0x91ad6c,occupancy),(0x91ad70,air)]:o.write(at,"I",p)
 o.write(0x918d10,"H",8)
 return tiles,flags,regions

def load_units(o,exe):
 blob=(exe.parent/"data/Rez/unitdata.dat").read_bytes();offset=0
 for i in range(128):
  destination,width,count=o.read(0x8c0150+i*12,"III")
  if destination==0:break
  length=width*count;o.uc.mem_write(destination,blob[offset:offset+length]);offset+=length
 assert offset==len(blob)==5948
 for address,size in [(0x91b270,1),(0x918bfc,0x100),(0x918bec,0x100),(0x918c1c,0x100),(0x918c3c,0x100),(0x918c9c,0x100),(0x918cac,0x100)]:o.uc.mem_write(address,bytes(size))
 return blob

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument("--exe",type=Path,required=True);p.add_argument("--output",type=Path,required=True);a=p.parse_args()
 if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit("Unsupported executable")
 o=NativeOracle(a.exe);tiles,flags,regions=setup(o);calls=[]
 o.uc.mem_write(0x4eba80,b"\xc3")
 def record_transition(uc,address,length,user):
  if address==0x4eba80:calls.append(list(o.read(uc.reg_read(UC_X86_REG_ESP)+4,"II")))
 o.uc.hook_add(UC_HOOK_CODE,record_transition)
 points=[];cell=4*8+4
 for prior in range(20):
  for payload in range(256):
   for terrain in [0,1,4,8,12,128]:
    o.write(tiles+cell*2,"H",16|(prior<<11));o.write(flags+cell*2,"H",terrain);calls.clear()
    o.call(0x4bd850,4,4,payload,timeout_us=0)
    points.append([prior,payload,terrain,o.read(tiles+cell*2,"H")[0],int(bool(calls))])
 # Fresh emulator: full original wall transitions/propagation/region routines.
 o=NativeOracle(a.exe);tiles,flags,regions=setup(o);rng=random.Random(0x4bd850);maps=[];shot=o.HEAP+0x1000
 for era,(folder,prefix) in enumerate(ERAS):
  wall=(a.exe.parent/"data/Art/bgs"/folder/f"{prefix}_wall.bin").read_bytes();o.uc.mem_write(o.HEAP+0x5000,wall[4:]);o.write(0x9347d4,"I",o.HEAP+0x5000);o.write(0x9347dc,"H",16)
  for trial in range(32):
   ts=[];fs=[];rs=[]
   for i in range(64):
    kind=rng.randrange(4)
    ts.append((16+rng.randrange(72))|(rng.randrange(20)<<11) if kind<2 else 102 if kind==2 else 356)
    fs.append(0x9d if kind==0 else 0x99 if kind==1 else 0x81 if kind==2 else 1)
    rs.append(0xfffb if kind<2 else 0xfffe if kind==2 else 0x4000+i%3)
   for address,data in [(tiles,ts),(flags,fs),(regions,rs)]:o.write(address,"64H",*data)
   events=[]
   for visit in range(8):
    x,y=rng.randrange(8),rng.randrange(8);damage=rng.randrange(256);splash=visit%2==1
    events.append(dict(x=x,y=y,damage=damage,splash=splash))
    if splash:
     o.write(shot,"HH",x*32+16,y*32+16);o.write(shot+0x37,"B",damage);o.call(0x4af9e0,shot,0,timeout_us=0)
    else:o.call(0x4bd850,x,y,damage,timeout_us=0)
   maps.append(dict(era=era,tiles=ts,flags=fs,regions=rs,events=events,after_tiles=list(o.read(tiles,"64H")),after_flags=list(o.read(flags,"64H")),after_regions=list(o.read(regions,"64H"))))
 # Original fighter right-click classification for coordinate-only walls.
 contexts=[];context_unit=o.HEAP+0x2800;target_pointer=o.HEAP+0x2900;o.write(target_pointer,"I",0)
 for unit_flags in [0,1,0x80000,0x80001]:
  o.write(context_unit+0x27,"B",0);o.write(0x9185f0,"I",unit_flags)
  for terrain in [0,1,4,8,12,128]:
   o.write(flags+(3*8+4)*2,"H",terrain)
   result=o.call(0x4dc910,context_unit,4,3,target_pointer,timeout_us=0)
   contexts.append(dict(flags=unit_flags,terrain=terrain,command=result&255))
 # Original no-target damage rolls, with the stock unitdata and real RNG.
 blob=load_units(o,a.exe);unit=o.HEAP+0x3000;upgrade_rows=o.read(0x8c03f8,"11I");rolls=[]
 for kind in range(110):
  for scenario in range(7):
   levels=[0]*11
   if scenario in (1,2,3,4,5):levels[[0,1,3,6,10][scenario-1]]=3
   if scenario==6:levels=[3]*11
   for row,level in zip(upgrade_rows,levels):o.uc.mem_write(row,bytes(16));o.write(row,"B",level)
   for doubled in [False,True]:
    for seed in [0,1,0x12345678]:
     o.uc.mem_write(unit,bytes(0x98));o.write(unit+0x27,"B",kind);o.write(unit+0x48,"H",int(doubled));o.write(0x916b58,"I",seed)
     damage=o.call(0x4bd770,unit,timeout_us=0);after=o.read(0x916b58,"I")[0]
     rolls.append(dict(kind=kind,levels=levels,doubled=doubled,seed=seed,damage=damage,after_seed=after))
 # Capture terrain calls made by the original impact handler and cross helper.
 hits=[]
 for addr in [0x4bd850,0x4bd8f0,0x4c7840,0x4af740,0x4afb50]:o.uc.mem_write(addr,b"\xc3");o.uc.ctl_remove_cache(addr,addr+1)
 def record_hit(uc,address,length,user):
  if address==0x4bd850:hits.append([v&0xffff for v in o.read(uc.reg_read(UC_X86_REG_ESP)+4,"III")[:2]]+[o.read(uc.reg_read(UC_X86_REG_ESP)+12,"I")[0]&255])
 o.uc.hook_add(UC_HOOK_CODE,record_hit)
 routes=[];target=o.HEAP+0x3200;o.write(target+0x27,"B",0)
 for weapon in range(32):
  for targeted in [False,True]:
   for payload in [0,1,255]:
    o.uc.mem_write(shot,bytes(0x40));o.write(shot,"HH",4*32+16,3*32+16);o.write(shot+0x34,"B",weapon);o.write(shot+0x37,"B",payload);o.write(shot+0x2c,"I",target if targeted else 0)
    hits.clear();o.call(0x4ae6d0,shot,timeout_us=0)
    routes.append(dict(weapon=weapon,targeted=targeted,damage=payload,hits=list(hits)))
 # Exercise the previously uncovered updater-2 flight/impact boundary.
 o=NativeOracle(a.exe);shot=o.HEAP+0x1000;o.uc.mem_write(0x4dfea0,b"\xc3");transitions=[]
 for weapon in [13,24]:
  for remaining in range(-2,30):
   for seed in [0,1,0x12345678,0xffffffff]:
    o.uc.mem_write(shot,bytes(0x40));o.write(shot,"hh",100,100)
    o.call(0x4ce760,(100<<16)|100,(120<<16)|240,shot+0x18,timeout_us=0)
    o.write(shot+0x20,"h",remaining);o.write(shot+0x24,"hh",17,12);o.write(shot+0x34,"B",weapon);o.write(shot+0x36,"B",2);o.write(0x916b58,"I",seed)
    o.call(0x4ae620,shot,timeout_us=0)
    transitions.append(dict(weapon=weapon,remaining=remaining,seed=seed,x=o.read(shot,"h")[0],y=o.read(shot+2,"h")[0],after_remaining=o.read(shot+0x20,"h")[0],progress=o.read(shot+0x24,"h")[0],frame=o.read(shot+9,"B")[0],state=o.read(shot+0x36,"B")[0],after_seed=o.read(0x916b58,"I")[0]))
 a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,scope=__doc__,points=points,maps=maps,rolls=rolls,routes=routes,transitions=transitions,contexts=contexts)),encoding="utf-8")
 print(f"Recorded {len(points)} wall accumulations, {len(maps)} complete terrain cases, {len(rolls)} null-target damage/RNG rolls and {len(routes)} impact routes, {len(transitions)} flight/impact boundaries and {len(contexts)} context clicks")
if __name__=="__main__":main()
