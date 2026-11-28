"""Record animation visits through original 004eea80, not a guessed render rate.

Order/death/visibility callbacks are disabled. Script callbacks are event stubs.
This isolates steady animation scheduling; it does not model order transitions.
Original executable/script bytes and emitted traces remain user-supplied/local.
"""
import argparse
import hashlib
import json
from pathlib import Path
from unicorn import UC_HOOK_CODE
from native_oracle import NativeOracle

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--exe',type=Path,required=True)
parser.add_argument('--script',type=Path,required=True)
parser.add_argument('--output',type=Path,required=True)
args=parser.parse_args()
identity=hashlib.sha256(args.exe.read_bytes()).hexdigest()
if identity!='1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162':
    raise SystemExit('Unsupported original executable revision')
script=args.script.read_bytes();o=NativeOracle(args.exe)
entity=o.HEAP+0x1000;projectile=o.HEAP+0x2000;script_at=o.HEAP+0x10000
stub=o.HEAP+0x3000;o.uc.mem_write(stub,b'\xc3')
o.uc.mem_write(script_at,script);o.write(0x9340b8,'I',script_at)
o.write(0x91c704,'I',entity);o.write(0x91c700,'I',projectile)
# Skip post-checkpoint order dispatch while retaining the native interpreter.
for address,body in [(0x4ed950,b'\xb8\x01\x00\x00\x00\xc3'),(0x4ef480,b'\xc3'),(0x4f0c40,b'\xc3')]:o.uc.mem_write(address,body)
for address in [0x4c7f20,0x4c7d10,0x4c7d30,0x4a8970,0x4ecdb0]:o.uc.mem_write(address,b'\xc3')
for i in range(16):o.write(0x8c08b0+i*4,'I',stub)
visits=[0]
def count(uc,address,size,user):visits[0]+=1
o.uc.hook_add(UC_HOOK_CODE,count,begin=0x484990,end=0x484990)
def motion(at):
    x,y,pc,flags,wait,state,frame,direction,sound=o.read(at,'hhH6B')
    return dict(x=x,y=y,pc=pc,flags=flags,wait=wait,state=state,frame=frame,direction=direction,sound=sound)
cases=[]
for category,kinds,states in [('unit',[0,2,4,6,8,10],[2,3,4]),('projectile',[0,1,2,13,24,29],[0]),('loaded-unit',[2,3],[3])]:
 for kind in kinds:
  for state in states:
   o.uc.mem_write(entity,bytes(0x98));o.uc.mem_write(projectile,bytes(0x40))
   is_unit=category!='projectile';at=entity if is_unit else projectile
   o.write(0x91bfb8,'I',1 if is_unit else 0);o.write(0x91bfbc,'I',0 if is_unit else 1)
   o.write(0x91c594,'H',0)
   o.write(at,'hh',256,256);o.write(at+10,'BB',2,7)
   o.write(at+(0x27 if is_unit else 0x34),'B',kind)
   if category=='loaded-unit':o.write(at+0x75,'B',0x20)
   o.call(0x4dfee0 if is_unit else 0x4dfea0,at,state)
   frames=[]
   for tick in range(128):
    visits[0]=0;o.call(0x4eea80)
    if visits[0]!=1:raise ValueError(f'Unexpected visit count: {category} {kind} {tick} {visits[0]}')
    frames.append(dict(motion=motion(at),visits=visits[0]))
   cases.append(dict(category=category,kind=kind,state=state,direction=2,frames=frames))
   print(f'{category} kind={kind} state={state}: {len(frames)} matching native visits',flush=True)
args.output.parent.mkdir(parents=True,exist_ok=True)
args.output.write_text(json.dumps(dict(source_sha256=identity,script_sha256=hashlib.sha256(script).hexdigest(),dispatcher='004eea80',scope='steady animation with order/visibility/effect callbacks stubbed',cases=cases)))
print(f'{len(cases)} dispatcher cases, {sum(len(c["frames"]) for c in cases)} ticks: one interpreter visit each')
