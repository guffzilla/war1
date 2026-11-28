"""Original transport destination clipping and coastal destination normalization.

004d9910 and 004d9a70 execute with their original grid/vector/spiral callees.
The 004ef210 entry captures only its final order callback and order/UI cleanup;
its transport coordinate normalization and pointer clearing execute unchanged.
Command-entry cases use carrier order 2; queued/reentrant admission is outside
this comparison.
These are destination comparisons, not full native path/dispatcher traces.
"""
import argparse
import hashlib
import json
import random
from pathlib import Path

from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY, load_units


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--exe', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    if hashlib.sha256(args.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported original executable')
    o = NativeOracle(args.exe)
    load_units(o, args.exe)
    flags, regions, unit = o.HEAP+0x10000, o.HEAP+0x18000, o.HEAP+0x2000
    target, callback = unit+0x98, o.HEAP+0x4000
    o.write(0x918d10, 'H', 32)
    o.write(0x91ad58, 'I', flags)
    o.write(0x91ad7c, 'I', regions)
    masks = list(o.read(0x8c1ac8, '4H'))
    o.uc.mem_write(callback, b'\xc3')
    for address in [0x4d9b60]:
        o.uc.mem_write(address, b'\xc3')
    rng = random.Random(0x4d9a70)
    clips, coastal, commands = [], [], []
    for trial in range(320):
        sx, sy, tx, ty = [rng.randrange(2, 30) for _ in range(4)]
        if trial % 10 == 0:
            tx, ty = sx, sy
        fs = [rng.choice([0, 1, 2, 0x40, 0x100, 0x101, 0x102, 0x800]) for _ in range(1024)]
        rs = [rng.randrange(0x4000, 0x4003) for _ in range(1024)]
        if trial % 5 == 0:
            fs = [1]*1024
        if trial % 5 == 1:
            rs = [0x4000]*1024
        # Coherent opposing coasts supplement adversarial flag/region grids.
        if trial % 5 == 2:
            fs = [(1 if x < 10 or x > 21 else 2 if x in (10, 21) else 0x40)
                  for y in range(32) for x in range(32)]
            rs = [(0x4000 if x <= 10 else 0x4001 if x >= 21 else 0xffff)
                  for y in range(32) for x in range(32)]
        o.write(flags, '1024H', *fs)
        o.write(regions, '1024H', *rs)
        for movement in [2, 3]:
            for restrict in [False, True]:
                for force in [False, True]:
                    o.uc.mem_write(unit, bytes(0x98))
                    o.write(unit+0x18, 'hh', sx, sy)
                    o.write(unit+0x27, 'B', 28)
                    o.write(unit+0x2a, 'B', movement)
                    o.write(unit+0x84, 'hh', tx, ty)
                    o.write(0x9185f0+28*4, 'I', 0x408 if restrict else 0x40a)
                    o.call(0x4d9910, unit, int(force), timeout_us=0)
                    x, y = o.read(unit+0x84, 'hh')
                    clips.append(dict(sx=sx, sy=sy, tx=tx, ty=ty, flags=fs,
                                      regions=rs, movement=movement, restrict=restrict,
                                      force=force, x=x, y=y))
        o.uc.mem_write(unit, bytes(0x98))
        o.write(unit+0x18, 'hh', sx, sy)
        o.write(unit+0x27, 'B', 28)
        o.write(unit+0x2a, 'B', 3)
        o.write(unit+0x1c, 'H', 0x42)
        o.write(unit+0x84, 'hh', tx, ty)
        o.write(0x9185f0+28*4, 'I', 0x408)
        o.call(0x4d9a70, unit, timeout_us=0)
        x, y = o.read(unit+0x84, 'hh')
        coastal.append(dict(sx=sx, sy=sy, tx=tx, ty=ty, flags=fs, regions=rs,
                            x=x, y=y, movement=o.read(unit+0x2a, 'B')[0],
                            unit_flags=o.read(unit+0x1c, 'H')[0]))
        for follow in [False, True]:
            o.uc.mem_write(unit, bytes(0x98*2))
            o.write(unit+0x18, 'hh', sx, sy)
            o.write(unit+0x27, 'B', 28)
            o.write(unit+0x2a, 'B', 2)
            o.write(unit+0x2e, 'B', 2)
            o.write(target+0x18, 'hh', tx, ty)
            o.call(0x4ef210, unit, tx, ty, target if follow else 0, callback, timeout_us=0)
            gx, gy = o.read(unit+0x6c, 'hh')
            x, y = o.read(unit+0x84, 'hh')
            commands.append(dict(sx=sx, sy=sy, tx=tx, ty=ty, flags=fs,
                                 regions=rs, follow=follow, x=x, y=y, gx=gx, gy=gy,
                                 linked=o.read(unit+0x88, 'I')[0] == target))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(dict(source_sha256=IDENTITY, scope=__doc__,
                                          masks=masks, clips=clips, coastal=coastal,
                                          commands=commands)), encoding='utf-8')
    print(f'Recorded {len(clips)} native clips, {len(coastal)} coastal normalizations and {len(commands)} Move/follow destinations')


if __name__ == '__main__':
    main()
