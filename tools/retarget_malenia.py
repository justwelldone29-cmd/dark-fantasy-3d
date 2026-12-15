# SPDX-License-Identifier: CC0-1.0
"""Retarget Veira motion to the unmodified CC BY artist model (Python, NumPy, SciPy).
Run python tools/retarget_malenia.py 1 and then 2. Optionally add an output directory.
"""
import numpy as np,struct,json,sys
from scipy.spatial.transform import Rotation as R
from pathlib import Path
from zipfile import ZipFile
here=Path(__file__).resolve().parent
archive=ZipFile(here/'malenia-artist-source.zip')
raw=archive.read('the-regressor-original-malenia.glb');l=struct.unpack_from('<I',raw,12)[0];doc=json.loads(raw[20:20+l]);buf=bytearray(raw[28+l:]);nodes=doc['nodes']
def val(i):
 a=doc['accessors'][i];q=doc['bufferViews'][a['bufferView']]
 return np.frombuffer(buf,dtype={5126:'<f',5123:'<u2',5125:'<u4',5121:'u1'}[a['componentType']],count=a['count']*{'MAT4':16,'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4}[a['type']],offset=q.get('byteOffset',0)+a.get('byteOffset',0)).reshape(a['count'],-1).copy()
def matrix(n):
 if 'matrix' in n:return np.array(n['matrix']).reshape(4,4).T
 t=np.eye(4);t[:3,:3]=R.from_quat(n.get('rotation',[0,0,0,1])).as_matrix()@np.diag(n.get('scale',[1,1,1]));t[:3,3]=n.get('translation',[0,0,0]);return t
world={}
par={}
def visit(i,m):
 world[i]=m@matrix(nodes[i])
 for child in nodes[i].get('children',[]):par[child]=i;visit(child,world[i])
visit(3,np.eye(4))
joints=doc['skins'][0]['joints'];ibm=val(doc['skins'][0]['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1)
if len(sys.argv)==1:
 for i in [49,50,53,55,56,57,81,98,99,102,104,105,106,131]:print(i,nodes[i]['name'],world[i][:3,3].round(1))
 for im in [0,1,5,12,13,14,15]:
  p=doc['meshes'][im]['primitives'][0]['attributes']
  js=val(p['JOINTS_0']);ws=val(p['WEIGHTS_0']);pos=val(p['POSITION']);hp=np.concatenate((pos,np.ones((len(pos),1))),axis=1)
  sk=np.stack([world[j]@ibm[k] for k,j in enumerate(joints)])
  g=np.einsum('nk,nkij,nj->ni',ws,sk[js],hp)
  print(im,'bounds',g[:,:3].min(axis=0).round(2),g[:,:3].max(axis=0).round(2),'bones',[(joints[x],round(y)) for x,y in sorted([(k,ws[js==k].sum()) for k in set(js.flat)],key=lambda p:-p[1])[:5]])
 sys.exit()
phase=int(sys.argv[1]);phase1=phase==1
other=R.identity() if phase1 else R.from_euler('y',180,degrees=True)
start=49 if phase1 else 98
scale=.01102
origin=world[start][:3,3].copy();origin[1]=0 if phase1 else .79
# Read authored animation data only. Do not copy any geometry, rig, or textures.
old=archive.read('veira-boss-motion.glb');ll=struct.unpack_from('<I',old,12)[0];od=json.loads(old[20:20+ll]);ob=old[28+ll:]
oldnodes=od['nodes'];ow={};op={}
def ovisit(i,m):
 ow[i]=m@matrix(oldnodes[i])
 for child in oldnodes[i].get('children',[]):op[child]=i;ovisit(child,ow[i])
ovisit(0,np.eye(4))
on={n['name']:i for i,n in enumerate(oldnodes)}
def oval(i):
 a=od['accessors'][i];q=od['bufferViews'][a['bufferView']]
 return np.frombuffer(ob,dtype='<f',count=q['byteLength']//4,offset=q.get('byteOffset',0)).reshape(a['count'],-1).copy()
def acc(a):
 a=np.asarray(a,dtype='<f');j=len(doc['bufferViews']);buf.extend(b'\0'*(-len(buf)%4));doc['bufferViews'].append(dict(buffer=0,byteOffset=len(buf),byteLength=a.nbytes));buf.extend(a.tobytes());f=len(doc['accessors']);doc['accessors'].append(dict(bufferView=j,componentType=5126,count=len(a),type={1:'SCALAR',3:'VEC3',4:'VEC4'}[a.shape[1]]));return f
mid={};aim={}
def mn(ix,ox):
 mid[ix]=on[ox]
def ma(ix,ox,jx,px):
 mn(ix,ox);aim[ix]=(jx,on[px])
mn(start,'Root')
for j,k in zip(([50,51,52,53,80,81,82,77,78] if phase1 else [99,100,101,102,130,131,132,124,127]),['hips','Bone','chest','chest-1','neck','head','Hair',*(['Cape0','Cape1'] if phase1 else ['WingL','WingR'])]):mn(j,k)
for s,seq in {'L':([54,55,56,57,58,90,91,92] if phase1 else [103,104,105,106,107,139,140,141]),'R':([63,64,65,66,67,94,95,96] if phase1 else [111,112,113,114,115,143,144,145])}.items():
 sh,up,el,wr,midfinger,hip,knee,ankle=seq
 mn(sh,'shoulder_'+s)
 ma(up,'upper_arm_'+s,el,'forearm_'+s)
 ma(el,'forearm_'+s,wr,'hand_'+s)
 ma(wr,'hand_'+s,midfinger,'f_middle_01_'+s)
 ma(hip,'thigh_'+s,knee,'shin_'+s)
 ma(knee,'shin_'+s,ankle,'IK_Foot_'+s)
 mn(ankle,'IK_Foot_'+s)
 nodes[wr]['name']='hand_'+s
doc['animations']=[]
jostart=R.from_matrix(world[start][:3,:3])
def rot_between(a,b):
 a=a/max(.001,np.linalg.norm(a));b=b/max(.001,np.linalg.norm(b))
 c=np.cross(a,b);n=np.linalg.norm(c);q=np.dot(a,b)
 if n<1e-8:
  if q>0:return R.identity()
  c=np.cross(a,[0,1,0] if abs(a[1])<.9 else [0,0,1]);n=np.linalg.norm(c)
 return R.from_rotvec(c/n*np.arccos(np.clip(q,-1,1)))
for an in od['animations']:
 c={}
 for ch in an['channels']:
  pos=ch['target'];sam=an['samplers'][ch['sampler']]
  c[pos['node'],pos['path']]=(oval(sam['input']),oval(sam['output']))
 times=c[(0,'rotation')][0];out={'name':an['name'],'channels':[],'samplers':[]};vals={};prev={}
 def add(i,path,v):vals.setdefault((i,path),[]).append(v)
 for k,t in enumerate(times):
  og={}
  for i in ow:
   p=op.get(i);qq=R.from_quat(c[(i,'rotation')][1][k]) if (i,'rotation') in c else R.identity()
   og[i]=og.get(p,R.identity())*qq
  w={}
  for i in world:
   if i==3:
    w[i]=R.identity();continue
   p=par[i];wparent=w[p]
   base=R.from_matrix(world[i][:3,:3])
   rest=R.from_matrix(matrix(nodes[i])[:3,:3])
   if i in mid:
    oi=mid[i]
    if i in aim:
     child,oc=aim[i]
     aim0=world[child][:3,3]-world[i][:3,3]
     goal=other.inv().apply(og[oi].apply(ow[oc][:3,3]-ow[oi][:3,3]))
     # Minimal continuation from the original rig's binding twist.
     guess=wparent*rest
     target=rot_between(guess.apply(base.inv().apply(aim0)),goal)*guess
    else:
     loc=R.from_quat(c.get((oi,'rotation'),(None,np.repeat([[0,0,0,1]],len(times),axis=0)))[1][k])
     if i not in (124,127,77,78):loc=R.from_rotvec(loc.as_rotvec()*(.65 if i not in (start,) else 1))
     basis=other*base
     target=wparent*rest*(basis.inv()*loc*basis)
    q=(wparent.inv()*target).as_quat()
    if i in prev and np.dot(prev[i],q)<0:q=-q
    prev[i]=q;add(i,'rotation',q);w[i]=target
   else:w[i]=wparent*rest
  shift=c[(0,'translation')][1][k]
  if an['name']=='stalk':shift=shift.copy();shift[1]*=.56
  q=origin+other.inv().apply(shift)/scale
  q[1]-=origin[1]
  add(start,'translation',q)
 at=acc(times)
 for (i,p),v in vals.items():
  out['channels'].append(dict(sampler=len(out['samplers']),target=dict(node=i,path=p)))
  out['samplers'].append(dict(input=at,output=acc(v)))
 doc['animations'].append(out)
render_nodes=list(range(6,26,2)) if phase1 else list(range(30,46,2))
nodes[3]['children']=[4]+render_nodes
# Omitted render nodes must not still advertise a skin to the importer.
# Their original mesh data remains untouched in the upstream source archive.
for i in range(6,49,2):
 if i not in render_nodes:
  nodes[i].pop('mesh',None)
  nodes[i].pop('skin',None)
T=np.eye(4);T[:3,:3]=other.as_matrix()*scale;T[:3,3]=-T[:3,:3]@origin
nodes[0]['matrix']=T.T.flatten().tolist();nodes[1].pop('matrix',None)
nodes[0]['name']='Malenia'+str(phase);nodes[3]['name']='Rig'
if not phase1:nodes[36]['name']='Wings'
nodes[6 if phase1 else 30]['name']='Head'
doc['asset']['extras']['adaptation']='Veira: normalize scene orientation and scale; align feet; isolate form; omit katana accessories; add original boss animations. Meshes, UVs and textures untouched.'
buf.extend(b'\0'*(-len(buf)%4));doc['buffers'][0]['byteLength']=len(buf)
sj=json.dumps(doc,separators=(',',':')).encode();sj+=b' '*(-len(sj)%4)
out=struct.pack('<4sIII4s',b'glTF',2,28+len(buf)+len(sj),len(sj),b'JSON')+sj+struct.pack('<I4s',len(buf),b'BIN\0')+buf
dest=Path(sys.argv[2]) if len(sys.argv)>2 else here.parent/'art'/'keep'
(dest/('malenia_duelist.glb' if phase1 else 'malenia_goddess.glb')).write_bytes(out)
