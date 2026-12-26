#!/usr/bin/env python3
"""Reassemble the exact previously tested artifacts and verify SHA-256."""
import hashlib
import json
from pathlib import Path
root = Path(__file__).resolve().parent
output = root / "dist"
output.mkdir(exist_ok=True)
for record in json.loads((root / "packages.json").read_text()):
    target = output / record["filename"]
    digest = hashlib.sha256()
    size = 0
    with target.open("wb") as out:
        for index in range(1, record["parts"] + 1):
            part = root / "packages" / f'{record["prefix"]}.part{index:02d}'
            with part.open("rb") as source:
                while block := source.read(1024 * 1024):
                    out.write(block)
                    digest.update(block)
                    size += len(block)
    if size != record["size"] or digest.hexdigest() != record["sha256"]:
        target.unlink()
        raise SystemExit(f"Verification failed: {record['filename']}")
    print(f"Verified {target.name} ({size} bytes), SHA-256 {digest.hexdigest()}")
