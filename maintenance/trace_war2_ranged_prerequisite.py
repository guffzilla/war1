"""Record the original 004ad500 advanced-town-hall predicate with other gates enabled."""
import argparse
import hashlib
import json
from pathlib import Path
from native_oracle import NativeOracle

p=argparse.ArgumentParser(description=__doc__);p.add_argument('--exe',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
identity=hashlib.sha256(a.exe.read_bytes()).hexdigest()
if identity!='1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162':raise SystemExit('Unsupported executable')
o=NativeOracle(a.exe);entity=o.HEAP+0x1000;cases=[]
for owner in range(16):
 o.write(entity+0x2c,'B',owner);o.write(0x918f30+owner*27,'B',1);o.write(0x919350+owner*4,'I',0);o.write(0x918c6c+owner,'B',0)
 for keep,castle in [(0,0),(1,0),(0,1),(1,1),(65535,0),(0,65535)]:
  o.write(0x91b54c+owner*2,'H',keep);o.write(0x91b56c+owner*2,'H',castle)
  cases.append(dict(owner=owner,keep=keep,castle=castle,expected=bool(o.call(0x4ad500,0,entity,0))))
a.output.write_text(json.dumps(dict(source_sha256=identity,function='004ad500',scope='count prerequisite; availability/faction/completion gates enabled',cases=cases)))
print(f'{len(cases)} original research prerequisite cases recorded')
