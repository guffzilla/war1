"""Recover native sprite references and build local classic/HD sprite atlases."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import struct
import pefile
from PIL import Image
from inspect_data import ROOT

EXPECTED = '1a396a77b123bbae46c6a2d92adc2ec6714134c24023ed8218f7a160a80ec162'
ERAS = [('forest','forest'), ('winter','ice'), ('swamp','swamp'), ('xswamp','xswamp')]
OTHER_GROUPS = [
    'lightng','hammer','fireball','fireball','ltfire','blizzard','rot','hbattle','exorcism','heal',
    'dkatak','rune','phoon','stone','bolt','arrow','axe','torpedo','torpedo','ltfire','hvfire',
    'cathit','sparkle','boom','cannon','canfire','canboom','fire','blackx','shadow',
]

def recover(data):
    exe = data.parent/'Warcraft II.exe'
    if hashlib.sha256(exe.read_bytes()).hexdigest()!=EXPECTED:
        raise ValueError('Executable differs; reconfirm native sprite pointer tables')
    pe=pefile.PE(str(exe))
    blob=(data/'Rez/unitdata.dat').read_bytes()
    if len(blob)!=5948:raise ValueError('Unexpected unitdata layout')
    def sprite_path(value):
        if 0x409<=value<0x4a8:base=0x8c29cc
        elif 0x4e4<=value<0x4fd:base=0x8c28e0
        elif 0x5be<=value<=0x5f7:base=0x8c25e0
        else:return ''
        ptr,=struct.unpack('<I',pe.get_data(base+value*4-0x400000,4))
        if not ptr:return ''
        return pe.get_data(ptr-0x400000,256).split(b'\0')[0].decode('ascii').replace('\\','/').lower()
    base_table=struct.unpack_from('<127H',blob,220)
    tables=[struct.unpack_from('<127H',blob,off) for off in (474,728,982,5694)]
    # Base sprites load first; an ERA table's FFFF entries retain that cache.
    base_paths=[]
    for i,value in enumerate(base_table):
        if value==0xffff:base_paths.append('')
        elif value&0x8000:
            previous=next(j for j in range(i) if base_table[j]&0x7fff==value&0x7fff)
            base_paths.append(base_paths[previous])
        else:base_paths.append(sprite_path(value))
    rules=[]
    for kind in range(110):
        w,h=struct.unpack_from('<HH',blob,2446+kind*4)
        hp,=struct.unpack_from('<H',blob,1676+kind*2)
        flags,=struct.unpack_from('<I',blob,5254+kind*4)
        rules.append(dict(kind=kind,footprint_w=w,footprint_h=h,max_hp=hp,
            armor=blob[3656+kind],basic_damage=blob[3986+kind],piercing_damage=blob[4096+kind],
            acquire_computer=blob[3436+kind],acquire_human=blob[3546+kind],
            target_priority=blob[3876+kind],target_mask=blob[5144+kind],
            weapon_type=blob[4426+kind],sight_range=blob[3326+kind],construction_rate=max(1,blob[2006+kind]),flags=flags,
            damage_upgrade_eligible=bool(blob[4206+kind]),armor_upgrade_eligible=bool(blob[4316+kind]),
            movement_class=blob[4536+kind]))
    resolved=[]
    for era,table in enumerate(tables):
        paths=base_paths.copy()
        for i,value in enumerate(table):
            if value==0xffff:continue
            if value&0x8000:
                previous=next(j for j in range(i) if table[j]&0x7fff==value&0x7fff)
                paths[i]=paths[previous]
            else:paths[i]=sprite_path(value)
        resolved.append(paths)
    movement_flags=struct.unpack('<64H',pe.get_data(0x8c1ac0-0x400000,128))
    movement_masks=struct.unpack('<64H',pe.get_data(0x8c1ac8-0x400000,128))
    return rules,resolved,movement_masks,movement_flags

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runtime-dir',type=Path,required=True)
    parser.add_argument('--data-dir',type=Path,default=ROOT/'Warcraft II Remastered/x86/Data')
    args=parser.parse_args();data=args.data_dir.resolve()
    rules,paths,movement_masks,movement_flags=recover(data)
    config=json.loads((data/'Art/hd/sprites.json').read_text())
    output=args.runtime_dir/'analysis/units';output.mkdir(parents=True,exist_ok=True)
    for era,(era_name,classic_name) in enumerate(ERAS):
        classic_path=data/f'Art/hd/classic/classic_{classic_name}.json'
        classic=json.loads(classic_path.read_text())['frames']
        classic={key.lower():value for key,value in classic.items()}
        frames={}; modern={};definitions=[];atlases={};canvas_exceptions={};hd_missing=[]
        for kind,path in enumerate(paths[era]):
            if not path:definitions.append(dict(kind=kind,sprite='',frames=0,width=0,height=0));continue
            raw=(data/path).read_bytes()
            count,w,h=struct.unpack_from('<3H',raw)
            definitions.append(dict(kind=kind,sprite=path,frames=count,width=w,height=h))
            classic_prefix=path.removeprefix('art/unit/')+'/indexed_'
            for n in range(count):
                key=f'{path}/{n}'
                if key in frames:continue
                entry=classic.get(f'{classic_prefix}{n}')
                if entry is None:raise ValueError(f'Missing classic frame: {key}, era {era}')
                rect=entry['frame'];source=entry['spriteSourceSize']
                frames[key]=dict(frame=rect,offset_x=source['x']-w/2,offset_y=source['y']-h/2,
                    width=rect['w'],height=rect['h'])
            mapping=config['sprites'].get(path)
            if mapping is None:raise ValueError(f'Missing HD sprite mapping: {path}')
            atlas=config['eras'][era_name][mapping['atlas']]
            metadata=atlas['atlas']
            if metadata not in atlases:
                mask_metadata=atlas.get('atlas_mask')
                atlases[metadata]=dict(texture=atlas['atlas_texture'],entries=json.loads((data/metadata).read_text())['frames'],
                    mask_texture=atlas.get('atlas_mask_texture'),
                    mask_entries=json.loads((data/mask_metadata).read_text())['frames'] if mask_metadata else {})
            for n in range(count):
                key=f'{path}/{n}'
                if key in modern:continue
                entry=atlases[metadata]['entries'].get(f'{mapping["prefix"]}{n}')
                if entry is None:hd_missing.append(key);continue
                if entry.get('rotated'):raise ValueError('Rotated HD sprites need separate handling')
                rect=entry['frame'];source=entry['spriteSourceSize'];size=entry['sourceSize']
                team=atlases[metadata]['mask_entries'].get(f'{mapping["prefix"]}{n}_team')
                if team and team.get('rotated'):raise ValueError('Rotated HD team masks need separate handling')
                # Installed unit canvases are (GRP size + 18) * 6.75, rounded.
                # Keep the remaster's extra nine original pixels of padding on each side.
                if abs(size['w']-(w+18)*6.75)>1 or abs(size['h']-(h+18)*6.75)>1:
                    canvas_exceptions[path]=dict(hd=size,native=[w,h])
                modern[key]=dict(source_atlas=metadata,source_rect=rect,
                    source_sprite_size=source,source_size=size,
                    source_mask_rect=team['frame'] if team else None,
                    source_mask_sprite_size=team['spriteSourceSize'] if team else None,
                    source_mask_size=team['sourceSize'] if team else None,
                    offset_x=(source['x']-size['w']/2)/6.75,offset_y=(source['y']-size['h']/2)/6.75,
                    width=rect['w']/6.75,height=rect['h']/6.75)
        for name in dict.fromkeys(OTHER_GROUPS):
            path=f'art/unit/other/{name}.grp'
            raw=(data/path).read_bytes();count,w,h=struct.unpack_from('<3H',raw)
            classic_prefix=path.removeprefix('art/unit/')+'/indexed_'
            for n in range(count):
                key=f'{path}/{n}'
                entry=classic.get(f'{classic_prefix}{n}')
                if entry is None:raise ValueError(f'Missing classic effect frame: {key}, era {era}')
                rect=entry['frame'];source=entry['spriteSourceSize']
                frames[key]=dict(frame=rect,offset_x=source['x']-w/2,offset_y=source['y']-h/2,
                    width=rect['w'],height=rect['h'])
            mapping=config['sprites'][path]
            atlas=config['eras'][era_name][mapping['atlas']];metadata=atlas['atlas']
            if metadata not in atlases:
                atlases[metadata]=dict(texture=atlas['atlas_texture'],entries=json.loads((data/metadata).read_text())['frames'])
            for n in range(count):
                key=f'{path}/{n}'
                entry=atlases[metadata]['entries'].get(f'{mapping["prefix"]}{n}')
                if entry is None:continue
                if entry.get('rotated'):raise ValueError('Rotated HD effect sprites need separate handling')
                rect=entry['frame'];source=entry['spriteSourceSize'];size=entry['sourceSize']
                modern[key]=dict(source_atlas=metadata,source_rect=rect,
                    source_sprite_size=source,source_size=size,
                    source_mask_rect=None,source_mask_sprite_size=None,source_mask_size=None,
                    offset_x=(source['x']-size['w']/2)/6.75,offset_y=(source['y']-size['h']/2)/6.75,
                    width=rect['w']/6.75,height=rect['h']/6.75)
        # Classic atlas is indexed; retain its installed palette and transparency.
        with Image.open(classic_path.with_suffix('.png')) as image:
            if image.mode!='P':raise ValueError(f'Expected indexed classic atlas, got {image.mode}')
            palette=image.getpalette()
            if palette is None or len(palette)<256*3:raise ValueError('Classic atlas has no complete palette')
            # Keep native palette indices for SDL's indexed textures. The owner
            # palette can then replace the four team shades without touching
            # any other pixels in the sprite.
            (output/f'{era}-classic-indexed.bin').write_bytes(image.tobytes())
            rgba_palette=bytearray()
            for i in range(256):
                rgba_palette.extend(palette[i*3:i*3+3])
                rgba_palette.append(0 if i==0 else 255)
            (output/f'{era}-classic-palette.bin').write_bytes(rgba_palette)
            rgba=image.convert('RGBA')
            # The native renderer treats palette index zero as transparent.
            rgba.putalpha(image.point(lambda index: 0 if index==0 else 255,mode='L'))
            rgba.save(output/f'{era}-classic.png')
        (output/f'{era}-classic.json').write_text(json.dumps(dict(frames=frames)),encoding='utf-8')
        # Pack downsampled HD frames at 2x original resolution, avoiding multi-GB GPU atlases.
        x=y=row=0
        for entry in modern.values():
            sw=max(1,math.ceil(entry['width']*2));sh=max(1,math.ceil(entry['height']*2))
            if x+sw>2048:x=0;y+=row+2;row=0
            entry['frame']=dict(x=x,y=y,w=sw,h=sh);x+=sw+2;row=max(row,sh)
        image=Image.new('RGBA',(2048,y+row))
        team_image=Image.new('L',image.size,0)
        for metadata,atlas in atlases.items():
            with Image.open(data/atlas['texture']) as source:
                masks=Image.open(data/atlas['mask_texture']) if atlas.get('mask_texture') else None
                if masks is not None:masks.load()
                for entry in modern.values():
                    if entry.get('source_atlas')!=metadata:continue
                    r=entry.pop('source_rect');source_sprite=entry.pop('source_sprite_size');source_size=entry.pop('source_size');dst=entry['frame']
                    crop=source.crop((r['x'],r['y'],r['x']+r['w'],r['y']+r['h'])).convert('RGBA')
                    crop=crop.resize((dst['w'],dst['h']),Image.Resampling.LANCZOS)
                    image.paste(crop,(dst['x'],dst['y']))
                    del entry['source_atlas']
                    mask_rect=entry.pop('source_mask_rect')
                    mask_sprite=entry.pop('source_mask_sprite_size')
                    mask_size=entry.pop('source_mask_size')
                    if masks is not None and mask_rect is not None:
                        mask_crop=masks.crop((mask_rect['x'],mask_rect['y'],mask_rect['x']+mask_rect['w'],mask_rect['y']+mask_rect['h'])).convert('L')
                        mask_canvas=Image.new('L',(mask_size['w'],mask_size['h']),0)
                        mask_canvas.paste(mask_crop,(mask_sprite['x'],mask_sprite['y']))
                        if mask_canvas.size!=(source_size['w'],source_size['h']):
                            mask_canvas=mask_canvas.resize((source_size['w'],source_size['h']),Image.Resampling.LANCZOS)
                        aligned=mask_canvas.crop((source_sprite['x'],source_sprite['y'],source_sprite['x']+r['w'],source_sprite['y']+r['h']))
                        aligned=aligned.resize((dst['w'],dst['h']),Image.Resampling.LANCZOS)
                        team_image.paste(aligned,(dst['x'],dst['y']))
                        aligned.close();mask_canvas.close();mask_crop.close()
                if masks is not None:masks.close()
        (output/f'{era}-hd-team-indexed.bin').write_bytes(struct.pack('<II',*team_image.size)+team_image.tobytes())
        team_palette=bytearray()
        for i in range(256):team_palette.extend((i,i,i,0 if i==0 else 255))
        (output/f'{era}-hd-team-palette.bin').write_bytes(team_palette)
        image.save(output/f'{era}-hd.png');image.close()
        team_image.close()
        (output/f'{era}-hd.json').write_text(json.dumps(dict(frames=modern)),encoding='utf-8')
        (output/f'{era}-definitions.json').write_text(json.dumps(definitions),encoding='utf-8')
        (output/f'{era}-canvas-exceptions.json').write_text(json.dumps(canvas_exceptions,indent=2),encoding='utf-8')
        (output/f'{era}-hd-missing.json').write_text(json.dumps(hd_missing),encoding='utf-8')
        print(f'{era_name}: {sum(bool(d["sprite"]) for d in definitions)} sprite kinds, {len(frames)} classic frames, {len(modern)} HD frames',flush=True)
    (output/'rules.json').write_text(json.dumps(rules),encoding='utf-8')
    (output/'movement-masks.json').write_text(json.dumps(movement_masks),encoding='utf-8')
    (output/'movement-flags.json').write_text(json.dumps(movement_flags),encoding='utf-8')

if __name__=='__main__':main()
