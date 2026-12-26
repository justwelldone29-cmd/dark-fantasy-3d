#!/usr/bin/env python3
"""Original hand-authored procedural mesh construction and VFS-relative COLLADA exporter."""
import argparse, math, random, pathlib, xml.etree.ElementTree as ET, json
from collections import defaultdict
NS='http://www.collada.org/2005/11/COLLADASchema';ET.register_namespace('',NS)
def sub(parent,tag,txt=None,**attrs):
 c=ET.SubElement(parent,'{'+NS+'}'+tag,{k:str(v) for k,v in attrs.items()});c.text=txt;return c
MATERIALS={'wood':'wood.jpg','timber':'timber.jpg','roof':'roof.jpg','stone':'stone.jpg','plaster':'plaster.jpg','bark':'bark.jpg','foliage':'needles.jpg','rock':'moss_rock.jpg','fern':'fern.png','dark':None,'iron':None,'window':None}
COLORS={'dark':'0.055 0.045 0.035 1','iron':'0.22 0.19 0.16 1','window':'0.10 0.17 0.18 1'}
def vector(a,b):return tuple(y-x for x,y in zip(a,b))
def mul(v,t):return tuple(x*t for x in v)
def add(a,b):return tuple(x+y for x,y in zip(a,b))
def cross(a,b):return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])
def unit(v):
 l=math.sqrt(sum(x*x for x in v));return tuple(x/l for x in v) if l else (0,0,1)
