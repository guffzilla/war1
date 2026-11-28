"""Native class-2 tanker approach updates and queued interruptions.

Runs original admission/commit, interpreter, movement dispatcher, target caches,
map unlink/link, resource-arrival handlers and queued Stop/Move/resource changes.
Initial orders are explicitly committed. Commands are supplied through native
queue/admission routines on the first odd sprite tile. Vision, selection, sound
and final-render callbacks are captured; the per-unit sound byte is supplied.
Stops at resource-entry commit or completed Stop/Move. Contained work, building
death, AI, full selection lists and audiovisual sessions are outside this trace.
"""
import argparse
import hashlib
import itertools
import json
from pathlib import Path
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY,load_units


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe',type=Path,required=True);p.add_argument('--output',type=Path,required=True)
    a=p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:raise SystemExit('Unsupported executable')
    o=NativeOracle(a.exe);load_units(o,a.exe)
    worker,parent,other,blocker=[o.HEAP+x for x in (0x1000,0x2000,0x3000,0x4000)]
    sqm,pointers,links,regions,script_at=[o.HEAP+x for x in (0x10000,0x20000,0x30000,0x40000,0x50000)]
    script=(a.exe.parent/'data/Rez/script.bin').read_bytes();o.uc.mem_write(script_at,script)
    for at,value in [(0x9340b8,script_at),(0x91ad58,sqm),(0x91ad6c,pointers),(0x91ad74,links),(0x91ad7c,regions),(0x91c704,worker),(0x91bfb8,1),(0x91bfbc,0),(0x91c178,1)]:o.write(at,'I',value)
    captured=[0x4ef350,0x4f1160,0x4df750,0x4ef460,0x4ef480,0x4f0c40]
    for at in captured:o.uc.mem_write(at,b'\xc3')
    def snapshot():
        return dict(motion=list(o.read(worker,'hhH6B')),logical=list(o.read(worker+0x18,'hh')),
                    order=o.read(worker+0x2e,'B')[0],queued=o.read(worker+0x2f,'B')[0],
                    cargo=o.read(worker+0x75,'B')[0],goal=list(o.read(worker+0x84,'hh')),
                    target={0:0,parent:1,other:2}.get(o.read(worker+0x88,'I')[0],-1),
                    occupied=[i for i,v in enumerate(o.read(sqm,'1024H')) if v&0x100])
    cases=[]
    directions=[(0,-1),(1,-1),(1,0),(1,1),(0,1),(-1,1),(-1,0),(-1,-1)]
    for kind,order,modifier,direction,command in itertools.product((26,27),(23,24),(-1,0,1),range(8),('none','stop','move','resource','blocked')):
        for at in (worker,parent,other,blocker):o.uc.mem_write(at,bytes(0x98))
        o.write(0x918d10,'H',32);o.write(sqm,'1024H',*([0x40]*1024));o.write(regions,'1024H',*([0x4000]*1024))
        o.uc.mem_write(pointers,bytes(4096));o.uc.mem_write(links,b'\xff'*1024)
        o.write(0x919578,'256B',*([1]*256));o.write(0x919578,'16B',1,*([0]*14),1)
        dx,dy=directions[direction];tx,ty=12+dx*8+(kind-26),12+dy*8
        parent_kind=(86 if order==23 else 84)+kind-26
        for at,x,y in [(parent,tx,ty),(other,24,24)]:
            o.write(at+0x27,'B',parent_kind);o.write(at+0x18,'hh',x,y);o.write(at+0x1e,'H',0x80);o.write(at+0x29,'B',1);o.call(0x4b4910,at,timeout_us=0)
        o.uc.mem_write(0x934848,bytes(32));o.write(0x934848,'I',parent);o.write(parent+0x68,'I',other)
        o.write(worker+0x27,'B',kind);o.write(worker+0x1c,'H',10);o.write(worker+0x2a,'B',2)
        o.write(worker+0x18,'hh',12,12);o.write(worker,'hh',12*32,12*32)
        o.write(worker+0x2e,'BB',2,60);o.write(worker+0x8d,'B',60);o.write(worker+0xa,'B',4)
        o.write(worker+0x4a,'h',modifier);o.write(worker+0x75,'B',0 if order==23 else 0x30)
        o.call(0x4b4a00,worker,timeout_us=0)
        callback=0x4d85e0 if order==23 else 0x4d8960
        o.call(0x4ef210,worker,tx,ty,parent,callback,timeout_us=0);o.call(0x4ed950,worker,timeout_us=0)
        initial=snapshot();frames=[];issued=False;block=[0,0]
        for tick in range(2000):
            issued_now=False
            x,y=o.read(worker,'hh')
            if command!='none' and not issued and ((x//32|y//32)&1)!=0:
                if command=='stop':o.call(0x4ef080,worker,2,timeout_us=0)
                elif command=='move':o.call(0x4ef210,worker,24,6,0,0x4d8690,timeout_us=0)
                elif command=='resource':o.call(0x4ef210,worker,24,24,other if order==23 else 0,callback,timeout_us=0)
                else:
                    ci=o.read(worker+0x7e,'B')[0];d=o.read(worker+0x30+ci,'B')[0]
                    if d>=8:raise RuntimeError('No cached blocking destination')
                    lx,ly=o.read(worker+0x18,'hh');vx,vy=directions[d]
                    block=[lx+vx*2,ly+vy*2]
                    o.write(blocker+0x27,'B',kind);o.write(blocker+0x18,'hh',*block);o.write(blocker+0x1c,'H',10)
                    o.write(blocker+8,'B',3);o.write(blocker+0x30,'B',2);o.write(blocker+0x7e,'B',0)
                    o.call(0x4b4a00,blocker,timeout_us=0)
                issued=issued_now=True
            o.write(worker+0xb,'B',44)
            o.call(0x4eea80,timeout_us=0);s=snapshot();s['issued']=issued_now;frames.append(s)
            if s['order']==25 or issued and s['order']==2 and s['queued']==60:break
        else:raise RuntimeError('Tanker approach did not terminate')
        if command!='none' and not issued:raise RuntimeError('No intermediate command')
        cases.append(dict(kind=kind,order=order,modifier=modifier,direction=direction,command=command,parent=[tx,ty],parent_kind=parent_kind,block=block,initial=initial,frames=frames))
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,script_sha256=hashlib.sha256(script).hexdigest(),scope=__doc__,captured=[hex(x) for x in captured],cases=cases)),encoding='utf-8')
    print(f'Recorded {len(cases)} tanker approach/interruption sequences / {sum(len(c["frames"]) for c in cases)} updater visits')


if __name__=='__main__':main()
