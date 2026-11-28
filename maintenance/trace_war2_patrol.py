"""Ground Patrol admission, supplied arrival and remembered-order resume.

Admission runs 004ef210 -> 004d8860 -> 004d9b60 including clipping.
Arrival runs 004a9f30 with an explicitly supplied arrival position; it does
not run the movement dispatcher. Resume runs 004ef080 -> 004d8bd0 with only
script initialization 004dfee0 captured. The planner has a separate checker.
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
    rng = random.Random(0x4d8860)
    kinds = [0, 1, 4, 5, 8, 9, 10, 11, 14, 15, 24, 25]

    def reset(kind, enhanced, x, y, current=2):
        o.uc.mem_write(unit, bytes(0x98))
        o.write(unit+0x18, 'hh', x, y)
        o.write(unit+0x27, 'B', kind)
        o.write(unit+0x2e, 'BB', current, 60)
        o.write(unit+0x8d, 'B', 60)
        o.write(unit+0x70, 'I', 0x12345678)
        o.write(0x91c178, 'I', int(enhanced))

    def state():
        return dict(goal=list(o.read(unit+0x84, 'hh')), origin=list(o.read(unit+0x6c, 'hh')),
                    memory_origin=list(o.read(unit+0x90, 'hh')), memory_goal=list(o.read(unit+0x94, 'hh')),
                    remembered=o.read(unit+0x8d, 'B')[0], cooldown=o.read(unit+0x8e, 'B')[0],
                    queued=o.read(unit+0x2f, 'B')[0], cache_index=o.read(unit+0x7e, 'B')[0],
                    target=o.read(unit+0x88, 'I')[0], extra=o.read(unit+0x70, 'I')[0])

    admissions, arrivals = [], []
    for trial in range(576):
        kind, enhanced = kinds[trial % len(kinds)], bool((trial // len(kinds)) & 1)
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
        o.write(sqm, '1024H', *flags)
        o.write(regions, '1024H', *reg)
        reset(kind, enhanced, sx, sy)
        o.call(0x4ef210, unit, tx, ty, 0, 0x4d8860, timeout_us=0)
        admissions.append(dict(kind=kind, enhanced=enhanced, sx=sx, sy=sy, tx=tx, ty=ty,
                               flags=flags, regions=reg, state=state()))
        # Supply arrival at the clipped destination. The original callback must
        # remember this actual position, not the initially requested endpoint.
        x, y = o.read(unit+0x84, 'hh')
        o.write(unit+0x18, 'hh', x, y)
        o.write(unit+0x2e, 'BB', 5, 60)
        o.call(0x4a9f30, unit, timeout_us=0)
        arrivals.append(dict(**state()))

    o.uc.mem_write(0x4dfee0, b'\xc3')  # Script initialization only.
    flags, reg = [1]*1024, [0x4000]*1024
    for y in range(32):
        for x in range(22, 32):
            flags[y*32+x], reg[y*32+x] = 0x40, 0xffff
    o.write(sqm, '1024H', *flags)
    o.write(regions, '1024H', *reg)
    resumes = []
    for kind in kinds:
        for enhanced in [False, True]:
            for cooldown in [0, 1, 20, 40]:
                for x, y in [(8, 8), (20, 20), (24, 16)]:
                    reset(kind, enhanced, x, y, 9)
                    o.write(unit+0x6c, 'hh', 3, 4)
                    o.write(unit+0x84, 'hh', 16, 16)
                    o.write(unit+0x90, 'hh', 6, 8)
                    o.write(unit+0x94, 'hh', 28, 20)
                    o.write(unit+0x8d, 'BB', 5, cooldown)
                    o.write(unit+0x7e, 'B', 7)
                    o.call(0x4ef080, unit, 2, timeout_us=0)
                    resumes.append(dict(kind=kind, enhanced=enhanced, x=x, y=y,
                                        before_cooldown=cooldown, state=state()))
    tables = dict(masks=list(o.read(0x8c1ac8, '4H')), kind_flags=list(o.read(0x9185f0, '110I')),
                  order_flags=o.read(0x8c16c8+5*2, 'H')[0], arrival_range=o.read(0x8c1744+5, 'B')[0])
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY, scope=__doc__, tables=tables,
                                      flags=flags, regions=reg, admissions=admissions,
                                      arrivals=arrivals, resumes=resumes)), encoding='utf-8')
    print(f'Recorded {len(admissions)} Patrol admissions, {len(arrivals)} supplied arrivals, '
          f'{len(resumes)} resume paths (script initialization captured only)')


if __name__ == '__main__':
    main()