class Mesh:
 def __init__(self):self.materials=defaultdict(list)
 def tri(self,mat,coords,uv=((0,0),(1,0),(1,1)),normals=None):
  raw=cross(vector(coords[0],coords[1]),vector(coords[0],coords[2]));
  if sum(x*x for x in raw)<1e-14:return
  self.materials[mat].append((coords,uv,normals or [unit(raw)]*3))
 def quad(self,mat,pts,uv=None):
  if uv is None:
   x=math.dist(pts[0],pts[1]);y=math.dist(pts[1],pts[2]);uv=((0,0),(x/96,0),(x/96,y/96),(0,y/96))
  self.tri(mat,[pts[i] for i in [0,1,2]],[uv[i] for i in [0,1,2]])
  self.tri(mat,[pts[i] for i in [0,2,3]],[uv[i] for i in [0,2,3]])
 def box(self,mat,center,dim):
  x,y,z=center;a,b,c=[n/2 for n in dim];v=[(x+sx*a,y+sy*b,z+sz*c) for sz in [-1,1] for sy in [-1,1] for sx in [-1,1]]
  for idx in ((0,2,3,1),(4,5,7,6),(0,1,5,4),(1,3,7,5),(3,2,6,7),(2,0,4,6)): self.quad(mat,[v[i] for i in idx])
 def beam(self,mat,p0,p1,width,depth=None):
  z=unit(vector(p0,p1));x=unit(cross(z,(0,1,0) if abs(z[1])<.95 else (1,0,0)));y=unit(cross(z,x));depth=depth or width
  v=[add(p,add(mul(x,sx*width/2),mul(y,sy*depth/2))) for p in (p0,p1) for sy in [-1,1] for sx in [-1,1]]
  for idx in ((0,2,3,1),(4,5,7,6),(0,1,5,4),(1,3,7,5),(3,2,6,7),(2,0,4,6)):self.quad(mat,[v[i] for i in idx])
 def cylinder(self,mat,p0,p1,r0,r1,sides=7,phase=0):
  z=unit(vector(p0,p1));x=unit(cross(z,(0,1,0) if abs(z[1])<.95 else (1,0,0)));y=unit(cross(z,x));rings=[]
  for p,r in ((p0,r0),(p1,r1)):
   rings.append([add(p,add(mul(x,r*math.cos(phase+i*math.tau/sides)),mul(y,r*math.sin(phase+i*math.tau/sides)))) for i in range(sides)])
  for i in range(sides):
   j=(i+1)%sides;self.quad(mat,[rings[0][i],rings[0][j],rings[1][j],rings[1][i]],((i/sides,0),((i+1)/sides,0),((i+1)/sides,math.dist(p0,p1)/48),(i/sides,math.dist(p0,p1)/48)))
   self.tri(mat,[p0,rings[0][j],rings[0][i]]);self.tri(mat,[p1,rings[1][i],rings[1][j]])
 def to_dae(self,path):
  r=ET.Element('{'+NS+'}COLLADA',version='1.4.1');a=sub(r,'asset');con=sub(a,'contributor');sub(con,'author','Original Fantasy demo assets');sub(a,'created','2026-12-26T00:00:00Z');sub(a,'modified','2026-12-26T00:00:00Z');sub(a,'unit',name='unit',meter='1');sub(a,'up_axis','Z_UP')
  imgs=sub(r,'library_images');effs=sub(r,'library_effects');mats=sub(r,'library_materials');lib=sub(r,'library_geometries');scenes=sub(r,'library_visual_scenes');scene=sub(scenes,'visual_scene',id='scene',name='scene');main=sub(scene,'node',id='original_mesh',name='OriginalMesh')
  for mat,tri in sorted(self.materials.items()):
   tex=MATERIALS[mat];effect=sub(effs,'effect',id=mat+'-effect');prof=sub(effect,'profile_COMMON')
   if tex:
    image=sub(imgs,'image',id=mat+'-img',name=mat+'-img');sub(image,'init_from','textures/fantasy/'+tex)
    prm=sub(prof,'newparam',sid=mat+'-surface');surf=sub(prm,'surface',type='2D');sub(surf,'init_from',mat+'-img')
    prm=sub(prof,'newparam',sid=mat+'-sampler');sam=sub(prm,'sampler2D');sub(sam,'source',mat+'-surface')
   t=sub(prof,'technique',sid='common');lam=sub(t,'lambert');amb=sub(lam,'ambient');sub(amb,'color','0.16 0.16 0.16 1');dif=sub(lam,'diffuse')
   if tex: sub(dif,'texture',texture=mat+'-sampler',texcoord='UVSET0')
   else:sub(dif,'color',COLORS[mat])
   if mat=='fern':
    tr=sub(lam,'transparent',opaque='A_ONE');sub(tr,'texture',texture=mat+'-sampler',texcoord='UVSET0');sub(sub(lam,'transparency'),'float','1')
    extra=sub(prof,'extra');sub(sub(extra,'technique',profile='GOOGLEEARTH'),'double_sided','1')
   m=sub(mats,'material',id=mat+'-material',name=mat);sub(m,'instance_effect',url='#'+mat+'-effect')
   geo=sub(lib,'geometry',id=mat+'-geo',name=mat);mesh=sub(geo,'mesh')
   count=3*len(tri)
   for name,vals,stride,params in [('positions',[v for ps,uv,ns in tri for v in ps],3,'XYZ'),('normals',[v for ps,uv,ns in tri for v in ns],3,'XYZ'),('map',[v for ps,uv,ns in tri for v in uv],2,'ST')]:
    ident=mat+'-'+name;source=sub(mesh,'source',id=ident);sub(source,'float_array',' '.join(f'{x:.6g}' for v in vals for x in v),id=ident+'-arr',count=count*stride);tech=sub(source,'technique_common');acc=sub(tech,'accessor',source='#'+ident+'-arr',count=count,stride=stride)
    for param in params:sub(acc,'param',name=param,type='float')
   vert=sub(mesh,'vertices',id=mat+'-vert');sub(vert,'input',semantic='POSITION',source='#'+mat+'-positions')
   tris=sub(mesh,'triangles',material=mat+'-bind',count=len(tri));sub(tris,'input',semantic='VERTEX',source='#'+mat+'-vert',offset=0);sub(tris,'input',semantic='NORMAL',source='#'+mat+'-normals',offset=1);sub(tris,'input',semantic='TEXCOORD',source='#'+mat+'-map',offset=2,set=0);sub(tris,'p',' '.join(str(i) for i in range(count) for _ in range(3)))
   inst=sub(main,'instance_geometry',url='#'+mat+'-geo');bind=sub(sub(sub(inst,'bind_material'),'technique_common'),'instance_material',symbol=mat+'-bind',target='#'+mat+'-material');sub(bind,'bind_vertex_input',semantic='UVSET0',input_semantic='TEXCOORD',input_set='0')
  sub(sub(r,'scene'),'instance_visual_scene',url='#scene');path.parent.mkdir(parents=True,exist_ok=True);ET.ElementTree(r).write(path,encoding='utf-8',xml_declaration=True)
  points=[v for ts in self.materials.values() for tri,_,_ in ts for v in tri];bounds=[(min(v[i] for v in points),max(v[i] for v in points)) for i in range(3)];return dict(file=path.name,triangles=sum(map(len,self.materials.values())),bounds=bounds,dimensions=[b-a for a,b in bounds],materials=list(self.materials))

