"""Trace individual original production visits, with completion callbacks stubbed.

This captures 004ad250 arithmetic and completion boundaries, not when the
original dispatcher invokes it or the behavior of the completion callbacks.
"""
import argparse, hashlib, json
from pathlib import Path
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--exe',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
 if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit('Unsupported original executable')
 o=NativeOracle(a.exe);entity=o.HEAP+0x1000;stub=o.HEAP+0x5000
 o.uc.mem_write(stub,b'\xc3')
 for addr in (0x4ef080,0x4e8150):o.uc.mem_write(addr,b'\xc3')
 o.write(0x8c0520,'I',stub);o.write(0x8c0530,'I',stub)
 cases=[]
 for fast in (False,True):
  for duration in (1,2,3,9,10,11,20,32,100,255,1024,65535):
   for progress in sorted({0,1,max(0,duration-11),max(0,duration-10),max(0,duration-1),duration,min(65535,duration+1)}):
    o.uc.mem_write(entity,bytes(0x98));o.write(entity+0x6e,'H',progress);o.write(entity+0x70,'H',duration);o.write(0x91b270,'B',2 if fast else 0)
    result=o.call(0x4ad250,entity,timeout_us=0)
    cases.append(dict(fast=fast,duration=duration,progress=progress,completed=result==1,after=o.read(entity+0x6e,'H')[0],display=o.read(entity+0x26,'B')[0]))
 a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,cases=cases)))
 print(f'Captured {len(cases)} original production visits; completion callbacks stubbed')

if __name__=='__main__':main()
