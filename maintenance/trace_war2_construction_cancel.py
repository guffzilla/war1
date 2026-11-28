"""Trace original 004ee6a0 refund/eligibility and builder unlink behavior.

Destruction and builder placement are event stubs. Their full lifecycles are
outside this arithmetic/dispatch fixture; original game bytes remain local.
"""
import argparse
import hashlib
import itertools
import json
from pathlib import Path
from unicorn import UC_HOOK_CODE
from native_oracle import NativeOracle

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--exe', type=Path, required=True)
p.add_argument('--output', type=Path, required=True)
a = p.parse_args()
identity = hashlib.sha256(a.exe.read_bytes()).hexdigest()
if identity != '1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162':
    raise SystemExit('Unsupported original executable')
o = NativeOracle(a.exe)
building, builder = o.HEAP+0x1000, o.HEAP+0x2000
events = []
for address, body in [(0x4ee380, b'\xc3'), (0x4ee9f0, b'\xb8\x01\x00\x00\x00\xc3'), (0x4ef080, b'\xc3')]:
    o.uc.mem_write(address, body)
    o.uc.hook_add(UC_HOOK_CODE, lambda uc, at, size, _: events.append(at), begin=address, end=address)
cases = []
for network, flags, structure, costs in itertools.product(
        [False, True], [0, 1, 2, 4, 8, 0x80], [False, True],
        [(0, 0, 0), (1, 3, 5), (10, 20, 30), (255, 254, 253)]):
    kind, owner = 74, len(cases) % 8
    o.uc.mem_write(building, bytes(0x98)); o.uc.mem_write(builder, bytes(0x98))
    o.write(building+0x27, 'B', kind); o.write(building+0x2c, 'B', owner)
    o.write(building+0x1e, 'H', flags)
    o.write(builder+0x27, 'B', 2); o.write(builder+0x1e, 'H', 8)
    o.write(builder+0x2e, 'B', 22); o.write(builder+0x88, 'I', building)
    o.write(builder+7, 'B', 23)
    o.write(0x9185f0+kind*4, 'I', 0x20 if structure else 0)
    o.write(0x9185f0+2*4, 'I', 1)
    o.write(0x9179f0+kind, 'B', costs[0]); o.write(0x917980+kind, 'B', costs[1]); o.write(0x917a60+kind, 'B', costs[2])
    o.write(0x9190e8+owner*4, 'i', 1000); o.write(0x919128+owner*4, 'i', 2000); o.write(0x919168+owner*4, 'i', 3000)
    o.write(0x91c178, 'I', int(network)); o.write(0x91bfb8, 'I', 1); o.write(0x91c704, 'I', builder)
    events.clear(); o.call(0x4ee6a0, building, 1, 1)
    cases.append(dict(network=network, flags=flags, structure=structure, owner=owner,
                      costs=[v*10 for v in costs],
                      resources=[o.read(at+owner*4, 'i')[0] for at in [0x9190e8, 0x919128, 0x919168]],
                      removed=0x4ee380 in events, builder_unlinked=o.read(builder+0x88, 'I')[0] == 0,
                      builder_wait=o.read(builder+7, 'B')[0], idle_requested=0x4ef080 in events))
a.output.parent.mkdir(parents=True, exist_ok=True)
a.output.write_text(json.dumps(dict(source_sha256=identity, function='004ee6a0',
    scope='refund/eligibility/builder unlink; destruction and placement stubbed', cases=cases)), encoding='utf-8')
print(f'{len(cases)} original construction-cancellation cases recorded')
