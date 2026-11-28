"""Ground gold/lumber depot arrival, entry, deposit, contained wait and exit.

Supplies an arrived order 24, then runs 004c9d30/004ed950 and the original
004eea80 updater, interpreter, entry/deposit and exit/queue/clip/search callees.
Visibility, selection, temporary sight, retirement and final rendering are
captured. Approach routing, full parent-building death and whole sessions are
outside this fixture. Retirement sets the supplied worker's dead flag.
"""
import argparse
import hashlib
import itertools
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
    o = NativeOracle(args.exe)
    load_units(o, args.exe)
    worker, depot, source, sqm, pointers, links, regions, script_at = [
        o.HEAP+x for x in (0x1000, 0x2000, 0x3000, 0x10000, 0x20000, 0x30000, 0x40000, 0x50000)]
    script = (args.exe.parent/'data/Rez/script.bin').read_bytes()
    o.uc.mem_write(script_at, script)
    for at, value in [(0x9340b8, script_at), (0x91ad58, sqm), (0x91ad6c, pointers),
                      (0x91ad74, links), (0x91ad7c, regions), (0x91c704, worker),
                      (0x91bfb8, 1), (0x91bfbc, 0), (0x91c178, 1)]:
        o.write(at, 'I', value)
    o.write(0x918d10, 'H', 32)
    captured = [0x4f1160, 0x4df750, 0x4ef460, 0x4ee380, 0x4ef480, 0x4f0c40]
    for address in captured:
        o.uc.mem_write(address, b'\xc3')
    events = []

    def hook(uc, address, size, user):
        if address in captured or address in (0x484990, 0x4c9820, 0x4c96a0, 0x4c9bf0):
            events.append(address)
        if address == 0x4ee380:
            at = o.read(uc.reg_read(UC_X86_REG_ESP)+4, 'I')[0]
            o.write(at+0x1e, 'H', o.read(at+0x1e, 'H')[0] | 2)

    o.uc.hook_add(UC_HOOK_CODE, hook)

    def snapshot():
        x, y, pc, flags, wait, state, frame, direction, sound = o.read(worker, 'hhH6B')
        return dict(motion=dict(x=x, y=y, pc=pc, flags=flags, wait=wait, state=state,
                                frame=frame, direction=direction, sound=sound),
                    logical=list(o.read(worker+0x18, 'hh')), cargo=o.read(worker+0x75, 'B')[0],
                    status=o.read(worker+0x1e, 'H')[0], order=o.read(worker+0x2e, 'B')[0],
                    queued=o.read(worker+0x2f, 'B')[0], goal=list(o.read(worker+0x84, 'hh')),
                    gold=o.read(0x919128, 'I')[0], lumber=o.read(0x9190e8, 'I')[0],
                    source_bit=o.read(sqm+(sy*32+sx)*2, 'H')[0] & 0x100,
                    events=events[:])

    requests = [(*r, 'none') for r in itertools.product(
        (2, 3), (-1, 0, 1), ('gold-town', 'lumber-town', 'lumber-mill'), (False, True), (False, True), (0, 1))]
    requests += [(kind, modifier, variant, False, False, 0, invalidation)
                 for kind, modifier, variant, invalidation in itertools.product(
                     (2, 3), (-1, 1), ('gold-town', 'lumber-town', 'lumber-mill'), ('before', 'after'))]
    cases = []
    for kind, modifier, variant, resume, blocked, corner, invalidation in requests:
        lumber = variant.startswith('lumber')
        depot_kind = (76 if variant.endswith('mill') else 74)+(kind-2)
        width, height = o.read(0x917ad0+depot_kind*4, 'HH')
        dx, dy = 12, 12
        sx, sy = (dx-1, dy+1) if corner == 0 else (dx+width, dy-1)
        for at in (worker, depot, source):
            o.uc.mem_write(at, bytes(0x98))
        for at in (0x919128, 0x9190e8):
            o.write(at, 'I', 1000)
        o.write(0x91b42c, 'H', int(variant.endswith('mill')))
        o.write(0x91b56c, 'B', 0)
        o.write(0x91b54c, 'B', 0)
        o.write(sqm, '1024H', *([1]*1024))
        o.write(regions, '1024H', *([0x4000]*1024))
        o.uc.mem_write(pointers, bytes(4096))
        o.uc.mem_write(links, b'\xff'*1024)
        o.write(worker+0x27, 'B', kind)
        o.write(worker+0x8d, 'B', 60)
        o.write(worker+0x2e, 'BB', 24, 60)
        o.write(worker+0x18, 'hh', sx, sy)
        o.write(worker, 'hh', sx*32, sy*32)
        o.write(worker+0xa, 'B', 2)
        o.write(worker+0x4a, 'h', modifier)
        o.write(worker+0x75, 'B', (0x60 if lumber else 0xa0) | (8 if resume else 0))
        o.write(worker+0x84, 'hhI', dx, dy, depot)
        o.write(worker+0x6c, 'hhI', 24, 24, source if resume and not lumber else 0)
        o.write(depot+0x27, 'B', depot_kind)
        o.write(depot+0x18, 'hh', dx, dy)
        o.write(depot+0x1e, 'H', 0x80)
        o.write(depot+0x29, 'B', 1)
        o.write(source+0x27, 'B', 92)
        o.write(source+0x18, 'hh', 24, 24)
        o.write(source+0x1e, 'H', 0x80)
        o.write(source+0x29, 'B', 1)
        o.write(source+0x82, 'H', 20)
        if not lumber:
            o.call(0x4b4910, source, timeout_us=0)
        else:
            o.write(sqm+(24*32+24)*2, 'H', 0x81)
        o.call(0x4b4910, depot, timeout_us=0)
        o.write(sqm+(sy*32+sx)*2, 'H', 0x101)
        o.write(pointers+(sy*32+sx)*4, 'I', worker)
        events.clear()
        o.call(0x4c9d30, worker, timeout_us=0)
        o.call(0x4ed950, worker, timeout_us=0)
        initial = snapshot()
        if invalidation == 'before':
            o.write(worker+0x88, 'I', 0)
        frames, was_hidden, invalidated = [], False, False
        for tick in range(300):
            events.clear()
            o.call(0x4eea80, timeout_us=0)
            frame = snapshot()
            frames.append(frame)
            if frame['status'] & 2 or was_hidden and not frame['status'] & 8 or frame['order'] == 2 and not was_hidden:
                break
            if frame['status'] & 8:
                if not was_hidden and blocked:
                    o.write(sqm, '1024H', *([0x100]*1024))
                was_hidden = True
            if frame['cargo'] & 0x10 and not invalidated:
                if invalidation == 'after':
                    o.write(worker+0x88, 'I', 0)
                invalidated = True
        else:
            raise ValueError('Depot sequence did not exit')
        cases.append(dict(kind=kind, modifier=modifier, variant=variant, depot_kind=depot_kind,
                          depot_flags=o.read(0x9185f0+depot_kind*4, 'I')[0],
                          resume=resume, blocked=blocked, start=[sx, sy], depot=[dx, dy],
                          invalidation=invalidation, initial=initial, frames=frames))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(dict(source_sha256=IDENTITY,
        script_sha256=hashlib.sha256(script).hexdigest(), scope=__doc__,
        masks=list(o.read(0x8c1ac8, '4H')), movement=list(o.read(0x8c1ac0, '4H')),
        captured=[hex(at) for at in captured], cases=cases)), encoding='utf-8')
    print(f'Recorded {len(cases)} depot sequences / {sum(len(c["frames"]) for c in cases)} updater visits')


if __name__ == '__main__':
    main()
