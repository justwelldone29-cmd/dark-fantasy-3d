#!/usr/bin/env python3
"""Run the same inventory/parser gate against actual source staging without a ZIP copy."""
import argparse,json,sys,zipfile
from pathlib import Path
import demo1
class DirectoryBundle:
    def __init__(self,path):
        self.p=path;self.items={}
        for p in path.rglob('*'):
            if p.is_file():
                if p.is_symlink():raise ValueError('symlink in staging bundle')
                n=demo1.PREFIX+p.relative_to(path).as_posix()
                i=zipfile.ZipInfo(n);i.file_size=p.stat().st_size;self.items[n]=i
    def infolist(self):return list(self.items.values())
    def getinfo(self,n):return self.items[n]
    def path(self,n):return self.p/(n.filename if isinstance(n,zipfile.ZipInfo) else n)[len(demo1.PREFIX):]
    def open(self,n):return self.path(n).open('rb')
    def read(self,n):return self.path(n).read_bytes()
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('stage',type=Path);p.add_argument('--expected-manifest-sha256',required=True);p.add_argument('--out',type=Path);a=p.parse_args()
    fail=[];unknown=[]
    try:r=demo1.bundle(DirectoryBundle(a.stage),a.expected_manifest_sha256,fail,unknown)
    except (OSError,ValueError,TypeError,KeyError) as e:r={};fail.append(str(e))
    result={'scope':'Static checks over actual source stage; not an assembled APK or game launch','bundle':r,'failures':fail,'unknown':unknown,'pass':not (fail or unknown)}
    text=json.dumps(result,indent=2,sort_keys=True)+'\n'
    if a.out:a.out.write_text(text)
    else:print(text,end='')
    sys.exit(0 if result['pass'] else 1)
