#!/usr/bin/env python3
"""Regenerate/verify the source-format Godot 4.5.1 sparse bundle index of Veira.

Only ordinary unencrypted V3 Android pack records are supported. Each changed
asset is read from the given explicit stage; all other indexed bytes are the
existing APK's original entries, not recovered/re-encoded copies. MD5 here is
only the Godot file format's content check, not a signature.
"""
from __future__ import annotations

import argparse
import hashlib
from pathlib import Path, PurePosixPath
import struct
import sys
import zipfile

HEADER = struct.Struct("<4s5I2Q16I")
RECORD = struct.Struct("<QQ16sI")
U32 = struct.Struct("<I")
PCK_MEMBER = "assets/assets.sparsepck"
BOOTSTRAP_ASSETS = {"assets.sparsepck", "_cl_"}


def ensure(cond, label):
    if not cond:
        raise ValueError(label)


def asset_path(p: str) -> str:
    q = PurePosixPath(p)
    ensure(not q.is_absolute() and ".." not in q.parts and "\\" not in p and
           not any(ord(c) < 32 or ord(c) == 127 for c in p) and
           p == str(q) and p not in {"", "."}, f"Invalid asset path: {p!r}")
    return p


def local_asset(p: str) -> str:
    ensure(p.startswith("assets/"), f"Expected an assets/ member, got {p!r}")
    return asset_path(p[7:])


def table(blob: bytes) -> dict[str, tuple[int, bytes]]:
    ensure(len(blob) >= HEADER.size + U32.size, "Truncated sparse pack header")
    magic, version, major, minor, patch, flags, base, off, *reserve = HEADER.unpack_from(blob)
    ensure((magic, version, major, minor, patch, flags, base, off) ==
           (b"GDPC", 3, 4, 5, 1, 6, 0, HEADER.size) and not any(reserve),
           "Unsupported sparse PCK header; do not rebuild this package")
    count = U32.unpack_from(blob, off)[0]
    ensure(0 < count <= 100000, "Invalid sparse PCK record count")
    entries: dict[str, tuple[int, bytes]] = {}
    i = off + U32.size
    for _ in range(count):
        ensure(i + U32.size <= len(blob), "Truncated sparse PCK record")
        n = U32.unpack_from(blob, i)[0]
        i += U32.size
        ensure(n and n % 4 == 0 and n <= 8192 and i + n + RECORD.size <= len(blob),
               "Invalid sparse record path size")
        raw = blob[i:i+n]
        sub = asset_path(raw.rstrip(b"\0").decode("utf-8"))
        ensure(sub not in entries and sub not in BOOTSTRAP_ASSETS, f"Bad or repeated path: {sub}")
        offset, size, md5, flags = RECORD.unpack_from(blob, i + n)
        ensure(offset == 0 and flags == 0, f"Unsupported entry offset/flags: {sub}")
        entries[sub] = size, md5
        i += n + RECORD.size
    ensure(i == len(blob), "Unexpected suffix in raw sparse PCK")
    return entries


def assets(z: zipfile.ZipFile) -> dict[str, zipfile.ZipInfo]:
    rows: dict[str, zipfile.ZipInfo] = {}
    names: set[str] = set()
    for r in z.infolist():
        ensure(r.filename not in names, f"Repeated APK member: {r.filename}")
        names.add(r.filename)
        if r.filename.startswith("assets/") and not r.is_dir():
            relative = local_asset(r.filename)
            ensure((r.external_attr >> 16) & 0xF000 != 0xA000,
                   f"APK asset is a symlink: {r.filename}")
            rows[relative] = r
    return rows


def signature(data: bytes) -> tuple[int, bytes]:
    return len(data), hashlib.md5(data, usedforsecurity=False).digest()


