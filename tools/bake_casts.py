"""Bake the original Veira choreography to a native Godot AnimationLibrary.
python tools/bake_casts.py AnimationLibrary_Godot_Standard.gltf /path/to/godot
Uses numpy/scipy and the same CC0 Quaternius revision as tools/miku.py.
"""
from pathlib import Path
import hashlib, json, struct, subprocess, sys, tempfile
import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.spatial.transform import Rotation as R, RotationSpline, Slerp

# Shoulder-relative key poses: wrist (cm), elbow guide, finger line, palm
# normal, grip. Positive lateral is away from the torso for either hand.
ARM = {
    # Low, back, gather, reach and counterbalance.
    "fall": ((10,-40, 4), ( 1,-4,-3), ( 1,-7, 2), (-4, 0, 1), .75),
    "dip":  ((23,-32,-9), ( 3,-4,-4), ( 2,-2, 4), (-2, 3, 1), .55),
    "coil": ((35,-19,-7), ( 5,-4,-6), ( 1, 1, 4), (-1, 5, 1), .74),
    "trail":((18,-29,-24),( 2,-2,-5), ( 1,-4,-1), (-1,-2, 2), .34),
    "check":((20,-25,-14),( 2,-1,-5), (-1,-4, 2), (-2,-3, 2), .56),
    "rear": ((31,-19,-23),( 2,-3,-5), ( 3,-1,-3), (-1,-5, 1), .18),
    "fan":  ((42, -4,-9), ( 2,-3,-5), ( 4, 1,-1), ( 0,-4, 3), .05),
    "rise": ((36, 16, 5), ( 6,-2,-3), ( 2, 4, 3), (-4, 2, 0), .23),
    "crown":((15, 40, 7), ( 5, 2,-3), (-2, 5, 1), (-4, 3, 1), .07),
    "sky":  (( 2, 41,11), ( 4, 1,-2), (-3, 4, 3), (-1, 4, 1), .26),
    "high": ((23, 31,-9), ( 5, 1,-4), (-1, 5, 1), (-4, 2, 2), .41),
    "back": ((26, 20,-17),( 4, 0,-6), (-1, 3, 3), (-3, 3, 1), .79),
    "fist": ((30,  7,-18),( 4,-2,-5), (-1, 3, 4), (-2, 4, 0), .90),
    "cup":  ((12,-14,22), ( 4,-4,-1), (-1, 2, 4), (-1, 5, 0), .60),
    "guard":(( 1,  8,25), ( 5,-4,-1), (-1, 5, 1), (-1, 0, 4), .38),
    "ward": ((-3, 15,33), ( 4,-4, 0), (-1, 4, 3), (-2, 0, 4), .27),
    "reach":((11,  5,42), ( 5,-4, 0), ( 1, 2, 4), (-1,-3, 4), .11),
    "guide":((22,  9,30), ( 4,-3, 0), (-1, 4, 3), (-3,-1, 4), .41),
    "open": ((33,  3,26), ( 5,-4, 0), ( 2, 4, 3), (-1,-3, 4), .09),
    "wide": ((40,  7,15), ( 5,-4,-1), ( 4, 2, 4), (-1,-3, 4), .05),
    "push": ((25,  7,37), ( 4,-4, 0), ( 2, 4, 3), (-1,-2, 5), .02),
    "down": ((25, -9,34), ( 4,-4,-1), ( 2, 1, 4), (-1,-3, 3), .14),
    "lash": ((18, 19,36), ( 5, 0,-1), ( 2, 1, 4), (-1,-4, 3), .04),
    "pierce":((19, 3,40), ( 3,-2, 0), ( 1, 0, 5), (-2,-3, 1), .04),
    "lower":((29,-23,18), ( 3,-4,-1), ( 3,-2, 4), (-2,-4, 2), .27),
    "turn": ((17,-26,15), ( 4,-3,-3), (-1,-1, 5), (-4, 0, 1), .47),
    "scoop":((25,-12,28), ( 3,-4,-1), ( 1, 2, 5), (-1, 5, 0), .38),
    "lift": ((24, 17,33), ( 4,-4, 0), ( 1, 5, 3), (-3, 2, 0), .16),
    "sling":((19, 23,18), ( 5,-4, 0), (-1, 5, 1), (-4, 2, 1), .65),
    "drive":((22, -4,39), ( 4,-3, 0), ( 1, 4, 3), (-1,-1, 5), .06),
    "hover":(( 8,  8,37), ( 4,-3, 0), (-1, 4, 3), (-4, 0, 3), .22),
}
# The first second of each clip is remapped to its gameplay windup. Remaining
# keys are in real seconds from contact. Yaw/pitch/bank in degrees; hip shift,
# height and advance in cm. Both arms are keyed independently.
HOME = (0,-13, 9, 0, .4,98, 2, "fall","fall")
SETTLE = (-9, 7, 0, 0,97, 3, "turn","fall")
CLIPS = {
    # Flames opens low and out. Frostbite rolls a cupped hand from the sky.
    # Sparks breaks from a high elbow with a sharply delayed off-hand.
    "Flames":[
        (.37,-18,14,  8,-4,91,-1, "coil","cup"),
        (.68, -7, 7,  5,-6,89, 1, "scoop","guide"),
        (1,   27,19, -8, 0,87,10, "drive","trail")],
    "Frostbite":[
        (.29,-19,10,  5,-3,92,-1, "coil","cup"),
        (.62,-27,-6, -9,-7,93,-4, "high","ward"),
        (.82,  9, 5, -8,-3,92, 3, "lift","guide"),
        (1,   33,15, -3, 1,90, 8, "down","open")],
    "Sparks":[
        (.41,-27, 8, -9,-5,91,-2, "fist","turn"),
        (.69,-12, 0,-12,-6,92, 1, "rise","cup"),
        (1,   21,12, -9,-2,90, 8, "lash","check")],
    # Throw over the shoulder, rising snap, large bilateral scoop,
    # backhand sweep and high diagonal spear cast.
    "Firebolt":[
        (.23,-23,12,  5,-3,94,-2, "dip","cup"),
        (.48,-46, 1,-10,-8,89,-6, "fist","guide"),
        (.68,-50,-9,-15,-9,90,-7, "back","reach"),
        (.80,-15,-4, -9,-6,90,-3, "high","guide"),
        (1,   39,23,  9, 3,85,13, "push","trail"),
        (1.09,45,29, 13, 6,84,16, "down","rear"),
        (1.23,31,20,  6, 4,88,10, "lower","check"),
        (1.43, 9,10, -3, 1,93, 5, "turn","dip"),
        (1.60,*SETTLE)],
    "Ice_Spike":[
        (.29,-24, 9,  7,-5,91,-4, "rear","cup"),
        (.57,-32,23, 17,-9,83,-4, "dip","ward"),
        (.79, -8,23,  8,-6,84, 2, "scoop","guide"),
        (1,   35,10, -9, 3,92,11, "lift","trail"),
        (1.08,38, 4,-12, 4,93,13, "rise","lower"),
        (1.25,22,10, -8, 2,91, 8, "guide","dip"),
        (1.43, 2,15,  1,-2,92, 3, "cup","turn"),
        (1.60,*SETTLE)],
    "Fireball":[
        (.19,-12,17,  2,-3,91,-2, "dip","dip"),
        (.39,-17, 6,  3,-6,87,-6, "fan","open"),
        (.57,-29,-9, -6,-8,90,-8, "rise","guide"),
        (.76,-32,-8, -8,-7,86,-7, "sling","ward"),
        (.87, -4, 4, -5,-3,84, 0, "guide","guide"),
        (1,   21,26, -4, 1,82,13, "push","reach"),
        (1.10,25,32,  3, 2,81,16, "open","down"),
        (1.27,10,17,  7,-3,86, 7, "lower","lower"),
        (1.52, 4,13,  1,-1,92, 3, "turn","turn"),
        (1.71,*SETTLE)],
    "Chain_Lightning":[
        (.23,-18,16,  6,-3,90,-2, "turn","scoop"),
        (.49,-31, 4, -6,-7,87,-5, "sling","reach"),
        (.67,-36, 0,-12,-7,88,-4, "rise","open"),
        (.82, -4, 4,-17,-5,89, 1, "wide","lower"),
        (1,   25,16, -9, 1,87, 9, "open","rear"),
        (1.09,49,22, 10, 8,85,13, "reach","fan"),
        (1.21,46,16, 13, 6,88,10, "ward","rear"),
        (1.40,13, 9,  3, 2,93, 4, "cup","dip"),
        (1.59,*SETTLE)],
    "Icy_Spear":[
        (.21,-21,14,  7,-3,92,-2, "coil","cup"),
        (.39,-43, 0, -8,-7,91,-6, "rise","guide"),
        (.62,-53,-9,-18,-9,92,-7, "crown","reach"),
        (.77,-46,-6,-15,-8,91,-4, "crown","reach"),
        (.87, -9, 4,-10,-3,88, 3, "lash","open"),
        (1,   39,26,  9, 4,82,15, "pierce","trail"),
        (1.11,43,33, 15, 7,80,17, "lower","fan"),
        (1.28,27,22,  8, 5,86,11, "down","trail"),
        (1.50, 7,13, -2, 1,92, 4, "turn","dip"),
        (1.72,*SETTLE)],
    # Rituals: a deep inhale, a suspended apex, then opposed explosions.
    "Fire_Storm":[
        (.13,-10,21,  4,-3,89,-1, "turn","turn"),
        (.27,-17,32,  3,-5,80,-3, "cup","scoop"),
        (.41,-19,24, -2,-5,83,-4, "coil","open"),
        (.55,-10, 3, -6,-3,90,-3, "fan","rise"),
        (.70,  2,-9, -3, 0,94, 0, "crown","sky"),
        (.83,  5,-7,  0, 1,94, 2, "sky","sky"),
        (.91,  7,10,  2, 1,87, 7, "rise","rise"),
        (1,    5,30,  2, 1,77,11, "lower","lower"),
        (1.10, 0,37,  0, 0,74,13, "dip","dip"),
        (1.28, 1,22,  0, 0,81, 8, "rear","rear"),
        (1.52, 6, 5, -3, 1,87, 3, "fan","fan"),
        (1.76,-4, 7,  0, 0,91, 2, "lower","lower"),
        (1.97,*SETTLE)],
    "Lightning_Storm":[
        (.15,-18,16,  8,-4,92,-2, "dip","cup"),
        (.35,-30, 6,  9,-7,86,-6, "rear","rise"),
        (.56,-17,-7, -7,-5,91,-7, "high","wide"),
        (.73,-13,-5, -6,-5,88,-6, "sling","ward"),
        (.86, -7,12, -2,-4,81, 0, "guard","guard"),
        (1,   17,24, -7, 0,80,10, "reach","hover")],
}
# Delayed accents: a long sweep, a rolling wrist, three staccato kicks, a
# two-handed pulse. The final key reconnects to contact (loop point = 1).
LOOPS = {
    "Flames":[(.16,"open","check"),(.49,"down","trail"),(.75,"push","trail"),(1.35,"open","check"),(1.87,"down","trail")],
    "Frostbite":[(.24,"drive","guide"),(.66,"open","check"),(1.18,"push","guide"),(1.62,"down","guide")],
    "Sparks":[(.12,"push","turn"),(.33,"lash","check"),(.57,"open","check"),(.70,"lash","turn"),(1.01,"push","turn"),(1.52,"lash","check"),(1.67,"open","turn")],
    "Lightning_Storm":[(.22,"push","ward"),(.55,"reach","hover"),(.89,"push","reach"),(1.25,"reach","hover"),(1.58,"push","ward"),(1.82,"reach","reach")],
}

