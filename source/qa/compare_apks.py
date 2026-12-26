#!/usr/bin/env python3
"""Compare build A/B. Equal unsigned *entry contents* do not imply identical APK bytes or lineage."""
import argparse, hashlib, json, zipfile
from pathlib import Path
from audit_apk import filehash
def snapshot(path):
    with path.open('rb') as f: identity=filehash(f)
    with zipfile.ZipFile(path) as z:
        names=z.namelist()
        if len(set(names)) != len(names): raise ValueError(f'{path.name}: duplicate names')
        entries={}
        for i in z.infolist():
            if i.is_dir(): continue
            with z.open(i) as f: entries[i.filename]=filehash(f)
    return identity,entries
def compare(a,b):
    ah,aa=snapshot(a);bh,bb=snapshot(b)
    return {'a_sha256':ah,'b_sha256':bh,'byte_identical':ah==bh,
            'only_a':sorted(aa.keys()-bb.keys()),'only_b':sorted(bb.keys()-aa.keys()),
            'different_uncompressed_bytes':sorted(n for n in aa.keys() & bb.keys() if aa[n]!=bb[n]),
            'note':'This edit-free comparison includes every ZIP member, including JAR signatures. ZIP metadata, member order and the APK Signing Block may differ even with equal member payloads. Genuine build reproducibility also requires independently clean build logs and provenance.'}
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('a',type=Path);p.add_argument('b',type=Path)
    args=p.parse_args();d=compare(args.a,args.b);print(json.dumps(d,indent=2));raise SystemExit(0 if d['byte_identical'] else 1)
