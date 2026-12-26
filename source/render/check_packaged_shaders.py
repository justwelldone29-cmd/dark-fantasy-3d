#!/usr/bin/env python3
"""Check that the APK includes the pinned shader text on both producer and consumer sides."""
import argparse
import hashlib
import json
from pathlib import Path
import sys
import zipfile
from depth_probe import glsl

if __name__ == '__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('android_source',type=Path);p.add_argument('apk',type=Path);args=p.parse_args()
    patch=args.android_source / 'source/buildscripts/patches/openmw052/apply-android-opaque-depth.py'
    try:
        stages={name:glsl(patch,name).encode() for name in ('sDepthPackVertex','sDepthPackFragment')}
        with zipfile.ZipFile(args.apk) as z:
            lib=z.read('lib/arm64-v8a/libopenmw.so');decoder=z.read('assets/libopenmw/resources/shaders/lib/core/fragment.h.glsl')
            tests={n:(s in lib) for n,s in stages.items()}
            tests['decode_equation_in_packaged_asset']=b'return vec4(min(dot(packedDepth, vec3(1.0, 1.0 / 255.0, 1.0 / 65025.0)), 1.0));' in decoder
        print(json.dumps({'libopenmw_sha256':hashlib.sha256(lib).hexdigest(),'checks':tests,'scope':'static shader presence; not an installation or visible frame'},indent=2));sys.exit(0 if all(tests.values()) else 1)
    except (OSError,KeyError,RuntimeError,zipfile.BadZipFile) as ex:print(str(ex),file=sys.stderr);sys.exit(1)
