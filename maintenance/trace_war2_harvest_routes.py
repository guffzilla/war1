"""Original ground resource-building orders 23/24 and their target caches.

Runs 004ef210 admission with 004d85e0/004d8960 callbacks, 004d9b60 clipping,
004d9420 arrival and complete 004ec6b0 planning unchanged. No dependencies
are captured. Inputs supply initialized relations, unitdata, SQM/REGM and a
visible resource building. This does not run mine containment or dispatcher.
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
    unit, target = o.HEAP+0x2000, o.HEAP+0x3000
    sqm, pointers, links, regions = [o.HEAP+i for i in (0x10000, 0x20000, 0x30000, 0x40000)]
    for at, address in [(0x91ad58, sqm), (0x91ad6c, pointers), (0x91ad74, links), (0x91ad7c, regions)]:
        o.write(at, 'I', address)
    o.write(0x919578, '256B', *([1]*256))
    o.write(0x919578, '16B', 1, *([0]*14), 1)
    o.write(0x91c178, 'I', 1)
    rng = random.Random(0x4d85e0)
    cases = []
    depots = [74, 75, 76, 77, 88, 89, 90, 91]
    for trial in range(1024):
        width = 32 if trial < 512 else 64
        order = 23 if trial % 2 == 0 else 24
        kind = [2, 3][(trial//2) % 2]
        victim = 92 if order == 23 else depots[(trial//4) % len(depots)]
        sx, sy, tx, ty = [rng.randrange(4, width-6) for _ in range(4)]
        if trial % 7 == 0:
            sx, sy = tx-1, ty+1
        flags = [1]*(width*width)
        regs = [0x4000]*(width*width)
        for y in range(width):
            for x in range(width):
                i = y*width+x
                if min(x, y, width-1-x, width-1-y) < 2:
                    flags[i] = 0xffff
                elif trial % 4 == 1 and rng.random() < .12:
                    flags[i] = rng.choice([4, 0x40, 0x800])
                elif trial % 4 == 2 and x == width//2 and y < width-8:
                    flags[i] = 0x800
        flags[sy*width+sx] = 1
        o.write(0x918d10, 'H', width)
        o.write(sqm, f'{width*width}H', *flags)
        o.write(regions, f'{width*width}H', *regs)
        o.uc.mem_write(pointers, bytes(width*width*4))
        o.uc.mem_write(links, b'\xff'*(width*width))
        o.uc.mem_write(unit, bytes(0x98))
        o.uc.mem_write(target, bytes(0x98))
        o.write(unit+0x18, 'hh', sx, sy)
        o.write(unit+0x27, 'B', kind)
        o.write(unit+0x2e, 'BB', 2, 60)
        o.write(unit+0x8d, 'B', 60)
        o.write(unit+0x75, 'B', 0 if order == 23 else 0x60 if victim in (76, 77) else 0xa0)
        o.write(target+0x18, 'hh', tx, ty)
        o.write(target+0x27, 'B', victim)
        o.write(target+0x29, 'B', 1)
        o.write(target+0x1e, 'H', 0x80)
        o.call(0x4b4910, target, timeout_us=0)
        before = list(o.read(sqm, f'{width*width}H'))
        o.call(0x4ef210, unit, tx, ty, target, 0x4d85e0 if order == 23 else 0x4d8960, timeout_us=0)
        command_goal = list(o.read(unit+0x84, 'hh'))
        queued, cargo = o.read(unit+0x2f, 'B')[0], o.read(unit+0x75, 'B')[0]
        o.write(unit+0x2e, 'B', order)
        reached = bool(o.call(0x4d9420, unit, order, timeout_us=0))
        goal = list(o.read(unit+0x84, 'hh'))
        o.write(unit+0x7e, 'B', 20)
        o.uc.mem_write(unit+0x30, b'\xff'*20)
        found = bool(o.call(0x4ec6b0, unit, timeout_us=0))
        cases.append(dict(width=width, kind=kind, victim=victim, order=order,
                          sx=sx, sy=sy, tx=tx, ty=ty, flags=before, regions=regs,
                          command_goal=command_goal, queued=queued, cargo=cargo,
                          reached=reached, goal=goal, found=found,
                          cache=list(o.read(unit+0x30, '20B')),
                          after=list(o.read(sqm, f'{width*width}H'))))
    tables = dict(kind_flags=list(o.read(0x9185f0, '110I')),
                  footprints=[list(o.read(0x917ad0+i*4, 'HH')) for i in range(110)],
                  masks=list(o.read(0x8c1ac8, '4H')),
                  order_flags=list(o.read(0x8c16c8, '60H')),
                  ranges=list(o.read(0x8c1744, '60B')))
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY, scope=__doc__, tables=tables, cases=cases)), encoding='utf-8')
    print('Recorded 1024 original resource admissions, arrivals and complete caches/SQM; no captured dependencies')


if __name__ == '__main__':
    main()
