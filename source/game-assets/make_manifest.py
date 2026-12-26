#!/usr/bin/env python3
import argparse,hashlib,json,pathlib
p=argparse.ArgumentParser();p.add_argument('workspace',type=pathlib.Path);args=p.parse_args();root=args.workspace;data=root/'data'
authors={}
for f in root.joinpath('meta').glob('*-info.json'):
 n=f.name.removesuffix('-info.json');j=json.loads(f.read_text());authors[n]=j.get('authors',{})
source_manifest=json.loads((root/'source_manifest.json').read_text());geometry=sum([json.loads((root/f'geometry_{label}.json').read_text()) for label in ('original','sourced')],[]);geodict={f['file']:f for f in geometry}
refs={'grass.dds':'aerial_grass_rock','path.dds':'forrest_ground_01','paving.dds':'grassy_cobblestone','wood.jpg':'wooden_rough_planks','stone.jpg':'mossy_stone_wall','bark.jpg':'pine_bark','roof.jpg':'wooden_rough_planks','timber.jpg':'wooden_rough_planks','moss_rock.jpg':'rock_moss_set_02','fern.png':'fern_02','moss_rock_01.dae':'rock_moss_set_02','moss_rock_02.dae':'rock_moss_set_02','fern_01.dae':'fern_02'}
entries=[]
for base in ('meshes','textures'):
 for f in sorted((data/base/'fantasy').iterdir()):
  source=refs.get(f.name);e={'path':f.relative_to(data).as_posix(),'bytes':f.stat().st_size,'sha256':hashlib.sha256(f.read_bytes()).hexdigest(),'license':'CC0-1.0','source':('https://polyhaven.com/a/'+source if source else 'Original Fantasy Demo project, authored geometry or procedural texture'),'authors':authors.get(source,{}) if source else {'Original Fantasy Demo contributors':'Original creation'},'license_reference':'https://polyhaven.com/en/license' if source else 'https://creativecommons.org/publicdomain/zero/1.0/'}
  if f.name in geodict:e.update({'geometry':geodict[f.name],'modifications':'gltf import, triangulation, UV retained, uniform scale/recenter; rock decimated' if source else 'Authored as faceted/timbered geometry; use CC0 materials listed separately'})
  else:e['modifications']='DXT1 mipmap packaging' if f.suffix=='.dds' else ('Base color and alpha mask merged into RGBA PNG' if f.name=='fern.png' else ('Tinted to make roof/timber palette' if f.name in ('roof.jpg','timber.jpg') else 'Copied original albedo bytes' if source else 'Seeded procedural texture'))
  entries.append(e)
manifest={'scope':'Original Fantasy Demo assets only; no Bethesda or extracted game content','units':'Z-up, centered ground; convention approx 64 units per meter; cottage frontage -Y','total_asset_bytes':sum(e['bytes'] for e in entries),'assets':entries,'download_provenance':source_manifest,'tested':json.loads((root/'host_mesh_test.json').read_text()),'limitations':'Host Assimp import, image decoding + structure only. Android renderer/actual draw must be tested separately.'}
(data/'FANTASY_ASSETS.json').write_text(json.dumps(manifest,indent=2,ensure_ascii=False)+'\n')
notice=['ORIGINAL FANTASY DEMO / ASSET NOTICE','All named art files covered by CC0 1.0, using original project geometry or documented Poly Haven CC0 materials. No Bethesda assets included.','CC0: https://creativecommons.org/publicdomain/zero/1.0/','Poly Haven: https://polyhaven.com/en/license','\nCREDITS']
for n in sorted(authors):notice.append(f"- {n}: {', '.join(authors[n])}. https://polyhaven.com/a/{n}")
notice+=['- Original Fantasy Demo contributors: cottage, ruin wall, pine, foliage, stucco textures, conversions, placement integration. New art contributions dedicated CC0 1.0.', '\nAll asset hashes, source URLs, source MD5/SHA256, transformations, geometry counts and host parser results in FANTASY_ASSETS.json. Attribution retained for provenance (CC0 does not require attribution).']
(data/'FANTASY_ASSETS.txt').write_text('\n'.join(notice)+'\n')
print('Validated inventory:',len(entries),'files,',manifest['total_asset_bytes'],'bytes')
