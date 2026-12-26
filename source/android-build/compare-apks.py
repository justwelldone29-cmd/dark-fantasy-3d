#!/usr/bin/env python3
"""Compare two independently produced APKs, distinguishing whole-file and logical entry equality.

Does not execute binaries, normalize signatures, or establish that any APK was built
from source. Compare artifacts with independently recorded build provenance.
"""
import argparse
import hashlib
import json
from pathlib import Path
from zipfile import ZipFile


def digest(stream):
    h = hashlib.sha256()
    for chunk in iter(lambda: stream.read(1024 * 1024), b''):
        h.update(chunk)
    return h.hexdigest()


def describe(path):
    with open(path, 'rb') as f:
        whole = digest(f)
    members = {}
    with ZipFile(path) as archive:
        for record in archive.infolist():
            if record.filename in members:
                raise ValueError(f'{path.name}: repeated ZIP member: {record.filename}')
            with archive.open(record) as f:
                members[record.filename] = digest(f)
    return whole, members


def check(a, b):
    first, left = describe(a)
    second, right = describe(b)
    names = left.keys() & right.keys()
    return {'sha256_a': first, 'sha256_b': second, 'byte_identical': first == second,
            'entry_count_a': len(left), 'entry_count_b': len(right),
            'equal_uncompressed_entries': left == right, 'only_a': sorted(left.keys() - names),
            'only_b': sorted(right.keys() - names),
            'different_uncompressed_entries': {k: [left[k], right[k]] for k in sorted(names)
                                                if left[k] != right[k]},
            'scope': 'Identical ZIP members do not imply identical APK signing blocks, headers, compression, or ordering.'}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('first', type=Path)
    parser.add_argument('second', type=Path)
    parser.add_argument('--out', type=Path)
    args = parser.parse_args()
    result = check(args.first, args.second)
    out = json.dumps(result, indent=2) + '\n'
    if args.out:
        args.out.write_text(out)
    print(out, end='')
    raise SystemExit(0 if result['byte_identical'] else 1)
