#!/usr/bin/env python3
"""Create the original Frostpine Village classic-format TES3/OpenMW addon.
No Bethesda data is used. Deterministic output; asset paths are a versioned interface.
"""
import argparse
import json
from math import cos, exp, hypot, pi, sin, sqrt
from pathlib import Path
import random
import struct as s

HERE = Path(__file__).parent
MASTER = 'template.omwgame'
MASTER_BYTES = 150647  # pinned official OpenMW template; recorded LFS object size
CELL = 8192
STEP = 128
CENTER = (4096, 4096)
REGION = 'frostpine_region'
MATERIALS = ('grass.dds', 'path.dds')
STATIC = {'pine': 'pine_01.dae', 'cottage': 'cottage_01.dae', 'rock': 'moss_rock_01.dae', 'fern': 'fern_01.dae', 'wall': 'ruin_wall_01.dae'}


def pack(fmt, *data): return s.pack('<' + fmt, *data)
def z(text): return text.encode('ascii') + b'\0'
def sub(name, data): return name.encode('ascii') + pack('I', len(data)) + data
def rec(name, data): return name.encode('ascii') + pack('III', len(data), 0, 0) + data
def named(id): return sub('NAME', z(id))
def stat_id(id): return 'fp_' + id


def continuous_altitude(x, y):
    """Flat village clearing and rolling, finite forest island, in world units."""
    xx, yy = x-CENTER[0], y-CENTER[1]
    r = hypot(xx, yy)
    roll = 137*sin(xx/1600)*cos(yy/1540)+92*sin((xx+2*yy)/1220)
    hills = 390 * exp(-((xx+3200)**2 + (yy-4400)**2)/(2700**2))
    hills += 280 * exp(-((xx-3800)**2 + (yy+2500)**2)/(2200**2))
    blend = min(1., max(0., (r-2100)/1800))
    blend = blend*blend*(3-2*blend)
    coast = max(0., (r-10000)/2000)
    return 256 + blend*(130+roll+hills) - 1550*min(1.7, coast*coast)


def grid_altitude(x, y): return int(round(continuous_altitude(x, y) / 8))*8


