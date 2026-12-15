"""Rebuild the mobile GLB from the attributed CC BY model and CC0 motion pack.
Usage: python tools/miku.py /tmp/az.glb /tmp/ual/AnimationLibrary_Godot_Standard.gltf
Requires numpy and scipy. Source revisions in CREDITS.txt.
"""

from pathlib import Path
import numpy as np
import sys, struct, json, hashlib
from scipy.spatial.transform import Rotation as R, Slerp


class Doc:
    def __init__(self, f):
        b = open(f, "rb").read()
        if f.endswith(".glb"):
            jlen = struct.unpack_from("<I", b, 12)[0]
            self.d = json.loads(b[20 : 20 + jlen])
            self.b = b[28 + jlen :]
        else:
            self.d = json.loads(b)
            self.b = open(f[:-4] + "bin", "rb").read()
        self.nodes = self.d["nodes"]
        self.names = [n.get("name") for n in self.nodes]
        self.parent = {
            j: i for i, n in enumerate(self.nodes) for j in n.get("children", [])
        }
        self.rest = self.pose()

    def arr(self, i):
        a = self.d["accessors"][i]
        v = self.d["bufferViews"][a["bufferView"]]
        return np.frombuffer(
            self.b,
            dtype={5126: "<f", 5123: "<H", 5121: "B", 5125: "<I"}[a["componentType"]],
            offset=v.get("byteOffset", 0) + a.get("byteOffset", 0),
            count=a["count"]
            * dict(SCALAR=1, VEC2=2, VEC3=3, VEC4=4, MAT4=16)[a["type"]],
        ).reshape(a["count"], -1)

    def pose(self, frame={}):
        result = {}

        def tr(i):
            if i in result:
                return result[i]
            n = self.nodes[i]
            m = np.eye(4)

            def val(key, default):
                return frame.get((i, key), n.get(key, default))

            m[:3, -1] = val("translation", [0] * 3)
            m[:3, :3] = R.from_quat(val("rotation", [0, 0, 0, 1])).as_matrix() * val(
                "scale", [1] * 3
            )
            if "matrix" in n:
                m = np.array(n["matrix"]).reshape(4, 4).T
            result[i] = tr(self.parent[i]) @ m if i in self.parent else m
            return result[i]

        return np.stack([tr(i) for i in range(len(self.nodes))])


# Node and material indices below refer to these exact source revisions.
if len(sys.argv) != 3:
    raise SystemExit(__doc__)
for file, expected in [
    (Path(sys.argv[1]), "65a6716e561dd9def97d7ed0c4d1ec6519f9ad51177485c9a12ad6110370750f"),
    (Path(sys.argv[2]), "0ff075c7ad6855c5c2c37a171592ee8f0d6ab2f58259e2be77a9b63dd8027765"),
    (Path(sys.argv[2]).with_suffix(".bin"), "6e65377d81558333c4093dbb144a48fd19019343d82b1a3a7992a98ec0e0543c"),
]:
    if hashlib.sha256(file.read_bytes()).hexdigest() != expected:
        raise ValueError(f"{file} differs from the version specified in CREDITS.txt")

