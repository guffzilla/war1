"""Original completed-wall terrain stamping, connections and completion ordering.

004eb9d0/004eb6e0 and terrain queries run unchanged. Completion cases execute
004ed4e0 with worker exit, entity retirement, counters, sound and script setup
captured; the terrain stamp itself remains original. No full containment or
entity-death scheduling equivalence is claimed.
"""
import argparse,hashlib,json,random,struct
from pathlib import Path
from native_oracle import NativeOracle
from trace_war2_wall_damage import load_units,ERAS,IDENTITY
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP

def setup(o):
 tiles,flags,regions=[o.HEAP+i for i in (0x10000,0x12000,0x14000)]
 for a,v in [(0x91ad68,tiles),(0x91ad58,flags),(0x91ad7c,regions)]:o.write(a,"I",v)
 o.write(0x918d10,"H",8);o.write(0x9347dc,"H",16)
 return tiles,flags,regions

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument("--exe",type=Path,required=True);p.add_argument("--output",type=Path,required=True);a=p.parse_args()
 if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit("Unsupported original executable")
 o=NativeOracle(a.exe);tiles,flags,regions=setup(o);connections=[];center=3*8+3
 offsets=[(0,1),(1,0),(0,-1),(-1,0)]
 for tile in range(16,102):
  for damage in [0,1,19]:
   for mask in range(16):
    for terrain in [0,1,0x81,0x95,0x99,0x9d]:
     o.uc.mem_write(flags,bytes(128));o.write(flags+center*2,"H",terrain);word=tile|(damage<<11);o.write(tiles+center*2,"H",word)
     for i,(dx,dy) in enumerate(offsets):o.write(flags+((3+dy)*8+3+dx)*2,"H",12 if mask&(1<<i) else 0)
     o.call(0x4eb6e0,3,3,timeout_us=0)
     connections.append([word,mask,terrain,o.read(tiles+center*2,"H")[0]])
 rng=random.Random(0x4eb9d0);maps=[];unit=o.HEAP+0x1000
 for era in range(4):
  for trial in range(32):
   ts=[(16+rng.randrange(72))|(rng.randrange(20)<<11) for _ in range(64)]
   fs=[rng.choice([1,0x95,0x99,0x9d]) for _ in range(64)];rs=[0x4000+i%3 for i in range(64)]
   for address,data in [(tiles,ts),(flags,fs),(regions,rs)]:o.write(address,"64H",*data)
   events=[]
   for visit in range(8):
    x,y=[(0,0),(7,7),(0,4),(7,4),(4,0),(4,7),(3,3),(4,3)][visit]
    owner=rng.randrange(8);side=rng.randrange(3);status=rng.randrange(4)
    o.write(unit+0x18,"HH",x,y);o.write(unit+0x2c,"B",owner);o.write(0x9191b0+owner,"B",side);o.write(0x918cac+owner,"B",status)
    o.call(0x4eb9d0,unit,timeout_us=0);events.append(dict(x=x,y=y,side=side,status=status))
   maps.append(dict(era=era,tiles=ts,flags=fs,regions=rs,events=events,after_tiles=list(o.read(tiles,"64H")),after_flags=list(o.read(flags,"64H")),after_regions=list(o.read(regions,"64H"))))
 # Original construction-completion wrapper, with dependency captures.
 o=NativeOracle(a.exe);blob=load_units(o,a.exe);tiles,flags,regions=setup(o)
 unit=o.HEAP+0x1000;worker=o.HEAP+0x3000;exit_result=o.HEAP+0x7000;events=[]
 stubs=[0x4c7770,0x4dfee0,0x4b5730,0x4b52d0,0x4e8150,0x4c77b0,0x4c96a0,0x4eaa50,0x4c95d0,0x4ee380]
 for address in stubs:o.uc.mem_write(address,b"\xc3")
 o.uc.mem_write(0x4ee9f0,b"\xa1"+struct.pack("<I",exit_result)+b"\xc3")
 def capture(uc,address,length,user):
  if address in [0x4c77b0,0x4ee9f0,0x4ee380,0x4eb9d0]:events.append(address)
  if address==0x4ee380:
   ptr=o.read(uc.reg_read(UC_X86_REG_ESP)+4,"I")[0];f=o.read(ptr+0x1e,"H")[0];o.write(ptr+0x1e,"H",(f&~15)|2)
 o.uc.hook_add(UC_HOOK_CODE,capture)
 o.write(0x91c178,"I",1);o.write(0x91b270,"B",2);o.write(0x91c704,"I",worker);o.write(0x918ccd,"B",15)
 completion=[]
 for kind in [58,103,104]:
  for side in [0,1]:
   for status in [0,1]:
    for succeeds in [False,True]:
     for contained in [False,True]:
      for phase in [0,1,2]:
       o.uc.mem_write(unit,bytes(0x98));o.uc.mem_write(worker,bytes(0x98));o.write(unit+0x27,"B",kind);o.write(unit+0x18,"HH",3,3)
       rate=max(1,blob[2006+kind]);o.write(unit+0x84,"H",(rate+1)*12 if phase==1 else 0);o.write(unit+0x88,"HH",1,0);o.write(unit+0x22,"H",40);o.write(unit+0x1e,"H",2 if phase==2 else 0)
       o.write(worker+0x27,"B",2);o.write(worker+0x1e,"H",8 if contained else 0);o.write(worker+0x88,"I",unit);o.write(worker+0x2e,"BB",14,60)
       o.write(0x91bfb8,"I",1);o.write(0x9191b0,"B",side);o.write(0x918cac,"B",status);o.write(exit_result,"I",int(succeeds))
       o.write(tiles,"64H",*([356]*64));o.write(flags,"64H",*([1]*64));o.write(regions,"64H",*([0x4000]*64))
       events.clear();o.call(0x4ed4e0,unit,timeout_us=0)
       first=events[:]
       if kind in [103,104] and phase==1:
        events.clear();o.call(0x4ed4e0,unit,timeout_us=0);assert not events,"Retired wall completed twice"
       completion.append(dict(kind=kind,side=side,status=status,succeeds=succeeds,contained=contained,phase=phase,events=first,retired=bool(o.read(unit+0x1e,"H")[0]&2),hidden=bool(o.read(unit+0x1e,"H")[0]&8),worker_order=o.read(worker+0x2e,"B")[0],worker_target_cleared=o.read(worker+0x88,"I")[0]==0,tile=o.read(tiles+center*2,"H")[0],flags=o.read(flags+center*2,"H")[0]))
 a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,scope=__doc__,connections=connections,maps=maps,completion=completion)),encoding="utf-8")
 print(f"Recorded {len(connections)} original connections, {len(maps)} complete stamping maps and {len(completion)} completion-order cases")
if __name__=="__main__":main()
