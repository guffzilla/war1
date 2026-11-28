"""Oil-platform and oil-depot sequences through the original updater.

An arrived order 23/24 is supplied, then 004c9e60/004c9d30, commit,
interpreter, entry/reservation/deposit, timer, queue/clip and naval exit
search execute unchanged. Visibility, selection, temporary sight, depletion,
retirement and final render callbacks are captured. Stock is nondepleting;
parent death, AI job choice, approach routes and whole sessions are excluded.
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
    parser.add_argument('--exit-commands', action='store_true', help='Trace commands during the 25-update exit hold')
    parser.add_argument('--exit-replacements', action='store_true', help='Replace a first exit-hold command at update zero or seven')
    parser.add_argument('--source-memory', action='store_true', help='Follow Stop/Move then Return through a complete depot work/exit cycle')
    parser.add_argument('--source-lost', action='store_true', help='As source-memory, with the remembered platform already dead')
    parser.add_argument('--lifecycle', action='store_true', help='Trace final oil reservations and parent destruction during contained work')
    parser.add_argument('--exit-loss', action='store_true', help='Remove the pending target during an automatic exit hold')
    args = parser.parse_args()
    if args.source_lost:
        args.source_memory = True
    if args.exit_replacements or args.exit_loss:
        args.exit_commands = True
    if hashlib.sha256(args.exe.read_bytes()).hexdigest() != IDENTITY:
        raise SystemExit('Unsupported original executable')
    o = NativeOracle(args.exe)
    load_units(o, args.exe)
    worker, depot, source, sqm, pointers, links, regions, script_at = [
        o.HEAP+x for x in (0x1000, 0x2000, 0x3000, 0x10000, 0x20000, 0x30000, 0x40000, 0x50000)]
    extra = o.HEAP+0x4000
    script = (args.exe.parent/'data/Rez/script.bin').read_bytes()
    o.uc.mem_write(script_at, script)
    for at, value in [(0x9340b8, script_at), (0x91ad58, sqm), (0x91ad6c, pointers),
                      (0x91ad74, links), (0x91ad7c, regions), (0x91c704, worker),
                      (0x91bfb8, 1), (0x91bfbc, 0), (0x91c178, 1)]:
        o.write(at, 'I', value)
    o.write(0x918d10, 'H', 32)
    captured = [0x4f1160, 0x4df750, 0x4ef460, 0x4ee380, 0x4ef480, 0x4f0c40, 0x4ee6a0]
    if args.lifecycle:
        captured.remove(0x4ee6a0)
    if args.exit_commands or args.source_memory:
        captured.append(0x4ef350)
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
                    status=o.read(worker+0x1e, 'H')[0], parent_status=o.read(depot+0x1e, 'H')[0], order=o.read(worker+0x2e, 'B')[0],
                    queued=o.read(worker+0x2f, 'B')[0], goal=list(o.read(worker+0x84, 'hh')),
                    oil=o.read(0x919168, 'I')[0], stock=o.read(depot+0x82, 'H')[0],
                    count=o.read(depot+0x81, 'B')[0], parent_frame=o.read(depot+9, 'B')[0],
                    source_bit=o.read(sqm+(sy*32+sx)*2, 'H')[0] & 0x100,
                    target={0:0,depot:1,source:2,extra:3}.get(o.read(worker+0x88, 'I')[0], -1),
                    events=events[:])

    requests = [(*r, False) for r in itertools.product(
        (26, 27), (-1, 0, 1), ('platform', 'shipyard', 'refinery'), (False, True), ('water', 'occupied', 'dry'), (0, 1))]
    requests += [(kind, modifier, role, True, 'water', 0, True)
                 for kind, modifier, role in itertools.product((26, 27), (-1, 0, 1), ('platform', 'shipyard', 'refinery'))]
    if args.exit_commands:
        requests = [(kind, modifier, role, resume, 'water', 0, False)
                    for kind, modifier, role, resume in itertools.product(
                        (26, 27), (-1, 0, 1), ('platform', 'shipyard', 'refinery'), (False, True))]
    if args.source_memory:
        requests = [(kind, modifier, role, resume, 'water', 0, False)
                    for kind, modifier, role, resume in itertools.product(
                        (26, 27), (-1, 0, 1), ('shipyard', 'refinery'), (False, True))]
    if args.exit_loss:
        requests = [(kind, modifier, role, True, 'water', 0, False)
                    for kind, modifier, role in itertools.product((26,27),(-1,0,1),('platform','shipyard','refinery'))]
    lifecycle_cases = []
    if args.lifecycle:
        lifecycle_cases = [(kind,modifier,'platform',True,'water',0,False,stock,-1)
                           for kind,modifier,stock in itertools.product((26,27),(-1,0,1),(1,2))]
        lifecycle_cases += [(kind,modifier,role,resume,'water',0,False,20,death_at)
                            for kind,modifier,role,resume,death_at in itertools.product(
                                (26,27),(-1,0,1),('platform','shipyard','refinery'),(False,True),(0,75))]
        requests = [c[:7] for c in lifecycle_cases]
    cases = []
    for case_number, (kind, modifier, role, resume, exit_terrain, odd, invalid) in enumerate(requests):
        initial_stock, death_at = lifecycle_cases[case_number][7:] if args.lifecycle else (20,-1)
        platform = role == 'platform'
        parent_kind = dict(platform=86, shipyard=72, refinery=84)[role]+kind-26
        other_kind = (84 if platform else 86)+kind-26
        dx, dy = 12+odd, 12+odd
        sx, sy = (dx-1)&~1, (dy+1)&~1
        for at in (worker, depot, source, extra):
            o.uc.mem_write(at, bytes(0x98))
        o.uc.mem_write(0x934848, bytes(32))
        o.write(0x919168, 'I', 1000)
        o.write(0x91b58c, 'B', int(role == 'refinery' or platform and resume))
        o.write(sqm, '1024H', *([0x40]*1024))
        o.write(regions, '1024H', *([0x4000]*1024))
        o.uc.mem_write(pointers, bytes(4096))
        o.uc.mem_write(links, b'\xff'*1024)
        o.write(worker+0x27, 'B', kind)
        o.write(worker+0x1c, 'H', 10)
        o.write(worker+0x2a, 'B', 2)
        o.write(worker+0x8d, 'B', 60)
        o.write(worker+0x2e, 'BB', 23 if platform else 24, 60)
        o.write(worker+0x18, 'hh', sx, sy)
        o.write(worker, 'hh', sx*32, sy*32)
        o.write(worker+0xa, 'B', 2)
        o.write(worker+0x4a, 'h', modifier)
        o.write(worker+0x75, 'B', 0 if platform else 0x28 if resume else 0x20)
        o.write(worker+0x84, 'hhI', dx, dy, depot)
        o.write(worker+0x6c, 'hhI', 24, 24, source if resume and not platform else 0)
        o.write(depot+0x27, 'B', parent_kind)
        o.write(depot+0x18, 'hh', dx, dy)
        o.write(depot+0x1e, 'H', 0x80)
        o.write(depot+0x29, 'B', 1)
        o.write(depot+0x82, 'H', initial_stock if platform else 0)
        o.write(source+0x27, 'B', other_kind)
        o.write(source+0x18, 'hh', 24, 24)
        o.write(source+0x1e, 'H', 0x80)
        o.write(source+0x29, 'B', 1)
        o.write(source+0x82, 'H', 20 if not platform else 0)
        if not platform or resume:
            o.call(0x4b4910, source, timeout_us=0)
        if platform and resume:
            o.write(0x934848, 'I', source)
        o.call(0x4b4910, depot, timeout_us=0)
        o.write(sqm+(sy*32+sx)*2, 'H', 0x140)
        o.write(pointers+(sy*32+sx)*4, 'I', worker)
        events.clear()
        if args.source_memory:
            o.write(0x934848, 'I', depot)
            o.write(worker+0xd, 'B', 8)
            if args.source_lost:
                o.write(source+0x1e, 'H', 2)
            o.write(worker+0x75, 'B', 0x38 if resume else 0x30)
            o.call(0x4eefc0, worker, 2, timeout_us=0)
            initial = snapshot()
            context = o.uc.context_save()
            memory = [(at, bytes(o.uc.mem_read(at, size))) for at, size in
                      ((o.HEAP, 0x60000), (0x910000, 0x30000))]
            for command, gap in itertools.product(('stop', 'move'), (0, 4)):
                o.uc.context_restore(context)
                for at, data in memory:
                    o.uc.mem_write(at, data)
                if command == 'stop':
                    o.call(0x4ef080, worker, 2, timeout_us=0)
                else:
                    o.call(0x4ef210, worker, 24, 6, 0, 0x4d8690, timeout_us=0)
                frames, was_hidden = [], False
                for tick in range(1500):
                    if tick == gap:
                        o.call(0x4ef210, worker, 0, 0, 0, 0x4d8960, timeout_us=0)
                    events.clear()
                    o.write(worker+0xb, 'B', 44)
                    o.call(0x4eea80, timeout_us=0)
                    frame = snapshot()
                    frame['remembered'] = list(o.read(worker+0x6c, 'hh'))
                    frame['source_target'] = 2 if o.read(worker+0x70, 'I')[0] == source else 0
                    frames.append(frame)
                    was_hidden |= bool(frame['status'] & 8)
                    terminal = (frame['order']==2 and frame['target']==0 and frame['queued']==60 and frame['motion']['wait']==3) if args.source_lost and resume else (frame['queued']==60 and (frame['order']==23 if resume else frame['motion']['wait']==1))
                    if was_hidden and not frame['status'] & 8 and terminal:
                        break
                else:
                    raise RuntimeError(('Source-memory trip did not complete',kind,modifier,role,resume,command,gap,was_hidden,frames[-1]))
                cases.append(dict(kind=kind, modifier=modifier, role=role, parent_kind=parent_kind,
                                  parent_flags=o.read(0x9185f0+parent_kind*4, 'I')[0], resume=resume,
                                  exit_terrain=exit_terrain, invalid=False, start=[sx, sy], parent=[dx, dy],
                                  initial=initial, frames=frames, command=command, gap=gap, source_lost=args.source_lost))
            continue
        o.call(0x4c9e60 if platform else 0x4c9d30, worker, timeout_us=0)
        o.call(0x4ed950, worker, timeout_us=0)
        initial = snapshot()
        if invalid:
            o.write(worker+0x88, 'I', 0)
        frames, was_hidden, hidden_updates = [], False, 0
        for tick in range(300):
            if args.lifecycle and was_hidden and death_at>=0 and hidden_updates==death_at:
                # Run the original contained-unit release loop, capturing only retirement.
                o.call(0x4ee6a0, depot, 0, 0, timeout_us=0)
            events.clear()
            o.call(0x4eea80, timeout_us=0)
            frame = snapshot()
            frames.append(frame)
            if frame['status'] & 2 or was_hidden and not frame['status'] & 8 or frame['order'] == 2 and not was_hidden:
                break
            if frame['status'] & 8:
                if not was_hidden and exit_terrain != 'water':
                    o.write(sqm, '1024H', *([0x140 if exit_terrain == 'occupied' else 1]*1024))
                was_hidden = True
                hidden_updates += 1 if len(frames)>1 and frames[-2]['status']&8 else 0
        else:
            raise ValueError('Oil sequence did not exit')
        if args.exit_loss:
            context = o.uc.context_save()
            memory = [(at, bytes(o.uc.mem_read(at, size))) for at, size in
                      ((o.HEAP, 0x60000), (0x910000, 0x30000))]
            for loss_at, replacement in itertools.product((0,7,24), (False,True) if platform else (False,)):
                o.uc.context_restore(context)
                for at, data in memory:
                    o.uc.mem_write(at, data)
                if replacement:
                    o.write(extra+0x27,'B',72+kind-26);o.write(extra+0x18,'hh',24,8)
                    o.write(extra+0x1e,'H',0x80);o.write(extra+0x29,'B',1)
                    o.call(0x4b4910,extra,timeout_us=0)
                after=[]
                for tick in range(80):
                    if tick==loss_at:
                        o.write(source+0x1e,'H',2)
                        if platform:o.write(0x934848,'I',extra if replacement else 0)
                    events.clear();o.write(worker+0xb,'B',44)
                    o.call(0x4eea80,timeout_us=0);frame=snapshot();after.append(frame)
                    if tick>=loss_at and (frame['target']==3 or frame['order']==2 and frame['target']==0 and frame['queued']==60):break
                else:raise RuntimeError(('No post-hold loss decision',kind,role,loss_at,replacement,frame))
                cases.append(dict(kind=kind,modifier=modifier,role=role,parent_kind=parent_kind,
                                  parent_flags=o.read(0x9185f0+parent_kind*4,'I')[0],resume=True,
                                  exit_terrain='water',invalid=False,start=[sx,sy],parent=[dx,dy],
                                  initial=initial,frames=frames,after=after,loss_at=loss_at,replacement=replacement))
            continue
        if args.exit_commands:
            # Replay the same exit state for each admission time and command.
            context = o.uc.context_save()
            memory = [(at, bytes(o.uc.mem_read(at, size))) for at, size in
                      ((o.HEAP, 0x60000), (0x910000, 0x30000))]
            commands = [("none", command, tick) for command, tick in itertools.product(('none', 'stop', 'move', 'resource'), (0, 7, 24))]
            if args.exit_replacements:
                commands = [(first, second, tick) for (first, second), tick in itertools.product(
                    (('stop', 'move'), ('stop', 'resource'), ('move', 'stop'),
                     ('resource', 'stop'), ('move', 'resource'), ('resource', 'move')), (0, 7))]
            for first, command, issued_at in commands:
                o.uc.context_restore(context)
                for at, data in memory:
                    o.uc.mem_write(at, data)
                def issue(command):
                    if command == 'stop':
                        o.call(0x4ef080, worker, 2, timeout_us=0)
                    elif command == 'move':
                        o.call(0x4ef210, worker, 24, 6, 0, 0x4d8690, timeout_us=0)
                    elif command == 'resource':
                        loaded = o.read(worker+0x75, 'B')[0] & 0x20
                        o.call(0x4ef210, worker, 24, 24, 0 if loaded else source,
                               0x4d8960 if loaded else 0x4d85e0, timeout_us=0)
                after = []
                for tick in range(25):
                    if tick == 0:
                        issue(first)
                    if tick == issued_at:
                        issue(command)
                    events.clear()
                    o.write(worker+0xb, 'B', 44)
                    try:
                        o.call(0x4eea80, timeout_us=0)
                    except Exception as error:
                        raise RuntimeError((kind, modifier, role, resume, command, issued_at, tick, snapshot())) from error
                    after.append(snapshot())
                    if tick >= issued_at and command != 'none' and after[-1]['queued'] == 60:
                        break
                cases.append(dict(kind=kind, modifier=modifier, role=role, parent_kind=parent_kind,
                                  parent_flags=o.read(0x9185f0+parent_kind*4, 'I')[0], resume=resume,
                                  exit_terrain=exit_terrain, invalid=False, start=[sx, sy], parent=[dx, dy],
                                  initial=initial, frames=frames, first=first, command=command, issued_at=issued_at, after=after))
            continue
        cases.append(dict(kind=kind, modifier=modifier, role=role, parent_kind=parent_kind,
                          parent_flags=o.read(0x9185f0+parent_kind*4, 'I')[0], resume=resume,
                          exit_terrain=exit_terrain, invalid=invalid, start=[sx, sy], parent=[dx, dy],
                          initial=initial, frames=frames, initial_stock=initial_stock, death_at=death_at))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(dict(source_sha256=IDENTITY,
        script_sha256=hashlib.sha256(script).hexdigest(), scope=__doc__ + (
            '\nLifecycle mode supplies arrived orders with stock 1/2 or parent destruction '
            'after zero/75 hidden updates. 004ee6a0 executes unchanged to clear contained '
            'targets and set their waits to one; final retirement is captured as a dead flag. '
            'Approach, rubble, oil-patch creation and full death/list callbacks are excluded.'
            if args.lifecycle else '') + (
            '\nSource-lost mode supplies the remembered platform dead before Stop/Move/Return, '
            'retaining its pointer/footprint. Runs through return/deposit/exit and final idle. '
            'The idle-fidget timer is supplied as eight.'
            if args.source_lost else '') + (
            '\nExit-loss mode supplies pending-target death/list removal at hold updates 0/7/24, '
            'retaining the old footprint and pointer. Platform exits include a replacement '
            'depot/no-depot; depot exits lose their remembered platform. The original updater '
            'runs until replacement or idle. Death/rubble itself is not emulated. '
            if args.exit_loss else '') + (
            '\nSource-memory mode starts with supplied loaded cargo, remembered source pointer '
            'and source coordinates. Stop/Move then Return runs the original updater through '
            'depot approach, contained work, exit hold and resumed-source commit/manual idle. '
            'Command gaps are zero/four. Per-unit sound is supplied and vision captured. '
            'Depletion, parent death, AI and the next extraction remain excluded.'
            if args.source_memory else '') + (
            '\nReplacement mode issues a first Stop/Move/resource command at exit update zero, '
            'then a different command at zero or seven; six ordered pairs are covered. '
            if args.exit_replacements else '') + (
            '\nExit-command mode also runs the post-exit interpreter and queued Stop/Move/'
            'resource admission (single: 0/7/24; replacements: 0 then 0/7). Stops at command commit or 25 '
            'post-exit visits. Per-unit sound byte 44 is supplied; vision is captured. '
            'Each command case repeats its shared contained-work history in the output.'
            if args.exit_commands else ''),
        masks=list(o.read(0x8c1ac8, '4H')), movement=list(o.read(0x8c1ac0, '4H')),
        captured=[hex(at) for at in captured], cases=cases)), encoding='utf-8')
    print(f'Recorded {len(cases)} oil sequences / {sum(len(c["frames"]) for c in cases)} updater visits')
    if args.exit_commands:
        print(f'Post-exit visits: {sum(len(c["after"]) for c in cases)}; shared histories repeat per command case')


if __name__ == '__main__':
    main()
