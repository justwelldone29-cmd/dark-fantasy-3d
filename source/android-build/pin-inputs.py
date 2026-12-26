#!/usr/bin/env python3
"""Pin existing URL downloads of the known 0.52 tag in a generated CMake superbuild, including URLs commented out by the port. No package is downloaded here."""
import argparse,hashlib,json,re
from pathlib import Path

def patch(text, lock):
    seen=set()
    def rep(m):
        name,body=m.group(1),m.group(2)
        if name not in lock: return m.group()
        digest=lock[name]['sha256']; assert re.fullmatch('[a-f0-9]{64}',digest)
        if len(re.findall(r'^[ \t]*DOWNLOAD_DIR[ \t]+',body,flags=re.MULTILINE))!=1: raise ValueError(f'{name}: unexpected upstream layout')
        body=re.sub(r'^[ \t]*#?[ \t]*URL_HASH[^\n]*\n', '', body, flags=re.MULTILINE)
        body=re.sub(r'^[ \t]*DOWNLOAD_DIR[ \t]+', f'        URL_HASH SHA256={digest}\n        DOWNLOAD_DIR ',body,count=1,flags=re.MULTILINE)
        seen.add(name); return f'ExternalProject_Add({name}'+body+'\n)'
    out=re.sub(r'^ExternalProject_Add\(([\w.-]+)(.*?)\n\)',rep,text,flags=re.DOTALL|re.MULTILINE)
    if seen!=set(lock): raise ValueError('unsupported ExternalProject definitions: '+str(sorted(set(lock)-seen)))
    return out

def verify_cache(lock, cache):
    absent=[]
    for name,row in sorted(lock.items()):
        path=cache/row['archive']
        if not path.is_file(): absent.append(row['archive']); continue
        with path.open('rb') as f: got=hashlib.file_digest(f,'sha256').hexdigest()
        if got!=row['sha256']: raise ValueError('mismatched archive: '+name)
    if absent: raise FileNotFoundError('missing archive(s): '+', '.join(absent))

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__); g=p.add_mutually_exclusive_group(required=True); g.add_argument('--patch',type=Path); g.add_argument('--verify-cache',type=Path)
    args=p.parse_args(); lock=json.loads((Path(__file__).with_name('native-inputs.json')).read_text())
    if args.patch: args.patch.write_text(patch(args.patch.read_text(),lock))
    else: verify_cache(lock,args.verify_cache); print(f'{len(lock)} native archive SHA-256 values match.')
