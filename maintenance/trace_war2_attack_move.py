"""Trace native Attack dispatch and the remembered-coordinate resume decision.

The original Attack callback, terrain test and order setter execute unchanged.
Resume traces replace animation/path setup with call capture; they establish the
coordinate threshold/order/cooldown, not native movement or dispatcher cadence.
"""
import argparse
import hashlib
import json
import struct
from pathlib import Path
from native_oracle import NativeOracle
from unicorn import UC_HOOK_CODE
from unicorn.x86_const import UC_X86_REG_ESP, UC_X86_REG_EIP

IDENTITY='1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162'

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--exe',required=True,type=Path)
    p.add_argument('--output',required=True,type=Path)
    a=p.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY: raise SystemExit('Unsupported executable')
    o=NativeOracle(a.exe)
    # Reach the original startup mode assignment, stopping before later graphics
    # initialization. Only the preceding UI-reset callee is replaced.
    o.uc.mem_map(0,4096)
    o.uc.mem_write(0x4c48e0,b'\xc3')
    def stop_graphics(uc,address,size,user):
        if address==0x4cd950: uc.reg_write(UC_X86_REG_EIP,o.STOP)
    hook=o.uc.hook_add(UC_HOOK_CODE,stop_graphics)
    o.call(0x4d1380,timeout_us=0)
    startup_mode=o.read(0x91c178,'I')[0]
    startup_pool_capacity=o.read(0x91bfbc,'I')[0]
    o.uc.hook_del(hook)
    assert startup_mode==1 and startup_pool_capacity==400
    assert o.read(0x8c1498+8*4,'I')[0]==0x4d8250
    unit=o.HEAP+0x1000
    target=o.HEAP+0x1200
    sqm=o.HEAP+0x10000
    o.write(0x91ad58,'I',sqm);o.write(0x918d10,'H',64)
    o.write(0x9185f0,'I',0x8080001)
    dispatch=[]
    for enhanced in (0,1):
        for targeted in (False,True):
            for terrain in (0,1,2,3,4,8,12,16):
                o.uc.mem_write(unit,bytes(0x100))
                o.write(unit+0x18,'HH',8,8);o.write(unit+0x2e,'BB',2,60)
                o.write(unit+0x84,'HHI',20,21,target if targeted else 0)
                o.write(unit+0x8d,'B',60)
                o.write(sqm+(21*64+20)*2,'H',terrain)
                o.write(0x91c178,'I',enhanced)
                o.call(0x4d8250,unit,timeout_us=0)
                dispatch.append(dict(enhanced=enhanced,targeted=targeted,terrain=terrain,
                    order=o.read(unit+0x2f,'B')[0],remembered=o.read(unit+0x8d,'B')[0],
                    goal_x=o.read(unit+0x90,'H')[0],goal_y=o.read(unit+0x92,'H')[0]))

    # A completed temporary attack calls order 2. Capture its original decision
    # to resume order 10 at the remembered destination (004ef080).
    calls=[]
    for address in (0x4dfee0,0x4ef210): o.uc.mem_write(address,b'\xc3')
    def capture(uc,address,size,user):
        if address in (0x4dfee0,0x4ef210):
            args=o.read(uc.reg_read(UC_X86_REG_ESP)+4,'II' if address==0x4dfee0 else 'IIIII')
            calls.append(dict(destination=address,args=list(args)))
    o.uc.hook_add(UC_HOOK_CODE,capture)
    resumes=[]
    for enhanced in (0,1):
        for cooldown in (0,1,20):
            for dx in range(-4,5):
                for dy in range(-4,5):
                    o.uc.mem_write(unit,bytes(0x100))
                    o.write(unit+0x18,'HH',20+dx,20+dy)
                    o.write(unit+0x2e,'BB',12,60)
                    o.write(unit+0x8d,'BB',10,cooldown)
                    o.write(unit+0x90,'HH',20,20)
                    o.write(0x91c178,'I',enhanced)
                    calls.clear();o.call(0x4ef080,unit,2,timeout_us=0)
                    resumes.append(dict(enhanced=enhanced,cooldown=cooldown,dx=dx,dy=dy,
                        calls=list(calls),remembered=o.read(unit+0x8d,'B')[0],
                        next_cooldown=o.read(unit+0x8e,'B')[0],order=o.read(unit+0x2f,'B')[0]))
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,startup_mode=startup_mode,startup_pool_capacity=startup_pool_capacity,
        attack_callback=o.read(0x8c1498+8*4,'I')[0],dispatch=dispatch,resumes=resumes,
        scope=__doc__)),encoding='utf-8')
    print(f'Recorded startup enhanced mode {startup_mode}, {len(dispatch)} Attack decisions and {len(resumes)} resume decisions')

if __name__=='__main__': main()
