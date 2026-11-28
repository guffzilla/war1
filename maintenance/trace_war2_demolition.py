"""Original demolition command selection, card metadata and unit blast damage.

Command callback/terrain predicate and blast dedup/damage bodies run unchanged.
Terrain mutation, effects/audio, threat bookkeeping and entity removal are
captured; the removal capture clears its supplied occupancy cells. No native
route planning, terrain mutation, mixer or full dispatcher parity is implied.
"""
import argparse,hashlib,json,struct,random
from pathlib import Path
from native_oracle import NativeOracle
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP
IDENTITY='1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162'

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--exe',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
 if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit('Unsupported original executable')
 o=NativeOracle(a.exe);unit=o.HEAP+0x1000;victims=[o.HEAP+0x2000+i*0x100 for i in range(4)]
 sqm,region,occupancy=o.HEAP+0x10000,o.HEAP+0x12000,o.HEAP+0x14000
 o.write(0x91ad58,'I',sqm);o.write(0x91ad7c,'I',region);o.write(0x91ad6c,'I',occupancy);o.write(0x918d10,'H',32);o.write(0x91c178,'I',1)
 blob=(a.exe.parent/'data/Rez/unitdata.dat').read_bytes();flags=[struct.unpack_from('<I',blob,5254+i*4)[0] for i in range(110)]
 for kind,value in enumerate(flags):o.write(0x9185f0+kind*4,'I',value)
 events=[];damage_calls=[];terrain_calls=[]
 def capture(uc,address,size,user):
  esp=uc.reg_read(UC_X86_REG_ESP)
  if address==0x4e9420:events.append(dict(destination=address,args=list(o.read(esp+4,'I'))))
  if address==0x4eab10:terrain_calls.append('terrain')
  if address==0x4aed70:events.append(dict(destination=address,args=list(o.read(esp+4,'I'))))
  if address==0x4bd8f0:damage_calls.append(list(o.read(esp+4,'III')))
  if address==0x4ee380:
   pointer=o.read(esp+4,'I')[0];o.write(pointer+0x1e,'B',2);o.write(pointer+0x22,'H',0)
   for cell in range(32*32):
    if o.read(occupancy+cell*4,'I')[0]==pointer:o.write(occupancy+cell*4,'I',0)
  if address==0x4c7b70:events.append(dict(destination=address,args=list(o.read(esp+4,'II'))))
 o.uc.hook_add(UC_HOOK_CODE,capture)
 for address in (0x4e9420,0x4a9260,0x4c8370,0x4def00,0x4ee380,0x4d9e40,0x4aed70,0x4c7b70,0x4eab10):o.uc.mem_write(address,b'\xc3')
 o.call(0x4d8a50,0,timeout_us=0);wrapper=events[:];events.clear()
 commands=[]
 for targeted in (False,True):
  for reg in (-5,-4,-3,-2,-1,0,7):
   for terrain in (0,1,4,8,12,128):
    o.uc.mem_write(unit,bytes(0x100));o.write(unit+0x27,'B',14);o.write(unit+0x2e,'BB',2,60);o.write(unit+0x8d,'B',60)
    o.write(unit+0x84,'HHI',12,12,victims[0] if targeted else 0)
    o.write(region+(12*32+12)*2,'h',reg);o.write(sqm+(12*32+12)*2,'H',terrain)
    o.call(0x4d8510,unit,timeout_us=0)
    commands.append(dict(targeted=targeted,region=reg,terrain=terrain,order=o.read(unit+0x2f,'B')[0]))
 # Native UI descriptors use slot 8 / icons 142,143 and input command 19.
 cards=[]
 for address in (0x8c6ab0,0x8c6b88):
  slot,icon,predicate,caption,callback,argument,label,key=o.read(address,'HHIIIHHI')
  cards.append(dict(slot=slot,icon=icon,callback=callback,label=label))
 # Execute the original context classifier and ordinary building-point helper.
 contexts=[];points=[];point=o.HEAP+0x3000;target_ptr=o.HEAP+0x4000
 o.write(unit+0x2c,'B',0);o.write(victims[0]+0x2c,'B',1)
 for present in (False,True):
  for relationship in range(4):
   o.write(target_ptr,'I',victims[0] if present else 0);o.write(0x919578+1,'B',relationship)
   result=o.call(0x4dc970,unit,0,0,target_ptr,timeout_us=0)
   contexts.append(dict(present=present,relationship=relationship,command=result))
 for width in range(1,5):
  for height in range(1,5):
   for sx in range(8,16):
    for sy in range(8,16):
     o.write(0x917ad0+74*4,'HH',width,height);o.write(unit+0x18,'HH',sx,sy);o.write(point,'HH',10,10)
     o.call(0x4c3a70,unit,point,74,timeout_us=0)
     points.append(dict(sx=sx,sy=sy,x=10,y=10,w=width,h=height,result=list(o.read(point,'HH'))))
 offsets=[(1,1),(-1,1),(1,-1),(-1,-1),(0,1),(0,-1),(1,0),(-1,0)]
 rng=random.Random(0x4a9d70);blasts=[]
 for i in range(512):
  cells=[rng.randrange(5) for _ in range(8)];hp=[rng.choice([50,200,201,250,399,400,401,1000]) for _ in victims]
  invulnerable=[bool(rng.randrange(3)==0) for _ in victims];owners=[rng.randrange(2) for _ in victims]
  o.uc.mem_write(occupancy,bytes(32*32*4));o.uc.mem_write(unit,bytes(0x100));o.write(unit+0x18,'HH',12,12);o.write(unit+0x27,'B',14)
  for n,pointer in enumerate(victims):
   o.uc.mem_write(pointer,bytes(0x100));o.write(pointer+0x27,'B',0);o.write(pointer+0x2c,'B',owners[n]);o.write(pointer+0x22,'H',hp[n]);o.write(pointer+0x46,'H',int(invulnerable[n]))
  for n,(dx,dy) in enumerate(offsets):
   if cells[n]:o.write(occupancy+((12+dy)*32+12+dx)*4,'I',victims[cells[n]-1])
  events.clear();damage_calls.clear();terrain_calls.clear();o.call(0x4a9d70,unit,timeout_us=0)
  blasts.append(dict(cells=cells,hp=hp,invulnerable=invulnerable,owners=owners,
      after_hp=[o.read(v+0x22,'H')[0] for v in victims],damage=[dict(victim=victims.index(row[1])+1,amount=row[2]) for row in damage_calls],
      effects=[victims.index(e['args'][0])+1 for e in events if e['destination']==0x4aed70],
      self_removed=o.read(unit+0x1e,'B')[0]==2,terrain_calls=len(terrain_calls),sound=[e['args'] for e in events if e['destination']==0x4c7b70]))
 a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,scope=__doc__,flags=flags,wrapper=wrapper,cards=cards,commands=commands,contexts=contexts,points=points,blasts=blasts)),encoding='utf-8')
 print(f'Recorded demolition wrapper/card metadata, {len(commands)} command choices and {len(blasts)} original unit blasts, {len(contexts)} context clicks and {len(points)} building points')

if __name__=='__main__':main()
