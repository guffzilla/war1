"""Ground attack-move admission/clipping, finish and immediate-idle transitions.

Admission executes 004ef210 -> 004d8250 -> 004d9b60 unchanged, including clipping
and remembered-coordinate writes. Finish executes 004a9f10 -> 004ef080 with the
original reissue/clipping path; only script initialization 004dfee0 is captured.
Immediate-idle fixtures execute 004eefc0 with that same script capture. They
supply the no-route transition, not the full dispatcher/acquisition decision.
Point planning and occupancy policy have a separate full native checker.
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
    unit, sqm, pointers, regions = [o.HEAP+i for i in (0x2000, 0x10000, 0x20000, 0x30000)]
    for at, address in [(0x91ad58, sqm), (0x91ad6c, pointers), (0x91ad7c, regions)]:
        o.write(at, 'I', address)
    o.write(0x918d10, 'H', 32)
    o.uc.mem_write(pointers, bytes(4096))
    rng = random.Random(0x4d8251)
    kinds = [0, 2, 4, 8, 10, 14]
    admissions = []
    for trial in range(576):
        kind = kinds[trial % len(kinds)]
        enhanced = bool((trial // len(kinds)) & 1)
        sx, sy, tx, ty = [rng.randrange(4, 28) for _ in range(4)]
        flags, reg = [1]*1024, [0x4000]*1024
        for y in range(32):
            for x in range(32):
                i = y*32+x
                if trial % 4 == 1 and x >= 16:
                    flags[i], reg[i] = 0x40, 0xffff
                elif trial % 4 == 2 and rng.random() < .25:
                    flags[i] = rng.choice([4, 8, 0x800, 0x100])
                elif trial % 4 == 3:
                    reg[i] += int(x >= 16)
        flags[sy*32+sx] = 1
        flags[ty*32+tx] &= ~0xc  # Ground attack-move, not the wall callback.
        o.write(sqm, '1024H', *flags)
        o.write(regions, '1024H', *reg)
        o.write(0x91c178, 'I', int(enhanced))
        o.uc.mem_write(unit, bytes(0x98))
        o.write(unit+0x18, 'hh', sx, sy)
        o.write(unit+0x27, 'B', kind)
        o.write(unit+0x2e, 'BB', 2, 60)
        o.write(unit+0x8d, 'B', 60)
        o.call(0x4ef210, unit, tx, ty, 0, 0x4d8250, timeout_us=0)
        admissions.append(dict(kind=kind, enhanced=enhanced, sx=sx, sy=sy, tx=tx, ty=ty,
                               flags=flags, regions=reg, goal=list(o.read(unit+0x84, 'hh')),
                               remembered=o.read(unit+0x8d, 'B')[0],
                               memory=list(o.read(unit+0x90, 'hh')),
                               queued=o.read(unit+0x2f, 'B')[0], cache_index=o.read(unit+0x7e, 'B')[0]))
    o.uc.mem_write(0x4dfee0, b'\xc3')  # Only script initialization, for remaining groups.
    flags, reg = [1]*1024, [0x4000]*1024
    for y in range(32):
        for x in range(22, 32):
            flags[y*32+x], reg[y*32+x] = 0x40, 0xffff
    o.write(sqm, '1024H', *flags)
    o.write(regions, '1024H', *reg)
    finishes = []
    for kind in kinds:
        for enhanced in [False, True]:
            for cooldown in [0, 1, 20]:
                for dx in range(-4, 5):
                    for dy in range(-4, 5):
                        o.uc.mem_write(unit, bytes(0x98))
                        o.write(unit+0x18, 'hh', 20+dx, 20+dy)
                        o.write(unit+0x27, 'B', kind)
                        o.write(unit+0x2e, 'BB', 10, 60)
                        o.write(unit+0x84, 'hh', 16, 16)
                        o.write(unit+0x90, 'hh', 20, 20)
                        o.write(unit+0x8d, 'BB', 10, cooldown)
                        o.write(unit+0x54, 'I', unit+0x1000)
                        o.write(unit+0x7e, 'B', 7)
                        o.write(0x91c178, 'I', int(enhanced))
                        result = o.call(0x4a9f10, unit, timeout_us=0)
                        finishes.append(dict(kind=kind, enhanced=enhanced, cooldown=cooldown, dx=dx, dy=dy,
                                             goal=list(o.read(unit+0x84, 'hh')), queued=o.read(unit+0x2f, 'B')[0],
                                             remembered=o.read(unit+0x8d, 'B')[0], next_cooldown=o.read(unit+0x8e, 'B')[0],
                                             cache_index=o.read(unit+0x7e, 'B')[0], aggressor=o.read(unit+0x54, 'I')[0],
                                             result=result))
    idle = []
    for cooldown in [0, 1, 20]:
        o.uc.mem_write(unit, bytes(0x98))
        o.write(unit+0x27, 'B', 0)
        o.write(unit+0x2e, 'BB', 10, 60)
        o.write(unit+0x8d, 'BB', 10, cooldown)
        o.write(0x91c178, 'I', 1)
        o.call(0x4eefc0, unit, 2, timeout_us=0)
        idle.append(dict(cooldown=cooldown, order=o.read(unit+0x2e, 'B')[0],
                         queued=o.read(unit+0x2f, 'B')[0], remembered=o.read(unit+0x8d, 'B')[0],
                         next_cooldown=o.read(unit+0x8e, 'B')[0]))
    tables = dict(masks=list(o.read(0x8c1ac8, '4H')), kind_flags=list(o.read(0x9185f0, '110I')))
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY, scope=__doc__, tables=tables,
                                      flags=flags, regions=reg, admissions=admissions, finishes=finishes, idle=idle)), encoding='utf-8')
    print(f'Recorded {len(admissions)} full attack-move admissions, {len(finishes)} finish/reissue paths and {len(idle)} supplied immediate-idle transitions')


if __name__ == '__main__':
    main()
