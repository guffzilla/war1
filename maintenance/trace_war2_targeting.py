"""Run the original W2 targeting helpers and scanner without replacing callees.

Synthetic entity/visibility/diplomacy/SQM state is provided to the original code.
This establishes targeting decisions, not dispatcher timing or entity-list upkeep.
No original executable or installed assets are written to the trace.
"""
import argparse
import hashlib
import json
import random
import struct
from pathlib import Path
from native_oracle import NativeOracle

IDENTITY = '1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162'

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe', required=True, type=Path)
    p.add_argument('--output', required=True, type=Path)
    a = p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported original executable')
    o = NativeOracle(a.exe)
    # All calls retain the 500,000-instruction limit. Avoid a Windows timer
    # thread for each tiny helper invocation in the large decision matrix.
    def call(address, *args): return o.call(address, *args, timeout_us=0)
    blob = (a.exe.parent/'data/Rez/unitdata.dat').read_bytes()
    offset = 0
    descriptors = {}
    for address in range(0x8c0150, 0x8c02d0, 12):
        destination, size, count = o.read(address, 'III')
        length = size*count
        descriptors[destination] = offset
        o.uc.mem_write(destination, blob[offset:offset+length])
        offset += length
    assert offset == 5694
    assert {k: descriptors[k] for k in (0x917e40,0x917eb0,0x917f20,0x918070,0x918580)} == {
        0x917e40:3326,0x917eb0:3436,0x917f20:3546,0x918070:3876,0x918580:5144}
    rules = []
    for kind in range(110):
        rules.append(dict(kind=kind, flags=o.read(0x9185f0+kind*4,'I')[0],
                          footprint_w=o.read(0x917ad0+kind*4,'H')[0],
                          footprint_h=o.read(0x917ad2+kind*4,'H')[0],
                          sight_range=blob[3326+kind],acquire_computer=blob[3436+kind],
                          acquire_human=blob[3546+kind],target_priority=blob[3876+kind],
                          target_mask=blob[5144+kind],weapon_type=blob[4426+kind]))
    attacker = o.HEAP+0x1000
    victim = o.HEAP+0x1200
    sqm = o.HEAP+0x10000
    o.write(0x91ad58,'I',sqm)
    o.write(0x918d10,'H',64)
    o.write(0x91c178,'I',1)
    o.uc.mem_write(0x919578,bytes(256))
    for owner in range(16): o.write(0x919578+owner*16+owner,'B',1)

    def entity(address, row):
        o.uc.mem_write(address,bytes(0x100))
        o.write(address+0x18,'hh',row['x'],row['y'])
        o.write(address+0x1c,'B',row.get('runtime_flags',0))
        o.write(address+0x1e,'B',row.get('status',0))
        o.write(address+0x27,'B',row['kind'])
        o.write(address+0x28,'B',row.get('excluded',0))
        o.write(address+0x29,'B',row.get('visible',255))
        o.write(address+0x2c,'B',row.get('owner',1))

    masks = []
    for ak in range(110):
        entity(attacker,dict(kind=ak,x=10,y=10,owner=0))
        for vk in range(110):
            for runtime_flags,terrain in ((0,0),(4,0),(8,0),(0,2)):
                entity(victim,dict(kind=vk,x=12,y=10,runtime_flags=runtime_flags))
                o.write(sqm+(10*64+12)*2,'H',terrain)
                masks.append(dict(attacker=ak,victim=vk,runtime_flags=runtime_flags,terrain=terrain,
                                  result=call(0x4a9810,attacker,victim)))

    rng = random.Random(0x9510)
    distances = []
    for _ in range(900):
        ak,vk = rng.randrange(110),rng.randrange(110)
        x,y,tx,ty = [rng.randrange(64) for _ in range(4)]
        entity(attacker,dict(kind=ak,x=x,y=y,owner=0))
        entity(victim,dict(kind=vk,x=tx,y=ty))
        distances.append(dict(x=x,y=y,target_x=tx,target_y=ty,kind=vk,
                              result=call(0x4b4730,attacker+0x18,victim)))

    priorities = []
    for _ in range(2500):
        ak,vk = rng.randrange(110),rng.randrange(110)
        row = dict(kind=vk,x=rng.randrange(64),y=rng.randrange(64),owner=rng.choice([0,1,2]),
                   runtime_flags=rng.choice([0,4,8]),status=rng.choice([0,0,0,1,8]),
                   visible=rng.choice([0,1,255]),excluded=rng.choice([0,0,1]))
        x,y,weapon_range,minimum,terrain = rng.randrange(64),rng.randrange(64),rng.randrange(12),rng.randrange(3),rng.choice([0,2])
        entity(attacker,dict(kind=ak,x=x,y=y,owner=0));entity(victim,row)
        o.write(sqm+(row['y']*64+row['x'])*2,'H',terrain)
        o.write(0x918bd4,'BB',weapon_range,minimum)
        priorities.append(dict(attacker=ak,x=x,y=y,target=row,weapon_range=weapon_range,minimum=minimum,terrain=terrain,
                               result=call(0x4a9510,attacker,victim)))

    scans = []
    orders = [2,3,5,8,10,12,13,15,16,17]
    for _ in range(1000):
        ak,order = rng.choice([0,4,8,18,26,30,32,72,74,80,88,89]),rng.choice(orders)
        x,y = rng.randrange(8,56),rng.randrange(8,56)
        computer,upgrade,restricted,enhanced = rng.randrange(2),rng.randrange(2),rng.randrange(2),rng.randrange(2)
        entity(attacker,dict(kind=ak,x=x,y=y,owner=0))
        o.write(attacker+0x2e,'B',order)
        o.write(0x918cac,'B',computer);o.write(0x918c7c,'B',upgrade);o.write(0x91c178,'I',enhanced)
        targets=[]
        for i in range(rng.randrange(0,14)):
            targets.append(dict(kind=rng.choice([0,2,4,8,26,28,30,32,58,72,80,92]),
                                x=max(0,min(63,x+rng.randrange(-12,13))),y=max(0,min(63,y+rng.randrange(-12,13))),
                                owner=rng.choice([0,1,2]),runtime_flags=rng.choice([0,4,8]),
                                visible=rng.choice([0,1,255]),status=rng.choice([0,0,0,1]),excluded=rng.choice([0,0,1])))
        targets.sort(key=lambda row:row['y'])
        addresses=[]
        for i,row in enumerate(targets):
            address=o.HEAP+0x2000+i*0x100;addresses.append(address);entity(address,row)
        o.write(0x934a08,'I',len(targets))
        if addresses: o.write(0x934a10,'I'*len(addresses),*addresses)
        prior=rng.randrange(-1,len(targets)) if targets else -1
        o.write(attacker+0x54,'I',addresses[prior] if prior>=0 else 0)
        o.uc.mem_write(sqm,bytes(64*64*2))
        result=call(0x4a8e00,attacker,restricted)
        scans.append(dict(attacker=ak,x=x,y=y,order=order,computer=computer,upgrade=upgrade,restricted=restricted,
                          enhanced=enhanced,prior=prior,targets=targets,result=addresses.index(result) if result else -1))
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,scope=__doc__,rules=rules,
        order_flags=[o.read(0x8c16c8+i*2,'H')[0] for i in range(18)],masks=masks,distances=distances,priorities=priorities,scans=scans)),encoding='utf-8')
    print(f'Recorded {len(masks)} masks, {len(distances)} distances, {len(priorities)} priorities and {len(scans)} complete original scans; no callees stubbed')

if __name__ == '__main__': main()
