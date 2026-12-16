"""Run with Python, NumPy and SciPy after extract_agnes.py in the same working directory."""

import glob
import json
import struct
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation as R

repo = Path(__file__).resolve().parents[1]
b = (repo / "art/miku/miku.glb").read_bytes()
length = struct.unpack_from("<I", b, 12)[0]
old = json.loads(b[20 : length + 20])


def array(i):
    a = old["accessors"][i]
    q = old["bufferViews"][a["bufferView"]]
    return np.frombuffer(
        b,
        dtype="<f",
        offset=28 + length + q.get("byteOffset", 0) + a.get("byteOffset", 0),
        count=a["count"] * dict(SCALAR=1, VEC3=3, VEC4=4)[a["type"]],
    ).reshape(a["count"], -1)


# Preserve the animated body and knee indices. Replace the hair chains with
# Agnes's secondary joints and append panels and sleeve sockets.
nodes = old["nodes"][:62]
nodes[0]["children"] = []


def pos(i):
    p = np.array(nodes[i]["translation"])
    for parent, n in enumerate(nodes):
        if i in n.get("children", []):
            return pos(parent) + p
    return p


bind = np.zeros((70, 3))
for i in [*range(52), 60, 61]:
    bind[i] = pos(i)
out = dict(
    asset=dict(version="2.0", generator="Veira • Agnes"),
    nodes=nodes,
    scene=0,
    scenes=[dict(nodes=[51, 70])],
    bufferViews=[],
    accessors=[],
    animations=[],
    images=[],
    textures=[],
    materials=[],
)
data = bytearray()


def view(b):
    i = len(out["bufferViews"])
    out["bufferViews"].append(dict(buffer=0, byteOffset=len(data), byteLength=len(b)))
    data.extend(b)
    data.extend(b"\0" * (-len(data) % 4))
    return i


def acc(v, integer=False):
    v = np.asarray(v, dtype="<u2" if integer else "<f4")
    v = v.reshape(len(v), -1)
    item = dict(
        bufferView=view(v.tobytes()),
        componentType=5123 if integer else 5126,
        count=len(v),
        type={1: "SCALAR", 2: "VEC2", 3: "VEC3", 4: "VEC4", 16: "MAT4"}[v.shape[1]],
    )
    if v.shape[1] <= 3:
        item.update(min=v.min(0).tolist(), max=v.max(0).tolist())
    out["accessors"].append(item)
    return len(out["accessors"]) - 1


bones = json.load(open("bones.json"))
src = np.load("asset.npz")


# Match ankle, knee, hip, shoulder and neck landmarks of the target rig.
def fit(p):
    x, y, z = p.T
    return np.stack(
        (
            x * 8.83,
            np.interp(
                y,
                [-0.00021, 0.0156, 0.0651, 0.1088, 0.1575, 0.1688, 0.21],
                [0, 0.124, 0.54, 1.016, 1.3652, 1.465, 1.82],
            ),
            z * 8.65
            + np.interp(
                y,
                [0, 0.0156, 0.0651, 0.1088, 0.1575, 0.1688],
                [0.076, 0.084, 0.0415, 0.058, 0.056, 0.055],
            ),
        ),
        1,
    )


def joint(i, name, parent, p):
    bind[i] = p
    n = dict(name=name, translation=(p - bind[parent]).tolist())
    if i < len(nodes):
        nodes[i] = n
    else:
        nodes.append(n)
    nodes[parent].setdefault("children", []).append(i)


def point(name):
    return fit(np.array([bones[name][1]]))[0]


for k in range(5):
    joint(52 + k, "Tail_%d" % k, 51 + k, point("Sp_Hi_Tail0_B_0%d" % k))
for s, side in enumerate("LR"):
    joint(57 + s, "Ear_" + side, 0, point("Ear_01_" + side))
joint(59, "Tie", 40, point("Sp_Ch_Tie0_F_00"))
panels = ["FLL", "L", "BL", "FRR", "R", "BR"]
for j, part in enumerate(panels):
    sign = 1 if j < 3 else -1
    joint(62 + j, "Coat_" + part, 51, np.array([sign * 0.093, 1.03, 0.012]))
for i, side in enumerate("LR"):
    joint(68 + i, "Cuff_" + side, 18 + 19 * i, bind[17 + 19 * i])


