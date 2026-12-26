"""Independent, fixed-profile checks for the stock1 source-only Android variant."""
import hashlib
import re
from pathlib import PurePosixPath

IDENTITY = ('com.ast.openmw.stock', '5201', '0.52.0-1-stock1')
NEUTRAL = 'assets/android_stock/android_stock_neutral.omwfx'
# Verified over git blobs, not extracted from the reference APK:
# render/stock_variant/android_stock_neutral.omwfx @ 9339fc7c4461a07e5de6d1ed457bde0d65b9136b
# files/data/shaders/* @ engine 6624b6b9355a58d3f6f79a629c9694d904dc1b3c.
EXPECTED_FX = {
    NEUTRAL: '582212b7f6970c8aa764f044d6faaf7e7dfdc2109867c78bfc6c98a7d74a83a6',
    **{
        'assets/libopenmw/resources/vfs/shaders/'+n+'.omwfx': h
        for n,h in {
            'adjustments': '5e65150806d217423d70fc640b21387445fdf3804fd3f4f07a73651a334ec5c2',
            'bloomlinear': '31ca5ae4331a2af7873d15d51627d8cfcfd16b709fb6bbabf19e08315bd2fec1',
            'debug': '2fae544ee4b68f664ef752be4a6b07df93efa08d4d01743ef84fc379fc7f4e60',
            'internal_distortion': 'b5c552e4d5818db382257a3dc118bfca6d6cf27b397811ea79ba2b9d6f162729',
        }.items()
    },
}
ORIGINAL_CERT = 'a3810c7ae720118333f68c55f49cd4145fd4a02ec01127f8cc6256d6a507f41a'
# Known original combined asset: fingerprint only, obtained from producer's inventory.
OLD_FX_HASH = '9ca31ee7e093e5a07f92c66626f08387b45c03fbd11ab6c77feeaa755f0ca5b6'
LABELS = {'(default)':'Neutral (no effects)', 'de':'Neutral (keine Effekte)',
          'fr':'Neutre (sans effets)', 'ko':'중립 (효과 없음)',
          'pl':'Neutralny (bez efektów)', 'ru':'Нейтральный (без эффектов)',
          'sv':'Neutral (inga effekter)'}
NEEDED_DEX = (
    b'android_stock_neutral',
    b'android_stock/',
    b'stock_neutral',
    EXPECTED_FX[NEUTRAL].encode('ascii'),
)
BAD_DEX = (
    b'android_omwfx/', # legacy resource path, unlike bare migration/cleanup name
    b'Synced OpenMW 0.52 Android OMWFX payload: unified optics',
    b'Enabled OMWFX OpenMW 0.52 preset (unified optics:',
)

def assets(z, fail):
    names=set(z.namelist())
    actual={n:hashlib.sha256(z.read(n)).hexdigest() for n in names if n.lower().endswith('.omwfx')}
    missing=sorted(set(EXPECTED_FX)-set(actual))
    unexpected=sorted(set(actual)-set(EXPECTED_FX))
    mismatch=sorted(n for n,v in EXPECTED_FX.items() if n in actual and actual[n]!=v)
    retired=sorted(n for n in names if not n.endswith('/') and (n.lower().startswith('assets/android_omwfx/') or PurePosixPath(n).name.lower()=='android_optics_051.omwfx'))
    # Detect byte-identical renamed copies as well. Limit comparison to the exact known size.
    old_hash_hits=sorted(i.filename for i in z.infolist() if i.file_size==21671 and hashlib.sha256(z.read(i)).hexdigest()==OLD_FX_HASH)
    if missing or unexpected or mismatch or retired or old_hash_hits: fail.append('stock1 shader inventory/identity failed')
    return {'expected':EXPECTED_FX,'actual':actual,'missing':missing,'unexpected':unexpected,'digest_mismatches':mismatch,'retired_paths':retired,'old_exact_hash_matches':old_hash_hits,
            'scope':'Exact file set/hash gate, not exhaustive detection of derived or encoded code.'}

def dex_markers(entries, fail):
    # This is consistency evidence, not proof of control flow or successful runtime installation.
    markers={s.decode('ascii'):any(s in b for b in entries) for s in NEEDED_DEX}
    old={s.decode('ascii'):any(s in b for b in entries) for s in BAD_DEX}
    if not all(markers.values()) or any(old.values()): fail.append('stock1 DEX variant resource markers inconsistent')
    return {'required_markers':markers,'retired_markers':old,'scope':'ASCII DEX string markers only. Retired technique basename is permitted for cleanup; not a bytecode call-graph test.'}

def badging_labels(text, fail, application_label="OpenMW Stock"):
    labels=re.findall(r"^application-label(?:-([^:]+))?:'([^']*)'$",text,re.M)
    d={k or '(default)':v for k,v in labels}
    if d.get('(default)')!=application_label or any(v!=application_label for v in d.values()):
        fail.append('stock1 application label missing or leaked old variant')
    if not re.search(r"^launchable-activity: name='ui.activity.MainActivity'\s+label='"+re.escape(application_label)+r"'",text,re.M):
        fail.append('actual launcher label is not '+application_label)
    return d

def resource_labels(text, fail, package_identity=IDENTITY[0], application_label='OpenMW Stock'):
    """Parse aapt dump --values resources. Distinguish spec declarations from config values."""
    entries={}; config=None; active=None; issues=[]
    wanted={'string/app_name','array/pref_shadersDir_entries','array/pref_shadersDir_values'}
    for l in text.splitlines():
        # '  config (default):' and '  config de:' headings occur for each resource type.
        cfg=re.match(r'^\s*config (.+):\s*$',l)
        if cfg: config=cfg.group(1);active=None;continue
        resource=re.match(r'^\s*resource 0x[0-9a-f]+ ([^:]+):([^:]+):',l)
        if resource:
            pkg,kind=resource.groups()
            active=(config,kind) if kind in wanted else None
            if active:
                if pkg!=package_identity: issues.append('unexpected resource package '+pkg)
                if active in entries: issues.append('duplicate resource/config '+str(active))
                entries[active]=[]
            continue
        if active:
            val=re.search(r'\(string(?:8|16)\) "(.*)"\s*$',l)
            if val: entries[active].append(val.group(1))
    by_kind={kind:{cfg:v for (cfg,k),v in entries.items() if k==kind} for kind in sorted(wanted)}
    app=by_kind['string/app_name']; labels=by_kind['array/pref_shadersDir_entries']; vals=by_kind['array/pref_shadersDir_values']
    for conf in LABELS:
        if app.get(conf)!=[application_label]: issues.append('bad app_name: '+conf)
        q=labels.get(conf,[])
        if len(q)!=4 or q[-1]!=LABELS[conf] or 'OMWFX' in q: issues.append('bad preset entries: '+conf)
    for cfg,q in app.items():
        if q!=[application_label]: issues.append('old/unexpected application label: '+str(cfg))
    for cfg,q in labels.items():
        if len(q)!=4 or cfg not in LABELS or q[-1]!=LABELS[cfg] or 'OMWFX' in q: issues.append('old/unknown preset labels: '+str(cfg))
    required=['none','modified','zesterer','stock_neutral']
    if vals.get('(default)')!=required or any(q!=required for q in vals.values()): issues.append('preset values mismatch')
    if issues: fail.append('stock1 compiled preset/app label table failed')
    return {'resources':by_kind, 'issues':sorted(set(issues))}
