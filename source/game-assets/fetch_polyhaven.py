#!/usr/bin/env python3
"""Fetch only chosen Poly Haven CC0 assets, verify API-declared size and MD5, record SHA-256."""
import argparse, concurrent.futures, hashlib, json, pathlib, subprocess
p=argparse.ArgumentParser();p.add_argument('workspace',type=pathlib.Path);args=p.parse_args();root=args.workspace
meta=root/'meta';cache=root/'download';meta.mkdir(parents=True,exist_ok=True);cache.mkdir(parents=True,exist_ok=True)
materials='aerial_grass_rock forrest_ground_01 pine_bark mossy_stone_wall wooden_rough_planks grassy_cobblestone'.split();models='rock_moss_set_02 fern_02'.split()
def get_json(n):
 info=meta/(n+'-info.json')
 if not info.exists() or not info.stat().st_size:
  info.write_bytes(subprocess.check_output(['curl','-fsSL','--max-time','45','https://api.polyhaven.com/info/'+n]))
 f=meta/(n+'.json')
 if not f.exists() or not f.stat().st_size:
  f.write_bytes(subprocess.check_output(['curl','-fsSL','--max-time','45','https://api.polyhaven.com/files/'+n]))
 return n,json.loads(f.read_text())
with concurrent.futures.ThreadPoolExecutor(5) as pool: entries=dict(pool.map(get_json,materials+models))
tasks=[]
for n in materials:
 info=entries[n]['Diffuse']['1k']['jpg'];tasks.append((n,f'{n}_diff_1k.jpg',info))
for n in models:
 info=entries[n]['gltf']['1k']['gltf'];tasks.append((n,n+'.gltf',info));tasks += [(n,k,v) for k,v in info['include'].items()]
 if n=='fern_02':tasks.append((n,'textures/fern_02_alpha_1k.png',entries[n]['Alpha']['1k']['png']))
def fetch(task):
 n,name,info=task; dest=cache/n/name;dest.parent.mkdir(parents=True,exist_ok=True)
 if info['size']>10*1024*1024: raise RuntimeError('oversize '+name)
 def valid():
  return dest.is_file() and dest.stat().st_size==info['size'] and hashlib.md5(dest.read_bytes()).hexdigest()==info['md5']
 if not valid():
  cmd=['curl','-fsSL','--retry','2','--max-time','60','-o',str(dest),info['url']];subprocess.run(cmd,check=True)
 if not valid():raise RuntimeError('source checksum mismatch '+str(dest))
 print(n,name,dest.stat().st_size,'PASS',flush=True)
 return dict(asset=n,path=name,url=info['url'],source_md5=info['md5'],sha256=hashlib.sha256(dest.read_bytes()).hexdigest(),bytes=dest.stat().st_size,license='CC0',asset_page='https://polyhaven.com/a/'+n,license_page='https://polyhaven.com/en/license')
with concurrent.futures.ThreadPoolExecutor(6) as pool: records=list(pool.map(fetch,tasks))
pinned=pathlib.Path(__file__).with_name('FANTASY_ASSETS.json')
if pinned.is_file():
 expected={(r['asset'],r['path']):r['sha256'] for r in json.loads(pinned.read_text())['download_provenance']}
 actual={(r['asset'],r['path']):r['sha256'] for r in records}
 if expected!=actual:raise RuntimeError('downloaded source bytes differ from committed asset manifest: review provenance before updating')
(root/'source_manifest.json').write_text(json.dumps(records,indent=2)+'\n')
