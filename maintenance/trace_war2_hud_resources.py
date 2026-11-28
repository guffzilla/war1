"""Run original per-entity food accounting for HUD contribution comparisons.

The original counter/ready callbacks execute. The unrelated UI refresh callback
is captured. This does not trace food enforcement during production.
"""
import argparse, hashlib, json
from pathlib import Path
from native_oracle import NativeOracle
from trace_war2_wall_damage import IDENTITY, load_units

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--exe',type=Path,required=True)
    parser.add_argument('--output',type=Path,required=True)
    a=parser.parse_args()
    if hashlib.sha256(a.exe.read_bytes()).hexdigest()!=IDENTITY:
        raise SystemExit('Unsupported original executable')
    o=NativeOracle(a.exe);blob=load_units(o,a.exe)
    o.uc.mem_write(0x4e8150,b'\xc3')
    unit=o.HEAP+0x1000;cases=[]
    for kind in range(110):
        for owner in (0,3,7,15):
            for ready in (False,True):
                o.uc.mem_write(0x91b38c,bytes(0x700))
                o.uc.mem_write(unit,bytes(0x98))
                o.write(unit+0x27,'B',kind);o.write(unit+0x2c,'B',owner)
                o.write(unit+0x1e,'H',0x80 if ready else 0)
                o.call(0x4b52d0,unit,timeout_us=0)
                total=o.read(0x91b38c+owner*2,'H')[0]
                exempt=o.read(0x91b6ac+owner*2,'H')[0]
                capacity=o.read(0x91b50c+owner*2,'H')[0]
                cases.append(dict(kind=kind,owner=owner,ready=ready,used=total-exempt,capacity=capacity))
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(json.dumps(dict(source_sha256=IDENTITY,unitdata_sha256=hashlib.sha256(blob).hexdigest(),cases=cases)))
    print(f'PASS captured {len(cases)} original food contribution cases: all 110 kinds, four owners, ready/unfinished')

if __name__=='__main__':main()
