"""Compare the original AI's farm food-threshold branch with its recovered arithmetic.

This executes only 004daf3f..004daf82/004dafef. Callers supply the owner,
farm kind, raw counters and pending-farm count; placement and scheduler policy
are outside this trace.
"""
import argparse, hashlib, json
from pathlib import Path
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESI, UC_X86_REG_EDI, UC_X86_REG_EBX, UC_X86_REG_EBP
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--exe',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
 if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit('Unsupported original executable')
 o=NativeOracle(a.exe);actor=o.HEAP+0x1000;frame=o.STACK+0x8000;result=[]
 terminal=[0]
 def stop(uc,address,size,user):
  if address in (0x4daf82,0x4dafef):terminal[0]=address;uc.emu_stop()
 o.uc.hook_add(UC_HOOK_CODE,stop)
 for owner in (0,3,7,15):
  for race in (0,1):
   for capacity in (0,1,4,5,8,100,196,199,200,201,65535):
    for used in (0,1,2,3,4,5,8,50,195,196,197,198,199,200,201,65532,65533,65535):
     for pending in (0,1,2,3,50,16384,65535):
      o.write(actor+0x2c,'B',owner);o.write(0x91b38c+owner*2,'H',used);o.write(0x91b6ac+owner*2,'H',0)
      o.write(0x923218+(owner*0x2f+race)*2,'H',pending)
      for reg,val in ((UC_X86_REG_ESI,actor),(UC_X86_REG_EDI,capacity),(UC_X86_REG_EBX,race<<8),(UC_X86_REG_EBP,frame)):o.uc.reg_write(reg,val)
      terminal[0]=0;o.uc.emu_start(0x4daf3f,0,count=100)
      actual=terminal[0]==0x4daf82
      expected=capacity<200 and ((capacity+((pending<<2)&0xffff))&0xffff)<=((used+3)&0xffff)
      if actual!=expected:raise AssertionError((owner,race,capacity,used,pending,actual,expected))
      result.append(dict(owner=owner,race=race,capacity=capacity,used=used,pending=pending,needed=actual))
 a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps({'source_sha256':IDENTITY,'cases':result}))
 print(f'PASS {len(result)} original AI farm threshold cases; capacity and pending supplied')

if __name__=='__main__':main()
