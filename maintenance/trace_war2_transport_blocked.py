"""Transport blocked-step retries and no-route handler decisions.

004da080 executes unchanged for passive Human/Orc transports with no aggressor.
Script changes and other-unit waypoint lookup are captured; the real retry-word,
delay, path-cache invalidation and queued-order mutations execute. No-route
004d9670/004d97d0 cases start in movement class 3, supply route/arrival/exit
outcomes and capture scripts,
rendering and order callbacks. This is not a full native path/dispatcher trace.
"""
import argparse
import hashlib
import json
from pathlib import Path

from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY, load_units
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP


def fixture(exe):
    o = NativeOracle(exe)
    load_units(o, exe)
    flags, occupancy, unit = o.HEAP+0x10000, o.HEAP+0x18000, o.HEAP+0x2000
    o.write(0x918d10, 'H', 32)
    o.write(0x91ad58, 'I', flags)
    o.write(0x91ad6c, 'I', occupancy)
    return o, flags, occupancy, unit


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    a = p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported original executable')
    o, flags, occupancy, unit = fixture(a.exe)
    next_at, other = unit+0x300, unit+0x98
    o.uc.mem_write(0x4dfee0, b'\xc3')
    o.uc.mem_write(0x4ec930, b'\xb8\x01\x00\x00\x00\xc3')
    moving_next = [14, 12]

    def waypoint(uc, address, size, user):
        out = o.read(uc.reg_read(UC_X86_REG_ESP)+8, 'I')[0]
        o.write(out, 'hh', *moving_next)

    o.uc.hook_add(UC_HOOK_CODE, waypoint, begin=0x4ec930, end=0x4ec930)
    retries = []
    modes = ['static', 'enemy', 'stationary_ally', 'moving_ally', 'swapping_ally', 'dead']
    for kind in [28, 29]:
        for order in [3, 30, 31]:
            for prior in range(16):
                for mode in modes:
                    o.uc.mem_write(unit, bytes(0x98*2))
                    o.uc.mem_write(flags, bytes(2048))
                    o.uc.mem_write(occupancy, bytes(4096))
                    o.write(unit+0x18, 'hh', 10, 10)
                    o.write(unit+0x1c, 'H', prior << 12 | 2)
                    o.write(unit+0x27, 'B', kind)
                    o.write(unit+0x2e, 'BB', order, 60)
                    o.write(unit+0x7e, 'B', 0)
                    o.write(unit+8, 'B', 3)
                    o.write(next_at, 'hh', 12, 12)
                    o.write(0x919578, 'B', 1)
                    if mode != 'static':
                        o.write(flags+(12*32+12)*2, 'H', 0x100)
                        o.write(occupancy+(12*32+12)*4, 'I', other)
                        o.write(other+0x2c, 'B', 1 if mode == 'enemy' else 0)
                        o.write(other+8, 'B', 2 if mode == 'stationary_ally' else 3)
                        o.write(other+0x1e, 'H', 1 if mode == 'dead' else 0)
                        moving_next[:] = [10, 10] if mode == 'swapping_ally' else [14, 12]
                    o.call(0x4da080, unit, next_at, timeout_us=0)
                    retries.append(dict(kind=kind, order=order, prior=prior, mode=mode,
                                        retry_word=o.read(unit+0x1c, 'H')[0],
                                        wait=o.read(unit+7, 'B')[0], queued=o.read(unit+0x2f, 'B')[0],
                                        path_invalid=o.read(unit+0x7e, 'B')[0] == 20))
    o, flags, occupancy, unit = fixture(a.exe)
    # Capture scripts/rendering and route construction, retaining terrain reads.
    for address in [0x4ee180, 0x4a94e0, 0x4eefc0, 0x4ef080, 0x4ef210]:
        o.uc.mem_write(address, b'\x31\xc0\xc3')
    results = {}
    for address in [0x4d9420, 0x4ec6b0, 0x4d9ec0, 0x4ed950]:
        cell = o.HEAP+0x5000+len(results)*4
        results[address] = cell
        o.uc.mem_write(address, b'\xa1'+cell.to_bytes(4, 'little')+b'\xc3')
    events = []

    def transitions(uc, address, size, user):
        sp = uc.reg_read(UC_X86_REG_ESP)
        if address in [0x4eefc0, 0x4ef080]:
            at, order = o.read(sp+4, 'II')
            o.write(at+(0x2e if address == 0x4eefc0 else 0x2f), 'B', order & 255)
            events.append(['immediate' if address == 0x4eefc0 else 'queued', order & 255])
        if address == 0x4ef210:
            events.append(['reissue', 1])

    o.uc.hook_add(UC_HOOK_CODE, transitions)
    no_routes = []
    for order in [30, 31]:
        for dx in range(2):
            for dy in range(2):
                for terrain in [0, 2, 0x40]:
                    for unload in [False, True]:
                        for found_exit in [False, True]:
                            o.uc.mem_write(unit, bytes(0x98))
                            o.uc.mem_write(flags, bytes(2048))
                            o.write(unit+0x18, 'hh', 10+dx, 10+dy)
                            o.write(unit+0x84, 'hh', 20, 20)
                            o.write(unit+0x6c, 'hh', 20, 20)
                            o.write(unit+0x27, 'B', 28)
                            o.write(unit+0x2a, 'B', 3)
                            o.write(unit+0x2e, 'BB', order, 60)
                            o.write(unit+0x1c, 'H', 0x40 if unload else 0)
                            o.write(flags+((10+dy)*32+10+dx)*2, 'H', terrain)
                            for address, cell in results.items():
                                o.write(cell, 'I', int(found_exit) if address == 0x4d9ec0 else 0)
                            events.clear()
                            o.call(0x4d9670 if order == 30 else 0x4d97d0, unit, timeout_us=0)
                            no_routes.append(dict(order=order, dx=dx, dy=dy, terrain=terrain,
                                                  unload=unload, found_exit=found_exit,
                                                  after_order=o.read(unit+0x2e, 'B')[0],
                                                  queued=o.read(unit+0x2f, 'B')[0],
                                                  movement=o.read(unit+0x2a, 'B')[0], events=events[:]))
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY, scope=__doc__, retries=retries,
                                      no_routes=no_routes)), encoding='utf-8')
    print(f'Recorded {len(retries)} native blocked-step mutations and {len(no_routes)} supplied-no-route handler decisions')


if __name__ == '__main__':
    main()
