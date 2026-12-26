"""Static, independently pinned audit of the original Frostpine demo bundle.
Does not execute game code or load proprietary data. Filename and provenance checks
complement, but cannot prove, authorship of arbitrary renamed files.
"""
import collections, configparser, hashlib, json, re, struct
from pathlib import PurePosixPath

IDENTITY=('com.ast.openmw.demo','5201','0.52.0-1-demo1')
APP_LABEL='Frostpine Demo'
TEMPLATE_SHA256='376ed9ee516e26f05a95aae247eaaff49b5f1e51b8bbd0c334994c22ecb29116' # pinned public domain LFS OID @ example-suite 5cfb3cf
WORLD_SHA256='14e117e571f1002b9769784dd5dbc948f7ded4bd0e4e104a67e51325e593e378' # independently observed finalized original world generator output
ENGINE_SHA256='635b151c33ad99d81f22fddfb202ed89c16eb73286ed318b8aabb0a3904c99e0'
PREFIX='assets/demo_world/'
CONTENT=['template.omwgame','Frostpine.omwaddon']
START='Frostpine Village'
# Launcher marker checks are ASCII string consistency checks, not a bytecode call graph.
BUNDLED_MARKERS=(b'demo_world/',b'manifest.json',b'template.omwgame',b'Frostpine.omwaddon',b'Frostpine Village',b'FROSTPINE_BUNDLED_DEMO_V1',b'skip-menu=1',b'new-game=0')
BETHESDA_NAMES={'morrowind.esm','tribunal.esm','bloodmoon.esm','oblivion.esm','morrowind.ini','oblivion.ini',
                'morrowind.bsa','tribunal.bsa','bloodmoon.bsa','knights.esp','dlcshiveringisles.esp'}
# Do not permit unknown proprietary/unspecified licenses; deliberate small demonstrated set.
LICENSES={'CC0-1.0','Public-Domain','GPL-3.0-or-later','GPL-3.0-only','MIT','Apache-2.0',
          'BSD-2-Clause','BSD-3-Clause','OFL-1.1','CC-BY-4.0','CC-BY-3.0','CC-BY-SA-4.0'}
SHA_RE=re.compile(r'[0-9a-f]{64}')

def strict_json(data):
    def pairs(xs):
        d={}
        for k,v in xs:
            if k in d: raise ValueError('duplicate JSON key '+k)
            d[k]=v
        return d
    return json.loads(data.decode('utf-8'),object_pairs_hook=pairs)

def safe_relative(n):
    return isinstance(n,str) and bool(n) and not any(c in n for c in ('\\','\x00',':')) and not any(ord(c)<32 for c in n) and not n.startswith('/') and not n.endswith('/') and n==PurePosixPath(n).as_posix() and not any(t in ('..','.') for t in n.split('/'))
def sha_stream(f):
    h=hashlib.sha256()
    for b in iter(lambda:f.read(1<<20),b''): h.update(b)
    return h.hexdigest()
def decode_name(b):
    return b.split(b'\x00',1)[0].decode('cp1252').strip()

def records(data):
    """Bounded TES3/ESM3 record walk, preserving subrecord boundaries."""
    offset=0
    while offset<len(data):
        if len(data)-offset<16:raise ValueError('truncated TES3 record header')
        tag,n,_,flags=struct.unpack_from('<4sIII',data,offset)
        stop=offset+16+n
        if stop>len(data):raise ValueError('truncated '+repr(tag)+' record')
        cursor=offset+16;subs=[]
        while cursor<stop:
            if stop-cursor<8:raise ValueError('truncated TES3 subrecord header')
            kind,size=struct.unpack_from('<4sI',data,cursor);end=cursor+8+size
            if end>stop:raise ValueError('subrecord extends beyond its record')
            subs.append((kind,data[cursor+8:end]));cursor=end
        yield tag,flags,subs
        offset=stop

