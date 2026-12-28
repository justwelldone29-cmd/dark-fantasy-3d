from pathlib import Path
import hashlib

root = Path(__file__).resolve().parent
parts = sorted((root / "parts").glob("Night_Street_Final.blend.part*"))
assert len(parts) == 15, f"Expected 15 parts; found {len(parts)}"
output = root / "Night_Street_Final.blend"
digest = hashlib.sha256()
with output.open("wb") as target:
    for part in parts:
        data = part.read_bytes()
        target.write(data)
        digest.update(data)
assert output.stat().st_size == 74782365
assert digest.hexdigest() == "aa1597e91a4a85ceb53c88b16dc190d24f910acfd965bfe435adaed5df758179"
print(f"Verified: {output}")