a = Doc(sys.argv[1])
u = Doc(sys.argv[2])
out = dict(
    asset=dict(
        version="2.0",
        generator="Veira",
        copyright="Miku Hatsune - VOCALOID - RIGGED by AZRAEL3D, CC BY 4.0. Hatsune Miku (c) Crypton Future Media. Motion by Quaternius, CC0. See CREDITS.txt.",
    ),
    scene=0,
    scenes=[dict(nodes=[51, 60])],
    nodes=[],
    bufferViews=[],
    accessors=[],
    animations=[],
    images=[],
    textures=[],
    materials=a.d["materials"],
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


for i, img in enumerate(a.d["images"]):
    v = a.d["bufferViews"][img["bufferView"]]
    o = v["byteOffset"]
    out["images"].append(
        dict(
            bufferView=view(a.b[o : o + v["byteLength"]]),
            mimeType=img["mimeType"],
            name="Miku_%02d" % i,
        )
    )
out["textures"] = [dict(source=t["source"]) for t in a.d["textures"]]
# Replace the source control rig with just the deformation hierarchy.
# Both bind poses use +Z forward. Rest transforms below use world-aligned axes.
src = [
    154,
    98,
    220,
    218,
    216,
    211,
    209,
    207,
    193,
    191,
    189,
    202,
    200,
    198,
    229,
    227,
    225,
    234,
    185,
    127,
    123,
    267,
    265,
    263,
    259,
    257,
    255,
    241,
    239,
    237,
    250,
    248,
    246,
    277,
    275,
    273,
    282,
    187,
    112,
    106,
    147,
    93,
    91,
    7,
    9,
    177,
    23,
    33,
    35,
    179,
    49,
    2,
]
bind = a.rest[src, :3, 3].copy()
bind[51] = [0, 1.025, 0.023]
parents = [u.parent[i] for i in range(52)]
parents[51] = -1
names = [n.replace("DEF-", "").replace(".", "_") for n in u.names[:52]]
for side in [-1, 1]:
    for k in range(4):
        parents.append(len(parents) - 1 if k else 0)
        names.append("Tail%s_%d" % ("L" if side > 0 else "R", k))
        bind = np.vstack(
            [
                bind,
                [
                    side * [0.095, 0.174, 0.19, 0.2][k],
                    [1.628, 1.38, 1.10, 0.83][k],
                    [-0.066, -0.108, -0.14, -0.17][k],
                ],
            ]
        )
for i, parent in enumerate(parents):
    node = dict(
        name=names[i],
        translation=(bind[i] - (bind[parent] if parent >= 0 else 0)).tolist(),
    )
    kids = [j for j, p in enumerate(parents) if p == i]
    if kids:
        node["children"] = kids
    out["nodes"].append(node)
inv = np.tile(np.eye(4), (60, 1, 1))
inv[:, 3, :3] = -bind
out["skins"] = [dict(joints=list(range(60)), skeleton=51, inverseBindMatrices=acc(inv))]
out["nodes"].append(dict(name="Miku", mesh=0, skin=0))
rename = {j: i for i, j in enumerate(src)}
rename.update({180: 46, 181: 50, 176: 45, 178: 49, 182: 19, 183: 38, 184: 18, 186: 37})
for j in [196, 205, 214, 223]:
    rename[j] = 17
for j in [244, 253, 262, 271]:
    rename[j] = 36


def unit_arm(sign):
    return np.array([0.872 * sign, -0.487, -0.041])


primitives = []
for n in a.nodes:
    if "mesh" not in n:
        continue
    for p in a.d["meshes"][n["mesh"]]["primitives"]:
        at = p["attributes"]
        m = p["material"]
        # The source decal has lost its alpha channel and renders as a red square.
        if m == 4:
            continue
        v = a.arr(at["POSITION"]).copy()
        weights = np.zeros((len(v), 60))
        if m in [15, 16]:
            # Four smoothly blended bones along each formerly rigid ponytail.
            segment = np.clip((1.62 - v[:, 1]) / 0.27, 0, 3)
            for k in range(4):
                weights[:, 52 + 4 * (m - 15) + k] = np.maximum(0, 1 - abs(segment - k))
        elif "skin" in n:
            js = np.array(a.d["skins"][n["skin"]]["joints"])[a.arr(at["JOINTS_0"])]
            ws = a.arr(at["WEIGHTS_0"])
            for j in np.unique(js):
                if not ws[js == j].any():
                    continue
                weights[:, rename[j]] += np.sum(ws * (js == j), axis=1)
        elif m == 14:
            weights[:, 51] = 1
        elif m == 11:
            weights[:, 40] = np.clip((v[:, 1] - 1.12) / 0.18, 0, 1)
            weights[:, 41] = 1 - weights[:, 40]
        else:
            weights[:, 0] = 1
        # Sleeves and skin must use the same bend at the elbow.
        if m in [1, 13]:
            for sign, offset in [(1, 0), (-1, 19)]:
                arm = (v[:, 0] * sign > 0.142) & (v[:, 1] > 1.065)
                blend = np.clip(
                    ((v[arm] - bind[19 + offset]) @ unit_arm(sign) - 0.175) / 0.088,
                    0.0,
                    1.0,
                )
                weights[arm] = 0
                weights[arm, 18 + offset] = blend
                weights[arm, 19 + offset] = 1 - blend
        if m == 14:
            # Follow the advancing leg around the front while keeping the waist fixed.
            hem = np.clip((1.03 - v[:, 1]) / 0.117, 0, 1)
            wleft = np.clip(v[:, 0] / 0.132 + 0.5, 0, 1)
            weights[:] = 0
            v[:, 0] *= 1 + 0.095 * hem
            v[:, 2] *= 1 + 0.20 * hem
            v[:, 1] -= 0.033 * hem
            weights[:, 51] = 1 - hem
            weights[:, 46] = hem * wleft
            weights[:, 50] = hem * (1 - wleft)
        joints = np.argsort(-weights, axis=1)[:, :4]
        w = np.take_along_axis(weights, joints, axis=1)
        w /= w.sum(1, keepdims=True)
        attrs = {k: acc(a.arr(at[k])) for k in ["NORMAL", "TEXCOORD_0"]}
        attrs["POSITION"] = acc(v)
        attrs.update(JOINTS_0=acc(joints, True), WEIGHTS_0=acc(w))
        primitives.append(
            dict(attributes=attrs, indices=acc(a.arr(p["indices"]), True), material=m)
        )
out["meshes"] = [dict(name="Miku", primitives=primitives)]


def rotate(axis, t):
    return R.from_euler(axis, t).as_matrix()


def sample(clip, N):
    values = {}
    for c in clip["channels"]:
        node, path = c["target"]["node"], c["target"]["path"]
        sampler = clip["samplers"][c["sampler"]]
        t = u.arr(sampler["input"])[:, 0]
        v = u.arr(sampler["output"])
        x = np.linspace(0, t[-1], N + 1)[:-1]
        if path == "rotation":
            values[node, path] = Slerp(t, R.from_quat(v))(x).as_quat()
        else:
            values[node, path] = np.array([np.interp(x, t, b) for b in v.T]).T
    return np.stack([u.pose({k: v[i] for k, v in values.items()}) for i in range(N)])


def unit(v):
    return v / np.linalg.norm(v)


def between(v, w):
    axis = np.cross(unit(v), unit(w))
    return R.from_rotvec(
        unit(axis) * np.arctan2(np.linalg.norm(axis), unit(v) @ unit(w))
    ).as_matrix()


def pos(r, hip):
    loc = bind.copy()
    loc[51] = hip
    for i in reversed(range(51)):
        par = parents[i]
        loc[i] = loc[par] + r[par] @ (bind[i] - bind[par])
    return loc


# Use actual heel and toe vertices to measure contact on the target rig.
shoe = a.arr(
    a.d["meshes"][a.nodes[411]["mesh"]]["primitives"][-1]["attributes"]["POSITION"]
)


def floor_y(loc, r, foot):
    points = shoe[(shoe[:, 1] < 0.14) & (shoe[:, 0] * bind[foot, 0] > 0)]
    tip = points[:, 2] > bind[foot - 1, 2]
    base = points[~tip]
    heel = loc[foot] + (base - bind[foot]) @ r[foot].T
    toe = loc[foot - 1] + (points[tip] - bind[foot - 1]) @ r[foot - 1].T
    return min(heel[:, 1].min(), toe[:, 1].min())


def motion(label, name, duration, N):
    frames = sample(next(an for an in u.d["animations"] if an["name"] == name), N)
    poses = frames[:, :52, :3, :3] @ np.linalg.inv(u.rest[:52, :3, :3])
    poses = R.from_matrix(poses.reshape(-1, 3, 3)).as_matrix().reshape(N, 52, 3, 3)
    # From the library T-pose to the model's A-pose.
    for sign, offset in [(1, 0), (-1, 19)]:
        poses[:, 2 + offset : 20 + offset] = poses[
            :, 2 + offset : 20 + offset
        ] @ rotate("z", sign * 0.508)
    run = label == "run"
    strength = 0.16 if label == "idle" else (1 if run else 0.54)
    hips = frames[:, 51, :3, 3].copy()
    hips -= hips.mean(0)
    hips[:, 1] *= {"idle": 0.75, "walk": 0.63, "run": 0.24}[label]
    hips += bind[51]
    poses = np.concatenate((poses, np.tile(np.eye(3), (N, 8, 1, 1))), axis=1)
    for k, r in enumerate(poses):
        t = k / N * 2 * np.pi
        for sign, start in [(-1, 52), (1, 56)]:
            for j in range(4):
                swing = 0.046 * np.sin(t - j * 0.66) + 0.035 * np.cos(t * 2 - j * 0.85)
                lag = (
                    [0.47, 0.65, 0.56, 0.42][j]
                    if run
                    else [0.08, 0.12, 0.08, 0.04][j] * strength
                )
                spread = sign * (
                    0.14 + 0.07 * strength + 0.044 * strength * np.cos(2 * t - 0.55 * j)
                )
                r[start + j] = rotate(
                    "z", spread + 0.06 * strength * np.sin(t - 0.5 * j)
                ) @ rotate("x", lag + strength * swing)
    # Keep weight transfer, but fit both legs to the new limb lengths.
    hips[:, 1] -= {"idle": 0.046, "walk": 0.051, "run": 0.105}[label]
    stride = {"walk": 1.48, "run": 2.53, "idle": 0}[label]
    errors = []
    for k, r in enumerate(poses):
        if run:
            r[:43] = rotate("x", -0.29) @ r[:43]
            r[51] = rotate("x", -0.21) @ r[51]
            for j in (46, 50):
                r[j] = rotate("x", -0.12) @ r[j]
                r[j - 1] = rotate("x", -0.12) @ r[j - 1]
        loc = pos(r, hips[k])
        for foot, side in [(44, 1), (48, -1)]:
            thigh, shin = foot + 2, foot + 1
            phase = (k / N + (0 if side > 0 else 0.5)) % 1.0
            end = 0.33 if run else 0.54
            f = phase - 1 if phase > 0.86 else phase

            def smooth(t):
                t = np.clip(t, 0.0, 1.0)
                return t * t * (3 - 2 * t)

            lock = smooth((f + 0.14) / 0.14) * smooth((end + 0.15 - f) / 0.15)
            goal = loc[foot].copy()
            clearance = floor_y(loc, r, foot)
            if label == "idle":
                goal[1] -= clearance
                goal[2] = 0.145 if side == 1 else -0.055
                goal[0] = 0.107 * side
            else:
                swing = max(0, clearance) * (0.76 if run else 0.82)
                lift = swing * (1 - lock)
                if run and (phase < 0.5 or phase > 0.84):
                    lift = min(lift, 0.033)
                goal[1] += lift - clearance
                if run:
                    goal[2] *= 0.74
                    goal[1] += (
                        0.051 * np.sin(max(0, phase - end) / (1 - end) * np.pi) ** 2
                    )
                goal[2] += lock * ((0.365 if run else 0.378) - stride * f - goal[2])
                goal[0] += (side * 0.075 - goal[0]) * lock
            # Analytical two-link solve. Keep the pole in the clip's knee plane.
            p = loc[thigh]
            d = unit(goal - p)
            pole = np.array([0.085 * side, 0.0, 1.0])
            pole = unit(pole - d * (d @ pole))
            l1 = np.linalg.norm(bind[shin] - bind[thigh])
            l2 = np.linalg.norm(bind[foot] - bind[shin])
            length = min(l1 + l2 - 0.001, np.linalg.norm(goal - p))
            proj = (length**2 + l1 * l1 - l2 * l2) / (2 * length)
            knee = p + proj * d + pole * np.sqrt(max(0, l1 * l1 - proj * proj))
            r[thigh] = between(loc[shin] - p, knee - p) @ r[thigh]
            r[shin] = between(loc[foot] - loc[shin], p + length * d - knee) @ r[shin]
        loc = pos(r, hips[k])
        errors.append(min(floor_y(loc, r, j) for j in (44, 48)))
    print(
        label,
        "vertical hip travel",
        np.ptp(hips[:, 1]),
        "peak foot clearance",
        max(errors),
    )
    clip = dict(name=label, channels=[], samplers=[])
    time = acc(np.linspace(0, duration, N + 1))

    def channel(node, path, values):
        seq = np.vstack([values, values[0]])
        if path == "rotation":
            for j in range(1, len(seq)):
                if seq[j - 1] @ seq[j] < 0:
                    seq[j] *= -1
        clip["channels"].append(
            dict(sampler=len(clip["samplers"]), target=dict(node=node, path=path))
        )
        clip["samplers"].append(
            dict(input=time, output=acc(seq), interpolation="LINEAR")
        )

    channel(51, "translation", hips)
    for i, par in enumerate(parents):
        rot = poses[:, i]
        if par >= 0:
            rot = poses[:, par].transpose(0, 2, 1) @ rot
        channel(i, "rotation", R.from_matrix(rot).as_quat())
    out["animations"].append(clip)


motion("idle", "Idle_Loop", 2.5, 60)
motion("walk", "Walk_Loop", 1, 48)
motion("run", "Sprint_Loop", 2.53 / 3.8, 48)
out["buffers"] = [dict(byteLength=len(data))]
js = json.dumps(out, separators=(",", ":"), allow_nan=False).encode()
js += b" " * (-len(js) % 4)
with open("art/miku/miku.glb", "wb") as file:
    file.write(
        struct.pack("<4s4I", b"glTF", 2, len(js) + len(data) + 28, len(js), 0x4E4F534A)
    )
    file.write(js + struct.pack("<2I", len(data), 0x004E4942) + data)
