"""Rebuild the mobile GLB from the attributed CC BY model and CC0 motion pack.
Usage: python tools/miku.py /tmp/az.glb /tmp/ual/AnimationLibrary_Godot_Standard.gltf
Requires numpy and scipy. Source revisions in CREDITS.txt.
"""

from pathlib import Path
import numpy as np
import sys, struct, json, hashlib
from scipy.interpolate import CubicHermiteSpline, CubicSpline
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
    (
        Path(sys.argv[1]),
        "65a6716e561dd9def97d7ed0c4d1ec6519f9ad51177485c9a12ad6110370750f",
    ),
    (
        Path(sys.argv[2]),
        "0ff075c7ad6855c5c2c37a171592ee8f0d6ab2f58259e2be77a9b63dd8027765",
    ),
    (
        Path(sys.argv[2]).with_suffix(".bin"),
        "6e65377d81558333c4093dbb144a48fd19019343d82b1a3a7992a98ec0e0543c",
    ),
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
    scenes=[dict(nodes=[51])],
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
# UAL stores each finger tip first, while the model lists the knuckle first.
for offset in (2, 21):
    for start in range(offset, offset + 15, 3):
        src[start : start + 3] = reversed(src[start : start + 3])
bind = a.rest[src, :3, 3].copy()
bind[51] = [0, 1.025, 0.023]
# Put the hinge through the centre of the stocking instead of the front seam.
bind[[45, 49], 1:] = [0.54, 0.006]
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
# Two auxiliary skin joints keep a rounded knee during deep flexion.
knees = [(45, 60), (49, 61)]
for shin, helper in knees:
    parents.append(shin + 1)
    names.append("Kneecap_" + names[shin][-1])
    bind = np.vstack([bind, bind[shin]])
joint_count = len(bind)
out["scenes"][0]["nodes"].append(joint_count)
for i, parent in enumerate(parents):
    node = dict(
        name=names[i],
        translation=(bind[i] - (bind[parent] if parent >= 0 else 0)).tolist(),
    )
    kids = [j for j, p in enumerate(parents) if p == i]
    if kids:
        node["children"] = kids
    out["nodes"].append(node)
inv = np.tile(np.eye(4), (joint_count, 1, 1))
inv[:, 3, :3] = -bind
out["skins"] = [
    dict(joints=list(range(joint_count)), skeleton=51, inverseBindMatrices=acc(inv))
]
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
        weights = np.zeros((len(v), joint_count))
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
        if m == 13:
            for shin, helper in knees:
                mask = (v[:, 0] * bind[shin, 0] > 0) & (
                    abs(v[:, 1] - bind[shin, 1]) < 0.135
                )
                offset = v[mask] - bind[shin]
                # Spread the bend over the front, keep the back crease short.
                length = np.clip(0.064 + offset[:, 2] * 0.49, 0.039, 0.096)
                factor = np.clip(offset[:, 1] / length, -1, 1)
                weights[mask] = 0
                weights[mask, shin + 1] = np.maximum(0, factor)
                weights[mask, shin] = np.maximum(0, -factor)
                weights[mask, helper] = 1 - abs(factor)
        if m == 14:
            # Follow the advancing leg around the front while keeping the waist fixed.
            hem = np.clip((1.03 - v[:, 1]) / 0.117, 0, 1)
            wleft = np.clip(v[:, 0] / 0.17 + 0.5, 0, 1)
            weights[:] = 0
            v[:, 0] *= 1 + 0.095 * hem
            v[:, 2] *= 1 + 0.20 * hem
            v[:, 1] -= 0.057 * hem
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


def smooth(x):
    s = np.clip(x, 0.0, 1.0)
    return s * s * (3 - 2 * s)


def cycle(rows):
    # One row per source frame at 30 fps. Interpolate through the wrap.
    return CubicSpline(
        np.linspace(0, 1, len(rows) + 1), [*rows, rows[0]], bc_type="periodic"
    )


