"""Arrived repair order 27 through the original unit updater and installed script.
Both workers, town halls/mills/shipyards, slow/normal/haste, shared target credit,
resource exhaustion, completion, target destruction and explicit Stop are checked.
Arrival is supplied. Vision, playback, rendering and resource-warning UI are
captured; aggressors/AI and ground approach/reservation scheduling are excluded.
The previously recovered worker sound byte 57 is supplied before each visit;
this does not trace its upstream assignment or establish mixer equivalence.
"""
import argparse, hashlib, itertools, json
from pathlib import Path
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY, load_units


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True)
    a=p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:
        raise SystemExit('Unsupported executable')
    o=NativeOracle(a.exe);blob=load_units(o,a.exe)
    unit,target,sqm,pointers,links,regions,script_at=[o.HEAP+x for x in (0x1000,0x2000,0x10000,0x20000,0x30000,0x40000,0x50000)]
    script=(a.exe.parent/'data/Rez/script.bin').read_bytes();o.uc.mem_write(script_at,script)
    for at,value in [(0x9340b8,script_at),(0x91ad58,sqm),(0x91ad6c,pointers),(0x91ad74,links),(0x91ad7c,regions),(0x91c704,unit),(0x91bfb8,1),(0x91bfbc,0),(0x91c178,1)]:
        o.write(at,'I',value)
    captured=[0x4ef350,0x4c7f20,0x4f1160,0x4ef480,0x4f0c40,0x4d3160]
    for at in captured:o.uc.mem_write(at,b'\xc3')
    # 0058ab00 localized-string lookup: the warning UI is captured, too.
    o.uc.mem_write(0x58ab00,b'\x31\xc0\xc3')
    modes=['complete','gold_empty','lumber_empty','last_resources','target_dead','target_full','stop','bank_lost']
    cases=[]
    for race,modifier,base,credit,mode,cargo in itertools.product(range(2),(-1,0,1),(72,74,76),(0,1),modes,(0,0xa0,0x60)):
        kind,building=2+race,base+race
        width=32
        o.uc.mem_write(unit,bytes(0x98));o.uc.mem_write(target,bytes(0x98))
        o.write(0x918d10,'H',width);o.write(sqm,'1024H',*([1]*1024));o.write(regions,'1024H',*([0x4000]*1024));o.uc.mem_write(pointers,bytes(4096));o.uc.mem_write(links,b'\xff'*1024)
        o.write(0x919578,'16B',*([0]*16));o.write(0x918ccd,'B',0)
        o.write(unit+0x27,'B',kind);o.write(unit+0x18,'hh',7,8);o.write(unit,'hh',7*32,8*32);o.write(unit+0x2e,'BB',2,60);o.write(unit+0x8d,'B',60);o.write(unit+0xa,'B',2);o.write(unit+0x4a,'h',modifier)
        o.write(unit+0x75,'B',cargo)
        o.write(target+0x27,'B',building);o.write(target+0x18,'hh',8,8);o.write(target+0x1e,'H',0x80);o.write(target+0x29,'B',1);o.call(0x4b4910,target,timeout_us=0)
        maximum=o.call(0x4ee1f0,target,timeout_us=0)
        initial_hp=maximum-21
        o.write(target+0x22,'H',initial_hp);o.write(target+0x84,'H',credit)
        gold=0 if mode=='gold_empty' else 1 if mode=='last_resources' else 20
        lumber=0 if mode=='lumber_empty' else 1 if mode=='last_resources' else 20
        o.write(0x9190e8,'I',gold);o.write(0x919128,'I',lumber)
        o.call(0x4b4a00,unit,timeout_us=0)
        o.call(0x4ef210,unit,0,0,target,0x4d8920,timeout_us=0);o.call(0x4ed950,unit,timeout_us=0)
        if o.read(unit+0x2e,'B')[0]!=27:raise RuntimeError(f'Repair admission failed: {kind}, {building}, {o.read(unit+0x2e,"BB")}, target {o.read(unit+0x88,"I")}')
        frames=[];injected=False
        for tick in range(1000):
            event=''
            if not injected and o.read(target+0x22,'H')[0]>initial_hp:
                if mode=='target_dead':o.write(target+0x1e,'H',8);event=mode
                elif mode=='target_full':o.write(target+0x22,'H',maximum);event=mode
                elif mode=='stop':o.call(0x4ef080,unit,2,timeout_us=0);event=mode
                elif mode=='bank_lost':o.write(0x919128,'I',0);event=mode
                injected=True
            o.write(unit+0xb,'B',57)
            o.call(0x4eea80,timeout_us=0)
            f=dict(motion=list(o.read(unit,'hhH6B')),cargo=o.read(unit+0x75,'B')[0],hp=o.read(target+0x22,'H')[0],credit=o.read(target+0x84,'H')[0],gold=o.read(0x9190e8,'I')[0],lumber=o.read(0x919128,'I')[0],order=o.read(unit+0x2e,'B')[0],queued=o.read(unit+0x2f,'B')[0],event=event)
            frames.append(f)
            if f['order']==2:break
        else:raise RuntimeError('Repair never stopped')
        cases.append(dict(kind=kind,target_kind=building,maximum=maximum,initial_hp=initial_hp,initial_credit=credit,gold=gold,lumber=lumber,modifier=modifier,mode=mode,cargo=cargo,frames=frames))
    result=dict(source_sha256=IDENTITY,script_sha256=hashlib.sha256(script).hexdigest(),unitdata_sha256=hashlib.sha256(blob).hexdigest(),kind_flags={str(k):o.read(0x9185f0+k*4,'I')[0] for k in (2,3,72,73,74,75,76,77)},scope=__doc__,captured=[hex(x) for x in captured]+['0x58ab00'],cases=cases)
    a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(result),encoding='utf-8')
    print(f'Recorded {len(cases)} arrived repair sequences / {sum(len(c["frames"]) for c in cases)} updater visits')


if __name__=='__main__':main()