def make(base: Path, stage: Path, removed: list[str]):
    stage = stage.resolve()
    ensure(stage.is_dir(), f"Stage does not exist: {stage}")
    deletes = {local_asset(x) for x in removed}
    ensure(not deletes & BOOTSTRAP_ASSETS, "Cannot remove bootstrap assets")
    with zipfile.ZipFile(base) as z:
        old_blob = z.read(PCK_MEMBER)
        old = table(old_blob)
        rows = assets(z)
        ensure(deletes <= rows.keys(), f"Removal missing in base: {sorted(deletes-rows.keys())}")
        overlay: dict[str, Path] = {}
        for file in sorted(stage.rglob("*")):
            ensure(not file.is_symlink(), f"Symlink in stage: {file}")
            if not file.is_file():
                continue
            relative = file.relative_to(stage).as_posix()
            if relative == PCK_MEMBER:
                continue  # Previous output; will be replaced.
            p = local_asset(relative)
            ensure(p not in BOOTSTRAP_ASSETS, f"Can't overwrite Godot bootstrap asset {p}")
            overlay[p] = file
        ensure(not deletes & overlay.keys(), "Same path is both changed and deleted")
        names = (rows.keys() | overlay.keys()) - deletes - BOOTSTRAP_ASSETS
        new_keys = sorted(names - old.keys(), key=lambda p: p.encode("utf-8"))
        paths = [k for k in old if k in names] + new_keys
        encoded = bytearray(old_blob[:HEADER.size])
        encoded.extend(U32.pack(len(paths)))
        changed = []
        for p in paths:
            record = signature(overlay[p].read_bytes() if p in overlay else z.read(rows[p]))
            if p in old and old[p] != record:
                changed.append(p)
            raw = p.encode("utf-8")
            padded = (len(raw) + 3) & ~3
            encoded.extend(U32.pack(padded))
            encoded.extend(raw)
            encoded.extend(bytes(padded - len(raw)))
            encoded.extend(RECORD.pack(0, *record, 0))
        ensure(set(table(bytes(encoded))) == names, "Reindexed paths do not match exact candidate")
    out = stage / PCK_MEMBER
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(encoded)
    print(f"Generated {len(paths)} verified file records ({len(encoded)} bytes)")
    print("Newly indexed:", ", ".join(new_keys) or "none")
    print("Deleted obsolete index paths:", ", ".join(sorted(set(old)-names)) or "none")
    print("Repaired digests/sizes:", ", ".join(changed) or "none")
    print(out)


def verify(apk: Path, dest: Path | None):
    with zipfile.ZipFile(apk) as z:
        rows = assets(z)
        ensure(rows["assets.sparsepck"].compress_type == zipfile.ZIP_STORED,
               "assets/assets.sparsepck must use original ZIP_STORED packaging")
        old = table(z.read(rows["assets.sparsepck"]))
        names = rows.keys() - BOOTSTRAP_ASSETS
        missing, extra = set(old)-names, names-set(old)
        stale = [p for p in old if p in names and old[p] != signature(z.read(rows[p]))]
        ensure(not (missing or extra or stale),
               f"APK sparse index differs: dangling={sorted(missing)}, unindexed={sorted(extra)}, stale_sizes_or_hashes={sorted(stale)}")
        print(f"Verified ALL {len(old)} Android sparse records: paths, sizes, MD5, and bootstrap packaging")
        if dest is not None:
            dest = dest.resolve()
            dest.mkdir(parents=True, exist_ok=True)
            ensure(not any(dest.iterdir()), f"Extract destination must be empty: {dest}")
            for p,r in rows.items():
                target = dest / p
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(z.read(r))
            print(f"Extracted exact verified assets for runtime smoke: {dest}")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cmd = cli.add_subparsers(dest="action", required=True)
    builder = cmd.add_parser("build", help="generate stage/assets/assets.sparsepck")
    builder.add_argument("base", type=Path)
    builder.add_argument("stage", type=Path)
    builder.add_argument("--remove", nargs="*", default=[])
    verifier = cmd.add_parser("verify", help="verify the completed signed APK sparse index and optionally extract assets")
    verifier.add_argument("apk", type=Path)
    verifier.add_argument("--extract", type=Path)
    args = cli.parse_args()
    try:
        if args.action == "build":
            make(args.base, args.stage, args.remove)
        else:
            verify(args.apk, args.extract)
    except (ValueError, KeyError, OSError, zipfile.BadZipFile) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
