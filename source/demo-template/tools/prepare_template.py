#!/usr/bin/env python3
"""Stage a pinned public-domain OpenMW game template, not the commercial TES data."""
import argparse
import collections
import concurrent.futures
import configparser
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess as sp
import sys
import urllib.parse
import xml.etree.ElementTree as ET

COMMIT = '5cfb3cf53db4e744ef7a2f0b37f59e53719f2ad9'
DATA_TREE = '1c3026f664cef9a863981bf3f9f39c88817f06cf'
REPO = 'https://gitlab.com/OpenMW/example-suite'
PREFIX = 'game_template/data/'
POINTER = b'version https://git-lfs.github.com/spec/v1\n'
FILES = {'LICENSE', 'AUTHORS.md', 'settings.cfg'}
ALLOWED = {'.dae', '.txt', '.osgt', '.dds', '.tga', '.omwgame'}
MASTER_HASH = '376ed9ee516e26f05a95aae247eaaff49b5f1e51b8bbd0c334994c22ecb29116'


def ensure(condition, message):
    if not condition:
        raise ValueError(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def git(repo, *args):
    return sp.check_output(['git', '-C', str(repo), *args])


def tracked_entries(repo):
    ensure(git(repo, 'rev-parse', 'HEAD').decode().strip() == COMMIT, 'wrong template commit')
    ensure(git(repo, 'rev-parse', f'{COMMIT}:game_template/data').decode().strip() == DATA_TREE,
           'wrong data git tree')
    root = git(repo, 'ls-tree', '-r', '-z', COMMIT, '--', *sorted(FILES), PREFIX)
    result = []
    for line in root.rstrip(b'\0').split(b'\0'):
        head, name = line.decode().split('\t')
        mode, kind, oid = head.split()
        ensure(mode == '100644' and kind == 'blob', f'unexpected object: {name}')
        ensure(all(x not in ('', '.', '..') for x in name.split('/')), f'invalid name: {name}')
        ensure(name in FILES or (name.startswith(PREFIX) and Path(name).suffix in ALLOWED),
               f'unexpected asset: {name}')
        result.append((name, oid))
    ensure(len([x for x in result if x[0].startswith(PREFIX)]) == 382, 'wrong number of data files')
    return result


def blob(repo, oid):
    data = git(repo, 'cat-file', 'blob', oid)
    ensure(hashlib.sha1(b'blob '+str(len(data)).encode()+b'\x00'+data).hexdigest() == oid,
           f'Git blob hash mismatch: {oid}')
    return data


def prepare_entry(repo, stage, allow_download, entry):
    name, oid = entry
    data = blob(repo, oid)
    relative = 'data/'+name.removeprefix(PREFIX) if name.startswith(PREFIX) else name
    target = stage / relative
    target.parent.mkdir(parents=True, exist_ok=True)
    source = {'kind': 'git-blob', 'oid': oid}
    if data.startswith(POINTER):
        pattern = re.fullmatch(POINTER + b'oid sha256:([a-f0-9]{64})\nsize ([0-9]+)\n', data)
        ensure(pattern, f'malformed LFS pointer: {name}')
        h, size_s = pattern.groups()
        h, size = h.decode(), int(size_s)
        ensure(size < 20_000_000, f'LFS size outside expected limits: {name}')
        source = {'kind': 'git-lfs', 'pointer_blob': oid, 'oid': h}
        local = [repo/name, repo/'.git/lfs/objects'/h[:2]/h[2:4]/h]
        if name == PREFIX+'template.omwgame':
            local.append(repo.parent/'template.omwgame')
        for p in local:
            if p.is_file() and p.stat().st_size == size:
                value = p.read_bytes()
                if sha(value) == h:
                    data = value
                    break
        else:
            ensure(allow_download, f'Unhydrated Git LFS object: {name}')
            url = f"{REPO}/-/raw/{COMMIT}/{urllib.parse.quote(name, safe='/')}?inline=false"
            # GitLab exposes these public, pinned repository objects via its normal raw-file route.
            # No credentials are requested or used; expected length and SHA-256 come from Git.
            value = sp.check_output(['curl', '-fsSL', '--retry', '2', '--connect-timeout', '20',
                                     '--max-time', '95', '--max-filesize', str(size), url])
            ensure(len(value) == size and sha(value) == h, f'LFS download hash mismatch: {name}')
            data = value
        ensure(len(data) == size and sha(data) == h, f'LFS mismatch: {name}')
    ensure(not data.startswith(POINTER), f'Unhydrated LFS file {name}')
    if target.suffix == '.dds':
        ensure(data.startswith(b'DDS '), f'Not DDS: {name}')
    if target.suffix == '.dae':
        ensure(b'<COLLADA' in data[:512], f'Not COLLADA: {name}')
    if relative == 'data/template.omwgame':
        ensure(len(data)==150647 and sha(data)==MASTER_HASH and data.startswith(b'TES3'), 'master altered')
    target.write_bytes(data)
    return {'path': relative, 'bytes': len(data), 'sha256': sha(data), 'source': source}


def parse_records(data):
    i = 0
    while i < len(data):
        ensure(i+16<=len(data), 'truncated record header')
        kind, length, _, flags = struct.unpack_from('<4sIII', data, i)
        start = i+16
        end = start+length
        ensure(end<=len(data), 'truncated record body')
        i = end
        fields = []
        while start<end:
            ensure(start+8<=end, 'truncated subrecord')
            k, n = struct.unpack_from('<4sI', data, start)
            start += 8
            ensure(start+n<=end, 'truncated subrecord body')
            fields.append((k,data[start:start+n]))
            start += n
        yield kind,fields


def validate_assets(stage, entries):
    paths = {e['path'].lower() for e in entries}
    ensure(len(paths)==len(entries), 'case-folded collision')
    root = stage/'data'
    records = list(parse_records((root/'template.omwgame').read_bytes()))
    counts = collections.Counter(k.decode() for k,_ in records)
    ensure(counts['TES3']==1 and counts['NPC_']==1 and counts['CELL']==1 and counts['LAND']==1,
           f'unexpected records: {counts}')
    ensure(not any(t==b'MAST' for k,v in records if k==b'TES3' for t,_ in v), 'unexpected master dependency')
    def require(path):
        norm = 'data/'+path.replace('\\','/').lower().removeprefix('data/')
        ensure(norm in paths, f'missing essential asset: {norm}')
    for kind, fields in records:
        if kind in (b'STAT',b'DOOR',b'BODY'):
            for k,v in fields:
                if k==b'MODL':
                    require('meshes/'+v.rstrip(b'\0').decode())
        if kind == b'LTEX':
            for k,v in fields:
                if k==b'DATA':
                    require('textures/'+v.rstrip(b'\0').decode())
    cfg = configparser.ConfigParser(interpolation=None)
    cfg.read(stage/'settings.cfg')
    ensure(len(cfg['Models'])==16, 'missing model overrides')
    for s in cfg['Models'].values():
        require(s)
    for f in (root/'meshes').iterdir():
        if f.suffix=='.dae':
            for el in ET.parse(f).getroot().findall('.//{*}library_images/{*}image/{*}init_from'):
                require(el.text)
        if f.suffix=='.osgt':
            for name in re.findall(r'FileName\s+"([^"]+)"',f.read_text()):
                require(name)
    return dict(sorted(counts.items()))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('repository',type=Path)
    parser.add_argument('output',type=Path)
    parser.add_argument('--fetch-missing', action='store_true', help='fetch only missing verified LFS objects from GitLab raw files')
    args=parser.parse_args()
    ensure(not args.output.exists(), 'Choose a new output directory; no overwriting existing game data.')
    entries=tracked_entries(args.repository)
    args.output.mkdir(parents=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=6 if args.fetch_missing else 2) as pool:
        futures=[pool.submit(prepare_entry,args.repository,args.output,args.fetch_missing,x) for x in entries]
        staged=[]
        for future in concurrent.futures.as_completed(futures):
            staged.append(future.result())
            if len(staged)%50==0:
                print(f'verified {len(staged)}/{len(entries)} upstream files',flush=True)
    # The official animation skeleton references a hu_male.dds not in the repo.
    # Preserve the source model bytes. Give the missing sampler the template's own CC0 body
    # texture as a documented alias; we do not claim perfect UV appearance without rendering.
    source='data/textures/BasicPlayer.dds'
    alias='data/textures/hu_male.dds'
    value=(args.output/source).read_bytes()
    (args.output/alias).write_bytes(value)
    staged.append({'path':alias,'bytes':len(value),'sha256':sha(value),
                   'source':{'kind':'local-alias','from':source}})
    counts=validate_assets(args.output,staged)
    manifest={'schema':1,'repository':REPO,'commit':COMMIT,'git_data_tree':DATA_TREE,
              'license':'CC0 assets; GPLv3 MyGUI configuration (none in this template data selection). See LICENSE and AUTHORS.md.',
              'source_assets':'Unchanged upstream mesh and texture assets; added hu_male.dds alias only.',
              'data_entries':len([e for e in staged if e['path'].startswith('data/')]),
              'verified_master_records':counts,
              'files':sorted(staged,key=lambda e:e['path'])}
    (args.output/'template-manifest.json').write_text(json.dumps(manifest,indent=2,ensure_ascii=False)+'\n')
    print(f"PASS template {COMMIT}: {manifest['data_entries']} game data files; "
          f"{sum(x['bytes'] for x in staged):,} bytes incl. notices/config")
    print('PASS master records: '+json.dumps(counts,sort_keys=True))
    print('PASS all [Models], master model/land refs and COLLADA/OSGT texture references resolve')
    print('NOT TESTED: engine import, texture UV appearance, Android runtime, audio effects, gameplay.')


if __name__=='__main__':
    try: main()
    except (ValueError, KeyError, OSError, sp.CalledProcessError) as err:
        sys.exit(f'FAIL {err}')
