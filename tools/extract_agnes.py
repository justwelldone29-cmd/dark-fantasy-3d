"""Run from the extracted archive with blender -b --factory-startup --disable-autoexec --python /path/to/tools/extract_agnes.py."""

import glob
import json
import os

import bpy as b
import numpy as np

b.ops.wm.read_factory_settings(use_empty=True)
b.ops.import_scene.fbx(filepath=os.path.abspath(glob.glob("source/*fbx")[0]), use_anim=False)
out = {}


def arr(p):
    return [p[0], p[2], -p[1]]


for o in b.context.scene.objects:
    if o.type == "ARMATURE":
        joints = {
            bone.name: (
                bone.parent.name if bone.parent else None,
                arr(o.matrix_world @ bone.head_local),
            )
            for bone in o.data.bones
        }
        json.dump(joints, open("bones.json", "w"))
    if o.type != "MESH":
        continue
    mesh = o.data
    mesh.calc_loop_triangles()
    tag = o.name[-1]
    v = np.array([arr(o.matrix_world @ p.co) for p in mesh.vertices])
    nn = np.array([arr(o.matrix_world.to_3x3() @ n.vector) for n in mesh.corner_normals])
    nn /= np.maximum(np.linalg.norm(nn, axis=1)[:, None], 1e-8)
    tri = np.array([list(x.loops) for x in mesh.loop_triangles])
    idx = np.array([x.vertex_index for x in mesh.loops])
    w = np.zeros((len(v), len(o.vertex_groups)))
    for p in mesh.vertices:
        for g in p.groups:
            w[p.index, g.group] = g.weight
    out[tag + "uv"] = np.array([x.uv[:] for x in mesh.uv_layers[0].data])
    out.update(
        {
            tag + "v": v,
            tag + "N": nn,
            tag + "idx": idx,
            tag + "tri": tri,
            tag + "w": w,
            tag + "names": np.array([g.name for g in o.vertex_groups]),
        }
    )
np.savez_compressed("asset.npz", **out)
