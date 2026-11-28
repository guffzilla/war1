"""Original transport shoreline line gate and departure-anchor search.

004d9f80 executes with its original 004ce760/004ce500 line walker.
004e2e40 executes with the original 004d93e0 even-anchor/mask callback.
No route planner, dispatcher, rendering or sound is substituted into these
results: they are coordinate selectors, not full native voyage traces.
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
    flags, regions, unit = o.HEAP+0x10000, o.HEAP+0x18000, o.HEAP+0x2000
    o.write(0x918d10, 'H', 32)
    o.write(0x91ad58, 'I', flags)
    o.write(0x91ad7c, 'I', regions)
    mask = o.read(0x8c1acc, 'H')[0]
    rng = random.Random(0x4d9f80)
    lines, exits = [], []
    for trial in range(640):
        sx, sy, tx, ty = [rng.randrange(32) for _ in range(4)]
        if trial % 8 == 0:
            tx, ty = sx, sy
        if trial % 8 == 1:
            tx = sx
        if trial % 8 == 2:
            ty = sy
        fs = [rng.choice([0, 1, 2, 0x40, 0x41, 0x100]) for _ in range(1024)]
        rs = [rng.randrange(0x4000, 0x4003) for _ in range(1024)]
        if trial % 5 == 0:
            fs = [0x40]*1024
        if trial % 5 == 1:
            rs = [0x4000]*1024
        o.write(flags, '1024H', *fs)
        o.write(regions, '1024H', *rs)
        o.write(unit+0x18, 'hh', sx, sy)
        o.write(unit+0x84, 'hh', tx, ty)
        blocked = bool(o.call(0x4d9f80, unit, timeout_us=0))
        lines.append(dict(sx=sx, sy=sy, tx=tx, ty=ty, flags=fs,
                          regions=rs, blocked=blocked))
    for trial in range(384):
        sx, sy, tx, ty = [rng.randrange(32) for _ in range(4)]
        fs = [rng.choice([0, 1, 2, 0x40, 0x100, 0x400, 0x800, 0x903])
              for _ in range(1024)]
        if trial % 4 == 0:
            fs = [mask]*1024
        if trial % 4 == 1:
            fs = [2]*1024
            fs[(ty & ~1)*32+(tx & ~1)] = 0x40
        o.write(flags, '1024H', *fs)
        o.write(unit, 'hh', sx, sy)
        found = bool(o.call(0x4e2e40, unit, 0x10001, tx | ty << 16,
                            10, 0x4d93e0, timeout_us=0))
        x, y = o.read(unit, 'hh')
        exits.append(dict(sx=sx, sy=sy, tx=tx, ty=ty, flags=fs,
                          found=found, x=x, y=y))
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY, scope=__doc__,
                                      mask=mask, lines=lines, exits=exits)), encoding='utf-8')
    print(f'Recorded {len(lines)} original shoreline line gates and {len(exits)} departure searches')


if __name__ == '__main__':
    main()
