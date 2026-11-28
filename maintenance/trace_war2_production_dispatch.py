"""Trace real production start and dispatcher visits with installed scripts.

Runs 004ace10, 004eea80, 00484990, 004ed950 and 004ad250 for preconditioned
idle buildings. Display, sound and unrelated path/visibility hooks are stubbed;
external world state and the initial idle phase are supplied. Unitdata and
script identities are recorded. Completion/spawn is outside the captured window.
"""
import argparse,hashlib,json
from pathlib import Path
from unicorn import UC_HOOK_CODE
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY,load_units

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--exe',type=Path,required=True);p.add_argument('--script',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--shortened-completion',action='store_true');p.add_argument('--extended',action='store_true');a=p.parse_args()
 if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit('Unsupported executable')
 o=NativeOracle(a.exe);unitdata=load_units(o,a.exe);script=a.script.read_bytes();actor=o.HEAP+0x1000;script_at=o.HEAP+0x10000;stub=o.HEAP+0x5000
 o.uc.mem_write(stub,b'\xc3');o.uc.mem_write(stub+0x10,b'\xb8\x01\x00\x00\x00\xc3');o.uc.mem_write(stub+0x20,b'\x31\xc0\xc3');o.uc.mem_write(script_at,script);o.write(0x9340b8,'I',script_at)
 o.write(0x91c704,'I',actor);o.write(0x91c700,'I',o.HEAP+0x3000);o.write(0x91bfb8,'I',1);o.write(0x91bfbc,'I',0);o.write(0x91c594,'H',0)
 for addr in (0x4ef480,0x4f0c40,0x4c7f20,0x4c7d10,0x4c7d30,0x4a8970,0x4ecdb0,0x4eaa50,0x4c95d0,0x58ab00,0x4e8150,0x4d3160,0x7e91e5):o.uc.mem_write(addr,b'\xc3')
 for i in range(16):o.write(0x8c08b0+i*4,'I',stub)
 training_preflight=o.read(0x8c0520,'I')[0];training_completion=o.read(0x8c0530,'I')[0];research_completion=o.read(0x8c0534,'I')[0]
 visits=[0]
 def visit(uc,address,size,user):visits[0]+=1
 o.uc.hook_add(UC_HOOK_CODE,visit,begin=0x4ad250,end=0x4ad250)
 def motion():
  x,y,pc,flags,wait,state,frame,direction,sound=o.read(actor,'hhH6B')
  return dict(x=x,y=y,pc=pc,flags=flags,wait=wait,state=state,frame=frame,direction=direction,sound=sound)
 cases=[]
 # Research preflight is isolated: permit the job and supply its cost/duration.
 o.write(0x8c0514,'I',stub+0x10);o.write(0x8c0524,'I',stub+0x20)
 producers=[(60,0,0),(61,1,0),(74,2,0),(75,3,0),(82,0,1),(83,2,1),(76,4,1),(77,6,1)]
 if a.extended:producers.extend(((68,14,0),(69,15,0),(70,42,0),(71,43,0),(72,26,0),(73,27,0),(80,10,0),(81,11,0),(62,32,1),(63,32,1),(80,37,1),(81,45,1)))
 for kind,item,category in producers:
  for owner in (0,3):
   for phase in (0,1,3,7,13):
    o.write(0x8c0520,'I',training_preflight);o.write(0x8c0530,'I',training_completion);o.write(0x8c0534,'I',research_completion)
    o.uc.mem_write(actor,bytes(0x98));o.write(actor,'hh',256,256);o.write(actor+0x27,'B',kind);o.write(actor+0x2c,'B',owner);o.write(actor+0x1e,'H',0x80);o.write(actor+0x2e,'BB',2,60);o.write(actor+0x8d,'B',60);o.write(actor+0x22,'H',5000)
    o.write(0x91b50c+owner*2,'H',100);o.write(0x91b38c+owner*2,'H',0);o.write(0x91b6ac+owner*2,'H',0)
    for bank in (0x919128,0x9190e8,0x919168):o.write(bank+owner*4,'I',1000000)
    o.call(0x4dfee0,actor,2)
    for _ in range(phase):o.call(0x4eea80)
    if category==1:
     o.write(0x91aab0,'H',100)
     for cost in (0x91aab4,0x91aab8,0x91aabc):o.write(cost,'I',0)
    if not o.call(0x4ace10,actor,item,category,timeout_us=0):raise ValueError(('start rejected',kind,item,category,owner,phase))
    if a.shortened_completion:
     o.write(actor+0x70,'H',2)
     o.write(0x8c0520+category*4,'I',stub+0x20);o.write(0x8c0530+category*4,'I',stub)
    start=motion();duration=o.read(actor+0x70,'H')[0];frames=[]
    for tick in range(64):
     before=visits[0];o.call(0x4eea80)
     frames.append(dict(motion=motion(),visited=bool(visits[0]-before),progress=o.read(actor+0x6e,'H')[0],active=bool(o.read(actor+0x1c,'H')[0]&0x10)))
    cases.append(dict(kind=kind,item=item,category=category,owner=owner,idle_phase=phase,duration=duration,start=start,frames=frames))
 a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,unitdata_sha256=hashlib.sha256(unitdata).hexdigest(),script_sha256=hashlib.sha256(script).hexdigest(),shortened_completion=a.shortened_completion,cases=cases)))
 print(f'PASS captured {len(cases)} production starts and {len(cases)*64} dispatcher updates; idle phase supplied, callbacks stubbed, shortened={a.shortened_completion}')

if __name__=='__main__':main()