def rot(axis, value):
    return R.from_euler(axis, value, degrees=True).as_matrix()

def unit(v):
    return v / max(1e-10,np.linalg.norm(v))

def point(before, after):
    u, v = unit(before), unit(after)
    return R.from_quat([*np.cross(u,v),1 + u@v]).as_matrix()

def plane(direction, normal):
    x = unit(np.array(direction))
    z = unit(np.cross(x,normal))
    return np.stack((x,np.cross(z,x),z),axis=1)

def hinge(goal, pole, a, b):
    # Two rigid segments; no stretching or axis scaling in the resulting clips.
    d = unit(goal)
    span = min(np.linalg.norm(goal),a+b-.001)
    h = (a*a-b*b+span*span)/(2*span)
    p = unit(pole-d*(d@pole))
    k = d*h+p*np.sqrt(max(0,a*a-h*h))
    return k, d*span-k

def mirror(side, v):
    return np.array([side*v[0],v[1],v[2]])

def load_source(path):
    # Extract the left hand of Spell_Simple; reflect it for the casting arm.
    src=path.read_bytes()
    buf=path.with_suffix(".bin").read_bytes()
    assert hashlib.sha256(src).hexdigest()=="0ff075c7ad6855c5c2c37a171592ee8f0d6ab2f58259e2be77a9b63dd8027765"
    assert hashlib.sha256(buf).hexdigest()=="6e65377d81558333c4093dbb144a48fd19019343d82b1a3a7992a98ec0e0543c"
    d=json.loads(src)
    bones=d["nodes"]
    parent={c:i for i,b in enumerate(bones) for c in b.get("children",[])}
    def read(index):
        a=d["accessors"][index]
        view=d["bufferViews"][a["bufferView"]]
        size=a["count"]*{"SCALAR":1,"VEC3":3,"VEC4":4}[a["type"]]
        return np.frombuffer(buf,"<f4",size,view.get("byteOffset",0)+a.get("byteOffset",0)).reshape(a["count"],-1)
    def channel(name,index,kind="rotation"):
        clip=next(c for c in d["animations"] if c["name"]=="Spell_Simple_"+name)
        ch=next(c for c in clip["channels"] if c["target"]==dict(node=index,path=kind))
        samp=clip["samplers"][ch["sampler"]]
        return read(samp["input"])[:,0],read(samp["output"])
    rest=[R.from_quat(b.get("rotation",[0,0,0,1])).as_matrix() for b in bones]
    def local(index, name):
        _, keys=channel(name,index)
        base=np.eye(3)
        p=parent[index]
        while True:
            base=rest[p]@base
            if p not in parent: break
            p=parent[p]
        delta=base@R.from_quat(keys).as_matrix()@rest[index].T@base.T
        return rot("z",-29.1)@delta@rot("z",29.1)
    grips={}
    for i in range(2,17):
        shut=local(i,"Enter")[0]
        open_hand=local(i,"Idle_Loop")[0]
        shoot=local(i,"Shoot")
        flare=shoot[len(shoot)//4]
        relax=local(i,"Exit")[-1]
        grips[i]=Slerp([0,.27,.87,1],R.from_matrix([flare,open_hand,shut,relax]))
    t,hips=channel("Idle_Loop",51,"translation")
    chest=R.from_matrix(local(40,"Idle_Loop")).as_euler("YXZ",degrees=True)
    offsets=np.column_stack((chest,hips*100))
    return grips,PchipInterpolator(t,offsets-offsets[0]),float(t[-1])

def read_rig():
    raw=Path("art/miku/miku.glb").read_bytes()
    gltf=json.loads(raw[20:20+struct.unpack_from("<I",raw,12)[0]])
    bones=gltf["nodes"][:62]
    offsets=np.array([b["translation"] for b in bones])
    parents={c:i for i,b in enumerate(bones) for c in b.get("children",[])}
    return [b["name"] for b in bones],offsets,parents

def make_arm(pose,side):
    wrist,guide,line,normal,curl=ARM[pose]
    index=17 if side==1 else 36
    u,v=rest[index+1],rest[index]
    limb,fore=hinge(mirror(side,wrist)*.01,mirror(side,guide),np.linalg.norm(u),np.linalg.norm(v))
    hand=plane(mirror(side,line),mirror(side,normal)) @ plane(mirror(side,[.94,-.36,0]),mirror(side,[-.36,-.94,0])).T
    wrist_limit=point(hand@v,fore)
    flex=R.from_matrix(wrist_limit).as_rotvec()
    hand=R.from_rotvec(flex*max(0.,1.-1.07/max(.001,np.linalg.norm(flex)))).as_matrix()@hand
    # Roll the sleeve with the hand rather than twisting a disconnected wrist.
    return point(u,limb),point(hand@v,fore)@hand,hand

def ease(a):
    x=np.clip(a,0,1)
    return x*x*(3-2*x)

def bake(name,rows):
    loop=name in LOOPS
    contact=next(k for k in rows if k[0]==1)
    rows=[HOME,*rows]
    if loop:
        for tick,r,l in LOOPS[name]:
            accent=(1-np.cos(tick*2*np.pi/period))*.5
            yaw,pitch,bank,x,h,z=contact[1:7]
            rows.append((1+tick,yaw-13*accent,pitch-8*accent,bank+6*accent,x-4*accent,h+3*accent,z-5*accent,r,l))
        rows.append((1+period,*contact[1:]))
    keys=np.array([a[0] for a in rows])
    times=np.unique(np.round(np.r_[keys,np.arange(0,1,.04),np.arange(1,keys[-1],1/30)],6))
    times=np.clip(times,0,keys[-1])
    curves=PchipInterpolator(keys,[row[1:7] for row in rows])
    body=curves(times)
    if loop:
        after=times>1
        body[after]+=breath(times[after]-1)
    pose=np.tile(np.eye(3),(len(times),62,1,1))
    for side,wrist,column in [(-1,36,7),(1,17,8)]:
        names=[row[column] for row in rows]
        arms=np.stack([make_arm(label,side) for label in names])
        for i in range(3):
            pose[:,wrist+2-i]=RotationSpline(keys,R.from_matrix(arms[:,i]))(times).as_matrix()
        curl=PchipInterpolator(keys,[ARM[label][4] for label in names])(times)
        mirror_x=np.diag([side,1,1])
        for j in reversed(range(2,17)):
            f=j+wrist-17
            grip=grips[j](np.clip(curl+(.075 if j in [8,9,10] else 0),0,1)).as_matrix()
            pose[:,f]=pose[:,parent[f]] @ mirror_x @ grip @ mirror_x
    strong=name in ["Fire_Storm","Lightning_Storm","Fireball","Icy_Spear"]
    # Weight is caught on the left foot. The back foot takes a small bracing
    # step out, holds through the lunge and steps home during the recovery.
    for i,(t,r) in enumerate(zip(times,body)):
        yaw,pitch,bank,x,h,z=r
        a=pose[i]
        a[51]=rot("YXZ",(yaw*.28-8,pitch*.20,bank*.20))
        for bone,factor in [(42,.51),(41,.80),(40,1.0)]:
            a[bone]=rot("YXZ",(yaw*factor,pitch*factor,bank*factor))
        a[1]=rot("YXZ",(yaw*.34,pitch*.65-2,bank*.48))
        a[0]=rot("YXZ",(yaw*.08,pitch*.28+1,bank*.20))
        for side,shoulder in [(-1,39),(1,20)]:
            arm=a[shoulder-1]@rest[shoulder-2]
            shrug=np.clip(arm[1]*68,-4,12)
            a[shoulder]=a[40] @ rot("z",side*shrug) @ rot("y",-side*arm[2]*36)
        # Keep heels level against the same floor as the locomotion clips.
        brace=ease(t/.48)
        if not loop: brace*=ease((keys[-1]-t)/.32)
        hip=np.array([x,h,z])*.01
        for side,foot,cap in [(1,44,60),(-1,48,61)]:
            back=side<0
            lift=np.sin(brace*np.pi)*(.058 if back else .021)
            step=(.15 if strong else .11) if back else (.08 if strong else .05)
            target=np.array([side*(.091+step*brace),.08644+lift,(-.046 if back else .115)+side*brace*(.087 if back else .075)])
            ankle=target-hip-a[51]@rest[foot+2]
            thigh,shin=hinge(ankle,np.array([side*(.16+brace*.29),0,1]),np.linalg.norm(rest[foot+1]),np.linalg.norm(rest[foot]))
            a[foot+2]=point(rest[foot+1],thigh)
            a[foot+1]=point(rest[foot],shin)
            a[cap]=a[foot+2]@R.from_rotvec(.5*R.from_matrix(a[foot+2].T@a[foot+1]).as_rotvec()).as_matrix()
            a[foot]=a[foot-1]=rot("y",side*(9.75+brace*(14 if back else 6)))
        # Inertial follow-through progresses down both hair chains. The roots
        # stay back during the draw so they don't mask the elbow silhouette.
        for side,start in [(-1,52),(1,56)]:
            for j in range(4):
                lag=.07+j*.070
                old=curves(max(t-lag,0))
                drag=np.clip((yaw-old[0])*.29-(x-old[3])*.9,-26,26)
                whip=np.clip((pitch-old[1])*.38+(z-old[5])*.80,-18,36)
                pressure=brace*(12 if strong else 8)
                if loop and t>=1:
                    k=ease((t-1)/.32)
                    drag=(1-k)*drag+k*6*np.sin((t-1)*np.pi*4/period-j*.61)
                    whip=(1-k)*whip+k*7*np.sin((t-1)*np.pi*6/period-j*.61)
                if not loop and name=="Fire_Storm":
                    pressure+=31*np.exp(-((t-1.10-.048*j)/.20)**2)
                spread=side*((5 if j==0 else 8)+pressure*.28)
                a[start+j]=rot("z",spread+drag*(.62+.07*j))@rot("x",max(2,8+pressure+whip))
    # Close the loop with matching tangents, even after the initial impulse.
    if loop:
        first=np.argmin(abs(times-1))
        blend=ease((times-(times[-1]-.28))/.28)
        for j in np.nonzero(blend>0)[0]:
            src=R.from_matrix(pose[j])
            delta=(src.inv()*R.from_matrix(pose[first])).as_rotvec()
            pose[j]=(src*R.from_rotvec(delta*blend[j])).as_matrix()
        body[-1]=body[first]
    tracks=[("position_3d","hips",body[:,3:6]*.01)]
    for i,bone in enumerate(rig):
        rot3=pose[:,i]
        if i in parent: rot3=pose[:,parent[i]].transpose(0,2,1)@rot3
        q=R.from_matrix(rot3).as_quat()
        for k in range(1,len(q)):
            if q[k]@q[k-1]<0: q[k]*=-1
        tracks.append(("rotation_3d",bone,q))
    return times,tracks

def simplify(times,v):
    # Bound translation error to 0.6 mm and rotation to about half a degree.
    rotation=v.shape[1]==4
    keep=[0]
    def split(a,b):
        if b<=a+1: return
        f=((times[a+1:b]-times[a])/(times[b]-times[a]))[:,None]
        pred=v[a]+f*(v[b]-v[a])
        if rotation: pred/=np.maximum(1e-6,np.linalg.norm(pred,axis=1,keepdims=True))
        err=np.linalg.norm(pred-v[a+1:b],axis=1)
        if err.max()<(.004 if rotation else .0006): return
        mid=a+1+int(err.argmax())
        split(a,mid)
        keep.append(mid)
        split(mid,b)
    split(0,len(v)-1)
    keep.append(len(v)-1)
    return np.column_stack((times[keep],np.ones(len(keep)),v[keep])).ravel()

def save(godot, output="res://art/miku/casting.res"):
    lines=['[gd_resource type="AnimationLibrary" format=3]']
    index=[]
    for name,rows in CLIPS.items():
        t,tracks=bake(name,rows)
        lines.extend([f'[sub_resource type="Animation" id="Cast_{name}"]',f'resource_name = "{name}"',f'length = {t[-1]:.6f}'])
        for i,(kind,bone,values) in enumerate(tracks):
            keys=",".join(f"{n:.7g}" for n in simplify(t,values))
            lines.extend([f'tracks/{i}/type = "{kind}"',f'tracks/{i}/path = NodePath("Skeleton3D:{bone}")',f'tracks/{i}/keys = PackedFloat32Array({keys})'])
        index.append(f'&"{name}": SubResource("Cast_{name}")')
    lines.extend(["[resource]","_data = {",",\n".join(index),"}"])
    with tempfile.TemporaryDirectory() as tmp:
        f=Path(tmp)/"clips.tres"
        f.write_text("\n".join(lines)+"\n")
        converter=Path(tmp)/"compress.gd"
        converter.write_text('''extends SceneTree
func _initialize():
    var library = load(OS.get_cmdline_user_args()[0])
    if not library or library.get_animation_list().size()!=int(OS.get_cmdline_user_args()[1]):
        quit(1)
        return
    quit(ResourceSaver.save(library,OS.get_cmdline_user_args()[2],ResourceSaver.FLAG_COMPRESS))
''')
        subprocess.run([godot,"--headless","--path",".","-s",str(converter),"--",str(f),str(len(CLIPS)),output],check=True)

if __name__=="__main__":
    rig,rest,parent=read_rig()
    grips,breath,period=load_source(Path(sys.argv[1]))
    save(sys.argv[2])
