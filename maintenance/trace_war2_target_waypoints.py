"""Original target goal/range, footprint planning and warm-cache retention.

Goal getters 004c3c80/004c3c10, ground attack arrival 004d9420, and complete
004ec6b0 target-pointer planning execute with unchanged callees. No dependencies
are captured in these groups. Fixtures supply initialized relationship rows,
unitdata, SQM/REGM and ground pointers. This is not a dispatcher/animation trace.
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
    sqm, pointers, links, regions = [o.HEAP+i for i in (0x10000, 0x20000, 0x30000, 0x40000)]
    for at, address in [(0x91ad58, sqm), (0x91ad6c, pointers), (0x91ad74, links), (0x91ad7c, regions)]:
        o.write(at, 'I', address)
    # These are the relevant rows produced by 004d6a60 for opposing humans.
    o.write(0x919578, '256B', *([1]*256))
    o.write(0x919578, '16B', 1, *([0]*14), 1)
    o.write(0x91c178, 'I', 1)
    rng = random.Random(0x4c3c80)
    ground_kinds = [0, 2, 4, 8, 10, 18, 21, 24]
    target_kinds = [0, 2, 28, *range(58, 105)]

    def reset(width, sx, sy, tx, ty, moving, victim, raw_x, raw_y, order):
        o.write(0x918d10, 'H', width)
        o.uc.mem_write(unit, bytes(0x98))
        o.uc.mem_write(target, bytes(0x98))
        o.write(unit+0x18, 'hh', sx, sy)
        o.write(unit+0x27, 'B', moving)
        o.write(unit+0x2e, 'B', order)
        o.write(unit+0x84, 'hhI', raw_x, raw_y, target)
        o.write(target+0x18, 'hh', tx, ty)
        o.write(target+0x27, 'B', victim)
        o.write(target+0x2c, 'B', 1)
        o.write(target+8, 'B', 2)

    goals = []
    for trial in range(2048):
        moving = ground_kinds[trial % len(ground_kinds)]
        victim = target_kinds[(trial//len(ground_kinds)) % len(target_kinds)]
        sx, sy, tx, ty, rx, ry = [rng.randrange(4, 27) for _ in range(6)]
        regs = [0x4000]*1024
        if trial % 3:
            regs = [0x4000+int(x >= 16) for y in range(32) for x in range(32)]
        reset(32, sx, sy, tx, ty, moving, victim, rx, ry, 9 if trial & 1 else 12)
        o.write(regions, '1024H', *regs)
        o.write(0x918c7c, 'B', int(bool(trial & 2)))
        o.call(0x4c3c80, unit, out, timeout_us=0)
        goal = list(o.read(out, 'hh'))
        reached = bool(o.call(0x4d9420, unit, 9 if trial & 1 else 12, timeout_us=0))
        goals.append(dict(moving=moving, victim=victim, sx=sx, sy=sy, tx=tx, ty=ty, rx=rx, ry=ry,
                          regions=regs, goal=goal, reached=reached,
                          arrival_goal=list(o.read(unit+0x84, 'hh')),
                          attack_range=o.call(0x4ee660, unit, timeout_us=0) & 255))
    cases = []
    moving_kinds = [*ground_kinds, 28, 38]
    for trial in range(1536):
        width = 32 if trial < 768 else 64
        moving, victim = moving_kinds[trial % len(moving_kinds)], target_kinds[(trial//len(moving_kinds)) % len(target_kinds)]
        movement = 2 if moving == 28 else 1 if moving == 38 else 0
        coarse = moving in (28, 38)
        sx, sy, tx, ty = [rng.randrange(4, width-6) for _ in range(4)]
        if coarse:
            sx, sy = sx & ~1, sy & ~1
        if max(abs(tx-sx), abs(ty-sy)) < 5:
            sx = 4 if tx > width//2 else width-6
        rx, ry = (tx, ty) if trial % 7 else (width-7, 5)
        reset(width, sx, sy, tx, ty, moving, victim, rx, ry, 9 if trial & 1 else 12)
        o.write(unit+0x2a, 'B', movement)
        o.write(unit+0x1c, 'H', 2 if coarse else 0)
        o.write(unit+0x7e, 'B', 20)
        o.uc.mem_write(unit+0x30, b'\xff'*20)
        flags = [0]*(width*width)
        regs = [0x4000+int(x >= width//2) if trial % 3 else 0x4000 for y in range(width) for x in range(width)]
        for y in range(width):
            for x in range(width):
                i = y*width+x
                if min(x, y, width-1-x, width-1-y) < 2:
                    flags[i] = 0xffff
                elif trial % 4 == 1 and rng.random() < .12:
                    flags[i] = rng.choice([4, 0x40, 0x800])
                elif trial % 4 == 2 and x == width//2 and y < width-8:
                    flags[i] = 0x800
        flags[sy*width+sx] = 0
        o.write(sqm, f'{width*width}H', *flags)
        o.write(regions, f'{width*width}H', *regs)
        o.uc.mem_write(pointers, bytes(width*width*4))
        o.uc.mem_write(links, b'\xff'*(width*width))
        target_flags = o.read(0x9185f0+victim*4, 'I')[0]
        o.call(0x4b4910 if target_flags & 0x20 else 0x4b4a00, target, timeout_us=0)
        before = list(o.read(sqm, f'{width*width}H'))
        occupied = [i for i, ptr in enumerate(o.read(pointers, f'{width*width}I')) if ptr]
        found = bool(o.call(0x4ec6b0, unit, timeout_us=0))
        cases.append(dict(width=width, moving=moving, victim=victim, movement=movement, coarse=coarse,
                          sx=sx, sy=sy, tx=tx, ty=ty, rx=rx, ry=ry, order=9 if trial & 1 else 12,
                          flags=before, regions=regs, occupied=occupied, found=found,
                          cache=list(o.read(unit+0x30, '20B')), after=list(o.read(sqm, f'{width*width}H'))))
    warm = []
    for trial in range(192):
        moving, victim = ground_kinds[trial % len(ground_kinds)], target_kinds[trial % len(target_kinds)]
        tx, ty = 16+trial % 8, 16+(trial//8) % 8
        reset(32, 4, 4, tx, ty, moving, victim, 28, 28, 9)
        o.write(regions, '1024H', *([0x4000]*1024))
        before = [(trial+i) % 8 for i in range(20)]
        index = trial % 20
        o.write(unit+0x30, '20B', *before)
        o.write(unit+0x7e, 'B', index)
        reached = bool(o.call(0x4d9420, unit, 9, timeout_us=0))
        assert not reached
        found = bool(o.call(0x4ec6b0, unit, timeout_us=0))
        warm.append(dict(moving=moving, victim=victim, tx=tx, ty=ty, before=before, index=index,
                         goal=list(o.read(unit+0x84, 'hh')), found=found,
                         cache=list(o.read(unit+0x30, '20B')), after_index=o.read(unit+0x7e, 'B')[0]))
    validity = []
    for trial in range(2048):
        moving = [0, 2, 10, 28, 38, 54, 58, 100][trial % 8]
        owner, enhanced = (trial//8) % 16, bool((trial//128) & 1)
        present, dead = bool((trial//256) & 1), bool((trial//512) & 1)
        visible = rng.randrange(256)
        o.uc.mem_write(unit, bytes(0x98))
        o.uc.mem_write(target, bytes(0x98))
        o.write(unit+0x27, 'B', moving)
        o.write(unit+0x2c, 'B', owner)
        o.write(unit+0x88, 'I', target if present else 0)
        o.write(target+0x1e, 'H', 1 if dead else 0)
        o.write(target+0x29, 'B', visible)
        o.write(0x91c178, 'I', int(enhanced))
        result = bool(o.call(0x4d9e40, unit, timeout_us=0))
        validity.append(dict(moving=moving, owner=owner, enhanced=enhanced, present=present, dead=dead,
                             visible=visible, valid=result, kept=bool(o.read(unit+0x88, 'I')[0])))
    tables = dict(kind_flags=list(o.read(0x9185f0, '110I')), footprints=[list(o.read(0x917ad0+i*4, 'HH')) for i in range(110)],
                  masks=list(o.read(0x8c1ac8, '4H')), order_flags=list(o.read(0x8c16c8, '60H')))
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY, scope=__doc__, tables=tables, goals=goals, cases=cases, warm=warm, validity=validity)), encoding='utf-8')
    print(f'Recorded {len(goals)} target goal/range pairs, {len(cases)} full target-pointer planners, {len(warm)} warm-cache moves and {len(validity)} target-reference gates; no captured callees')


if __name__ == '__main__':
    main()
