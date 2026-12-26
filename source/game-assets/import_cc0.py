#!/usr/bin/env python3
"""Run with Blender 4.3: import actual glTF models, decimate one rock and preserve fern geometry/UVs."""
import bpy, pathlib, sys, json
from mathutils import Vector
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent));from meshgen import Mesh
args=sys.argv[sys.argv.index('--')+1:];root=pathlib.Path(args[0]);d=root/'data/meshes/fantasy'
records=[]
def reset():
 bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
def load(n,prefix,ratio,width,mat,name):
 reset();bpy.ops.import_scene.gltf(filepath=str(root/'download'/n/(n+'.gltf')))
 objects=[o for o in bpy.context.scene.objects if o.type=='MESH'];print('sourced nodes',[(o.name,len(o.data.polygons)) for o in objects],flush=True)
 matches=[o for o in objects if o.name.startswith(prefix)]
 if len(matches)!=1:raise RuntimeError('source object selection mismatch: '+prefix)
 obj=matches[0];bpy.context.view_layer.objects.active=obj
 if ratio<1:
  mod=obj.modifiers.new(name='mobile decimate',type='DECIMATE');mod.ratio=ratio;bpy.ops.object.modifier_apply(modifier=mod.name)
 mesh=obj.data;mesh.calc_loop_triangles();uv=mesh.uv_layers.active
 if uv is None:raise RuntimeError('missing source UV layer')
 positions=[obj.matrix_world@v.co for v in mesh.vertices];lo=[min(v[i] for v in positions) for i in range(3)];hi=[max(v[i] for v in positions) for i in range(3)];factor=width/max(hi[0]-lo[0],hi[1]-lo[1]);center=Vector(((lo[0]+hi[0])/2,(lo[1]+hi[1])/2,lo[2]));normal_mat=obj.matrix_world.to_3x3().inverted_safe().transposed();m=Mesh()
 for tri in mesh.loop_triangles:
  pos=[tuple((positions[i]-center)*factor) for i in tri.vertices];coords=[tuple(uv.data[j].uv) for j in tri.loops];norms=[tuple((normal_mat@mesh.corner_normals[j].vector).normalized()) for j in tri.loops]
  m.tri(mat,pos,coords,norms)
 data=m.to_dae(d/(name+'.dae'));data.update(source=n,source_node=obj.name,decimation_ratio=ratio);records.append(data);print(data,flush=True)
load('rock_moss_set_02','rock_moss_set_02_rock08',.23,96,'rock','moss_rock_01')
load('rock_moss_set_02','rock_moss_set_02_rock09',.22,108,'rock','moss_rock_02')
load('fern_02','fern_02_a',1,55,'fern','fern_01')
(root/'geometry_sourced.json').write_text(json.dumps(records,indent=2)+'\n')
