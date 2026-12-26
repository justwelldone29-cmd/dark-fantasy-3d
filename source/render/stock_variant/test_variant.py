#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise preflight/negative fixtures with pinned source and generated APK metadata (no Android compile)."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile
from apply import plan, GRADLE, ACTIVITY, ASSET, SHA, LABELS, NEUTRAL, MANIFEST

p=argparse.ArgumentParser(description=__doc__);p.add_argument('pinned_port',type=Path);p.add_argument('pinned_engine',type=Path);args=p.parse_args()
changes=plan(args.pinned_port)
print('Pinned source preflight: %d generated paths'%len(changes))
with tempfile.TemporaryDirectory(prefix='openmw-neutral-unit-') as td:
    root=Path(td)
    for name in changes:
        if name!=ASSET:
            path=root/name;path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes((args.pinned_port/name).read_bytes())
    g=root/GRADLE;original_gradle=g.read_bytes()
    # Missing anchors must reject rather than silently deleting a wider region.
    g.write_bytes(original_gradle.replace(b"def openMwAndroidVersionName = '0.52.0-1'",b"def openMwAndroidVersionName = 'unexpected'"))
    try: plan(root)
    except ValueError: print('Unrecognized anchor: rejected')
    else: raise AssertionError('missing anchor should reject')
    g.write_bytes(original_gradle)
    stale=root/'source/app/src/main/assets/android_omwfx/unused.omwfx';stale.parent.mkdir(parents=True);stale.write_text('fixture only')
    try: plan(root)
    except ValueError: print('Contaminated reference staging: rejected')
    else: raise AssertionError('upstream resource should be rejected')
    stale.unlink()
    subprocess.run([sys.executable,'-B',str(Path(__file__).with_name('apply.py')),str(root),'--apply'],check=True)
    for name,want in changes.items():assert (root/name).read_bytes()==want
    for locale,label in LABELS.items():
        doc=ET.parse(root/f'source/app/src/main/res/{locale}/strings.xml').getroot()
        assert doc.find('string[@name="app_name"]').text=='OpenMW Stock'
        assert doc.find('string-array[@name="pref_shadersDir_entries"]').findall('item')[-1].text==label
    print('7 locale XML files valid; 10 emitted paths byte-identical to preflight')
    assert SHA in (root/GRADLE).read_text() and SHA in (root/ACTIVITY).read_text()
    print('Build and runtime digest constants agree')
    neutral_path=MANIFEST['neutral_asset'];archive=root/'synthetic-omwfx-fixture.apk'
    expected={neutral_path: NEUTRAL}
    for n in MANIFEST['engine_assets']: expected['assets/libopenmw/resources/vfs/shaders/'+n]=(args.pinned_engine/'files/data/shaders'/n).read_bytes()
    for variant,contents,want in [('valid',expected,0),('changed',expected | {neutral_path:b'wrong'},1),('extra',expected | {'assets/elsewhere/android_optics_051.omwfx':b'fixture only'},1),('missing',{k:v for k,v in expected.items() if k!=neutral_path},1)]:
        with zipfile.ZipFile(archive,'w') as z:
            for k,v in contents.items():z.writestr(k,v)
        checked=subprocess.run([sys.executable,'-B',str(Path(__file__).with_name('check_apk.py')),str(args.pinned_engine),str(archive)],capture_output=True,text=True)
        assert checked.returncode==want, checked.stdout+checked.stderr
        print('Synthetic APK '+variant+': '+('accepted' if want==0 else 'rejected'))