def bone(n):
    if n.startswith("Sp_Hi_CSkirt"):
        return 62 + panels.index(n.split("_")[3])
    if n.startswith("Sp_Hi_Tail"):
        return 52 + int(n[-1])
    if n.startswith("Ear_"):
        return 57 + int(n.endswith("R"))
    if n.startswith("Sp_Ch_Tie"):
        return 59
    if n.startswith("Sp_Ch_"):
        return 40
    if n.startswith("Sp_El_"):
        return 68 + int("_R_" in n)
    if n.startswith("Sp_Th_"):
        return 50 if "_R_" in n else 46
    if n in ["Hip", "Waist", "Spine", "Chest", "Neck"]:
        return dict(Hip=51, Waist=42, Spine=41, Chest=40, Neck=1)[n]
    for side, offset in [("L", 0), ("R", 1)]:
        if n.endswith("_" + side):
            k = n[:-2]
            if k in ["Arm", "ShoulderRoll", "Shoulder", "Elbow"]:
                return dict(Shoulder=20, ShoulderRoll=19, Arm=19, Elbow=18)[k] + 19 * offset
            if k in ["Thigh", "Knee", "Ankle_offset", "Toe_offset"]:
                return dict(Thigh=46, Knee=45, Ankle_offset=44, Toe_offset=43)[k] + 4 * offset
    return 0


