"""Full native passive-transport waypoint construction through 004ec6b0.

Original direct-line, two-edge searches, simplification, 20-byte cache and
scratch cleanup execute unchanged; no planner callees are captured. Fixtures
supply point destinations (no follow target/aggressor), known SQM/occupancy and
relationship grids, class 2/3 and explicit fine/coarse navigation flags.
This does not execute the animation/order dispatcher or map reservation timing.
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
    sqm, occupants, directions = o.HEAP+0x10000, o.HEAP+0x20000, o.HEAP+0x30000
    unit, other_base = o.HEAP+0x2000, o.HEAP+0x4000
    for address, value in [(0x91ad58, sqm), (0x91ad6c, occupants), (0x91ad74, directions)]:
        o.write(address, 'I', value)
    o.write(0x91c178, 'H', 0)
    o.write(0x919578, '16B', 1, *([0]*15))
    # Historical synthetic input, not 004d6a60's initialized row-15 default.
    # Use trace_war2_point_waypoints.py --initialized-relationships for that.
    o.write(0x919668, '16B', *([0]*16))
    rng = random.Random(0x4ec6b0)
    cases = []
    for trial in range(768):
        width = 32 if trial < 256 else 64 if trial < 512 else 128
        coarse = bool(trial & 1)
        movement = 2 if trial & 2 else 3
        sx, sy, tx, ty = [rng.randrange(4, width-4) for _ in range(4)]
        if coarse:
            sx, sy = sx & ~1, sy & ~1
        if (sx, sy) == (tx & ~int(coarse), ty & ~int(coarse)):
            tx = (sx+8) % (width-8)+4
        flags = [0x40]*(width*width)
        for y in range(width):
            for x in range(width):
                if x < 2 or y < 2 or x >= width-2 or y >= width-2:
                    flags[y*width+x] = 0x903
                elif trial % 6 == 1 and rng.random() < .14:
                    flags[y*width+x] = 1
                elif trial % 6 == 2 and x in (width//2, width//2+1) and y < width-8:
                    flags[y*width+x] = 1
                elif trial % 6 == 3 and width//3 <= x < width*2//3 and width//3 <= y < width*2//3:
                    flags[y*width+x] = 1
                elif trial % 6 == 4 and rng.random() < .2:
                    flags[y*width+x] = 2
        flags[sy*width+sx] = 0x40
        occ = []
        occupancy = [0]*(width*width)
        o.uc.mem_write(other_base, bytes(0x98*12))
        if trial % 6 == 5:
            for i in range(12):
                x, y = rng.randrange(4, width-4), rng.randrange(4, width-4)
                if coarse:
                    x, y = x & ~1, y & ~1
                if (x, y) == (sx, sy):
                    continue
                at = other_base+i*0x98
                owner, state = i % 2, 3 if i % 3 else 2
                flags[y*width+x] |= 0x100
                occupancy[y*width+x] = at
                o.write(at+0x2c, 'B', owner)
                o.write(at+8, 'B', state)
                occ.append(dict(x=x, y=y, owner=owner, state=state))
        o.write(0x918d10, 'H', width)
        o.write(sqm, f'{width*width}H', *flags)
        o.write(occupants, f'{width*width}I', *occupancy)
        o.uc.mem_write(directions, b'\xff'*(width*width))
        o.uc.mem_write(unit, bytes(0x98))
        o.uc.mem_write(unit+0x30, b'\xff'*20)
        o.write(unit+0x18, 'hh', sx, sy)
        o.write(unit+0x84, 'hh', tx, ty)
        o.write(unit+0x27, 'B', 28+trial % 2)
        o.write(unit+0x2a, 'B', movement)
        o.write(unit+0x2e, 'B', 3 if movement == 2 else 30)
        o.write(unit+0x1c, 'H', 2 if coarse else 0)
        o.write(unit+0x7e, 'B', 20)
        result = bool(o.call(0x4ec6b0, unit, timeout_us=0))
        cache = list(o.read(unit+0x30, '20B'))
        after = list(o.read(sqm, f'{width*width}H'))
        cases.append(dict(width=width, sx=sx, sy=sy, tx=tx, ty=ty, movement=movement,
                          coarse=coarse, flags=flags, occupants=occ, found=result,
                          cache=cache, after=after))
    arrivals = []
    for order in [3, 6, 30]:
        for coarse in [False, True]:
            for dx in range(-3, 4):
                for dy in range(-3, 4):
                    o.uc.mem_write(unit, bytes(0x98))
                    o.write(unit+0x18, 'hh', 20, 20)
                    o.write(unit+0x84, 'hh', 20+dx, 20+dy)
                    o.write(unit+0x27, 'B', 28)
                    o.write(unit+0x2e, 'B', order)
                    o.write(unit+0x1c, 'H', 2 if coarse else 0)
                    reached = bool(o.call(0x4d9420, unit, 32 if order == 30 else order, timeout_us=0))
                    arrivals.append(dict(order=order, coarse=coarse, dx=dx, dy=dy, reached=reached))
    admissions = []
    o.write(0x918d10, 'H', 32)
    out = o.HEAP+0x5000
    for movement in [2, 3]:
        for coarse in [False, True]:
            for direction in range(8):
                for tile_flags in [0, 1, 2, 0x40, 0x100, 0x200, 0x800, 0x10, 0x140, 0x240, 0x840, 0x400]:
                    o.write(sqm, '1024H', *([0]*1024))
                    o.uc.mem_write(unit, bytes(0x98))
                    o.write(unit+0x18, 'hh', 10, 10)
                    o.write(unit+0x2a, 'B', movement)
                    o.write(unit+0x1c, 'H', 2 if coarse else 0)
                    o.write(unit+0x30, 'B', direction)
                    o.write(unit+10, 'B', 7)
                    step = 2 if coarse else 1
                    x = 10+o.read(0x8bf100+direction, 'b')[0]*step
                    y = 10+o.read(0x8bf108+direction, 'b')[0]*step
                    o.write(sqm+(y*32+x)*2, 'H', tile_flags)
                    clear = bool(o.call(0x4ec8d0, unit, out, timeout_us=0))
                    nx, ny = o.read(out, 'hh')
                    admissions.append(dict(movement=movement, coarse=coarse, direction=direction,
                                           flags=tile_flags, clear=clear, x=nx, y=ny,
                                           index=o.read(unit+0x7e, 'B')[0], after_direction=o.read(unit+10, 'B')[0]))
    marks = []
    o.write(0x918d10, 'H', 32)
    for kind in range(58, 105):
        o.write(sqm, '1024H', *([0x40]*1024))
        o.uc.mem_write(occupants, bytes(4096))
        o.uc.mem_write(unit, bytes(0x98))
        o.write(unit+0x18, 'hh', 4, 6)
        o.write(unit+0x27, 'B', kind)
        o.call(0x4b4910, unit, timeout_us=0)
        w, h = o.read(0x917ad0+kind*4, 'HH')
        marks.append(dict(kind=kind, w=w, h=h, after=list(o.read(sqm, '1024H'))))
    tables = dict(dx=list(o.read(0x8bf100, '8b')), dy=list(o.read(0x8bf108, '8b')),
                  simplify=list(o.read(0x8415c8, '64B')), masks=list(o.read(0x8c1ac8, '4H')))
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY, scope=__doc__, tables=tables,
                                      cases=cases, marks=marks, arrivals=arrivals, admissions=admissions)), encoding='utf-8')
    print(f'Recorded {len(cases)} full native waypoint constructions, {len(marks)} structure grids, {len(arrivals)} arrivals and {len(admissions)} step gates (no captured dependencies)')


if __name__ == '__main__':
    main()
