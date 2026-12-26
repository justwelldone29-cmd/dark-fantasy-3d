#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Validate complete .omwfx path set and exact source bytes in stock APK (not a general licensing audit)."""
import argparse
import hashlib
import json
from pathlib import Path
import sys
import zipfile
from apply import MANIFEST, NEUTRAL
p=argparse.ArgumentParser(description=__doc__);p.add_argument('pinned_engine',type=Path);p.add_argument('apk',type=Path);args=p.parse_args()
try:
    expected={MANIFEST['neutral_asset']:NEUTRAL}
    for name in MANIFEST['engine_assets']:
        expected['assets/libopenmw/resources/vfs/shaders/'+name]=(args.pinned_engine/'files/data/shaders'/name).read_bytes()
    with zipfile.ZipFile(args.apk) as z:
        actual=[n for n in z.namelist() if n.lower().endswith('.omwfx')]
        ok=len(actual)==len(set(actual)) and set(actual)==set(expected)
        mismatched=[n for n in expected if n in actual and z.read(n)!=expected[n]]
    report={'scope':'OMWFX package names and exact bytes only', 'expected':{n:hashlib.sha256(b).hexdigest() for n,b in expected.items()},'missing':sorted(set(expected)-set(actual)),'unexpected':sorted(set(actual)-set(expected)),'duplicates':len(actual)!=len(set(actual)),'mismatches':mismatched,'pass':ok and not mismatched}
    print(json.dumps(report,indent=2));sys.exit(0 if report['pass'] else 1)
except (OSError,ValueError,zipfile.BadZipFile) as exc:print(str(exc),file=sys.stderr);sys.exit(1)
