#!/usr/bin/env python3
import argparse, pathlib, shutil, subprocess, random, math
from PIL import Image,ImageDraw,ImageFilter,ImageEnhance
p=argparse.ArgumentParser();p.add_argument('workspace',type=pathlib.Path);args=p.parse_args();root=args.workspace;tex=root/'data/textures/fantasy';tex.mkdir(parents=True,exist_ok=True)
source={'grass':'aerial_grass_rock','path':'forrest_ground_01','paving':'grassy_cobblestone','wood':'wooden_rough_planks','stone':'mossy_stone_wall','bark':'pine_bark'}
for dest,n in source.items():
 src=root/'download'/n/(n+'_diff_1k.jpg')
 if dest in ('grass','path','paving'):
  subprocess.run(['convert',str(src),'-define','dds:compression=dxt1','-define','dds:mipmaps=10',str(tex/(dest+'.dds'))],check=True)
 else:shutil.copyfile(src,tex/(dest+'.jpg'))
# Deliberately original, opaque foliage texture for polygonal tapered needle sprays;
# no reliance on alpha blending or texture generators sourced from the web.
rng=random.Random(2366); im=Image.new('RGB',(256,256),(33,68,33));d=ImageDraw.Draw(im)
for i in range(1200):
 x,y=rng.randrange(256),rng.randrange(256);l=rng.randrange(10,45);c=(rng.randrange(30,75),rng.randrange(65,118),rng.randrange(24,56));d.line((x,y,x+rng.choice((-1,1))*l,y-l),fill=c,width=rng.choice((1,1,2)))
im=im.filter(ImageFilter.GaussianBlur(0.35));im.save(tex/'needles.jpg',quality=91)
# Darker roof shingles and faded red-brown timber are derived from CC0 rough wood.
wood=Image.open(tex/'wood.jpg').convert('RGB');Image.blend(wood,Image.new('RGB',wood.size,(63,46,34)),0.50).save(tex/'roof.jpg',quality=90)
Image.blend(wood,Image.new('RGB',wood.size,(87,58,39)),0.45).save(tex/'timber.jpg',quality=90)
# Fine original stucco, deterministic subtle multiscale granular noise.
noise=Image.frombytes('L',(512,512),bytes(max(0,min(255,round(rng.gauss(128,15)))) for _ in range(512*512)));paste=Image.new('RGB',(512,512),(190,178,150));washed=ImageEnhance.Contrast(noise).enhance(.58);shade=Image.merge('RGB',(washed,washed,washed));Image.blend(paste,shade,.24).save(tex/'plaster.jpg',quality=92)
rock=root/'download/rock_moss_set_02/textures/rock_moss_set_02_diff_1k.jpg';shutil.copyfile(rock,tex/'moss_rock.jpg')
fern=root/'download/fern_02/textures';im=Image.open(fern/'fern_02_diff_1k.jpg').convert('RGBA');mask=Image.open(fern/'fern_02_alpha_1k.png').convert('L');im.putalpha(mask);im.save(tex/'fern.png',optimize=True)
print('textures:',[(f.name,f.stat().st_size) for f in tex.iterdir()])
