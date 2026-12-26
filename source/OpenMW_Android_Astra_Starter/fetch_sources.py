#!/usr/bin/env python3
"""Clone only the explicitly pinned open-source repositories. No build is run."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys

BASE = Path(__file__).resolve().parent

def run(argv, cwd=None, capture=False):
    return subprocess.run(argv, cwd=cwd, check=True, text=True,
                          capture_output=capture)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dry-run", action="store_true", help="Print clone plan; no network or disk writes.")
    args = parser.parse_args()
    repositories = json.loads((BASE / "SOURCE_MANIFEST.json").read_text(encoding="utf-8"))["repositories"]
    dst = BASE / "sources"
    for repo in repositories:
        print(f"{repo['name']}: {repo['tag']} @ {repo['commit']}\n  {repo['git']}", flush=True)
    if args.dry_run:
        return 0
    if not shutil.which("git"):
        raise SystemExit("Install Git and try again.")
    dst.mkdir(exist_ok=True)
    for repo in repositories:
        target = dst / repo["name"]
        if target.exists():
            if not (target / ".git").exists():
                raise SystemExit(f"Refusing to overwrite: {target}")
            existing = run(["git", "rev-parse", "HEAD"], cwd=target, capture=True).stdout.strip()
            if existing != repo["commit"]:
                raise SystemExit(f"Existing repository has different commit: {target}; not modified.")
            print(f"Already present: {target}")
            continue
        run(["git", "clone", "--depth", "1", "--branch", repo["tag"],
             repo["git"], str(target)])
        actual = run(["git", "rev-parse", "HEAD"], cwd=target, capture=True).stdout.strip()
        if actual != repo["commit"]:
            raise SystemExit(f"Commit mismatch in {target}: expected {repo['commit']}, got {actual}. Stop and inspect.")
        print(f"Verified: {target}")
    print("Both source repositories are ready. Read BUILD_GUIDE.md before running any upstream build scripts.")
    return 0

if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as error:
        print(f"Git failed ({error.returncode}). Check your connection and any partially downloaded directory.", file=sys.stderr)
        sys.exit(error.returncode)
