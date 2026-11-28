"""Original lumber retarget search and arrived chopping through the updater.
Search runs 004eaf20/004e3010/004eaf60 unchanged. Work starts with committed
order 23 already in range, and runs interpreter, claim, 50 work checkpoints,
installed tree mutation and depot selection/commit. Vision, sound playback and
render callbacks are captured; no aggressor/AI or approach movement is supplied.
Original script and per-era terrain tables are installed data, not bundled.
"""
import argparse,hashlib,itertools,json,random,struct
from pathlib import Path
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY,load_units


def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--exe',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
 if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit('Unsupported executable')
 o=NativeOracle(a.exe);load_units(o,a.exe)
 unit,depot,sqm,pointers,links,regions,script_at,tiles=[o.HEAP+x for x in (0x1000,0x2000,0x10000,0x20000,0x30000,0x40000,0x50000,0x60000)]
 script=(a.exe.parent/'data/Rez/script.bin').read_bytes();o.uc.mem_write(script_at,script)
 for at,value in [(0x9340b8,script_at),(0x91ad58,sqm),(0x91ad68,tiles),(0x91ad6c,pointers),(0x91ad74,links),(0x91ad7c,regions),(0x91c704,unit),(0x91bfb8,1),(0x91bfbc,0),(0x91c178,1)]:o.write(at,'I',value)
 captured=[0x4ef350,0x4c7f20,0x4f1160,0x4ef480,0x4f0c40]
 for at in captured:o.uc.mem_write(at,b'\xc3')
 rng=random.Random(0x4eaf20);search=[];out=o.HEAP+0x70000
 for n in range(512):
  width=16 if n<256 else 32;size=width*width;x,y=rng.randrange(width),rng.randrange(width)
  flags=[1]*size;regs=[0x4000]*size
  for i in range(size):
   v=rng.randrange(12)
   if v<3:regs[i]=0xfffe;flags[i]=0x81
   elif v==3:regs[i]=0xfffc;flags[i]=0x81
   elif v==4:regs[i]=0x4001
   elif v==5:regs[i]=0xfffd;flags[i]=0x41
   elif v==6:flags[i]=0x101
  regs[y*width+x]=0x4000;flags[y*width+x]=0x101
  o.write(0x918d10,'H',width);o.write(sqm,f'{size}H',*flags);o.write(regions,f'{size}H',*regs);o.write(out,'hh',x,y)
  found=o.call(0x4eaf20,out,timeout_us=0)
  search.append(dict(width=width,x=x,y=y,flags=flags,regions=regs,found=bool(found),result=list(o.read(out,'hh'))))
 cases=[];table_hashes=[]
 for era,(folder,prefix) in enumerate((('Forest','nf'),('Iceland','ni'),('Swamp','ns'),('XSwamp','nx'))):
  wall=(a.exe.parent/f'data/Art/bgs/{folder}/{prefix}_wall.bin').read_bytes()
  tree=(a.exe.parent/f'data/Art/bgs/{folder}/{prefix}_tree.bin').read_bytes();cols,rows=struct.unpack_from('<HH',tree);entries=struct.unpack_from('<'+'H'*((len(tree)-4)//2),tree,4)
  base=struct.unpack_from('<H',wall,2)[0]-1+16;row=next(r for r in range(1,rows) if entries[r*cols]&0xf000==0 and entries[r*cols+5]&0xf000 and entries[r*cols+5]&0xfff)
  table_at=o.HEAP+0x80000;o.uc.mem_write(table_at,tree[4:]);o.write(0x9347e8,'I',table_at);o.write(0x9347e0,'HH',cols,rows-1);o.write(0x9347f0,'I',base)
  table_hashes.append(dict(tree=hashlib.sha256(tree).hexdigest(),wall=hashlib.sha256(wall).hexdigest()))
  for kind,modifier,has_depot in itertools.product((2,3),(-1,0,1),(False,True)):
   width=16;size=256;fs=[1]*size;rs=[0x4000]*size;ts=[0]*size
   for y in range(7,10):
    for x in range(8,11):i=y*width+x;fs[i]=0x81;rs[i]=0xfffe;ts[i]=base+row-1
   o.uc.mem_write(unit,bytes(0x98));o.uc.mem_write(depot,bytes(0x98));o.uc.mem_write(0x934848,bytes(32))
   o.write(0x918d10,'H',width);o.write(sqm,'256H',*fs);o.write(regions,'256H',*rs);o.write(tiles,'256H',*ts);o.uc.mem_write(pointers,bytes(1024));o.uc.mem_write(links,b'\xff'*256)
   o.write(0x919578,'256B',*([1]*256));o.write(0x919578,'16B',1,*([0]*14),1);o.write(0x8c8db4,'I',1)
   o.write(unit+0x27,'B',kind);o.write(unit+0x18,'hh',7,8);o.write(unit,'hh',7*32,8*32);o.write(unit+0x2e,'BB',2,60);o.write(unit+0x8d,'B',60);o.write(unit+0xa,'B',2);o.write(unit+0x4a,'h',modifier)
   if has_depot:
    o.write(depot+0x27,'B',76+kind-2);o.write(depot+0x18,'hh',12,2);o.write(depot+0x1e,'H',0x80);o.write(depot+0x29,'B',1);o.call(0x4b4910,depot,timeout_us=0);o.write(0x934848,'I',depot)
   o.call(0x4b4a00,unit,timeout_us=0);o.call(0x4ef210,unit,8,8,0,0x4d85e0,timeout_us=0);o.call(0x4ed950,unit,timeout_us=0)
   frames=[]
   for tick in range(3000):
    o.call(0x4eea80,timeout_us=0)
    f=dict(motion=list(o.read(unit,'hhH6B')),counter=o.read(unit+0x74,'B')[0],cargo=o.read(unit+0x75,'B')[0],order=o.read(unit+0x2e,'B')[0],queued=o.read(unit+0x2f,'B')[0],goal=list(o.read(unit+0x84,'hh')),rng=o.read(0x8c8db4,'I')[0],claimed=o.read(regions+(8*16+8)*2,'H')[0])
    frames.append(f)
    if f['order'] in (2,24):break
   else:raise RuntimeError('No lumber load')
   cases.append(dict(era=era,row=row,kind=kind,modifier=modifier,has_depot=has_depot,frames=frames,after_tiles=list(o.read(tiles,'256H')),after_flags=list(o.read(sqm,'256H')),after_regions=list(o.read(regions,'256H'))))
 a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,script_sha256=hashlib.sha256(script).hexdigest(),tables=table_hashes,kind_flags={str(k):o.read(0x9185f0+k*4,'I')[0] for k in (2,3,76,77)},scope=__doc__,captured=[hex(x) for x in captured],search=search,cases=cases)),encoding='utf-8')
 print(f'Recorded {len(search)} searches; {len(cases)} arrived chopping sequences / {sum(len(c["frames"]) for c in cases)} updater visits')

if __name__=='__main__':main()
