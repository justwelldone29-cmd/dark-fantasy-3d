"""Add the central 18 by 18 lots to an existing Eastbank Blender file, offline."""
from pathlib import Path
import bpy, math, gzip, json, os, numpy as np
from mathutils import Vector

cache = Path(__file__).resolve().parent / "cache"
sc = bpy.context.scene
out = Path(os.getenv("SNAPSHOT", cache.parent.parent / "Eastbank-360.blend")).resolve()
if out == Path(bpy.data.filepath).resolve():
    raise ValueError("Choose a separate output file")
data = json.loads((cache / "districts.json").read_text())
for ob in list(sc.objects):
    if ob.name.startswith("Beyond the river"):
        bpy.data.objects.remove(ob, do_unlink=True)

def collection(name):
    col = bpy.data.collections.new(name)
    sc.collection.children.link(col)
    return col

sites = collection("09   /   Парк, порт и поезд")
blocks = collection("10   /   Город у реки")
greenery = collection("11   /   Зелень новых кварталов")
cameras = collection("12   /   Облёт города")

def mesh(name, xyz, faces, materials, indices):
    m = bpy.data.meshes.new(name)
    for mat in materials:
        m.materials.append(bpy.data.materials[mat])
    m.vertices.add(len(xyz))
    m.vertices.foreach_set("co", np.asarray(xyz, np.float32).ravel())
    m.loops.add(faces.size)
    m.loops.foreach_set("vertex_index", np.asarray(faces, np.int32).ravel())
    m.polygons.add(len(faces))
    m.polygons.foreach_set("loop_start", np.arange(0, faces.size, 3, np.int32))
    m.polygons.foreach_set("material_index", np.asarray(indices, np.int32).ravel())
    m.update(calc_edges=True)
    return m

def material(color):
    r,g,b,k = color
    if k==4:
        return "Clouded glazing %02d" % ((r+g+b)%8)
    if k==3:
        if b>r+6 or g>r+8:return "Oxidized copper"
        if r>g+18:return "Iron oxide"
        return "Patinated aluminium" if r>=100 else "Weathered steel"
    if k==10:return "Faded ochre" if r>=180 else "Rusted iron"
    if k==1:return "Limestone | rain streaks" if r>173 else "Raw aggregate" if r>100 else "Scorched concrete"
    if k==19:return "Faded ochre" if g<188 else "Fire damaged marble"
    return {0:"Inner walls",2:"Old industrial brick",5:"Old cypress",11:"Mortar and steel",
        14:"After rain • wet concrete",15:"Old moss",20:"Faded terra cotta",21:"Limestone | rain streaks",
        22:"Patinated aluminium",23:"Dark steel",24:"Aggregate | rain streaks"}[k]

with (cache / "districts.bin").open("rb") as stream:
    for name,nv,nf in data["parts"]:
        xyz=np.fromfile(stream,'<f4',nv*3).reshape(-1,3)
        f=np.fromfile(stream,'<u4',nf*3).reshape(-1,3)
        pigment=np.fromfile(stream,'<u4',nf)
        colors,idx=np.unique(pigment,return_inverse=True)
        names=[material(tuple(int(t) for t in col)) for col in colors.view('u1').reshape(-1,4)]
        materials=list(dict.fromkeys(names))
        lookup=np.array([materials.index(n) for n in names],np.int32)
        m=mesh(name,xyz,f,materials,lookup[idx])
        ob=bpy.data.objects.new(name,m)
        (blocks if name.startswith("Квартал") else sites).objects.link(ob)
    assert not stream.read(1)
print("Built",len(blocks.objects),"district meshes",flush=True)

# Reuse simplified original leaf meshes instead of baking camera-facing foliage.
blob=gzip.decompress((cache / "city.gz").read_bytes())
off=4+int.from_bytes(blob[:4],'little')
models=json.loads(blob[4:off])
pieces={}
for name,nv,ni,lo,step,transforms in models:
    start=off
    off+=nv*10+ni*2
    if name.startswith("Volunteer"):
        key=name.split("/")[0].strip()
    elif name.startswith("Hedera 8x8"):
        key=name
    else:
        continue
    xyz=np.frombuffer(blob,'<u2',nv*3,start).reshape(3,-1).T*step+lo
    colors=np.frombuffer(blob,'u1',nv*4,start+nv*6).reshape(4,-1).T
    f=np.frombuffer(blob,'<u2',ni,start+nv*10).reshape(-1,3)
    pieces.setdefault(key,[]).append((xyz,colors,f,1 if "Heartwood" in name else 0))
