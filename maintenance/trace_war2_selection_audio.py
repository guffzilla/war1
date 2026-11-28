"""Trace the original normal selection callbacks at 008c3828 (not acknowledgements).
Direct callback calls supply repeat argument zero and scenario contexts 0..3.
This covers normal What voices and RNG, not annoyed-click history or the mixer.
"""
import argparse,hashlib,json,random
from pathlib import Path
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY,load_units
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--exe',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--odin-out',type=Path,required=True);a=p.parse_args()
 if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit('Unsupported executable')
 o=NativeOracle(a.exe);rng=random.Random(0x8c3828);seeds=[0,1,0xffffffff,0x12345678]+[rng.randrange(2**32) for _ in range(60)]
 rules={};cases=[]
 for kind in range(58):
  callback=o.read(0x8c3828+kind*4,'I')[0]
  for ctx in range(4):
   rows=[]
   for seed in seeds:
    o.write(0x8c8db4,'I',seed);o.write(0x9191c0,'H',ctx);o.write(0x91cb30,'I',0);o.write(0x91cb34,'I',0)
    result=o.call(callback,0,timeout_us=0)&0xffff;after=o.read(0x8c8db4,'I')[0]
    rows.append((seed,result,after));cases.append(dict(kind=kind,ctx=ctx,before=seed,expected=result,after=after))
   base=min(r[1] for r in rows);count=max(r[1] for r in rows)-base+1
   if all(before==after and value==base for before,value,after in rows):selector='VOICE_SELECT_FIXED'
   else:
    selector=None
    for n,name in [(1,'VOICE_SELECT_MOD_1'),(2,'VOICE_SELECT_MASK_1'),(4,'VOICE_SELECT_MASK_3'),(3,'VOICE_SELECT_MOD_3'),(5,'VOICE_SELECT_MOD_5'),(6,'VOICE_SELECT_MOD_6')]:
     if all(after==((before*0x41c64e6d+0x3039)&0xffffffff) and value==base+(((after>>16)&0x7fff)>>8)%n for before,value,after in rows):selector=name;break
    if selector is None:raise RuntimeError(f'Unclassified native selection callback {kind} {ctx} {hex(callback)}')
   rules[kind,ctx]=(base,count,selector)
 for kind in range(57):
  if any(rules[kind,c]!=rules[kind,0] for c in range(4)):raise RuntimeError('Unexpected scenario-dependent unit')
 def rule(r):return '{base_id=%d,variant_count=%d,selector=%s}'%r
 source='package warcraft2\n\n// Normal selection callbacks at 008c3828, verified against the pinned executable.\nNATIVE_UNIT_WHAT_VOICES := [58]Unit_Voice_Rule{\n'+''.join(' '+rule(rules[k,0])+',\n' for k in range(58))+'}\nNATIVE_UNIT_WHAT_CONTEXT := [4]Unit_Voice_Rule{\n'+''.join(' '+rule(rules[57,c])+',\n' for c in range(4))+'}\n'
 load_units(o,a.exe);unit=o.HEAP+0x1000;fire=o.HEAP+0x2000;played=[]
 o.uc.mem_write(0x4f9950,b'\xc3')
 def sound(uc,address,size,user):played.append(o.read(uc.reg_read(UC_X86_REG_ESP)+4,'I')[0]+1)
 o.uc.hook_add(UC_HOOK_CODE,sound,begin=0x4f9950,end=0x4f9950)
 building_cases=[];building_ids=[]
 for kind in range(58,110):
  for owner in (0,1,15):
   for ready,burning in ((True,False),(False,False),(True,True)):
    o.uc.mem_write(unit,bytes(0x98));o.write(unit+0x27,'B',kind);o.write(unit+0x2c,'B',owner);o.write(unit+0x1e,'B',0x80 if ready else 0)
    if burning:o.write(unit+0x7c,'I',fire);o.write(fire+0x34,'B',0x14)
    o.write(0x91cc40,'I',0);o.write(0x91cb34,'I',0);o.write(0x964cc0,'I',6);o.write(0x964cb8,'I',1);o.write(0x918ccd,'B',0)
    played.clear();o.call(0x4c7fe0,unit,timeout_us=0);value=played[0] if played else 0
    building_cases.append(dict(kind=kind,owner=owner,ready=ready,burning=burning,expected=value))
    if owner==0 and ready and not burning:building_ids.append(value)
 source+='NATIVE_BUILDING_SELECTION_IDS := [52]u16{'+','.join(str(x) for x in building_ids)+'}\n'
 source+='NATIVE_SELECTION_BUILDING_FLAGS := [52]bool{'+','.join('true' if o.read(0x9185f0+k*4,'I')[0]&0x20 else 'false' for k in range(58,110))+'}\n'
 a.odin_out.write_text(source,encoding='utf-8');a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,scope=__doc__,cases=cases,buildings=building_cases)),encoding='utf-8')
 print(f'Recorded {len(cases)} normal selection callback/RNG cases and generated 58 rules plus four scenario variants')
if __name__=='__main__':main()
