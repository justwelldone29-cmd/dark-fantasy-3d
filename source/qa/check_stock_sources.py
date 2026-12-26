#!/usr/bin/env python3
"""Compare original neutral and engine .omwfx digests to fixed known source objects.
Optional staged Gradle/Kotlin/resource checks are integration consistency, not build proof.
"""
import argparse, hashlib, json, re, subprocess, xml.etree.ElementTree as ET
from pathlib import Path
from stock1 import EXPECTED_FX, NEUTRAL, LABELS
RENDER_COMMIT='9339fc7c4461a07e5de6d1ed457bde0d65b9136b'
ENGINE_COMMIT='6624b6b9355a58d3f6f79a629c9694d904dc1b3c'
PORT_COMMIT='138d8ac496a8c65aba542db92685ce782a64352f'

def blob(repo, rev, name):
    return subprocess.check_output(['git','-C',str(repo),'show',rev+':'+name],stderr=subprocess.PIPE,timeout=30)
def check(coord,engine,port,stage=None):
    records={}; failures=[]
    for path,given in EXPECTED_FX.items():
        name=Path(path).name
        repo,rev,source=(coord,RENDER_COMMIT,'render/stock_variant/'+name) if path==NEUTRAL else (engine,ENGINE_COMMIT,'files/data/shaders/'+name)
        sha=hashlib.sha256(blob(repo,rev,source)).hexdigest()
        records[path]={'source':source,'commit':rev,'sha256':sha,'matches_independent_pin':sha==given}
        if sha!=given:failures.append('source digest mismatch: '+source)
    manifest=json.loads(blob(coord,RENDER_COMMIT,'render/stock_variant/manifest.json'))
    if (manifest.get('neutral_sha256')!=EXPECTED_FX[NEUTRAL] or manifest.get('openmw_commit')!=ENGINE_COMMIT or manifest.get('openmw_android_commit')!=PORT_COMMIT or manifest.get('neutral_license')!='GPL-3.0-or-later' or manifest.get('applicationId')!='com.ast.openmw.stock' or manifest.get('variant')!='0.52.0-1-stock1'):failures.append('variant manifest mismatch')
    original=blob(port,PORT_COMMIT,'source/app/build.gradle').decode('utf-8')
    if not all(token in original for token in ('applicationId "com.ast.openmw"',"abiFilters \"arm64-v8a\"","def openMwAndroidVersionName = '0.52.0-1'","android_omwfx/android_optics_051.omwfx")):failures.append('baseline stock-independent source identity mismatch')
    r={'recorded_sources':records,'variant_manifest':manifest,'stage':None,'failures':failures,'scope':'Pinned git object bytes; optional source markers. Does not verify provenance of arbitrary APK machine code.'}
    if stage is not None:
        app=stage/'source/app'; root=app/'src/main'; assetroot=root/'assets'
        gradle=(app/'build.gradle').read_text(); kt=(root/'java/ui/activity/MainActivity.kt').read_text()
        # Integration rules come from reviewed variant, not arbitrary package text.
        sha=EXPECTED_FX[NEUTRAL]
        checks={
            'gradle-identity':all(s in gradle for s in ("def openMwAndroidVersionName = '0.52.0-1-stock1'", 'applicationId "com.ast.openmw.stock"', "def openMwVersionCode = 5201", "abiFilters \"arm64-v8a\"")),
            'gradle-shader-checks':all(s in gradle for s in ("if (neutralHex != '"+sha+"')", "if (!fileTree('src/main/assets/android_omwfx').files.isEmpty()", "if (!allowedOmwfx.containsAll(foundOmwfx))")),
            'kotlin-shader-checks':all(s in kt for s in ('private const val OPENMW_STOCK_NEUTRAL_SHA256 = "'+sha+'"', 'for (target in listOf(opticsPrivateTarget, opticsUserTarget))', 'if (digest != OPENMW_STOCK_NEUTRAL_SHA256)', 'assets.open("android_stock/$opticsShader")','private const val OMWFX_PRESET_VALUE = "stock_neutral"', 'private const val OMWFX_OPTICS_TECHNIQUE = "android_stock_neutral"')),
            'no-upstream-update-call-in-activity':not re.search(r'ui\.launcher\.LauncherUpdate\.check\s*\(\s*BuildConfig.VERSION_NAME',kt),
            'retired-resource-not-opened': 'assets.open("android_omwfx/' not in kt,
            'distinct-ui':True,
            'pinned-neutral-bytes':hashlib.sha256((assetroot/Path(NEUTRAL).relative_to('assets')).read_bytes()).hexdigest()==sha,
        }
        for locale,name in LABELS.items():
            value_dir='values' if locale=='(default)' else 'values-'+locale
            xml=ET.parse(root/'res'/value_dir/'strings.xml').getroot()
            label=xml.findtext("string[@name='app_name']")
            labels=xml.findall("string-array[@name='pref_shadersDir_entries']/item")
            values=xml.findall("string-array[@name='pref_shadersDir_values']/item")
            if label!='OpenMW Stock' or len(labels)!=4 or labels[-1].text!=name or (locale=='(default)' and [x.text for x in values]!=['none','modified','zesterer','stock_neutral']):checks['distinct-ui']=False
        found={p.relative_to(assetroot).as_posix() for p in assetroot.rglob('*.omwfx')}
        required={Path(p).relative_to('assets').as_posix() for p in EXPECTED_FX}
        checks['no-unexpected-staged-omwfx']=found.issubset(required)
        checks['no-old-preset-assets']=not any(p.is_file() for p in (assetroot/'android_omwfx').rglob('*'))
        if found==required:
            checks['staged-complete-shader-hash-set']=all(hashlib.sha256((assetroot/Path(p).relative_to('assets')).read_bytes()).hexdigest()==h for p,h in EXPECTED_FX.items())
        r['stage']={'consistency_checks':checks,'omwfx_present':sorted(found),'all_generated_omwfx_present':found==required}
        failures.extend(k for k,v in checks.items() if not v)
    r['pass']=not failures
    return r
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('coord',type=Path);p.add_argument('engine',type=Path);p.add_argument('port',type=Path);p.add_argument('--stage',type=Path);p.add_argument('--out',type=Path);a=p.parse_args()
    try: r=check(a.coord,a.engine,a.port,a.stage)
    except (OSError,ValueError,subprocess.SubprocessError,ET.ParseError) as e:r={'pass':False,'error':str(e)}
    out=json.dumps(r,ensure_ascii=False,indent=2,sort_keys=True)+'\n'
    if a.out:a.out.write_text(out)
    else:print(out,end='')
    raise SystemExit(0 if r['pass'] else 1)
