#!/usr/bin/env python3
"""Verify a template data bundle against the independently pinned delivered manifest."""
import hashlib
import json
from pathlib import Path
import sys
sys.dont_write_bytecode = True
from prepare_template import COMMIT, DATA_TREE, ensure, validate_assets

if len(sys.argv)!=3:
    sys.exit('usage: verify_bundle.py MANIFEST.json TEMPLATE_BUNDLE_ROOT')
try:
    manifest=json.loads(Path(sys.argv[1]).read_text())
    root=Path(sys.argv[2])
    ensure(manifest['commit']==COMMIT and manifest['git_data_tree']==DATA_TREE,'unexpected manifest')
    entries=manifest['files']
    ensure(manifest['data_entries']==383, 'bad data count')
    expected=set()
    for entry in entries:
        path=entry['path']
        ensure(all(x not in ('', '.', '..') for x in path.split('/')),'invalid file name')
        ensure(path not in expected,'duplicate file path')
        expected.add(path)
        data=(root/path).read_bytes()
        ensure(len(data)==entry['bytes'] and hashlib.sha256(data).hexdigest()==entry['sha256'],
               f'hash mismatch {path}')
    actual={p.relative_to(root).as_posix() for p in (root/'data').rglob('*') if p.is_file()}
    ensure(actual=={p for p in expected if p.startswith('data/')}, 'unexpected/missing game data files')
    ensure(validate_assets(root,entries)==manifest['verified_master_records'], 'master record mismatch')
    print(f'PASS exact template bundle: {len(actual)} data files, all hashes and essential reference paths verified')
except (ValueError, KeyError, OSError) as exc:
    sys.exit(f'FAIL {exc}')