def cottage():
 m=Mesh();rng=random.Random(12)
 # Main masonry plinth and half-timber plaster panels, door/window openings as actual insets.
 m.box('stone',(0,0,19),(420,310,38));
 for lo,hi in [(-205,-42),(42,205)]:m.box('plaster',((lo+hi)/2,-147,132),(hi-lo,18,190))
 m.box('plaster',(0,-147,202),(84,18,50));m.box('plaster',(0,147,132),(410,18,190))
 for x in [-196,196]:m.box('plaster',(x,0,132),(18,295,190))
 # Recessed front windows hide plaster with projecting casements and physically modeled frames.
 for x in [-127,127]:
  m.box('dark',(x,-158,137),(74,4,77));m.box('window',(x,-161,137),(60,3,63));
  for xx in [-37,37]:m.box('timber',(x+xx,-166,137),(8,15,84))
  for zz in [-39,39,0]:m.box('timber',(x,-166,137+zz),(79,12,7))
  m.box('timber',(x,-167,137),(6,12,70));m.box('stone',(x,-169,95),(94,24,7))
 # Door with plank depth, lintel, threshold, iron studs and hinge straps.
 m.box('dark',(0,-151,106),(84,8,138));
 for i in range(7):m.box('wood',(-35+i*11.7,-158,105),(11.2,8,132))
 for x in [-43,43]:m.box('timber',(x,-165,108),(10,15,145))
 m.box('timber',(0,-165,179),(99,15,10));m.box('stone',(0,-173,19),(104,55,26));
 for z in [80,140]:
  m.box('iron',(-22,-169,z),(34,4,6));m.box('iron',(-39,-169,z),(6,4,12))
 m.box('iron',(29,-169,112),(8,9,10))
 # Exposed framing, doubled corners, diagonal braces, fascia.
 for y in [-151,151]:
  for x in [-204,-61,61,204]:m.box('timber',(x,y,133),(13,14,192))
  for z in [45,225]:m.box('timber',(0,y,z),(420,16,14))
  for x,dx in [(-200,60),(200,-60)]:m.beam('timber',(x,y,220),(x+dx,y,155),10,10)
 for x in [-200,200]:
  for y in [-147,0,147]:m.box('timber',(x,y,132),(14,13,191))
  for z in [44,225]:m.box('timber',(x,0,z),(15,310,13))
  for y,dy in [(-146,48),(146,-48)]:m.beam('timber',(x,y,220),(x,y+dy,150),10,10)
 # Gables on X ends; ridge extends along X. Weathered overlapping wood shakes.
 for x in [-199,199]:
  pts=[(x,-154,225),(x,154,225),(x,0,337)];m.tri('plaster',pts if x>0 else list(reversed(pts)),((0,0),(3,0),(1.5,1.3)))
 for sign in [-1,1]:
  y0=sign*170;y1=0;z0=224;z1=340
  m.quad('roof',[(-220,y0,z0),(220,y0,z0),(220,y1,z1),(-220,y1,z1)] if sign<0 else [(-220,y1,z1),(220,y1,z1),(220,y0,z0),(-220,y0,z0)])
  for row in range(9):
   a=row/9;b=min(1,(row+1.23)/9);ya=y0+(y1-y0)*a;yb=y0+(y1-y0)*b;za=z0+(z1-z0)*a+2.2;zb=z0+(z1-z0)*b+2.2
   x=-220-(row%2)*12
   while x<220:
    length=rng.uniform(21,34);l=max(-220,x);h=min(220,x+length-.65);x+=length
    if h-l<2:continue
    jitter=rng.uniform(-.45,.45);p=[(l,ya,za+jitter),(h,ya,za+jitter),(h,yb,zb+jitter),(l,yb,zb+jitter)];uvshift=rng.random();uv=[(uvshift,0),(uvshift+.27,0),(uvshift+.27,.25),(uvshift,.25)]
    m.quad('roof',p if sign<0 else list(reversed(p)),uv);m.beam('roof',p[0],p[1],1.6,1.6)
  m.beam('timber',(-226,y0,z0),(226,y0,z0),10)
 for x in [-220,220]:
  for sign in [-1,1]:m.beam('timber',(x,sign*171,224),(x,0,340),10)
 m.beam('timber',(-225,0,342),(225,0,342),13)
 m.box('stone',(118,64,310),(44,48,116));m.box('stone',(118,64,372),(55,59,12));m.box('dark',(118,64,379),(34,38,3));
 return m

