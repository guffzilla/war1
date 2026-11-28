"""Trace original training food admission and queued completion behavior.

Gate/cost/start/completion/refund code runs unchanged. Localization, animation,
notifications and final unit creation are captured. Spawn success is supplied;
its food-count increment is fed back explicitly, not claimed as a spawn trace.
"""
import argparse,hashlib,json
from pathlib import Path
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_EAX,UC_X86_REG_ESP
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY,load_units

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--exe',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
 if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit('Unsupported original executable')
 o=NativeOracle(a.exe);data=load_units(o,a.exe);entity=o.HEAP+0x1000
 for at in [0x58ab00,0x4ef080,0x4e8150,0x4c79f0,0x4d3160,0x7e91e5,0x4edfa0]:o.uc.mem_write(at,b'\xc3')
 notices=[];spawns=[];spawn_ok=True
 def capture(uc,address,size,user):
  nonlocal spawn_ok
  sp=uc.reg_read(UC_X86_REG_ESP)
  if address==0x58ab00:
   key=o.read(sp+4,'I')[0];text=o.pe.get_string_at_rva(key-0x400000).decode();notices.append(text);uc.reg_write(UC_X86_REG_EAX,0xf00d)
  elif address==0x4edfa0:
   x,y,kind,owner,footprint=o.read(sp+4,'IIIII');spawns.append(dict(kind=kind,owner=owner,success=spawn_ok))
   if spawn_ok:
    o.write(0x91b38c+owner*2,'H',o.read(0x91b38c+owner*2,'H')[0]+1)
   uc.reg_write(UC_X86_REG_EAX,o.HEAP+0x9000 if spawn_ok else 0)
 o.uc.hook_add(UC_HOOK_CODE,capture)
 def setup(owner,total,exempt,capacity,enhanced):
  o.write(0x91c178,'I',enhanced);o.write(0x918ccd,'B',owner)
  o.write(0x91b38c+owner*2,'H',total);o.write(0x91b6ac+owner*2,'H',exempt);o.write(0x91b50c+owner*2,'H',capacity)
  o.write(0x919128+owner*4,'I',1000000);o.write(0x9190e8+owner*4,'I',1000000);o.write(0x919168+owner*4,'I',1000000)
 states=[(0,0,0),(0,0,1),(1,0,1),(4,0,5),(5,0,5),(10,3,7),(10,3,8),(199,0,200),(200,0,300),(201,1,300),(65535,65534,2)]
 gates=[]
 for owner in (0,3,7,15):
  o.write(entity+0x2c,'B',owner)
  for enhanced in (0,1):
   for item in range(110):
    for total,exempt,capacity in states:
     setup(owner,total,exempt,capacity,enhanced);notices.clear()
     result=o.call(0x4ac610,entity,item,timeout_us=0)
     gates.append(dict(owner=owner,item=item,enhanced=bool(enhanced),used=total-exempt,capacity=capacity,allowed=result==0,notices=list(notices)))
 sequences=[]
 for race in (0,1):
  for mode in ('concurrent','capacity-loss','blocked-spawn','full'):
   setup(0,6 if mode=='full' else 5,0,6,1);o.write(0x9193f0,'H',0);spawns.clear();notices.clear()
   actors=[o.HEAP+0x2000,o.HEAP+0x3000];starts=[];paid=[]
   for unit in actors:
    o.uc.mem_write(unit,bytes(0x98));o.write(unit+0x27,'B',74+race);o.write(unit+0x2c,'B',0);o.write(unit+0x1e,'H',0x80)
    starts.append(bool(o.call(0x4ace10,unit,2+race,0,timeout_us=0)))
    paid.append(list(o.read(0x919128,'I'))+list(o.read(0x9190e8,'I'))+list(o.read(0x919168,'I')))
   pending=o.read(0x9193f0,'H')[0];food_before=o.read(0x91b38c,'H')[0]
   if mode=='capacity-loss':o.write(0x91b50c,'H',2)
   spawn_ok=mode!='blocked-spawn'
   for unit,started in zip(actors,starts):
    if started:
     duration=o.read(unit+0x70,'H')[0];o.write(unit+0x6e,'H',duration)
     o.call(0x4ad250,unit,timeout_us=0)
   sequences.append(dict(race=race,mode=mode,starts=starts,paid=paid,pending=pending,food_before=food_before,food_after=o.read(0x91b38c,'H')[0],capacity_after=o.read(0x91b50c,'H')[0],pending_after=o.read(0x9193f0,'H')[0],spawns=list(spawns),bank_after=[o.read(at,'I')[0] for at in (0x919128,0x9190e8,0x919168)],notices=list(notices)))
 a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,unitdata_sha256=hashlib.sha256(data).hexdigest(),gates=gates,sequences=sequences)))
 print(f'PASS {len(gates)} original food gates; {len(sequences)} original start/completion sequences')
 for s in sequences:print(s['race'],s['mode'],s['starts'],'pending',s['pending'],'food',s['food_before'],s['food_after'],'spawns',len(s['spawns']))

if __name__=='__main__':main()
