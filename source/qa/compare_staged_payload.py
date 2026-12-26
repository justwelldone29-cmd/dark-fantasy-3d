#!/usr/bin/env python3
"""Compare local staged JNI and generated asset bytes with the actual signed package.
Matching bytes tie an APK to observed staging outputs, not to an independently reproducible build.
"""
import argparse,json,sys,zipfile
from pathlib import Path
from audit_apk import BASELIBS,filehash

def check(apk,stage,checked_engine=None):
    root=stage/'source/app/src/main';jni=root/'jniLibs/arm64-v8a';name='lib/arm64-v8a/'
    receipts={'libopenmw.so':'openmw-052-0001-libopenmw.sha256','libGL.so':'gl4es-0523-libGL.sha256'}
    results={};failed=[]
    with zipfile.ZipFile(apk) as z:
        if len(set(z.namelist()))!=len(z.namelist()):raise ValueError('duplicate names')
        names=set(z.namelist())
        for lib in sorted(BASELIBS):
            staged=jni/lib; packaged=name+lib
            if not staged.is_file() or packaged not in names:
                failed.append('missing '+lib);continue
            with staged.open('rb') as f: a=filehash(f)
            with z.open(packaged) as f: b=filehash(f)
            r={'staged_sha256':a,'packaged_sha256':b,'same_bytes':a==b}
            if a!=b:failed.append('staged to packaged JNI hash differs: '+lib)
            if lib in receipts:
                path=stage/'source/buildscripts'/receipts[lib]
                if path.is_file():
                    expected=path.read_text().split()[0].lower()
                    r['build_receipt_sha256']=expected
                    if a!=expected or b!=expected:failed.append('build receipt mismatch: '+lib)
                else:
                    failed.append('missing build receipt: '+lib)
            results[lib]=r
        if checked_engine:
            with checked_engine.open('rb') as f: sha=filehash(f)
            actual=results.get('libopenmw.so',{}).get('packaged_sha256')
            if actual!=sha:failed.append('APK does not contain checked compiled engine bytes')
            results['independent_checked_engine']={'sha256':sha,'matches_apk':sha==actual}
        assets=root/'assets/libopenmw'
        asset_checks={'matched_count':0,'missing':[],'different':[],'extra_packaged':[]}
        staged_asset_names=set()
        for p in sorted(x for x in assets.rglob('*') if x.is_file()):
            n=p.relative_to(root).as_posix()
            staged_asset_names.add(n)
            if n not in names:asset_checks['missing'].append(n);continue
            with p.open('rb') as f:a=filehash(f)
            with z.open(n) as f:b=filehash(f)
            if a!=b:asset_checks['different'].append(n)
            else:asset_checks['matched_count']+=1
        asset_checks['extra_packaged']=sorted(n for n in names if n.startswith('assets/libopenmw/') and not n.endswith('/') and n not in staged_asset_names)
        if asset_checks['missing'] or asset_checks['different'] or asset_checks['extra_packaged'] or not asset_checks['matched_count']:failed.append('staged engine assets inventory differs from APK')
        with apk.open('rb') as f: apk_sha=filehash(f)
        r={'apk_sha256':apk_sha,'local_jni':results,'engine_assets':asset_checks,'apk_additional_jni':sorted(n for n in names if n.startswith(name) and n.endswith('.so') and n[len(name):] not in BASELIBS),'failures':failed,'exact_payload_match':not failed,'scope':'Same-byte comparison to supplied staged output; any AGP stripping or other transformation would need separate verification. Not independent source build reproducibility or complete dependency provenance.'}
    return r
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('apk',type=Path);p.add_argument('stage',type=Path);p.add_argument('--checked-engine',type=Path);p.add_argument('--out',type=Path);a=p.parse_args()
    try: r=check(a.apk,a.stage,a.checked_engine)
    except (OSError,ValueError,zipfile.BadZipFile,IndexError) as e:r={'exact_payload_match':False,'error':str(e)}
    out=json.dumps(r,indent=2,sort_keys=True)+'\n'
    if a.out:a.out.write_text(out)
    else:print(out,end='')
    sys.exit(0 if r['exact_payload_match'] else 1)
