#!/usr/bin/env python3
"""Exercise the actual CLI with two single-file edits that preserve the claimed commit."""
import argparse
import gzip
import io
from pathlib import Path
import subprocess as sp
import sys
import tarfile
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('engine_archive', type=Path)
archive = parser.parse_args().engine_archive
tool = Path(__file__).with_name('verify_baseline.py')
with gzip.open(archive, 'rb') as f:
    clean = bytearray(f.read())
with tarfile.open(fileobj=io.BytesIO(clean), mode='r:') as tf:
    readme = tf.getmember('openmw-0.52.0/README.md')
    # Use an arbitrary tracked byte well inside the file, not tar/PAX metadata.
    offset = readme.offset_data
with tempfile.TemporaryDirectory() as tmp:
    altered = Path(tmp) / 'changed.tar'
    for mode in ('content', 'executable-mode'):
        data = bytearray(clean)
        if mode == 'content':
            data[offset] ^= 1
        else:
            header = readme.offset
            data[header+100:header+108] = b'0000755\0'
            data[header+148:header+156] = b'        '
            ck = sum(data[header:header+512])
            data[header+148:header+156] = ('%06o\0 ' % ck).encode()
        altered.write_bytes(data)
        proc = sp.run([sys.executable, str(tool), '--check-engine-archive', str(altered)],
                      capture_output=True, text=True)
        if proc.returncode == 0 or 'archive tree:' not in proc.stderr:
            sys.exit(f'FAIL negative control {mode}: {proc.returncode} {proc.stderr}')
        print(f'PASS negative control: rejected changed {mode} with unaltered claimed commit')
