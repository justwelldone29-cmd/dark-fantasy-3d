"""Extract the visible Blender meshes with per-instance transforms and leaf colours."""
import bpy, json, numpy as np, struct, gzip
from pathlib import Path
out=Path(__file__).parent / 'cache'
out.mkdir(exist_ok=True)
sc=bpy.context.scene
ctx=bpy.context.evaluated_depsgraph_get()
rng=np.random.default_rng(42)
pal={
 'Aggregate':1,'Limestone':11,'Raw aggregate':11,'Fire damaged':11,'Mossy parapet':1,
 'Faded terra':2,'Old industrial':12,'Stripped primer':3,'Dark steel':0,'Iron oxide':3,
 'Oxidized steel':3,'Rusted iron':3,'Weathered steel':3,'Weathered enamel':3,'Old paint':3,
 'Faded ochre':10,'Old cypress':5,'Clouded glazing':4,'Willow  ':5,'Meadow':6,'Hedera':6,
 'After rain':7,'Floodwater':8,'Old moss':9,'Mortar':13,'Patinated aluminium':3
}
def rgba(m):
    name=m.name
    kind=next((k for p,k in pal.items() if name.startswith(p)),0)
    color=np.array(m.diffuse_color[:3])
    if name.startswith('Faded ochre'):color=np.array([.92,.43,.037])
    if name.startswith('Willow  '):color=np.array([.095,.055,.028])
    if name.startswith('Mossy parapet'):color=np.array([.29,.288,.257])
    if name.startswith('Inner walls'):color*=.46
    if name.startswith('Clouded'):color*=.62
    return [*np.rint(np.minimum(color,1)**.4545*255),kind]
def read(seq,key,dtype,n):
    res=np.empty(len(seq)*n,dtype=dtype)
    seq.foreach_get(key,res)
    return res.reshape((-1,n))
def extract(obj):
    e=obj.evaluated_get(ctx)
    d=e.to_mesh()
    if not d or not len(d.loop_triangles):
        e.to_mesh_clear()
        return
    v=read(d.vertices,'co',np.float32,3)
    f=read(d.loop_triangles,'vertices',np.int32,3)
    attr=d.color_attributes[0] if d.color_attributes else None
    if attr and attr.domain=='POINT':
        col=read(attr.data,'color',np.float32,4)
        col[:,:3]=np.rint(np.clip(col[:,:3],0,1)**.4545*255)
        col[:,3]=6
        col=col.astype(np.uint8)
    else:
        mats=np.array([rgba(m) for m in d.materials],np.uint8)
        col=np.tile(mats[0],(len(v),1))
        if len(mats)>1:
            mids=read(d.loop_triangles,'material_index',np.int32,1).ravel()
            for j in range(3):col[f[:,j]]=mats[mids]
    e.to_mesh_clear()
    return v,f,col

def leaf_lod(v,f,c,key):
    # Keep whole leaves, widening each surviving leaf to preserve crown density.
    if key.startswith('Volunteer'):
        ar=np.arange(0,len(v),4)
        ar=rng.choice(ar,len(ar)//12,replace=False)
        idx=ar[:,None]+np.array([1,2,3])
        leaves=v[idx]
        center=leaves.mean(axis=1,keepdims=True)
        leaves=center+(leaves-center)*3.9
        faces=np.arange(idx.size).reshape((-1,3))
        return leaves.reshape((-1,3)),faces,c[idx].reshape((-1,4))
    if key.startswith('Windfall'):
        ar=np.arange(0,len(v),5)[::2]
        idx=ar[:,None]+np.array([0,1,3,4])
        leaves=v[idx]
        center=leaves.mean(axis=1,keepdims=True)
        leaves=center+(leaves-center)*1.32
        faces=(np.arange(len(idx))[:,None,None]*4+np.array([[0,1,2],[0,2,3]])).reshape((-1,3))
        return leaves.reshape((-1,3)),faces,c[idx].reshape((-1,4))
    if key.startswith('Hedera'):
        count=int(f[0,1]) if key[-1]!='3' else int(f[0,2])
        order={'1':[1,4,3],'2':[1,3,2],'3':[0,2,1]}[key[-1]]
        ar=rng.choice(count,min(500 if 'x18' in key else 300,count),replace=False)
        idx=ar[:,None]+count*np.array(order)
        leaves=v[idx]
        center=leaves.mean(axis=1,keepdims=True)
        leaves=center+(leaves-center)*min(3.2,1.15*(count/len(ar))**.45)
        return leaves.reshape((-1,3)),np.arange(idx.size).reshape((-1,3)),c[idx].reshape((-1,4))
    return v,f,c

def simplify(v,f,c,key):
    if 'Leaves' in key or 'Hedera' in key:
        return leaf_lod(v,f,c,key)
    if 'Heartwood' in key and 'Volunteer' in key:
        edges=v[f[:,[0,1,2]]]-v[f[:,[1,2,0]]]
        f=f[np.min(np.linalg.norm(edges,axis=2),axis=1)>.041]
    if 'Bentgrass' in key or 'Joint weeds' in key:
        # Keep connected sections of the meadow.
        f=f[(np.arange(len(f))//8)%3==0]
    if key.startswith('Roof scree'):
        faces=v[f]
        area=np.linalg.norm(np.cross(faces[:,0]-faces[:,2],faces[:,1]-faces[:,2]),axis=1)
        f=f[area>.0024]
    used,lookup=np.unique(f.ravel(),return_inverse=True)
    return v[used],lookup.reshape((-1,3)),c[used]

models={}
for obj in sc.objects:
    if obj.type not in ('MESH','CURVE','FONT') or obj.hide_render: continue
    key=obj.data.name if obj.type=='MESH' else obj.name
    if key not in models:
        geom=extract(obj)
        if not geom: continue
        models[key]=[*simplify(*geom,key),[]]
    models[key][3].append(np.array(obj.matrix_world).T.flatten().tolist())
meta=[];buf=bytearray();total=0
for key,(v,f,c,trans) in models.items():
    if not len(f):continue
    lo=v.min(axis=0); scale=np.maximum(v.max(axis=0)-lo,.00001)/65535
    p=np.round((v-lo)/scale).astype('<u2')
    if len(p)>65535:raise ValueError((key,len(p)))
    # Structure of arrays improves gzip ratio. Pad following blocks to two bytes.
    meta.append([key,len(p),int(f.size),lo.tolist(),scale.tolist(),trans])
    buf.extend(p.T.tobytes());buf.extend(c.T.tobytes());buf.extend(f.astype('<u2').tobytes())
    total+=len(f)*len(trans)
data=json.dumps(meta,separators=(',',':'),ensure_ascii=False).encode()
if len(data)%2:data+=b' '
blob=struct.pack('<I',len(data))+data+buf
(out/'city.gz').write_bytes(gzip.compress(blob,compresslevel=5,mtime=0))
print('All models:',len(meta),'triangles:',total, 'Compressed:',(out/'city.gz').stat().st_size)
# Export the sky as a display-referred environment map for the browser.
im=bpy.data.images['sunflowers_puresky_4k.hdr']
im.scale(2048,1024)
pixels=np.empty(2048*1024*4,dtype=np.float32)
im.pixels.foreach_get(pixels)
rgb=pixels.reshape(-1,4)[:,:3]
rgb[:]=np.maximum(rgb,0)*np.array([.89,1.03,1.11])
rgb[:]=rgb/(rgb+.62)
im.pixels.foreach_set(pixels)
im.file_format='JPEG'
im.filepath_raw=str(out/'sky.jpg')
im.save()
