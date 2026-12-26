#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the variant's exact integrity block in an isolated Gradle project, no Android plugin."""
import argparse
from pathlib import Path
import subprocess
import tempfile
from apply import plan, GRADLE, ACTIVITY, ASSET

p=argparse.ArgumentParser(description=__doc__);p.add_argument('pinned_port',type=Path);p.add_argument('gradle',type=Path);args=p.parse_args()
changes=plan(args.pinned_port)
s=changes[GRADLE].decode()
block=s[s.index('        // OPENMW_STOCK_VARIANT:'):s.index('        def finalWaterVertex =')]
with tempfile.TemporaryDirectory(prefix='openmw-neutral-gate-') as td:
    root=Path(td)
    (root/'settings.gradle').write_text("rootProject.name = 'neutral-gate-test'\n")
    start='''tasks.register('verifyNeutral') {
    doLast {
        def launcherMainActivity = file('src/main/java/ui/activity/MainActivity.kt').getText('UTF-8')
'''
    (root/'build.gradle').write_text(start+block+'    }\n}\n')
    for name in (ACTIVITY,ASSET):
        path=root/name.removeprefix('source/app/');path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(changes[name])
    def run(want, expected):
        cmd=[str(args.gradle.resolve()),'--offline','--no-daemon','--console=plain','--max-workers=1','-g',str(root/'gradle-home'),'verifyNeutral']
        completed=subprocess.run(cmd,cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=90)
        if bool(completed.returncode)==want or expected not in completed.stdout:
            raise RuntimeError(completed.stdout)
        print(('PASS' if want else 'REJECTED AS EXPECTED')+': '+expected,flush=True)
    run(True,'BUILD SUCCESSFUL')
    asset=root/ASSET.removeprefix('source/app/');asset.write_bytes(asset.read_bytes()+b'\n')
    run(False,'Stock neutral shader bytes do not match')
    asset.write_bytes(changes[ASSET])
    unwanted=root/'src/main/assets/android_omwfx/unused.omwfx';unwanted.parent.mkdir();unwanted.write_text('synthetic fixture only\n')
    run(False,'Stock package must be staged without')
    unwanted.unlink()
    extra=root/'src/main/assets/unknown_effect.omwfx';extra.write_text('fixture only')
    run(False,'Unexpected OMWFX file in stock assets')
