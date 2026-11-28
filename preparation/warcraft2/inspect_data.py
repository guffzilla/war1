"""Inventory the local installation and validate PUD files, without guessed offsets."""
import argparse
import collections
import hashlib
import json
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[1]

def read_pud(path):
    data = Path(path).read_bytes()
    sections = {}
    pos = 0
    while pos < len(data):
        if len(data) - pos < 8:
            raise ValueError(f'{path}: truncated section header at {pos}')
        tag, size = struct.unpack_from('<4sI', data, pos)
        pos += 8
        if size > len(data) - pos:
            raise ValueError(f'{path}: truncated {tag!r}')
        name = tag.decode('ascii')
        if name in sections:
            raise ValueError(f'{path}: duplicate section {name!r}')
        sections[name] = data[pos:pos+size]
        pos += size
    if not sections.get('TYPE', b'').startswith(b'WAR2 MAP'):
        raise ValueError(f'{path}: not a Warcraft II PUD')
    if len(sections.get('DIM ', b'')) != 4:
        raise ValueError(f'{path}: invalid dimensions section')
    width, height = struct.unpack('<HH', sections['DIM '])
    if not 1 <= width <= 256 or not 1 <= height <= 256:
        raise ValueError(f'{path}: invalid dimensions {width}x{height}')
    if len(sections.get('MTXM', b'')) != width * height * 2:
        raise ValueError(f'{path}: invalid tile count')
    if sections.get('REGM') and len(sections['REGM']) != width * height * 2:
        raise ValueError(f'{path}: invalid region-map size')
    for tag in ('SGLD', 'SLBR', 'SOIL'):
        if tag in sections and len(sections[tag]) != 32:
            raise ValueError(f'{path}: invalid {tag} resource-bank size')
    for tag in ('OWNR', 'SIDE', 'AIPL'):
        if tag in sections and len(sections[tag]) != 16:
            raise ValueError(f'{path}: invalid {tag} player-slot size')
    if len(sections.get('UNIT', b'')) % 8:
        raise ValueError(f'{path}: incomplete unit record')
    return sections, width, height

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--data-dir', type=Path, default=ROOT / 'Warcraft II Remastered/x86/Data')
    args = parser.parse_args()
    root = args.data_dir.resolve()
    output = ROOT / 'analysis'
    output.mkdir(exist_ok=True)
    maps, errors = [], []
    for path in sorted(root.rglob('*.pud')):
        try:
            sections, width, height = read_pud(path)
            era_data = sections.get('ERAX', sections.get('ERA ', b'\0\0'))
            era = struct.unpack_from('<H', era_data)[0]
            units = list(struct.iter_unpack('<HHBBH', sections.get('UNIT', b'')))
            maps.append(dict(path=path.relative_to(root).as_posix(), width=width, height=height,
                era=era, description=sections.get('DESC', b'').split(b'\0')[0].decode('cp1252', errors='replace'),
                sections={k: len(v) for k, v in sections.items()}, units=len(units),
                unit_types=dict(collections.Counter(str(u[2]) for u in units)),
                sha256=hashlib.sha256(path.read_bytes()).hexdigest()))
        except (ValueError, struct.error, UnicodeError) as exc:
            errors.append(str(exc))
    atlases = []
    for path in sorted((root / 'Art/hd').rglob('*.json')):
        obj = json.loads(path.read_text(encoding='utf-8-sig'))
        if 'frames' in obj:
            atlases.append(dict(path=path.relative_to(root).as_posix(), frames=len(obj['frames']),
                               texture_exists=path.with_suffix('.png').is_file()))
    report = dict(data_dir=str(root), maps=maps, errors=errors, atlases=atlases)
    (output / 'assets.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    # Read PE header locally; no external format claims or hardcoded Warcraft I addresses.
    import pefile
    exe = root.parent / 'Warcraft II.exe'
    pe = pefile.PE(str(exe))
    binary = dict(path=str(exe), sha256=hashlib.sha256(exe.read_bytes()).hexdigest(),
        machine=hex(pe.FILE_HEADER.Machine), image_base=hex(pe.OPTIONAL_HEADER.ImageBase),
        entry_point=hex(pe.OPTIONAL_HEADER.ImageBase + pe.OPTIONAL_HEADER.AddressOfEntryPoint),
        sections=[dict(name=s.Name.rstrip(b'\0').decode(), rva=hex(s.VirtualAddress), size=s.Misc_VirtualSize) for s in pe.sections])
    (output / 'binary.json').write_text(json.dumps(binary, indent=2), encoding='utf-8')
    print(f'{len(maps)} maps validated, {len(atlases)} atlases indexed, {len(errors)} errors')
    print(json.dumps(binary, indent=2))
    if errors:
        print('\n'.join(errors))
        raise SystemExit(1)

if __name__ == '__main__':
    main()