nodes.append(dict(name="Agnes", mesh=0, skin=0))
ibm = np.tile(np.eye(4), (70, 1, 1))
ibm[:, 3, :3] = -bind
out["skins"] = [dict(joints=list(range(70)), skeleton=51, inverseBindMatrices=acc(ibm))]
# Mesh 1 repeats the entire body. Merge the three facial parts into one draw.
prims = []
for k, pat, name in [
    ("0", "bdy*diff", "Coat"),
    ("3", "*face_diff", "Face"),
    ("4", "*eye0", "Iris"),
    ("5", "*hair_diff", "Hair"),
    ("7", "*tail*diff", "Tail"),
]:
    file = glob.glob("textures/tex_*" + pat + ".png")[0]
    idx = len(prims)
    out["images"].append(
        dict(name=name, bufferView=view(open(file, "rb").read()), mimeType="image/png")
    )
    out["textures"].append(dict(source=idx))
    out["materials"].append(
        dict(
            name=name,
            doubleSided=True,
            pbrMetallicRoughness=dict(
                baseColorTexture=dict(index=idx),
                metallicFactor=0,
                roughnessFactor=0.93,
            ),
        )
    )
    A = {}
    allidx = []
    start = 0
    for tag in "326" if k == "3" else k:
        ix = src[tag + "idx"]
        uv = src[tag + "uv"]
        uv[:, 1] = 1 - uv[:, 1]
        split, indices = np.unique(
            np.c_[ix, uv, src[tag + "N"]].round(6), axis=0, return_inverse=True
        )
        allidx.append(start + indices.ravel()[src[tag + "tri"].ravel()])
        start += len(split)
        vi = split[:, 0].astype(int)
        v = src[tag + "v"][vi]
        p = fit(v)
        normal = split[:, 3:].copy()
        weights = np.zeros((len(p), 70))
        raw = src[tag + "w"][vi]
        for j, n in enumerate(src[tag + "names"]):
            if raw[:, j].max() > 0.00001:
                weights[:, bone(n)] += raw[:, j]
        if k == "0":
            for sign, offset in [(1, 0), (-1, 19)]:
                arm = weights[:, [17 + offset, 18 + offset, 19 + offset, 68 + offset // 19]].sum(1)
                f = np.clip(arm + weights[:, 20 + offset] * 0.25, 0, 1)[:, None]
                u = sign * v[:, 0]
                dist = np.interp(
                    u, [0, 0.0128, 0.0367, 0.0622, 0.0927], [-0.11, 0.0, 0.222, 0.444, 0.663]
                )
                axis = R.from_euler("z", -sign * 0.507)
                arm_pos = bind[19 + offset] + axis.apply(
                    np.c_[dist * sign, (v[:, 1] - 0.1575) * 8.55, (v[:, 2] + 0.0068) * 8.55]
                )
                arm_pos[:, 2] -= np.clip(dist * 4.0, 0, 1) * 0.012
                p = p * (1 - f) + arm_pos * f
                normal = normal * (1 - f) + axis.apply(normal) * f
                # Carry the long cuffs with the forearm instead of twisting them with the fingers.
                wrist = 68 + offset // 19
                sleeve = weights[:, wrist].copy()
                weights[:, wrist] = 0
                weights[:, 18 + offset] += sleeve
                blend = np.clip((u - 0.062) / 0.017, 0, 1)
                weights[:, wrist] = weights[:, 18 + offset] * blend
                weights[:, 18 + offset] *= 1 - blend
                # Redistribute knee weights across the gait rig's corrective joint.
                shin = 45 + 4 * (offset // 19)
                mask = (weights[:, shin] + weights[:, shin + 1] > 0.99) & (
                    abs(p[:, 1] - 0.54) < 0.098
                )
                dy = p[mask, 1] - 0.54
                amt = np.clip(dy / np.clip(0.058 + 0.43 * (p[mask, 2] - 0.006), 0.04, 0.094), -1, 1)
                weights[mask] = 0
                weights[mask, shin + 1] = np.maximum(amt, 0)
                weights[mask, shin] = np.maximum(-amt, 0)
                weights[mask, 60 + offset // 19] = 1 - abs(amt)
        normal /= np.maximum(1e-8, np.linalg.norm(normal, axis=1)[:, None])
        joints = np.argsort(-weights, axis=1)[:, :4]
        vals = np.take_along_axis(weights, joints, axis=1)
        vals /= vals.sum(1, keepdims=True)
        for key, val in dict(
            POSITION=p, NORMAL=normal, TEXCOORD_0=split[:, 1:3], JOINTS_0=joints, WEIGHTS_0=vals
        ).items():
            A.setdefault(key, []).append(val)
    prims.append(
        dict(
            material=idx,
            indices=acc(np.concatenate(allidx), True),
            attributes={key: acc(np.vstack(val), key == "JOINTS_0") for key, val in A.items()},
        )
    )
out["meshes"] = [dict(name="Agnes", primitives=prims)]
for anim in old["animations"]:
    name = anim["name"]
    dst = dict(name=name, channels=[], samplers=[])
    out["animations"].append(dst)

    def track(j, path, t, val):
        dst["channels"].append(dict(sampler=len(dst["samplers"]), target=dict(node=j, path=path)))
        dst["samplers"].append(dict(input=acc(t), output=acc(val)))

    thighs = {}
    for channel in anim["channels"]:
        j = channel["target"]["node"]
        path = channel["target"]["path"]
        if 52 <= j < 60:
            continue
        sam = anim["samplers"][channel["sampler"]]
        t = array(sam["input"])
        val = array(sam["output"])
        track(j, path, t, val)
        if j in [46, 50] and path == "rotation":
            thighs[j] = (t[:, 0], R.from_quat(val).as_rotvec()[:, 0])
    times = np.linspace(0, max(k[0][-1] for k in thighs.values()), 41)
    phi = times / times[-1] * np.pi * 2
    strength = dict(idle=0.045, walk=0.38, run=0.75, sprint=1.0, launch=1.0).get(name, 0.3)

    def rotate(j, x=0, y=0, z=0):
        track(
            j,
            "rotation",
            times,
            R.from_euler("xyz", np.stack(np.broadcast_arrays(x, y, z, phi)[:3], axis=1)).as_quat(),
        )

    for j in range(5):
        rotate(
            52 + j,
            strength * (0.56 if j == 0 else 0.13)
            + (0.035 + 0.045 * strength) * np.sin(2 * phi - 0.71 * j),
            0,
            (0.046 + 0.096 * strength) * np.sin(phi - 0.54 * j),
        )
    for j in range(2):
        rotate(
            57 + j, -0.14 * strength + 0.044 * np.cos(2 * phi + j), 0, 0.05 * np.sin(phi + 0.7 * j)
        )
        rotate(68 + j, -0.016 * np.cos(phi), 0, 0.03 * np.sin(2 * phi + j))
    rotate(59, -0.15 * strength, 0.08 * np.sin(phi), 0.11 * np.sin(phi))
    for j in range(6):
        travel = np.interp(times, *thighs[46 if j < 3 else 50])
        pitch = [
            np.minimum(travel, 0) * 0.91 - 0.035,
            travel * 0.39 + 0.12 * strength,
            np.maximum(0, travel) * 0.61 + 0.22 * strength,
        ][j % 3]
        rotate(
            62 + j,
            pitch + 0.03 * np.sin(phi * 2 - j),
            0,
            (1 if j < 3 else -1) * (0.034 + strength * 0.092),
        )
out["buffers"] = [dict(byteLength=len(data))]
h = json.dumps(out, separators=(",", ":")).encode()
h += b" " * (-len(h) % 4)
(repo / "art/agnes/agnes.glb").write_bytes(
    struct.pack("<4sIII4s", b"glTF", 2, 28 + len(h) + len(data), len(h), b"JSON")
    + h
    + struct.pack("<I4s", len(data), b"BIN\0")
    + data
)