def plugin(data):
    it=iter(records(data))
    try:tag,flags,header=next(it)
    except StopIteration:raise ValueError('empty plugin')
    if tag!=b'TES3' or not any(k==b'HEDR' and len(v)>=12 for k,v in header):raise ValueError('missing TES3/HEDR header')
    masters=[decode_name(v) for k,v in header if k==b'MAST']
    counts=collections.Counter();cells=[];land=[];models=set();textures=set();static_ids=set()
    for tag,flags,subs in it:
        if not re.fullmatch(rb'[A-Z0-9_]{4}',tag):raise ValueError('invalid record tag '+repr(tag))
        counts[tag.decode('ascii')]+=1
        for k,v in subs:
            if k==b'MODL' and v:models.add(decode_name(v))
        if tag==b'LTEX':
            textures.update(decode_name(v) for k,v in subs if k==b'DATA' and v)
        if tag==b'CELL':
            name=next((decode_name(v) for k,v in subs if k==b'NAME'),'')
            q=next((v for k,v in subs if k==b'DATA'),b'')
            if len(q)<12:raise ValueError('invalid CELL DATA')
            flags,x,y=struct.unpack_from('<Iii',q)
            cells.append({'name':name,'interior':bool(flags&1),'x':x,'y':y})
        if tag==b'LAND':
            ints=next((v for k,v in subs if k==b'INTV'),b'')
            if len(ints)!=8:raise ValueError('invalid LAND INTV')
            land.append(list(struct.unpack('<ii',ints)))
        if tag==b'STAT':
            name=next((decode_name(v) for k,v in subs if k==b'NAME'),'')
            if name:static_ids.add(name)
    return {'masters':masters,'counts':dict(sorted(counts.items())),'cells':cells,'land':land,
            'models':sorted(models),'land_textures':sorted(textures),'static_ids':sorted(static_ids)}

def virtual_path(name,kind):
    s=name.replace('\\','/').lower().strip()
    if not s.startswith(kind+'/'):s=kind+'/'+s
    return 'data/'+s

def check_content(z,names,fail):
    missing=[n for n in CONTENT if 'data/'+n not in names]
    if missing:
        fail.append('missing demo game/addon: '+', '.join(missing));return {'missing':missing}
    results={}
    for n in CONTENT:
        try:
            info=z.getinfo(PREFIX+'data/'+n)
            if info.file_size>64<<20:raise ValueError('plugin exceeds demo parser budget')
            results[n]=plugin(z.read(info))
        except (ValueError,UnicodeError,struct.error) as e:
            fail.append(n+': '+str(e))
    if len(results)!=2:return results
    template,world=(results[n] for n in CONTENT)
    if template['masters']:fail.append('template must be standalone (no masters)')
    if [n.lower() for n in world['masters']]!=[CONTENT[0].lower()]:fail.append('world depends on external/unapproved master(s)')
    expected={(x,y) for x in range(-1,2) for y in range(-1,2)}
    coords={(c['x'],c['y']) for c in world['cells'] if not c['interior']}
    if coords!=expected or len([c for c in world['cells'] if not c['interior']])!=9:fail.append('world expected exactly nine exterior CELL grids')
    if {tuple(x) for x in world['land']}!=expected or len(world['land'])!=9:fail.append('world expected exactly nine matching LAND grids')
    if sum(c['name']==START and not c['interior'] and (c['x'],c['y'])==(0,0) for c in world['cells'])!=1:fail.append('world start cell not present at (0,0)')
    if not world['static_ids']:fail.append('world contains no static records')
    lower={n.lower() for n in names}
    missing=[]
    for n,r in results.items():
        for asset in r['models']:
            if asset and virtual_path(asset,'meshes') not in lower:missing.append((n,'model',asset))
        for asset in r['land_textures']:
            if asset and virtual_path(asset,'textures') not in lower:missing.append((n,'land texture',asset))
    if missing:fail.append('unresolved direct content model/LTEX paths')
    return {'plugins':results,'unresolved_direct_vfs_references':missing}
