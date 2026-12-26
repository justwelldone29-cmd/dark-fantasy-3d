#!/usr/bin/env python3
"""Read-only inventory of one's own classic TES IV Data. This does not certify playability."""
import argparse
import json
from pathlib import Path
import struct
import sys


def named(root, wanted):
    found = [p for p in root.iterdir() if p.name.casefold() == wanted.casefold()]
    if len(found) > 1:
        raise ValueError(f'case collision for {wanted}')
    return found[0] if found else None


def inventory(folder):
    folder = Path(folder)
    if not folder.is_dir():
        raise ValueError('select a classic TES IV installation folder or its Data folder')
    data = named(folder, 'Data') if folder.name.casefold() != 'data' else folder
    if not data or not data.is_dir():
        raise ValueError('classic Data directory not found')
    master = named(data, 'Oblivion.esm')
    if not master or not master.is_file():
        raise ValueError('Oblivion.esm not found in Data')
    with master.open('rb') as f:
        h = f.read(38)
    if len(h) != 38 or h[:4] != b'TES4' or h[20:26] != b'HEDR\x0c\x00':
        raise ValueError('not a classic TES4 20-byte record header with HEDR')
    version, records, next_id = struct.unpack_from('<III', h, 26)
    if version not in (0x3f4ccccd, 0x3f800000):
        raise ValueError('unexpected classic TES4 HEDR version')
    bsa = []
    for p in sorted(data.iterdir(), key=lambda x: x.name.casefold()):
        if p.suffix.casefold() == '.bsa' and p.is_file():
            with p.open('rb') as f:
                h = f.read(36)
            bsa.append({'file': p.name, 'classic_header_signature': len(h) == 36 and h[:8] == b'BSA\0\x67\0\0\0'})
    loose = []
    for directory in ('Meshes', 'Textures'):
        p = named(data, directory)
        if p and p.is_dir():
            loose.append(p.name)
    return {'scope': 'Header signatures and names only; not a validity, ownership, or compatibility test.',
            'master': master.name, 'hedr_version': '0.8' if version == 0x3f4ccccd else '1.0', 'declared_records': records,
            'next_object_id': next_id, 'archives': bsa, 'loose_directories': loose}


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('folder', type=Path)
    try:
        print(json.dumps(inventory(p.parse_args().folder), ensure_ascii=False, indent=2))
    except (ValueError, OSError) as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)
