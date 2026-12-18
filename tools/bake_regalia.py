"""Run with NumPy and SciPy in the working directory of extract_regalia.py."""

import json
import struct
from pathlib import Path
from zipfile import ZipFile

import numpy as np
from scipy.spatial.transform import Rotation as R

repo = Path(__file__).resolve().parents[1]
s = ZipFile(repo / "tools/malenia-artist-source.zip").read("veira-boss-motion.glb")
l = struct.unpack_from("<I", s, 12)[0]
d = json.loads(s[20 : 20 + l])
buf = s[28 + l :]
nodes = d["nodes"]
base = {}
parent = {}


def walk(i, p):
    n = nodes[i]
    base[i] = base.get(p, np.zeros(3)) + np.array(n.get("translation", [0, 0, 0]))
    parent[i] = p
    for j in n.get("children", []):
        walk(j, i)


walk(0, None)
geo = np.load("geo.npz")
weights = np.load("weights.npz")
bones = {int(k[4:8]): weights[k] * [-1, 1, 1] for k in weights if k.startswith("bone")}
scale = 0.69
# Match the uploaded shoulder, elbow and wrist pivots. Maintain the source
# motion's rest-space axes by compensating once per limb, in world space.
bind = np.array([base[i] for i in range(len(base))]) / scale
for i, j in {
    2: 1,
    3: 7,
    51: 11,
    4: 28,
    5: 32,
    54: 35,
    7: 57,
    8: 58,
    9: 84,
    10: 85,
    11: 88,
    12: 90,
    16: 97,
    28: 59,
    29: 61,
    30: 65,
    31: 66,
    35: 73,
    47: 114,
    48: 115,
    60: 119,
    61: 124,
}.items():
    bind[i] = bones[j]
bind[10] = [-0.257, 2.082, -0.043]
bind[1] = [0, 1.449, -0.011]
bind[6] = [0, 1.59, -0.011]
bind[57] = [0, 2.04, -0.16]
bind[58] = [0, 1.28, -0.35]
bind[59] = [0, 2.36, -0.09]
bind *= scale
for i in [*range(13, 28), *range(32, 47), 49, 50, 52, 53, 55, 56]:
    if i not in (16, 35):
        bind[i] = bind[parent[i]] + base[i] - base[parent[i]]
for i in base:
    nodes[i]["translation"] = (bind[i] - bind[parent[i]] if i else bind[i]).tolist()


def direction(a, b):
    a = a / np.linalg.norm(a)
    b = b / np.linalg.norm(b)
    return R.from_quat(np.r_[np.cross(a, b), 1 + np.dot(a, b)])


corr = {
    j: direction(bind[k] - bind[j], base[k] - base[j])
    for j, k in [
        (10, 11),
        (11, 12),
        (12, 16),
        (29, 30),
        (30, 31),
        (31, 35),
        (2, 3),
        (3, 51),
        (4, 5),
        (5, 54),
    ]
}
out = dict(
    asset=dict(version="2.0", generator="Veira retarget"),
    scenes=[dict(nodes=[0])],
    scene=0,
    nodes=nodes,
    animations=[],
    bufferViews=[],
    accessors=[],
    meshes=[],
    materials=[],
)
data = bytearray()


def acc(v, integer=False):
    v = np.asarray(v, dtype="<u2" if integer else "<f")
    v = v.reshape(len(v), -1)
    view = dict(buffer=0, byteOffset=len(data), byteLength=v.nbytes)
    out["bufferViews"].append(view)
    data.extend(v.tobytes())
    data.extend(b"\0" * (-len(data) % 4))
    a = dict(
        bufferView=len(out["bufferViews"]) - 1,
        componentType=5123 if integer else 5126,
        count=len(v),
        type={1: "SCALAR", 2: "VEC2", 3: "VEC3", 4: "VEC4", 16: "MAT4"}[v.shape[1]],
    )
    if v.shape[1] <= 3:
        a.update(min=v.min(0).tolist(), max=v.max(0).tolist())
    out["accessors"].append(a)
    return len(out["accessors"]) - 1


def read(i):
    a = d["accessors"][i]
    q = d["bufferViews"][a["bufferView"]]
    return np.frombuffer(
        buf, dtype="<f", count=q["byteLength"] // 4, offset=q.get("byteOffset", 0)
    ).reshape(a["count"], -1)


ibm = np.tile(np.eye(4), (len(bind), 1, 1))
ibm[:, 3, :3] = -bind
out["skins"] = [dict(joints=list(range(len(bind))), skeleton=0, inverseBindMatrices=acc(ibm))]
for src in d["animations"]:
    dst = dict(name=src["name"], channels=[], samplers=[])
    for ch in src["channels"]:
        i = ch["target"]["node"]
        samp = src["samplers"][ch["sampler"]]
        t = read(samp["input"])
        v = read(samp["output"]).copy()
        if ch["target"]["path"] == "rotation":
            q = R.from_quat(v)
            if parent[i] in corr:
                q = corr[parent[i]].inv() * q
            if i in corr:
                q = q * corr[i]
            if i in [57, 58, 59, 60, 61]:
                q = R.from_rotvec(q.as_rotvec() * 0.72)
            v = q.as_quat()
        elif src["name"] == "stalk":
            v[:, 1] *= 0.56
        dst["channels"].append(dict(sampler=len(dst["samplers"]), target=ch["target"]))
        dst["samplers"].append(dict(input=acc(t), output=acc(v)))
    out["animations"].append(dst)


