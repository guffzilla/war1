"""Trace 004a8a10's acquisition dispatch, worker order-10 retaliation, and
004a9260's victim-side first-aggressor assignment. Scanning, AI economy, nearby
ally assistance and route/animation setup are replaced by call capture. These
cases establish branch decisions, not native AI/dispatcher/path timing.
"""
import argparse, hashlib, json, struct, random
from pathlib import Path
from native_oracle import NativeOracle
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP

IDENTITY='1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162'
SCAN,RETAL,INVALID,WORKER,TANKER,SETUP=0x4a8e00,0x4a8bb0,0x4a9090,0x4dad80,0x4db3b0,0x4ef210

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--exe',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
 if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit('Unsupported executable')
 o=NativeOracle(a.exe)
 def patch(address,data):
  o.uc.mem_write(address,data);o.uc.ctl_remove_cache(address,address+len(data))
 blob=(a.exe.parent/'data/Rez/unitdata.dat').read_bytes()
 flags=[struct.unpack_from('<I',blob,5254+k*4)[0] for k in range(110)]
 for k,v in enumerate(flags):o.write(0x9185f0+k*4,'I',v)
 unit,candidate,aggressor=o.HEAP+0x1000,o.HEAP+0x1200,o.HEAP+0x1400
 original_retaliation=bytes(o.uc.mem_read(RETAL,8));events=[]
 for address in (RETAL,INVALID,WORKER,TANKER,SETUP):patch(address,b'\x31\xc0\xc3')
 def capture(uc,address,size,user):
  if address in (SCAN,RETAL,INVALID,WORKER,TANKER,SETUP):
   args=o.read(uc.reg_read(UC_X86_REG_ESP)+4,'IIIII' if address==SETUP else 'I')
   events.append(dict(destination=address,args=list(args)))
 o.uc.hook_add(UC_HOOK_CODE,capture)
 cases=[]
 # Every stock kind against every candidate class. Empty/same-target and
 # invisibility/AI/enhanced-state gates have their own complete kind sweep.
 inputs=[]
 for kind in range(110):
  for victim in range(110):inputs.append((kind,victim,False,False,False,True,True,False,False))
  for invisible in (False,True):
   for computer in (False,True):
    for enhanced in (False,True):
     for remembered in (False,True):
      for present,same,invalid in ((False,False,False),(True,True,False),(True,False,True)):
       inputs.append((kind,0,invisible,computer,remembered,enhanced,present,same,invalid))
 for kind,victim,invisible,computer,remembered,enhanced,present,same,invalid in inputs:
  o.uc.mem_write(unit,bytes(0x100));o.uc.mem_write(candidate,bytes(0x100))
  o.write(unit+0x27,'B',kind);o.write(candidate+0x27,'B',victim)
  o.write(unit+0x44,'h',2000 if invisible else 0)
  o.write(unit+0x54,'I',aggressor if invalid else 0)
  o.write(unit+0x88,'I',candidate if same else 0)
  o.write(unit+0x8d,'B',10 if remembered else 60)
  o.write(0x918cac,'B',int(computer));o.write(0x91c178,'I',int(enhanced))
  patch(0x4a9810,b'\x31\xc0\xc3' if invalid else b'\xb8\x01\x00\x00\x00\xc3')
  patch(SCAN,b'\xb8'+struct.pack('<I',candidate if present else 0)+b'\xc3')
  events.clear();o.call(0x4a8a10,unit,0x4d84b0,timeout_us=0)
  cases.append(dict(kind=kind,victim=victim,invisible=invisible,computer=computer,remembered=remembered,enhanced=enhanced,present=present,same=same,invalid=invalid,calls=list(events)))

 # Restore the original retaliation body. At order 10, workers retaliate
 # against a worker aggressor; other threat types do not trigger idle fleeing.
 patch(RETAL,original_retaliation);worker_cases=[]
 for kind in (2,3):
  for threat in range(110):
   for present in (False,True):
    o.uc.mem_write(unit,bytes(0x100));o.uc.mem_write(aggressor,bytes(0x100))
    o.write(unit+0x27,'B',kind);o.write(unit+0x2e,'B',10)
    o.write(unit+0x54,'I',aggressor if present else 0);o.write(aggressor+0x27,'B',threat)
    o.write(0x918cac,'B',0)
    events.clear();o.call(RETAL,unit,timeout_us=0)
    setups=[e for e in events if e['destination']==SETUP]
    worker_cases.append(dict(kind=kind,threat=threat,present=present,attack=bool(setups),callback=setups[0]['args'][4] if setups else 0))

 # Observe only the victim's +54 assignment. The original neighborhood scan
 # is suppressed; nearby same-owner helpers are deliberately outside scope.
 patch(0x4a9610,b'\x31\xc0\xc3');patch(0x4ccc50,b'\xc3')
 o.uc.mem_write(0x919578,bytes(256));o.write(0x919578,'B',1)
 remembered=[]
 for attacker in range(110):
  for status in (0,1,2,3):
   for hostile in (False,True):
    for active in (False,True):
     for previous in (0,1,2): # none, live, dead
      o.uc.mem_write(unit,bytes(0x100));o.uc.mem_write(aggressor,bytes(0x100));o.uc.mem_write(candidate,bytes(0x100))
      o.write(unit+0x1e,'B',0 if active else 8);o.write(unit+0x27,'B',2)
      o.write(unit+0x54,'I',candidate if previous else 0)
      o.write(candidate+0x1e,'B',1 if previous==2 else 0)
      o.write(aggressor+0x27,'B',attacker);o.write(aggressor+0x2c,'B',1 if hostile else 0)
      o.write(0x918cac,'B',status)
      o.call(0x4a9260,unit,aggressor,timeout_us=0)
      pointer=o.read(unit+0x54,'I')[0]
      remembered.append(dict(attacker=attacker,status=status,hostile=hostile,active=active,previous=previous,result=1 if pointer==aggressor else 2 if pointer==candidate else 0))
 # Restore and execute retaliation with the original RNG and direction tables.
 # Only destination setup is captured; no movement/path algorithm is replaced
 # by an assumed result in these cases.
 flee=[];rng=random.Random(0x4a8bb0)
 for i in range(2048):
  kind=rng.choice([2,3,10,11]);status=rng.randrange(4);order=rng.choice([2,3,7,10,23,27])
  width=rng.choice([32,64,128]);x,y=rng.randrange(width),rng.randrange(width)
  runtime_flags=rng.choice([0,2,4,8,10]);facing=rng.randrange(8);seed=rng.randrange(2**32);targeted=bool(rng.randrange(2))
  o.uc.mem_write(unit,bytes(0x100));o.uc.mem_write(aggressor,bytes(0x100))
  o.write(unit+0x18,'HH',x,y);o.write(unit+0x1c,'H',runtime_flags);o.write(unit+0x27,'B',kind);o.write(unit+0x2e,'B',order)
  o.write(unit+0x54,'I',aggressor);o.write(unit+0x88,'I',candidate if targeted else 0)
  o.write(aggressor+10,'B',facing);o.write(aggressor+0x27,'B',1)
  o.write(0x918cac,'B',status);o.write(0x918d10,'H',width);o.write(0x916b58,'I',seed)
  events.clear();result=o.call(RETAL,unit,timeout_us=0)
  setups=[e for e in events if e['destination']==SETUP]
  flee.append(dict(kind=kind,status=status,order=order,width=width,x=x,y=y,runtime_flags=runtime_flags,facing=facing,seed=seed,targeted=targeted,
      fled=bool(result),goal_x=setups[0]['args'][1]&65535 if setups else 0,goal_y=setups[0]['args'][2]&65535 if setups else 0,
      after_seed=o.read(0x916b58,'I')[0],threat_cleared=o.read(unit+0x54,'I')[0]==0))
 a.output.parent.mkdir(parents=True,exist_ok=True)
 a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,flags=flags,cases=cases,workers=worker_cases,remembered=remembered,flee=flee,scope=__doc__)),encoding='utf-8')
 print(f'Recorded {len(cases)} acquisition policies, {len(worker_cases)} worker retaliation decisions and {len(remembered)} first-aggressor assignments and {len(flee)} flee decisions')

if __name__=='__main__':main()
