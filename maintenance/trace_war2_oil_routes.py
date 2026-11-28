"""Original tanker resource admissions, arrival, caches and waypoint consumption.

Executes 004ef210/004d85e0/004d8960, clipping, commit 004ed950, 004d9420, 004ec6b0 and
004ec8d0 unchanged, with native class-2 flags and initialized relation rows.
Chains explicitly move the logical anchor using 004b5000/004b4a00 after an
admitted waypoint. They do not execute pixel animation, destination-reservation
cadence, blocked retry/queued-order dispatch, containment, AI or whole sessions.
No dependencies are captured. Only legal even class-2 starting anchors occur.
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
    unit, target, out = [o.HEAP+i for i in (0x2000, 0x3000, 0x4000)]
    script_at = o.HEAP+0x50000
    script = (a.exe.parent/'data/Rez/script.bin').read_bytes()
    o.uc.mem_write(script_at,script)
    o.write(0x9340b8,'I',script_at)
    sqm, pointers, links, regions = [o.HEAP+i for i in (0x10000, 0x20000, 0x30000, 0x40000)]
    for at, address in [(0x91ad58, sqm), (0x91ad6c, pointers), (0x91ad74, links), (0x91ad7c, regions)]:
        o.write(at, 'I', address)
    o.write(0x919578, '256B', *([1]*256))
    o.write(0x919578, '16B', 1, *([0]*14), 1)
    o.write(0x91c178, 'I', 1)
    rng = random.Random(0x26c9e60)
    tables = dict(kind_flags=list(o.read(0x9185f0, '110I')),
                  footprints=[list(o.read(0x917ad0+i*4, 'HH')) for i in range(110)],
                  masks=list(o.read(0x8c1ac8, '4H')),
                  movement_flags=list(o.read(0x8c1ac0, '4H')),
                  order_flags=list(o.read(0x8c16c8, '60H')),
                  ranges=list(o.read(0x8c1744, '60B')))
    assert tables['movement_flags'][2] & 2
    cases = []
    for trial in range(768):
        width = 32 if trial < 256 else 64 if trial < 640 else 128
        kind = 26+trial % 2
        order = 23 if (trial//2) % 2 == 0 else 24
        victim = (86 if order == 23 else [72,84][(trial//4) % 2])+kind-26
        sx, sy = [rng.randrange(4, width-6) & ~1 for _ in range(2)]
        tx, ty = [rng.randrange(4, width-6) for _ in range(2)]
        if trial % 11 == 0:
            sx, sy = (tx-2) & ~1, (ty+1) & ~1
        elif trial % 8 == 0:
            sx, sy, tx, ty = 4, 8, width-8, 8+(trial % 2)
        flags, regs = [0x40]*(width*width), [0x4000]*(width*width)
        mode = (trial//8) % 8
        for y in range(width):
            for x in range(width):
                i = y*width+x
                if min(x,y,width-1-x,width-1-y) < 2:
                    flags[i], regs[i] = 0xffff, 0xffff
                elif mode == 1 and rng.random() < .12:
                    flags[i] = rng.choice([1,2,0x800,0x140])
                elif mode in (2,3) and x in (width//2,width//2+1) and (mode == 3 or y < width-8):
                    flags[i], regs[i] = 1, 0x4001
                elif mode == 4 and x % 2 == 1 and y % 2 == 1:
                    flags[i] = 0x800  # Odd cells do not block the even ship grid.
                elif mode == 5 and x >= width//2:
                    regs[i] = 0x4001
                elif mode == 6 and rng.random() < .1:
                    flags[i] = 0x140
        # Delivery buildings span a supplied shore: only the bottom/right
        # footprint edge is water in these cases. Platforms remain on water.
        for y in range(ty,ty+3):
            for x in range(tx,tx+3):
                shore = order == 24 and (x == tx+2 or y == ty+2)
                flags[y*width+x] = 0x40 if order == 23 or shore else 1
                regs[y*width+x] = 0x4000 if order == 23 or shore else 0x4001
        # Avoid overlapping supplied units; other obstacles may block the path.
        if tx <= sx < tx+3 and ty <= sy < ty+3:
            sx, sy = 4, width-6
        flags[sy*width+sx], regs[sy*width+sx] = 0x40, 0x4000
        o.write(0x918d10, 'H', width)
        o.write(sqm, f'{width*width}H', *flags)
        o.write(regions, f'{width*width}H', *regs)
        o.uc.mem_write(pointers, bytes(width*width*4))
        o.uc.mem_write(links, b'\xff'*(width*width))
        o.uc.mem_write(unit, bytes(0x98))
        o.uc.mem_write(target, bytes(0x98))
        o.write(unit+0x18, 'hh', sx, sy)
        o.write(unit+0x27, 'B', kind)
        o.write(unit+0x2a, 'B', 2)
        o.write(unit+0x1c, 'H', tables['movement_flags'][2])
        o.write(unit+0x2e, 'BB', 2,60)
        o.write(unit+0x8d, 'B', 60)
        o.write(unit+0x75, 'B', 0 if order == 23 else 0x20)
        o.write(target+0x18, 'hh', tx, ty)
        o.write(target+0x27, 'B', victim)
        o.write(target+0x29, 'B', 1)
        o.write(target+0x1e, 'H', 0x80)
        o.call(0x4b4910, target, timeout_us=0)
        base = list(o.read(sqm, f'{width*width}H'))
        o.call(0x4b4a00, unit, timeout_us=0)
        before = list(o.read(sqm, f'{width*width}H'))
        o.call(0x4ef210, unit, tx, ty, target, 0x4d85e0 if order == 23 else 0x4d8960, timeout_us=0)
        command_goal = list(o.read(unit+0x84, 'hh'))
        queued, cargo = o.read(unit+0x2f, 'B')[0], o.read(unit+0x75, 'B')[0]
        o.call(0x4ed950, unit, timeout_us=0)
        assert o.read(unit+0x2e,'B')[0] == order
        assert o.read(unit+8,'B')[0] == (4 if order == 23 else 2)
        reached = bool(o.call(0x4d9420, unit, order, timeout_us=0))
        goal = list(o.read(unit+0x84, 'hh'))
        o.write(unit+0x7e, 'B', 20)
        o.uc.mem_write(unit+0x30, b'\xff'*20)
        found = bool(o.call(0x4ec6b0, unit, timeout_us=0))
        cache = list(o.read(unit+0x30, '20B'))
        after = list(o.read(sqm, f'{width*width}H'))
        chain = []
        if trial % 3 == 0:
            o.write(unit+0x7e, 'B', 20)
            o.uc.mem_write(unit+0x30, b'\xff'*20)
            for step in range(512):
                x,y = o.read(unit+0x18, 'hh')
                arrived = bool(o.call(0x4d9420, unit, order, timeout_us=0))
                row = dict(x=x,y=y,goal=list(o.read(unit+0x84,'hh')),arrived=arrived)
                chain.append(row)
                if arrived:
                    break
                row['found'] = bool(o.call(0x4ec6b0, unit, timeout_us=0))
                row['cache'] = list(o.read(unit+0x30,'20B'))
                row['index'] = o.read(unit+0x7e,'B')[0]
                if not row['found']:
                    break
                row['admitted'] = bool(o.call(0x4ec8d0, unit, out, timeout_us=0))
                row['next'] = list(o.read(out,'hh'))
                if not row['admitted']:
                    break
                o.call(0x4b5000, unit, timeout_us=0)
                o.write(unit+0x18, 'hh', *row['next'])
                o.call(0x4b4a00, unit, timeout_us=0)
            else:
                raise RuntimeError(f'Unterminated supplied chain {trial}')
        cases.append(dict(width=width,kind=kind,victim=victim,order=order,sx=sx,sy=sy,tx=tx,ty=ty,
                          base=base,flags=before,regions=regs,command_goal=command_goal,
                          queued=queued,cargo=cargo,reached=reached,goal=goal,found=found,
                          cache=cache,after=after,chain=chain))
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,scope=__doc__,tables=tables,cases=cases)),encoding='utf-8')
    print(f'Recorded {len(cases)} tanker admissions/arrivals/caches and {sum(len(c["chain"]) for c in cases)} supplied-anchor visits; no captured dependencies')


if __name__ == '__main__':
    main()
