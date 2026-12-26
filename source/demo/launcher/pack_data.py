#!/usr/bin/env python3
"""Build standalone demo assets from pinned public-domain template + original generated sources, never an APK."""
import argparse, hashlib, json, shutil
from pathlib import Path
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--stage',type=Path,required=True)
p.add_argument('--template-data',type=Path,required=True)
p.add_argument('--template-manifest',type=Path,required=True)
p.add_argument('--settings',type=Path,required=True)
p.add_argument('--template-license',type=Path,required=True)
p.add_argument('--template-authors',type=Path,required=True)
p.add_argument('--world-license',type=Path,required=True)
p.add_argument('--world',type=Path,required=True)
p.add_argument('--art-data',type=Path,required=True)
p.add_argument('--art-license',type=Path,required=True)
p.add_argument('--art-source',required=True)
p.add_argument('--world-source',required=True)
a=p.parse_args()
root=a.stage/'source/app/src/main/assets/demo_world';assert not root.exists(),('Refusing to overwrite',root)
for d in [a.template_data,a.art_data]: assert d.is_dir()
for f in [a.settings,a.template_license,a.template_authors,a.world_license,a.art_license,a.world]: assert f.is_file() and f.stat().st_size>0
assert a.world.name=='Frostpine.omwaddon'
def sha(f): return hashlib.sha256(f.read_bytes()).hexdigest()
assert sha(a.world)=='14e117e571f1002b9769784dd5dbc948f7ded4bd0e4e104a67e51325e593e378'
assert sha(a.template_data/'template.omwgame')=='376ed9ee516e26f05a95aae247eaaff49b5f1e51b8bbd0c334994c22ecb29116'
template=json.loads(a.template_manifest.read_text())
assert template['schema']==1 and template['commit']=='5cfb3cf53db4e744ef7a2f0b37f59e53719f2ad9'
parent=a.template_data.parent
for row in template['files']:
    src=parent/row['path']
    assert src.is_relative_to(parent) and src.stat().st_size==row['bytes'] and sha(src)==row['sha256']
listed={r['path'][5:] for r in template['files'] if r['path'].startswith('data/')}
assert listed=={f.relative_to(a.template_data).as_posix() for f in a.template_data.rglob('*') if f.is_file()}
art=json.loads((a.art_data/'FANTASY_ASSETS.json').read_text())
for row in art['assets']:
    f=a.art_data/row['path']
    assert f.is_relative_to(a.art_data) and f.stat().st_size==row['bytes'] and sha(f)==row['sha256']

template_src='https://gitlab.com/OpenMW/example-suite/-/tree/5cfb3cf53db4e744ef7a2f0b37f59e53719f2ad9/game_template'
rows=[]
def stage_file(src,rel,license,origin):
    assert src.is_file() and not src.is_symlink() and src.stat().st_size>0, str(src)
    if src.stat().st_size < 1024: assert not src.read_bytes().startswith(b'version https://git-lfs.github.com/spec/v1'), ('LFS pointer',src)
    path=root/rel
    assert path.is_relative_to(root) and not path.exists(), ('overlap',rel)
    path.parent.mkdir(parents=True,exist_ok=True)
    shutil.copyfile(src,path);digest=hashlib.sha256(path.read_bytes()).hexdigest()
    rows.append({'path':rel.as_posix(),'license':license,'source':origin,'sha256':digest})
def tree(src,license,origin):
    for f in sorted(src.rglob('*')):
        if f.is_file(): stage_file(f,Path('data')/f.relative_to(src),license,origin)
tree(a.template_data,'Public-Domain',template_src)
stage_file(a.settings,Path('settings.cfg'),'Public-Domain',template_src)
stage_file(a.template_license,Path('LICENSE.template.txt'),'Public-Domain',template_src)
stage_file(a.template_authors,Path('AUTHORS.template.txt'),'Public-Domain',template_src)
stage_file(a.world,Path('data/Frostpine.omwaddon'),'CC0-1.0',a.world_source)
stage_file(a.world_license,Path('LICENSE.frostpine-world.txt'),'CC0-1.0',a.world_source)
tree(a.art_data,'CC0-1.0',a.art_source)
stage_file(a.art_license,Path('LICENSE.frostpine-art.txt'),'CC0-1.0',a.art_source)
assert (root/'data/template.omwgame').stat().st_size==150647
r={'schema':1,'files':sorted(rows,key=lambda x:x['path'])}
(root/'licenses.json').write_text(json.dumps(r,sort_keys=True,indent=2)+'\n')
files=[]
for f in sorted(root.rglob('*')):
    if f.is_file(): files.append({'path':f.relative_to(root).as_posix(),'size':f.stat().st_size,'sha256':hashlib.sha256(f.read_bytes()).hexdigest()})
m={'schema':1,'content':['template.omwgame','Frostpine.omwaddon'],'start':'Frostpine Village','files':files}
out=root/'manifest.json';out.write_text(json.dumps(m,sort_keys=True,indent=2)+'\n')
print(f'Demo manifest {len(files)} members, {sum(x["size"] for x in files)} bytes\n{hashlib.sha256(out.read_bytes()).hexdigest()}  {out}')
