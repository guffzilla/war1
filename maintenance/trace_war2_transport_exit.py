"""Trace original transport cargo/exit placement and failed construction exits.

004e2e40/004e2dc0/004ee080 execute unchanged with native movement tables.
004ee9f0 and 004ee820 keep their search and field mutations; retirement,
occupancy writes, scripts, worker cleanup and UI are captured dependencies.
Unload-all captures its per-passenger calls, not a complete simulation visit.
"""
import argparse
import hashlib
import json
import random
import struct
from pathlib import Path

from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY, load_units
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    args = p.parse_args()
    if hashlib.sha256(args.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported original executable')
    o = NativeOracle(args.exe)
    load_units(o, args.exe)
    flags, regions = o.HEAP+0x10000, o.HEAP+0x18000
    coords, container = o.HEAP+0x2000, o.HEAP+0x4000
    passenger = container+0x98
    width = 32
    o.write(0x918d10, 'H', width)
    o.write(0x91ad58, 'I', flags)
    o.write(0x91ad7c, 'I', regions)
    o.write(0x91c704, 'I', container)
    o.write(0x91bfb8, 'I', 8)
    classes = [0, 1, 2, 4, 5, 6, 8, 9, 16, 17]
    tables = [dict(index=c, flags=o.read(0x8c1ac0+c*2, 'H')[0],
                   mask=o.read(0x8c1ac8+c*2, 'H')[0]) for c in classes]
    rng = random.Random(0x4ee820)
    cases = []
    for limit in [6, 12]:
        for trial in range(240):
            c = classes[trial % len(classes)]
            table = tables[trial % len(classes)]
            sx, sy = rng.randrange(width), rng.randrange(width)
            tx, ty = (sx, sy) if limit == 6 else (rng.randrange(width), rng.randrange(width))
            w, h = (1, 1) if limit == 6 else (rng.randrange(1, 6), rng.randrange(1, 6))
            restricted = limit == 6 or trial % 3 == 0
            required = rng.randrange(3)
            fs = [rng.choice([0, table['mask'], 0x40, 0x100, 0x200, 2]) for _ in range(width*width)]
            rs = [rng.randrange(3) for _ in range(width*width)]
            if trial % 5 == 0: fs = [table['mask'] or 0xffff]*(width*width)
            o.write(flags, '1024H', *fs)
            o.write(regions, '1024H', *rs)
            o.write(coords, 'hh', sx, sy)
            o.write(0x9349cc, 'H', c)
            o.write(0x9348be, 'B', int(restricted))
            o.write(0x9349c8, 'H', required)
            result = o.call(0x4e2e40, coords, w | h << 16, tx | ty << 16, limit, 0x4ee080, timeout_us=0)
            x, y = o.read(coords, 'hh')
            cases.append(dict(movement_class=c, sx=sx, sy=sy, tx=tx, ty=ty, w=w, h=h,
                              limit=limit, restricted=restricted, region=required,
                              flags=fs, regions=rs, found=bool(result), x=x, y=y))

    events = []
    captured = [0x4ee380, 0x4b4a00, 0x4ce700, 0x4eaa50, 0x4dfee0, 0x4c95d0, 0x4e8150]
    for address in captured:
        o.uc.mem_write(address, b'\x31\xc0\xc3')

    def capture(uc, address, length, user):
        if address in captured:
            events.append(address)
        if address == 0x4ee380:
            unit = o.read(uc.reg_read(UC_X86_REG_ESP)+4, 'I')[0]
            o.write(unit+0x1e, 'H', o.read(unit+0x1e, 'H')[0] | 2)

    o.uc.hook_add(UC_HOOK_CODE, capture)
    exits, unloads, reservations = [], [], []
    for trial in range(160):
        fs = [0x100]*1024 if trial % 4 == 0 else [0x100 if rng.random() < .6 else 0 for _ in range(1024)]
        rs = [0x4000+rng.randrange(2) for _ in range(1024)]
        x, y = rng.randrange(2, 30), rng.randrange(2, 30)
        o.write(flags, '1024H', *fs)
        o.write(regions, '1024H', *rs)
        o.uc.mem_write(container, bytes(0x98*8))
        o.write(passenger+0x18, 'HH', x, y)
        o.write(passenger+0x84, 'HH', x, y)
        o.write(passenger+0x1e, 'H', 8)
        o.write(passenger+0x27, 'B', 2)
        o.write(passenger+0x2a, 'B', 0)
        o.write(coords, 'HH', 2, 2)
        events.clear()
        found = bool(o.call(0x4ee9f0, passenger, coords, timeout_us=0))
        exits.append(dict(sx=x, sy=y, flags=fs, found=found,
                          x=o.read(passenger+0x18, 'h')[0], y=o.read(passenger+0x1a, 'h')[0],
                          unit_flags=o.read(passenger+0x1e, 'H')[0], events=events[:]))
        # A transport can unload only a passenger present in one of its six
        # slots, in container orders 29 or 32. The region is its own anchor.
        for order in [2, 29, 32]:
            o.uc.mem_write(container, bytes(0x98*8))
            o.write(container+0x18, 'HH', x, y)
            o.write(container+0x2e, 'B', order)
            slots = [0xffff]*6
            slot = trial % 6
            if trial % 7 != 0: slots[slot] = 1
            o.write(container+0x70, '6H', *slots)
            o.write(passenger+0x18, 'HH', x, y)
            o.write(passenger+0x1e, 'H', 8)
            o.write(passenger+0x27, 'B', 2)
            o.write(passenger+0x2a, 'B', 0)
            o.write(passenger+0x88, 'I', container)
            events.clear()
            found = bool(o.call(0x4ee820, container, passenger, timeout_us=0))
            unloads.append(dict(sx=x, sy=y, order=order, slot=slot, present=trial % 7 != 0,
                                flags=fs, regions=rs, found=found,
                                x=o.read(passenger+0x18, 'h')[0], y=o.read(passenger+0x1a, 'h')[0],
                                hidden=bool(o.read(passenger+0x1e, 'H')[0] & 8),
                                slot_cleared=o.read(container+0x70+slot*2, 'H')[0] == 0xffff,
                                passenger_order=o.read(passenger+0x2e, 'B')[0], events=events[:]))
    for order in [2, 29, 30, 31, 32, 36]:
        for mask in range(64):
            o.uc.mem_write(container, bytes(0x98*2))
            o.write(container+0x2e, 'B', order)
            slots = [i+2 if mask & 1 << i else 0xffff for i in range(6)]
            o.write(container+0x70, '6H', *slots)
            o.write(passenger+0x88, 'I', container)
            result = bool(o.call(0x4ee600, passenger, timeout_us=0))
            reservations.append(dict(order=order, mask=mask, found=result, slots=list(o.read(container+0x70, '6H'))))

    # Capture order-29's shoreline gate and slot visitation without replacing
    # the dispatcher. Individual unload mutations were covered above.
    o.uc.mem_write(0x4ee820, b'\x31\xc0\xc3')
    o.uc.mem_write(0x4ef080, b'\xc3')
    o.uc.ctl_remove_cache(0x4ee820, 0x4ee830)
    dispatch_events = []

    def dispatch_capture(uc, address, length, user):
        sp = uc.reg_read(UC_X86_REG_ESP)
        if address == 0x4ee820:
            ptr = o.read(sp+8, 'I')[0]
            dispatch_events.append((ptr-container)//0x98)
        elif address == 0x4ef080:
            dispatch_events.append(-o.read(sp+8, 'I')[0])

    o.uc.hook_add(UC_HOOK_CODE, dispatch_capture)
    dispatches = []
    for shoreline in [0, 1, 2, 3, 0x40, 0x42]:
        for mask in range(64):
            o.uc.mem_write(container, bytes(0x98*8))
            o.write(container+0x18, 'HH', 10, 10)
            o.write(flags+(10*32+10)*2, 'H', shoreline)
            o.write(container+0x70, '6H', *[i+1 if mask & 1 << i else 0xffff for i in range(6)])
            dispatch_events.clear()
            o.call(0x4be360, container, timeout_us=0)
            dispatches.append(dict(shoreline=shoreline, mask=mask, events=dispatch_events[:]))
    out = dict(source_sha256=IDENTITY, scope=__doc__, movement=tables,
               searches=cases, exits=exits, unloads=unloads,
               reservations=reservations, dispatches=dispatches)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(out), encoding='utf-8')
    print(f'Recorded {len(cases)} searches, {len(exits)} builder exits, {len(unloads)} passenger unloads, '
          f'{len(reservations)} cargo reservations and {len(dispatches)} unload dispatches')


if __name__ == '__main__':
    main()
