"""Build local terrain atlases from installed VR4/VX4/palette files."""
import argparse
import json
from pathlib import Path
import struct
from PIL import Image
from inspect_data import ROOT, read_pud

ERAS = [('Forest','forest'), ('Iceland','iceland'), ('Swamp','swamp'), ('XSwamp','xswamp')]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runtime-dir',type=Path,required=True)
    parser.add_argument('--data-dir', type=Path, default=ROOT/'Warcraft II Remastered/x86/Data')
    args = parser.parse_args()
    out = args.runtime_dir/'analysis/terrain'
    out.mkdir(parents=True, exist_ok=True)
    counts = {}
    for era, (folder, name) in enumerate(ERAS):
        base = args.data_dir/'Art/bgs'/folder/name
        palette = base.with_suffix('.ppl').read_bytes()
        mini = base.with_suffix('.vr4').read_bytes()
        mega = base.with_suffix('.vx4').read_bytes()
        groups = base.with_suffix('.cv4').read_bytes()
        assert len(palette)==768 and len(mini)%64==0 and len(mega)%32==0 and len(groups)%42==0
        colors = [tuple(c*4 for c in palette[i:i+3]) for i in range(0,768,3)]
        count = len(mega)//32
        counts[era] = count
        atlas = Image.new('RGB', (32*16, 32*((count+15)//16)))
        for tile in range(count):
            indices = struct.unpack_from('<16H', mega, tile*32)
            for n, value in enumerate(indices):
                index, flip = value>>2, value&3
                if (index+1)*64 > len(mini): raise ValueError(f'{name}: minitile {index} out of bounds')
                image = Image.new('RGB',(8,8))
                image.putdata([colors[p] for p in mini[index*64:(index+1)*64]])
                if flip&1: image=image.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
                if flip&2: image=image.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
                atlas.paste(image, ((tile%16)*32+(n%4)*8, (tile//16)*32+(n//4)*8))
        atlas.save(out/f'{era}.png')
        # Keep raw CV4 alongside the generated image; the Odin loader resolves PUD tile IDs.
        (out/f'{era}.cv4').write_bytes(groups)
        print(f'{folder}: {count} megatiles, {len(groups)//42} groups')
    unresolved=[]
    for path in args.data_dir.rglob('*.pud'):
        sections,w,h=read_pud(path)
        era=struct.unpack_from('<H',sections.get('ERAX',sections.get('ERA ',b'\0\0')))[0]
        if era >= 4: unresolved.append(f'{path}: unsupported era {era}');continue
        groups=(out/f'{era}.cv4').read_bytes()
        count=counts[era]
        for tile, in struct.iter_unpack('<H',sections['MTXM']):
            offset=(tile>>4)*42+(tile&15)*2
            if offset+2>len(groups) or struct.unpack_from('<H',groups,offset)[0]>=count:
                unresolved.append(f'{path}: invalid tile {tile}');break
    if unresolved: raise ValueError('\n'.join(unresolved))
    print('All installed map terrain references resolve.')

if __name__=='__main__':main()