def height(x, y):
    # Within each 128-unit terrain quad, interpolate the same quantized heights
    # written to VHGT (within ~8 units of either triangulation at ordinary slopes).
    gx, gy = (x//STEP)*STEP, (y//STEP)*STEP
    u, v = (x-gx)/STEP, (y-gy)/STEP
    a, b = grid_altitude(gx,gy), grid_altitude(gx+STEP,gy)
    c, d = grid_altitude(gx,gy+STEP), grid_altitude(gx+STEP,gy+STEP)
    return a*(1-u)*(1-v)+b*u*(1-v)+c*(1-u)*v+d*u*v


def trail(x,y):
    x0 = CENTER[0] + 240*sin((y-CENTER[1])/1600)
    return 2200 < y < 7300 and abs(x-x0)<310


def land(cx, cy):
    x0, y0 = cx*CELL, cy*CELL
    vnml=[]; vclr=[]; hg=[]; heights=[]
    for row in range(65):
        heights.append([grid_altitude(x0+x*STEP,y0+row*STEP)//8 for x in range(65)])
        for col in range(65):
            x, y = x0+col*STEP, y0+row*STEP
            dx = (grid_altitude(x+STEP,y)-grid_altitude(x-STEP,y))/(2*STEP)
            dy = (grid_altitude(x,y+STEP)-grid_altitude(x,y-STEP))/(2*STEP)
            norm = sqrt(1+dx*dx+dy*dy)
            vnml.extend(round(n*127/norm) for n in (-dx,-dy,1))
            tone = round(235+13*sin(x/870)*cos(y/710))
            vclr.extend((tone,min(255,tone+3),max(0,tone-5)))
    offset=heights[0][0]
    for row in range(65):
        for col in range(65):
            prev = heights[row][col-1] if col else (heights[row-1][0] if row else offset)
            delta = heights[row][col]-prev
            assert -128<=delta<=127, (cx,cy,row,col,delta)
            hg.append(delta)
    # TES3 VTEX is block-transposed, and uses 1-based LTEX in LAND (0=default).
    tiles=[[2 if trail(x0+512*(x+.5), y0+512*(y+.5)) else 1 for x in range(16)] for y in range(16)]
    vtex=[tiles[y1*4+y2][x1*4+x2] for y1 in range(4) for x1 in range(4) for y2 in range(4) for x2 in range(4)]
    wnam=[max(-128,min(127,int((q:=heights[min(64,round(y*64/9))][min(64,round(x*64/9))]*8)/(128 if q>0 else 16)))) for y in range(9) for x in range(9)]
    return rec('LAND',sub('INTV',pack('ii',cx,cy)) + sub('DATA',pack('I',7)) + sub('VNML',pack('b'*len(vnml),*vnml))
               + sub('VHGT',pack('f',offset)+pack('b'*len(hg),*hg)+b'\0'*3) + sub('WNAM',pack('b'*81,*wnam))
               + sub('VCLR',bytes(vclr)) + sub('VTEX',pack('H'*len(vtex),*vtex)))


def make_placements():
    rng=random.Random(926413)
    out=[]
    def add(kind,x,y,angle=0,scale=1):
        out.append(dict(id=stat_id(kind),model=STATIC[kind],x=x,y=y,z=round(height(x,y),2),heading_deg=angle,scale=scale))
    # From the spawn the road leads north between cottages, through a low ruined gate.
    for x,y,a in ((3530,4920,8),(4665,5170,-12),(3510,5640,10),(4820,5830,-8)):
        add('cottage',x,y,a)
    for x,y,a,sc in ((3610,6650,0,1.3),(3290,6670,8,1.1),(4540,6630,0,1.3),(4840,6660,-8,1.1),(5135,6780,65,1.2),(3070,6810,-65,1.0)):
        add('wall',x,y,a,sc)
    # Asymmetric pines framing the path and cottages; negative-space maintained by spawn.
    for x,y,sc in ((3200,4050,1.25),(5005,4260,1.0),(3025,4460,1.0),(5230,4650,1.4),(3020,5170,1.0),(5370,5260,1.1),(2850,6000,1.25),(5390,6040,1.3),(2690,6350,1.3),(5650,6390,.95),(3780,7040,1.0),(4710,7090,1.25)):
        add('pine',x,y,rng.randrange(360),sc)
    # Organic clusters stand clear of road, building footprints and player start.
    occupied=[(p['x'],p['y']) for p in out]
    for i in range(3200):
        if len([p for p in out if p['id']==stat_id('pine')]) >= 130: break
        x=rng.randint(-5200,13500); y=rng.randint(-5200,13500)
        if hypot(x-4096,y-4096)<1900 or hypot(x-4096,y-4096)>8700 or trail(x,y): continue
        if min((hypot(px-x,py-y) for px,py in occupied),default=10000)<430: continue
        if height(x,y)<100: continue
        add('pine',x,y,rng.randrange(360),round(rng.uniform(.85,1.45),2)); occupied.append((x,y))
    for kind,n in (('rock',27),('fern',90)):
        for _ in range(n*20):
            if sum(p['id']==stat_id(kind) for p in out)>=n: break
            x=rng.randint(1200,6900); y=rng.randint(1400,7650)
            if trail(x,y) or hypot(x-4096,y-4096)<410 or height(x,y)<60: continue
            if any((abs(p['x']-x)<240 and abs(p['y']-y)<220) for p in out if p['id']==stat_id('cottage')): continue
            if any(hypot(p['x']-x,p['y']-y)<90 for p in out): continue
            add(kind,x,y,rng.randrange(360),round(rng.uniform(.7,1.6),2))
    return out


def cell(cx,cy,placements,id_count):
    name = 'Frostpine Village' if (cx,cy)==(0,0) else ''
    data = named(name)+sub('DATA',pack('Iii',0,cx,cy))+sub('RGNN',z(REGION))
    refs=[p for p in placements if p['x']//CELL==cx and p['y']//CELL==cy]
    data += sub('NAM0',pack('i',len(refs)))
    for p in refs:
        id_count+=1
        data+=sub('FRMR',pack('I',id_count))+named(p['id'])
        if p['scale']!=1: data+=sub('XSCL',pack('f',p['scale']))
        data+=sub('DATA',pack('6f',p['x'],p['y'],p['z'],0,0,p['heading_deg']*pi/180))
    return rec('CELL',data),id_count


def generate():
    records=[]
    records.append(rec('REGN',named(REGION)+sub('FNAM',z('Frostpine Coast'))+sub('WEAT',bytes((80,20,0,0,0,0,0,0,0,0)))+sub('CNAM',bytes((77,127,83,0)))))
    for index,name in enumerate(MATERIALS):
        records.append(rec('LTEX',named('fp_land_'+name.split('.')[0])+sub('INTV',pack('I',index))+sub('DATA',z('textures\\fantasy\\'+name))))
    for id,model in STATIC.items():
        records.append(rec('STAT',named(stat_id(id))+sub('MODL',z('fantasy\\'+model))))
    placements=make_placements()
    count=0
    for y in range(-1,2):
        for x in range(-1,2):
            new, count=cell(x,y,placements,count)
            records.append(new); records.append(land(x,y))
    assert count==len(placements)
    desc='Original small coastal fantasy village, forest road and ruined gate. Depends on OpenMW Game Template.'
    hedr = pack('fI32s256sI',1.3,0,b'Frostpine demo',desc.encode('ascii'),len(records))
    header = rec('TES3',sub('HEDR',hedr)+sub('MAST',z(MASTER))+sub('DATA',pack('Q',MASTER_BYTES)))
    return header+b''.join(records), dict(title='Frostpine Village',cell=[0,0],spawn=[4096,4096,256],cell_count=9,land_count=9,reference_count=count,materials=MATERIALS,records=len(records),placements=placements)


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__); ap.add_argument('--out',type=Path,default=HERE); args=ap.parse_args()
    args.out.mkdir(parents=True,exist_ok=True)
    addon,layout=generate()
    (args.out/'Frostpine.omwaddon').write_bytes(addon)
    (args.out/'placements.json').write_text(json.dumps(layout,indent=2)+'\n')
    print(len(addon),'bytes;',layout['records'],'records;',layout['reference_count'],'placed objects')