def ruin_wall():
 m=Mesh();rng=random.Random(28)
 # Irregular individual masonry blocks. Mortar remains physically recessed beneath relief.
 m.box('stone',(0,0,10),(270,56,20));
 for row,xrange in enumerate([(-130,130),(-130,130),(-130,130),(-130,115),(-130,98),(-113,85),(-90,54)]):
  x=xrange[0];z=20+row*20
  while x<xrange[1]-3:
   w=min(xrange[1]-x,rng.uniform(32,54));h=18+rng.uniform(-1,1);cx=x+w/2;d=rng.uniform(43,54)
   m.box('stone',(cx,rng.uniform(-1,1),z+h/2),(w-1.6,d,h));x+=w
 # Recessed low stone cores between relief; end caps with fallen irregular crowns.
 m.box('stone',(-8,0,77),(241,38,114));m.box('stone',(-105,0,139),(37,48,19));m.box('stone',(40,0,128),(40,47,17));
 return m

def pine():
 m=Mesh();rng=random.Random(576);height=520
 # Trunk crooked taper: overlapping frustums; branches with tapered wood and articulated upward needle fans.
 p=(0,0,0)
 for z in [90,165,240,325,415,490,520]:
  q=(rng.uniform(-5,5),rng.uniform(-5,5),z);m.cylinder('bark',p,q,11*(1-p[2]/height)+1.2,11*(1-z/height)+.65,8);p=q
 for tier,z in enumerate([95,150,207,265,321,377,430,477]):
  radial=112*(1-z/height)**.68+9;branches=5 if tier<5 else 4
  for bi in range(branches):
   angle=(bi/branches+tier*.382)*math.tau+rng.uniform(-.14,.14);d=(math.cos(angle),math.sin(angle),0);side=(-d[1],d[0],0);length=radial*rng.uniform(.85,1.12)
   base=(0,0,z);mid=add(base,add(mul(d,length*.58),(0,0,-12)));tip=add(base,add(mul(d,length),(0,0,7)))
   m.cylinder('bark',base,mid,max(1.0,4-tier*.4),2,5);m.cylinder('bark',mid,tip,2,.7,5)
   for j in range(4):
    t=.24+j*.24;center=add(base,add(mul(d,length*t),(0,0,-12+8*t)));span=26*(1-.55*t)*rng.uniform(.75,1.15)*(1-.05*tier);fanlen=length*(.23+.16*rng.random())
    # Each foliage spray is bent upward with two intersecting faceted surfaces and serrated tips.
    for si in [-1,1]:
     sp=add(center,mul(side,span*.7*si));end=add(sp,add(mul(d,fanlen),add(mul(side,span*.8*si),(0,0,5+rng.uniform(0,7)))))
     axis=unit(vector(center,end));lateral=unit(cross(axis,(0,0,1)));w=span*.43
     l=add(sp,mul(lateral,w));r=add(sp,mul(lateral,-w));ridge=add(sp,(0,0,span*.43));uv=((.1,0),(.9,.35),(.5,1))
     for tri in [(center,l,ridge),(l,end,ridge),(center,ridge,r),(r,ridge,end),(center,r,l),(l,r,end)]:m.tri('foliage',tri,uv)
 return m

if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('workspace',type=pathlib.Path);args=p.parse_args();d=args.workspace/'data/meshes/fantasy';records=[]
 for name,m in [('cottage_01',cottage()),('ruin_wall_01',ruin_wall()),('pine_01',pine())]:
  records.append(m.to_dae(d/(name+'.dae')))
 print(json.dumps(records,indent=2));(args.workspace/'geometry_original.json').write_text(json.dumps(records,indent=2)+'\n')
