"""Original coordinate waypoint entry policy and occupant relationship gates.

004ec6b0 and all of its planner callees execute unchanged, including 004a94e0
aggressor validation. Coordinate targets only: no +88 follow/building pointer.
Fixtures vary ground/air/ship kinds, order flags, computer mode, player control,
invisibility, cached routes and live/dead aggressors. 004ec530 is also exercised
directly for the full relationship/status predicate. No callees are captured.
384 coordinate Move admissions execute 004ef210 with original 004d8690,
004d9b60 and destination clipping, also without captured dependencies.
A separate 768-case blocked-step group captures only script initialization at
004dfee0; other-unit cached-waypoint lookup executes unchanged.
This does not execute the movement dispatcher, logical reservations or AI orders.
--initialized-relationships executes original matrix initialization first, with
unrelated player setup/network query/vision refresh captured. Row 15 is ones.
Without that option the historical zero-row inputs are intentionally retained.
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
    p.add_argument('--initialized-relationships', action='store_true',
                   help='Run original 004d6a60 relationship setup before supplying planner inputs')
    a = p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported original executable')
    o = NativeOracle(a.exe)
    load_units(o, a.exe)
    initialization_rows = []
    neutral_relationships = [0]*16
    if a.initialized_relationships:
        setup = NativeOracle(a.exe)
        # Capture pre-matrix player setup, network-mode query and post-matrix
        # vision refresh. Matrix initialization and its CRT memset execute.
        for at in [0x4d6d30, 0x49e050, 0x4f0d10]:
            setup.uc.mem_write(at, b'\x31\xc0\xc3')
        setup.write(0x922f5b, 'B', 0)
        setup.write(0x91bcd4, 'B', 0)
        setup.write(0x918cac, '16B', 0, 0, *([3]*14))
        setup.call(0x4d6a60, 0, timeout_us=0)
        initialization_rows = [list(setup.read(0x919578+i*16, '16B')) for i in range(16)]
        neutral_relationships = initialization_rows[15]
        assert neutral_relationships == [1]*16
    sqm, pointers, links = [o.HEAP+i for i in (0x10000, 0x20000, 0x30000)]
    unit, aggressor, other_base = [o.HEAP+i for i in (0x2000, 0x3000, 0x4000)]
    for address, value in [(0x91ad58, sqm), (0x91ad6c, pointers), (0x91ad74, links)]:
        o.write(address, 'I', value)
    o.write(0x919668, '16B', *neutral_relationships)
    kinds = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 14, 15, 26, 27,
             28, 29, 38, 39, 40, 41, 42, 43, 44, 45, 54, 55]
    orders = [2, 3, 4, 5, 6, 7, 10, 12, 13, 14, 18, 30]
    masks = list(o.read(0x8c1ac8, '4H'))
    rng = random.Random(0x4ec6b1)
    cases = []
    for trial in range(1536):
        width = 32 if trial < 1024 else 64
        kind, order = kinds[trial % len(kinds)], orders[(trial // len(kinds)) % len(orders)]
        movement = trial % 4
        coarse = bool((trial // 4) & 1)
        computer_mode = bool((trial // 8) & 1)
        player_status = (trial // 16) % 3
        invisible = [0, 1, 37][(trial // 48) % 3]
        aggressor_mode = (trial // 144) % 3  # absent / alive / dead
        sx, sy, tx, ty = [rng.randrange(4, width-4) for _ in range(4)]
        if coarse:
            sx, sy = sx & ~1, sy & ~1
        if trial % 17 == 0 and computer_mode:
            tx, ty = sx + int(coarse), sy + int(coarse)
        elif (sx, sy) == (tx & ~int(coarse), ty & ~int(coarse)):
            tx = 4 if sx > 8 else width-6
        flags = [0]*(width*width)
        terrain_mode = trial % 6
        for y in range(width):
            for x in range(width):
                if min(x, y, width-1-x, width-1-y) < 2:
                    flags[y*width+x] = 0x9cf
                elif terrain_mode == 1 and rng.random() < .15:
                    flags[y*width+x] = rng.choice([4, 8, 0x40, 0x800])
                elif terrain_mode == 2 and x in (width//2, width//2+1) and y < width-8:
                    flags[y*width+x] = 4
                elif terrain_mode == 3 and width//3 <= x < width*2//3 and width//3 <= y < width*2//3:
                    flags[y*width+x] = 0x800
                elif terrain_mode == 4 and rng.random() < .2:
                    flags[y*width+x] = rng.choice([0x100, 0x200, 0x10, 2])
        flags[sy*width+sx] = 0
        relationships = initialization_rows[0][:] if initialization_rows else [rng.randrange(2) for _ in range(16)]
        relationships[0] = 1
        occupancy, occupants = [0]*(width*width), []
        o.uc.mem_write(other_base, bytes(0x98*16))
        for i in range(16):
            # Place half of the pointers on likely direct-line cells.
            f = (i+1)/17
            x = round(sx+(tx-sx)*f) if i < 8 else rng.randrange(4, width-4)
            y = round(sy+(ty-sy)*f) if i < 8 else rng.randrange(4, width-4)
            if coarse:
                x, y = x & ~1, y & ~1
            if (x, y) == (sx, sy) or occupancy[y*width+x]:
                continue
            at, owner = other_base+i*0x98, i
            state = [2, 3, 4][i % 3]
            nav = [0, 0x1000, 0xf000][(i//3) % 3]
            status = [0, 0x1000, 0x4000, 0x5000][(i//4) % 4]
            flags[y*width+x] |= 0x100
            occupancy[y*width+x] = at
            o.write(at+0x2c, 'B', owner)
            o.write(at+8, 'B', state)
            o.write(at+0x1c, 'HH', nav, status)
            occupants.append(dict(x=x, y=y, owner=owner, animation_state=state,
                                  navigation_flags=nav, status_flags=status))
        cache = [255]*20
        cache_index = 20
        if trial % 13 == 0:
            cache = [rng.randrange(8) for _ in range(20)]
            cache_index = trial % 20
        elif trial % 13 == 1:
            cache = [rng.randrange(8) for _ in range(20)]
            cache_index = trial % 20
            cache[cache_index] = 255
        o.write(0x918d10, 'H', width)
        o.write(0x91c178, 'H', int(computer_mode))
        o.write(0x918cac, 'B', player_status)
        o.write(0x919578, '16B', *relationships)
        o.write(sqm, f'{width*width}H', *flags)
        o.write(pointers, f'{width*width}I', *occupancy)
        o.uc.mem_write(links, b'\xff'*(width*width))
        o.uc.mem_write(unit, bytes(0x98))
        o.uc.mem_write(aggressor, bytes(0x98))
        o.write(unit+0x18, 'hh', sx, sy)
        o.write(unit+0x84, 'hh', tx, ty)
        o.write(unit+0x27, 'B', kind)
        o.write(unit+0x2a, 'B', movement)
        o.write(unit+0x2e, 'B', order)
        o.write(unit+0x1c, 'H', 2 if coarse else 0)
        o.write(unit+0x44, 'H', invisible)
        o.write(unit+0x54, 'I', aggressor if aggressor_mode else 0)
        o.write(aggressor+0x1e, 'H', 1 if aggressor_mode == 2 else 0)
        o.write(unit+0x30, '20B', *cache)
        o.write(unit+0x7e, 'B', cache_index)
        found = bool(o.call(0x4ec6b0, unit, timeout_us=0))
        initialized = not (cache_index < 20 and cache[cache_index] != 255)
        cases.append(dict(width=width, sx=sx, sy=sy, tx=tx, ty=ty, kind=kind, order=order,
                          movement=movement, coarse=coarse, computer_mode=computer_mode,
                          player_status=player_status, invisibility_ticks=invisible,
                          aggressor=bool(aggressor_mode), aggressor_dead=aggressor_mode == 2,
                          relationships=relationships, neutral_relationships=neutral_relationships, flags=flags, occupants=occupants,
                          cache=cache, cache_index=cache_index, found=found, initialized=initialized,
                          after_cache=list(o.read(unit+0x30, '20B')),
                          after_index=o.read(unit+0x7e, 'B')[0],
                          after_aggressor=bool(o.read(unit+0x54, 'I')[0]),
                          after_mask=o.read(0x934828, 'I')[0] if initialized else 0,
                          relationship_row=o.read(0x93482c, 'I')[0] == 0x919578 if initialized else False,
                          after=list(o.read(sqm, f'{width*width}H'))))
    commands = []
    regions = o.HEAP+0x40000
    o.write(0x91ad7c, 'I', regions)
    o.write(0x918d10, 'H', 32)
    o.write(0x91c178, 'H', 0)
    o.write(0x918cac, 'B', 0)
    o.uc.mem_write(pointers, bytes(4096))
    ground_kinds = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 14, 15, 44, 55]
    for trial in range(384):
        kind = ground_kinds[trial % len(ground_kinds)]
        sx, sy, tx, ty = [rng.randrange(4, 28) for _ in range(4)]
        flags, region_ids = [1]*1024, [0x4000]*1024
        for y in range(32):
            for x in range(32):
                i = y*32+x
                if trial % 4 == 1 and x >= 16:
                    flags[i] = 0x40
                    region_ids[i] = 0xffff
                elif trial % 4 == 2 and rng.random() < .3:
                    flags[i] = rng.choice([4, 0x800, 0x100])
                elif trial % 4 == 3:
                    region_ids[i] = 0x4000 + int(x >= 16)
        flags[sy*32+sx] = 1
        o.write(sqm, '1024H', *flags)
        o.write(regions, '1024H', *region_ids)
        o.uc.mem_write(unit, bytes(0x98))
        o.write(unit+0x18, 'hh', sx, sy)
        o.write(unit+0x27, 'B', kind)
        o.write(unit+0x2e, 'BB', 2, 60)
        o.write(unit+0x1c, 'H', 0xa000)
        o.write(unit+7, 'B', 50)
        o.call(0x4ef210, unit, tx, ty, 0, 0x4d8690, timeout_us=0)
        gx, gy = o.read(unit+0x84, 'hh')
        commands.append(dict(kind=kind, sx=sx, sy=sy, tx=tx, ty=ty, flags=flags,
                             regions=region_ids, gx=gx, gy=gy,
                             queued=o.read(unit+0x2f, 'B')[0],
                             cache_index=o.read(unit+0x7e, 'B')[0],
                             navigation=o.read(unit+0x1c, 'H')[0],
                             status=o.read(unit+0x1e, 'H')[0], wait=o.read(unit+7, 'B')[0]))
    gates = []
    for active in [False, True]:
        for relation in [0, 1]:
            relationships = [relation]*16
            o.write(0x919578, '16B', *relationships)
            o.write(0x93482c, 'I', 0x919578 if active else 0x919668)
            o.write(0x934830, 'I', 0x919578)
            for present in [False, True]:
                for owner in range(16):
                    for state in [0, 2, 3, 4]:
                        for nav in [0, 2, 0x1000, 0xf000]:
                            for status in [0, 1, 0x1000, 0x4000, 0x5000]:
                                o.write(other_base+8, 'B', state)
                                o.write(other_base+0x1c, 'HH', nav, status)
                                o.write(other_base+0x2c, 'B', owner)
                                ignore = bool(o.call(0x4ec530, other_base if present else 0, timeout_us=0))
                                gates.append(dict(active=active, relation=relation, neutral_relation=neutral_relationships[owner], present=present,
                                                  owner=owner, animation_state=state, navigation_flags=nav,
                                                  status_flags=status, ignore=ignore))
    blocked = []
    # This group alone captures script initialization. Native 004ec930 executes.
    o.uc.mem_write(0x4dfee0, b'\xc3')
    o.write(0x919578, '16B', 1, *([0]*15))
    next_at, other = unit+0x300, other_base
    modes = ['static', 'enemy', 'stationary_ally', 'moving_ally', 'swapping_ally', 'dead']
    for kind in ground_kinds[:8]:
        for prior in range(16):
            for mode in modes:
                o.uc.mem_write(unit, bytes(0x98))
                o.uc.mem_write(other, bytes(0x98))
                o.uc.mem_write(sqm, bytes(2048))
                o.uc.mem_write(pointers, bytes(4096))
                o.write(unit+0x18, 'hh', 10, 10)
                o.write(unit+0x1c, 'H', prior << 12)
                o.write(unit+0x27, 'B', kind)
                o.write(unit+0x2e, 'BB', 3, 60)
                o.write(unit+8, 'B', 3)
                o.write(next_at, 'hh', 11, 10)
                if mode != 'static':
                    o.write(sqm+(10*32+11)*2, 'H', 0x100)
                    o.write(pointers+(10*32+11)*4, 'I', other)
                    o.write(other+0x18, 'hh', 11, 10)
                    o.write(other+0x2c, 'B', 1 if mode == 'enemy' else 0)
                    o.write(other+8, 'B', 2 if mode == 'stationary_ally' else 3)
                    o.write(other+0x1e, 'H', 1 if mode == 'dead' else 0)
                    o.write(other+0x30, 'B', 6 if mode == 'swapping_ally' else 2)
                o.call(0x4da080, unit, next_at, timeout_us=0)
                blocked.append(dict(kind=kind, prior=prior, mode=mode,
                                    failures=o.read(unit+0x1c, 'H')[0] >> 12,
                                    wait=o.read(unit+7, 'B')[0], queued=o.read(unit+0x2f, 'B')[0],
                                    invalidated=o.read(unit+0x7e, 'B')[0] == 20))
    tables = dict(masks=masks, kind_flags=list(o.read(0x9185f0, '110I')),
                  order_flags=list(o.read(0x8c16c8, '60H')))
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY, scope=__doc__, tables=tables,
                                      initialized_relationships=a.initialized_relationships, initialization_rows=initialization_rows,
                                      cases=cases, gates=gates, commands=commands, blocked=blocked)), encoding='utf-8')
    print(f'Recorded {len(cases)} original point-waypoint entries, {len(gates)} occupant gates and {len(commands)} Move admissions; no captured callees')
    print(f'Also {len(blocked)} blocked retries; only script initialization captured for this group')
    if initialization_rows:
        print('Original matrix setup captured only player setup/network query/vision; fallback row 15 is sixteen ones, planner calls have no captures')


if __name__ == '__main__':
    main()
