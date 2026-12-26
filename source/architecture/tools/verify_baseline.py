#!/usr/bin/env python3
"""Verify the frozen sources offline; optionally archive and exercise Android's patch chain."""
import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path
import subprocess as sp
import sys
import tarfile
import tempfile

LOCK = json.loads((Path(__file__).resolve().parents[1] / 'source-lock.json').read_text())


def check(value, expected, what):
    if value != expected:
        raise ValueError(f'{what}: got {value!r}, expected {expected!r}')


def git(repo, *args):
    return sp.check_output(['git', '-C', str(repo), *args])


def verify(repo, spec):
    sha = spec['commit']
    for ref, expected in [('HEAD', sha), ('refs/tags/'+spec['tag']+'^{commit}', sha),
                          ('HEAD^{tree}', spec['git_tree'])]:
        check(git(repo, 'rev-parse', '--verify', ref).decode().strip(), expected, ref)
    count = len(git(repo, 'ls-tree', '-r', '-z', sha).rstrip(b'\0').split(b'\0'))
    check(count, spec['tracked_files'], 'tracked entries')
    check(hashlib.sha256(git(repo, 'show', sha+':'+spec['license_file'])).hexdigest(),
          spec['license_sha256'], 'license checksum')
    git(repo, 'fsck', '--strict', '--no-reflogs')
    dirty = git(repo, 'status', '--porcelain', '--untracked-files=normal')
    print(f"PASS {spec['tag']} commit={sha} tree={spec['git_tree']} entries={count} "
          f"worktree={'modified (ignored; archive uses pinned Git objects)' if dirty else 'clean'}", flush=True)


def make_tar(repo, spec):
    # No access to working-tree code, ignored files, APK signing material or user game data.
    return git(repo, '-c', 'tar.umask=0022', 'archive', '--format=tar',
               '--prefix='+spec['archive_root']+'/', spec['commit'])


def git_object(kind, data):
    return hashlib.sha1(kind + b' ' + str(len(data)).encode() + b'\x00' + data).digest()


def archive_tree(fileobj, spec):
    # Reconstruct the canonical Git tree from regular files + modes, independent of
    # local Git objects, timestamps, tar/gzip serialization and object traversal order.
    entries = {}
    prefix = spec['archive_root']+'/'
    with tarfile.open(fileobj=fileobj, mode='r:*') as archive:
        check(archive.pax_headers.get('comment'), spec['commit'], 'archive commit stamp')
        for item in archive:
            if item.isdir():
                continue
            if (not item.isfile() or not item.name.startswith(prefix)
                    or any(s in ('', '.', '..') for s in item.name[len(prefix):].split('/'))):
                raise ValueError(f'unexpected archive member {item.name!r}')
            name = item.name[len(prefix):].encode('utf-8')
            if name in entries:
                raise ValueError(f'duplicate member {name!r}')
            value = archive.extractfile(item).read()
            entries[name] = (b'100755' if item.mode & 0o111 else b'100644', git_object(b'blob', value))
    check(len(entries), spec['tracked_files'], 'archive file count')
    tree = {}
    for path, leaf in entries.items():
        parts = path.split(b'/')
        sub = tree
        for part in parts[:-1]:
            sub = sub.setdefault(part, {})
        sub[parts[-1]] = leaf

    def fold(folder):
        rows = []
        for name, value in folder.items():
            is_dir = isinstance(value, dict)
            mode, digest = (b'40000', fold(value)) if is_dir else value
            rows.append((name + (b'/' if is_dir else b''), mode+b' '+name+b'\x00'+digest))
        return git_object(b'tree', b''.join(data for _, data in sorted(rows)))
    check(fold(tree).hex(), spec['git_tree'], 'archive tree')
    print(f"PASS offline archive {spec['tag']}: all {len(entries)} file contents/modes verified", flush=True)


def write_archive(tar, target):
    # Gzip header has no current timestamp or platform-specific mtime.
    with target.open('wb') as out, gzip.GzipFile(fileobj=out, filename='', mode='wb',
                                                 compresslevel=6, mtime=0) as compressed:
        compressed.write(tar)
    print(f"archive {hashlib.sha256(target.read_bytes()).hexdigest()}  {target.name}", flush=True)


def patch_test(raw, specs):
    with tempfile.TemporaryDirectory(prefix='openmw-verify-') as tmp:
        base = Path(tmp)
        for key in ('engine', 'android_port'):
            # These tar buffers were emitted from the exact, verified local Git trees.
            sp.run(['tar', '-xf', '-', '-C', str(base)], input=raw[key], check=True)
        src = base / specs['engine']['archive_root']
        port = base / specs['android_port']['archive_root']
        command = ['bash', str(port/'source/buildscripts/patches/openmw052/apply-all.sh'), str(src)]
        sp.run(command, check=True)
        # Scan the resulting complete file set, including files added by the patchers.
        def tree_hash():
            files = sorted(p for p in src.rglob('*') if p.is_file())
            h = hashlib.sha256()
            for p in files:
                name = p.relative_to(src).as_posix().encode()
                h.update(len(name).to_bytes(4, 'big') + name)
                h.update(bytes([bool(p.stat().st_mode & 0o111)]))
                h.update(hashlib.sha256(p.read_bytes()).digest())
            return str(len(files)), h.hexdigest()
        first = tree_hash()
        check(first, (str(specs['expected_patched_files']), specs['expected_patched_fingerprint']),
              'patched baseline fingerprint')
        sp.run(command, check=True)
        check(tree_hash(), first, 'second patch application')
        print(f'PASS Android patch entry point twice: {first[0]} files, content/mode fingerprint={first[1]}',
              flush=True)
        print('NOT TESTED here: cross-compilation, installation, runtime, graphics and commercial data.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--engine', type=Path, help='upstream OpenMW Git checkout')
    parser.add_argument('--port', type=Path, help='OpenMW-Android Git checkout')
    parser.add_argument('--write-archives', type=Path, metavar='DIR', help='directory for both source tar.gz files')
    parser.add_argument('--patch-test', action='store_true', help='apply actual Android patches in a fresh temporary tree')
    parser.add_argument('--check-engine-archive', type=Path, help='verify shipped engine archive without a Git checkout')
    parser.add_argument('--check-port-archive', type=Path, help='verify shipped port archive without a Git checkout')
    args = parser.parse_args()
    archives = [('engine', args.check_engine_archive), ('android_port', args.check_port_archive)]
    if not any(path for _, path in archives) and not args.engine:
        parser.error('specify --engine, --check-engine-archive or --check-port-archive')
    if args.patch_test and (not args.engine or not args.port):
        parser.error('--patch-test requires both --engine and --port')
    if args.write_archives and (not args.engine or not args.port):
        parser.error('--write-archives requires both Git checkouts')
    for key, path in archives:
        if path:
            with path.open('rb') as f:
                archive_tree(f, LOCK[key])
    raw = {}
    for key, repo in [('engine', args.engine), ('android_port', args.port)]:
        if not repo:
            continue
        spec = LOCK[key]
        verify(repo, spec)
        if args.write_archives or args.patch_test:
            raw[key] = make_tar(repo, spec)
            archive_tree(io.BytesIO(raw[key]), spec)
        if args.write_archives:
            args.write_archives.mkdir(parents=True, exist_ok=True)
            write_archive(raw[key], args.write_archives / (spec['archive_root'] + '.tar.gz'))
    if args.patch_test:
        patch_test(raw, LOCK)


if __name__ == '__main__':
    try:
        main()
    except (ValueError, KeyError, OSError, tarfile.TarError, sp.CalledProcessError) as err:
        sys.exit(f'FAIL: {err}')
