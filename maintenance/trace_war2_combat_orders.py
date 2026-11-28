"""Trace original combat-card wrappers and Attack Ground kind eligibility.

Targeting, networking, movement and combat dispatch below the UI wrappers are
stubbed. These cases establish order IDs and the native 0x4000 predicate only.
"""
import argparse, hashlib, json, struct
from pathlib import Path
from native_oracle import NativeOracle
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--exe',type=Path,required=True);p.add_argument('--output',type=Path,required=True)
a=p.parse_args();identity=hashlib.sha256(a.exe.read_bytes()).hexdigest()
if identity!='1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162':raise SystemExit('Unsupported original executable')
o=NativeOracle(a.exe);events=[]
for address in [0x4e9420,0x4f3680]:o.uc.mem_write(address,b'\xc3')
def capture(uc,at,size,user):
 if at in [0x4e9420,0x4f3680]:events.append(dict(destination=at,args=o.read(uc.reg_read(UC_X86_REG_ESP)+4,'I' if at==0x4e9420 else 'IIII')))
o.uc.hook_add(UC_HOOK_CODE,capture)
wrappers=[]
for name,address in [('move',0x4d8ab0),('stop',0x4d8a60),('attack',0x4d8a30),('patrol',0x4d8ac0),('stand_ground',0x4d8b60),('attack_ground',0x4d8a40)]:
 events.clear();o.call(address,0);wrappers.append(dict(name=name,address=address,calls=list(events)))
blob=(a.exe.parent/'data/Rez/unitdata.dat').read_bytes()
unit=o.HEAP+0x1000;cases=[]
for kind in range(110):
 flags,=struct.unpack_from('<I',blob,5254+kind*4)
 o.uc.mem_write(0x9342f0,bytes(12*4));o.write(0x9342f0,'I',unit);o.write(unit+0x27,'B',kind);o.write(0x9185f0+kind*4,'I',flags)
 cases.append(dict(kind=kind,flags=flags,allowed=bool(o.call(0x4e3550,0))))
a.output.parent.mkdir(parents=True,exist_ok=True)
a.output.write_text(json.dumps(dict(source_sha256=identity,scope='UI wrappers and kind predicate only; downstream dispatch stubbed',wrappers=wrappers,cases=cases)),encoding='utf-8')
print(f'{len(wrappers)} original wrappers and {len(cases)} Attack Ground kind predicates recorded')