def joint(n):
    if n == 0:
        return 1
    if n <= 5:
        return 2
    if n <= 10:
        return 3
    if n <= 27:
        return 51
    if n <= 30:
        return 4
    if n <= 34:
        return 5
    if n <= 51:
        return 54
    if n <= 55:
        return {52: 5, 53: 4}.get(n, 1)
    if n <= 58:
        return n - 50
    if n == 59:
        return 28
    if n <= 63:
        return 29
    if n <= 65:
        return 30
    if n <= 83:
        return 31
    if n == 84:
        return 9
    if n <= 86:
        return 10
    if n <= 89:
        return 11
    if n <= 105:
        return 12
    if n <= 110:
        return 11
    if n <= 113:
        return 10
    if n == 114:
        return 47
    if n <= 118 or n in (408, 409):
        return 48
    if n <= 123:
        return 60
    if n <= 128:
        return 61
    return 8


def surface(ids):
    attrs = {}
    indices = []
    offset = 0
    for part in ids:
        k = str(part)
        xyz = geo[k + "v"] * [-1, 1, 1]
        pos = xyz * scale
        ww = np.zeros((len(pos), len(bind)))
        for col, b in enumerate(weights[k + "g"]):
            ww[:, joint(int(b[4:8]))] += weights[k + "w"][:, col]
        x, y, z = xyz.T
        ww[ww.sum(1) < 1e-6, 1] = 1.0
        if part == 20:
            ww[:] = 0
            ww[:, 58] = np.clip((1.57 - y) / 0.55, 0, 1)
            ww[:, 57] = 1 - ww[:, 58]
        if part in (23, 24):
            ww[:] = 0
            ww[:, 59] = np.clip((2.3 - y) / 0.6, 0, 1)
            ww[:, 48] = 1 - ww[:, 59]
        if part in (15, 16, 17, 18, 19):
            ww[:] = 0
            lr = np.clip(0.5 + x * 2.7, 0, 1)
            sk = np.clip((1.5 - y) / 0.3, 0, 1)
            knees = np.clip((0.97 - y) / 0.56, 0, 1)
            ww[:, 1] = 1 - sk
            for leg, f in [(2, lr), (4, 1 - lr)]:
                ww[:, leg] = f * sk * (1 - knees)
                ww[:, leg + 1] = f * sk * knees
        if part == 27:
            # Socket base follows the collar. Riveted cap and shaft turn together.
            is_cap = np.isin(
                weights[k + "g"][weights[k + "w"].argmax(1)], ["bone0111_R_ShoulderJoint_Base"]
            )
            ww[is_cap] = 0
            ww[is_cap, 9] = 1
        jj = np.argsort(-ww, axis=1)[:, :4]
        vals = np.take_along_axis(ww, jj, axis=1)
        vals /= vals.sum(1, keepdims=True)
        uv = geo[k + "uv"].copy()
        uv[:, :, 1] = 1 - uv[:, :, 1]
        normals = geo[k + "n"] * [-1, 1, 1]
        unique, inv = np.unique(
            np.c_[geo[k + "ix"], normals, uv[0], uv[-1 if part in (30, 31) else 1]].round(6),
            axis=0,
            return_inverse=True,
        )
        vi = unique[:, 0].astype(int)
        for key, val in dict(
            POSITION=pos[vi],
            NORMAL=unique[:, 1:4],
            TEXCOORD_0=unique[:, 4:6],
            TEXCOORD_1=unique[:, 6:8],
            JOINTS_0=jj[vi],
            WEIGHTS_0=vals[vi],
        ).items():
            attrs.setdefault(key, []).append(val)
        indices.append(offset + inv.ravel()[geo[k + "tri"][:, ::-1].ravel()])
        offset += len(vi)
    assert offset < 65536
    mat = len(out["materials"])
    out["materials"].append(dict(name="Part" + str(ids[0]), doubleSided=True))
    return dict(
        material=mat,
        indices=acc(np.concatenate(indices), True),
        attributes={key: acc(np.vstack(v), key == "JOINTS_0") for key, v in attrs.items()},
    )


for label, groups in [
    (
        "Regalia",
        [
            [26],
            [7, 12, 21, 22, 27],
            [4, 3],
            [6, 13, 15, 16, 17, 18, 19],
            [5],
            [10, 23, 24],
            [8],
            [9],
        ],
    ),
    ("Mantle", [[20]]),
    ("Wings", [[29], [30], [31], [33]]),
]:
    out["scenes"][0]["nodes"].append(len(nodes))
    nodes.append(dict(name=label, mesh=len(out["meshes"]), skin=0))
    out["meshes"].append(dict(name=label, primitives=[surface(g) for g in groups]))
out["buffers"] = [dict(byteLength=len(data))]
h = json.dumps(out, separators=(",", ":")).encode()
h += b" " * (-len(h) % 4)
(repo / "art/rot/bloom.glb").write_bytes(
    struct.pack("<4sIII4s", b"glTF", 2, 28 + len(h) + len(data), len(h), b"JSON")
    + h
    + struct.pack("<I4s", len(data), b"BIN\0")
    + data
)
