#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Eight RGBA readbacks on host EGL pbuffer; not Android renderer or OMWFX parser."""
import argparse
import json
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from depth_probe import probe, Unavailable
p=argparse.ArgumentParser(description=__doc__);p.add_argument('android_source',type=Path);args=p.parse_args()
try:
    print(json.dumps(probe(args.android_source,Path(__file__).with_name('android_stock_neutral.omwfx')),indent=2))
except (Unavailable,RuntimeError,OSError) as exc:
    skip=isinstance(exc,Unavailable);print(json.dumps({'result':'skip' if skip else 'fail','detail':str(exc)}));sys.exit(77 if skip else 1)
