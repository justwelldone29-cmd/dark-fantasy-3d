"""In the folder with Malenia.fbx run blender -b --factory-startup --disable-autoexec --python /path/to/tools/extract_regalia.py."""

import os

import bpy as b

b.ops.wm.read_factory_settings(use_empty=True)
b.ops.import_scene.fbx(filepath=os.path.abspath("Malenia.fbx"), use_image_search=False)
import numpy as np

b.context.view_layer.update()


def xyz(v):
    return (v.x, v.z, -v.y)


data = {}
for o in b.context.scene.objects:
    if o.type != "MESH":
        continue
    m = o.data
    m.calc_loop_triangles()
    idx = int(o.name.split("_")[0][1:])
    v = np.array([xyz(o.matrix_world @ p.co) for p in m.vertices]) * 100
    norms = np.array([xyz(o.matrix_world.to_3x3() @ n.vector) for n in m.corner_normals])
    norms /= np.maximum(np.linalg.norm(norms, axis=1)[:, None], 1e-8)
    uvs = [np.array([x.uv[:] for x in l.data]) for l in m.uv_layers]
    data.update(
        {
            str(idx) + k: a
            for k, a in dict(
                v=v,
                n=norms,
                uv=uvs,
                ix=np.array([l.vertex_index for l in m.loops]),
                tri=np.array([list(x.loops) for x in m.loop_triangles]),
            ).items()
        }
    )
np.savez("geo.npz", **data)
data = {}
for o in b.context.scene.objects:
    if o.type == "ARMATURE" and len(o.data.bones) > 5:
        for bone in o.data.bones:
            w = xyz(o.matrix_world @ bone.head_local)
            data[bone.name] = np.array(w) * 100
    if o.type == "MESH":
        idx = o.name.split("_")[0][1:]
        w = np.zeros((len(o.data.vertices), len(o.vertex_groups)))
        for v in o.data.vertices:
            for g in v.groups:
                w[v.index, g.group] = g.weight
        names = [g.name for g in o.vertex_groups]
        data[idx + "w"] = w
        data[idx + "g"] = np.array(names)
np.savez("weights.npz", **data)
