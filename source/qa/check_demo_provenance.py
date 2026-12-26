#!/usr/bin/env python3
"""Compare demo package data against independent pinned template Git objects, original world,
and art receipts. Reads an APK or bundle directory; never extracts/copies game assets.
"""
import argparse,hashlib,json,re,subprocess,sys,zipfile
from pathlib import Path
from demo1 import PREFIX,strict_json,safe_relative,sha_stream,WORLD_SHA256
TEMPLATE_COMMIT='5cfb3cf53db4e744ef7a2f0b37f59e53719f2ad9'
ART_RECEIPT_SHA256='fad184b9d47ba856100cdcbbb1b409f6d9b591b088c8761c1b8554383db4c4fa'
ART_CREDITS_SHA256='27ad3ecc7a5b6b511abaca3ef2ce593868405a841deefa5e73f65fb5a1399eee'
def git(repo,*args):
    return subprocess.check_output(['git','-C',str(repo),*args],stderr=subprocess.PIPE,timeout=30)
def blob_receipt(repo,path):
    b=git(repo,'show',TEMPLATE_COMMIT+':'+path)
    if b.startswith(b'version https://git-lfs.github.com/spec/v1\n'):
        m=re.fullmatch(rb'version https://git-lfs.github.com/spec/v1\noid sha256:([0-9a-f]{64})\nsize (\d+)\n?',b)
        if not m:raise ValueError('unrecognized Git LFS pointer '+path)
        return m.group(1).decode(),int(m.group(2)),'LFS pinned object'
    return hashlib.sha256(b).hexdigest(),len(b),'Git blob'
class Reader:
    def __init__(self,path):
        self.p=path;self.z=zipfile.ZipFile(path) if path.is_file() else None
        if self.z:
            names=[i.filename for i in self.z.infolist() if i.filename.startswith(PREFIX) and not i.is_dir()]
            self.names={n[len(PREFIX):] for n in names}
            if len(names)!=len(self.names):raise ValueError('duplicate packaged demo members')
        else:self.names={p.relative_to(path).as_posix() for p in path.rglob('*') if p.is_file()}
    def close(self):
        if self.z:self.z.close()
    def info(self,n):
        if self.z:
            i=self.z.getinfo(PREFIX+n)
            with self.z.open(i) as f:return sha_stream(f),i.file_size
        p=self.p/n
        with p.open('rb') as f:return sha_stream(f),p.stat().st_size
    def read(self,n):
        return self.z.read(PREFIX+n) if self.z else (self.p/n).read_bytes()
    def __enter__(self):return self
    def __exit__(self,*args):self.close()
def compare(reader,template,art,world):
    names=git(template,'ls-tree','-r','--name-only',TEMPLATE_COMMIT,'game_template/data').decode().splitlines()
    expected={};groups={};source_counts={}
    for n in names:
        key=n[len('game_template/'):]
        if not safe_relative(key):raise ValueError('unsafe pinned source filename')
        h,size,source=blob_receipt(template,n);expected[key]=(h,size);groups[key]='template'
        source_counts[source]=source_counts.get(source,0)+1
    # Deliberate compatibility alias for texture referenced by original template.
    alias='data/textures/hu_male.dds';origin='data/textures/BasicPlayer.dds'
    expected[alias]=expected[origin];groups[alias]='template alias'
    settings=blob_receipt(template,'settings.cfg');expected['settings.cfg']=settings[:2];groups['settings.cfg']='template'
    for old,new in (('LICENSE','LICENSE.template.txt'),('AUTHORS.md','AUTHORS.template.txt')):
        h,n,_=blob_receipt(template,old);expected[new]=(h,n);groups[new]='template credit'
    artdata=art/'FANTASY_ASSETS.json';raw=artdata.read_bytes();art_hash=hashlib.sha256(raw).hexdigest()
    credits=art/'FANTASY_ASSETS.txt';credits_hash=hashlib.sha256(credits.read_bytes()).hexdigest()
    if art_hash!=ART_RECEIPT_SHA256 or credits_hash!=ART_CREDITS_SHA256:raise ValueError('art receipts differ from independently observed final manifests')
    artmanifest=strict_json(raw)
    for row in artmanifest['assets']:
        path='data/'+row['path']
        if not safe_relative(path) or path in expected:raise ValueError('art source path collision: '+path)
        expected[path]=(row['sha256'],row['bytes']);groups[path]='art'
        local=art/row['path']
        with local.open('rb') as f:
            if (sha_stream(f),local.stat().st_size)!=expected[path]:raise ValueError('art source receipt mismatch '+path)
    expected['data/FANTASY_ASSETS.json']=(art_hash,len(raw));groups['data/FANTASY_ASSETS.json']='art credit'
    expected['data/FANTASY_ASSETS.txt']=(credits_hash,credits.stat().st_size);groups['data/FANTASY_ASSETS.txt']='art credit'
    with world.open('rb') as f:world_hash=sha_stream(f)
    if world_hash!=WORLD_SHA256:raise ValueError('world plugin source differs from final pinned receipt')
    expected['data/Frostpine.omwaddon']=(world_hash,world.stat().st_size);groups['data/Frostpine.omwaddon']='world'
    report={'source_commit':TEMPLATE_COMMIT,'template_receipts':source_counts,'expected':len(expected),'counts':{},'missing':[],'different':[],'extra_data_paths':sorted(n for n in reader.names if n.startswith('data/') and n not in expected)}
    license=strict_json(reader.read('licenses.json'))
    rows={r['path']:r for r in license['files']}
    licenses=[]
    for n,(h,size) in sorted(expected.items()):
        group=groups[n];report['counts'].setdefault(group,{'expected':0,'matched':0});report['counts'][group]['expected']+=1
        if n not in reader.names:report['missing'].append(n);continue
        if reader.info(n)!=(h,size):report['different'].append(n);continue
        report['counts'][group]['matched']+=1
        if n.startswith('data/') and n.endswith(('.xml','.layout','.skin','.font','.resource')):
            row=rows.get(n,{})
            if 'gui/' in n.lower() and row.get('license') not in ('GPL-3.0-only','GPL-3.0-or-later'):licenses.append(n)
        if n.startswith('data/') and 'pelagiad' in n.lower():
            licenses.append(n) # upstream AUTHORS identifies special font; review separately.
    report['requires_license_review']=licenses
    report['pass']=not any(report[k] for k in ('missing','different','extra_data_paths','requires_license_review'))
    report['scope']='Byte comparison with public-domain source commit/LFS OIDs, verified art receipts and original world source. Credits and license rows reviewed; no game execution or rights claim beyond documented provenance.'
    return report
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('bundle_or_apk',type=Path);p.add_argument('template_git',type=Path);p.add_argument('art_data',type=Path);p.add_argument('world',type=Path);p.add_argument('--out',type=Path);a=p.parse_args()
    try:
        with Reader(a.bundle_or_apk) as r:d=compare(r,a.template_git,a.art_data,a.world)
    except (ValueError,OSError,KeyError,subprocess.SubprocessError,zipfile.BadZipFile) as e:d={'pass':False,'error':str(e)}
    out=json.dumps(d,indent=2,sort_keys=True)+'\n'
    if a.out:a.out.write_text(out)
    else:print(out,end='')
    sys.exit(0 if d['pass'] else 1)
