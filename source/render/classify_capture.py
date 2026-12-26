#!/usr/bin/env python3
"""Classify one adb logcat -v threadtime capture, without asserting a visible scene."""
import argparse
import json
from pathlib import Path
import re
import sys

LINE=re.compile(r'^\s*(?:\d{4}-)?\d\d-\d\d\s+\d\d:\d\d:\d\d\.\d+\s+(\d+)\s+\d+\s+[VDIWEF]\s+([^: ]+)\s*:\s?(.*)')
ENV=re.compile(r'\bOPENMW_GLES_VERSION=([^;\s]+);\s*LIBGL_ES=([^;\s]+)')
IDENT=re.compile(r'\bOpenGL (Vendor|Renderer|Version):\s*(.+?)\s*$')
FRAMES=re.compile(r'^frames=([1-9]\d*) fps=(\d+\.\d+) avg=(\d+\.\d+)ms p50=(\d+\.\d+) p95=(\d+\.\d+) p99=(\d+\.\d+) max=(\d+\.\d+)')
FATAL=('failed to create sdl window','failed to create graphicscontext','missing graphicscontext traits for post-processing')

def inspect(lines,package):
    start=re.compile(r'^package='+re.escape(package)+r' debug=(true|false)$')
    pid=debug=None; gl={}; env=None; frames=0; windows=0; stops=set(); flags=set(); launches=0
    for line in lines:
        m=LINE.match(line)
        if not m: continue
        p,tag,msg=m.groups()
        launch=start.match(msg) if tag=='OpenMW-Diag' else None
        if launch:
            # Diagnose the MOST RECENT launch, never borrow observations across sessions.
            pid=p;debug=launch[1]=='true';launches+=1; gl={};env=None;frames=windows=0;stops=set();flags=set()
            continue
        if not pid or p!=pid: continue
        if tag=='OpenMW-Diag':
            v=ENV.search(msg)
            if v: env=list(v.groups())
        if tag=='OpenMW-Perf':
            sample=FRAMES.match(msg)
            if sample and float(sample[2])>0 and float(sample[3])>0:
                windows+=1; frames+=int(sample[1])
        if tag=='libc' and re.search(r'\bfatal signal\s+\d+',msg,re.I): stops.add('native fatal signal')
        if tag=='AndroidRuntime' and 'FATAL EXCEPTION:' in msg: stops.add('uncaught Java exception')
        if tag=='OpenMW-Native' and (msg.startswith('openmw.log:') or msg.startswith('crash.log:')):
            # Release builds can replay stale files from byte zero. Do not mix their
            # data with fresh GL evidence. Debug builds rotate these at GameActivity startup.
            if not debug:
                flags.add('release native-file bridge not trusted for launch-local GL evidence');continue
            # A bridge may be forwarding crash reports; ignore them as GL identities.
            if msg.startswith('crash.log:'): continue
            ident=IDENT.search(msg)
            if ident and ident[2].lower() not in ('(null)','null','unknown','none'):
                gl[ident[1].lower()]=ident[2]
            for pat in FATAL:
                if pat in msg.lower(): stops.add(pat)
            if 'fbo setup failed' in msg.lower(): flags.add('incomplete framebuffer; inspect GPU/effects')
            if re.search(r'(?:shader|program).*?(?:compil\w*|link\w*) .*?fail|failed to (?:compile|link).*?(?:shader|program)',msg,re.I):
                flags.add('shader compiler/linker diagnostic')
    if env and env!=['2','2']: stops.add('launcher GLES values differ from pinned baseline')
    timely=bool(frames and env==['2','2'])
    status='failed' if stops else ('engine_loop_observed' if timely else 'insufficient_evidence')
    return {'status':status,'launches_seen':launches,'selected_pid':pid,'debug':debug,'gles_requested':env,'reported_gl':gl,'perf_windows':windows,'frames_in_windows':frames,'failures':sorted(stops),'flags':sorted(flags),'visible_gameplay':'not_tested','tes4_compatibility':'not_tested'}

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('capture',type=Path);parser.add_argument('--package',default='com.ast.openmw');args=parser.parse_args()
    try:
        with args.capture.open(encoding='utf-8',errors='replace') as f: evidence=inspect(f,args.package)
    except OSError as exc: parser.error(str(exc))
    print(json.dumps(evidence,indent=2,ensure_ascii=False));sys.exit({'engine_loop_observed':0,'failed':1,'insufficient_evidence':2}[evidence['status']])
