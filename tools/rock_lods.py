"""Reconstruct closed stone shells. Run blender -b --python tools/rock_lods.py."""
from pathlib import Path
import bpy
import bmesh
from mathutils import Vector
from mathutils.kdtree import KDTree

folder = Path.cwd() / 'art/pass'
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(folder / 'boulder_01.gltf'))
source = next(obj for obj in bpy.context.scene.objects if obj.type == 'MESH')
# The scan has gaps and duplicated edges. Sample its radial profile on
# watertight topology so neither the silhouettes nor the shadows have holes.
points = list(dict.fromkeys(tuple(source.matrix_world @ v.co) for v in source.data.vertices))
center = sum((Vector(v) for v in source.bound_box), Vector()) / 8
center = source.matrix_world @ center
directions = KDTree(len(points))
radii = []
for i, point in enumerate(points):
    offset = Vector(point) - center
    radii.append(offset.length)
    directions.insert(offset.normalized(), i)
directions.balance()

for name, level in [('crag', 5), ('ridge', 4), ('stone', 2)]:
    geo = bmesh.new()
    bmesh.ops.create_icosphere(geo, subdivisions=level, radius=1)
    for vertex in geo.verts:
        ray = vertex.co.normalized()
        samples = sorted(radii[i] for _, i, _ in directions.find_n(ray, 7))
        vertex.co = center + ray * (sum(samples[2:6]) / 4)
    geo.normal_update()
    mesh = bpy.data.meshes.new(name)
    geo.to_mesh(mesh)
    geo.free()
    rock = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(rock)
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = rock
    rock.select_set(True)
    bpy.ops.object.shade_smooth()
    bpy.ops.export_scene.gltf(filepath=str(folder / (name+'.glb')), use_selection=True,
                              export_format='GLB', export_materials='NONE')
