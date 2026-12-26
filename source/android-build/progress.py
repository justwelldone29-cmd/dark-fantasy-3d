#!/usr/bin/env python3
"""Read only immutable build-stamp facts; percentages of nested make targets aren't engine progress."""
from pathlib import Path
import argparse,json,shutil

def inspect(root: Path):
    root=root.resolve(); src=root/'tree/source'; bs=src/'buildscripts'; cfg=bs/'build/arm64'; apk=src/'app/build/outputs/apk/mainline/debug'
    finished=sorted(p.name.removesuffix('-done') for p in cfg.glob('*-prefix/src/*-stamp/*-done') if p.is_file())
    runner_dir=cfg/'openmw-prefix/src/openmw-build'; jni=src/'app/src/main/jniLibs/arm64-v8a/libopenmw.so'
    # Distinguish zero-length output, partially linked library and package; these are existence checks only.
    candidates=[p for p in (runner_dir/'libopenmw.so',jni) if p.is_file()]
    current=[]
    for stampdir in cfg.glob('*-prefix/src/*-stamp'):
        name=stampdir.name.removesuffix('-stamp'); stages = ['mkdir','download','update','patch','configure','build','install','done']
        last=next((x for x in reversed(stages) if (stampdir/(name+'-'+x)).is_file()),None)
        if last and last!='done': current.append({'target':name,'last_completed_step':last})
    usage=shutil.disk_usage(root)
    # Only OpenMW source subtrees count as engine objects. Nested CMake compiler
    # probes and fetched SQLite/Recast/yaml objects must not inflate this number.
    code_dirs=[runner_dir/'apps/openmw',runner_dir/'components']
    return {'completed_external_targets':finished,'incomplete_targets':sorted(current,key=lambda x:x['target']),
            'openmw_native_objects_visible':sum(1 for d in code_dirs for _ in d.rglob('*.o')),
            'osg_objects_visible':sum(1 for _ in (cfg/'osg-prefix/src/osg-build/src').rglob('*.o')),
            'libopenmw_outputs':[{'location':p.relative_to(root).as_posix(),'bytes':p.stat().st_size} for p in candidates],
            'apk_outputs':[{'name':p.name,'bytes':p.stat().st_size} for p in sorted(apk.glob('*.apk')) if p.is_file()],
            'free_gib':round(usage.free/2**30,2),'notes':'No assertions about signing, installability or compatible content. Inspect build/test logs.'}
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__); p.add_argument('build_dir', type=Path); args=p.parse_args()
    if not (args.build_dir/'tree/source/buildscripts').is_dir(): p.error('not a prepared build directory')
    print(json.dumps(inspect(args.build_dir),indent=2))
