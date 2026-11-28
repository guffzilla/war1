"""Original transport order gates, boarding mutations, timers and cargo UI.

The gate/boarding/timer routines execute unchanged. Dependency captures replace
route planning, occupancy/render writes, scripts, sound and unit retirement.
This isolates decisions/state mutations, not full native path or death timing.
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
    flags, regions = o.HEAP+0x10000, o.HEAP+0x18000
    o.write(0x918d10, 'H', 32)
    o.write(0x91ad58, 'I', flags)
    o.write(0x91ad7c, 'I', regions)
    o.write(regions, '1024H', *([0x4000]*1024))
    unit, carrier = o.HEAP+0x2000, o.HEAP+0x2000+0x98
    o.write(0x91c704, 'I', unit)
    o.write(0x91bfb8, 'I', 2)
    return o, flags, regions, unit, carrier


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe', type=Path, required=True)
    p.add_argument('--output', type=Path, required=True)
    a=p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:
        raise SystemExit('Unsupported original executable')
    o,flags,regions,unit,carrier=fixture(a.exe)
    events=[]
    for addr in [0x4ef080,0x4ef210,0x4d8120,0x4d8090]:
        o.uc.mem_write(addr,b'\x31\xc0\xc3')
    def order_capture(uc,address,length,user):
        if address==0x4ef080:events.append(o.read(uc.reg_read(UC_X86_REG_ESP)+8,'I')[0]&255)
    o.uc.hook_add(UC_HOOK_CODE,order_capture)
    gates=[]
    for kind in [0,2,10]:
        for movement in range(3):
            for owner in [0,1]:
                for target_owner in [0,1]:
                    for target_flags in [8,0x408]:
                        o.uc.mem_write(unit,bytes(0x98*2))
                        o.write(unit+0x27,'B',kind);o.write(unit+0x2a,'B',movement)
                        o.write(unit+0x2c,'B',owner);o.write(unit+0x88,'I',carrier)
                        o.write(carrier+0x27,'B',28);o.write(carrier+0x2c,'B',target_owner)
                        o.write(0x9185f0+28*4,'I',target_flags)
                        events.clear();o.call(0x4d8690,unit,timeout_us=0)
                        gates.append(dict(kind=kind,movement=movement,owner=owner,target_owner=target_owner,target_flags=target_flags,board=34 in events))
    o,flags,regions,unit,carrier=fixture(a.exe)
    captures=[0x4b5000,0x4f1160,0x4df750,0x4cd710,0x4ef210,0x4ef080,0x4eefc0]
    for addr in captures:o.uc.mem_write(addr,b'\x31\xc0\xc3')
    def transition_capture(uc,address,length,user):
        if address==0x4eefc0:
            ptr,order=o.read(uc.reg_read(UC_X86_REG_ESP)+4,'II')
            o.write(ptr+0x2e,'B',order&255)
    o.uc.hook_add(UC_HOOK_CODE,transition_capture)
    boarding=[]
    for dx in range(-4,5):
        for dy in range(-4,5):
            for order in [2,30,32]:
                for full in [False,True]:
                    o.uc.mem_write(unit,bytes(0x98*2))
                    o.write(unit+0x18,'HH',12+dx,12+dy);o.write(unit,'HH',400+dx*32,400+dy*32)
                    o.write(unit+0x27,'B',2);o.write(unit+0x2e,'B',34);o.write(unit+0x88,'I',carrier);o.write(unit+0x22,'H',23)
                    o.write(carrier+0x18,'HH',12,12);o.write(carrier,'HH',400,400);o.write(carrier+0x2e,'B',order)
                    o.write(carrier+0x6c,'HH',12,12)
                    o.write(carrier+0x70,'6H',*([2]*6 if full else [0xffff]*6))
                    o.call(0x4be570,unit,timeout_us=0)
                    boarding.append(dict(dx=dx,dy=dy,order=order,full=full,hidden=bool(o.read(unit+0x1e,'H')[0]&8),
                                         passenger_order=o.read(unit+0x2e,'B')[0],hp=o.read(unit+0x22,'H')[0],
                                         x=o.read(unit+0x18,'H')[0],y=o.read(unit+0x1a,'H')[0],
                                         slot=o.read(carrier+0x70,'H')[0],linked=o.read(unit+0x70,'I')[0]==carrier))
    o,flags,regions,unit,carrier=fixture(a.exe)
    gate_result=o.HEAP+0x7000;guard_result=gate_result+4
    o.uc.mem_write(0x4d9f80,b'\xa1'+gate_result.to_bytes(4,'little')+b'\xc3')
    o.uc.mem_write(0x4d8060,b'\xa1'+guard_result.to_bytes(4,'little')+b'\xc3')
    o.uc.mem_write(0x4ef080,b'\xc3');orders=[]
    def destination_capture(uc,address,length,user):
        if address==0x4ef080:orders.append(o.read(uc.reg_read(UC_X86_REG_ESP)+8,'I')[0]&255)
    o.uc.hook_add(UC_HOOK_CODE,destination_capture)
    destinations=[]
    for current in [2,3,29,30,31,32]:
        for shore in [False,True]:
            for same_region in [False,True]:
                for blocked in [False,True]:
                    for same_goal in [False,True]:
                        for goal_shore in [False,True]:
                            for guard in [False,True]:
                                o.uc.mem_write(unit,bytes(0x98));o.write(unit+0x18,'HH',10,10);o.write(unit+0x2e,'B',current)
                                gx,gy=(10,10) if same_goal else (12,12)
                                o.write(unit+0x6c,'HH',gx,gy)
                                o.write(flags+(10*32+10)*2,'H',2 if shore else 0)
                                if not same_goal:o.write(flags+(gy*32+gx)*2,'H',2 if goal_shore else 0)
                                o.write(regions+(10*32+10)*2,'H',0x4000)
                                if not same_goal:o.write(regions+(gy*32+gx)*2,'H',0x4000 if same_region else 0x4001)
                                o.write(gate_result,'I',int(blocked));o.write(guard_result,'I',int(guard))
                                orders.clear();o.call(0x4d8120,unit,timeout_us=0)
                                destinations.append(dict(current=current,shore=shore,same_region=same_region or same_goal,
                                                         blocked=blocked,same_goal=same_goal,goal_shore=shore if same_goal else goal_shore,
                                                         guard=guard,order=orders[-1]))
    o,flags,regions,unit,carrier=fixture(a.exe)
    o.uc.mem_write(0x4e2cd0,b'\xc3');o.uc.mem_write(0x4ee380,b'\xc3');o.write(0x91bfb8,'I',1)
    timers=[]
    for state in [0,2,8]:
        for mana in [0,100,254,255]:
            for regen in [1,2,40]:
                o.uc.mem_write(unit,bytes(0x98));o.write(unit+0x27,'B',10);o.write(unit+0x1e,'H',state)
                o.write(unit+0x26,'B',mana);o.write(unit+0x74,'B',regen)
                o.write(unit+0x44,'6h',9,8,7,-6,5,4)
                o.call(0x4ef480,timeout_us=0)
                timers.append(dict(flags=state,mana=mana,regen=regen,after_mana=o.read(unit+0x26,'B')[0],after_regen=o.read(unit+0x74,'B')[0],timers=list(o.read(unit+0x44,'6h'))))
    # Native UI descriptors: Unload slot 2, installed Human/Orc icons 162/163.
    cards=[]
    for address in [0x8c80d0,0x8c8148]:
        slot,icon,predicate,caption,callback,arg,label,key=o.read(address,'HHIIIHHI')
        cards.append(dict(slot=slot,icon=icon,predicate=predicate,callback=callback,label=label))
    o.write(0x9342ec,'I',carrier);visibility=[]
    for count in [0,1,2,6]:
        for mask in range(64):
            o.write(0x9342ea,'B',count);o.write(carrier+0x70,'6H',*[i if mask&1<<i else 0xffff for i in range(6)])
            visible=bool(o.call(0x4e4850,timeout_us=0))
            visibility.append(dict(count=count,mask=mask,visible=visible))
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,scope=__doc__,gates=gates,boarding=boarding,destinations=destinations,timers=timers,cards=cards,visibility=visibility)),encoding='utf-8')
    print(f'Recorded {len(gates)} boarding gates, {len(boarding)} boarding mutations, {len(destinations)} destination orders, {len(timers)} timers, {len(visibility)} card predicates and {len(cards)} descriptors')


if __name__=='__main__':main()
