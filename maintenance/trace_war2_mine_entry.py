"""Order-25 mine entry through the original unit updater and script interpreter.

Starts at a supplied, committed order 25 (004ed950), then executes 004eea80,
00484990 and both 004c9820 visits unchanged. Only visibility, selection,
temporary sight, depletion, failed-entry retirement and end-of-update rendering
are captured. The approach route and whole native session are not executed.
"""
import argparse
import hashlib
import json
from pathlib import Path

from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY, load_units


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--exe', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    if hashlib.sha256(args.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported original executable')
    oracle = NativeOracle(args.exe)
    load_units(oracle, args.exe)
    worker, mine, sqm, pointers, links, regions, script_at = [
        oracle.HEAP+x for x in (0x1000, 0x2000, 0x10000, 0x20000, 0x30000, 0x40000, 0x50000)]
    script = (args.exe.parent/'data/Rez/script.bin').read_bytes()
    oracle.uc.mem_write(script_at, script)
    for at, value in [(0x9340b8, script_at), (0x91ad58, sqm), (0x91ad6c, pointers),
                      (0x91ad74, links), (0x91ad7c, regions), (0x91c704, worker),
                      (0x91bfb8, 1), (0x91bfbc, 0), (0x91c178, 1)]:
        oracle.write(at, 'I', value)
    oracle.write(0x918d10, 'H', 32)
    captured = [0x4f1160, 0x4df750, 0x4ef460, 0x4ee6a0, 0x4ee380, 0x4ef480, 0x4f0c40]
    for address in captured:
        oracle.uc.mem_write(address, b'\xc3')
    events = []

    def hook(uc, address, size, user):
        if address in captured or address in (0x484990, 0x4c9820):
            events.append(address)
        if address == 0x4ee380:
            at = oracle.read(uc.reg_read(UC_X86_REG_ESP)+4, 'I')[0]
            oracle.write(at+0x1e, 'H', oracle.read(at+0x1e, 'H')[0] | 2)

    oracle.uc.hook_add(UC_HOOK_CODE, hook)

    def snapshot():
        x, y, pc, flags, wait, state, frame, direction, sound = oracle.read(worker, 'hhH6B')
        return dict(motion=dict(x=x, y=y, pc=pc, flags=flags, wait=wait, state=state,
                                frame=frame, direction=direction, sound=sound),
                    logical=list(oracle.read(worker+0x18, 'hh')),
                    cargo=oracle.read(worker+0x75, 'B')[0],
                    status=oracle.read(worker+0x1e, 'H')[0],
                    order=oracle.read(worker+0x2e, 'B')[0],
                    stock=oracle.read(mine+0x82, 'H')[0],
                    count=oracle.read(mine+0x81, 'B')[0],
                    mine_frame=oracle.read(mine+9, 'B')[0],
                    source_bit=oracle.read(sqm+(sy*32+sx)*2, 'H')[0] & 0x100)

    cases = []
    offsets = [(-1, -1), (1, -1), (3, -1), (3, 1), (3, 3), (1, 3), (-1, 3), (-1, 1)]
    for kind in (2, 3):
        for modifier in (-1, 0, 1):
            for offset in offsets:
                for invalidation in ('none', 'missing_before', 'missing_after', 'dead_after'):
                    mx, my = 12, 12
                    sx, sy = mx+offset[0], my+offset[1]
                    for at in (worker, mine):
                        oracle.uc.mem_write(at, bytes(0x98))
                    oracle.write(sqm, '1024H', *([1]*1024))
                    oracle.write(regions, '1024H', *([0x4000]*1024))
                    oracle.uc.mem_write(pointers, bytes(4096))
                    oracle.uc.mem_write(links, b'\xff'*1024)
                    oracle.write(worker+0x27, 'B', kind)
                    oracle.write(worker+0x8d, 'B', 60)
                    oracle.write(worker+0x2e, 'BB', 2, 25)
                    oracle.write(worker+0x18, 'hh', sx, sy)
                    oracle.write(worker, 'hh', sx*32, sy*32)
                    oracle.write(worker+0xa, 'B', 2)
                    oracle.write(worker+0x4a, 'h', modifier)
                    oracle.write(worker+0x75, 'B', 0x80)
                    oracle.write(worker+0x84, 'hhI', mx, my, 0 if invalidation == 'missing_before' else mine)
                    oracle.write(mine+0x27, 'B', 92)
                    oracle.write(mine+0x18, 'hh', mx, my)
                    oracle.write(mine+0x1e, 'H', 0x80)
                    oracle.write(mine+0x29, 'B', 1)
                    oracle.write(mine+0x82, 'H', 20)
                    oracle.call(0x4b4910, mine, timeout_us=0)
                    oracle.write(sqm+(sy*32+sx)*2, 'H', 0x101)
                    oracle.write(pointers+(sy*32+sx)*4, 'I', worker)
                    oracle.call(0x4ed950, worker, timeout_us=0)
                    initial = snapshot()
                    frames = []
                    invalidated = False
                    for tick in range(128):
                        events.clear()
                        oracle.call(0x4eea80, timeout_us=0)
                        frame = snapshot()
                        frame['events'] = events[:]
                        frames.append(frame)
                        if frame['status'] & 0xa or frame['order'] == 2:
                            break
                        if frame['cargo'] & 0x10 and not invalidated:
                            # Entry is uninterruptible even while still visible.
                            before_order = bytes(oracle.uc.mem_read(worker, 0x98))
                            oracle.call(0x4ef210, worker, 1, 1, 0, 0x4d8690, timeout_us=0)
                            oracle.call(0x4ef080, worker, 2, timeout_us=0)
                            if bytes(oracle.uc.mem_read(worker, 0x98)) != before_order:
                                raise ValueError('Move/Stop changed an entering worker')
                            if invalidation == 'missing_after':
                                oracle.write(worker+0x88, 'I', 0)
                            if invalidation == 'dead_after':
                                oracle.write(mine+0x1e, 'H', 0x82)
                            invalidated = True
                    else:
                        raise ValueError('Entry did not reach containment or invalidation')
                    cases.append(dict(kind=kind, modifier=modifier, start=[sx, sy], mine=[mx, my],
                                      invalidation=invalidation, initial=initial, frames=frames))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(dict(source_sha256=IDENTITY,
        script_sha256=hashlib.sha256(script).hexdigest(), scope=__doc__,
        captured=[hex(at) for at in captured], cases=cases)), encoding='utf-8')
    print(f'Recorded {len(cases)} committed-entry sequences / {sum(len(c["frames"]) for c in cases)} updater visits')


if __name__ == '__main__':
    main()
