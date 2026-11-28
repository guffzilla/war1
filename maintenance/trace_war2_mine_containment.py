"""Supplied contained-entry and gold-mine exit callbacks.

004c9820 runs its second entry visit with original validation, occupancy,
script initialization, cargo/reservation and mine-count mutations. Visibility,
selection and temporary-vision callbacks are captured; depletion is captured.
004c9bf0 runs original depot selection/reissue, exit search and occupancy.
Only failed-exit retirement and the same visibility/selection callbacks are
captured. Entry checkpoints, maps and workers are supplied, not scheduled by
the full dispatcher. This does not establish the first entry animation visit.
"""
import argparse
import hashlib
import json
import random
from pathlib import Path
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY, load_units
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    a = p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported original executable')
    o = NativeOracle(a.exe)
    load_units(o, a.exe)
    worker, mine, depot = o.HEAP+0x2000, o.HEAP+0x3000, o.HEAP+0x4000
    sqm, pointers, links, regions, script_at = [o.HEAP+i for i in (0x10000, 0x20000, 0x30000, 0x40000, 0x50000)]
    script = (a.exe.parent/'data/Rez/script.bin').read_bytes()
    o.uc.mem_write(script_at, script)
    o.write(0x9340b8, 'I', script_at)
    o.write(0x91c178, 'I', 1)
    o.write(0x918d10, 'H', 32)
    for at, address in [(0x91ad58, sqm), (0x91ad6c, pointers), (0x91ad74, links), (0x91ad7c, regions)]:
        o.write(at, 'I', address)
    captured = [0x4f1160, 0x4df750, 0x4ef460, 0x4ee6a0, 0x4ee380]
    for address in captured:
        o.uc.mem_write(address, b'\xc3')
    events = []

    def capture(uc, address, size, user):
        if address in captured:
            events.append(address)
        if address == 0x4ee380:
            unit = o.read(uc.reg_read(UC_X86_REG_ESP)+4, 'I')[0]
            o.write(unit+0x1e, 'H', o.read(unit+0x1e, 'H')[0] | 2)

    o.uc.hook_add(UC_HOOK_CODE, capture)
    rng = random.Random(0x4c9820)

    def setup(kind, x, y, stock, count, have_depot, flags):
        for at in [worker, mine, depot]:
            o.uc.mem_write(at, bytes(0x98))
        o.uc.mem_write(0x934848, bytes(8*4))
        o.write(worker+0x27, 'B', kind)
        o.write(worker+0x2e, 'BB', 25, 60)
        o.write(worker+0x8d, 'B', 60)
        o.write(worker+0x18, 'hh', x-1, y+1)
        o.write(worker, 'hh', (x-1)*32, (y+1)*32)
        o.write(worker+0xa, 'B', 2)
        o.write(worker+0x75, 'B', 0x90)
        o.write(worker+0x84, 'hhI', x, y, mine)
        o.write(mine+0x27, 'B', 92)
        o.write(mine+0x18, 'hh', x, y)
        o.write(mine+0x1e, 'H', 0x80)
        o.write(mine+0x29, 'B', 1)
        o.write(mine+0x81, 'BH', count, stock)
        o.write(mine+9, 'B', int(count > 0))
        o.write(depot+0x27, 'B', 74 if kind == 2 else 75)
        o.write(depot+0x18, 'hh', 3, 3)
        o.write(depot+0x1e, 'H', 0x80)
        o.write(depot+0x29, 'B', 1)
        if have_depot:
            o.write(0x934848, 'I', depot)
        o.write(sqm, '1024H', *flags)
        o.write(regions, '1024H', *([0x4000]*1024))
        o.uc.mem_write(pointers, bytes(4096))
        o.uc.mem_write(links, b'\xff'*1024)
        if have_depot:
            o.call(0x4b4910, depot, timeout_us=0)
        o.call(0x4b4910, mine, timeout_us=0)
        return list(o.read(sqm, '1024H'))

    entries, exits = [], []
    for trial in range(256):
        kind = 2+trial % 2
        x, y = rng.randrange(10, 25), rng.randrange(10, 25)
        stock, count = [1, 2, 20, 100][(trial//2) % 4], (trial//8) % 8
        setup(kind, x, y, stock, count, True, [1]*1024)
        events.clear()
        result = o.call(0x4c9820, worker, timeout_us=0)
        entries.append(dict(kind=kind, x=x, y=y, stock=stock, count=count,
                            logical=list(o.read(worker+0x18, 'hh')), pixels=list(o.read(worker, 'hh')),
                            cargo=o.read(worker+0x75, 'B')[0], hidden=bool(o.read(worker+0x1e, 'H')[0] & 8),
                            timer=o.read(worker+7, 'B')[0], order=o.read(worker+0x2e, 'B')[0],
                            next_stock=o.read(mine+0x82, 'H')[0], next_count=o.read(mine+0x81, 'B')[0],
                            mine_frame=o.read(mine+9, 'B')[0], result=result, events=events[:]))
    for trial in range(512):
        kind = 2+trial % 2
        x, y = rng.randrange(8, 25), rng.randrange(8, 25)
        have_depot = bool((trial//2) % 2)
        flags = [0x100]*1024 if (trial//8) % 4 == 0 else [1 if rng.random() > .3 else 0x100 for _ in range(1024)]
        before = setup(kind, x, y, 20, 1, have_depot, flags)
        o.write(worker+0x18, 'hh', x, y)
        o.write(worker, 'hh', x*32, y*32)
        o.write(worker+0x2e, 'B', 26)
        o.write(worker+0x1e, 'H', 8)
        o.write(worker+0x75, 'B', 0xb8)
        o.write(worker+0x70, 'I', mine)
        events.clear()
        o.call(0x4c9bf0, worker, timeout_us=0)
        exits.append(dict(kind=kind, x=x, y=y, have_depot=have_depot, flags=before,
                          goal=list(o.read(worker+0x84, 'hh')), result=list(o.read(worker+0x18, 'hh')),
                          found=0x4ee380 not in events, hidden=bool(o.read(worker+0x1e, 'H')[0] & 8),
                          timer=o.read(worker+7, 'B')[0], queued=o.read(worker+0x2f, 'B')[0],
                          next_count=o.read(mine+0x81, 'B')[0], mine_frame=o.read(mine+9, 'B')[0], events=events[:]))
    tables = dict(masks=list(o.read(0x8c1ac8, '4H')), movement=list(o.read(0x8c1ac0, '4H')),
                  mine_rect=list(o.read(0x917c40, 'hh')))
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY, scope=__doc__, tables=tables, entries=entries, exits=exits)), encoding='utf-8')
    print('Recorded 256 supplied contained-entry visits and 512 complete mine-exit selections; capture scope recorded')


if __name__ == '__main__':
    main()
