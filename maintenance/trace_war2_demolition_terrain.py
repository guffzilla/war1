"""Execute the original complete demolition terrain mutator with installed tables.

004eab10/004eb040 and their terrain, stencil, wall-propagation and region-merge
callees run unchanged. The diagnostic logger is trapped (any invocation fails).
004c5da0 receives installed CV4 bytes through file-read/free captures. Fixtures
supply maps/table globals; no game initialization is emulated.
"""
import argparse, hashlib, json, random, struct
from pathlib import Path
from native_oracle import NativeOracle
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP

IDENTITY="1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162"
ERAS=[("Forest","nf"),("Iceland","ni"),("Swamp","ns"),("XSwamp","nx")]

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument("--exe",type=Path,required=True);p.add_argument("--output",type=Path,required=True)
 a=p.parse_args()
 if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit("Unsupported executable")
 o=NativeOracle(a.exe);unit=o.HEAP+0x1000
 tiles,flags,regions=o.HEAP+0x10000,o.HEAP+0x12000,o.HEAP+0x14000
 for address,pointer in [(0x91ad68,tiles),(0x91ad58,flags),(0x91ad7c,regions)]:o.write(address,"I",pointer)
 width=16;size=width*width;o.write(0x918d10,"H",width)
 def diagnostic(uc,address,length,user):
  if address==0x5891e0:raise RuntimeError("Original terrain routine rejected fixture/table data")
 o.uc.hook_add(UC_HOOK_CODE,diagnostic)
 rng=random.Random(0x4eab10);cases=[];workers=[];mappings=[]
 for era,(folder,prefix) in enumerate(ERAS):
  tables={}
  for i,kind in enumerate(["wall","tree","rock"]):
   b=(a.exe.parent/"data/Art/bgs"/folder/f"{prefix}_{kind}.bin").read_bytes()
   columns,rows=struct.unpack_from("<HH",b);entries=struct.unpack_from("<"+"H"*((len(b)-4)//2),b,4)
   pointer=o.HEAP+0x5000+i*0x1000;o.uc.mem_write(pointer,b[4:]);tables[kind]=(columns,rows,entries)
   o.write({"wall":0x9347d4,"tree":0x9347e8,"rock":0x9347ec}[kind],"I",pointer)
   o.write({"wall":0x9347d8,"tree":0x9347e0,"rock":0x9347e4}[kind],"HH",columns,rows-1)
  wall_base=16;tree_base=tables["wall"][1]-1+16;rock_base=tree_base+tables["tree"][1]-1
  o.write(0x9347dc,"H",wall_base);o.write(0x9347f0,"I",tree_base);o.write(0x9347f4,"I",rock_base)
  for trial in range(80):
   x,y=[(8,8),(0,0),(15,15),(0,8),(15,8),(8,0),(8,15),(1,1)][trial%8]
   ts=[0]*size;fs=[0]*size;rs=[0x4000+(i%3) for i in range(size)]
   pattern=trial%5
   for yy in range(width):
    for xx in range(width):
     i=yy*width+xx
     what=rng.randrange(6) if pattern==4 else pattern
     if max(abs(xx-x),abs(yy-y))>4:what=5
     if what in (0,1):
      kind="rock" if what==0 else "tree";columns,rows,entries=tables[kind]
      row=rng.randrange(1,rows)
      ts[i]=(rock_base if what==0 else tree_base)+row-1
      if trial%2:ts[i]|=0x800
      fs[i]=0x80|(0x20 if i%2 else 0);rs[i]=0xfffd if what==0 else (0xfffe if i%2 else 0xfffc)
     elif what in (2,3):
      ts[i]=wall_base+rng.randrange(72);fs[i]=(12 if i%2 else 8)|0x90;rs[i]=0xfffb
     elif i%7==0:rs[i]=0xfffa
   ts[y*width+x]=0;fs[y*width+x]=0;rs[y*width+x]=0x4000
   for address,data in [(tiles,ts),(flags,fs),(regions,rs)]:o.write(address,"H"*size,*data)
   o.write(unit+0x18,"HH",x,y)
   repeat=1+trial%2
   for _ in range(repeat):o.call(0x4eab10,unit,timeout_us=0)
   cases.append(dict(era=era,width=width,x=x,y=y,repeat=repeat,tiles=ts,flags=fs,regions=rs,
    after_tiles=list(o.read(tiles,"H"*size)),after_flags=list(o.read(flags,"H"*size)),after_regions=list(o.read(regions,"H"*size))))
 # Trace worker chopping through the original 004eb040 wrapper too.
 for era,(folder,prefix) in enumerate(ERAS):
  for i,kind in enumerate(["wall","tree","rock"]):
   b=(a.exe.parent/"data/Art/bgs"/folder/f"{prefix}_{kind}.bin").read_bytes();columns,rows=struct.unpack_from("<HH",b)
   pointer=o.HEAP+0x5000+i*0x1000;o.uc.mem_write(pointer,b[4:])
   o.write({"wall":0x9347d4,"tree":0x9347e8,"rock":0x9347ec}[kind],"I",pointer)
   o.write({"wall":0x9347d8,"tree":0x9347e0,"rock":0x9347e4}[kind],"HH",columns,rows-1)
  for source in [c for c in cases if c["era"]==era][:32]:
   c={k:(v[:] if isinstance(v,list) else v) for k,v in source.items() if not k.startswith("after_")}
   x,y=c["x"],c["y"];sx,sy=max(0,x-2),max(0,y-2);c["source_x"],c["source_y"]=sx,sy
   c["regions"][sy*width+sx]=0x4002
   for address,key in [(tiles,"tiles"),(flags,"flags"),(regions,"regions")]:o.write(address,"H"*size,*c[key])
   o.write(unit+0x18,"HH",sx,sy);o.write(unit+0x84,"HH",x,y)
   for _ in range(c["repeat"]):o.call(0x4eb040,unit,timeout_us=0)
   for address,key in [(tiles,"tiles"),(flags,"flags"),(regions,"regions")]:c["after_"+key]=list(o.read(address,"H"*size))
   workers.append(c)
 # 004c5da0 converts authored MTXM/CV4 references before runtime mutation.
 # The file-read stub supplies exactly the installed CV4 bytes; free is captured.
 cv4_pointer=o.HEAP+0x30000
 o.uc.mem_write(0x484e70,b"\xb8"+struct.pack("<I",cv4_pointer)+b"\xc3");o.uc.mem_write(0x54d820,b"\xc3")
 current_size=[0]
 def read_cv4(uc,address,length,user):
  if address==0x484e70:
   esp=uc.reg_read(UC_X86_REG_ESP);out=o.read(esp+12,"I")[0];o.write(out,"I",current_size[0])
 o.uc.hook_add(UC_HOOK_CODE,read_cv4)
 for era,(folder,prefix) in enumerate(ERAS):
  b=(a.exe.parent/"data/Art/bgs"/folder/f"{folder.lower()}.cv4").read_bytes();current_size[0]=len(b);o.uc.mem_write(cv4_pointer,b)
  authored=[(i%(len(b)//42*16)) for i in range(64*64)]
  o.write(0x918d10,"H",64);o.write(0x9191c0,"H",era);o.write(tiles,"H"*len(authored),*authored)
  o.call(0x4c5da0,0,timeout_us=0)
  mappings.append(dict(era=era,authored=authored,native=list(o.read(tiles,"H"*len(authored)))))
 a.output.parent.mkdir(parents=True,exist_ok=True)
 a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,scope=__doc__,stencil=list(o.read(0x8c8d50,"9H")),cases=cases,workers=workers,mappings=mappings)),encoding="utf-8")
 print(f"Recorded {len(cases)} complete original demolition terrain cases across four tilesets, {len(workers)} worker patches and 16,384 native CV4 conversions")

if __name__=="__main__":main()
