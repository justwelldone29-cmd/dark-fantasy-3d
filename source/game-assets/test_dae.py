#!/usr/bin/env python3
"""Independent Assimp COLLADA host importer + XML UV/texture and DDS checks, not Android OSG test."""
import argparse,ctypes as C,ctypes.util,json,math,pathlib,struct,xml.etree.ElementTree as ET
from PIL import Image
U,V=C.c_uint,C.c_void_p
class Vec3(C.Structure):_fields_=[('x',C.c_float),('y',C.c_float),('z',C.c_float)]
class Mesh(C.Structure):
 _fields_=[('primitive',U),('vertices',U),('faces',U),('pos',C.POINTER(Vec3)),('normal',V),('tangent',V),('bitangent',V),('colors',V*8),('uv',V*8),('uv_components',U*8)]
class Scene(C.Structure):_fields_=[('flags',U),('root',V),('mesh_count',U),('meshes',C.POINTER(C.POINTER(Mesh)))]
p=argparse.ArgumentParser();p.add_argument('workspace',type=pathlib.Path);args=p.parse_args();root=args.workspace;data=root/'data';records=[];ns={'c':'http://www.collada.org/2005/11/COLLADASchema'}
lib=C.CDLL(ctypes.util.find_library('assimp'));lib.aiImportFile.restype=C.POINTER(Scene);lib.aiImportFile.argtypes=[C.c_char_p,U];lib.aiGetErrorString.restype=C.c_char_p;lib.aiReleaseImport.argtypes=[C.POINTER(Scene)]
for model in sorted((data/'meshes/fantasy').glob('*.dae')):
 tree=ET.parse(model);images=tree.findall('.//c:library_images/c:image/c:init_from',ns);files=[]
 for img in images:
  assert img.text.startswith('textures/fantasy/') and '..' not in img.text
  f=data/img.text;assert f.is_file();Image.open(f).verify();files.append(img.text)
 expected=sum(int(x.get('count')) for x in tree.findall('.//c:triangles',ns));assert expected>0
 for src in tree.findall('.//c:source/c:float_array',ns):
  vals=[float(s) for s in src.text.split()];assert len(vals)==int(src.get('count')) and all(math.isfinite(v) for v in vals)
 for tri in tree.findall('.//c:triangles',ns):
  values=[int(k) for k in tri.find('c:p',ns).text.split()];n=int(tri.get('count'));assert len(values)==9*n and min(values)>=0 and max(values)<3*n
 scene=lib.aiImportFile(str(model.resolve()).encode(),0)
 assert scene, lib.aiGetErrorString()
 try:
  contents=scene.contents;assert contents.mesh_count>0;meshes=[contents.meshes[i].contents for i in range(contents.mesh_count)];faces=sum(m.faces for m in meshes);assert faces==expected,(model.name,faces,expected)
  assert all(m.pos and m.normal and m.uv[0] and m.uv_components[0]==2 and m.vertices>0 for m in meshes)
  points=[(v.x,v.y,v.z) for m in meshes for v in m.pos[:m.vertices]];dimensions=[max(v[i] for v in points)-min(v[i] for v in points) for i in range(3)];assert all(x>0 for x in dimensions)
  rec={'file':model.name,'triangles':faces,'local_mesh_dimensions':dimensions,'vfs_image_paths_resolved_on_disk':files,'host_assimp_import':'pass'};records.append(rec);print(rec,flush=True)
 finally:lib.aiReleaseImport(scene)
for name in ['grass','path','paving']:
 f=data/'textures/fantasy'/(name+'.dds');b=f.read_bytes();assert b[:4]==b'DDS ' and b[84:88]==b'DXT1';height,width,mips=struct.unpack_from('<II',b,12)[0],struct.unpack_from('<II',b,12)[1],struct.unpack_from('<I',b,28)[0];assert width==height==1024 and mips==11,(name,width,height,mips);im=Image.open(f);im.load();assert im.size==(1024,1024);print(name,'DXT1, 1024x1024,',mips,'mips, decoded')
(root/'host_mesh_test.json').write_text(json.dumps(records,indent=2)+'\n')
