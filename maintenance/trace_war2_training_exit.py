"""Capture the spawn coordinates requested by the original training completion.

Run 004acb00 through 004edfa0, the perimeter walker and the real SQM predicate.
The unit allocator records its arguments and returns null. This isolates the
tile choice from allocation, sound and subsequent unit initialization.
"""
import argparse
import hashlib
import json
import random
from pathlib import Path

from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP

from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY, load_units


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--exe', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    if hashlib.sha256(args.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported executable')
    oracle = NativeOracle(args.exe)
    data = load_units(oracle, args.exe)
    if hashlib.sha256(data).hexdigest() != '4d301ad842d4cdb784de8ab1ac0d130eda49fa75f887618f33bf9c64bab718c1':
        raise SystemExit('Unsupported unitdata')
    building, grid = oracle.HEAP, oracle.HEAP + 0x2000
    width = 32
    oracle.write(0x91ad58, 'I', grid)
    oracle.write(0x918d10, 'H', width)
    oracle.write(0x918ccd, 'B', 15)  # The test owner is remote, suppress UI.
    for at in (0x4edb10, 0x58ab00):
        oracle.uc.mem_write(at, bytes.fromhex('31 c0 c3'))
    requests = []

    def capture(uc, address, size, user):
        stack = uc.reg_read(UC_X86_REG_ESP)
        requests.append(oracle.read(stack + 4, '4I'))

    oracle.uc.hook_add(UC_HOOK_CODE, capture, begin=0x4edb10, end=0x4edb10)
    rng = random.Random(0x4acb00)
    cases = []
    for first_kind, first_item in [(60, 0), (74, 2), (68, 14), (70, 42), (72, 26), (80, 10)]:
        for race in range(2):
            producer, item = first_kind + race, first_item + race
            w, h = oracle.read(0x917ad0 + producer * 4, 'HH')
            movement, = oracle.read(0x918310 + item, 'B')
            flags, = oracle.read(0x8c1ac0 + 2 * movement, 'H')
            mask, = oracle.read(0x8c1ac8 + 2 * movement, 'H')
            clear = 0x40 if flags & 8 else 0
            for sx, sy in [(14, 14), (0, 0), (width-w, 0), (0, width-h), (width-w, width-h)]:
                for layout in ('open', 'occupied', 'packed', 'blocked', 'distant', 'odd', 'mixed'):
                    terrain = [clear] * width**2
                    occupants = []
                    if layout in ('occupied', 'packed'):
                        for y in range(max(0, sy-1), min(width, sy+h+1)):
                            for x in range(max(0, sx-1), min(width, sx+w+1)):
                                if sx <= x < sx+w and sy <= y < sy+h:
                                    continue
                                if layout == 'packed' or x == sx-1:
                                    occupants.append(y * width + x)
                    elif layout in ('blocked', 'distant'):
                        terrain = [0xffff] * width**2
                        if layout == 'distant':
                            x = sx-8 if sx >= 8 else sx+w+8
                            terrain[sy*width+x] = clear
                    elif layout == 'odd':
                        terrain = [clear if (i%width | i//width) & 1 else 0xffff for i in range(width**2)]
                    elif layout == 'mixed':
                        terrain = [rng.choice([clear, 0xffff, 2, 0x100, 0x200, 0x40]) for _ in terrain]
                    sqm = terrain.copy()
                    for i in occupants:
                        sqm[i] |= 0x100  # Supplied active ground units on these cells.
                    oracle.write(grid, '1024H', *sqm)
                    oracle.write(building+0x18, 'HH', sx, sy)
                    oracle.write(building+0x27, 'B', producer)
                    oracle.write(building+0x2c, 'B', race)
                    oracle.write(building+0x6d, 'B', item)
                    requests.clear()
                    oracle.call(0x4acb00, building, 1, timeout_us=0)
                    x, y = 0, 0
                    if requests:
                        (px, py, actual_item, owner), = requests
                        assert actual_item == item and owner == race and (px | py) % 32 == 0
                        x, y = px//32, py//32
                    cases.append(dict(producer=producer, item=item, w=w, h=h, movement=movement,
                                      flags=flags, mask=mask, sx=sx, sy=sy, layout=layout,
                                      terrain=terrain, occupants=occupants, found=bool(requests), x=x, y=y))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(cases, separators=(',', ':')))
    print(f'{len(cases)} original training exits, {sum(c["found"] for c in cases)} allocation requests')


if __name__ == '__main__':
    main()