# Frames 0..7 from contact to flight. Pelvis height, ribcage pitch,
# head pitch. The head responds one beat later than the ribs.
step = cycle(
    [
        [0.967, 0.560, 0.125],
        [0.913, 0.53, 0.108],
        [0.873, 0.532, 0.161],
        [0.889, 0.56, 0.196],
        [0.931, 0.568, 0.181],
        [0.968, 0.60, 0.142],
        [0.977, 0.59, 0.124],
        [0.968, 0.562, 0.111],
    ]
)


def mirrored(rows):
    # The next step is a reflection in the sagittal plane.
    return cycle([*rows, *(-np.asarray(rows))])


# Pelvis X, hip yaw, chest yaw, bank and turn of the head.
turn = mirrored(
    [
        [0.015, -0.14, 0.49, 0.006, 0.10],
        [0.02, -0.08, 0.341, -0.02, 0.112],
        [0.024, 0.001, 0.076, -0.049, 0.095],
        [0.022, 0.097, -0.196, -0.072, 0.053],
        [0.014, 0.175, -0.39, -0.069, 0.029],
        [0.002, 0.203, -0.51, -0.05, -0.015],
        [-0.006, 0.195, -0.569, -0.021, -0.078],
        [-0.01, 0.172, -0.553, -0.008, -0.103],
    ]
)


def foot_path(stride, high):
    # First four intervals roll from heel to toe at actual ground speed.
    reach = 0.296 if high else 0.24
    end = 0.25
    z = CubicHermiteSpline(
        [0, end, 0.372, 0.485, 0.595, 0.707, 0.816, 0.93, 1],
        [
            reach,
            reach - end * stride,
            -0.636 if high else -0.52,
            -0.588 if high else -0.50,
            -0.442,
            -0.194,
            0.094,
            0.36 if high else 0.316,
            reach,
        ],
        [-stride, -stride, 0, 1.10, 1.88, 2.4, 2.9, 0, -stride],
    )
    lift = CubicHermiteSpline(
        [0, end, 0.326, 0.434, 0.562, 0.636, 0.715, 0.811, 0.924, 1],
        [0, 0, 0.065, 0.365, 0.642, 0.596, 0.442, 0.203, 0.052, 0],
        [0, 0, 1.57, 2.62, 0, -0.85, -1.89, -1.69, -1.32, 0],
    )
    pitch = cycle(
        [
            -0.04,
            0,
            0.01,
            0.183,
            0.638,
            1.126,
            1.51,
            1.91,
            1.94,
            1.805,
            1.625,
            1.406,
            1.28,
            1.0,
            0.528,
            0.065,
        ]
    )
    return z, lift, pitch, end


# Absolute arm angles in radians. Fitted from the paired near and far
# silhouettes of the same arm, with smoothness and elbow bend constraints.
pump = cycle(
    [
        [1.2641, -0.7587, -0.9658, 0.163],
        [1.2661, -0.8192, -0.6901, 0.1582],
        [1.145, -1.0243, -0.3809, 0.2153],
        [0.781, -1.3629, -0.089, 0.3214],
        [0.3074, -1.7093, 0.1709, 0.4194],
        [-0.024, -1.9013, 0.3667, 0.4789],
        [-0.1399, -1.9251, 0.5259, 0.4922],
        [-0.0933, -1.7964, 0.5727, 0.4792],
        [0.1196, -1.3988, 0.491, 0.4483],
        [0.4432, -0.9594, 0.2049, 0.4559],
        [0.8171, -0.6255, -0.3997, 0.5035],
        [1.1194, -0.5853, -1.0293, 0.5186],
        [1.2494, -0.6496, -1.3178, 0.4336],
        [1.2649, -0.7125, -1.3759, 0.3177],
        [1.2701, -0.7499, -1.3049, 0.2247],
        [1.2818, -0.7914, -1.1437, 0.1785],
    ]
)


