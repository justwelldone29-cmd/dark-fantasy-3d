#!/usr/bin/env python3
"""Independent source-gate of the original demo startup route, without running Android.
Review concrete function regions, manifest-driven install and config keys; this is not
a whole-program proof of behavior. Deprecated unused vanilla launcher code may remain.
"""
import argparse,hashlib,json,re,sys
from pathlib import Path
from demo1 import APP_LABEL,IDENTITY,CONTENT,START
from stock1 import LABELS

def region(text,a,b):
    if text.count(a)!=1 or text.count(b)!=1 or text.index(a)>=text.index(b):raise ValueError('missing/ambiguous source function boundary '+a)
    return text[text.index(a):text.index(b)]
def review(stage):
    app=stage/'source/app'; root=app/'src/main';java=root/'java'
    main=(java/'ui/activity/MainActivity.kt').read_text()
    bundle=(java/'file/BundledDemo.kt').read_text()
    util=(java/'utils/MyApp.kt').read_text()
    gradle=(app/'build.gradle').read_text()
    check=region(main,'private fun checkStartGame()','private fun deleteRecursive(')
    start=region(main,'private fun startGame()','private fun launcherDp(')
    source_config=region(bundle,'fun configure(context: Context)','\n    }\n}')
    checks={
      'isolated_build_identity':all(s in gradle for s in ('def openMwAndroidVersionName = "0.52.0-1-demo1"'.replace('"',"'"),'applicationId "com.ast.openmw.demo"','def openMwVersionCode = 5201','abiFilters "arm64-v8a"')),
      'demo_home_active': 'showBundledDemoHome()' in main and 'text = "PLAY · Играть"' in main and 'setOnClickListener { checkStartGame() }' in main,
      'demo_entry_direct': 'if (!launchInProgress) startGame()' in check and all(s not in check for s in ('generateOpenmwCfg(', 'getMorrowindIni(', 'storageChooser(')),
      'config_uses_bundle_not_legacy_converter':'file.BundledDemo.configure(this@MainActivity)' in start and 'generateOpenmwCfg(' not in start and 'convertMorrowindIni' not in start,
      'legacy_storage_migration_disabled':'private fun legacyUserStorageMigrationNeeded(): Boolean = false' in util,
      'content_fixed_in_order':'listOf("template.omwgame", "Frostpine.omwaddon")' in bundle and 'append("content=").append(it)' in source_config,
      'manifest_validated':all(s in bundle for s in ('manifest.getInt("schema") == SCHEMA','== CONTENT','manifest.getString("start") == START','paths.distinct().size == paths.size && paths.all(::safePath)')),
      'private_verified_payload':all(s in bundle for s in ('File(context.filesDir, "bundle/$ROOT/$id")','target.canonicalPath.startsWith(root.canonicalPath + File.separator)','hash(target) == m.sha','hash(temp) == m.sha')),
      'world_auto_start':all(s in bundle for s in ('private const val START = "Frostpine Village"','append("start=").append(START)','append("skip-menu=1\\nnew-game=0\\n")')),
      'new_data_path_no_bethesda_archives':all(s in source_config for s in ('"fallback-archive="','"content="','"groundcover="','"data-local="','append("data=").append(path(data))','append("content=").append(it)')) and 'append("fallback-archive=")' not in source_config,
      'seven_distinct_app_labels': all(('<string name="app_name">'+APP_LABEL+'</string>') in (root/'res'/('values' if c=='(default)' else 'values-'+c)/'strings.xml').read_text() for c in LABELS)
    }
    # Record hashes of exact reviewed source fragments for integration traceability.
    return {'checks':checks,'failures':sorted(k for k,v in checks.items() if not v),'pass':all(checks.values()),
      'sha256':{k:hashlib.sha256(v.encode()).hexdigest() for k,v in [('MainActivity.kt',main),('BundledDemo.kt',bundle),('MyApp.kt',util),('build.gradle',gradle)]},
      'scope':'Static exact source markers/regions, no Android execution or proof of arbitrary bytecode control flow. Does not forbid engine internal vfs-mw compatibility scripts supplied by OpenMW.'}
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('stage',type=Path);p.add_argument('--out',type=Path);a=p.parse_args()
    try:r=review(a.stage)
    except (ValueError,OSError) as e:r={'pass':False,'error':str(e)}
    out=json.dumps(r,indent=2,sort_keys=True)+'\n'
    if a.out:a.out.write_text(out)
    else:print(out,end='')
    sys.exit(0 if r['pass'] else 1)
