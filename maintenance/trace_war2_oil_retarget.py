"""Original tanker delivery-target loss through the unit updater.

Supplies a loaded order 24 and removes its current depot before movement,
during a reserved step, or on an odd sprite tile. Movement, interpreter,
target validation, depot selection, reissue/commit and idle execute unchanged.
Vision, selection, sound and final rendering callbacks are captured. Building
death/removal itself is supplied; AI, later delivery and whole sessions are not
emulated. The decision comparison does not establish Arena reservation timing.
"""
import argparse
import hashlib
import itertools
import json
from pathlib import Path
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY, load_units


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True)
    p.add_argument('--unit-sound',action='store_true',help='Supply the upstream tanker sound byte before each updater visit')
    a=p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:
        raise SystemExit('Unsupported executable')
    o=NativeOracle(a.exe);load_units(o,a.exe)
    worker,depot,other,source=[o.HEAP+x for x in (0x1000,0x2000,0x3000,0x4000)]
    sqm,pointers,links,regions,script_at=[o.HEAP+x for x in (0x10000,0x20000,0x30000,0x40000,0x50000)]
    script=(a.exe.parent/'data/Rez/script.bin').read_bytes();o.uc.mem_write(script_at,script)
    for at,value in [(0x9340b8,script_at),(0x91ad58,sqm),(0x91ad6c,pointers),(0x91ad74,links),(0x91ad7c,regions),(0x91c704,worker),(0x91bfb8,1),(0x91bfbc,0),(0x91c178,1)]:o.write(at,'I',value)
    captured=[0x4ef350,0x4f1160,0x4df750,0x4ef460,0x4ef480,0x4f0c40]
    for address in captured:o.uc.mem_write(address,b'\xc3')
    def snapshot():
        ptr=o.read(worker+0x88,'I')[0]
        return dict(logical=list(o.read(worker+0x18,'hh')),pixels=list(o.read(worker,'hh')),
                    order=o.read(worker+0x2e,'B')[0],queued=o.read(worker+0x2f,'B')[0],
                    target=1 if ptr==depot else 2 if ptr==other else 3 if ptr==source else 0,
                    cargo=o.read(worker+0x75,'B')[0],goal=list(o.read(worker+0x84,'hh')),
                    motion=list(o.read(worker+4,'H6B')),oil=o.read(0x919168,'I')[0])
    cases=[]
    for kind,manual,old_base,availability,moment in itertools.product((26,27),(False,True),(72,84),('ready','absent','unfinished','other-region'),('before','reserved','odd-pixels')):
        for at in (worker,depot,other,source):o.uc.mem_write(at,bytes(0x98))
        o.write(0x918d10,'H',32);o.write(sqm,'1024H',*([0x40]*1024));o.write(regions,'1024H',*([0x4000]*1024))
        o.uc.mem_write(pointers,bytes(4096));o.uc.mem_write(links,b'\xff'*1024);o.uc.mem_write(0x934848,bytes(32))
        o.write(0x919168,'I',1000)
        o.write(worker+0x27,'B',kind);o.write(worker+0x1c,'H',10);o.write(worker+0x2a,'B',2)
        o.write(worker+0x18,'hh',4,12);o.write(worker,'hh',4*32,12*32);o.write(worker+0x8d,'B',60)
        o.write(worker+0x2e,'BB',2,60);o.write(worker+0x75,'B',0x30 if manual else 0x38)
        o.write(worker+0x6c,'hhI',8,24,0 if manual else source)
        for at,base,x,y in [(depot,old_base,14,12),(other,84 if old_base==72 else 72,24,24),(source,86,8,24)]:
            o.write(at+0x27,'B',base+kind-26);o.write(at+0x18,'hh',x,y);o.write(at+0x1e,'H',0x80);o.write(at+0x29,'B',1)
        o.write(other+0x1e,'H',0x100 if availability=='unfinished' else 0x80)
        o.write(depot+0x68,'I',other if availability!='absent' else 0);o.write(0x934848,'I',depot)
        if availability=='other-region':
            for y in range(24,27):
                for x in range(24,27):o.write(regions+(y*32+x)*2,'H',0x4001)
        o.call(0x4b4910,depot,timeout_us=0)
        if availability!='absent':o.call(0x4b4910,other,timeout_us=0)
        o.call(0x4b4a00,worker,timeout_us=0)
        o.call(0x4ef210,worker,14,12,depot,0x4d8960,timeout_us=0);o.call(0x4ed950,worker,timeout_us=0)
        before=[]
        if moment!='before':
            for _ in range(100):
                if a.unit_sound:o.write(worker+0xb,'B',44)
                o.call(0x4eea80,timeout_us=0);s=snapshot();before.append(s)
                ahead=s['logical']!=[s['pixels'][0]//32,s['pixels'][1]//32]
                odd=bool((s['pixels'][0]//32|s['pixels'][1]//32)&1)
                if ahead and (moment=='reserved' or odd):break
            else:raise RuntimeError('No reserved/odd step observed')
        loss=snapshot()
        # Supply completed removal from the owner's list and clear readiness.
        # Old footprint remains as an obstacle; native death/rubble is excluded.
        o.write(depot+0x1e,'H',2);o.write(0x934848,'I',other if availability!='absent' else 0)
        frames=[]
        for _ in range(150):
            if a.unit_sound:o.write(worker+0xb,'B',44)
            o.call(0x4eea80,timeout_us=0);s=snapshot();frames.append(s)
            if s['target']==2 or s['order']==2 and s['target']==0:break
        else:raise RuntimeError('No replacement/idle decision')
        final=frames[-1]
        assert final['cargo']==loss['cargo'] and final['oil']==1000
        assert final['target']==(2 if availability=='ready' else 0)
        cases.append(dict(kind=kind,manual=manual,old_kind=old_base+kind-26,new_kind=(84 if old_base==72 else 72)+kind-26,
                          availability=availability,moment=moment,before=before,loss=loss,frames=frames))
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,script_sha256=hashlib.sha256(script).hexdigest(),scope=__doc__,captured=[hex(x) for x in captured],cases=cases)),encoding='utf-8')
    print(f'Recorded {len(cases)} original tanker target-loss sequences / {sum(len(c["before"])+len(c["frames"]) for c in cases)} updater visits')


if __name__=='__main__':main()