def arm(r, side, upper, lower, sweep=0.26, flex=0.0, flare=0.22):
    # Orient from the A-pose and relax the grip on the way back.
    offset = 0 if side > 0 else 19
    wrist = offset + 17
    r[wrist + 2] = rotate("x", upper) @ rotate("z", side * (flare - 1.063))
    bend = rotate("y", -sweep * side) @ rotate("x", lower) @ rotate("z", -1.035 * side)
    r[wrist + 1] = bend
    hand = (
        rotate("x", flex) @ bend @ rotate("z", -0.106 * side) @ rotate("x", 0.15 * side)
    )
    grip = 0.91 + 0.105 * np.sin(-lower)
    for j in range(offset + 2, offset + 14):
        bend_angle = (2.91, 2.19, 1.024)[(j - offset - 2) % 3]
        r[j] = hand @ rotate("z", -side * bend_angle * grip)
    for j, curl in enumerate((0.92, 0.59, 0.19), offset + 14):
        r[j] = hand @ rotate("y", side * curl) @ rotate("z", -0.16 * side)
    r[wrist] = hand


def run_pose(r, f, high, launch):
    t = f * 2 * np.pi
    y, lean, nod = step(f % 0.5 * 2)
    shift, pelvis, twist, roll, gaze = turn(f)
    lean += 0.124 if launch else 0.034 if high else -0.015
    hip = [shift, y - (0.042 if launch else 0), 0.019]
    r[51] = rotate("y", pelvis) @ rotate("z", shift * 1.75) @ rotate("x", lean * 0.49)
    for i, portion in [(42, 0.72), (41, 0.96), (40, 1.08)]:
        r[i] = (
            rotate("z", roll * portion)
            @ rotate("x", lean * portion)
            @ rotate("y", twist * portion)
        )
    r[1] = (
        rotate("z", roll * 0.41) @ rotate("x", lean * 0.79) @ rotate("y", twist * 0.42)
    )
    r[0] = rotate("z", 0.034 * np.sin(t + 0.50)) @ rotate("x", nod) @ rotate("y", gaze)
    for side, j in [(1, 20), (-1, 39)]:
        phase = (f + (0 if side > 0 else 0.5)) % 1.0
        r[j] = rotate("z", roll) @ rotate("x", lean) @ rotate("y", twist * 1.17)
        upper, lower, sweep, flare = pump(phase)
        offset = 0.13 if launch else 0
        arm(
            r,
            side,
            upper + offset,
            lower + offset,
            sweep,
            0.075 * np.sin(phase * 2 * np.pi),
            flare,
        )
    return hip