def check_settings(z,names,fail):
    if 'settings.cfg' not in names:
        fail.append('settings.cfg not packaged');return {}
    raw=z.read(PREFIX+'settings.cfg').decode('utf-8')
    ini=configparser.ConfigParser(interpolation=None)
    try:ini.read_string(raw)
    except configparser.Error as e:fail.append('invalid template settings: '+str(e));return {}
    if 'Models' not in ini:fail.append('template [Models] settings missing');return {}
    required=('xbaseanim','baseanim','xbaseanim1st','xbaseanimkf','skyatmosphere','skyclouds','skynight01')
    lower={n.lower() for n in names}
    paths={k:ini['Models'].get(k) for k in required}
    missing=[k for k,v in paths.items() if not v or virtual_path(v,'meshes') not in lower]
    if missing:fail.append('missing explicit base player/sky model aliases: '+str(missing))
    return {'required_model_aliases':paths,'missing':missing}
def markers(entries,fail):
    r={m.decode():any(m in b for b in entries) for m in BUNDLED_MARKERS}
    if not all(r.values()):fail.append('bundled demo DEX string markers missing')
    return {'markers':r,'scope':'consistency only; runtime path and old route exclusion must also be reviewed against source; old vanilla UI classes can exist but must not be used by demo.'}
def bundle(z,expected_manifest,fail,unknown):
    entries=[i for i in z.infolist() if i.filename.startswith(PREFIX) and not i.is_dir()]
    names=[i.filename[len(PREFIX):] for i in entries]
    if not entries:fail.append('missing demo asset bundle');return {}
    if len(names)!=len(set(names)) or len(names)!=len({n.casefold() for n in names}) or not all(safe_relative(n) for n in names):
        fail.append('unsafe or ambiguous demo bundle names')
    actual=set(names)
    suspicious=sorted(n for n in names if PurePosixPath(n).name.lower() in BETHESDA_NAMES or PurePosixPath(n).suffix.lower() in {'.esm','.esp','.esl','.bsa','.ba2','.bsl','.sdp','.bik'} or (PurePosixPath(n).suffix.lower() in {'.omwgame','.omwaddon'} and n not in {'data/'+c for c in CONTENT}))
    if suspicious:fail.append('unexpected proprietary-format/name or unapproved game/plugin/archive entries in standalone demo')
    r={'entries':len(entries),'bytes':sum(i.file_size for i in entries),'suspicious_paths':suspicious}
    if 'manifest.json' not in actual:
        fail.append('missing demo digest manifest');return r
    if z.getinfo(PREFIX+'manifest.json').file_size>2<<20:raise ValueError('demo manifest too large')
    raw=z.read(PREFIX+'manifest.json');digest=hashlib.sha256(raw).hexdigest();r['manifest_sha256']=digest
    if expected_manifest is None:unknown.append('no separately observed/pinned demo manifest SHA provided')
    elif digest!=expected_manifest.lower():fail.append('packaged demo manifest differs from externally observed digest')
    m=strict_json(raw)
    if not isinstance(m,dict) or m.get('schema')!=1 or m.get('content')!=CONTENT or m.get('start')!=START or not isinstance(m.get('files'),list):
        fail.append('demo manifest schema/start/content order mismatch');return r
    inventory={}
    for row in m['files']:
        if not isinstance(row,dict):fail.append('malformed demo inventory row');continue
        n=row.get('path');sha=row.get('sha256');size=row.get('size')
        if not safe_relative(n) or n=='manifest.json' or n in inventory or not isinstance(sha,str) or not SHA_RE.fullmatch(sha) or type(size) is not int or size<=0:
            fail.append('invalid/duplicate demo manifest entry');continue
        inventory[n]=(sha,size)
    missing=sorted(set(inventory)-actual);extra=sorted(actual-set(inventory)-{'manifest.json'});diff=[]
    actual_hashes={}
    for n,(h,size) in inventory.items():
        if n not in actual:continue
        i=z.getinfo(PREFIX+n)
        with z.open(i) as f:d=sha_stream(f)
        actual_hashes[n]=d
        if (d,i.file_size)!=(h,size):diff.append(n)
        with z.open(i) as f:header=f.read(160)
        if header.startswith(b'version https://git-lfs.github.com/spec/v1'):fail.append('unresolved Git LFS pointer: '+n)
        if n.lower().endswith('.dds'):
            if len(header)<128 or header[:4]!=b'DDS ' or struct.unpack_from('<I',header,4)[0]!=124 or min(struct.unpack_from('<II',header,12))<=0 or i.file_size<=128:
                fail.append('invalid DDS texture header: '+n)
        if n.lower().endswith('.dae') and b'COLLADA' not in header and b'<?xml' not in header:
            fail.append('invalid COLLADA file prefix: '+n)

    if missing or extra or diff:fail.append('demo asset data SHA/size/inventory mismatch')
    if actual_hashes.get('data/template.omwgame')!=TEMPLATE_SHA256:fail.append('template.omwgame differs from pinned public-domain example-suite LFS OID')
    if actual_hashes.get('data/Frostpine.omwaddon')!=WORLD_SHA256:fail.append('Frostpine.omwaddon differs from finalized original world source receipt')
    r['inventory']={'count':len(inventory),'missing':missing,'extra':extra,'different':diff}
    r['content']=check_content(z,actual,fail)
    r['settings']=check_settings(z,actual,fail)
    if 'licenses.json' not in actual:fail.append('demo licenses.json absent');return r
    if z.getinfo(PREFIX+'licenses.json').file_size>2<<20:raise ValueError('demo license inventory too large')
    ls=strict_json(z.read(PREFIX+'licenses.json'));covered={};issues=[]
    if not isinstance(ls,dict) or ls.get('schema')!=1 or not isinstance(ls.get('files'),list):
        fail.append('invalid license inventory schema');return r
    for row in ls['files']:
        if not isinstance(row,dict):issues.append('malformed license row');continue
        n=row.get('path');license=row.get('license');source=row.get('source');sha=row.get('sha256')
        if not safe_relative(n) or n in covered or n not in actual_hashes or not isinstance(license,str) or license not in LICENSES or not isinstance(source,str) or not source.strip() or sha!=actual_hashes[n]:
            issues.append('invalid/unverified license inventory row: '+str(n));continue
        covered[n]=(license,source)
    required={n for n in actual if n.startswith('data/')}|{'settings.cfg'}
    unlicensed=sorted(required-set(covered))
    if unlicensed or issues:fail.append('demo license inventory missing/invalid provenance rows')
    r['license_inventory']={'valid_entries':len(covered),'required_entries':len(required),'unlicensed_paths':unlicensed,'issues':issues,
             'license_counts':dict(collections.Counter(v[0] for v in covered.values())),
             'source_counts':dict(collections.Counter(v[1] for v in covered.values())),
             'scope':'Declared license/source and exact content hashes independently reconciled; does not by itself prove legal title or arbitrary renamed-file origins.'}
    # Configuration template may be produced at runtime; if shipped, never allow Bethesda input.
    for n in sorted(actual):
        if n.lower().endswith(('.cfg','.ini')) and n!='settings.cfg':
            text=z.read(PREFIX+n).decode('utf-8')
            lines=[l.strip() for l in text.splitlines() if l.strip() and not l.lstrip().startswith(('#',';'))]
            if any(l.lower().startswith('fallback-archive=') or any(k in l.lower() for k in BETHESDA_NAMES) for l in lines):fail.append('legacy fallback or proprietary paths in bundled config: '+n)
    return r
