"""Trace installed W2 cursor geometry and WC1-style camera code; identify its pause shader.

The cursor slice executes the original SSE size/hotspot arithmetic. Only surface
creation, scaling and final hardware-cursor submission are captured. The camera
routine and its clamp execute until the final unrelated notification callback.
No original graphics or shader source is copied into the output or repository.
"""
import argparse
import hashlib
import json
import re
import struct
from pathlib import Path
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP, UC_X86_REG_EBP, UC_X86_REG_EAX, UC_X86_REG_EIP
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    a = p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported original executable')
    o = NativeOracle(a.exe)
    image = a.exe.read_bytes()
    match = re.search(rb'float y = (0\.\d+) \* color\.r \+ (0\.\d+) \* color\.g \+ (0\.\d+) \* color\.b;\s*FragColor = vec4\(y, y, y, 1\)', image)
    if not match:
        raise SystemExit('Pause shader identity missing')
    weights = [float(x) for x in match.groups()]
    shader_va = o.pe.get_rva_from_offset(match.start()) + o.pe.OPTIONAL_HEADER.ImageBase
    hotspots = json.loads((a.exe.parent/'data/Art/cursor_hotspots.json').read_text())
    def string_at(va):
        return o.pe.get_string_at_rva(va-o.pe.OPTIONAL_HEADER.ImageBase).decode()
    paths = [string_at(o.read(0x8c1170+i*4, 'I')[0]) for i in range(22)]
    for addr in (0x66c470, 0x66e300, 0x66f8f0):
        o.uc.mem_write(addr, b'\xc3')
    submitted = {}
    def capture(uc, address, size, user):
        sp = uc.reg_read(UC_X86_REG_ESP)
        if address == 0x66c470:
            _, w, h = o.read(sp+4, 'iii')
            submitted['size'] = [w, h]
            uc.reg_write(UC_X86_REG_EAX, o.HEAP+0x8000)
        elif address == 0x66f8f0:
            _, x, y = o.read(sp+4, 'iii')
            submitted['hotspot'] = [x, y]
    o.uc.hook_add(UC_HOOK_CODE, capture)
    cases = []
    bp = o.HEAP+0x4000
    for index, path in enumerate(paths):
        if not path.lower().endswith('.png'):
            continue  # The indexed-only arrow is not covered by the PNG sizing routine.
        hot = hotspots.get(str(index), {})
        x, y = hot.get('x', 0), hot.get('y', 0)
        for percent in range(15, 101):
            submitted.clear()
            o.write(bp-0x294, 'i', 160)
            o.write(bp-0x298, 'i', 160)
            o.write(bp-0x2a8, 'i', x)
            o.write(bp-0x2a0, 'i', y)
            o.write(bp+0x14, 'f', percent/100)
            o.uc.reg_write(UC_X86_REG_EBP, bp)
            o.uc.reg_write(UC_X86_REG_ESP, o.STACK+0xf000)
            o.uc.emu_start(0x4b7a44, 0x4b7b03, count=1000)
            if o.uc.reg_read(UC_X86_REG_EIP) != 0x4b7b03 or len(submitted) != 2:
                raise RuntimeError('Cursor arithmetic did not reach submission')
            cases.append(dict(index=index, percent=percent, hotspot=[x,y], expected=submitted['size']+submitted['hotspot']))
    camera = []
    event = o.HEAP+0x9000
    for cx in (0,64,640):
        for cy in (0,640):
            for x in (321,700,1279):
                for y in (0,300,799):
                    o.write(0x91ad80, 'ii', cx, cy)
                    o.write(0x918d10, 'H', 64)
                    o.write(0x8c1f7c, 'H', 320)
                    o.write(0x8c1f80, 'H', 0)
                    o.write(0x91cb08, 'H', 960)
                    o.write(0x91cb0c, 'H', 800)
                    o.write(event, 'HHHH', 0,0,x,y)
                    sp = o.STACK+0xf000
                    o.write(sp, 'II', o.STOP, event)
                    o.uc.reg_write(UC_X86_REG_ESP, sp)
                    o.uc.emu_start(0x4c6660, 0x4afde4, count=1000)
                    if o.uc.reg_read(UC_X86_REG_EIP) != 0x4afde4:
                        raise RuntimeError('Camera did not reach the final notification')
                    expected = [v/32 for v in o.read(0x91ad80,'ii')]
                    camera.append(dict(cam_x=cx/32,cam_y=cy/32,x=x,y=y,expected=expected))
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,shader_va=shader_va,luma=weights,cursors=cases,camera=camera)))
    print(f'Captured {len(cases)} native cursor size/hotspot cases, {len(camera)} camera cases and pause shader weights {weights}')


if __name__ == '__main__':
    main()