def motion(label, name, duration, N):
    frames = sample(next(an for an in u.d["animations"] if an["name"] == name), N)
    poses = frames[:, :52, :3, :3] @ np.linalg.inv(u.rest[:52, :3, :3])
    poses = R.from_matrix(poses.reshape(-1, 3, 3)).as_matrix().reshape(N, 52, 3, 3)
    for sign, offset in [(1, 0), (-1, 19)]:
        poses[:, 2 + offset : 20 + offset] = poses[
            :, 2 + offset : 20 + offset
        ] @ rotate("z", sign * 0.508)
    poses = np.concatenate(
        (poses, np.tile(np.eye(3), (N, joint_count - 52, 1, 1))), axis=1
    )
    hips = frames[:, 51, :3, 3].copy()
    hips -= hips.mean(0)
    hips += bind[51]
    high = label in ("sprint", "launch")
    launch = label == "launch"
    jog = label == "run"
    braking = label.startswith("brake")
    advancing = high or jog
    stride = 3.12 if high else 2.34
    path_z, lift, pitch, toe_off = foot_path(stride, high)
    errors = []
    for k, r in enumerate(poses):
        f = k / N if not braking else k / (N - 1)
        t = f * 2 * np.pi
        wind = {
            "idle": 0.05,
            "walk": 0.22,
            "run": 0.46,
            "sprint": 0.69,
            "launch": 1.06,
        }.get(label, 0)
        if advancing:
            hips[k] = run_pose(r, f, high, launch)
        elif braking:
            # Two mirrored plant poses. The trailing foot steps in under the body.
            forward = 1 if label == "brake_l" else -1
            settle = smooth((f - 0.17) / 0.78)
            lean = 0.21 - 0.34 * smooth(f / 0.4) + 0.13 * settle
            wind = 0.82 * (1 - smooth(f / 0.69)) - 0.13 * np.sin(f * np.pi)
            hips[k] = [
                forward * 0.032 * np.sin(np.pi * f),
                0.93 - 0.038 * np.sin(f * np.pi) + 0.048 * settle,
                0.019,
            ]
            r[51] = rotate("y", -0.12 * forward)
            for j in [42, 41, 40, 1, 20, 39]:
                r[j] = rotate("x", lean) @ rotate("y", forward * 0.105 * (1 - settle))
            r[0] = rotate("x", lean * 0.35)
            for side in [1, -1]:
                swing = side * forward
                upper = lean + 0.145 + swing * 0.53 * (1 - settle)
                arm(
                    r,
                    side,
                    upper,
                    upper - 0.86 + 0.62 * settle + 0.21 * swing * (1 - settle),
                )
        else:
            hips[k, 1] = (
                bind[51, 1]
                - (0.046 if label == "idle" else 0.05)
                + (hips[k, 1] - bind[51, 1]) * (0.75 if label == "idle" else 0.54)
            )
            if label == "idle":
                for side, foot in [(1, 44), (-1, 48)]:
                    r[foot] = r[foot - 1] = rotate("y", side * 0.17)
        for sign, start in [(-1, 52), (1, 56)]:
            for j in range(4):
                # Each tie follows its own shoulder. The wave travels down the strands.
                delay = 0.61 * j + sign * 0.13
                flutter = (
                    0.075 * np.sin(t - delay)
                    + (0.08 + 0.033 * j) * np.cos(2 * t - 1.4 * delay)
                    + 0.046 * sign * np.cos(t - 0.41 * j)
                )
                lag = [0.64, 1.06, 1.16, 0.94][j] * wind
                if advancing:
                    # Lift the root before the elbow sweeps back. Motion then
                    # propagates towards the tips with a delay.
                    arm_phase = t + (0 if sign > 0 else np.pi)
                    clear = 0.5 + 0.5 * np.cos(arm_phase + 0.92 - 0.45 * j)
                    lag = [0.925, 0.985, 0.79, 0.63][j] + (
                        0.11 if launch else 0 if high else -0.074
                    )
                    lag += (0.215 - 0.045 * j) * clear
                    flutter *= 0.9
                spread = sign * (
                    0.127
                    + 0.24 * wind
                    + (0.02 + 0.046 * wind) * np.sin(2 * t - 0.65 * j)
                )
                r[start + j] = rotate(
                    "z", spread + (0.022 + 0.088 * wind) * np.sin(t - 0.61 * j)
                ) @ rotate("x", lag + (0.11 + wind) * flutter)
        loc = pos(r, hips[k])
        for foot, side in [(44, 1), (48, -1)]:
            thigh, shin = foot + 2, foot + 1
            phase = (f + (0 if side > 0 else 0.5)) % 1.0
            goal = loc[foot].copy()
            if advancing or braking:
                if advancing:
                    angle = pitch(phase)
                    heading = rotate("y", side * 0.023)
                    r[foot] = heading @ rotate("x", angle)
                    unroll = smooth((phase - toe_off) / 0.16) * smooth(
                        (1 - phase) / 0.116
                    )
                    r[foot - 1] = heading @ rotate("x", angle * unroll)
                    ankle = bind[foot - 1] - bind[foot]
                    pivot = (heading - r[foot]) @ ankle
                    swing = max(0.0, phase - toe_off) / (1 - toe_off)
                    goal[0] = side * (
                        0.062 + 0.011 * np.sin(swing * np.pi) ** 2
                    ) + pivot[0] * (1 - unroll)
                    goal[2] = path_z(phase) + pivot[2] * (1 - unroll)
                    height = lift(phase) * (1 if high else 0.85)
                else:
                    lead = side == forward
                    goal[0] = side * 0.107
                    goal[2] = 0.34 - 0.18 * settle if lead else -0.31 + 0.24 * settle
                    r[foot] = rotate("y", side * 0.14) @ rotate(
                        "x", (-0.12 if lead else 0.49) * (1 - settle)
                    )
                    r[foot - 1] = rotate("y", side * 0.14)
                    height = 0 if lead else 0.072 * np.sin(settle * np.pi)
                ankle = bind[foot - 1] - bind[foot]
                loc[foot - 1] = loc[foot] + r[foot] @ ankle
                goal[1] += height - floor_y(loc, r, foot)
            elif label == "idle":
                loc[foot - 1] = loc[foot] + r[foot] @ (bind[foot - 1] - bind[foot])
                goal[1] -= floor_y(loc, r, foot)
                goal[2] = 0.115 if side == 1 else -0.046
                goal[0] = 0.091 * side
            else:
                clearance = floor_y(loc, r, foot)
                rel = phase - 1 if phase > 0.86 else phase
                lock = smooth((rel + 0.14) / 0.14) * smooth((0.69 - rel) / 0.15)
                goal[1] += max(0, clearance) * 0.79 * (1 - lock) - clearance
                goal[2] += lock * (0.378 - 1.48 * rel - goal[2])
                goal[0] += (side * 0.075 - goal[0]) * lock
            # Analytical two-link solve with a forward bend.
            p = loc[thigh]
            d = unit(goal - p)
            pole = np.array([0.085 * side, 0.0, 1.0])
            if advancing:
                # A sagittal bend keeps the knee between the hip and ankle even
                # at peak heel recovery, when the shin is almost horizontal.
                pole = np.array([0.0, d[2], -d[1]])
            pole = unit(pole - d * (d @ pole))
            l1 = np.linalg.norm(bind[shin] - bind[thigh])
            l2 = np.linalg.norm(bind[foot] - bind[shin])
            length = min(l1 + l2 - 0.001, np.linalg.norm(goal - p))
            proj = (length**2 + l1 * l1 - l2 * l2) / (2 * length)
            knee = p + proj * d + pole * np.sqrt(max(0, l1 * l1 - proj * proj))
            if advancing:
                # Align the boot and thigh with the solved hinge. Retaining
                # twist from the source gait turns the kneecap sideways.
                for bone, direction in [
                    (thigh, knee - p),
                    (shin, p + length * d - knee),
                ]:
                    r[bone] = between(bind[bone - 1] - bind[bone], direction)
            else:
                r[thigh] = between(loc[shin] - p, knee - p) @ r[thigh]
                r[shin] = (
                    between(loc[foot] - loc[shin], p + length * d - knee) @ r[shin]
                )
        for shin, helper in knees:
            relative = R.from_matrix(r[shin + 1].T @ r[shin])
            r[helper] = (
                r[shin + 1] @ R.from_rotvec(0.5 * relative.as_rotvec()).as_matrix()
            )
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
        seq = np.vstack([values, values[-1] if braking else values[0]])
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
motion("run", "Jog_Fwd_Loop", 0.65, 48)
motion("sprint", "Sprint_Loop", 16 / 30, 48)
motion("launch", "Sprint_Loop", 3.12 / 6.552, 48)
motion("brake_l", "Idle_Loop", 0.34, 24)
motion("brake_r", "Idle_Loop", 0.34, 24)
out["buffers"] = [dict(byteLength=len(data))]
js = json.dumps(out, separators=(",", ":"), allow_nan=False).encode()
js += b" " * (-len(js) % 4)
with open("art/miku/miku.glb", "wb") as file:
    file.write(
        struct.pack("<4s4I", b"glTF", 2, len(js) + len(data) + 28, len(js), 0x4E4F534A)
    )
    file.write(js + struct.pack("<2I", len(data), 0x004E4942) + data)