trees=[]
ivy=[]
for key,parts in pieces.items():
    leaf=key.startswith("Hedera")
    vertices=[];faces=[];indices=[];colors=[]
    off=0
    for v,c,f,k in parts:
        vertices.append(v);faces.append(f.astype(np.int32)+off);off+=len(v)
        indices.append(np.full(len(f),k));colors.append(c)
    xyz=np.concatenate(vertices)
    m=mesh(key+" • 360",xyz,np.concatenate(faces),["Meadow  •  Sap and chlorophyll","Old cypress"],np.concatenate(indices))
    a=m.color_attributes.new(name="Pigment",type='BYTE_COLOR',domain='POINT')
    color=np.concatenate(colors).astype(np.float32)/255
    color[:,3]=1
    a.data.foreach_set("color_srgb",color.ravel())
    if leaf:ivy.append(m)
    else:trees.append((m,float(xyz[:,2].max())))
for n,(kind,x,y,z,w,*extra) in enumerate(data['plants']):
    if kind:
        h,angle=extra
        m=ivy[n%len(ivy)]
        ob=bpy.data.objects.new("Плющ квартала",m)
        ob.scale=(w/8,min(w/8,1),h/8)
    else:
        m,height=trees[n%len(trees)]
        ob=bpy.data.objects.new("Дерево квартала",m)
        ob.scale=(w/height,)*3
        angle=n*2.39996323
    greenery.objects.link(ob)
    ob.rotation_euler.z=angle
    ob.location=(x,y,z)
print("Planted",len(greenery.objects),flush=True)

def view(name,frame,x,y,z,yaw,pitch):
    cam=bpy.data.cameras.new(name)
    cam.lens=21
    cam.clip_end=1600
    obj=bpy.data.objects.new(name,cam)
    cameras.objects.link(obj)
    obj.location=(x,y,z)
    a=math.radians(yaw);b=math.radians(pitch)
    obj.rotation_euler=Vector((math.sin(a)*math.cos(b),math.cos(a)*math.cos(b),math.sin(b))).to_track_quat('-Z','Y').to_euler()
    sc.timeline_markers.new(name, frame=frame).camera=obj

views=data["stops"][3:]+[["Вид с севера",7,290,92,-176,-18]]
for n,(label,*pose) in enumerate(views,4):
    view("%02d   /   %s"%(n,label),1+(n-1)*50,*pose)
sc.frame_end=450
sc.frame_set(1)
sc.name="Истбанк   /   Облёт города"
sc.render.filepath="//Eastbank-360.png"
guide=bpy.data.texts.get("О сцене.txt")
if guide:
    old=guide.as_string()
    guide.clear()
    text=old.replace("Это три неподвижные камеры.","Это девять неподвижных камер.")
    text=text.replace("Лучше всего квартал выглядит с южной стороны, от крыши в сторону башен.", "Центр и соседние кварталы занимают квадрат со стороной 1152 м.")
    text=text.replace("На шкале времени", "151    Панорама\n201    Подвесной мост\n251    Парк\n301    Порт\n351    Эстакада\n401    Вид с севера\n\nНа шкале времени")
    guide.write(text)
    guide.cursor_set(0,character=0)
# Fit the complete project into a single GitHub file while keeping the original HDR range.
def repack(image,width,fmt,file):
    image.scale(width,width*image.size[1]//image.size[0])
    path=cache / file
    image.filepath_raw=str(path)
    image.file_format=fmt
    image.save()
    replacement=bpy.data.images.load(str(path),check_existing=False)
    replacement.pack()
    replacement.filepath_raw="//textures/"+file
    for packed in replacement.packed_files:
        if not packed.is_property_readonly("filepath"):packed.filepath=replacement.filepath_raw
    image.user_remap(replacement)
    bpy.data.images.remove(image)
repack(bpy.data.images["sunflowers_puresky_4k.hdr"],2048,'HDR',"eastbank_sky_2k.hdr")
bpy.context.view_layer.update()
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(out),compress=True,relative_remap=False)
print("Saved",out,out.stat().st_size,flush=True)
