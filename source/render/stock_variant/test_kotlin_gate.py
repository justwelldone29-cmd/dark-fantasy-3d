#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Compile/exercise the actual Kotlin digest block on host JVM; not Android Activity compilation."""
import argparse
from pathlib import Path
import subprocess
import tempfile
from apply import plan, ACTIVITY, SHA, NEUTRAL
p=argparse.ArgumentParser(description=__doc__);p.add_argument('pinned_port',type=Path);p.add_argument('gradle_libs',type=Path);args=p.parse_args()
s=plan(args.pinned_port)[ACTIVITY].decode();block=s[s.index('        // Read both deployed files;'):s.index('        val waterVertexText = File(\n')]
libs=args.gradle_libs.resolve();stdlibs=list(libs.glob('kotlin-stdlib-*.jar'))
if len(stdlibs)!=1: raise RuntimeError('Expected exactly one Gradle Kotlin stdlib jar')
with tempfile.TemporaryDirectory(prefix='openmw-neutral-kotlin-') as td:
    root=Path(td)
    code='import java.io.File\nimport java.io.IOException\nconst val OPENMW_STOCK_NEUTRAL_SHA256 = "'+SHA+'"\n'
    code+='fun verify(opticsPrivateTarget: File, opticsUserTarget: File) {\n'+block+'}\n'
    code+='fun main(args: Array<String>) { verify(File(args[0]), File(args[1])); println("PASS") }\n'
    kt=root/'Gate.kt';kt.write_text(code,encoding='utf-8');jar=root/'test.jar';inputs=[root/'private.omwfx',root/'user.omwfx']
    for i in inputs:i.write_bytes(NEUTRAL)
    subprocess.run(['java','-cp',str(libs/'*'),'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler','-no-stdlib','-no-reflect','-classpath',str(stdlibs[0]),'-d',str(jar),str(kt)],check=True,timeout=60)
    invoke=['java','-cp',f'{jar}:{stdlibs[0]}','GateKt',*[str(i) for i in inputs]]
    for at,expected in [(None,True),(0,False),(1,False)]:
        for i in inputs:i.write_bytes(NEUTRAL)
        if at is not None: inputs[at].write_bytes(b'tampered fixture')
        x=subprocess.run(invoke,text=True,capture_output=True,timeout=5)
        if expected: assert x.returncode==0 and 'PASS' in x.stdout,x.stderr
        else: assert x.returncode!=0 and 'Stock neutral shader digest mismatch' in x.stderr,x.stderr
        print('Kotlin runtime digest: '+('PASS' if expected else 'REJECTED '+inputs[at].name))
