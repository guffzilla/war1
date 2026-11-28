"""Capture original Warcraft II selection rectangle endpoints and palette IDs.

Executes 004f0d10, 004dcdd0 and 004efec0 with installed unitdata.dat.
Only final rectangle submission (0050e5f0) is captured; rasterization is not
emulated. Native top-left motion anchors are translated to Arena centers.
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
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    a = p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported original executable')
    o = NativeOracle(a.exe)
    blob = load_units(o, a.exe)
    unit = o.HEAP + 0x1000
    for kind in range(110):
        fw, fh = o.read(0x917ad0 + kind*4, 'HH')
        o.write(0x91bfc0 + kind*4, 'hh', fw*16, fh*16)
    calls = []
    o.uc.mem_write(0x50e5f0, b'\xc3')
    def capture(uc, address, size, user):
        if address == 0x50e5f0:
            x1, y1, x2, y2, color = o.read(uc.reg_read(UC_X86_REG_ESP)+4, 'iiiii')
            calls.append([x1, y1, x2, y2, color & 255])
    o.uc.hook_add(UC_HOOK_CODE, capture)
    cases = []
    for local in (0, 3, 7, 8):
        o.write(0x918ccd, 'B', local)
        for relation in (0, 1, 2):
            o.uc.mem_write(0x919578, bytes([relation])*256)
            o.call(0x4f0d10, timeout_us=0)
            for owner in (0, 1, 3, 7, 8, 15):
                for kind in range(110):
                    fw, fh = o.read(0x917ad0 + kind*4, 'HH')
                    x, y = (-16, 0, 256, 4090)[kind % 4], (0, -32, 320, 4080)[kind % 4]
                    o.uc.mem_write(unit, bytes(0x98))
                    o.write(unit, 'hh', x, y)
                    o.write(unit+0x27, 'B', kind)
                    o.write(unit+0x2c, 'B', owner)
                    o.write(unit+0x1e, 'H', 0x2000)
                    o.write(0x91ad80, 'ii', 96, 64)
                    calls.clear()
                    o.call(0x4efec0, unit, timeout_us=0)
                    if len(calls) != 1:
                        raise RuntimeError('Expected one selected-unit rectangle')
                    selected = calls[0]
                    # The original target flash chooses the same relationship
                    # color and dimensions; it does not add a second border.
                    o.write(unit+0x1e, 'H', 0)
                    o.write(unit+0x29, 'B', 255)
                    o.write(0x91c178, 'I', 1)
                    o.call(0x4dcdd0, 0x1f, unit, timeout_us=0)
                    calls.clear()
                    o.call(0x4efec0, unit, timeout_us=0)
                    if calls != [selected]:
                        raise RuntimeError('Flash differs from selected rectangle')
                    cases.append(dict(kind=kind, owner=owner, local=local, relation=relation,
                                      center_x=x+fw*16, center_y=y+fh*16, expected=selected))
    palettes = []
    for folder, name in [('Forest','forest'),('Iceland','iceland'),('Swamp','swamp'),('XSwamp','xswamp')]:
        pal = (a.exe.parent/'data/Art/bgs'/folder/(name+'.ppl')).read_bytes()
        palettes.append([[v*4 for v in pal[i*3:i*3+3]] for i in (249,250,251)])
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,
        unitdata_sha256=hashlib.sha256(blob).hexdigest(), cases=cases, palettes=palettes)))
    print(f'PASS captured {len(cases)} selected and {len(cases)} target-flash rectangles; four tileset palettes')

if __name__ == '__main__':
    main()
