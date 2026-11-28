"""Resource-depot selection in 004dab60/004da700 with original callees.

Runs 004eccf0 to construct native owner lists from supplied creation records,
then the complete depot selector, footprint distance and refinery-region scan.
No dependencies are captured. Map regions, completion flags and the querying
worker are supplied; pathfinding, mine entry and the dispatcher are not run.
"""
import argparse
import hashlib
import json
import random
from pathlib import Path
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY, load_units


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    a = p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported original executable')
    o = NativeOracle(a.exe)
    load_units(o, a.exe)
    worker, pool, regions, result = [o.HEAP+i for i in (0x2000, 0x3000, 0x10000, 0x20000)]
    o.write(0x918d10, 'H', 64)
    o.write(0x91ad7c, 'I', regions)
    rng = random.Random(0x4dab60)
    kinds = [58, 59, 74, 75, 76, 77, 84, 85, 86, 87, 88, 89, 90, 91]
    cases = []
    for trial in range(2048):
        wk = [2, 3, 26, 27][trial % 4]
        owner = (trial // 4) % 8
        cargo = [0, 0x20, 0x60, 0xa0, 0xe0][(trial // 32) % 5]
        x, y = rng.randrange(6, 56), rng.randrange(6, 56)
        reg = [0x4000]*4096
        # All native owner-list allocator operations run unchanged.
        o.uc.mem_write(0x934848, bytes(8*4))
        o.uc.mem_write(0x934890, bytes(16*2))
        o.write(0x934880, 'I', pool)
        o.write(0x934888, 'B', 0)
        o.write(0x93488c, 'H', 200)
        o.write(0x91bfb8, 'I', 200)
        o.write(0x9348ac, 'I', 8)
        o.uc.mem_write(pool, bytes(8*0x98))
        for i in range(8):
            o.write(pool+i*0x98+0x68, 'I', pool+(i+1)*0x98 if i < 7 else 0)
        candidates = []
        for i in range(8):
            kind = rng.choice(kinds)
            co = owner if rng.random() < .75 else (owner+1) % 8
            cx, cy = rng.randrange(4, 56), rng.randrange(4, 56)
            ready = rng.random() < .7
            if trial % 8 == 0:
                kind, co, cx, cy, ready = (84 if wk >= 26 else 74), owner, 28, 28, True
            ptr = o.call(0x4eccf0, co, timeout_us=0)
            assert ptr == pool+i*0x98
            o.write(ptr+0x18, 'hh', cx, cy)
            o.write(ptr+0x27, 'B', kind)
            o.write(ptr+0x1e, 'H', 0x80 if ready else 0x100)
            width, height = o.read(0x917ad0+kind*4, 'hh')
            r = rng.choice([0x4000, 0x4001, 0xffff])
            for yy in range(cy, cy+height):
                for xx in range(cx, cx+width):
                    reg[yy*64+xx] = r
            if trial % 8 == 1:
                reg[cy*64+cx] = 0x4001
                reg[(cy+height-1)*64+cx+width-1] = 0x4000
            candidates.append(dict(id=i+1, kind=kind, owner=co, x=cx, y=cy, ready=ready))
        reg[y*64+x] = 0x4000
        o.write(regions, '4096H', *reg)
        o.uc.mem_write(worker, bytes(0x98))
        o.write(worker+0x18, 'hh', x, y)
        o.write(worker+0x27, 'B', wk)
        o.write(worker+0x2c, 'B', owner)
        o.write(worker+0x75, 'B', cargo)
        found = bool(o.call(0x4dab60, worker, result, timeout_us=0))
        chosen = o.read(result, 'I')[0]
        # Preserve the actual list order rather than infer it in the checker.
        order, ptr = [], o.read(0x934848+owner*4, 'I')[0]
        while ptr:
            order.append((ptr-pool)//0x98+1)
            ptr = o.read(ptr+0x68, 'I')[0]
        cases.append(dict(kind=wk, owner=owner, cargo=cargo, x=x, y=y, regions=reg,
                          candidates=candidates, order=order, found=found,
                          selected=(chosen-pool)//0x98+1 if chosen else 0))
    tables = dict(flags=list(o.read(0x9185f0, '110I')), footprints=list(o.read(0x917ad0, '220h')))
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY, scope=__doc__, tables=tables,
                                      cases=cases)), encoding='utf-8')
    print(f'Recorded {len(cases)} original depot selections with native owner-list allocation; no captured dependencies')


if __name__ == '__main__':
    main()
